#!/bin/sh
# Online plugin update for guijianchou/v2ray_bin_lite.
# Downloads this project's GitHub release, verifies SHA-256, then runs install.sh.
# Only this repository's GitHub releases are used as the package source.

KSROOT=${SS_UPDATE_KSROOT:-/koolshare}
EXTRACT_ROOT=${SS_UPDATE_EXTRACT_ROOT:-/tmp}
LOG_DIR=${SS_UPDATE_LOG_DIR:-/tmp/upload}
LOG_FILE="$LOG_DIR/ss_log.txt"
LOCK_DIR="$EXTRACT_ROOT/ss_plugin_update.lock"
WORK_DIR=""
UPDATE_OK=0
MIN_FREE_KB=${SS_UPDATE_MIN_FREE_KB:-81920}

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
if [ -f "$(dirname "$0")/ss_lifecycle.sh" ]; then
	. "$(dirname "$0")/ss_lifecycle.sh"
elif [ -f "$KSROOT/scripts/ss_lifecycle.sh" ]; then
	. "$KSROOT/scripts/ss_lifecycle.sh"
fi

UPDATE_LIFECYCLE_LOCKED=0

if type dbus >/dev/null 2>&1; then
	eval `dbus export ss 2>/dev/null`
fi

ss_update_echo(){
	if type echo_date >/dev/null 2>&1; then
		echo_date "$@"
	else
		printf '【%s】: %s\n' "$(TZ=UTC-8 date '+%Y年%m月%d日 %X')" "$*"
	fi
}

ss_update_log(){
	ss_update_echo "$@"
	[ -n "$LOG_FILE" ] && ss_update_echo "$@" >> "$LOG_FILE" 2>/dev/null
}

ss_update_finish(){
	local result=$?
	trap - EXIT HUP INT TERM
	ss_update_cleanup_temps
	if [ "$UPDATE_LIFECYCLE_LOCKED" = 1 ] && type ss_lifecycle_unlock >/dev/null 2>&1; then
		ss_lifecycle_unlock
		UPDATE_LIFECYCLE_LOCKED=0
	fi
	rmdir "$LOCK_DIR" >/dev/null 2>&1
	ss_tool_emit_exit "$result"
	echo XU6J03M6
	if [ -n "$LOG_FILE" ]; then
		ss_tool_emit_exit "$result" >> "$LOG_FILE" 2>/dev/null
		echo XU6J03M6 >> "$LOG_FILE" 2>/dev/null
	fi
	exit "$result"
}

ss_update_cleanup_temps(){
	[ -n "$WORK_DIR" ] && rm -rf "$WORK_DIR" >/dev/null 2>&1
	rm -rf "$EXTRACT_ROOT/shadowsocks" "$EXTRACT_ROOT/shadowsocks.tar.gz" >/dev/null 2>&1
	rm -f "$EXTRACT_ROOT"/shadowsocks-*.tar.gz "$EXTRACT_ROOT"/shadowsocks-*.tar.gz.sha256 >/dev/null 2>&1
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

ss_update_select_curl(){
	# Keep ss-curl selection via shared helper in ss_compat.sh.
	ss_select_curl "$KSROOT"
}

ss_update_fetch_event(){
	local ev="$1" a="$2" b="$3"
	case "$ev" in
		proxy_fail)
			ss_update_log "通过本机代理下载失败（第 ${a}/${b} 次，curl=${SS_CURL_RC}）..."
			;;
		direct_fallback)
			ss_update_log "通过本机代理连续 ${b} 次失败（curl=${a}），改用直连重试..."
			;;
	esac
}

ss_curl(){
	# Usage: ss_curl OUTPUT URL
	local output="$1" url="$2" rc=0
	ss_fetch_proxy_first "$output" "$url" "$USE_PROXY" "v2ray_bin_lite-plugin-update" 15 300 "$KSROOT" ss_update_fetch_event || rc=$?
	if [ "$SS_FETCH_FALLBACK_DIRECT" = 1 ]; then
		USE_PROXY=0
	fi
	if [ "$rc" != 0 ]; then
		if [ "$SS_CURL_ERR_KIND" = "github_api" ]; then
			ss_update_log "GitHub API 接口报错（HTTP ${SS_CURL_HTTP_CODE:-$rc}），不回退直连。"
		elif [ "$SS_CURL_ERR_KIND" = "github_http" ]; then
			ss_update_log "GitHub 返回错误（HTTP ${SS_CURL_HTTP_CODE:-$rc}），不回退直连。"
		fi
	fi
	return "$rc"
}

