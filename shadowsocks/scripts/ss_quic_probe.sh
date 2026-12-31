#!/bin/sh
# Active HTTP/3-only QUIC probe and fail-safe UDP/443 switch controller.
# Probes run outside lifecycle locks via Xray's loopback UDP bridges routed to
# agentout-udp (xtls-rprx-vision-udp443); rule toggles and state publication
# re-verify generation, revision, PID/starttime, ports and mangle baseline under
# unified lock ordering (koolss.lock -> koolss_udp_state.lock).
PATH=/koolshare/bin:/koolshare/scripts:$PATH
export PATH
scripts=$(dirname "$0")
. "$scripts/ss_compat.sh"
. "$scripts/ss_socket.sh"
. "$scripts/ss_egress_socks.sh"
GUARD_HELPER="${SS_QUIC_GUARD_HELPER:-$scripts/ss_quic_guard.sh}"
[ ! -r "$GUARD_HELPER" ] || . "$GUARD_HELPER"

OWNER_FILE="${SS_QUIC_OWNER_FILE:-/tmp/ss_quic_probe.owner}"
LOCK_FILE="${SS_QUIC_PROBE_LOCK:-/var/lock/koolss-quic-probe.lock}"
LIFECYCLE_LOCK="${SS_LIFECYCLE_LOCK:-/var/lock/koolss.lock}"
STATE_LOCK="${SS_UDP_STATE_LOCK:-/var/lock/koolss_udp_state.lock}"
RULES_FILE="${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}"
RULES_AWK="${SS_UDP_RULES_AWK:-$scripts/ss_udp_rules.awk}"
UPTIME_FILE="${SS_UPTIME_FILE:-/proc/uptime}"
TPROXY_PORT="${SS_QUIC_TPROXY_PORT:-3333}"
CONFIRM_DELAY="${SS_QUIC_CONFIRM_DELAY:-3}"
SAMPLE_TTL="${SS_QUIC_TTL:-600}"
case "$TPROXY_PORT" in ''|0*|*[!0-9]*) TPROXY_PORT=3333 ;; esac
case "$CONFIRM_DELAY" in ''|*[!0-9]*) CONFIRM_DELAY=3 ;; esac
case "$SAMPLE_TTL" in ''|*[!0-9]*) SAMPLE_TTL=600 ;; esac

meta_field(){
	local meta="$1" key="$2" tok
	for tok in $meta; do
		case "$tok" in
			"${key}="*) printf '%s\n' "${tok#*=}"; return 0 ;;
		esac
	done
	return 1
}

monotonic_now(){
	local val
	val=$(cut -d. -f1 "$UPTIME_FILE" 2>/dev/null)
	case "$val" in ''|*[!0-9]*) printf '0\n' ;; *) printf '%s\n' "$val" ;; esac
}

[ -r "$OWNER_FILE" ] || exit 0
read -r O_GEN O_REV CORE_PID CORE_TIME PORT1 PORT2 O_EXTRA < "$OWNER_FILE" || exit 0
[ -z "$O_EXTRA" ] && [ -n "$O_GEN" ] && [ -n "$O_REV" ] && [ -n "$CORE_PID" ] && [ -n "$CORE_TIME" ] || exit 0
case "$PORT1:$PORT2" in ''|0*|*:0*|*[!0-9:]*) exit 0 ;; esac
if [ -n "${1:-}" ] && [ "$1" != "$O_GEN" ]; then
	exit 0
fi

if ! ( : >> "$LOCK_FILE" ) 2>/dev/null; then
	LOCK_FILE="/tmp/koolss-quic-probe.lock"
fi
# Concurrent rule writers require a real lock; unavailable locking is not success.
ss_has_cmd flock && ( : >> "$LOCK_FILE" ) 2>/dev/null || exit 1
exec 7>> "$LOCK_FILE"
flock -n 7 || exit 0

work=$(ss_private_dir /tmp/ss-quic-probe) || exit 1
trap 'ss_egress_close_socks; rm -rf "$work"' EXIT
trap 'exit 1' INT HUP TERM

