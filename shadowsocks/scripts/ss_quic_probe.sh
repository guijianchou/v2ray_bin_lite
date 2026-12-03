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
if command -v flock >/dev/null 2>&1 && ( : >> "$LOCK_FILE" ) 2>/dev/null; then
	exec 7>> "$LOCK_FILE"
	flock -n 7 || exit 0
fi

work=$(ss_private_dir /tmp/ss-quic-probe) || exit 1
trap 'ss_egress_close_socks; rm -rf "$work"' EXIT
trap 'exit 1' INT HUP TERM

identity_ok(){
	local tok
	[ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ] || return 1
	[ "$(dbus get ss_runtime_exit_generation 2>/dev/null)" = "$O_GEN" ] || return 1
	[ "$(dbus get ss_runtime_config_revision 2>/dev/null)" = "$O_REV" ] || return 1
	tok=$(dbus get ss_runtime_udp_token 2>/dev/null)
	case "$tok" in rebuilding-*) return 1 ;; esac
	[ "$(ss_process_start_time "$CORE_PID")" = "$CORE_TIME" ] || return 1
	ss_process_ports_ready "$CORE_PID" "" "$TPROXY_PORT $PORT1 $PORT2" || return 1
	return 0
}

select_h3_curl(){
	local cand="" ver=""
	QUIC_CURL=""
	if [ -n "${SS_QUIC_CURL_BIN:-}" ] && [ -x "$SS_QUIC_CURL_BIN" ]; then
		cand="$SS_QUIC_CURL_BIN"
	else
		cand=$(command -v ss-curl 2>/dev/null || :)
		[ -n "$cand" ] || cand=$(command -v curl 2>/dev/null || :)
	fi
	[ -n "$cand" ] && [ -x "$cand" ] || return 1
	ver=$("$cand" --version 2>/dev/null) || return 1
	printf '%s\n' "$ver" | grep -q 'HTTP3' || return 1
	QUIC_CURL="$cand"
	return 0
}

mangle_has_udp443_return(){
	iptables -t mangle -S SHADOWSOCKS 2>/dev/null | awk '
		$1 == "-A" && $2 == "SHADOWSOCKS" {
			p=0; d=0; r=0
			for (i=3; i<=NF; i++) {
				if ($i == "-p" && $(i+1) == "udp") p=1
				if ($i == "--dport" && $(i+1) == "443") d=1
				if ($i == "-j" && $(i+1) == "RETURN") r=1
			}
			if (p && d && r) { found=1; exit }
		}
		END { exit !found }
	'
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
		2|3)  PROBE_CLASS="probe_error"; PROBE_REASON="${label}:curl_${rc}_unsupported" ;;
		60)   PROBE_CLASS="probe_error"; PROBE_REASON="${label}:curl_60_ca" ;;
		51)   PROBE_CLASS="probe_error"; PROBE_REASON="${label}:curl_51_peer" ;;
		28)   PROBE_CLASS="path_failed"; PROBE_REASON="${label}:curl_28_timeout" ;;
		7)    PROBE_CLASS="path_failed"; PROBE_REASON="${label}:curl_7_connect" ;;
		35)   PROBE_CLASS="path_failed"; PROBE_REASON="${label}:curl_35_tls" ;;
		*)    PROBE_CLASS="path_failed"; PROBE_REASON="${label}:curl_${rc}" ;;
	esac
	return 1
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
	if [ "$c1" = "probe_error" ] && [ "$c2" = "probe_error" ]; then
		PROBE_CLASS="probe_error"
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

