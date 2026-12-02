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

fetch_ip_body(){
	local path="$1" url="$2" status
	shift 2
	status=$(curl -q -4 -fsS --proto '=https' --connect-timeout 3 --max-time 6 \
		--max-filesize 16384 "$@" -o "$path" -w '%{http_code}' "$url" 2>/dev/null) || return 1
	[ "$status" = 200 ]
}

domestic_ip(){
	local ip
	if fetch_ip_body "$work/domestic" 'https://api.bilibili.com/x/web-interface/zone' --noproxy '*'; then
		ip=$(jq -er '.data.addr | strings' "$work/domestic" 2>/dev/null) && ss_dns_valid_ipv4 "$ip" && {
			printf '%s\n' "$ip"; return 0;
		}
	fi
	fetch_ip_body "$work/domestic" 'https://whois.pconline.com.cn/ipJson.jsp?json=true' --noproxy '*' || return 1
	ip=$(jq -er '.ip | strings' "$work/domestic" 2>/dev/null) && ss_dns_valid_ipv4 "$ip" || return 1
	printf '%s\n' "$ip"
}

trace_ip(){
	local ip loc
	# Local -4 name resolution makes the SOCKS5 CONNECT destination IPv4 too.
	# An empty no-proxy list forces even a NO_PROXY=* environment through SOCKS.
	ss_egress_socks_alive || return 1
	fetch_ip_body "$work/trace" "$1" --noproxy '' --socks5 "127.0.0.1:$SS_EGRESS_SOCKS_PORT" || return 1
	ss_egress_socks_alive || return 1
	ip=$(awk '/^ip=/{sub(/^ip=/,"");sub(/\r$/,"");print; n++} END{exit n!=1}' "$work/trace") || return 1
	ss_dns_valid_ipv4 "$ip" || return 1
	loc=$(awk '/^loc=/{sub(/^loc=/,"");sub(/\r$/,""); if ($0 ~ /^[A-Z][A-Z]$/) print; n++} END{exit n>1}' "$work/trace") || return 1
	printf '%s %s\n' "$ip" "${loc:--}"
}

foreign_ip(){
	local first second first_ip second_ip first_loc second_loc
	first=$(trace_ip 'https://1.1.1.1/cdn-cgi/trace') || return 1
	second=$(trace_ip 'https://www.cloudflare.com/cdn-cgi/trace') || return 1
	first_ip=${first% *}; second_ip=${second% *}
	first_loc=${first#* }; second_loc=${second#* }
	[ "$first_ip" = "$second_ip" ] || return 1
	[ "$first_loc" = - ] || [ "$second_loc" = - ] || [ "$first_loc" = "$second_loc" ] || return 1
	printf '%s\n' "$first_ip"
}

current=$(dbus get ss_runtime_exit_generation) || exit 1
generation=${1:-$current}
valid_generation "$generation" && [ "$generation" = "$current" ] || exit 0
exec 7>/var/lock/koolss-exit-ip.lock || exit 1
flock -n 7 || exit 0
work=$(ss_private_dir /tmp/ss-exit-ip) || exit 1
trap 'ss_egress_close_socks; rm -rf "$work"' EXIT
trap 'exit 1' INT HUP TERM
while valid_generation "$generation"; do
	current=$(dbus get ss_runtime_exit_generation) || exit 1
	[ "$current" = "$generation" ] || { generation=$current; continue; }
	domestic_ip > "$work/cn" & domestic_pid=$!
	foreign=-
	if ss_egress_open_socks "$work"; then
		foreign=$(foreign_ip) || foreign=-
	fi
	ss_egress_close_socks
	if wait "$domestic_pid" && IFS= read -r domestic < "$work/cn"; then :; else domestic=-; fi
	exec 8>/var/lock/koolss.lock || exit 1
	flock -x 8 || exit 1
	current=$(dbus get ss_runtime_exit_generation) || exit 1
	if [ "$generation" = "$current" ]; then
		report="$generation $domestic $foreign"
		result=0
		if [ "$(dbus get ss_runtime_exit_report)" != "$report" ]; then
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