session_identity_ok(){
	local tok
	[ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ] || return 1
	[ "$(dbus get ss_runtime_exit_generation 2>/dev/null)" = "$O_GEN" ] || return 1
	[ "$(dbus get ss_runtime_config_revision 2>/dev/null)" = "$O_REV" ] || return 1
	tok=$(dbus get ss_runtime_udp_token 2>/dev/null)
	case "$tok" in rebuilding-*) return 1 ;; esac
	return 0
}

core_alive_ok(){
	[ "$(ss_process_start_time "$CORE_PID")" = "$CORE_TIME" ] || return 1
	ss_process_ports_ready "$CORE_PID" "" "$TPROXY_PORT $PORT1 $PORT2" || return 1
	return 0
}

identity_ok(){
	session_identity_ok && core_alive_ok
}

select_h3_curl(){
	local cand="" ver=""
	QUIC_CURL=""
	if [ -n "${SS_QUIC_CURL_BIN:-}" ] && [ -x "$SS_QUIC_CURL_BIN" ]; then
		cand="$SS_QUIC_CURL_BIN"
	else
		cand=$(ss_find_bin ss-curl 2>/dev/null || :)
		[ -n "$cand" ] || cand=$(ss_find_bin curl 2>/dev/null || :)
	fi
	[ -n "$cand" ] && [ -x "$cand" ] || return 1
	ver=$("$cand" --version 2>/dev/null) || return 1
	printf '%s\n' "$ver" | grep -q 'HTTP3' || return 1
	QUIC_CURL="$cand"
	return 0
}

mangle_has_udp443_return(){
	local rules
	rules=$(iptables -t mangle -S SHADOWSOCKS 2>/dev/null) || return 2
	[ -n "$rules" ] || return 2
	printf '%s\n' "$rules" | awk '
		/^-A SHADOWSOCKS -p udp( -m udp)? --dport 443 -j RETURN$/ {found=1}
		END {exit !found}'
}

without_quic_gate(){
	awk '!/^-A SHADOWSOCKS -p udp( -m udp)? --dport 443 -j RETURN$/'
}

probe_h3_target(){
	local host="$1" path="$2" expect="$3" port="$4" label="$5"
	local out="" rc=0 code="000" ver="0" tsec="0"
	PROBE_TARGET="$label"
	PROBE_CODE="0"
	PROBE_VER="0"
	PROBE_MS="0"
	PROBE_CLASS=""
	PROBE_REASON=""
	identity_ok || { PROBE_CLASS="stale_identity"; PROBE_REASON="${label}:identity_changed"; return 2; }
	rm -f "$work/h3body"
	out=$("$QUIC_CURL" -q -4 -fsS --proto '=https' --http3-only \
		--connect-timeout 4 --max-time 5 --max-filesize 16384 --max-redirs 0 \
		--noproxy '*' \
		--connect-to "${host}:443:127.0.0.1:${port}" \
		-o "$work/h3body" -w '%{http_code} %{http_version} %{time_total}' \
		"https://${host}${path}" 2>/dev/null) || rc=$?
	identity_ok || { PROBE_CLASS="stale_identity"; PROBE_REASON="${label}:identity_changed"; return 2; }
	set -- $out
	code="${1:-000}"; ver="${2:-0}"; tsec="${3:-0}"
	PROBE_CODE="$code"
	PROBE_VER="$ver"
	PROBE_MS=$(awk -v t="$tsec" 'BEGIN{printf "%.0f", (t+0)*1000}' </dev/null 2>/dev/null || echo 0)
	if [ "$rc" = 0 ]; then
		case "$ver" in
			3|3.0) ;;
			*) PROBE_CLASS="probe_error"; PROBE_REASON="${label}:not_http3_${ver}"; return 1 ;;
		esac
		if [ "$code" != "$expect" ]; then
			PROBE_CLASS="site_error"
			PROBE_REASON="${label}:http_${code}"
			return 1
		fi
		if [ "$label" = "cloudflare" ] && ! grep -q '^ip=' "$work/h3body" 2>/dev/null; then
			PROBE_CLASS="site_error"
			PROBE_REASON="${label}:bad_body"
			return 1
		fi
		PROBE_CLASS="passed"
		PROBE_REASON="${label}:h3_ok"
		return 0
	fi
	case "$rc" in
		2|3)  PROBE_CLASS="probe_error";       PROBE_REASON="${label}:curl_${rc}_unsupported" ;;
		22)   PROBE_CLASS="site_error";        PROBE_REASON="${label}:http_${code}" ;;
		27)   PROBE_CLASS="resource_pressure"; PROBE_REASON="${label}:curl_27_oom" ;;
		60)   PROBE_CLASS="probe_error";       PROBE_REASON="${label}:curl_60_cert" ;;
		51)   PROBE_CLASS="probe_error";       PROBE_REASON="${label}:curl_51_peer" ;;
		77)   PROBE_CLASS="probe_error";       PROBE_REASON="${label}:curl_77_cafile" ;;
		28)   PROBE_CLASS="path_failed";       PROBE_REASON="${label}:curl_28_timeout" ;;
		7)    PROBE_CLASS="path_failed";       PROBE_REASON="${label}:curl_7_connect" ;;
		35)   PROBE_CLASS="path_failed";       PROBE_REASON="${label}:curl_35_tls" ;;
		*)    PROBE_CLASS="path_failed";       PROBE_REASON="${label}:curl_${rc}" ;;
	esac
	return 1
}

