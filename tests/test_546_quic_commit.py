"""Execute the 5.4.6 QUIC commit transaction with isolated command boundaries.

Production shell functions and the production UDP-path AWK validator run unchanged.
iptables, DBus, flock, mv and guard-ensure results are simulated in a temporary
directory. No worker, network request, router or host firewall is started/changed.
The shared guard helper and full worker lifecycle have separate integration tests.
"""

import json
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
WORKER = ROOT / "shadowsocks/scripts/ss_quic_probe.sh"
VALIDATOR = ROOT / "shadowsocks/scripts/ss_udp_rules.awk"
FUNCTIONS = "\n".join(re.findall(
    r"(?ms)^[a-zA-Z_][\w]*\(\)\s*\{.*?^\}", WORKER.read_text(encoding="utf-8")))
GATE = "-A SHADOWSOCKS -p udp --dport 443 -j RETURN"
DRIFT = "-A SHADOWSOCKS -p udp --dport 9999 -j RETURN"
BASE_RULES = [
    "-N SHADOWSOCKS", "-N SHADOWSOCKS_GLO",
    "-A PREROUTING -i br+ -p udp -j SHADOWSOCKS",
    "-A SHADOWSOCKS -p udp --dport 53 -j RETURN",
    "-A SHADOWSOCKS -p udp -j SHADOWSOCKS_GLO",
    "-A SHADOWSOCKS_GLO -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x07",
]

# Each command is a separate process, as on the router. State is on disk so
# command substitutions cannot accidentally discard mocked mutations/counters.
BOUNDARY = r'''
import json
from pathlib import Path
import sys

base = Path(sys.argv[1])
tool, args = sys.argv[2], sys.argv[3:]
control = json.loads((base / "control.json").read_text())
with (base / "commands.jsonl").open("a") as log:
    log.write(json.dumps([tool] + args) + "\n")

if tool == "iptables":
    assert args[:2] == ["-t", "mangle"], args
    rules_file = base / "rules.json"
    rules = json.loads(rules_file.read_text())
    op = args[2]
    gate = "-A SHADOWSOCKS -p udp --dport 443 -j RETURN"
    if op == "-S":
        scoped = len(args) > 3
        shown = [r for r in rules if r.startswith("-N SHADOWSOCKS") or
                 r.startswith("-A SHADOWSOCKS ")] if scoped else rules
        print("\n".join(shown))
        key = "gate_query_rc" if scoped else "full_query_rc"
        if not scoped and (base / "mutated").exists():
            key = "post_query_rc"
        sys.exit(control.get(key, 0))
    assert op in ("-I", "-D"), args
    assert args[3] == "SHADOWSOCKS", args
    if control.get("toggle_fail"):
        sys.exit(1)
    if op == "-I":
        assert args[4:] == ["2", "-p", "udp", "--dport", "443", "-j", "RETURN"], args
        # The chain's first rule is DNS RETURN, and the gate belongs in slot 2.
        pos = next(i for i, r in enumerate(rules) if r.startswith("-A SHADOWSOCKS ")) + 1
        rules.insert(pos, gate)
    else:
        assert args[4:] == ["-p", "udp", "--dport", "443", "-j", "RETURN"], args
        if gate not in rules:
            sys.exit(1)
        rules.remove(gate)
    if control.get("inject_drift") and not (base / "drift_injected").exists():
        rules.insert(-1, "-A SHADOWSOCKS -p udp --dport 9999 -j RETURN")
        (base / "drift_injected").touch()
    (base / "mutated").touch()
    rules_file.write_text(json.dumps(rules))
elif tool == "dbus":
    db_file = base / "db.json"
    db = json.loads(db_file.read_text())
    if args[0] == "set":
        key, value = args[1].split("=", 1)
        db[key] = value
        db_file.write_text(json.dumps(db))
    elif args[0] == "get":
        print(db.get(args[1], ""), end="")
    else:
        raise AssertionError(args)
elif tool == "mv":
    assert args[0] == "-f", args
    if control.get("mv_fail"):
        sys.exit(1)
    Path(args[1]).replace(args[2])
elif tool == "flock":
    if args[0] == "-x" and args[1] == str(control.get("lock_fail_fd", "")):
        sys.exit(1)
elif tool == "guard":
    sys.exit(control.get("guard_rc", 0))
else:
    raise AssertionError((tool, args))
'''


