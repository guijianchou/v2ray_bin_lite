#!/bin/sh
# Firmware 380 helpers shared by installed scripts and the offline installer.
echo_date(){
	printf '【%s】: %s\n' "$(TZ=UTC-8 date '+%Y年%m月%d日 %X')" "$*"
}

# Unset or empty means the default: download updates through local SOCKS.
# Only an explicit 0 keeps the old direct-download behavior.
ss_update_proxy_wanted(){
	local value="${ss_basic_update_proxy-}"
	if [ -z "$value" ] && type dbus >/dev/null 2>&1; then
		value=$(dbus get ss_basic_update_proxy 2>/dev/null)
	fi
	[ "$value" != "0" ]
}

ss_update_proxy_ready(){
	type ss_tcp_listening >/dev/null 2>&1 && ss_tcp_listening 23456
}

# ash retains the parent's $$ in background jobs. Use procfs to obtain the PID
# of this shell before claiming the name, so live workers have disjoint names.
ss_private_dir(){
	local prefix="$1" attempt=0 path worker stat
	read -r worker stat < /proc/self/stat || return 1
	case "$worker" in ''|*[!0-9]*) return 1 ;; esac
	while [ "$attempt" -lt 128 ]; do
		path="$prefix.$worker.$attempt"
		if (umask 077 && mkdir "$path") 2>/dev/null; then
			printf '%s\n' "$path"
			return 0
		fi
		[ -e "$path" ] || [ -L "$path" ] || break
		attempt=$((attempt + 1))
	done
	printf '无法创建临时目录 %s\n' "$prefix" >&2
	return 1
}

# Firmware 380 provides md5sum (also used to validate the shipped rule lists).
# Return an error on a missing/failed applet or malformed output.
ss_content_md5(){
	local digest
	digest=$(md5sum) || return 1
	digest=${digest%% *}
	case "$digest" in *[!0-9a-f]*) return 1 ;; esac
	[ "${#digest}" -eq 32 ] || return 1
	printf '%s\n' "$digest"
}

# BusyBox 1.17 ash on Merlin 380 does not implement `command -v`.
# `type` is built into ash/dash/bash and works for both functions and PATH binaries.
ss_has_cmd(){
	[ -n "${1:-}" ] && type "$1" >/dev/null 2>&1
}

# Resolve an executable path purely via PATH walk (no `command -v` or `which`).
ss_find_bin(){
	local name="$1" old_ifs dir
	case "$name" in
		'') return 1 ;;
		*/*) [ -x "$name" ] && [ ! -d "$name" ] && { printf '%s\n' "$name"; return 0; }; return 1 ;;
	esac
	old_ifs="$IFS"
	IFS=:
	for dir in $PATH; do
		[ -n "$dir" ] || dir="."
		if [ -x "$dir/$name" ] && [ ! -d "$dir/$name" ]; then
			IFS="$old_ifs"
			printf '%s\n' "$dir/$name"
			return 0
		fi
	done
	IFS="$old_ifs"
	return 1
}
