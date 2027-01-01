#!/bin/sh
# Router-side plugin version check for guijianchou/v2ray_bin_lite.
# Tries local SOCKS 127.0.0.1:23456 first (3 retries on transport errors), then
# falls back to direct connection. Distinguishes GitHub API/HTTP errors (never
# falls back to direct) from network/connection errors.

KSROOT=${SS_UPDATE_KSROOT:-/koolshare}
LOCK_DIR=${SS_UPDATE_CHECK_LOCK:-/tmp/ss_update_check.lock}
TMP_PREFIX=${SS_UPDATE_CHECK_TMP:-/tmp/ss_update_check}
WORK_DIR=""

PATH="$KSROOT/bin:$KSROOT/scripts:/bin:/usr/bin:/sbin:/usr/sbin:$PATH"
export PATH

if [ -f "$KSROOT/scripts/base.sh" ]; then
	. "$KSROOT/scripts/base.sh"
fi
if [ -f "$(dirname "$0")/ss_compat.sh" ]; then
	. "$(dirname "$0")/ss_compat.sh"
elif [ -f "$KSROOT/scripts/ss_compat.sh" ]; then
	. "$KSROOT/scripts/ss_compat.sh"
fi
if [ -f "$(dirname "$0")/ss_socket.sh" ]; then
	. "$(dirname "$0")/ss_socket.sh"
elif [ -f "$KSROOT/scripts/ss_socket.sh" ]; then
	. "$KSROOT/scripts/ss_socket.sh"
fi

REQ_ID=""
if type dbus >/dev/null 2>&1; then
	REQ_ID=$(dbus get ss_update_check_req 2>/dev/null)
fi
case "$REQ_ID" in
	''|*[!0-9A-Za-z._-]*) REQ_ID="check-$$" ;;
esac

publish_state(){
	local kv="$1" now=""
	now=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
	if type dbus >/dev/null 2>&1; then
		dbus set "ss_runtime_update_check=v=1 req=$REQ_ID $kv time=$now" >/dev/null 2>&1
	fi
}

cleanup(){
	local rc=$?
	trap - EXIT HUP INT TERM
	[ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR" >/dev/null 2>&1
	rmdir "$LOCK_DIR" >/dev/null 2>&1
	if type dbus >/dev/null 2>&1 && [ "$(dbus get ss_update_check_req 2>/dev/null)" = "$REQ_ID" ]; then
		dbus remove ss_update_check_req >/dev/null 2>&1
	fi
	exit "$rc"
}

ss_parse_version(){
	local value
	value=$(printf '%s' "$1" | tr -d '\r' | sed -n '1p' | sed 's/^[ 	]*//;s/[ 	]*$//')
	value=${value#v}
	case "$value" in
		''|*[!0-9.]*|.*|*.) return 1 ;;
	esac
	printf '%s' "$value" | awk -F. '
		NF != 3 { exit 1 }
		$1 !~ /^(0|[1-9][0-9]{0,5})$/ { exit 1 }
		$2 !~ /^(0|[1-9][0-9]{0,5})$/ { exit 1 }
		$3 !~ /^(0|[1-9][0-9]{0,5})$/ { exit 1 }
		{ print $1 "." $2 "." $3 }
	'
}

# Return 0 if $1 > $2, 1 if equal, 2 if $1 < $2, 3 on parse error.
ss_compare_version(){
	local left right
	left=$(ss_parse_version "$1") || return 3
	right=$(ss_parse_version "$2") || return 3
	awk -v a="$left" -v b="$right" 'BEGIN {
		na = split(a, aa, "."); nb = split(b, bb, ".")
		for (i = 1; i <= 3; i++) {
			if (aa[i] + 0 > bb[i] + 0) exit 0
			if (aa[i] + 0 < bb[i] + 0) exit 2
		}
		exit 1
	}'
}

ss_read_local_version(){
	local value=""
	if [ -f "$KSROOT/ss/version" ]; then
		value=$(sed -n '1p' "$KSROOT/ss/version")
	fi
	if [ -z "$value" ] && type dbus >/dev/null 2>&1; then
		value=$(dbus get ss_basic_version_local 2>/dev/null)
	fi
	ss_parse_version "$value"
}