ss_sha256_file(){
	local file="$1" digest="" openssl_bin=""
	if type sha256sum >/dev/null 2>&1; then
		digest=$(sha256sum "$file" 2>/dev/null | awk '{print $1}')
	fi
	if [ -z "$digest" ]; then
		if type openssl >/dev/null 2>&1; then
			openssl_bin=openssl
		elif [ -x /usr/sbin/openssl ]; then
			openssl_bin=/usr/sbin/openssl
		elif [ -x /usr/bin/openssl ]; then
			openssl_bin=/usr/bin/openssl
		fi
		if [ -n "$openssl_bin" ]; then
			digest=$("$openssl_bin" dgst -sha256 "$file" 2>/dev/null | awk '{print $NF}')
		fi
	fi
	digest=$(printf '%s' "$digest" | tr 'A-F' 'a-f')
	case "$digest" in
		*[!0-9a-f]*|'') return 1 ;;
	esac
	[ "${#digest}" -eq 64 ] || return 1
	printf '%s\n' "$digest"
}

ss_expected_sha256(){
	local file="$1" digest
	digest=$(awk 'NF { print $1; exit }' "$file" | tr 'A-F' 'a-f' | tr -d '\r')
	case "$digest" in
		*[!0-9a-f]*|'') return 1 ;;
	esac
	[ "${#digest}" -eq 64 ] || return 1
	printf '%s\n' "$digest"
}

ss_free_kb(){
	df -k "$1" 2>/dev/null | awk 'END { if ($4 ~ /^[0-9]+$/) print $4 }'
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
	# Extract a top-level JSON string field without requiring jq.
	local file="$1" key="$2"
	if [ -x "$KSROOT/bin/jq" ]; then
		"$KSROOT/bin/jq" -r --arg key "$key" '.[$key] // empty' "$file" 2>/dev/null && return 0
	fi
	tr '\n' ' ' < "$file" | sed -n 's/.*"'"$key"'"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' | sed -n '1p'
}

ss_json_bool_true(){
	local file="$1" key="$2"
	tr '\n' ' ' < "$file" | grep -q "\"$key\"[[:space:]]*:[[:space:]]*true"
}

ss_release_asset_name(){
	local file="$1" version="$2"
	if grep -q "\"name\"[[:space:]]*:[[:space:]]*\"shadowsocks-$version.tar.gz\"" "$file"; then
		printf 'shadowsocks-%s.tar.gz\n' "$version"
		return 0
	fi
	if grep -q "\"name\"[[:space:]]*:[[:space:]]*\"shadowsocks.tar.gz\"" "$file"; then
		printf 'shadowsocks.tar.gz\n'
		return 0
	fi
	return 1
}

