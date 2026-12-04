#!/bin/sh
# Probe router egress. Startup and cron share one worker; only publication takes
# the lifecycle lock so slow HTTPS requests do not hold up stop or node changes.
PATH=/koolshare/bin:/koolshare/scripts:$PATH
export PATH
scripts=$(dirname "$0")
. "$scripts/ss_compat.sh"
. "$scripts/ss_dns.sh"
. "$scripts/ss_egress_socks.sh"

valid_generation(){
	case "$1" in ''|*[!0-9-]*|-*|*-|*-*-*) return 1 ;; *-*) [ "${#1}" -le 32 ] ;; *) return 1 ;; esac
}

CURL_BIN="curl"
CURL_TOOL="curl"
CURL_CA_FILE=""
select_curl(){
	local cand="" ca_default="${SS_CA_BUNDLE:-/koolshare/ss/rules/ca-bundle.crt}"
	if [ -n "${SS_CURL_BIN:-}" ] && [ -x "$SS_CURL_BIN" ]; then
		CURL_BIN="$SS_CURL_BIN"
		CURL_TOOL=$(basename "$SS_CURL_BIN")
		[ -n "${SS_CA_BUNDLE:-}" ] && [ -r "$SS_CA_BUNDLE" ] && CURL_CA_FILE="$SS_CA_BUNDLE"
		return 0
	fi
	cand=$(ss_find_bin ss-curl 2>/dev/null)
	if [ -n "$cand" ] && [ -x "$cand" ] && "$cand" --version >/dev/null 2>&1; then
		CURL_BIN="$cand"
		CURL_TOOL="ss-curl"
		# ss-curl embeds a modern CA bundle; only override when explicitly requested.
		[ -n "${SS_CA_BUNDLE:-}" ] && [ -r "$SS_CA_BUNDLE" ] && CURL_CA_FILE="$SS_CA_BUNDLE"
		return 0
	fi
	CURL_BIN="curl"
	CURL_TOOL="curl"
	[ -r "$ca_default" ] && CURL_CA_FILE="$ca_default"
	return 0
}

fetch_ip_body(){
	local path="$1" url="$2" status="" rc=0
	shift 2
	LAST_CURL_RC=0
	LAST_HTTP_CODE=""
	if [ -n "$CURL_CA_FILE" ]; then
		status=$("$CURL_BIN" -q -4 -fsS --proto '=https' --connect-timeout 5 --max-time 8 \
			--max-filesize 16384 --cacert "$CURL_CA_FILE" "$@" -o "$path" -w '%{http_code}' "$url" 2>/dev/null) || rc=$?
	else
		status=$("$CURL_BIN" -q -4 -fsS --proto '=https' --connect-timeout 5 --max-time 8 \
			--max-filesize 16384 "$@" -o "$path" -w '%{http_code}' "$url" 2>/dev/null) || rc=$?
	fi
	LAST_CURL_RC="$rc"
	LAST_HTTP_CODE="$status"
	[ "$rc" = 0 ] && [ "$status" = 200 ]
}

classify_fetch_error(){
	local label="$1"
	case "$LAST_HTTP_CODE" in
		[1-5][0-9][0-9])
			[ "$LAST_HTTP_CODE" != "200" ] && { printf '%s:http_%s' "$label" "$LAST_HTTP_CODE"; return 0; }
			;;
	esac
	case "$LAST_CURL_RC" in
		6)  printf '%s:curl_6_dns' "$label" ;;
		7)  printf '%s:curl_7_connect' "$label" ;;
		28) printf '%s:curl_28_timeout' "$label" ;;
		35) printf '%s:curl_35_tls' "$label" ;;
		51) printf '%s:curl_51_peer' "$label" ;;
		60) printf '%s:curl_60_ca' "$label" ;;
		*)  printf '%s:curl_%s' "$label" "${LAST_CURL_RC:-1}" ;;
	esac
}