is_non_path_class(){
	case "$1" in
		probe_error|site_error|resource_pressure) return 0 ;;
		*) return 1 ;;
	esac
}

tcp_control_ok(){
	local generation="$O_GEN" status="" rc=0
	ss_egress_open_socks "$work" || return 2
	status=$("$QUIC_CURL" -q -4 -fsS --proto '=https' \
		--connect-timeout 4 --max-time 5 --max-filesize 16384 --max-redirs 0 \
		--noproxy '' --socks5-hostname "127.0.0.1:$SS_EGRESS_SOCKS_PORT" \
		-o /dev/null -w '%{http_code}' 'https://www.google.com/generate_204' 2>/dev/null) || rc=$?
	ss_egress_close_socks
	[ "$rc" = 0 ] && [ "$status" = 204 ] && return 0
	return 1
}

run_h3_round(){
	local r1=0 r2=0 c1="" e1="" c2="" e2="" tcp_rc=0
	probe_h3_target 'www.cloudflare.com' '/cdn-cgi/trace' '200' "$PORT1" 'cloudflare' && return 0
	r1=$?
	[ "$r1" = 2 ] && return 2
	c1="$PROBE_CLASS"; e1="$PROBE_REASON"
	probe_h3_target 'www.google.com' '/generate_204' '204' "$PORT2" 'google' && return 0
	r2=$?
	[ "$r2" = 2 ] && return 2
	c2="$PROBE_CLASS"; e2="$PROBE_REASON"
	PROBE_REASON="${e1}+${e2}"
	if is_non_path_class "$c1" && is_non_path_class "$c2"; then
		if [ "$c1" = "resource_pressure" ] || [ "$c2" = "resource_pressure" ]; then
			PROBE_CLASS="resource_pressure"
		elif [ "$c1" = "site_error" ] && [ "$c2" = "site_error" ]; then
			PROBE_CLASS="site_error"
		else
			PROBE_CLASS="probe_error"
		fi
		return 1
	fi
	if tcp_control_ok; then
		PROBE_CLASS="path_failed"
	else
		tcp_rc=$?
		if [ "$tcp_rc" = 1 ]; then
			PROBE_CLASS="node_down"
			PROBE_REASON="${PROBE_REASON}+tcp_fail"
		else
			PROBE_CLASS="path_failed"
		fi
	fi
	return 1
}

set_udp443_bypass(){
	local want="$1" del_n=0
	if [ "$want" = 1 ]; then
		mangle_has_udp443_return || iptables -t mangle -I SHADOWSOCKS 2 -p udp --dport 443 -j RETURN >/dev/null 2>&1 || :
	else
		while [ "$del_n" -lt 16 ] && iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN >/dev/null 2>&1; do
			del_n=$((del_n + 1))
		done
	fi
}

