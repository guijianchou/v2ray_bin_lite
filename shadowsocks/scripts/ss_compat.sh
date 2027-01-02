#!/bin/sh
# Firmware 380 helpers shared by installed scripts and the offline installer.
echo_date(){
	printf '【%s】: %s\n' "$(TZ=UTC-8 date '+%Y年%m月%d日 %X')" "$*"
}

# Updates always try local SOCKS 127.0.0.1:23456 first when available,
# retrying 3 times on transport errors before falling back to direct connection.
ss_update_proxy_wanted(){
	return 0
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

ss_url_is_github_api(){
	case "$1" in
		*://api.github.com/*|*/releases/latest|*/releases/latest\?*) return 0 ;;
		*) return 1 ;;
	esac
}

# Usage: ss_download_file OUTPUT URL [USE_PROXY] [USER_AGENT] [CONNECT_TIMEOUT] [MAX_TIME] [KSROOT] [RETRY]
# Pass OUTPUT='-' to write to stdout instead of -o.
# Always enforces -f (fail on HTTP >=400), -L (follow redirects), and --max-time even on firmware curl.
# Sets SS_CURL_RC, SS_CURL_HTTP_CODE, and SS_CURL_ERR_KIND (""|transport|github_api|github_http|other).
ss_download_file(){
	local output="$1" url="$2" use_proxy="${3:-0}" ua="${4:-}"
	local cto="${5:-15}" mto="${6:-300}" ksroot="${7:-/koolshare}" retry_opt="${8:-}" rc=0 http_code=""
	SS_CURL_RC=0
	SS_CURL_HTTP_CODE=""
	SS_CURL_ERR_KIND=""
	if [ -z "${CURL_BIN:-}" ]; then
		ss_select_curl "$ksroot" || { SS_CURL_RC=127; SS_CURL_ERR_KIND="other"; return 127; }
	fi
	if [ "$output" = "-" ]; then
		set -- --connect-timeout "$cto" --max-time "$mto" -f -L -sS
	else
		set -- --connect-timeout "$cto" --max-time "$mto" -f -L -sS -o "$output" -w '%{http_code}'
	fi
	[ -n "${CURL_CA_FILE:-}" ] && set -- "$@" --cacert "$CURL_CA_FILE"
	if [ "$use_proxy" = 1 ]; then
		set -- "$@" --socks5-hostname 127.0.0.1:23456
	fi
	if [ "$retry_opt" != "0" ] && { [ "$CURL_TOOL" = "ss-curl" ] || [ -n "${SS_CURL_BIN:-}" ]; }; then
		set -- "$@" --retry 2
	fi
	[ -n "$ua" ] && set -- "$@" -H "User-Agent: $ua"
	if [ "$output" = "-" ]; then
		"$CURL_BIN" "$@" "$url" || rc=$?
	else
		http_code=$("$CURL_BIN" "$@" "$url") || rc=$?
		http_code=$(printf '%s' "$http_code" | tr -d '\r\n' | sed 's/^[ 	]*//;s/[ 	]*$//')
		case "$http_code" in
			[0-9][0-9][0-9]) ;;
			*) http_code="" ;;
		esac
	fi
	SS_CURL_HTTP_CODE="$http_code"
	if [ "$rc" = 0 ]; then
		case "$http_code" in
			4[0-9][0-9]|5[0-9][0-9]) rc=22 ;;
		esac
	fi
	SS_CURL_RC="$rc"
	if [ "$rc" != 0 ]; then
		if [ "$output" != "-" ]; then
			rm -f "$output" >/dev/null 2>&1
		fi
		case "$http_code" in
			4[0-9][0-9]|5[0-9][0-9])
				if ss_url_is_github_api "$url"; then
					SS_CURL_ERR_KIND="github_api"
				else
					SS_CURL_ERR_KIND="github_http"
				fi
				;;
			000)
				SS_CURL_ERR_KIND="transport"
				;;
			*)
				if [ "$rc" = 22 ]; then
					if ss_url_is_github_api "$url"; then
						SS_CURL_ERR_KIND="github_api"
					else
						SS_CURL_ERR_KIND="github_http"
					fi
				elif ss_curl_is_transport_error "$rc"; then
					SS_CURL_ERR_KIND="transport"
				else
					SS_CURL_ERR_KIND="other"
				fi
				;;
		esac
	fi
	return "$rc"
}

