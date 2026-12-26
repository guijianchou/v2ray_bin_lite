#!/bin/sh
# Shared firewall contracts. Call mutations under the lifecycle lock.
# Never evaluate a saved rule as shell code; split only into iptables arguments.
ss_guard_dump(){
	local prefix="$1" rules
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	printf '%s\n' "$rules" | awk -v p="$prefix" '
		($1=="-N" || $1=="-A") && ($2==p || index($2,p "_")==1) {print; n++}
		END {if(!n) exit 1}'
}

ss_guard_hook_first(){
	local root="$1" kind="${2:-quic}" rules
	rules=$(iptables -t filter -S FORWARD 2>/dev/null) || return 1
	printf '%s\n' "$rules" | awk -v root="$root" -v kind="$kind" '
		$1=="-A" && $2=="FORWARD" {
			line=$0; gsub(/ -m udp/, "", line)
			# During rebuild HOLD stays first; QUIC checks skip that hold hook.
			if (kind=="quic" && !seen_hold && line=="-A FORWARD -i br+ -j SS_HOLD") { seen_hold=1; next }
			want="-A FORWARD -i br+ " (kind=="quic" ? "-p udp --dport 443 " : "") "-j " root
			if(!first++) good=(line==want)
			if($NF==root) count++
		}
		END {exit !(good && count==1)}'
}

ss_guard_remove_hook(){
	local root="$1" rules row n=0
	while [ "$n" -lt 32 ]; do
		rules=$(iptables -t filter -S FORWARD 2>/dev/null) || return 1
		row=$(printf '%s\n' "$rules" | awk -v r="$root" '$1=="-A" && $2=="FORWARD" && $NF==r {sub(/^-A /,"-D "); print; exit}')
		[ -n "$row" ] || return 0
		(set -f; set -- $row; iptables -t filter "$@") >/dev/null 2>&1 || return 1
		n=$((n + 1))
	done
	return 1
}

ss_guard_promote_hook(){
	local root="$1" kind="${2:-quic}" rules index n=0
	ss_guard_hook_first "$root" "$kind" && return 0
	if [ "$kind" = quic ]; then
		iptables -t filter -I FORWARD 1 -i br+ -p udp --dport 443 -j "$root" >/dev/null 2>&1 || return 1
	else
		iptables -t filter -I FORWARD 1 -i br+ -j "$root" >/dev/null 2>&1 || return 1
	fi
	# The new first hook protects packets before removing older duplicates.
	while [ "$n" -lt 32 ]; do
		rules=$(iptables -t filter -S FORWARD 2>/dev/null) || return 1
		index=$(printf '%s\n' "$rules" | awk -v r="$root" '$1=="-A" && $2=="FORWARD" {n++; if($NF==r && n>1) last=n} END {if(last) print last}')
		[ -n "$index" ] || break
		iptables -t filter -D FORWARD "$index" >/dev/null 2>&1 || return 1
		n=$((n + 1))
	done
	ss_guard_hook_first "$root" "$kind"
}

ss_guard_clear_namespace(){
	local prefix="$1" rules names chain
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	names=$(printf '%s\n' "$rules" | awk -v p="$prefix" '$1=="-N" && ($2==p || index($2,p "_")==1) {print $2}')
	for chain in $names; do ss_guard_remove_hook "$chain" || return 1; done
	for chain in $names; do iptables -t filter -F "$chain" >/dev/null 2>&1 || return 1; done
	for chain in $names; do iptables -t filter -X "$chain" >/dev/null 2>&1 || return 1; done
}

ss_guard_replay(){
	local rules="$1" op row
	# Declare every chain before any jump references it.
	for op in -N -A; do
		printf '%s\n' "$rules" | while IFS= read -r row; do
			case "$row" in "$op "*) (set -f; set -- $row; iptables -t filter "$@") >/dev/null 2>&1 || exit 1 ;; esac
		done || return 1
	done
}

