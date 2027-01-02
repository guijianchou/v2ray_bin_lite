#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com)	from koolshare.cn

eval `dbus export ss`
source /koolshare/scripts/base.sh
. "$(dirname "$0")/ss_dns.sh"
. "$(dirname "$0")/ss_compat.sh"

# -------------------

remove_ss_reboot_job(){
	if [ -n "`cru l|grep ss_reboot`" ]; then
		echo_date 【科学上网】：删除插件自动重启定时任务...
		sed -i '/ss_reboot/d' /var/spool/cron/crontabs/* >/dev/null 2>&1
	fi
}

set_ss_reboot_job(){
	if [[ "${ss_reboot_check}" == "0" ]]; then
		remove_ss_reboot_job
	elif [[ "${ss_reboot_check}" == "1" ]]; then
		echo_date 【科学上网】：设置每天${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru a ss_reboot ${ss_basic_time_min} ${ss_basic_time_hour}" * * * /bin/sh /koolshare/ss/ssconfig.sh restart"
	elif [[ "${ss_reboot_check}" == "2" ]]; then
		echo_date 【科学上网】：设置每周${ss_basic_week}的${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru a ss_reboot ${ss_basic_time_min} ${ss_basic_time_hour}" * * "${ss_basic_week}" /bin/sh /koolshare/ss/ssconfig.sh restart"
	elif [[ "${ss_reboot_check}" == "3" ]]; then
		echo_date 【科学上网】：设置每月${ss_basic_day}日${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru a ss_reboot ${ss_basic_time_min} ${ss_basic_time_hour} ${ss_basic_day}" * * /bin/sh /koolshare/ss/ssconfig.sh restart"
	elif [[ "${ss_reboot_check}" == "4" ]]; then
		if [[ "${ss_basic_inter_pre}" == "1" ]]; then
			echo_date 【科学上网】：设置每隔${ss_basic_inter_min}分钟重启插件...
			cru a ss_reboot "*/"${ss_basic_inter_min}" * * * * /bin/sh /koolshare/ss/ssconfig.sh restart"
		elif [[ "${ss_basic_inter_pre}" == "2" ]]; then
			echo_date 【科学上网】：设置每隔${ss_basic_inter_hour}小时重启插件...
			cru a ss_reboot "0 */"${ss_basic_inter_hour}" * * * /bin/sh /koolshare/ss/ssconfig.sh restart"
		elif [[ "${ss_basic_inter_pre}" == "3" ]]; then
			echo_date 【科学上网】：设置每隔${ss_basic_inter_day}天${ss_basic_inter_hour}小时${ss_basic_time_min}分钟重启插件...
			cru a ss_reboot ${ss_basic_time_min} ${ss_basic_time_hour}" */"${ss_basic_inter_day} " * * /bin/sh /koolshare/ss/ssconfig.sh restart"
		fi
	elif [[ "${ss_reboot_check}" == "5" ]]; then
		check_custom_time=`dbus get ss_basic_custom | base64_decode`
		echo_date 【科学上网】：设置每天${check_custom_time}时的${ss_basic_time_min}分重启插件...
		cru a ss_reboot ${ss_basic_time_min} ${check_custom_time}" * * * /bin/sh /koolshare/ss/ssconfig.sh restart"
	fi
}

# -------------------

remove_ss_trigger_job(){
	if [ -n "`cru l|grep ss_tri_check`" ]; then
		echo_date 删除插件触发重启定时任务...
		sed -i '/ss_tri_check/d' /var/spool/cron/crontabs/* >/dev/null 2>&1
	else
		echo_date 插件触发重启定时任务已经删除...
	fi
}

set_ss_trigger_job(){
	if [ "$ss_basic_tri_reboot_time" == "0" ];then
		remove_ss_trigger_job
	else
		if [ "$ss_basic_tri_reboot_policy" == "1" ];then
			echo_date 设置每隔$ss_basic_tri_reboot_time分钟检查服务器IP地址，如果IP发生变化，则重启科学上网插件...
		else
			echo_date 设置每隔$ss_basic_tri_reboot_time分钟检查服务器IP地址，如果IP发生变化，则重启dnsmasq...
		fi
		echo_date 科学上网插件触发重启功能的日志将显示再系统日志内。
		cru d ss_tri_check  >/dev/null 2>&1
		cru a ss_tri_check "*/$ss_basic_tri_reboot_time * * * * /koolshare/scripts/ss_reboot_job.sh check_ip"
	fi
}