# Usage: ss_fetch_proxy_first OUTPUT URL USE_PROXY USER_AGENT CONNECT_TIMEOUT MAX_TIME KSROOT [EVENT_CB]
# When USE_PROXY=1, tries up to SS_PROXY_RETRY_MAX (default 3) times through local SOCKS on
# transport errors, then falls back to direct connection once.
# Never retries or falls back to direct on GitHub API / HTTP errors (4xx/5xx).
ss_fetch_proxy_first(){
	local output="$1" url="$2" use_proxy="${3:-0}" ua="${4:-}"
	local cto="${5:-15}" mto="${6:-300}" ksroot="${7:-/koolshare}" cb="${8:-}"
	local max_tries="${SS_PROXY_RETRY_MAX:-3}" delay="${SS_PROXY_RETRY_DELAY:-1}" try=1 rc=0
	case "$max_tries" in ''|0*|*[!0-9]*) max_tries=3 ;; esac
	case "$delay" in ''|*[!0-9]*) delay=1 ;; esac
	SS_FETCH_USED_PROXY=0
	SS_FETCH_FALLBACK_DIRECT=0
	SS_FETCH_PROXY_TRIES=0
	if [ "$use_proxy" = 1 ]; then
		while [ "$try" -le "$max_tries" ]; do
			SS_FETCH_PROXY_TRIES="$try"
			[ -n "$cb" ] && "$cb" proxy_try "$try" "$max_tries" "$url"
			rc=0
			if ss_download_file "$output" "$url" 1 "$ua" "$cto" "$mto" "$ksroot" 0; then
				SS_FETCH_USED_PROXY=1
				return 0
			else
				rc=$?
			fi
			if [ "$SS_CURL_ERR_KIND" != "transport" ]; then
				SS_FETCH_USED_PROXY=1
				return "$rc"
			fi
			[ -n "$cb" ] && "$cb" proxy_fail "$try" "$max_tries" "$rc"
			try=$((try + 1))
			if [ "$try" -le "$max_tries" ] && [ "$delay" -gt 0 ]; then
				sleep "$delay"
			fi
		done
		if [ "${SS_UPDATE_NO_DIRECT_FALLBACK:-0}" = 1 ]; then
			SS_FETCH_USED_PROXY=1
			return "$rc"
		fi
		SS_FETCH_FALLBACK_DIRECT=1
		[ -n "$cb" ] && "$cb" direct_fallback "$rc" "$max_tries" "$url"
		rc=0
		ss_download_file "$output" "$url" 0 "$ua" "$cto" "$mto" "$ksroot" 0 || rc=$?
		return "$rc"
	fi
	[ -n "$cb" ] && "$cb" direct_only 0 0 "$url"
	rc=0
	ss_download_file "$output" "$url" 0 "$ua" "$cto" "$mto" "$ksroot" 0 || rc=$?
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

# Compare dotted numeric versions with Merlin versioncmp semantics:
# prints 1 when left < right, 0 when equal, -1 when left > right.
# Delegates to firmware versioncmp when present and falls back to POSIX awk on X7.2 ports lacking it.
ss_versioncmp(){
	if ss_has_cmd versioncmp; then
		versioncmp "$1" "$2"
		return $?
	fi
	awk -v a="${1:-0}" -v b="${2:-0}" 'BEGIN {
		sub(/^[vV]/, "", a); sub(/^[vV]/, "", b)
		sub(/[^0-9.].*$/, "", a); sub(/[^0-9.].*$/, "", b)
		na = split(a, pa, "."); nb = split(b, pb, ".")
		n = (na > nb ? na : nb)
		for (i = 1; i <= n; i++) {
			va = (i <= na && pa[i] != "" ? pa[i] + 0 : 0)
			vb = (i <= nb && pb[i] != "" ? pb[i] + 0 : 0)
			if (va < vb) { print 1; exit 0 }
			if (va > vb) { print -1; exit 0 }
		}
		print 0
	}'
}