domestic_ip(){
	local ip err1="" err2=""
	if fetch_ip_body "$work/domestic" 'https://api.bilibili.com/x/web-interface/zone' --noproxy '*'; then
		ip=$(jq -er '.data.addr | strings' "$work/domestic" 2>/dev/null) && ss_dns_valid_ipv4 "$ip" && {
			printf 'bilibili:ok\n' > "$work/cn.reason"
			printf '%s\n' "$ip"; return 0;
		}
		err1="bilibili:parse_ip"
	else
		err1=$(classify_fetch_error bilibili)
	fi
	if fetch_ip_body "$work/domestic" 'https://whois.pconline.com.cn/ipJson.jsp?json=true' --noproxy '*'; then
		ip=$(jq -er '.ip | strings' "$work/domestic" 2>/dev/null) && ss_dns_valid_ipv4 "$ip" && {
			printf 'pconline:ok\n' > "$work/cn.reason"
			printf '%s\n' "$ip"; return 0;
		}
		err2="pconline:parse_ip"
	else
		err2=$(classify_fetch_error pconline)
	fi
	printf '%s+%s\n' "$err1" "$err2" > "$work/cn.reason"
	return 1
}

trace_ip(){
	local url="$1" label="$2" allow_remote_dns="${3:-0}" ip loc
	# Local -4 name resolution makes the SOCKS5 CONNECT destination IPv4 too.
	# An empty no-proxy list forces even a NO_PROXY=* environment through SOCKS.
	ss_egress_socks_alive || { printf '%s:socks_owner\n' "$label" > "$work/fg.reason"; return 1; }
	if ! fetch_ip_body "$work/trace" "$url" --noproxy '' --socks5 "127.0.0.1:$SS_EGRESS_SOCKS_PORT"; then
		# If local DNS/connect fails on the named host (e.g. dnsmasq still restarting
		# or GFWList domestic DNS), retry once via SOCKS5 remote resolution while still
		# requiring a valid IPv4 trace response matching 1.1.1.1.
		if [ "$allow_remote_dns" = "1" ] && { [ "$LAST_CURL_RC" = 6 ] || [ "$LAST_CURL_RC" = 7 ] || [ "$LAST_CURL_RC" = 28 ]; }; then
			ss_egress_socks_alive || { printf '%s:socks_owner\n' "$label" > "$work/fg.reason"; return 1; }
			if ! fetch_ip_body "$work/trace" "$url" --noproxy '' --socks5-hostname "127.0.0.1:$SS_EGRESS_SOCKS_PORT"; then
				printf '%s\n' "$(classify_fetch_error "$label")" > "$work/fg.reason"
				return 1
			fi
		else
			printf '%s\n' "$(classify_fetch_error "$label")" > "$work/fg.reason"
			return 1
		fi
	fi
	ss_egress_socks_alive || { printf '%s:socks_owner\n' "$label" > "$work/fg.reason"; return 1; }
	ip=$(awk '/^ip=/{sub(/^ip=/,"");sub(/\r$/,"");print; n++} END{exit n!=1}' "$work/trace") || {
		printf '%s:parse_ip\n' "$label" > "$work/fg.reason"; return 1;
	}
	if ! ss_dns_valid_ipv4 "$ip"; then
		case "$ip" in
			*:*) printf '%s:ipv6_only\n' "$label" > "$work/fg.reason" ;;
			*)   printf '%s:invalid_ip\n' "$label" > "$work/fg.reason" ;;
		esac
		return 1
	fi
	loc=$(awk '/^loc=/{sub(/^loc=/,"");sub(/\r$/,""); if ($0 ~ /^[A-Z][A-Z]$/) print; n++} END{exit n>1}' "$work/trace") || {
		printf '%s:parse_loc\n' "$label" > "$work/fg.reason"; return 1;
	}
	printf '%s %s\n' "$ip" "${loc:--}"
}