quic_guard_present(){
	type ss_quic_guard_ensure >/dev/null 2>&1 && ss_quic_guard_ensure
}

commit_result(){
	local new_state="$1" new_policy="$2" reason="$3" fail_n="$4" pass_n="$5" degraded_flag="$6" ok_up="$7" allow_dead_core="${8:-0}"
	local orig_bypass=0 has_bypass=0 want_bypass=1 guard_ok=0 safety_repair=0 gate_rc=0 publish_rc=0 gate_recovery=0
	local pre_rules="" raw_rules="" pre_rc=0 expected_rules="" post_rules="" post_rc=0 now_time="" baseline_ok=1
	local txn_file="${SS_QUIC_GATE_TXN_FILE:-${RULES_FILE}.txn}" txn_line="" txn_expect="" rb_rc=0
	if ! ( : >> "$LIFECYCLE_LOCK" ) 2>/dev/null; then LIFECYCLE_LOCK="/tmp/koolss.lock"; fi
	if ! ( : >> "$STATE_LOCK" ) 2>/dev/null; then STATE_LOCK="/tmp/koolss_udp_state.lock"; fi
	ss_has_cmd flock || exit 1
	exec 8>> "$LIFECYCLE_LOCK"
	flock -x 8 2>/dev/null || exit 1
	exec 6>> "$STATE_LOCK"
	flock -x 6 2>/dev/null || exit 1
	if [ "$allow_dead_core" = 1 ]; then
		session_identity_ok || exit 0
		core_alive_ok && exit 0
	else
		identity_ok || exit 0
	fi
	[ "$new_policy" = "quic_allowed" ] && want_bypass=0 || want_bypass=1
	mangle_has_udp443_return || gate_rc=$?
	case "$gate_rc" in 0) orig_bypass=1 ;; 1) orig_bypass=0 ;; *) orig_bypass=unknown ;; esac
	has_bypass="$orig_bypass"

	# A missing validator, failed iptables query or missing baseline must never
	# authorize a toggle. Read the command separately: a pipeline hides its rc.
	if [ ! -r "$RULES_AWK" ]; then
		baseline_ok=0; reason="missing_validator(${reason})"
	elif [ ! -s "$RULES_FILE" ]; then
		baseline_ok=0; reason="missing_baseline(${reason})"
	else
		expected_rules=$(cat "$RULES_FILE" 2>/dev/null) || pre_rc=$?
		raw_rules=$(iptables -t mangle -S 2>/dev/null) || pre_rc=$?
		if [ "$pre_rc" = 0 ]; then
			pre_rules=$(printf '%s\n' "$raw_rules" | awk -f "$RULES_AWK") || pre_rc=$?
		fi
		if [ "$pre_rc" = 0 ] && [ -n "$pre_rules" ] && [ "$pre_rules" != "$expected_rules" ] &&
			[ "$orig_bypass" = 0 ] &&
			[ "$(printf '%s\n' "$expected_rules" | without_quic_gate)" != "$expected_rules" ] &&
			[ "$(printf '%s\n' "$pre_rules" | without_quic_gate)" = "$(printf '%s\n' "$expected_rules" | without_quic_gate)" ]; then
			# A previous safety removal may survive a failed baseline write. Only
			# this exact missing-gate difference can be reconciled after guard repair.
			baseline_ok=0; gate_recovery=1
		elif [ "$pre_rc" = 0 ] && [ -n "$pre_rules" ] && [ "$pre_rules" != "$expected_rules" ] &&
			[ "$orig_bypass" = 1 ] &&
			[ "$(printf '%s\n' "$expected_rules" | without_quic_gate)" = "$expected_rules" ] &&
			[ "$(printf '%s\n' "$pre_rules" | without_quic_gate)" = "$(printf '%s\n' "$expected_rules" | without_quic_gate)" ] &&
			[ -r "$txn_file" ]; then
			# Reverse double-failure recovery: only reconcile an uncommitted gate
			# insertion when our own owner/generation-bound transaction journal matches.
			IFS= read -r txn_line < "$txn_file" 2>/dev/null || txn_line=""
			txn_expect="gen=$O_GEN rev=$O_REV core_pid=${CORE_PID:-0} core_time=${CORE_TIME:-0} want=1"
			if [ "$txn_line" = "$txn_expect" ]; then
				baseline_ok=0; gate_recovery=1
			else
				baseline_ok=0; reason="rule_drift_abort(${reason})"
			fi
		elif [ "$pre_rc" != 0 ] || [ -z "$pre_rules" ] || [ "$pre_rules" != "$expected_rules" ]; then
			baseline_ok=0; reason="rule_drift_abort(${reason})"
		fi
	fi
	if [ "$orig_bypass" = unknown ]; then
		baseline_ok=0; reason="gate_query_failed(${reason})"
	fi

	# Repair owned filter rules from their saved policy before any RETURN can
	# expose forwarding. This is also required when already in prefer_tcp.
	quic_guard_present && guard_ok=1
	if [ "$guard_ok" = 1 ] && [ "$gate_recovery" = 1 ]; then
		if ( (umask 077; printf '%s\n' "$pre_rules" > "${RULES_FILE}.$$") && mv -f "${RULES_FILE}.$$" "$RULES_FILE" 2>/dev/null ); then
			rm -f "$txn_file" 2>/dev/null
			baseline_ok=1
		else
			rm -f "${RULES_FILE}.$$" 2>/dev/null
			reason="baseline_recovery_fail(${reason})"
		fi
	fi
	if [ "$guard_ok" != 1 ]; then
		new_state="probe_error"
		reason="guard_missing(${reason})"
		want_bypass=0
		[ "$orig_bypass" = 1 ] && safety_repair=1
	fi
	if [ "$baseline_ok" != 1 ]; then
		new_state="probe_error"
		# Revoking our own exact bypass is safe even when the broader baseline
		# cannot be trusted. Never insert a gate or absorb unrelated drift here.
		if [ "$safety_repair" = 1 ]; then
			set_udp443_bypass 0
			gate_rc=0
			mangle_has_udp443_return || gate_rc=$?
			if [ "$gate_rc" = 1 ]; then
				[ "$(printf '%s\n' "$expected_rules" | without_quic_gate)" = "$expected_rules" ] && rm -f "$txn_file" 2>/dev/null
			else
				reason="rule_toggle_fail(${reason})"
			fi
		fi
	elif [ "$has_bypass" != "$want_bypass" ]; then
		# Record the owner-bound gate intent before mutating mangle so a double
		# failure (baseline save + rollback) can be safely reconciled once healthy.
		(umask 077; printf 'gen=%s rev=%s core_pid=%s core_time=%s want=%s\n' \
			"$O_GEN" "$O_REV" "${CORE_PID:-0}" "${CORE_TIME:-0}" "$want_bypass" > "$txn_file") 2>/dev/null || :
		set_udp443_bypass "$want_bypass"
		gate_rc=0
		mangle_has_udp443_return || gate_rc=$?
		case "$gate_rc" in 0) has_bypass=1 ;; 1) has_bypass=0 ;; *) has_bypass=unknown ;; esac
		if [ "$has_bypass" != "$want_bypass" ]; then
			# Never restore an unsafe RETURN after guard loss.
			[ "$safety_repair" = 1 ] || set_udp443_bypass "$orig_bypass"
			rb_rc=0; mangle_has_udp443_return || rb_rc=$?
			if { [ "$orig_bypass" = 1 ] && [ "$rb_rc" = 0 ]; } || { [ "$orig_bypass" = 0 ] && [ "$rb_rc" = 1 ]; }; then
				rm -f "$txn_file" 2>/dev/null
			fi
			new_state="probe_error"; reason="rule_toggle_fail(${reason})"
		else
			post_rc=0
			raw_rules=$(iptables -t mangle -S 2>/dev/null) || post_rc=$?
			if [ "$post_rc" = 0 ]; then
				post_rules=$(printf '%s\n' "$raw_rules" | awk -f "$RULES_AWK") || post_rc=$?
			fi
			# Only our exact gate may change; unrelated drift is not a new baseline.
			if [ "$post_rc" != 0 ] || [ -z "$post_rules" ] ||
				[ "$(printf '%s\n' "$pre_rules" | without_quic_gate)" != "$(printf '%s\n' "$post_rules" | without_quic_gate)" ] ||
				! ( (umask 077; printf '%s\n' "$post_rules" > "${RULES_FILE}.$$") && mv -f "${RULES_FILE}.$$" "$RULES_FILE" 2>/dev/null ); then
				rm -f "${RULES_FILE}.$$" 2>/dev/null
				[ "$safety_repair" = 1 ] || set_udp443_bypass "$orig_bypass"
				rb_rc=0; mangle_has_udp443_return || rb_rc=$?
				if { [ "$orig_bypass" = 1 ] && [ "$rb_rc" = 0 ]; } || { [ "$orig_bypass" = 0 ] && [ "$rb_rc" = 1 ]; }; then
					rm -f "$txn_file" 2>/dev/null
				fi
				new_state="probe_error"; reason="baseline_save_fail(${reason})"
			else
				rm -f "$txn_file" 2>/dev/null
			fi
		fi
	else
		rm -f "$txn_file" 2>/dev/null
	fi

	# Publish what is verifiable now, not the requested policy. In particular a
	# retained gate without a working guard is unavailable, never "prefer_tcp".
	gate_rc=0
	mangle_has_udp443_return || gate_rc=$?
	case "$gate_rc" in
		0) if [ "$guard_ok" = 1 ]; then new_policy="prefer_tcp"; else new_policy="unavailable"; fi ;;
		1) new_policy="quic_allowed" ;;
		*) new_policy="unavailable"; new_state="probe_error"; reason="gate_query_failed(${reason})" ;;
	esac
	now_time=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
	dbus set ss_runtime_quic_policy="$new_policy" >/dev/null 2>&1 || publish_rc=1
	dbus set ss_runtime_quic_state="$new_state" >/dev/null 2>&1 || publish_rc=1
	dbus set ss_runtime_quic_meta="gen=$O_GEN rev=$O_REV state=$new_state policy=$new_policy target=${PROBE_TARGET:-none} ver=${PROBE_VER:-0} code=${PROBE_CODE:-0} ms=${PROBE_MS:-0} reason=$reason time=$now_time sample_up=$(monotonic_now) fail=$fail_n pass=$pass_n degraded=$degraded_flag ok_up=$ok_up" >/dev/null 2>&1 || publish_rc=1
	flock -u 6 2>/dev/null || :; exec 6>&-
	flock -u 8 2>/dev/null || :; exec 8>&-
	[ "$publish_rc" = 0 ] || exit 1
}