get_server_resolver(){
	local RESOLVER="" isp_dns1=""
	if [ "$ss_basic_server_resolver" == "1" ]; then
		if type nvram >/dev/null 2>&1; then
			isp_dns1=$(nvram get wan0_dns 2>/dev/null | sed 's/ /\n/g' | grep -v 0.0.0.0 | grep -v 127.0.0.1 | sed -n 1p)
		fi
		if ss_dns_valid_ipv4 "$isp_dns1"; then
			RESOLVER="$isp_dns1"
		else
			RESOLVER="114.114.114.114"
		fi
	fi
	[ "$ss_basic_server_resolver" == "2" ] && RESOLVER="223.5.5.5"
	[ "$ss_basic_server_resolver" == "3" ] && RESOLVER="223.6.6.6"
	[ "$ss_basic_server_resolver" == "4" ] && RESOLVER="114.114.114.114"
	[ "$ss_basic_server_resolver" == "5" ] && RESOLVER="114.114.115.115"
	[ "$ss_basic_server_resolver" == "6" ] && RESOLVER="1.2.4.8"
	[ "$ss_basic_server_resolver" == "7" ] && RESOLVER="210.2.4.8"
	[ "$ss_basic_server_resolver" == "8" ] && RESOLVER="117.50.11.11"
	[ "$ss_basic_server_resolver" == "9" ] && RESOLVER="117.50.22.22"
	[ "$ss_basic_server_resolver" == "10" ] && RESOLVER="180.76.76.76"
	[ "$ss_basic_server_resolver" == "11" ] && RESOLVER="119.29.29.29"
	[ "$ss_basic_server_resolver" == "13" ] && RESOLVER="8.8.8.8"
	[ "$ss_basic_server_resolver" == "12" ] && {
		if ss_dns_valid_ipv4 "$ss_basic_server_resolver_user"; then
			RESOLVER="$ss_basic_server_resolver_user"
		else
			RESOLVER="114.114.114.114"
		fi
	}
	ss_dns_valid_ipv4 "$RESOLVER" || RESOLVER="114.114.114.114"
	echo "$RESOLVER"
}

check_ip_identity(){
	# Read live state, not the export captured when this cron process started.
	local key
	for key in ss_basic_enable ssconf_basic_node ss_basic_type ss_basic_server ss_basic_port ss_basic_trojan_binary ss_basic_v2ray_use_json ss_basic_v2ray_json ss_basic_server_resolver ss_basic_server_resolver_user ss_basic_tri_reboot_policy ss_basic_tri_reboot_time; do
		printf '%s=%s\n' "$key" "$(dbus get "$key")"
	done
}

