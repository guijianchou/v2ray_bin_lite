"""Exercise production cleanup against mutable rule lists (Linux/WSL, no firewall writes).

Unlike an always-successful command mock, removing index N here shifts every later
rule just as iptables does. Crossing line 9/10 therefore catches lexical sorting.
"""
from pathlib import Path
import re
import shlex
import subprocess
import tempfile
import unittest


ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "shadowsocks/ss/ssconfig.sh").read_text(encoding="utf-8")
FUNCTIONS = "\n".join(re.findall(r"(?ms)^[a-zA-Z_][\w]*\(\)\s*\{.*?^\}", SOURCE))
MOCKS = r'''
echo_date(){ :; }
ipset(){ :; }
ifconfig(){ :; }
ip6tables(){ return 1; }
clean_legacy_dns_force(){ :; }
clear_udp_route(){ :; }
write_dns_runtime_state(){ :; }
dns_hijack_default(){ :; }

iptables(){
    local table=filter operation='' chain='' index='' numbered=0 arg i target
    local -a args=("$@")
    for ((i=0; i<${#args[@]}; i++)); do
        arg=${args[$i]}
        case "$arg" in
            -t) table=${args[$((i+1))]}; ((i++)) ;;
            -nvL|-L|-D|-F|-X|-N|-A|-I|-S)
                operation=$arg; chain=${args[$((i+1))]}; index=${args[$((i+2))]}; ((i++)) ;;
            --line-numbers) numbered=1 ;;
        esac
    done
    if [[ "$chain" != PREROUTING || ( "$table" != nat && "$table" != mangle ) ]]; then
        [[ "$operation" != -D ]]
        return
    fi
    local -n rules="${table}_rules"
    if [[ "$operation" == -nvL || "$operation" == -L ]]; then
        echo 'Chain PREROUTING (policy ACCEPT)'
        echo 'num pkts bytes target prot opt in out source destination'
        for ((i=0; i<${#rules[@]}; i++)); do
            target=${rules[$i]}
            # Simulate one failed legacy verbose listing, to exercise the DNS
            # cleanup's independent --line-numbers fallback in flush_nat too.
            [[ "$HIDE_VERBOSE_DNS" == 1 && "$operation" == -nvL && "$target" == SHADOWSOCKS_DNS_* ]] && target=UNAVAILABLE
            [[ "$numbered" == 1 ]] && printf '%s ' "$((i+1))"
            printf '0 0 %s all -- * * 0.0.0.0/0 0.0.0.0/0\n' "$target"
        done
        return 0
    fi
    if [[ "$operation" == -D && "$index" =~ ^[0-9]+$ ]]; then
        [[ "$index" -ge 1 && "$index" -le "${#rules[@]}" ]] || return 1
        printf '%s %s %s\n' "$table" "$index" "${rules[$((index-1))]}" >> "$LOG"
        unset 'rules[index-1]'
        rules=("${rules[@]}")
        return 0
    fi
    [[ "$operation" != -D ]]
}
'''


def cleanup(action, nat, mangle, *, hidden_verbose_dns=False):
    with tempfile.TemporaryDirectory() as temp:
        log = Path(temp) / "deleted"
        setup = f"LOG={shlex.quote(str(log))}\n"
        setup += f"HIDE_VERBOSE_DNS={int(hidden_verbose_dns)}\nss_basic_dns_hijack=0\n"
        setup += "nat_rules=(" + " ".join(map(shlex.quote, nat)) + ")\n"
        setup += "mangle_rules=(" + " ".join(map(shlex.quote, mangle)) + ")\n"
        helper = f". {shlex.quote(str(ROOT / 'shadowsocks/scripts/ss_quic_guard.sh'))}\n"
        script = helper + FUNCTIONS + "\n" + MOCKS + "\n" + setup + action + "\n"
        script += 'printf "NAT=%s\\nMANGLE=%s\\n" "${nat_rules[*]}" "${mangle_rules[*]}"\n'
        result = subprocess.run(["bash"], input=script, text=True, capture_output=True, timeout=10)
        if result.returncode:
            raise AssertionError(f"cleanup failed: {result.returncode}\n{result.stderr}")
        state = dict(line.split("=", 1) for line in result.stdout.splitlines())
        removed = [line.split() for line in log.read_text().splitlines()] if log.exists() else []
        return state, removed


def rules_with_plugin_hooks():
    return [f"OTHER{i}" for i in range(1, 8)] + [
        "SHADOWSOCKS", "SHADOWSOCKS_DNS_0", "SHADOWSOCKS_DNS_1", "OTHER11", "OTHER12"]


class RuleCleanupTests(unittest.TestCase):
    def test_flush_nat_and_mangle_delete_numeric_descending(self):
        initial = rules_with_plugin_hooks()
        expected = " ".join(rule for rule in initial if not rule.startswith("SHADOWSOCKS"))
        state, removed = cleanup("flush_nat", initial, initial)
        self.assertEqual(state["NAT"], expected)
        self.assertEqual(state["MANGLE"], expected)
        for table in ("nat", "mangle"):
            self.assertEqual([int(row[1]) for row in removed if row[0] == table], [10, 9, 8])
        self.assertTrue(all(row[2].startswith("SHADOWSOCKS") for row in removed))

    def test_dns_reconfigure_preserves_other_plugin_and_proxy_hooks(self):
        initial = rules_with_plugin_hooks()
        state, removed = cleanup("chromecast", initial, ["QOS", "OTHER_MANGLE"])
        expected = " ".join(rule for rule in initial if not rule.startswith("SHADOWSOCKS_DNS_"))
        self.assertEqual(state["NAT"], expected)
        self.assertEqual(state["MANGLE"], "QOS OTHER_MANGLE")
        self.assertEqual(removed, [["nat", "10", "SHADOWSOCKS_DNS_1"], ["nat", "9", "SHADOWSOCKS_DNS_0"]])

    def test_flush_dns_fallback_preserves_third_party_rules(self):
        initial = [f"OTHER{i}" for i in range(1, 9)] + ["SHADOWSOCKS_DNS_0", "SHADOWSOCKS_DNS_1", "OTHER11", "OTHER12"]
        state, removed = cleanup("flush_nat", initial, ["QOS"], hidden_verbose_dns=True)
        self.assertEqual(state["NAT"], " ".join(rule for rule in initial if not rule.startswith("SHADOWSOCKS_DNS_")))
        self.assertEqual(state["MANGLE"], "QOS")
        self.assertEqual(removed, [["nat", "10", "SHADOWSOCKS_DNS_1"], ["nat", "9", "SHADOWSOCKS_DNS_0"]])


if __name__ == "__main__":
    unittest.main(verbosity=2)