commit_result(){
	local new_state="$1" new_policy="$2" reason="$3" fail_n="$4" pass_n="$5" degraded_flag="$6" ok_up="$7"
	local l_locked=0 s_locked=0 has_bypass=0 want_bypass=1 pre_rules="" expected_rules="" post_rules="" now_time=""
	if ! ( : >> "$LIFECYCLE_LOCK" ) 2>/dev/null; then LIFECYCLE_LOCK="/tmp/koolss.lock"; fi
	if ! ( : >> "$STATE_LOCK" ) 2>/dev/null; then STATE_LOCK="/tmp/koolss_udp_state.lock"; fi
	if command -v flock >/dev/null 2>&1; then
		exec 8>> "$LIFECYCLE_LOCK"
		flock -x 8 2>/dev/null && l_locked=1
		exec 6>> "$STATE_LOCK"
		flock -x 6 2>/dev/null && s_locked=1
	fi
	if ! identity_ok; then
		[ "$s_locked" = 1 ] && { flock -u 6 2>/dev/null || :; exec 6>&-; }
		[ "$l_locked" = 1 ] && { flock -u 8 2>/dev/null || :; exec 8>&-; }
		exit 0
	fi
	[ "$new_policy" = "quic_allowed" ] && want_bypass=0 || want_bypass=1
	mangle_has_udp443_return && has_bypass=1 || has_bypass=0
	if [ "$has_bypass" != "$want_bypass" ]; then
		if [ -s "$RULES_FILE" ] && [ -r "$RULES_AWK" ]; then
			pre_rules=$(iptables -t mangle -S 2>/dev/null | awk -f "$RULES_AWK")
			expected_rules=$(cat "$RULES_FILE" 2>/dev/null)
		fi
		if [ -n "$expected_rules" ] && [ "$pre_rules" != "$expected_rules" ]; then
			# Never bless externally drifted mangle rules as a valid new baseline.
			[ "$has_bypass" = 0 ] && new_policy="quic_allowed" || new_policy="prefer_tcp"
			reason="rule_drift_abort(${reason})"
		else
			if [ "$want_bypass" = 1 ]; then
				iptables -t mangle -I SHADOWSOCKS 2 -p udp --dport 443 -j RETURN >/dev/null 2>&1 || :
			else
				local del_n=0
				while [ "$del_n" -lt 16 ] && iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN >/dev/null 2>&1; do
					del_n=$((del_n + 1))
				done
			fi
			mangle_has_udp443_return && has_bypass=1 || has_bypass=0
			if [ "$has_bypass" != "$want_bypass" ]; then
				[ "$has_bypass" = 0 ] && new_policy="quic_allowed" || new_policy="prefer_tcp"
				reason="rule_toggle_fail(${reason})"
			elif [ -r "$RULES_AWK" ]; then
				if post_rules=$(iptables -t mangle -S 2>/dev/null | awk -f "$RULES_AWK") && [ -n "$post_rules" ]; then
					(umask 077; printf '%s\n' "$post_rules" > "${RULES_FILE}.$$") && mv -f "${RULES_FILE}.$$" "$RULES_FILE" 2>/dev/null || rm -f "${RULES_FILE}.$$"
				fi
			fi
		fi
	fi
	now_time=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
	dbus set ss_runtime_quic_policy="$new_policy" >/dev/null 2>&1
	dbus set ss_runtime_quic_state="$new_state" >/dev/null 2>&1
	dbus set ss_runtime_quic_meta="gen=$O_GEN rev=$O_REV state=$new_state policy=$new_policy target=${PROBE_TARGET:-none} ver=${PROBE_VER:-0} code=${PROBE_CODE:-0} ms=${PROBE_MS:-0} reason=$reason time=$now_time fail=$fail_n pass=$pass_n degraded=$degraded_flag ok_up=$ok_up" >/dev/null 2>&1
	[ "$s_locked" = 1 ] && { flock -u 6 2>/dev/null || :; exec 6>&-; }
	[ "$l_locked" = 1 ] && { flock -u 8 2>/dev/null || :; exec 8>&-; }
}

identity_ok || exit 0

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

if [ "$PROBE_CLASS" = "probe_error" ]; then
	if [ "$prev_policy" = "quic_allowed" ] && [ "$prev_ok_up" -gt 0 ] &&
		[ "$now_up" -ge "$prev_ok_up" ] && [ $((now_up - prev_ok_up)) -le "$SAMPLE_TTL" ]; then
		commit_result "probe_error" "quic_allowed" "$PROBE_REASON" "$prev_fail" 0 "$prev_degraded" "$prev_ok_up"
	elif [ "$prev_policy" = "quic_allowed" ]; then
		commit_result "stale" "prefer_tcp" "ttl_expired(${PROBE_REASON})" "$prev_fail" 0 1 "$prev_ok_up"
	else
		commit_result "probe_error" "prefer_tcp" "$PROBE_REASON" "$prev_fail" 0 "$prev_degraded" "$prev_ok_up"
	fi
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
