#!/bin/sh

. /koolshare/scripts/ss_socket.sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

eval `dbus export ss`
source /koolshare/scripts/base.sh
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

case $ss_binary_update in
2)
	core_bin="xray"
	;;
3)
	core_bin="naive"
	;;	
4)
	core_bin="hysteria"
	;;	
*)
	echo_date "未知的核心更新请求，已中止。"
	dbus remove ss_binary_update >/dev/null 2>&1
	echo XU6J03M6
	exit 1
	;;
esac

get_bin_version() {
    if [ "$core_bin" = "hysteria" ]; then
        /koolshare/bin/hysteria version | grep 'Version:' | awk -F'[[:space:]]+' '{print $2}'| sed 's/v//g' 
    else
        /koolshare/bin/${core_bin} -version 2>/dev/null | head -n 1 | cut -d " " -f2 | sed 's/v//g'
    fi
}

refresh_bin_version(){
	# 先使旧值失效：新文件无法报告版本时，也不能继续显示旧文件的版本。
	dbus remove "ss_basic_${core_bin}_version" >/dev/null 2>&1
	V2RAY_LOCAL_VER=$(get_bin_version)
	[ -n "$V2RAY_LOCAL_VER" ] || return 1
	dbus set "ss_basic_${core_bin}_version=$V2RAY_LOCAL_VER"
}

url_main="https://raw.githubusercontent.com/cary-sas/v2ray_bin/main/380_armv5/$core_bin"
url_back=""
socksopen_b=$(ss_tcp_listening 23456 && echo 1)
if [ -n "$socksopen_b" ] && [ "$ss_basic_online_links_goss" == "1" ];then
	echo_date "代理有开启，将使用代理网络..."
	alias curlxx='curl --connect-timeout 8 -k --socks5-hostname 127.0.0.1:23456 '
else
	echo_date "使用常规网络下载..."
	alias curlxx='curl --connect-timeout 8 -k'
fi

get_latest_version(){
	[ -f "/tmp/${core_bin}_latest_info.txt"  ] && rm -rf /tmp/${core_bin}_latest_info.txt
	echo_date "检测${core_bin}最新版本..."
	curlxx $url_main/latest.txt > /tmp/${core_bin}_latest_info.txt
	if [ "$?" == "0" ];then
		if [ -z "`cat /tmp/${core_bin}_latest_info.txt`" ];then
			echo_date "获取${core_bin}最新版本信息失败！使用备用服务器检测！"
			get_latest_version_backup
			return 1
		fi
		if [ -n "`cat /tmp/${core_bin}_latest_info.txt|grep "404"`" ];then
			echo_date "获取${core_bin}最新版本信息失败！使用备用服务器检测！"
			get_latest_version_backup
			return 1
		fi
		V2VERSION=`cat /tmp/${core_bin}_latest_info.txt | sed 's/v//g'` || 0
		V2VERSION_BASE=${V2VERSION%-*}
		echo_date "检测到${core_bin}最新版本：v$V2VERSION_BASE"
		if [ ! -f "/koolshare/bin/${core_bin}"  ];then
			echo_date "${core_bin}安装文件丢失！重新下载！"
			CUR_VER="0"
		else
			CUR_VER=$(get_bin_version) || 0 
			echo_date "当前已安装${core_bin}版本：v$CUR_VER"
		fi
		COMP=`versioncmp $CUR_VER $V2VERSION_BASE`
		if [ "$COMP" == "1" ];then
			[ "$CUR_VER" != "0" ] && echo_date "${core_bin}已安装版本号低于最新版本，开始更新程序..."
			update_now v$V2VERSION || return 1
		else
			refresh_bin_version || return 1
			echo_date "${core_bin}已安装版本已经是最新，退出更新程序!"
		fi
		[ -f "/tmp/${core_bin}" ] &&  rm -rf /tmp/${core_bin}
	else
		echo_date "获取${core_bin}最新版本信息失败！使用备用服务器检测！"
		get_latest_version_backup
		return 1
	fi
	[ -f "/tmp/${core_bin}_latest_info.txt"  ] && rm -rf /tmp/${core_bin}_latest_info.txt
	return 0
}

