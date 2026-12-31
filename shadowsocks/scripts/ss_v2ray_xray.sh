#!/bin/sh
# Download privately, then serialize stop/install/start with every runtime writer.
source /koolshare/scripts/base.sh
. /koolshare/scripts/ss_socket.sh
. /koolshare/scripts/ss_lifecycle.sh
. "$(dirname "$0")/ss_compat.sh"

update_request=$(dbus get ss_binary_update)
case "$update_request" in
	2) core_bin=xray ;;
	3) core_bin=naive ;;
	4) core_bin=hysteria ;;
	*) echo_date "未知的核心更新请求，已中止。"; ss_tool_emit_exit 1; echo XU6J03M6; exit 1 ;;
esac
update_work=$(ss_private_dir "/tmp/ss_core_${core_bin}") || { ss_tool_emit_exit 1; echo XU6J03M6; exit 1; }
update_locked=0
update_changed=0
update_had_binary=0
update_stopped=0
update_stage="/koolshare/bin/.${core_bin}.new.$$"
update_backup="$update_work/previous"

get_bin_version(){
	local binary=${1:-/koolshare/bin/${core_bin}}
	if [ "$core_bin" = hysteria ]; then
		"$binary" version 2>/dev/null | awk '/Version:/ {sub(/^v/, "", $2); print $2; exit}'
	else
		"$binary" -version 2>/dev/null | head -n 1 | awk '{sub(/^v/, "", $2); print $2}'
	fi
}

refresh_bin_version(){
	dbus remove "ss_basic_${core_bin}_version" >/dev/null 2>&1 || return 1
	V2RAY_LOCAL_VER=$(get_bin_version)
	[ -n "$V2RAY_LOCAL_VER" ] || return 1
	dbus set "ss_basic_${core_bin}_version=$V2RAY_LOCAL_VER"
}

rollback_binary(){
	echo_date "核心更新失败，正在还原原程序..."
	# Failed startup may have partially launched. Stop before restoring its file.
	sh /koolshare/ss/ssconfig.sh stop || return 1
	if [ "$update_had_binary" = 1 ]; then
		cp -p "$update_backup" "$update_stage" || return 1
		mv -f "$update_stage" "/koolshare/bin/${core_bin}" || return 1
		[ "$core_bin" = "xray" ] && rm -f "${SS_XRAY_TEST_MD5_FILE:-/tmp/ss_xray_tested.md5}"
		refresh_bin_version || return 1
	else
		rm -f "/koolshare/bin/${core_bin}" || return 1
		[ "$core_bin" = "xray" ] && rm -f "${SS_XRAY_TEST_MD5_FILE:-/tmp/ss_xray_tested.md5}"
		dbus remove "ss_basic_${core_bin}_version" || return 1
	fi
	update_changed=0
	if [ "$update_had_binary" = 1 ] && [ "$update_stopped" = 1 ] && [ "$(dbus get ss_basic_enable)" = 1 ]; then
		SS_LIFECYCLE_PRESERVE_ENABLE=1 sh /koolshare/ss/ssconfig.sh start || return 1
	fi
	return 0
}

update_cleanup(){
	local result=$?
	trap - EXIT HUP INT TERM
	[ "$update_changed" = 0 ] || rollback_binary || result=1
	rm -f "$update_stage"
	rm -rf "$update_work"
	[ "$update_locked" = 0 ] || ss_lifecycle_unlock
	if [ "$(dbus get ss_binary_update)" = "$update_request" ]; then dbus remove ss_binary_update >/dev/null 2>&1; fi
	ss_tool_emit_exit "$result"
	echo XU6J03M6
	exit "$result"
}
trap update_cleanup EXIT
trap 'exit 1' HUP INT TERM

url_main="https://raw.githubusercontent.com/cary-sas/v2ray_bin/main/380_armv5/$core_bin"
if ! ss_select_curl /koolshare; then
	echo_date "找不到可用的下载工具（ss-curl 或 curl），已中止。"
	exit 1
fi
use_proxy=0
if ss_update_proxy_wanted; then
	if ss_update_proxy_ready; then
		use_proxy=1
		echo_date "将通过本机 SOCKS 127.0.0.1:23456 下载核心。"
	else
		echo_date "代理不可用，改用直连。"
	fi
else
	echo_date "已关闭更新代理，使用常规网络下载。"
fi

download_core_file(){
	local url="$1" output="$2" rc=0
	ss_download_file "$output" "$url" "$use_proxy" "v2ray_bin_lite-core-update" 15 300 /koolshare || rc=$?
	if [ "$rc" != 0 ] && [ "$use_proxy" = 1 ] && ss_curl_is_transport_error "$rc"; then
		echo_date "通过本机代理下载失败（curl=${rc}），改用直连重试..."
		rc=0
		if ss_download_file "$output" "$url" 0 "v2ray_bin_lite-core-update" 15 300 /koolshare; then
			use_proxy=0
			return 0
		else
			rc=$?
		fi
	fi
	return "$rc"
}

