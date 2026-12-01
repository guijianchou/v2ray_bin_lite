#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

eval `dbus export ss`
source /koolshare/scripts/base.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

kill_socks5(){
	PID=`ps | grep ss-local | grep -v "grep" | grep -v "23456"|awk '{print $1}'`
	if [ -n "$PID" ];then
		echo_date 关闭ss-local...
		kill -9  "$PID" >/dev/null 2>&1
		echo_date 完成...
	fi	
}

# Start ss-local
start_socks5(){
	echo_date 开启ss-local...
	set -- -b 0.0.0.0 -s "$ss_local_server" -p "$ss_local_port" -l "$ss_local_proxyport" -k "$ss_local_password" -m "$ss_local_method"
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
	if [ "$ss_local_enable" == "1" ];then
		kill_socks5
		start_socks5
	else
		kill_socks5
	fi
	;;
esac