commit_non_path_error(){
	local err_class="$1" err_reason="$2" cur_up="$3"
	if [ "$prev_policy" = "quic_allowed" ] && [ "$prev_ok_up" -gt 0 ] &&
		[ "$cur_up" -ge "$prev_ok_up" ] && [ $((cur_up - prev_ok_up)) -le "$SAMPLE_TTL" ]; then
		commit_result "$err_class" "quic_allowed" "$err_reason" "$prev_fail" 0 "$prev_degraded" "$prev_ok_up"
	elif [ "$prev_policy" = "quic_allowed" ]; then
		commit_result "stale" "prefer_tcp" "ttl_expired(${err_reason})" "$prev_fail" 0 1 "$prev_ok_up"
	else
		commit_result "$err_class" "prefer_tcp" "$err_reason" "$prev_fail" 0 "$prev_degraded" "$prev_ok_up"
	fi
}

session_identity_ok || exit 0
if ! core_alive_ok; then
	PROBE_TARGET="core"; PROBE_VER="0"; PROBE_CODE="0"; PROBE_MS="0"
	commit_result "core_down" "prefer_tcp" "core_process_down" 2 0 1 0 1
	exit 0
fi

prev_meta=$(dbus get ss_runtime_quic_meta 2>/dev/null || :)
prev_gen=$(meta_field "$prev_meta" gen 2>/dev/null || :)
prev_rev=$(meta_field "$prev_meta" rev 2>/dev/null || :)
prev_policy="prefer_tcp"
prev_fail=0
prev_pass=0
prev_degraded=0
prev_ok_up=0
if [ "$prev_gen" = "$O_GEN" ] && [ "$prev_rev" = "$O_REV" ]; then
	prev_policy=$(meta_field "$prev_meta" policy 2>/dev/null || echo prefer_tcp)
	prev_fail=$(meta_field "$prev_meta" fail 2>/dev/null || echo 0)
	prev_pass=$(meta_field "$prev_meta" pass 2>/dev/null || echo 0)
	prev_degraded=$(meta_field "$prev_meta" degraded 2>/dev/null || echo 0)
	prev_ok_up=$(meta_field "$prev_meta" ok_up 2>/dev/null || echo 0)