ss_guard_normalize(){
	# libiptc sorts user chains alphabetically. Renaming a root may change its
	# position relative to children; normalize chains, never rule order in a chain.
	awk '$1=="-N" {printf "%s\t%08d\t%s\n",$2,0,$0; next}
		$1=="-A" {printf "%s\t%08d\t%s\n",$2,++n[$2],$0; next}
		{bad=1} END {exit bad}' | sort | cut -f3-
}

ss_quic_guard_rules(){
	local rules
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	printf '%s\n' "$rules" | awk '
		($1=="-N" || $1=="-A") && ($2=="SHADOWSOCKS_QUIC_GUARD" || $2 ~ /^SHADOWSOCKS_QGUARD_(GFW|CHN|GAM|GLO|HOM)$/) {print; n++}
		END {if(!n) exit 1}'
}

ss_quic_guard_capture(){
	local file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" rules
	ss_guard_hook_first SHADOWSOCKS_QUIC_GUARD || return 1
	rules=$(ss_quic_guard_rules) || return 1
	# A capture is only made immediately after the builder accepted every rule.
	printf '%s\n' "$rules" | awk '$1=="-N" {n++} $1=="-A" {a++} END {exit !(n==6 && a>=18)}' || return 1
	(umask 077; printf '%s\n' "$rules" > "$file.$$") && mv -f "$file.$$" "$file" && return 0
	rm -f "$file.$$"
	return 1
}

ss_quic_guard_check(){
	local file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" current expected
	[ -s "$file" ] || return 1
	ss_guard_hook_first SHADOWSOCKS_QUIC_GUARD || return 1
	expected=$(cat "$file") || return 1
	current=$(ss_quic_guard_rules) || return 1
	[ "$(printf '%s\n' "$current" | ss_guard_normalize)" = "$(printf '%s\n' "$expected" | ss_guard_normalize)" ]
}

ss_quic_guard_rewrite_expected(){
	local file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" rules
	rules=$(ss_quic_guard_rules) || return 1
	(umask 077; printf '%s\n' "$rules" > "$file.$$") && mv -f "$file.$$" "$file" && return 0
	rm -f "$file.$$"
	return 1
}

ss_quic_guard_repair_complete(){
	local root="$1" file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" expected staged current
	[ -n "$root" ] && [ -s "$file" ] || return 1
	expected=$(cat "$file") || return 1
	staged=$(printf '%s\n' "$expected" | sed "s/SHADOWSOCKS_QUIC_GUARD/$root/g; s/SHADOWSOCKS_QGUARD_/${root}_/g")
	current=$(ss_guard_repair_rules "$root") || return 1
	[ "$(printf '%s\n' "$current" | ss_guard_normalize)" = "$(printf '%s\n' "$staged" | ss_guard_normalize)" ]
}

ss_quic_guard_ensure_cleanup(){
	local file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" all roots root keep=""
	# Prefer a verified canonical guard. Otherwise keep one complete SS_QR hook.
	if ss_guard_hook_first SHADOWSOCKS_QUIC_GUARD && ss_quic_guard_rules >/dev/null 2>&1; then
		if [ -s "$file" ] && [ "$(ss_quic_guard_rules | ss_guard_normalize)" = "$(cat "$file" | ss_guard_normalize)" ]; then
			ss_guard_remove_hook SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1 || :
			ss_guard_promote_hook SHADOWSOCKS_QUIC_GUARD || :
			ss_guard_clear_namespace SS_QR || return 1
			return 0
		fi
	fi
	all=$(iptables -t filter -S 2>/dev/null) || return 1
	roots=$(printf '%s\n' "$all" | awk '$1=="-N" && $2 ~ /^SS_QR_[0-9]+(_[0-9]+)?$/ {print $2}')
	for root in $roots; do
		if ss_quic_guard_repair_complete "$root" && ss_guard_hook_first "$root"; then
			keep="$root"
			break
		fi
	done
	if [ -n "$keep" ]; then
		ss_guard_remove_hook SHADOWSOCKS_QUIC_GUARD || :
		ss_guard_promote_hook "$keep" || return 1
		ss_guard_prune_repairs "$keep" || return 1
		return 1
	fi
	ss_guard_clear_namespace SS_QR || return 1
	return 1
}

