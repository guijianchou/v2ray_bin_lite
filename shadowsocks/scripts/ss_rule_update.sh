#!/bin/sh

. /koolshare/scripts/ss_socket.sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

eval `dbus export ss`
source /koolshare/scripts/base.sh
. "$(dirname "$0")/ss_compat.sh"
download_rule_file(){
	local url="$1" path="$2" rc=0
	ss_download_file "$path" "$url" "$use_proxy" "v2ray_bin_lite-rule-update" 15 120 /koolshare || rc=$?
	if [ "$rc" != 0 ] && [ "$use_proxy" = 1 ] && ss_curl_is_transport_error "$rc"; then
		echo_date "通过本机代理下载失败（curl=${rc}），改用直连重试..."
		rc=0
		if ss_download_file "$path" "$url" 0 "v2ray_bin_lite-rule-update" 15 120 /koolshare; then
			use_proxy=0
			return 0
		else
			rc=$?
		fi
	fi
	return "$rc"
}
start_update(){
	local use_proxy=0 rule_failed=0
	url_main="https://raw.githubusercontent.com/qxzg/Actions/master/fancyss_rules"
	if ! ss_select_curl /koolshare; then
		echo_date "找不到可用的下载工具（ss-curl 或 curl），已中止。"
		return 1
	fi
	if ss_update_proxy_wanted; then
		if ss_update_proxy_ready; then
			use_proxy=1
			echo_date "将通过本机 SOCKS 127.0.0.1:23456 下载..."
		else
			echo_date "代理不可用，改用直连。"
		fi
	else
		echo_date "已关闭更新代理，使用常规网络下载..."
	fi
	# version dectet
    version_gfwlist1=$(sed -n 1p /koolshare/ss/rules/version | awk '{print $1}')
    version_chnroute1=$(sed -n 2p /koolshare/ss/rules/version | awk '{print $1}')
    version_cdn1=$(sed -n 4p /koolshare/ss/rules/version | awk '{print $1}')
	
	echo ==================================================================================================
	echo_date 开始更新shadowsocks规则，请等待...
	if download_rule_file "$url_main/version1" /tmp/ss_version && [ -s /tmp/ss_version ]; then
		echo_date 检测到在线版本文件，继续...
	else
		echo_date 没有检测到在线版本，可能是访问github有问题，去大陆白名单模式试试吧！
		rm -f /tmp/ss_version
		return 1
	fi
	
    git_line1=$(sed -n 1p /tmp/ss_version)
    git_line2=$(sed -n 2p /tmp/ss_version)
    git_line4=$(sed -n 4p /tmp/ss_version)
	
    version_gfwlist2=$(echo "$git_line1" | awk '{print $1}')
    version_chnroute2=$(echo "$git_line2" | awk '{print $1}')
    version_cdn2=$(echo "$git_line4" | awk '{print $1}')

    md5sum_gfwlist2=$(echo "$git_line1" | awk '{print $(NF-1)}')
    md5sum_chnroute2=$(echo "$git_line2" | awk '{print $(NF-1)}')
    md5sum_cdn2=$(echo "$git_line4" | awk '{print $(NF-1)}')
	
    EMPTY_MD5="d41d8cd98f00b204e9800998ecf8427e"

	# update gfwlist
	if [ "$ss_basic_gfwlist_update" == "1" ];then
		echo_date " --------------------------------------------------------------------"
		if [ ! -z "$version_gfwlist2" ];then
			if [ "$md5sum_gfwlist2" = "$EMPTY_MD5" ] || [ "$version_gfwlist1" != "$version_gfwlist2" ];then
				echo_date "正在下载 gfwlist（$version_gfwlist2）..."
				if download_rule_file "$url_main/gfwlist.conf" /tmp/gfwlist.conf &&
				   [ "$(md5sum /tmp/gfwlist.conf | awk '{print $1}')" = "$md5sum_gfwlist2" ];then
					echo_date 下载完成，校验通过，将临时文件覆盖到原始gfwlist文件
					mv /tmp/gfwlist.conf /koolshare/ss/rules/gfwlist.conf
					sed -i "1s/.*/$git_line1/" /koolshare/ss/rules/version
					reboot="1"
					echo_date 【更新成功】你的gfwlist已经更新到最新了哦~
				else
					echo_date "gfwlist 下载或校验失败，保留当前规则。"
					rule_failed=1
				fi
			else
				echo_date 检测到gfwlist本地版本号和在线版本号相同，不进行更新!
			fi
		else
			echo_date gfwlist文件下载失败！
			rule_failed=1
		fi
	else
		echo_date 然而你并没有勾选gfwlist更新！
	fi
	
	
	# update chnroute
	if [ "$ss_basic_chnroute_update" == "1" ];then
		echo_date " --------------------------------------------------------------------"
		if [ ! -z "$version_chnroute2" ];then
			if [ "$md5sum_chnroute2" = "$EMPTY_MD5" ] || [ "$version_chnroute1" != "$version_chnroute2" ];then
				echo_date "正在下载 chnroute（$version_chnroute2）..."
				if download_rule_file "$url_main/chnroute.txt" /tmp/chnroute.txt &&
				   [ "$(md5sum /tmp/chnroute.txt | awk '{print $1}')" = "$md5sum_chnroute2" ];then
					echo_date 下载完成，校验通过，将临时文件覆盖到原始chnroute文件
					mv /tmp/chnroute.txt /koolshare/ss/rules/chnroute.txt
					sed -i "2s/.*/$git_line2/" /koolshare/ss/rules/version
					reboot="1"
					echo_date 【更新成功】你的chnroute已经更新到最新了哦~
				else
					echo_date "chnroute 下载或校验失败，保留当前规则。"
					rule_failed=1
				fi
			else
				echo_date 检测到chnroute本地版本号和在线版本号相同，不进行更新!
			fi
		else
			echo_date chnroute文件下载失败！
			rule_failed=1
		fi
	else
		echo_date 然而你并没有勾选chnroute更新！
	fi
	
	# update cdn file
	if [ "$ss_basic_cdn_update" == "1" ];then
		echo_date " --------------------------------------------------------------------"
		if [ ! -z "$version_cdn2" ];then
			if [ "$md5sum_cdn2" = "$EMPTY_MD5" ] || [ "$version_cdn1" != "$version_cdn2" ];then
				echo_date "正在下载 CDN 名单（$version_cdn2）..."
				if download_rule_file "$url_main/cdn.txt" /tmp/cdn.txt &&
				   [ "$(md5sum /tmp/cdn.txt | awk '{print $1}')" = "$md5sum_cdn2" ];then
					echo_date 下载完成，校验通过，将临时文件覆盖到原始cdn名单文件
					mv /tmp/cdn.txt /koolshare/ss/rules/cdn.txt
					sed -i "4s/.*/$git_line4/" /koolshare/ss/rules/version
					reboot="1"
					echo_date 【更新成功】你的cdn名单已经更新到最新了哦~
				else
					echo_date "cdn 下载或校验失败，保留当前规则。"
					rule_failed=1
				fi
			else
				echo_date 检测到cdn名单本地版本号和在线版本号相同，不进行更新!
			fi
		else
			echo_date cdn名单文件下载失败！
			rule_failed=1
		fi
	else
		echo_date 然而你并没有勾选cdn名单更新！
	fi
	echo_date " --------------------------------------------------------------------"
	rm -f /tmp/gfwlist.conf /tmp/chnroute.txt /tmp/cdn.txt /tmp/ss_version
	
	echo_date Shadowsocks更新进程运行完毕！
	# write number
	nvram set update_ipset="$(awk 'NR==1{print $1}' /koolshare/ss/rules/version)"
	nvram set update_chnroute="$(awk 'NR==2{print $1}' /koolshare/ss/rules/version)"
	nvram set update_cdn="$(awk 'NR==4{print $1}' /koolshare/ss/rules/version)"
	
    nvram set ipset_numbers=$(grep -c ipset /koolshare/ss/rules/gfwlist.conf)
    nvram set chnroute_numbers=$(grep -c . /koolshare/ss/rules/chnroute.txt)
    nvram set cdn_numbers=$(grep -c . /koolshare/ss/rules/cdn.txt)
	#======================================================================
	if [ "$reboot" == "1" ];then
		echo_date 自动重启shadowsocks，以应用新的规则文件！请稍后！
		dbus set ss_basic_action=1
		sh /koolshare/ss/ssconfig.sh restart
	fi
	echo ==================================================================================================
	return "$rule_failed"
}

change_cru(){
	echo ==================================================================================================
	sed -i '/ssupdate/d' /var/spool/cron/crontabs/* >/dev/null 2>&1
	if [ "1" == "$ss_basic_rule_update" ]; then
		echo_date 应用ss规则定时更新任务：每天"$ss_basic_rule_update_time"自动检测更新规则.
		cru a ssupdate "15 $ss_basic_rule_update_time * * * /bin/sh /koolshare/scripts/ss_rule_update.sh"
	else
		echo_date ss规则定时更新任务未启用！
	fi
}


rule_rc=0
case $ss_basic_update_action in
1)
	#save only
	change_cru
	# incase next time auto update failed
	dbus remove ss_basic_update_action
	;;
2)
	#save and apply form we action
	ss_basic_gfwlist_update=1
	ss_basic_chnroute_update=1
	ss_basic_cdn_update=1
	change_cru
	start_update || rule_rc=$?
	dbus remove ss_basic_update_action
	;;
*)
	#this is for autoupdate
	change_cru
	start_update || rule_rc=$?
	dbus remove ss_basic_update_action
	;;
esac
ss_tool_emit_exit "$rule_rc"
echo XU6J03M6
exit "$rule_rc"