fi
case "$prev_fail" in ''|*[!0-9]*) prev_fail=0 ;; esac
case "$prev_pass" in ''|*[!0-9]*) prev_pass=0 ;; esac
case "$prev_degraded" in 1) ;; *) prev_degraded=0 ;; esac
case "$prev_ok_up" in ''|*[!0-9]*) prev_ok_up=0 ;; esac

if ! select_h3_curl; then
	PROBE_TARGET="tool"; PROBE_VER="0"; PROBE_CODE="0"; PROBE_MS="0"
	commit_result "probe_error" "prefer_tcp" "no_http3_tool" "$prev_fail" 0 "$prev_degraded" "$prev_ok_up"
	exit 0
fi

now_up=$(monotonic_now)
round_rc=0
run_h3_round || round_rc=$?
if [ "$round_rc" = 0 ]; then
	pass_n=$((prev_pass + 1))
	if [ "$prev_degraded" = 1 ] && [ "$prev_policy" != "quic_allowed" ] && [ "$pass_n" -lt 2 ]; then
		commit_result "recovering" "prefer_tcp" "$PROBE_REASON" 0 "$pass_n" 1 "$now_up"
	else
		commit_result "passed" "quic_allowed" "$PROBE_REASON" 0 "$pass_n" 0 "$now_up"
	fi
	exit 0