VERSION_URL=${SS_UPDATE_VERSION_URL:-https://raw.githubusercontent.com/guijianchou/v2ray_bin_lite/main/shadowsocks/ss/version}
RELEASE_API=${SS_UPDATE_RELEASE_API:-https://api.github.com/repos/guijianchou/v2ray_bin_lite/releases/latest}
DOWNLOAD_PREFIX=${SS_UPDATE_DOWNLOAD_PREFIX:-https://github.com/guijianchou/v2ray_bin_lite/releases/download}

trap ss_update_finish EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$LOG_DIR" >/dev/null 2>&1
: > "$LOG_FILE" 2>/dev/null

ss_update_log "开始检查本项目插件更新，请不要刷新页面或关闭路由器。"
ss_update_log "更新源：guijianchou/v2ray_bin_lite"

if ! mkdir "$LOCK_DIR" 2>/dev/null; then
	ss_update_log "已有插件更新任务正在运行，本次退出。"
	exit 1
fi

if ! ss_update_select_curl; then
	ss_update_log "找不到可用的下载工具（ss-curl 或 curl），请改用离线安装包。"
	exit 1
fi
ss_update_log "下载工具：$CURL_TOOL"

USE_PROXY=0
if ss_update_proxy_wanted && ss_update_proxy_ready; then
	USE_PROXY=1
	ss_update_log "将通过本机 SOCKS 127.0.0.1:23456 下载（失败 3 次自动回退直连）。"
else
	ss_update_log "代理不可用，改用直连。"
fi

LOCAL_VERSION=$(ss_read_local_version) || {
	ss_update_log "无法识别本机版本，已中止在线更新。"
	exit 1
}
ss_update_log "本机版本：$LOCAL_VERSION"

WORK_DIR="$EXTRACT_ROOT/ss_plugin_update.$$"
if ! mkdir "$WORK_DIR" 2>/dev/null; then
	ss_update_log "无法创建临时目录，已中止。"
	exit 1
fi

REMOTE_VERSION=""
RELEASE_TAG=""
PACKAGE_NAME=""

if ss_curl "$WORK_DIR/version.txt" "$VERSION_URL" && [ -s "$WORK_DIR/version.txt" ]; then
	REMOTE_VERSION=$(ss_parse_version "$(sed -n '1p' "$WORK_DIR/version.txt")") || REMOTE_VERSION=""
	[ -n "$REMOTE_VERSION" ] && ss_update_log "仓库版本：$REMOTE_VERSION"
else
	ss_update_log "读取仓库版本文件失败，继续查询 GitHub Release。"
fi

if ss_curl "$WORK_DIR/release.json" "$RELEASE_API" && [ -s "$WORK_DIR/release.json" ]; then
	if ss_json_bool_true "$WORK_DIR/release.json" draft || ss_json_bool_true "$WORK_DIR/release.json" prerelease; then
		ss_update_log "最新 Release 仍是草稿或预发布，已忽略。"
	else
		RELEASE_TAG=$(ss_json_string "$WORK_DIR/release.json" tag_name)
		RELEASE_VERSION=$(ss_parse_version "$RELEASE_TAG") || RELEASE_VERSION=""
		if [ -n "$RELEASE_VERSION" ]; then
			ss_update_log "Release 版本：$RELEASE_VERSION"
			PACKAGE_NAME=$(ss_release_asset_name "$WORK_DIR/release.json" "$RELEASE_VERSION") || PACKAGE_NAME=""
			[ -z "$REMOTE_VERSION" ] && REMOTE_VERSION="$RELEASE_VERSION"
			if [ -n "$REMOTE_VERSION" ] && [ "$REMOTE_VERSION" != "$RELEASE_VERSION" ]; then
				ss_update_log "仓库版本与 Release 版本不一致，以可下载的 Release 为准。"
				REMOTE_VERSION="$RELEASE_VERSION"
			fi
		fi
	fi
else
	ss_update_log "查询 GitHub Release 失败。"
fi

if [ -z "$REMOTE_VERSION" ]; then
	ss_update_log "无法获取在线版本，请检查网络后重试，或改用离线安装包。"
	exit 1
fi

ss_compare_version "$REMOTE_VERSION" "$LOCAL_VERSION"
cmp_rc=$?
if [ "$cmp_rc" = 1 ]; then
	ss_update_log "当前已是最新版本：$LOCAL_VERSION"
	UPDATE_OK=1
	exit 0
fi
if [ "$cmp_rc" = 2 ]; then
	ss_update_log "本机版本 $LOCAL_VERSION 高于在线版本 $REMOTE_VERSION，不执行降级。"
	UPDATE_OK=1
	exit 0
fi
if [ "$cmp_rc" != 0 ]; then
	ss_update_log "版本比较失败，已中止。"
	exit 1
fi

if [ -z "$RELEASE_TAG" ]; then
	RELEASE_TAG="$REMOTE_VERSION"
fi
if [ -z "$PACKAGE_NAME" ]; then
	PACKAGE_NAME="shadowsocks-$REMOTE_VERSION.tar.gz"
fi

FREE_KB=$(ss_free_kb "$EXTRACT_ROOT")
if [ -n "$FREE_KB" ] && [ "$FREE_KB" -lt "$MIN_FREE_KB" ]; then
	ss_update_log "/tmp 剩余空间不足（${FREE_KB} KB），请清理后再试或改用离线安装。"
	exit 1
fi

PACKAGE_URL="$DOWNLOAD_PREFIX/$RELEASE_TAG/$PACKAGE_NAME"
SHA_URL="$PACKAGE_URL.sha256"
ss_update_log "发现新版本 $REMOTE_VERSION，开始下载校验文件..."
if ! ss_curl "$WORK_DIR/package.sha256" "$SHA_URL" || [ ! -s "$WORK_DIR/package.sha256" ]; then
	if [ "$PACKAGE_NAME" != "shadowsocks.tar.gz" ]; then
		ss_update_log "版本化校验文件下载失败，尝试 shadowsocks.tar.gz 备用包。"
		PACKAGE_NAME="shadowsocks.tar.gz"
		PACKAGE_URL="$DOWNLOAD_PREFIX/$RELEASE_TAG/$PACKAGE_NAME"
		SHA_URL="$PACKAGE_URL.sha256"
	fi
	if ! ss_curl "$WORK_DIR/package.sha256" "$SHA_URL" || [ ! -s "$WORK_DIR/package.sha256" ]; then
		ss_update_log "无法下载 SHA-256 校验文件，已中止，未安装任何文件。"
		exit 1
	fi
fi

EXPECTED_SHA=$(ss_expected_sha256 "$WORK_DIR/package.sha256") || {
	ss_update_log "SHA-256 校验文件格式无效，已中止。"
	exit 1
}

ss_update_log "开始下载 $PACKAGE_NAME ..."
if ! ss_curl "$WORK_DIR/package.tar.gz" "$PACKAGE_URL" || [ ! -s "$WORK_DIR/package.tar.gz" ]; then
	ss_update_log "安装包下载失败或不完整，已中止。"
	exit 1
fi

ACTUAL_SHA=$(ss_sha256_file "$WORK_DIR/package.tar.gz") || {
	ss_update_log "本机无法计算 SHA-256（需要 sha256sum 或 openssl），已中止，未解压安装包。"
	exit 1
}
if [ "$ACTUAL_SHA" != "$EXPECTED_SHA" ]; then
	ss_update_log "安装包 SHA-256 校验失败，已丢弃下载文件，不会解压或运行 install.sh。"
	exit 1
fi
ss_update_log "SHA-256 校验通过。"

# Confirm the archive is a gzip stream before extract when od is available.
if type od >/dev/null 2>&1; then
	gzip_magic=$(dd if="$WORK_DIR/package.tar.gz" bs=2 count=1 2>/dev/null | od -An -tx1 | tr -d ' \n')
	if [ "$gzip_magic" != "1f8b" ]; then
		ss_update_log "下载文件不是有效的 gzip 安装包，已中止。"
		exit 1
	fi
fi

ss_update_log "开始解压安装包..."
rm -rf "$EXTRACT_ROOT/shadowsocks" >/dev/null 2>&1
if ! tar -zxf "$WORK_DIR/package.tar.gz" -C "$EXTRACT_ROOT"; then
	ss_update_log "解压失败，已清理临时文件。"
	exit 1
fi
if [ ! -f "$EXTRACT_ROOT/shadowsocks/install.sh" ]; then
	ss_update_log "安装包缺少 install.sh，已中止。"
	exit 1
fi
if [ -f "$EXTRACT_ROOT/shadowsocks/ss/version" ]; then
	PACK_VERSION=$(ss_parse_version "$(sed -n '1p' "$EXTRACT_ROOT/shadowsocks/ss/version")") || PACK_VERSION=""
	if [ -n "$PACK_VERSION" ] && [ "$PACK_VERSION" != "$REMOTE_VERSION" ]; then
		ss_update_log "安装包内版本 $PACK_VERSION 与目标版本 $REMOTE_VERSION 不一致，已中止。"
		exit 1
	fi
fi

chmod 755 "$EXTRACT_ROOT/shadowsocks/install.sh" >/dev/null 2>&1
if type ss_lifecycle_lock >/dev/null 2>&1 && type flock >/dev/null 2>&1; then
	LOCK_FILE=${SS_LIFECYCLE_LOCK:-/var/lock/koolss.lock}
	if ! ( : >> "$LOCK_FILE" ) 2>/dev/null; then
		LOCK_FILE="/tmp/koolss.lock"
	fi
	if ss_lifecycle_lock; then
		UPDATE_LIFECYCLE_LOCKED=1
	else
		ss_update_log "无法获取插件生命周期锁，请稍后重试。"
		exit 1
	fi
fi
ss_update_log "校验完成，开始安装。安装脚本会先停止正在运行的插件，完成后按原开关状态重启。"
if ! sh "$EXTRACT_ROOT/shadowsocks/install.sh"; then
	ss_update_log "install.sh 执行失败。请查看日志，必要时用离线包重新安装。"
	exit 1
fi

UPDATE_OK=1
ss_update_cleanup_temps
ss_update_log "插件已更新到 $REMOTE_VERSION，请强制刷新页面后检查节点与运行状态。"
exit 0