ss_quic_guard_clear_chains(){
	local chain
	ss_guard_remove_hook SHADOWSOCKS_QUIC_GUARD || return 1
	iptables -t filter -F SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1 || :
	for chain in GFW CHN GAM GLO HOM; do iptables -t filter -F "SHADOWSOCKS_QGUARD_$chain" >/dev/null 2>&1 || :; done
	iptables -t filter -X SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1 || :
	for chain in GFW CHN GAM GLO HOM; do iptables -t filter -X "SHADOWSOCKS_QGUARD_$chain" >/dev/null 2>&1 || :; done
}

ss_guard_repair_rules(){
	local root="$1" rules
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	printf '%s\n' "$rules" | awk -v r="$root" '
		function own(c) {return c==r || c==r "_GFW" || c==r "_CHN" || c==r "_GAM" || c==r "_GLO" || c==r "_HOM"}
		($1=="-N" || $1=="-A") && own($2) {print; n++}
		END {if(!n) exit 1}'
}

ss_guard_prune_repairs(){
	local keep="$1" rules names chain
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	# Match the six kept chain names exactly: PID_1 is a sibling of PID, not a
	# child namespace that may be deleted along with a previous repair attempt.
	names=$(printf '%s\n' "$rules" | awk -v r="$keep" '
		function own(c) {return c==r || c==r "_GFW" || c==r "_CHN" || c==r "_GAM" || c==r "_GLO" || c==r "_HOM"}
		$1=="-N" && $2 ~ /^SS_QR_/ && !own($2) {print $2}')
	for chain in $names; do ss_guard_remove_hook "$chain" || return 1; done
	for chain in $names; do iptables -t filter -F "$chain" >/dev/null 2>&1 || return 1; done
	for chain in $names; do iptables -t filter -X "$chain" >/dev/null 2>&1 || return 1; done
}

ss_guard_prune_unattached_repairs(){
	local rules names chain
	rules=$(iptables -t filter -S 2>/dev/null) || return 1
	# Incomplete, never-attached attempts cannot accumulate when their cleanup
	# fails. Preserve every attached root and its five exact children for now.
	names=$(printf '%s\n' "$rules" | awk '
		$1=="-N" && $2 ~ /^SS_QR_/ {names[$2]=1}
		$1=="-A" && $2=="FORWARD" && $NF ~ /^SS_QR_/ {
			r=$NF; keep[r]=1; keep[r "_GFW"]=1; keep[r "_CHN"]=1; keep[r "_GAM"]=1; keep[r "_GLO"]=1; keep[r "_HOM"]=1
		}
		END {for(c in names) if(!keep[c]) print c}')
	for chain in $names; do iptables -t filter -F "$chain" >/dev/null 2>&1 || return 1; done
	for chain in $names; do iptables -t filter -X "$chain" >/dev/null 2>&1 || return 1; done
}

ss_quic_guard_ensure(){
	local file="${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}" expected staged current prefix="" roots root all n=0
	if ss_quic_guard_check; then ss_guard_clear_namespace SS_QR; return $?; fi
	[ -s "$file" ] || return 1
	expected=$(cat "$file") || return 1
	# Reject corrupted/foreign snapshots before allowing replay into filter.
	printf '%s\n' "$expected" | awk '
		($1=="-N" || $1=="-A") && ($2=="SHADOWSOCKS_QUIC_GUARD" || $2 ~ /^SHADOWSOCKS_QGUARD_(GFW|CHN|GAM|GLO|HOM)$/) {next}
		{bad=1} END {exit bad}' || return 1
	all=$(iptables -t filter -S 2>/dev/null) || return 1
	roots=$(printf '%s\n' "$all" | awk '$1=="-N" && $2 ~ /^SS_QR_[0-9]+(_[0-9]+)?$/ {print $2}')
	# A previous failed canonical rebuild already left a complete safe stage.
	# Reuse it across worker PIDs; repeated failures must not grow chains forever.
	for root in $roots; do
		staged=$(printf '%s\n' "$expected" | sed "s/SHADOWSOCKS_QUIC_GUARD/$root/g; s/SHADOWSOCKS_QGUARD_/${root}_/g")
		current=$(ss_guard_repair_rules "$root") || return 1
		if [ "$(printf '%s\n' "$current" | ss_guard_normalize)" = "$(printf '%s\n' "$staged" | ss_guard_normalize)" ]; then prefix="$root"; break; fi
	done
	if [ -z "$prefix" ]; then
		ss_guard_prune_unattached_repairs || return 1
		prefix="SS_QR_$$"
		while iptables -t filter -S "$prefix" >/dev/null 2>&1; do
			n=$((n + 1)); [ "$n" -lt 8 ] || return 1; prefix="SS_QR_$$_$n"
		done
		staged=$(printf '%s\n' "$expected" | sed "s/SHADOWSOCKS_QUIC_GUARD/$prefix/g; s/SHADOWSOCKS_QGUARD_/${prefix}_/g")
		ss_guard_replay "$staged" || { ss_guard_clear_namespace "$prefix"; return 1; }
		current=$(ss_guard_repair_rules "$prefix") || return 1
		[ "$(printf '%s\n' "$current" | ss_guard_normalize)" = "$(printf '%s\n' "$staged" | ss_guard_normalize)" ] || return 1
	fi
	# Keep this complete alternate guard attached until the canonical guard is verified.
	ss_guard_promote_hook "$prefix" || return 1
	ss_guard_prune_repairs "$prefix" || return 1
	ss_quic_guard_clear_chains || { ss_quic_guard_ensure_cleanup; return 1; }
	ss_guard_replay "$expected" || { ss_quic_guard_ensure_cleanup; return 1; }
	iptables -t filter -I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1 || { ss_quic_guard_ensure_cleanup; return 1; }
	if ! ss_quic_guard_check; then
		ss_quic_guard_ensure_cleanup
		return 1
	fi
	ss_quic_guard_rewrite_expected || :
	ss_guard_clear_namespace SS_QR || return 1
	return 0
}

ss_firewall_hold_discard_partial(){
	local file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}"
	local phase_file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}.phase"
	local set_name failed=0
	ss_guard_clear_namespace SS_HOLD || failed=1
	for set_name in white_list black_list gfwlist chnroute; do
		if ipset list "ss_hold_$set_name" >/dev/null 2>&1; then
			ipset -F "ss_hold_$set_name" >/dev/null 2>&1 || failed=1
			ipset -X "ss_hold_$set_name" >/dev/null 2>&1 || failed=1
		fi
	done
	[ "$failed" = 0 ] || return 1
	rm -f "$file" "$phase_file"
	SS_FIREWALL_HOLD_ACTIVE=0
	return 0
}