fi
[ "$round_rc" = 2 ] && exit 0

if is_non_path_class "$PROBE_CLASS"; then
	commit_non_path_error "$PROBE_CLASS" "$PROBE_REASON" "$now_up"
	exit 0
fi

fail_n=$((prev_fail + 1))
if [ "$prev_policy" = "quic_allowed" ] && [ "$fail_n" -lt 2 ]; then
	if [ "$CONFIRM_DELAY" -gt 0 ]; then
		sleep "$CONFIRM_DELAY"
		confirm_rc=0
		run_h3_round || confirm_rc=$?
		if [ "$confirm_rc" = 0 ]; then
			now_up=$(monotonic_now)
			commit_result "passed" "quic_allowed" "confirmed(${PROBE_REASON})" 0 1 0 "$now_up"
			exit 0
		fi
		[ "$confirm_rc" = 2 ] && exit 0
		if is_non_path_class "$PROBE_CLASS"; then
			now_up=$(monotonic_now)
			commit_non_path_error "$PROBE_CLASS" "confirm(${PROBE_REASON})" "$now_up"
			exit 0
		fi
		fail_n=$((fail_n + 1))
	else
		commit_result "suspect" "quic_allowed" "$PROBE_REASON" "$fail_n" 0 0 "$prev_ok_up"
		exit 0
	fi
fi

if [ "$fail_n" -ge 2 ] || [ "$prev_policy" != "quic_allowed" ]; then
	commit_result "$PROBE_CLASS" "prefer_tcp" "$PROBE_REASON" "$fail_n" 0 1 "$prev_ok_up"
else
	commit_result "suspect" "quic_allowed" "$PROBE_REASON" "$fail_n" 0 0 "$prev_ok_up"
fi
exit 0
