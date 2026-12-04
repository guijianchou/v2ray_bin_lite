"""Stateful router command double. Never invokes host firewall commands."""
import json
import os
from pathlib import Path
import sys

path = Path(os.environ["FIREWALL_STATE"])
state = json.loads(path.read_text()) if path.exists() else {
    "tables": {t: {c: [] for c in ("PREROUTING", "INPUT", "FORWARD", "OUTPUT", "POSTROUTING")} for t in ("nat", "mangle", "filter")},
    "sets": {s: ["1.0.0.0/8"] for s in ("white_list", "black_list", "gfwlist", "chnroute", "router")},
}
args = sys.argv[2:]
rc = 0


def normalize_rule(row):
    """Model iptables -S adding the protocol extension for its port option."""
    row = list(row)
    if "-p" in row and "--dport" in row and "multiport" not in row:
        pos = row.index("-p")
        proto = row[pos + 1]
        if proto in ("tcp", "udp") and not any(row[i:i + 2] == ["-m", proto] for i in range(len(row))):
            row[pos + 2:pos + 2] = ["-m", proto]
    return row


if sys.argv[1] == "iptables":
    ti = args.index("-t")
    table = args[ti + 1]
    args = args[:ti] + args[ti + 2:]
    op = args[0]
    chains = state["tables"][table]
    chain = args[1] if len(args) > 1 else None
    if op == "-S":
        if chain and chain not in chains:
            rc = 1
        else:
            builtin = ("PREROUTING", "INPUT", "FORWARD", "OUTPUT", "POSTROUTING")
            # Old libiptc inserts user chains alphabetically, not by creation order.
            names = [chain] if chain else [c for c in builtin if c in chains] + sorted(c for c in chains if c not in builtin)
            for name in names:
                print(("-P " + name + " ACCEPT") if name in ("PREROUTING", "INPUT", "FORWARD", "OUTPUT", "POSTROUTING") else "-N " + name)
            for name in names:
                for rule in chains[name]:
                    print("-A " + name + " " + " ".join(rule))
    elif op == "-N":
        if chain in chains:
            rc = 1
        else:
            chains[chain] = []
    elif chain not in chains:
        rc = 1
    elif op in ("-L", "-nL", "-nvL"):
        print("Chain " + chain + " (policy ACCEPT)")
        print("num target prot" if "--line-numbers" in args else " pkts bytes target prot")
        for n, row in enumerate(chains[chain], 1):
            jump = row[row.index("-j") + 1] if "-j" in row else row[row.index("-g") + 1]
            print((str(n) if "--line-numbers" in args else "0 0") + " " + jump + " udp -- * * 0.0.0.0/0 0.0.0.0/0")
    elif op in ("-A", "-I"):
        pos = int(args[2]) - 1 if len(args) > 2 and args[2].isdigit() else 0
        row = normalize_rule(args[3:] if op == "-I" and len(args) > 2 and args[2].isdigit() else args[2:])
        jump = row[row.index("-j") + 1] if "-j" in row else row[row.index("-g") + 1] if "-g" in row else None
        builtin = {"RETURN", "ACCEPT", "DROP", "REJECT", "REDIRECT", "TPROXY", "DNAT", "MARK"}
        if jump and jump not in builtin and jump not in chains:
            rc = 1
        elif op == "-A":
            chains[chain].append(row)
        else:
            chains[chain].insert(pos, row)
    elif op == "-D":
        try:
            if len(args) == 3 and args[2].isdigit():
                del chains[chain][int(args[2]) - 1]
            else:
                chains[chain].remove(normalize_rule(args[2:]))
        except (ValueError, IndexError):
            rc = 1
    elif op == "-F":
        chains[chain] = []
    elif op == "-X":
        if chains[chain] or any(chain in row for rows in chains.values() for row in rows):
            rc = 1
        else:
            del chains[chain]
else:
    sets = state["sets"]
    ignore = "-!" in args
    args = [a for a in args if a != "-!"]
    op = args[0]
    name = args[1] if len(args) > 1 else None
    if op == "list":
        if name not in sets:
            rc = 1
        else:
            print("Name: " + name + "\nType: nethash\nReferences: 0\nHeader: hashsize: 1024 probes: 8 resize: 50\nMembers:")
            print("\n".join(sets[name]))
    elif op == "create":
        if name in sets and not ignore:
            rc = 1
        else:
            sets.setdefault(name, [])
    elif op in ("flush", "-F"):
        if name in sets:
            sets[name] = []
        else:
            rc = 1
    elif op == "-X":
        sets.pop(name, None)
    elif op == "add":
        sets.setdefault(name, []).append(args[2])
    elif op == "-R":
        for line in sys.stdin:
            words = line.split()
            if words and words[0] == "add":
                sets.setdefault(words[1], []).append(words[2])
path.write_text(json.dumps(state))
sys.exit(rc)