foreign_ip(){
	local first second first_ip second_ip first_loc second_loc
	first=$(trace_ip 'https://1.1.1.1/cdn-cgi/trace' '1.1.1.1' 0) || return 1
	second=$(trace_ip 'https://www.cloudflare.com/cdn-cgi/trace' 'cloudflare' 1) || return 1
	first_ip=${first% *}; second_ip=${second% *}
	first_loc=${first#* }; second_loc=${second#* }
	if [ "$first_ip" != "$second_ip" ]; then
		printf 'dual:ip_mismatch\n' > "$work/fg.reason"
		return 1
	fi
	if [ "$first_loc" != - ] && [ "$second_loc" != - ] && [ "$first_loc" != "$second_loc" ]; then
		printf 'dual:loc_mismatch\n' > "$work/fg.reason"
		return 1
	fi
	printf 'dual:ok\n' > "$work/fg.reason"
	printf '%s\n' "$first_ip"
}

meta_field(){
	local meta="$1" key="$2" tok
	for tok in $meta; do
		case "$tok" in
			"${key}="*) printf '%s\n' "${tok#*=}"; return 0 ;;
		esac
	done
	return 1
}

transient_foreign_failure(){
	case "$1" in
		*:curl_6_*|*:curl_7_*|*:curl_28_*|*:curl_35_*|*:curl_52|*:curl_56) return 0 ;;
		*) return 1 ;;
	esac
}