class QuicCommitTransaction(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        (self.base / "boundary.py").write_text(BOUNDARY)
        (self.base / "db.json").write_text("{}")
        (self.base / "uptime").write_text("1400.75 100.00\n")
        self.control = {}
        self.reset_rules(gate=True)

    def reset_rules(self, *, gate):
        rules = BASE_RULES.copy()
        if gate:
            rules.insert(4, GATE)
        (self.base / "rules.json").write_text(json.dumps(rules))
        canonical = subprocess.run(["awk", "-f", str(VALIDATOR)],
                                   input="\n".join(rules) + "\n", text=True,
                                   capture_output=True, check=True).stdout
        (self.base / "baseline").write_text(canonical)

    def commit(self, policy="quic_allowed", state="passed", *, missing_awk=False,
               expected_rc=0, body=None, **controls):
        self.control.update(controls)
        (self.base / "control.json").write_text(json.dumps(self.control))
        validator = self.base / "missing.awk" if missing_awk else VALIDATOR
        script = FUNCTIONS + f'''
BASE={shlex.quote(str(self.base))}
PYTHON={shlex.quote(sys.executable)}
boundary(){{ "$PYTHON" "$BASE/boundary.py" "$BASE" "$@"; }}
iptables(){{ boundary iptables "$@"; }}
dbus(){{ boundary dbus "$@"; }}
mv(){{ boundary mv "$@"; }}
flock(){{ boundary flock "$@"; }}
ss_has_cmd(){{ [ "$1" = flock ]; }}
ss_quic_guard_ensure(){{ boundary guard; }}
identity_ok(){{ return 0; }}
LIFECYCLE_LOCK="$BASE/lifecycle.lock"
STATE_LOCK="$BASE/state.lock"
RULES_FILE="$BASE/baseline"
RULES_AWK={shlex.quote(str(validator))}
UPTIME_FILE="$BASE/uptime"
O_GEN=gen1
O_REV=rev1
PROBE_TARGET=fixture
PROBE_CODE=204
PROBE_VER=3
PROBE_MS=25
'''
        script += body or f"commit_result {shlex.quote(state)} {shlex.quote(policy)} fixture 2 1 0 1000\n"
        result = subprocess.run(["/bin/sh"], input=script, text=True,
                                capture_output=True, timeout=20)
        self.assertEqual(result.returncode, expected_rc, result.stdout + result.stderr)
        self.assertEqual(result.stderr, "")
        self.db = json.loads((self.base / "db.json").read_text())
        self.rules = json.loads((self.base / "rules.json").read_text())
        self.commands = [json.loads(row) for row in (self.base / "commands.jsonl").read_text().splitlines()]
        baseline_path = self.base / "baseline"
        self.baseline = baseline_path.read_text() if baseline_path.exists() else None
        return self.db

    def assert_published(self, *, gate, policy, state, reason=None):
        self.assertEqual(GATE in self.rules, gate)
        self.assertEqual(self.db["ss_runtime_quic_policy"], policy)
        self.assertEqual(self.db["ss_runtime_quic_state"], state)
        meta = self.db["ss_runtime_quic_meta"]
        self.assertIn(f"state={state} policy={policy}", meta)
        if reason:
            self.assertIn(reason, meta)

    def assert_no_mutation(self):
        self.assertFalse(any(c[0] == "iptables" and c[3] in ("-I", "-D")
                             for c in self.commands), self.commands)

    def test_missing_validator_never_enables_a_gate(self):
        self.reset_rules(gate=False)
        saved = (self.base / "baseline").read_text()
        self.commit("prefer_tcp", "path_failed", missing_awk=True)
        self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                              reason="missing_validator")
        self.assertEqual(self.baseline, saved)
        self.assert_no_mutation()

    def test_guard_failure_or_unknown_restores_existing_gate_to_tproxy(self):
        for rc in (1, 2):
            with self.subTest(guard_rc=rc):
                self.reset_rules(gate=True)
                self.commit("prefer_tcp", "path_failed", guard_rc=rc)
                self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                                      reason="guard_missing")
                self.assertNotIn(GATE, self.baseline)

    def test_guard_failure_keeps_existing_tproxy_and_rejects_bypass(self):
        self.reset_rules(gate=False)
        self.commit("prefer_tcp", "path_failed", guard_rc=1)
        self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                              reason="guard_missing")
        self.assert_no_mutation()

    def test_safety_repair_with_baseline_failure_never_restores_unsafe_gate(self):
        saved = (self.base / "baseline").read_text()
        self.commit("prefer_tcp", "path_failed", guard_rc=1, mv_fail=True)
        self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                              reason="baseline_save_fail(guard_missing")
        self.assertEqual(self.baseline, saved)
        self.assertFalse(any(c[:4] == ["iptables", "-t", "mangle", "-I"]
                             for c in self.commands), self.commands)

    def test_guard_loss_removes_only_its_gate_even_with_invalid_baseline(self):
        for fault in ("missing_validator", "missing_baseline", "foreign_drift"):
            with self.subTest(fault=fault):
                self.reset_rules(gate=True)
                baseline_path = self.base / "baseline"
                saved = baseline_path.read_text()
                if fault == "missing_baseline":
                    baseline_path.unlink()
                    saved = None
                if fault == "foreign_drift":
                    path = self.base / "rules.json"
                    rules = json.loads(path.read_text())
                    rules.insert(-1, DRIFT)
                    path.write_text(json.dumps(rules))
                before = json.loads((self.base / "rules.json").read_text())
                self.commit("prefer_tcp", "path_failed", guard_rc=1,
                            missing_awk=fault == "missing_validator")
                self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                                      reason="guard_missing")
                self.assertEqual(self.rules, [row for row in before if row != GATE])
                self.assertEqual(self.baseline, saved)
                self.assertFalse(any(c[:4] == ["iptables", "-t", "mangle", "-I"]
                                     for c in self.commands), self.commands)

    def test_safety_repair_save_failure_recovers_when_guard_returns(self):
        for desired in ("prefer_tcp", "quic_allowed"):
            with self.subTest(desired=desired):
                self.reset_rules(gate=True)
                saved = (self.base / "baseline").read_text()
                self.commit("prefer_tcp", "path_failed", guard_rc=1, mv_fail=True)
                self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                                      reason="baseline_save_fail")
                self.assertEqual(self.baseline, saved)
                self.commit(desired, "passed", guard_rc=0, mv_fail=False)
                self.assert_published(gate=desired == "prefer_tcp", policy=desired, state="passed")
                self.assertEqual(GATE in self.baseline, desired == "prefer_tcp")
                self.assertNotIn("rule_drift_abort", self.db["ss_runtime_quic_meta"])
                # The repaired baseline must be usable on the following run too.
                self.commit(desired, "passed")
                self.assert_published(gate=desired == "prefer_tcp", policy=desired, state="passed")
                self.assertNotIn("rule_drift_abort", self.db["ss_runtime_quic_meta"])

    def test_gate_only_recovery_requires_verified_guard(self):
        saved = (self.base / "baseline").read_text()
        self.commit("prefer_tcp", "path_failed", guard_rc=1, mv_fail=True)
        self.assert_published(gate=False, policy="quic_allowed", state="probe_error")
        self.commit("prefer_tcp", "passed", guard_rc=2, mv_fail=False)
        self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                              reason="guard_missing")
        self.assertEqual(self.baseline, saved)

    def test_recovery_never_absorbs_foreign_drift_along_with_missing_gate(self):
        for desired in ("prefer_tcp", "quic_allowed"):
            with self.subTest(desired=desired):
                self.reset_rules(gate=True)
                saved = (self.base / "baseline").read_text()
                self.commit("prefer_tcp", "path_failed", guard_rc=1, mv_fail=True)
                path = self.base / "rules.json"
                rules = json.loads(path.read_text())
                rules.insert(-1, DRIFT)
                path.write_text(json.dumps(rules))
                command_count = len(self.commands)
                self.commit(desired, "passed", guard_rc=0, mv_fail=False)
                self.assert_published(gate=False, policy="quic_allowed", state="probe_error",
                                      reason="rule_drift_abort")
                self.assertEqual(self.rules, rules)
                self.assertEqual(self.baseline, saved)
                self.assertNotIn(DRIFT, self.baseline)
                self.assertFalse(any(c[0] == "iptables" and c[3] in ("-I", "-D")
                                     for c in self.commands[command_count:]))

    def test_normal_toggle_baseline_failure_rolls_back_and_next_attempt_recovers(self):
        for original_gate in (False, True):
            with self.subTest(original_gate=original_gate):
                self.reset_rules(gate=original_gate)
                saved = (self.base / "baseline").read_text()
                desired = "quic_allowed" if original_gate else "prefer_tcp"
                original = "prefer_tcp" if original_gate else "quic_allowed"
                self.commit(desired, "path_failed", mv_fail=True)
                self.assert_published(gate=original_gate, policy=original, state="probe_error",
                                      reason="baseline_save_fail")
                self.assertEqual(self.baseline, saved)
                self.commit(desired, "passed", mv_fail=False)
                self.assert_published(gate=not original_gate, policy=desired, state="passed")
                self.assertEqual(GATE in self.baseline, not original_gate)
                self.assertNotIn("rule_drift_abort", self.db["ss_runtime_quic_meta"])

    def test_gate_query_failure_is_unknown_not_absent(self):
        saved = (self.base / "baseline").read_text()
        self.commit(gate_query_rc=1)
        self.assert_published(gate=True, policy="unavailable", state="probe_error",
                              reason="gate_query_failed")
        self.assertEqual(self.baseline, saved)
        self.assert_no_mutation()

    def test_full_table_query_failure_rejects_even_valid_partial_output(self):
        saved = (self.base / "baseline").read_text()
        self.commit(full_query_rc=1)
        self.assert_published(gate=True, policy="prefer_tcp", state="probe_error",
                              reason="rule_drift_abort")
        self.assertEqual(self.baseline, saved)
        self.assert_no_mutation()

    def test_unrelated_drift_after_toggle_is_not_saved_as_baseline(self):
        saved = (self.base / "baseline").read_text()
        self.commit(inject_drift=True)
        self.assert_published(gate=True, policy="prefer_tcp", state="probe_error",
                              reason="baseline_save_fail")
        self.assertIn(DRIFT, self.rules)
        self.assertNotIn(DRIFT, self.baseline)
        self.assertEqual(self.baseline, saved)

    def test_post_toggle_query_failure_rolls_back_without_saving_partial_output(self):
        saved = (self.base / "baseline").read_text()
        self.commit(post_query_rc=1)
        self.assert_published(gate=True, policy="prefer_tcp", state="probe_error",
                              reason="baseline_save_fail")
        self.assertEqual(self.baseline, saved)

    def test_failed_lifecycle_or_state_lock_never_changes_rules_or_publishes(self):
        saved = (self.base / "baseline").read_text()
        for fd in (8, 6):
            with self.subTest(fd=fd):
                self.commit(lock_fail_fd=fd, expected_rc=1)
                self.assertEqual(self.rules, BASE_RULES[:4] + [GATE] + BASE_RULES[4:])
                self.assertEqual(self.baseline, saved)
                self.assertEqual(self.db, {})
                self.assert_no_mutation()
                self.assertFalse(any(c[0] == "guard" for c in self.commands))

    def test_failed_guard_and_failed_gate_removal_never_claim_prefer_tcp(self):
        self.commit("prefer_tcp", "path_failed", guard_rc=1, toggle_fail=True)
        self.assert_published(gate=True, policy="unavailable", state="probe_error",
                              reason="rule_toggle_fail(guard_missing")

    def test_sample_publication_age_is_distinct_from_last_success(self):
        self.commit("prefer_tcp", "path_failed")
        self.assert_published(gate=True, policy="prefer_tcp", state="path_failed")
        meta = dict(token.split("=", 1) for token in self.db["ss_runtime_quic_meta"].split())
        self.assertEqual(meta["sample_up"], "1400")
        self.assertEqual(meta["ok_up"], "1000")
        self.assertEqual(1425 - int(meta["sample_up"]), 25)
        self.assertEqual(1425 - int(meta["ok_up"]), 425)


if __name__ == "__main__":
    unittest.main(verbosity=2)