download_core_text(){
	local url="$1" output="$2" rc=0
	ss_download_file "-" "$url" "$use_proxy" "v2ray_bin_lite-core-update" 15 60 /koolshare > "$output" || rc=$?
	if [ "$rc" != 0 ] && [ "$use_proxy" = 1 ] && ss_curl_is_transport_error "$rc"; then
		echo_date "通过本机代理下载失败（curl=${rc}），改用直连重试..."
		rc=0
		if ss_download_file "-" "$url" 0 "v2ray_bin_lite-core-update" 15 60 /koolshare > "$output"; then
			use_proxy=0
			return 0
		else
			rc=$?
		fi
	fi
	[ "$rc" = 0 ] || rm -f "$output" >/dev/null 2>&1
	return "$rc"
}

get_latest_version(){
	echo_date "检测${core_bin}最新版本..."
	download_core_text "$url_main/latest.txt" "$update_work/latest.txt" || {
		echo_date "获取${core_bin}最新版本信息失败，请检查网络。"
		return 1
	}
	V2VERSION=$(tr -d '\r\n' < "$update_work/latest.txt")
	V2VERSION=${V2VERSION#v}
	case "$V2VERSION" in ''|*[!0-9A-Za-z._-]*) echo_date "版本信息无效。"; return 1 ;; esac
	V2VERSION_BASE=${V2VERSION%-*}
	CUR_VER=$(get_bin_version)
	[ -n "$CUR_VER" ] || CUR_VER=0
	if [ "$(versioncmp "$CUR_VER" "$V2VERSION_BASE")" = 1 ]; then
		update_now "v$V2VERSION"
	else
		ss_lifecycle_lock || return 1
		update_locked=1
		refresh_bin_version || return 1
		echo_date "${core_bin}已安装版本已经是最新。"
	fi
}

get_latest_version_backup(){
	echo_date "获取${core_bin}最新版本信息失败，请检查网络。"
	return 1
}

update_now(){
	download_core_text "$url_main/$1/md5sum.txt" "$update_work/md5sum.txt" || { echo_date "下载 md5sum.txt 失败。"; return 1; }
	download_core_file "$url_main/$1/${core_bin}" "$update_work/${core_bin}" || { echo_date "下载 ${core_bin} 核心失败。"; return 1; }
	check_md5sum
}

check_md5sum(){
	local actual expected candidate
	actual=$(md5sum "$update_work/${core_bin}" | awk '{print $1}')
	expected=$(awk -v name="$core_bin" '$2 == name || $2 == "*" name {print $1}' "$update_work/md5sum.txt")
	[ -n "$actual" ] && [ "$actual" = "$expected" ] || { echo_date "核心文件校验失败。"; return 1; }
	chmod +x "$update_work/${core_bin}" || return 1
	candidate=$(get_bin_version "$update_work/${core_bin}")
	[ -n "$candidate" ] && [ "$candidate" = "$V2VERSION_BASE" ] || { echo_date "新核心版本验证失败。"; return 1; }
	install_binary
}

install_binary(){
	ss_lifecycle_lock || return 1
	update_locked=1
	if [ -f "/koolshare/bin/${core_bin}" ]; then
		cp -p "/koolshare/bin/${core_bin}" "$update_backup" || return 1
		update_had_binary=1
	fi
	# The enable value read before downloading is obsolete; only current intent counts.
	if [ "$(dbus get ss_basic_enable)" = 1 ] || [ -n "$(pidof "$core_bin")" ]; then
		sh /koolshare/ss/ssconfig.sh stop || return 1
		update_stopped=1
	fi
	# Mark before replacement so signals or later failures also restore the old file.
	update_changed=1
	move_binary || return 1
	if [ "$(dbus get ss_basic_enable)" = 1 ]; then
		SS_LIFECYCLE_PRESERVE_ENABLE=1 sh /koolshare/ss/ssconfig.sh start || return 1
	fi
	update_changed=0
	echo_date "${core_bin}核心更新成功。"
	return 0
}

move_binary(){
	# Stage on the destination filesystem: rename never exposes a partially copied ELF.
	cp "$update_work/${core_bin}" "$update_stage" || return 1
	chmod +x "$update_stage" || return 1
	mv -f "$update_stage" "/koolshare/bin/${core_bin}" || return 1
	[ "$core_bin" = "xray" ] && rm -f "${SS_XRAY_TEST_MD5_FILE:-/tmp/ss_xray_tested.md5}"
	refresh_bin_version || return 1
}

echo_date "==================================================================="
echo_date "${core_bin}程序更新"
get_latest_version
exit "$?"