check_ip(){
	(
	local record snapshot host old_ip new_ip ip current_server policy lock=/var/lock/koolss.lock
	local ip_changed=1 server_conf="/jffs/configs/dnsmasq.d/ss_server.conf" want_server="" cur_server="" resolver_changed=0
	local ss_basic_server_resolver ss_basic_server_resolver_user
	local SS_BOOTSTRAP_IP="" SS_BOOTSTRAP_IPS="" SS_BOOTSTRAP_RESOLVER=""
	[ "$(dbus get ss_basic_enable)" = 1 ] || exit 0
	[ "$(dbus get ss_basic_tri_reboot_time)" != 0 ] || exit 0
	record=$(cat /tmp/ss_host.conf 2>/dev/null) || exit 0
	snapshot=$(check_ip_identity)
	host=$(printf '%s\n' "$record" | cut -d / -f2 | ss_dns_normalize_domains)
	old_ip=$(printf '%s\n' "$record" | cut -d / -f3)
	[ -n "$host" ] && [ -n "$old_ip" ] || exit 0
	# A newly selected node can precede its apply process. Do not attach the old
	# record to that new node, even if the DBus snapshot stays stable during DNS.
	current_server=$(dbus get ss_basic_server)
	if [ "$(dbus get ss_basic_type)" = 3 ] && [ "$(dbus get ss_basic_v2ray_use_json)" = 1 ]; then
		current_server=$(dbus get ss_basic_v2ray_json | base64_decode | jq -r '((if (.outbounds? | type) == "array" and (.outbounds | length) > 0 then .outbounds elif (.outbound? | type) == "object" then [.outbound] else [] end) | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}) | (.settings // {}) as $s | if (.protocol // "") == "vless" then ($s.vnext[0].address // $s.address // empty) else ($s.vnext[0].address // $s.servers[0].address // empty) end' 2>/dev/null)
	fi
	[ "$(printf '%s\n' "$current_server" | ss_dns_normalize_domains)" = "$host" ] || exit 0
	ss_basic_server_resolver=$(dbus get ss_basic_server_resolver)
	ss_basic_server_resolver_user=$(dbus get ss_basic_server_resolver_user)
	if ! ss_dns_bootstrap_ipv4_resolve "$host" "$(get_server_resolver)"; then
		logger "【科学上网插件触发重启功能】：节点IPv4解析失败或超时，保留旧地址，不触发重启。"
		exit 1
	fi
	# DNS rotation is not a restart trigger while old_ip remains valid,
	# but we still sync newly added A records to white_list and refresh ss_server.conf if resolver changed.
	printf '%s\n' $SS_BOOTSTRAP_IPS | grep -Fxq "$old_ip" && ip_changed=0
	new_ip="$SS_BOOTSTRAP_IP"
	if ss_dns_valid_ipv4 "$SS_BOOTSTRAP_RESOLVER"; then
		want_server="server=/${host}/${SS_BOOTSTRAP_RESOLVER}#53"
	fi
	# DNS runs outside the apply lock. A stop/restart in progress wins immediately.
	# Never unlink this shared lock: ssconfig owns its lifecycle. Its unlock removes
	# the path, so also reject a detached inode after a concurrent apply finishes.
	exec 9>"$lock" || exit 0
	flock -n -x 9 || exit 0
	[ "$lock" -ef /proc/self/fd/9 ] || exit 0
	[ "$(check_ip_identity)" = "$snapshot" ] || exit 0
	[ "$(dbus get ss_basic_enable)" = 1 ] || exit 0
	[ "$(cat /tmp/ss_host.conf 2>/dev/null)" = "$record" ] || exit 0
	if [ "$ip_changed" = "0" ]; then
		if type ipset >/dev/null 2>&1; then
			for ip in $SS_BOOTSTRAP_IPS $SS_BOOTSTRAP_RESOLVER; do
				ss_dns_valid_ipv4 "$ip" || continue
				ipset -! add white_list "$ip" </dev/null >/dev/null 2>&1
			done
		fi
		if [ -d /jffs/configs/dnsmasq.d ]; then
			[ -r "$server_conf" ] && cur_server=$(cat "$server_conf" 2>/dev/null)
			if [ "$cur_server" != "$want_server" ]; then
				resolver_changed=1
				if [ -n "$want_server" ]; then
					printf '%s\n' "$want_server" > "$server_conf" 2>/dev/null
				else
					rm -f "$server_conf" 2>/dev/null
				fi
			fi
		fi
		if [ "$resolver_changed" = "1" ]; then
			logger "【科学上网插件触发重启功能】：节点当前IP(${old_ip})仍有效，已同步有效DNS上游并重载dnsmasq。"
			service restart_dnsmasq >/dev/null 2>&1
		fi
		exit 0
	fi
	policy=$(dbus get ss_basic_tri_reboot_policy)
	trap 'rm -f "/tmp/ss_host.conf.$$"' EXIT
	printf 'address=/%s/%s\n' "$host" "$new_ip" > "/tmp/ss_host.conf.$$" && mv -f "/tmp/ss_host.conf.$$" /tmp/ss_host.conf || exit 1
	if [ "$policy" = 1 ]; then
		# apply_ss takes the same lock; close it before invoking the enabled-checked
		# start entry point, which rebuilds an enabled plugin exactly as restart does.
		flock -u 9; exec 9>&-
		[ "$(check_ip_identity)" = "$snapshot" ] || exit 0
		[ "$(cat /tmp/ss_host.conf 2>/dev/null)" = "address=/$host/$new_ip" ] || exit 0
		logger "【科学上网插件触发重启功能】：服务器IP由${old_ip}变为${new_ip}，重新应用当前启用节点。"
		sh /koolshare/ss/ssconfig.sh start
	else
		logger "【科学上网插件触发重启功能】：服务器IP由${old_ip}变为${new_ip}，更新白名单并重启dnsmasq。"
		dbus set "ss_basic_server_ip=$new_ip" >/dev/null 2>&1
		if type ipset >/dev/null 2>&1; then
			for ip in $SS_BOOTSTRAP_IPS $SS_BOOTSTRAP_RESOLVER; do
				ss_dns_valid_ipv4 "$ip" || continue
				ipset -! add white_list "$ip" </dev/null >/dev/null 2>&1
			done
		fi
		if [ -d /jffs/configs/dnsmasq.d ]; then
			if [ -n "$want_server" ]; then
				printf '%s\n' "$want_server" > "$server_conf" 2>/dev/null
			else
				rm -f "$server_conf" 2>/dev/null
			fi
		fi
		[ -L "/jffs/configs/dnsmasq.d/ss_host.conf" ] && rm -f /jffs/configs/dnsmasq.d/ss_host.conf
		service restart_dnsmasq >/dev/null 2>&1
	fi
	)
}
# -------------------

case "$1" in
	check_ip)
		# 开始检查IP
		check_ip
	;;
	*)
		# web提交操作，设定【插件定时重启设定】和【插件触发重启设定】
		if [ "$ss_basic_reboot_action" == "1" ];then
			set_ss_reboot_job
			dbus remove ss_basic_reboot_action
		elif [ "$ss_basic_reboot_action" == "2" ];then
			set_ss_trigger_job
			dbus remove ss_basic_reboot_action
		fi
	;;
esac