current=$(dbus get ss_runtime_exit_generation) || exit 1
generation=${1:-$current}
valid_generation "$generation" && [ "$generation" = "$current" ] || exit 0
exec 7>/var/lock/koolss-exit-ip.lock || exit 1
flock -n 7 || exit 0
work=$(ss_private_dir /tmp/ss-exit-ip) || exit 1
trap 'ss_egress_close_socks; rm -rf "$work"' EXIT
trap 'exit 1' INT HUP TERM
select_curl
while valid_generation "$generation"; do
	current=$(dbus get ss_runtime_exit_generation) || exit 1
	[ "$current" = "$generation" ] || { generation=$current; continue; }
	rm -f "$work/cn" "$work/cn.reason" "$work/fg.reason"
	domestic_ip > "$work/cn" & domestic_pid=$!
	foreign=-
	if ss_egress_open_socks "$work"; then
		foreign=$(foreign_ip) || foreign=-
		if [ "$foreign" = - ]; then
			IFS= read -r fg_reason < "$work/fg.reason" 2>/dev/null || fg_reason="probe_fail"
			# Bounded single cold-start retry for transient transport errors on unconfirmed generation.
			retry_delay="${SS_EXIT_RETRY_DELAY:-1}"
			case "$retry_delay" in ''|*[!0-9]*) retry_delay=0 ;; esac
			if [ "$retry_delay" -gt 0 ] && transient_foreign_failure "$fg_reason"; then
				prev_peek=$(dbus get ss_runtime_exit_snapshot 2>/dev/null || :)
				if [ "$(meta_field "$prev_peek" gen 2>/dev/null)" != "$generation" ] || ! ss_dns_valid_ipv4 "$(meta_field "$prev_peek" fg_ip 2>/dev/null)"; then
					sleep "$retry_delay"
					current=$(dbus get ss_runtime_exit_generation 2>/dev/null) || current=""
					if [ "$current" = "$generation" ] && ss_egress_socks_alive; then
						foreign=$(foreign_ip) || foreign=-
					fi
				fi
			fi
		fi
	else
		printf 'socks:open_fail\n' > "$work/fg.reason"
	fi
	ss_egress_close_socks
	if wait "$domestic_pid" && IFS= read -r domestic < "$work/cn"; then :; else domestic=-; fi
	IFS= read -r cn_reason < "$work/cn.reason" 2>/dev/null || cn_reason="cn:unknown"
	IFS= read -r fg_reason < "$work/fg.reason" 2>/dev/null || fg_reason="fg:unknown"
	exec 8>/var/lock/koolss.lock || exit 1
	flock -x 8 || exit 1
	current=$(dbus get ss_runtime_exit_generation) || exit 1
	if [ "$generation" = "$current" ]; then
		# One DBus value is the authority for both addresses and their evidence.
		# Legacy fields remain output-only compatibility mirrors, never a mixed input snapshot.
		prev_snapshot=$(dbus get ss_runtime_exit_snapshot 2>/dev/null || :)
		prev_report=""; prev_meta=""
		prev_gen=""; prev_cn=""; prev_fg=""
		if [ "$(meta_field "$prev_snapshot" v 2>/dev/null)" = 1 ]; then
			prev_meta="$prev_snapshot"
			prev_gen=$(meta_field "$prev_snapshot" gen 2>/dev/null || :)
			prev_cn=$(meta_field "$prev_snapshot" cn_ip 2>/dev/null || :)
			prev_fg=$(meta_field "$prev_snapshot" fg_ip 2>/dev/null || :)
			prev_report="$prev_gen $prev_cn $prev_fg"
		fi
		prev_meta_gen=$(meta_field "$prev_meta" gen 2>/dev/null || :)
		prev_fg_fail=0
		if [ "$prev_meta_gen" = "$generation" ]; then
			prev_fg_fail=$(meta_field "$prev_meta" fg_fail 2>/dev/null || echo 0)
		fi
		case "$prev_fg_fail" in ''|*[!0-9]*) prev_fg_fail=0 ;; esac

		# PluginPing-inspired failure streak tolerance (proxy path only): within the
		# SAME generation, keep an already confirmed foreign IPv4 across 1-2 transient
		# remote probe failures; clear immediately on local SOCKS/owner failure or an
		# explicit mismatch verdict, and clear on the 3rd consecutive failure. Never
		# carry IPs across generation changes.
		buffered=0
		if ss_dns_valid_ipv4 "$foreign"; then
			fg_fail=0
		elif [ "$prev_gen" = "$generation" ] && ss_dns_valid_ipv4 "$prev_fg"; then
			case "$fg_reason" in
				socks:*|*:socks_owner|dual:ip_mismatch|dual:loc_mismatch)
					fg_fail=0
					;;
				*)
					fg_fail=$((prev_fg_fail + 1))
					if [ "$fg_fail" -lt 3 ]; then
						foreign="$prev_fg"
						fg_reason="cached(${fg_reason})"
						buffered=1
					fi
					;;
			esac
		else
			fg_fail=0
		fi

		now_time=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
		meta="gen=$generation time=$now_time tool=$CURL_TOOL cn=$cn_reason fg=$fg_reason fg_fail=$fg_fail"
		result=0
		# Keep the prior meta-write failure contract for compatibility consumers.
		# Modern consumers read only the single authoritative value committed below.
		if ! dbus set "ss_runtime_exit_meta=$meta" >/dev/null 2>&1; then
			result=1
			if [ "$buffered" = "1" ]; then foreign=-; fi
		fi
		report="$generation $domestic $foreign"
		snapshot="v=1 cn_ip=$domestic fg_ip=$foreign $meta"
		if ! dbus set "ss_runtime_exit_snapshot=$snapshot" >/dev/null 2>&1; then
			# Invalidate the old authority if publication failed; never silently retain
			# an old good address after a hard verdict or an unrecorded failure streak.
			dbus set "ss_runtime_exit_report=$generation $domestic -" >/dev/null 2>&1 || :
			dbus remove ss_runtime_exit_snapshot >/dev/null 2>&1 || :
			exit 1
		fi
		if [ "$prev_report" != "$report" ]; then
			dbus set "ss_runtime_exit_report=$report" || result=$?
		fi
		# Allow the next apply to launch its probe when it acquires the lifecycle lock.
		exec 7>&-
		exit "$result"
	fi
	valid_generation "$current" || { exec 7>&-; exit 0; }
	# A new generation's launch may have found our worker busy. Service that
	# request as soon as the old, bounded requests have finished.
	exec 8>&-
	generation=$current
done