get_latest_version_backup(){
	echo_date "目前还没有任何备用服务器！"
	echo_date "获取${core_bin}最新版本信息失败！请检查到你的网络！"
	echo_date "==================================================================="
	return 1
}

update_now(){
	[ -f "/tmp/${core_bin}" ] && rm -rf /tmp/${core_bin}
	mkdir -p /tmp/${core_bin} && cd /tmp/${core_bin} || return 1

	echo_date "开始下载校验文件：md5sum.txt"
	curlxx  $url_main/$1/md5sum.txt > /tmp/${core_bin}/md5sum.txt
	if [ "$?" != "0" ];then
		echo_date "md5sum.txt下载失败！"
		md5sum_ok=0
	else
		md5sum_ok=1
		echo_date "md5sum.txt下载成功..."
	fi
	
	echo_date "开始下载${core_bin}程序"
	curlxx -o /tmp/${core_bin}/${core_bin} $url_main/$1/${core_bin}
	if [ "$?" != "0" ];then
		echo_date "${core_bin}下载失败！"
		v2ray_ok=0
	else
		v2ray_ok=1
		echo_date "${core_bin}程序下载成功..."
	fi

	if [ "$md5sum_ok" -eq 1 ] && [ "$v2ray_ok" -eq 1 ];then
		check_md5sum
	else
		echo_date "下载失败，请检查你的网络！"
		echo_date "==================================================================="
		return 1
	fi
}


check_md5sum(){
	cd /tmp/${core_bin} || return 1
	echo_date "校验下载的文件!"
	V2RAY_LOCAL_MD5=`md5sum ${core_bin}|awk '{print $1}'`
	V2RAY_ONLINE_MD5=`cat md5sum.txt|grep -w ${core_bin}|awk '{print $1}'`
	if [ "$V2RAY_LOCAL_MD5"x = "$V2RAY_ONLINE_MD5"x ];then
		echo_date "文件校验通过!"
		install_binary
	else
		echo_date "校验未通过，可能是下载过程出现了什么问题，请检查你的网络！"
		echo_date "==================================================================="
		return 1
	fi
}

install_binary(){
	local restart_required=0
	[ "$ss_basic_enable" = "1" ] && restart_required=1
	echo_date "开始覆盖最新二进制!"
	# 完整停止会先撤销代理/DNS规则，更新失败时不会遗留指向已退出核心的规则。
	if [ "$restart_required" = "1" ] || [ -n "$(pidof "$core_bin")" ];then
		echo_date "通过插件正式停止流程关闭服务..."
		if ! sh /koolshare/ss/ssconfig.sh stop;then
			echo_date "插件停止失败，未替换核心文件。"
			return 1
		fi
	fi
	if ! move_binary;then
		[ "$restart_required" = "1" ] && dbus set ss_basic_enable=0
		echo_date "核心更新失败，请检查日志后重新安装。"
		return 1
	fi
	if [ "$restart_required" = "1" ];then
		echo_date "通过插件正式启动流程重建配置和代理规则..."
		if ! sh /koolshare/ss/ssconfig.sh restart;then
			dbus set ss_basic_enable=0
			echo_date "新核心启动失败，插件已停止，请检查日志后重新安装。"
			return 1
		fi
	fi
	return 0
}

move_binary(){
	echo_date "开始替换${core_bin}二进制文件... "
	mv /tmp/${core_bin}/${core_bin} /koolshare/bin/${core_bin} || return 1
	chmod +x /koolshare/bin/${core_bin} || return 1
	refresh_bin_version || return 1
	echo_date "${core_bin}二进制文件替换成功... "
}

echo_date "==================================================================="
echo_date "                ${core_bin}程序更新(Shell by sadog)"
echo_date "==================================================================="
get_latest_version
update_result=$?
dbus remove ss_binary_update >/dev/null 2>&1
echo_date "==================================================================="
echo XU6J03M6
exit "$update_result"