ss_json_string(){
	local file="$1" key="$2"
	if [ -x "$KSROOT/bin/jq" ]; then
		"$KSROOT/bin/jq" -r --arg key "$key" 'if type == "object" then (.[$key] // empty) else empty end' "$file" 2>/dev/null && return 0
	fi
	tr '\n' ' ' < "$file" | sed -n 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | sed -n '1p'
}

ss_json_bool_true(){
	local file="$1" key="$2"
	if [ -x "$KSROOT/bin/jq" ]; then
		"$KSROOT/bin/jq" -e --arg key "$key" 'type == "object" and .[$key] == true' "$file" >/dev/null 2>&1
		return $?
	fi
	tr '\n' ' ' < "$file" | grep -q "\"$key\"[[:space:]]*:[[:space:]]*true"
}

ss_json_is_object(){
	local file="$1"
	if [ -x "$KSROOT/bin/jq" ]; then
		"$KSROOT/bin/jq" -e 'type == "object"' "$file" >/dev/null 2>&1
		return $?
	fi
	tr '\n' ' ' < "$file" | grep -q '^[[:space:]]*{'
}

ss_release_find_assets(){
	local file="$1" version="$2"
	ASSET_NAME=""
	HAS_SHA=0
	if [ -x "$KSROOT/bin/jq" ]; then
		ASSET_NAME=$("$KSROOT/bin/jq" -r --arg v "$version" '
			(.assets // [])
			| map(select((.state // "uploaded") == "uploaded" and (.size // 1) > 0))
			| (map(select(.name == ("shadowsocks-" + $v + ".tar.gz")))[0].name
			   // map(select(.name == "shadowsocks.tar.gz"))[0].name
			   // empty)
		' "$file" 2>/dev/null)
		if [ -n "$ASSET_NAME" ]; then
			if "$KSROOT/bin/jq" -e --arg s "${ASSET_NAME}.sha256" '
				(.assets // []) | any((.state // "uploaded") == "uploaded" and (.size // 1) > 0 and .name == $s)
			' "$file" >/dev/null 2>&1; then
				HAS_SHA=1
			fi
		fi
		return 0
	fi
	if grep -q "\"name\"[[:space:]]*:[[:space:]]*\"shadowsocks-$version.tar.gz\"" "$file"; then
		ASSET_NAME="shadowsocks-$version.tar.gz"
	elif grep -q "\"name\"[[:space:]]*:[[:space:]]*\"shadowsocks.tar.gz\"" "$file"; then
		ASSET_NAME="shadowsocks.tar.gz"
	fi
	if [ -n "$ASSET_NAME" ] && grep -q "\"name\"[[:space:]]*:[[:space:]]*\"${ASSET_NAME}.sha256\"" "$file"; then
		HAS_SHA=1
	fi
	return 0
}

check_event(){
	local ev="$1" a="$2" b="$3"
	case "$ev" in
		proxy_try)
			publish_state "state=checking_proxy try=$a max=$b"
			;;
		direct_fallback)
			publish_state "state=fallback_direct try=$b max=$b"
			;;
		direct_only)
			publish_state "state=checking_direct"
			;;
	esac
}

current_via(){
	if [ "$DID_FALLBACK" = 1 ]; then
		printf 'fallback_direct'
	elif [ "$USE_PROXY" = 1 ]; then
		printf 'proxy'
	else
		printf 'direct'
	fi
}

evaluate_release_file(){
	local file="$1" repo_ver="${2:-}" tag="" rel_ver="" cmp_rc=0 via
	via=$(current_via)
	if ! ss_json_is_object "$file"; then
		publish_state "state=err_api local=$LOCAL_VER remote=${repo_ver:--} code=invalid_json via=$via"
		return 0
	fi
	tag=$(ss_json_string "$file" tag_name)
	case "$tag" in
		''|*[!0-9A-Za-z._-]*) tag="" ;;
	esac
	if [ -z "$tag" ]; then
		publish_state "state=err_api local=$LOCAL_VER remote=${repo_ver:--} code=invalid_json via=$via"
		return 0
	fi
	if ss_json_bool_true "$file" draft || ss_json_bool_true "$file" prerelease; then
		publish_state "state=no_release local=$LOCAL_VER remote=${repo_ver:--} release=- via=$via"
		return 0
	fi
	rel_ver=$(ss_parse_version "$tag") || {
		publish_state "state=err_api local=$LOCAL_VER remote=${repo_ver:--} code=invalid_version via=$via"
		return 0
	}
	ss_compare_version "$rel_ver" "$LOCAL_VER"
	cmp_rc=$?
	if [ "$cmp_rc" = 1 ]; then
		if [ -n "$repo_ver" ] && [ "$repo_ver" != "$rel_ver" ]; then
			publish_state "state=no_release local=$LOCAL_VER remote=$repo_ver release=$rel_ver via=$via"
		else
			publish_state "state=latest local=$LOCAL_VER remote=$rel_ver via=$via"
		fi
		return 0
	fi
	if [ "$cmp_rc" = 2 ]; then
		if [ -n "$repo_ver" ] && [ "$repo_ver" != "$rel_ver" ]; then
			publish_state "state=no_release local=$LOCAL_VER remote=$repo_ver release=$rel_ver via=$via"
		else
			publish_state "state=ahead local=$LOCAL_VER remote=$rel_ver via=$via"
		fi
		return 0
	fi
	if [ "$cmp_rc" != 0 ]; then
		publish_state "state=err_api local=$LOCAL_VER remote=${repo_ver:--} code=invalid_version via=$via"
		return 0
	fi
	ss_release_find_assets "$file" "$rel_ver"
	case "$ASSET_NAME" in
		*[!0-9A-Za-z._-]*) ASSET_NAME="" ;;
	esac
	if [ -n "$ASSET_NAME" ]; then
		publish_state "state=update_available local=$LOCAL_VER remote=${repo_ver:-$rel_ver} release=$rel_ver tag=$tag asset=$ASSET_NAME sha=$HAS_SHA via=$via"
	else
		publish_state "state=no_release local=$LOCAL_VER remote=${repo_ver:-$rel_ver} release=$rel_ver via=$via"
	fi
	return 0
}

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
	exit 0
fi
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

LOCAL_VER=$(ss_read_local_version) || {
	publish_state "state=err_local code=no_version"
	exit 0
}

if ! ss_select_curl "$KSROOT"; then
	publish_state "state=err_local local=$LOCAL_VER code=no_curl"
	exit 0
fi

WORK_DIR=$(ss_private_dir "$TMP_PREFIX") || {
	publish_state "state=err_local local=$LOCAL_VER code=tmp_failed"
	exit 0
}

VERSION_URL=${SS_UPDATE_VERSION_URL:-https://raw.githubusercontent.com/guijianchou/v2ray_bin_lite/main/shadowsocks/ss/version}
RELEASE_API=${SS_UPDATE_RELEASE_API:-https://api.github.com/repos/guijianchou/v2ray_bin_lite/releases/latest}

USE_PROXY=0
DID_FALLBACK=0
if ss_update_proxy_wanted && ss_update_proxy_ready; then
	USE_PROXY=1
fi

REMOTE_VER=""
VER_OK=0
VER_ERR_KIND=""
VER_HTTP=""
VER_RC=0

if ss_fetch_proxy_first "$WORK_DIR/version.txt" "$VERSION_URL" "$USE_PROXY" "v2ray_bin_lite-update-check" 8 15 "$KSROOT" check_event && [ -s "$WORK_DIR/version.txt" ]; then
	VER_OK=1
	if [ "$SS_FETCH_FALLBACK_DIRECT" = 1 ]; then
		USE_PROXY=0
		DID_FALLBACK=1
	fi
else
	VER_RC="$SS_CURL_RC"
	VER_HTTP="$SS_CURL_HTTP_CODE"
	VER_ERR_KIND="$SS_CURL_ERR_KIND"
	if [ "$SS_FETCH_FALLBACK_DIRECT" = 1 ]; then
		USE_PROXY=0
		DID_FALLBACK=1
	fi
fi

if [ "$VER_OK" = 1 ]; then
	REMOTE_VER=$(ss_parse_version "$(sed -n '1p' "$WORK_DIR/version.txt")") || {
		publish_state "state=err_github local=$LOCAL_VER code=invalid_version via=$(current_via)"
		exit 0
	}
	ss_compare_version "$REMOTE_VER" "$LOCAL_VER"
	cmp_rc=$?
	if [ "$cmp_rc" = 1 ]; then
		publish_state "state=latest local=$LOCAL_VER remote=$REMOTE_VER via=$(current_via)"
		exit 0
	fi
	if [ "$cmp_rc" = 2 ]; then
		publish_state "state=ahead local=$LOCAL_VER remote=$REMOTE_VER via=$(current_via)"
		exit 0
	fi
	# Newer version exists in repo; query GitHub Release API (same channel, no direct fallback on API error).
	if ss_fetch_proxy_first "$WORK_DIR/release.json" "$RELEASE_API" "$USE_PROXY" "v2ray_bin_lite-update-check" 8 15 "$KSROOT" check_event && [ -s "$WORK_DIR/release.json" ]; then
		if [ "$SS_FETCH_FALLBACK_DIRECT" = 1 ]; then
			USE_PROXY=0
			DID_FALLBACK=1
		fi
		evaluate_release_file "$WORK_DIR/release.json" "$REMOTE_VER"
		exit 0
	fi
	if [ "$SS_FETCH_FALLBACK_DIRECT" = 1 ]; then
		USE_PROXY=0
		DID_FALLBACK=1
	fi
	if [ "$SS_CURL_ERR_KIND" = "github_api" ]; then
		if [ "$SS_CURL_HTTP_CODE" = "404" ]; then
			publish_state "state=no_release local=$LOCAL_VER remote=$REMOTE_VER release=- via=$(current_via)"
		else
			publish_state "state=err_api local=$LOCAL_VER remote=$REMOTE_VER code=${SS_CURL_HTTP_CODE:-$SS_CURL_RC} via=$(current_via)"
		fi
	else
		publish_state "state=err_network local=$LOCAL_VER remote=$REMOTE_VER code=${SS_CURL_RC:-0} fallback=$DID_FALLBACK via=$(current_via)"
	fi
	exit 0
fi

# Version file failed: if HTTP error from GitHub (non-transport), do not switch to direct,
# but still query GitHub Release API over the same channel in case only raw.githubusercontent failed.
if [ "$VER_ERR_KIND" = "github_http" ]; then
	if ss_download_file "$WORK_DIR/release.json" "$RELEASE_API" "$USE_PROXY" "v2ray_bin_lite-update-check" 8 15 "$KSROOT" 0 && [ -s "$WORK_DIR/release.json" ]; then
		evaluate_release_file "$WORK_DIR/release.json" ""
		exit 0
	fi
	if [ "$SS_CURL_ERR_KIND" = "github_api" ]; then
		publish_state "state=err_api local=$LOCAL_VER remote=- code=${SS_CURL_HTTP_CODE:-$SS_CURL_RC} via=$(current_via)"
	else
		publish_state "state=err_github local=$LOCAL_VER code=${VER_HTTP:-$VER_RC} via=$(current_via)"
	fi
	exit 0
fi

# Transport failure on version.txt (already exhausted 3 proxy retries + direct fallback if proxy was up).
# Try Release API once via current channel (direct) in case only raw.githubusercontent was unreachable.
if ss_download_file "$WORK_DIR/release.json" "$RELEASE_API" "$USE_PROXY" "v2ray_bin_lite-update-check" 8 15 "$KSROOT" 0 && [ -s "$WORK_DIR/release.json" ]; then
	evaluate_release_file "$WORK_DIR/release.json" ""
	exit 0
fi
if [ "$SS_CURL_ERR_KIND" = "github_api" ]; then
	publish_state "state=err_api local=$LOCAL_VER remote=- code=${SS_CURL_HTTP_CODE:-$SS_CURL_RC} via=$(current_via)"
else
	publish_state "state=err_network local=$LOCAL_VER remote=- code=${VER_RC:-$SS_CURL_RC} fallback=$DID_FALLBACK via=$(current_via)"
fi
exit 0
