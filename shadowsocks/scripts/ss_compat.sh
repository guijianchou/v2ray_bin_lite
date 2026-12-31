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

# Select a TLS-capable curl binary shared by plugin, core, and rule updaters.
# Prefers SS_CURL_BIN (for offline tests), then bundled ss-curl (with built-in CA),
# then firmware curl with the shipped ca-bundle.crt.
ss_select_curl(){
	local ksroot="${1:-/koolshare}"
	CURL_BIN=""
	CURL_TOOL=""
	CURL_CA_FILE=""
	if [ -n "${SS_CURL_BIN:-}" ] && [ -x "$SS_CURL_BIN" ]; then
		CURL_BIN="$SS_CURL_BIN"
		CURL_TOOL=$(basename "$SS_CURL_BIN")
	elif [ -x "$ksroot/bin/ss-curl" ] && "$ksroot/bin/ss-curl" --version >/dev/null 2>&1; then
		CURL_BIN="$ksroot/bin/ss-curl"
		CURL_TOOL="ss-curl"
	elif type curl >/dev/null 2>&1; then
		CURL_BIN="curl"
		CURL_TOOL="curl"
		[ -r "$ksroot/ss/rules/ca-bundle.crt" ] && CURL_CA_FILE="$ksroot/ss/rules/ca-bundle.crt"
	else
		return 1
	fi
	return 0
}

# Return 0 for curl transport/proxy failures where a direct retry may succeed,
# excluding HTTP 4xx/5xx (rc=22) and local file/option errors.
ss_curl_is_transport_error(){
	case "$1" in
		5|6|7|28|35|52|56|97) return 0 ;;
		*) return 1 ;;
	esac
}

# Usage: ss_download_file OUTPUT URL [USE_PROXY] [USER_AGENT] [CONNECT_TIMEOUT] [MAX_TIME] [KSROOT]
# Pass OUTPUT='-' to write to stdout instead of -o.
# Always enforces -f (fail on HTTP >=400), -L (follow redirects), and --max-time even on firmware curl.
ss_download_file(){
	local output="$1" url="$2" use_proxy="${3:-0}" ua="${4:-}"
	local cto="${5:-15}" mto="${6:-300}" ksroot="${7:-/koolshare}" rc=0
	if [ -z "${CURL_BIN:-}" ]; then
		ss_select_curl "$ksroot" || return 127
	fi
	if [ "$output" = "-" ]; then
		set -- --connect-timeout "$cto" --max-time "$mto" -f -L -sS
	else
		set -- --connect-timeout "$cto" --max-time "$mto" -f -L -sS -o "$output"
	fi
	[ -n "${CURL_CA_FILE:-}" ] && set -- "$@" --cacert "$CURL_CA_FILE"
	if [ "$use_proxy" = 1 ]; then
		set -- "$@" --socks5-hostname 127.0.0.1:23456
	fi
	if [ "$CURL_TOOL" = "ss-curl" ] || [ -n "${SS_CURL_BIN:-}" ]; then
		set -- "$@" --retry 2
	fi
	[ -n "$ua" ] && set -- "$@" -H "User-Agent: $ua"
	"$CURL_BIN" "$@" "$url" || rc=$?
	if [ "$rc" != 0 ] && [ "$output" != "-" ]; then
		rm -f "$output" >/dev/null 2>&1
	fi
	return "$rc"
}

# Emit a structured tool exit marker before Merlin's XU6J03M6 terminator so the UI
# can distinguish failed tool actions from successful ones without breaking legacy parsers.
ss_tool_emit_exit(){
	local rc="${1:-0}"
	case "$rc" in ''|*[!0-9]*) rc=1 ;; esac
	printf 'SS_TOOL_END %s\n' "$rc"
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