# Freeze the running LAN policy before stopping its core. Copied ipsets prevent
# flush/repopulation of live sets from temporarily narrowing white/direct exemptions.
# The hold chain only covers traffic the old NAT/mangle/guards already selected.
ss_firewall_hold_begin(){
	local file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}"
	local phase_file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}.phase"
	local work nat mang filter set_name rows rules current phase="" rem=""
	if [ -s "$file" ]; then
		phase=$(cat "$phase_file" 2>/dev/null || echo active)
		if [ "$phase" = "releasing" ]; then
			# Previous hold_end began releasing after new rules were installed and failed mid-way.
			# Verify any remaining SS_HOLD* chains/rules are strictly a subset of the saved snapshot
			# (never absorbing foreign tampering), finish idempotent cleanup, then capture fresh HOLD.
			rules=$(iptables -t filter -S 2>/dev/null) || return 1
			rem=$(printf '%s\n' "$rules" | awk '($1=="-N" || $1=="-A") && ($2=="SS_HOLD" || index($2,"SS_HOLD_")==1) {print}')
			if [ -n "$rem" ]; then
				printf '%s\n' "$rem" | awk 'NR==FNR{ok[$0]=1;next} !ok[$0]{exit 1}' "$file" - || return 1
			fi
			ss_firewall_hold_end || return 1
		else
			current=$(ss_guard_dump SS_HOLD) || return 1
			[ "$current" = "$(cat "$file")" ] || return 1
			ss_guard_promote_hook SS_HOLD all || return 1
			SS_FIREWALL_HOLD_ACTIVE=1
			return 0
		fi
	fi
	nat=$(iptables -t nat -S 2>/dev/null) || return 1
	mang=$(iptables -t mangle -S 2>/dev/null) || return 1
	filter=$(iptables -t filter -S 2>/dev/null) || return 1
	# A previous failed apply may have left only UDP/guard protection, with no
	# NAT hook. Freeze any remaining plugin ingress rather than treating it cold.
	printf '%s\n' "$nat" "$mang" "$filter" | grep -qE '^-A (PREROUTING|FORWARD) .* -(j|g) (SHADOWSOCKS|SHADOWSOCKS_FWD|SHADOWSOCKS_QUIC_GUARD|SS_QR_[0-9_]+)$' || return 0
	work=$(ss_private_dir /tmp/ss-firewall-hold) || return 1
	ss_guard_clear_namespace SS_HOLD || { rm -rf "$work"; return 1; }
	for set_name in white_list black_list gfwlist chnroute; do
		rows=$(ipset list "$set_name" 2>/dev/null) || { ss_firewall_hold_discard_partial; rm -rf "$work"; return 1; }
		ipset -! create "ss_hold_$set_name" nethash >/dev/null 2>&1 && ipset flush "ss_hold_$set_name" >/dev/null 2>&1 || { ss_firewall_hold_discard_partial; rm -rf "$work"; return 1; }
		printf '%s\n' "$rows" | awk -v s="ss_hold_$set_name" '/^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+(\/[0-9]+)?[[:space:]]*$/ {print "add " s " " $1} END {print "COMMIT"}' | ipset -R >/dev/null 2>&1 || { ss_firewall_hold_discard_partial; rm -rf "$work"; return 1; }
	done
	printf '%s\n' "$nat" > "$work/nat"
	printf '%s\n' "$mang" > "$work/mangle"
	printf '%s\n' "$filter" > "$work/filter"
	# Clone only plugin chains and ingress hooks; redirect/tproxy become rejects.
	awk '
		function own(c) {return c=="SHADOWSOCKS" || c ~ /^SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM)$/}
		function map(c,p) {sub(/^SHADOWSOCKS/,p,c); return c}
		BEGIN {print "-N SS_HOLD"}
		FILENAME ~ /\/nat$/ {p="SS_HOLD_T"; proto="tcp"}
		FILENAME ~ /\/mangle$/ {p="SS_HOLD_U"; proto="udp"}
		FILENAME ~ /\/filter$/ {p=""}
		p!="" && ($1=="-N" || $1=="-A") && own($2) {
			$2=map($2,p)
			for(i=3;i<NF;i++) if(($i=="-j" || $i=="-g") && own($(i+1))) $(i+1)=map($(i+1),p)
			for(i=3;i<NF;i++) if($i=="-j" && ($(i+1)=="REDIRECT" || $(i+1)=="TPROXY")) {NF=i+1; $(i+1)="REJECT"; $(NF+1)="--reject-with"; $(NF+1)=(proto=="tcp" ? "tcp-reset" : "icmp-port-unreachable"); break}
			print; next
		}
		p!="" && $1=="-A" && $2=="PREROUTING" && $NF=="SHADOWSOCKS" {$2="SS_HOLD"; $NF=p; print; next}
		p=="" && ($1=="-N" || $1=="-A") && ($2=="SHADOWSOCKS_FWD" || $2 ~ /^SHADOWSOCKS_FWD_/ || $2=="SHADOWSOCKS_QUIC_GUARD" || $2 ~ /^SHADOWSOCKS_QGUARD_/ || $2 ~ /^SS_QR_/) {
			gsub(/SHADOWSOCKS_QUIC_GUARD/,"SS_HOLD_Q"); gsub(/SHADOWSOCKS_QGUARD_/,"SS_HOLD_Q_"); gsub(/SHADOWSOCKS_FWD/,"SS_HOLD_F"); gsub(/SS_QR_/,"SS_HOLD_R_"); print; next
		}
		p=="" && $1=="-A" && $2=="FORWARD" && ($NF=="SHADOWSOCKS_FWD" || $NF=="SHADOWSOCKS_QUIC_GUARD" || $NF ~ /^SS_QR_/) {
			$2="SS_HOLD"; sub(/SHADOWSOCKS_QUIC_GUARD/,"SS_HOLD_Q"); sub(/SHADOWSOCKS_FWD/,"SS_HOLD_F"); sub(/SS_QR_/,"SS_HOLD_R_"); print
		}
	' "$work/nat" "$work/mangle" "$work/filter" | sed 's/--match-set white_list /--match-set ss_hold_white_list /g; s/--match-set black_list /--match-set ss_hold_black_list /g; s/--match-set gfwlist /--match-set ss_hold_gfwlist /g; s/--match-set chnroute /--match-set ss_hold_chnroute /g' > "$work/rules"
	rules=$(cat "$work/rules")
	if ! ss_guard_replay "$rules"; then
		ss_firewall_hold_discard_partial; rm -rf "$work"; return 1
	fi
	current=$(ss_guard_dump SS_HOLD) || { ss_firewall_hold_discard_partial; rm -rf "$work"; return 1; }
	# The kernel groups declarations/rules by chain. Its own representation is the contract.
	(umask 077; printf '%s\n' "$current" > "$file.$$") && mv -f "$file.$$" "$file" || { ss_firewall_hold_discard_partial; rm -f "$file.$$"; rm -rf "$work"; return 1; }
	(umask 077; printf 'active\n' > "$phase_file.$$") && mv -f "$phase_file.$$" "$phase_file" || { ss_firewall_hold_discard_partial; rm -f "$phase_file.$$"; rm -rf "$work"; return 1; }
	if ! iptables -t filter -I FORWARD 1 -i br+ -j SS_HOLD >/dev/null 2>&1 || ! ss_guard_hook_first SS_HOLD all; then
		ss_firewall_hold_discard_partial; rm -rf "$work"; return 1
	fi
	rm -rf "$work"
	SS_FIREWALL_HOLD_ACTIVE=1
	return 0
}

ss_firewall_hold_end(){
	local file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}"
	local phase_file="${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}.phase"
	local set_name failed=0
	if [ -s "$file" ]; then
		(umask 077; printf 'releasing\n' > "$phase_file.$$") && mv -f "$phase_file.$$" "$phase_file" || { rm -f "$phase_file.$$"; return 1; }
	fi
	ss_guard_clear_namespace SS_HOLD || return 1
	for set_name in white_list black_list gfwlist chnroute; do
		if ipset list "ss_hold_$set_name" >/dev/null 2>&1; then
			ipset -F "ss_hold_$set_name" >/dev/null 2>&1 || failed=1
			ipset -X "ss_hold_$set_name" >/dev/null 2>&1 || failed=1
		fi
	done
	[ "$failed" = 0 ] || return 1
	rm -f "$file" "$phase_file"
	SS_FIREWALL_HOLD_ACTIVE=0
}
