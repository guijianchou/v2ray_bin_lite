#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

eval `dbus export ss`
source /koolshare/scripts/base.sh
. /koolshare/scripts/ss_socket.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

kill_socks5(){
	local pid
	[ -s /var/run/ss_local.pid ] || return 0
	read -r pid < /var/run/ss_local.pid
	case "$pid" in ""|0*|*[!0-9]*) return 1 ;; esac
	if [ "$(cat "/proc/$pid/comm" 2>/dev/null)" = ss-local ] && tr '\000' '\n' < "/proc/$pid/cmdline" | grep -Fxq /var/run/ss_local.pid; then
		echo_date 关闭独立 SOCKS5 服务...
		kill -9 "$pid" || return 1
	fi
	rm -f /var/run/ss_local.pid
}

# Start ss-local
start_socks5(){
	echo_date 开启ss-local...
	local timeout="${ss_local_timeout:-600}"
	case "$timeout" in 0*|*[!0-9]*) echo_date "连接超时应为正整数秒。"; return 1 ;; esac
	[ "${#timeout}" -le 10 ] && [ "$timeout" -le 2147483647 ] 2>/dev/null || { echo_date "连接超时超出范围。"; return 1; }
	set -- -b 0.0.0.0 -s "$ss_local_server" -p "$ss_local_port" -l "$ss_local_proxyport" -t "$timeout" -k "$ss_local_password" -m "$ss_local_method"
	case "$ss_local_v2ray_plugin" in
	0|"") set -- "$@" -u ;;
	2)
		[ -n "$ss_local_v2ray_plugin_opts" ] || { echo_date "simple-obfs参数不能为空。"; return 1; }
		set -- "$@" --plugin obfs-local --plugin-opts "$ss_local_v2ray_plugin_opts"
		;;
	*) echo_date "此安装包不支持v2ray-plugin，请选择关闭或simple-obfs。"; return 1 ;;
	esac
	case "$ss_local_acl" in
	1) set -- "$@" --acl /koolshare/ss/rules/gfwlist.acl ;;
	2) set -- "$@" --acl /koolshare/ss/rules/chn.acl ;;
	esac
	ss-local "$@" -f /var/run/ss_local.pid || return 1
	if ! ss_wait_core_ready /var/run/ss_local.pid "$ss_local_proxyport" ""; then
		echo_date "SOCKS5 未能在本地 TCP 端口 $ss_local_proxyport 建立监听。"
		kill_socks5
		return 1
	fi
	echo_date 完成...
}

case $1 in
start)
	if [ "$ss_local_enable" == "1" ];then
		logger "[软件中心]: 启动socks5！"
		[ "$ss_basic_sleep" != "0" ] && sleep $ss_basic_sleep
		kill_socks5
		start_socks5 >> /tmp/syslog.log
	else
		logger "[软件中心]: socks5未开启，不启动！"
	fi
	;;
*)
	case "$ss_local_submit_id" in ""|*[!a-z0-9-]*) ss_local_submit_id=manual ;; esac
	printf 'SS_LOCAL %s BEGIN\n' "$ss_local_submit_id"
	rc=0
	kill_socks5 || rc=1
	if [ "$rc" = 0 ] && [ "$ss_local_enable" = 1 ]; then
		start_socks5 || rc=1
	fi
	if [ "$rc" = 0 ]; then result=OK; else result=ERROR; fi
	printf 'SS_LOCAL %s %s\nXU6J03M6\n' "$ss_local_submit_id" "$result"
	exit "$rc"
	;;
esac
