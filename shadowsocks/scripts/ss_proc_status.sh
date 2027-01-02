#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

. "$(dirname "$0")/ss_compat.sh"
[ -r "$(dirname "$0")/ss_dns.sh" ] && . "$(dirname "$0")/ss_dns.sh"
[ -r "$(dirname "$0")/ss_socket.sh" ] && . "$(dirname "$0")/ss_socket.sh"

ss_status_udp_socket_sample(){
	local owner="${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}" before pid start fd inode extra sample now detail
	ss_has_cmd ss_udp_core_ready && ss_udp_core_ready || { echo "  UDP socket drops 样本：不可用（当前监听所有权未确认）"; return; }
	before=$(cat "$owner" 2>/dev/null)
	read -r pid start fd inode extra < "$owner" || { echo "  UDP socket drops 样本：不可用（所有权记录读取失败）"; return; }
	sample=$(dbus get ss_runtime_udp_socket_sample 2>/dev/null)
	now=$(cut -d. -f1 "${SS_UPTIME_FILE:-/proc/uptime}" 2>/dev/null)
	detail=$(printf '%s\n' "$sample" | awk -v pid="$pid" -v start="$start" -v inode="$inode" -v now="$now" '
		NF==7 && $1==pid && $2==start && $3==inode && $4~/^[0-9]+$/ && $5~/^[0-9]+$/ && now~/^[0-9]+$/ && (now+0)>=($5+0) {
			if ($6=="-" && $7=="-") change="增量未知（首次、换socket或计数/时间重置）";
			else if ($6~/^[0-9]+$/ && $7~/^[0-9]+$/) change="最近 " $7 " 秒新增 " $6;
			else next;
			printf "累计 drops=%s；%s；采样年龄 %.0f 秒",$4,change,(now+0)-($5+0)
		}')
	if [ -z "$extra" ] && [ -n "$detail" ] && [ "$before" = "$(cat "$owner" 2>/dev/null)" ] && ss_udp_core_ready; then
		echo "  UDP socket drops 样本：$detail"
	else
		echo "  UDP socket drops 样本：不可用（无有效样本、所有权不同或时间无效）"
	fi
}

get_mode_name() {
	case "$1" in
		1)
			echo "【gfwlist模式】"
		;;
		2)
			echo "【大陆白名单模式】"
		;;
		3)
			echo "【游戏模式】"
		;;
		5)
			echo "【全局模式】"
		;;
		6)
			echo "【回国模式】"
		;;
	esac
}

get_dns_name() {
	case "$1" in
		1)
			echo "cdns"
		;;
		2)
			echo "chinadns2"
		;;
		3)
			echo "dns2socks"
		;;
		4)
			if [ -n "$ss_basic_rss_obfs" ];then
				echo "ssr-tunnel"
			else
				echo "ss-tunnel"
			fi
		;;
		5)
			echo "chinadns1 + dns2socks上游"
		;;
		6)
			echo "https_dns_proxy"
		;;
		7)
			echo "v2ray dns"
		;;
		8)
			echo "直连 DNS（回国模式）"
		;;
		9)
			echo "SmartDNS"
		;;
		10)
			echo "ChinaDNS-NG"
		;;
	esac
}

get_action_chain() {
	case "$1" in
		0)
			echo "RETURN"
		;;
		1)
			echo "SHADOWSOCKS_GFW"
		;;
		2)
			echo "SHADOWSOCKS_CHN"
		;;
		3)
			echo "SHADOWSOCKS_GAM"
		;;
		5)
			echo "SHADOWSOCKS_GLO"
		;;
		6)
			echo "SHADOWSOCKS_HOM"
		;;
	esac
}

echo_version(){
	echo_date
	SOFVERSION=`cat /koolshare/ss/version`
	##---------------------------xray-----------------------
	if [ -z "$ss_basic_xray_version" ];then
		ss_basic_xray_version_tmp=`/koolshare/bin/xray -version 2>/dev/null | head -n 1 | cut -d " " -f2`
		if [ -n "$ss_basic_xray_version_tmp" ];then
			ss_basic_xray_version="$ss_basic_xray_version_tmp"
			dbus set ss_basic_xray_version="$ss_basic_xray_version_tmp"
		else
			ss_basic_xray_version="null"
		fi
	fi

	##---------------------------naive-----------------------
	if [ -z "$ss_basic_naive_version" ];then
		ss_basic_naive_version_tmp=`/koolshare/bin/naive -version 2>/dev/null | head -n 1 | cut -d " " -f2`
		if [ -n "$ss_basic_naive_version_tmp" ];then
			ss_basic_naive_version="$ss_basic_naive_version_tmp"
			dbus set ss_basic_naive_version="$ss_basic_naive_version_tmp"
		else
			ss_basic_naive_version="null"
		fi
	fi
	##---------------------------hysteria-----------------------
	if [ -z "$ss_basic_hysteria_version" ];then
		if [ -x /koolshare/bin/hysteria ]; then
			ss_basic_hysteria_version_tmp=`/koolshare/bin/hysteria version 2>/dev/null | grep 'Version:' | awk -F'[[:space:]]+' '{print $2}'`
		else
			ss_basic_hysteria_version_tmp=""
		fi
		if [ -n "$ss_basic_hysteria_version_tmp" ];then
			ss_basic_hysteria_version="$ss_basic_hysteria_version_tmp"
			dbus set ss_basic_hysteria_version="$ss_basic_hysteria_version_tmp"
		else
			ss_basic_hysteria_version="null"
		fi
	fi

	##---------------------------anytls-----------------------
	if [ -z "$ss_basic_anytls_version" ];then
		ss_basic_anytls_version_tmp=`/koolshare/bin/anytls -version 2>/dev/null | head -n 1 | cut -d " " -f2`
		if [ -n "$ss_basic_anytls_version_tmp" ];then
			ss_basic_anytls_version="$ss_basic_anytls_version_tmp"
			dbus set ss_basic_anytls_version="$ss_basic_anytls_version_tmp"
		else
			ss_basic_anytls_version="null"
		fi
	fi

	echo ① 程序版本（插件版本：$SOFVERSION）：
	echo -----------------------------------------------------------
	echo "程序			版本		备注"
	[ -x /koolshare/bin/ss-redir ] && echo "ss-redir		3.3.6		Source ARM/uClibc 构建"
	[ -x /koolshare/bin/ss-tunnel ] && echo "ss-tunnel		3.3.6		Source ARM/uClibc 构建"
	[ -x /koolshare/bin/ss-local ] && echo "ss-local		3.3.6		Source ARM/uClibc 构建"
	[ -x /koolshare/bin/obfs-local ] && echo "obfs-local		已安装		simple-obfs 传输插件"
	[ -x /koolshare/bin/rss-redir ] && echo "ssrr-redir		3.5.3 		2018年11月25日编译"
	[ -x /koolshare/bin/rss-local ] && echo "ssrr-local		3.5.3 		2018年11月25日编译"
	[ -x /koolshare/bin/dns2socks ] && echo "dns2socks		V2.0"
	[ -x /koolshare/bin/cdns ] && echo "cdns			1.0 		2017年12月09日编译"
	[ -x /koolshare/bin/chinadns1 ] && echo "chinadns1		1.3.2 		2017年12月09日编译"
	[ -x /koolshare/bin/chinadns ] && echo "chinadns2		2.0.0 		2017年12月09日编译"
	[ -x /koolshare/bin/chinadns-ng ] && echo "ChinaDNS-NG		1.0-beta.25 	2019年08月31日编译"
	[ -x /koolshare/bin/trojan-go ] && echo "trojan-go		已安装"
	[ -x /koolshare/bin/ss-curl ] && echo "ss-curl		8.10.1		内置CA + HTTP/3 探测专用"
	echo "xray			$ss_basic_xray_version	"
	echo "naive		$ss_basic_naive_version	"
	echo "hysteria		$ss_basic_hysteria_version	"
	echo "anytls		$ss_basic_anytls_version	"
	echo -----------------------------------------------------------
}

get_status_node_type(){
	# 明确的当前类型优先；仅旧配置缺少 type 时才用历史字段识别。
	if [ -n "$ss_basic_type" ];then
		echo "$ss_basic_type"
	elif [ -n "$ss_basic_rss_protocol" ];then
		echo 1
	elif [ -n "$ss_basic_koolgame_udp" ];then
		echo 2
	elif [ -n "$ss_basic_v2ray_use_json" ];then
		echo 3
	else
		echo 0
	fi
}

check_status(){
	local ss_basic_type=$(get_status_node_type)
	local ss2022_active=0
	if [ "$ss_basic_type" = "0" ]; then
		case "$ss_basic_method" in
			2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305|none) ss2022_active=1 ;;
		esac
	fi
	#echo
	SS_REDIR=`pidof ss-redir`
	SS_TUNNEL=`pidof ss-tunnel`
	SS_LOCAL=`ps|grep -w ss-local|grep 23456|awk '{print $1}'`
	V2RAY_PLUGIN=`pidof v2ray-plugin`
	OBFS_PLUGIN=`pidof obfs-local`
	SSR_REDIR=`pidof rss-redir`
	SSR_LOCAL=`ps|grep -w rss-local|grep 23456|awk '{print $1}'`
	SSR_TUNNEL=`pidof rss-tunnel`
	DNS2SOCKS=`pidof dns2socks`
	CDNS=`pidof cdns`
	CHINADNS1=`pidof chinadns1`
	CHINADNS=`pidof chinadns`
	CHINADNSNG=`pidof chinadns-ng`
	V2RAY=`pidof v2ray`
	XRAY=`pidof xray`
	NAIVE=`pidof naive`
	HYSTERIA=`pidof hysteria`
	ANYTLS=`pidof anytls`
	HDP=`pidof https_dns_proxy`
	DMQ=`pidof dnsmasq`
	SMD=$(pidof smartdns)
	game_on=`dbus list ss_acl_mode|cut -d "=" -f 2 | grep 3`

	if [ "$ss_basic_type" == "0" ] && [ "$ss2022_active" = "1" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用SS2022/Xray,选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		[ -n "$XRAY" ] && echo "xray		工作中	pid：$XRAY" || echo "xray	未运行"
	elif [ "$ss_basic_type" == "0" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用SS-libev,选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		[ -n "$SS_REDIR" ] && echo "ss-redir	工作中	pid：$SS_REDIR" || echo "ss-redir	未运行"
		if [ -n "$V2RAY_PLUGIN" ] || [ -x /koolshare/bin/v2ray-plugin ]; then
			[ -n "$V2RAY_PLUGIN" ] && echo "v2ray-plugin	工作中	pid：$V2RAY_PLUGIN" || echo "v2ray-plugin	未运行"
		fi
		if [ -n "$OBFS_PLUGIN" ] || [ -x /koolshare/bin/obfs-local ]; then
			[ -n "$OBFS_PLUGIN" ] && echo "simple-obfs	工作中	pid：$OBFS_PLUGIN" || echo "simple-obfs	未运行"
		fi
	elif [ "$ss_basic_type" == "1" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用SSR-libev,选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		[ -n "$SSR_REDIR" ] && echo "ssr-redir	工作中	pid：$SSR_REDIR" || echo "ssr-redir	未运行"
	elif [ "$ss_basic_type" == "2" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你选择的是koolgame节点，本版本已移除koolgame支持，插件不会启动）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		echo "koolgame	已废弃	本版本不再分发koolgame二进制，插件已跳过启动以避免整链断网"
		echo "            请到【节点设置】改选SS/V2Ray/Xray/Trojan/Hysteria2/AnyTLS等其它类型节点后重新应用。"
	elif [ "$ss_basic_type" == "3" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用Xray,选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		if [ -n "$V2RAY" ] || [ -x /koolshare/bin/v2ray ]; then
			[ -n "$V2RAY" ] && echo "v2ray		工作中	pid：$V2RAY" || echo "v2ray	未运行"
		fi
		[ -n "$XRAY" ] && echo "xray		工作中	pid：$XRAY" || echo "xray	未运行"
	elif [ "$ss_basic_type" == "4" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用${ss_basic_trojan_binary:-Trojan},选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		case "$ss_basic_trojan_binary" in
			Hysteria2)
				[ -n "$HYSTERIA" ] && echo "Hysteria2		工作中	pid：$HYSTERIA" || echo "Hysteria2	未运行"
				;;
			AnyTLS)
				[ -n "$ANYTLS" ] && echo "AnyTLS		工作中	pid：$ANYTLS" || echo "AnyTLS	未运行"
				;;
			*)
				[ -n "$XRAY" ] && echo "xray		工作中	pid：$XRAY" || echo "xray	未运行"
				;;
		esac
	elif [ "$ss_basic_type" == "5" ];then
		echo_version
		echo
		echo ② 检测当前相关进程工作状态：（你正在使用NaiveProxy,选择的模式是$(get_mode_name $ss_basic_mode),国外DNS解析方案是：$(get_dns_name $ss_foreign_dns)）
		echo -----------------------------------------------------------
		echo "程序		状态	PID"
		[ -n "$NAIVE" ] && echo "naiveproxy		工作中	pid：$NAIVE" || echo "naiveproxy	未运行"
	fi

	case "$ss_basic_type" in
	0|1|3|4|5)
		if [ "$ss_foreign_dns" == "1" ];then
			[ -n "$CDNS" ] && echo "cdns		工作中	pid：$CDNS" || echo "cdns	未运行"
		elif [ "$ss_foreign_dns" == "2" ];then
			[ -n "$CHINADNS" ] && echo "chinadns	工作中	pid：$CHINADNS" || echo "chinadns	未运行"
		elif [ "$ss_foreign_dns" == "3" ];then
			if [ -n "$ss_basic_rss_obfs" ];then
				[ -n "$SSR_LOCAL" ] && echo "ssr-local	工作中	pid：$SSR_LOCAL" || echo "ssr-local	未运行"
				[ -n "$DNS2SOCKS" ] && echo "dns2socks	工作中	pid：$DNS2SOCKS" || echo "dns2socks	未运行"
			else
				if [ "$ss_basic_type" != "3" ];then
					[ -n "$SS_LOCAL" ] && echo "ss-local	工作中	pid：$SS_LOCAL" || echo "ss-local	未运行"
				fi
				[ -n "$DNS2SOCKS" ] && echo "dns2socks	工作中	pid：$DNS2SOCKS" || echo "dns2socks	未运行"
			fi
		elif [ "$ss_foreign_dns" == "4" ];then
			if [ -n "$ss_basic_rss_obfs" ];then
				[ -n "$SSR_TUNNEL" ] && echo "ssr-tunnel	工作中	pid：$SSR_TUNNEL" || echo "ssr-tunnel	未运行"
			else
				[ -n "$SS_TUNNEL" ] && echo "ss-tunnel	工作中	pid：$SS_TUNNEL" || echo "ss-tunnel	未运行"
			fi
		elif [ "$ss_foreign_dns" == "5" ];then
			if [ "$ss_basic_type" != "3" ];then
				[ -n "$SSR_LOCAL" ] && echo "ssr-local	工作中	pid：$SSR_LOCAL" || echo "ssr-local	未运行"
			fi
			[ -n "$DNS2SOCKS" ] && echo "dns2socks	工作中	pid：$DNS2SOCKS" || echo "dns2socks	未运行"
			[ -n "$CHINADNS1" ] && echo "chinadns1	工作中	pid：$CHINADNS1" || echo "chinadns1	未运行"
		elif [ "$ss_foreign_dns" == "6" ];then
			[ -n "$HDP" ] && echo "https_dns_proxy	工作中	pid：$HDP" || echo "https_dns_proxy	未运行"
		elif [ "$ss_foreign_dns" == "9" ]; then
			[ -n "$SMD" ] && echo "SmartDNS	工作中	pid：$SMD" || echo "SmartDNS	未运行"
		elif [ "$ss_foreign_dns" == "10" ]; then
			[ -n "$DNS2SOCKS" ] && echo "dns2socks	工作中	pid：$DNS2SOCKS" || echo "dns2socks	未运行"
			[ -n "$CHINADNSNG" ] && echo "ChinaDNS-NG	工作中	pid：$CHINADNSNG" || echo "ChinaDNS-NG	未运行"	
		fi
		[ "$ss_dns_china" == "13" ] &&{
			[ "$ss_foreign_dns" != "9" ] && { [ -n "$SMD" ] && echo "SmartDNS	工作中	pid：$SMD" || echo "SmartDNS	未运行"; }
		}
		;;
	esac
	[ -n "$DMQ" ] && echo "dnsmasq		工作中	pid：$DMQ" || echo "dnsmasq	未运行"

	echo -----------------------------------------------------------
	echo
	echo
	echo ③ 检测 iptables 工作状态：
	echo ----------------------------------------------------- nat表 PREROUTING 链 --------------------------------------------------------
	iptables -nvL PREROUTING -t nat
	echo
	echo ----------------------------------------------------- nat表 OUTPUT 链 ------------------------------------------------------------
	iptables -nvL OUTPUT -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS 链 --------------------------------------------------------
	iptables -nvL SHADOWSOCKS -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_EXT 链 --------------------------------------------------------
	iptables -nvL SHADOWSOCKS_EXT -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_GFW 链 ----------------------------------------------------
	iptables -nvL SHADOWSOCKS_GFW -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_CHN 链 -----------------------------------------------------
	iptables -nvL SHADOWSOCKS_CHN -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_GAM 链 -----------------------------------------------------
	iptables -nvL SHADOWSOCKS_GAM -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_GLO 链 -----------------------------------------------------
	iptables -nvL SHADOWSOCKS_GLO -t nat
	echo
	echo ----------------------------------------------------- nat表 SHADOWSOCKS_HOM 链 -----------------------------------------------------
	iptables -nvL SHADOWSOCKS_HOM -t nat
	echo -----------------------------------------------------------------------------------------------------------------------------------
	echo
	MANGLE_SHOW=""
	local rt_udp_st=$(dbus get ss_runtime_udp_state 2>/dev/null)
	{ [ -n "$game_on" ] || [ "$ss_basic_mode" == "3" ] || [ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ]; } && MANGLE_SHOW=1
	if [ -n "$MANGLE_SHOW" ]; then
		echo ------------------------------------------------------ mangle表 PREROUTING 链 -------------------------------------------------------
		iptables -nvL PREROUTING -t mangle
		echo
		case "$rt_udp_st" in
			degraded_node|degraded_plugin|degraded_kernel|off|disabled)
				echo "（当前实际 UDP 状态为 [${rt_udp_st}]，未创建 mangle SHADOWSOCKS* 插件链属于预期行为，并非异常缺失）"
				echo
				;;
			*)
				echo ------------------------------------------------------ mangle表 SHADOWSOCKS 链 -------------------------------------------------------
				iptables -nvL SHADOWSOCKS -t mangle
				echo
				for MCHAIN in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
					echo ------------------------------------------------------ mangle表 $MCHAIN 链 -------------------------------------------------------
					iptables -nvL $MCHAIN -t mangle
					echo
				done
				;;
		esac
	fi
	# DNS劫持链路：当前只保留默认 UDP/53 模式。
	echo ------------------------------------------------------ DNS劫持档位与链路 -------------------------------------------------------
	local dns_recheck_status="跳过（未具备复测条件）" dns_rc=0
	if ss_has_cmd ss_dns_recheck_runtime && ss_has_cmd nslookup; then
		if [ "$ss_basic_enable" != "1" ]; then
			dns_recheck_status="跳过（插件未启用）"
		elif [ -z "$(dbus get ss_runtime_config_revision 2>/dev/null)" ] || [ -z "$(dbus get ss_runtime_exit_generation 2>/dev/null)" ]; then
			dns_recheck_status="跳过（缺少当前运行代次）"
		else
			case "$(dbus get ss_runtime_udp_token 2>/dev/null)" in
				rebuilding-*) dns_recheck_status="跳过（配置重建中）" ;;
				*)
					dns_rc=0
					ss_dns_recheck_runtime 0 >/dev/null 2>&1 || dns_rc=$?
					case "$dns_rc" in
						0) dns_recheck_status="已执行（解析正常）" ;;
						1) dns_recheck_status="已执行（解析超时、失败或未获得IPv4）" ;;
						2) dns_recheck_status="已取消（运行代次变化，未发布旧结果）" ;;
						3) dns_recheck_status="跳过（复测间隔未到）" ;;
						*) dns_recheck_status="未确认（检测或状态发布失败）" ;;
					esac
					;;
			esac
		fi
	fi
	local dns_snap dns_rt_state="" dns_rt_source="" dns_rt_time="" dns_rt_reason="" dns_cur_rev dns_cur_gen dns_parsed
	dns_cur_rev=$(dbus get ss_runtime_config_revision 2>/dev/null)
	dns_cur_gen=$(dbus get ss_runtime_exit_generation 2>/dev/null)
	dns_snap=$(dbus get ss_runtime_dns_snapshot 2>/dev/null)
	if [ -n "$dns_snap" ]; then
		dns_parsed=$(printf '%s\n' "$dns_snap" | awk -v crev="$dns_cur_rev" -v cgen="$dns_cur_gen" '
			{
				v=s=src=t=rsn=rv=gn=""
				for(i=1;i<=NF;i++){
					p=index($i,"="); if(p<=1) continue
					k=substr($i,1,p-1); val=substr($i,p+1)
					if(k=="v") v=val
					else if(k=="state") s=val
					else if(k=="source") src=val
					else if(k=="time") t=val
					else if(k=="reason") rsn=val
					else if(k=="rev") rv=val
					else if(k=="gen") gn=val
				}
				if(v!="1" || (s!="ready" && s!="degraded" && s!="off" && s!="unknown")){
					print "unknown|||invalid_snapshot"; exit
				}
				if(crev!="" && rv!="" && rv!="-" && rv!=crev){
					print "unknown|||stale_snapshot"; exit
				}
				if(cgen!="" && gn!="" && gn!="-" && gn!=cgen){
					print "unknown|||stale_snapshot"; exit
				}
				if(t=="-") t=""
				if(src=="-") src=""
				if(rsn=="-") rsn=""
				printf "%s|%s|%s|%s\n", s, src, t, rsn
			}')
		IFS='|' read -r dns_rt_state dns_rt_source dns_rt_time dns_rt_reason <<EOF
$dns_parsed
EOF
	else
		dns_rt_state=$(dbus get ss_runtime_dns_query_state 2>/dev/null)
		dns_rt_source=$(dbus get ss_runtime_dns_query_source 2>/dev/null)
		dns_rt_time=$(dbus get ss_runtime_dns_query_time 2>/dev/null)
		dns_rt_reason=$(dbus get ss_runtime_dns_query_reason 2>/dev/null)
	fi
	echo "ss_basic_dns_hijack = [$ss_basic_dns_hijack]  (0=关闭 / 1=默认仅UDP53)  <- 用户请求值"
	echo "ss_runtime_dns_state = [$(dbus get ss_runtime_dns_state)]  <- 实际生效值"
	echo "ss_runtime_dns_text  = [$(dbus get ss_runtime_dns_text)]"
	echo "ss_runtime_dns_query_state = [$dns_rt_state]  (ready=探测成功 / degraded=查询失败或未取得IPv4；本次现场复测：${dns_recheck_status})"
	echo "ss_runtime_dns_query_meta  = [source=$dns_rt_source time=$dns_rt_time]"
	echo "ss_runtime_dns_query_reason = [$dns_rt_reason]  (timeout=超时 / no_ipv4=无有效IPv4 / query_failed=查询失败)"
	echo "ss_runtime_config_revision = [$(dbus get ss_runtime_config_revision)]"
	local active_node saved_node
	active_node=$(dbus get ss_runtime_active_node 2>/dev/null)
	saved_node="${ssconf_basic_node:-$(dbus get ssconf_basic_node 2>/dev/null)}"
	if [ -n "$active_node" ] && [ -n "$saved_node" ] && [ "$active_node" != "$saved_node" ]; then
		echo "ss_runtime_active_node     = [$active_node]  (已保存候选 ssconf_basic_node=[$saved_node] 尚未生效，当前仍运行旧节点)"
	elif [ -n "$active_node" ]; then
		echo "ss_runtime_active_node     = [$active_node]  (与已保存节点一致)"
	fi
	DNS53_LISTEN=$(awk 'FNR>1 {n=split($2,a,":"); if(toupper(a[n])=="0035") {print "yes"; exit}}' /proc/net/udp /proc/net/udp6 2>/dev/null)
	echo "  dnsmasq 存活情况：pid=[$(pidof dnsmasq)]  UDP/53监听=[${DNS53_LISTEN:-no}]（/proc内核记录）"
	echo "  dnsmasq-fastlookup 挂载=[$(mount | grep " on /usr/sbin/dnsmasq " | wc -l)]  (档位 ss_basic_dnsmasq_fastlookup=[$ss_basic_dnsmasq_fastlookup])"
	echo "  fastlookup 实际状态 ss_runtime_dns_fastlookup = [$(dbus get ss_runtime_dns_fastlookup)]"
	echo "    on=已挂载 / want_but_off=选了替换但没挂上(多为--test未通过，与当前dnsmasq配置不兼容) / off=未要求替换"
	echo "  /etc/dnsmasq.conf 的上游："
	grep -nE "^(all-servers|no-resolv|server=)" /etc/dnsmasq.conf 2>/dev/null | sed 's/^/    /'
	echo "  fastlookup 与当前配置兼容性实测（--test）："
	local dnsmasq_test_output dnsmasq_test_status
	dnsmasq_test_output=$(/koolshare/bin/dnsmasq --test -C /etc/dnsmasq.conf 2>&1)
	dnsmasq_test_status=$?
	printf '%s\n' "$dnsmasq_test_output" | sed 's/^/    /'
	echo "    exit=$dnsmasq_test_status  (非0=不兼容，mount_dnsmasq 会放弃替换)"
	echo
	echo "-- nat PREROUTING 中经 SHADOWSOCKS_DNS_* 链的 UDP/53 改道规则 --"
	iptables -t nat -S PREROUTING 2>/dev/null | grep -E "dport 53|SHADOWSOCKS_DNS_"
	echo
	echo ------------------------------------------------------ 出口 IPv4 探测状态 -------------------------------------------------------
	local exit_gen exit_snapshot exit_report exit_meta
	exit_gen=$(dbus get ss_runtime_exit_generation 2>/dev/null)
	exit_snapshot=$(dbus get ss_runtime_exit_snapshot 2>/dev/null)
	exit_report=""; exit_meta=""
	if [ -n "$exit_snapshot" ]; then
		exit_report=$(printf '%s\n' "$exit_snapshot" | awk '{for(i=1;i<=NF;i++){split($i,a,"=");if(a[1]=="v")v=a[2];if(a[1]=="gen")g=a[2];if(a[1]=="cn_ip")c=a[2];if(a[1]=="fg_ip")f=a[2]}if(v=="1" && g!="" && c!="" && f!="")print g" "c" "f}')
		exit_meta="$exit_snapshot"
	else
		# Upgrade compatibility: legacy address row only, never combine it with separate metadata.
		exit_report=$(dbus get ss_runtime_exit_report 2>/dev/null)
		exit_meta="legacy_report_only"
	fi
	echo "ss_runtime_exit_generation = [$exit_gen]"
	echo "ss_runtime_exit_report     = [$exit_report]"
	echo "ss_runtime_exit_meta       = [$exit_meta]"
	if [ -r /tmp/ss_exit_socks.owner ]; then
		echo "SOCKS 所有权记录 (/tmp/ss_exit_socks.owner 首行)：$(sed -n '1p' /tmp/ss_exit_socks.owner 2>/dev/null)"
	else
		echo "SOCKS 所有权记录 (/tmp/ss_exit_socks.owner)：无"
	fi
	if [ -x /koolshare/bin/ss-curl ]; then
		echo "探测工具：/koolshare/bin/ss-curl（已安装，内置 CA + HTTP/3）"
	else
		echo "探测工具：系统 curl（回退 CA 包存在=$([ -r /koolshare/ss/rules/ca-bundle.crt ] && echo yes || echo no)）"
	fi
	echo
	echo -----------------------------------------------------------------------------------------------------------------------------------
	echo
	# UDP代理运行时状态（与主界面状态栏第4行同源）
	echo ------------------------------------------------------ UDP代理运行时状态 -------------------------------------------------------
	# 【先重跑一次探针，再打印】—— 这是本页最容易骗人的地方，必须现场采样。
	# 主界面状态栏靠 `*/5 * * * *` 的 cron 刷新 ss_runtime_udp_probe*，而本页原来只读那份缓存，
	# 却又在同一页里现场执行 iptables -nvL 打实时计数。两者采样点相差最多 5 分钟，
	# 于是真机上出现过：实时 Game 计数已经 114 包，同一页的 probe 却还停在 4 分半钟前的
	# 「链路就绪，Game端口暂无UDP流量」。用户据此判断「HY2 的 Game 端口一个包都没走」——
	# 而实际情况是包早就进了 TPROXY，真正的故障在更下游。一个纯粹的显示问题掩盖了真故障。
	# 代价：正常路径只是一次 /proc/net/udp 读 + 几条 iptables -nvxL，几十毫秒；
	# 只有 UDP/3333 确实没监听时才会走到 cru/udp.sh 里最多 3 秒的重试循环，
	# 而那种情况本来就该等——它正在区分"核心还没绑上"和"核心根本没绑"。
	if [ -f /koolshare/ss/cru/udp.sh ]; then
		SS_UDP_SKIP_DNS_RECHECK=1 sh /koolshare/ss/cru/udp.sh >/dev/null 2>&1
		echo "（以下 probe 为打开本页时【现场重新采样】的结果，不是状态栏那份5分钟缓存）"
	fi
	echo "档位(配置层) ss_runtime_udp_state = [$(dbus get ss_runtime_udp_state)]"
	echo "             ss_runtime_udp_text  = [$(dbus get ss_runtime_udp_text)]"
	echo "实测(运行层) ss_runtime_udp_probe = [$(dbus get ss_runtime_udp_probe)]  @$(dbus get ss_runtime_udp_probe_time)"
	echo "             ss_runtime_udp_probe_text = [$(dbus get ss_runtime_udp_probe_text)]"
	echo "  说明：probe 取值 —— off(未启用/档位关)，QUIC档也检查监听/路由/规则"
	echo "        ok(链路就绪，本次采样无新增) / flow(本插件TPROXY计数有新增)"
	echo "        warn(状态未知，需要重新应用配置)"
	echo "        unsupported(该节点/协议提供不了UDP加速，换节点即可，【不是故障】)"
	echo "        fail(该生效却没立起来，或内核/环境故障 —— 这才是真红灯)"
	echo "  上一次采样的Game计数 ss_runtime_udp_probe_game_prev = [$(dbus get ss_runtime_udp_probe_game_prev)]"
	echo "  上一次Game计数采样时间 ss_runtime_udp_probe_game_prev_t = [$(dbus get ss_runtime_udp_probe_game_prev_t)]"
	echo "  上一次TPROXY计数 ss_runtime_udp_probe_tproxy_prev = [$(dbus get ss_runtime_udp_probe_tproxy_prev)]"
	echo "  计数只能证明本机入口或TPROXY命中，不能证明远端UDP应答或Game流量已走代理。"
	echo "    probe 判 flow/ok 看的是【两次采样之间的增量】而不是累计值：累计值是自建链以来的，"
	echo "    一旦大于0就永久粘住，流量停了也永远显示【有流量】。停滞流与活跃流必须区分得开。"

	echo
	# Hysteria2 的透明UDP自 5.3.0 起结构性下线，这里明说原因，免得又去查"是不是开关没开"。
	if [ "$ss_basic_type" == "4" ] && [ "$ss_basic_trojan_binary" == "Hysteria2" ]; then
		echo "-- Hysteria2 透明UDP（已下线，非故障）--"
		echo "  hysteria 的 udpTProxy 只把每个 (src,dst) 的首包交给通配监听器，随后建一个 connected"
		echo "  IP_TRANSPARENT socket，指望内核把该四元组的后续包直接投递给它。这个接管靠 xt_TPROXY"
		echo "  的两段查找（先 established 后 listener），而 UDP 的 established 那段是 2.6.37 才进主线的，"
		echo "  本固件内核是 2.6.36.4，没有。于是每个包都落回通配监听器、每包新建一次会话："
		echo "  服务端按 SessionID 分配出站 socket，游戏服务器看到的源端口每包都在变，会话建不起来。"
		echo "  实测：同一 (src,dst) 对 11 秒内 22 次 newPair，各自 20 秒后超时关闭。"
		echo "  Xray 不受影响——它的 dokodemo-door 在用户态自己做 (src,dst) 分流，不依赖内核接管。"
		echo "  要 UDP/游戏加速请改用 Xray 系节点（VLESS/VMess/Trojan）。"
		echo
	fi
	echo "-- ip rule / table 310 --"
	ip rule show 2>/dev/null | grep -E "310|fwmark"
	ip route show table 310 2>/dev/null
	echo "-- SSH端口跳过：开关[$ss_basic_ssh_bypass] 目的TCP端口[${ss_basic_ssh_port:-22}] --"
	echo "  nat主链/OUTPUT专属链及filter中的端口RETURN优先于本插件代理规则；仅影响新连接。"
	iptables -t nat -S SHADOWSOCKS_OUT 2>/dev/null
	echo
	echo "-- UDP/3333 透明入站监听 --"
	if [ -r /tmp/ss_udp_core.owner ]; then
		echo "  核心所有权记录 (/tmp/ss_udp_core.owner)：$(cat /tmp/ss_udp_core.owner 2>/dev/null)"
	else
		echo "  核心所有权记录 (/tmp/ss_udp_core.owner)：无"
	fi
	# 以 /proc/net/udp 为准：内核直出，不依赖 busybox netstat 的裁剪情况。
	# 3333 = 0x0D05，第2列是 local_address(HEXIP:HEXPORT)。
	PROC_HIT=""
	for f in /proc/net/udp /proc/net/udp6; do
		[ -r "$f" ] || continue
		L=$(awk 'NR>1 { n=split($2, a, ":"); if (toupper(a[n]) == "0D05") print FILENAME": "$0 }' "$f" 2>/dev/null)
		[ -n "$L" ] && { echo "$L"; PROC_HIT=1; }
	done
	[ -n "$PROC_HIT" ] || echo "（/proc/net/udp{,6} 里没有 :0D05 —— 核心确实没在 UDP/3333 上监听）"
	[ -z "$PROC_HIT" ] || echo "  行末 drops 为该 socket 生命周期内累计接收丢弃记账；需在同一 owner/inode 下比较增量，不能当作业务端到端丢包率，也不能据此确定原因。"
	ss_status_udp_socket_sample
	echo "  [对照] netstat -unl（busybox 的 -l 对无连接的 UDP 语义依编译而异，仅供参考）："
	netstat -unl 2>/dev/null | grep -E "[:.]3333[[:space:]]" || echo "  （netstat 无输出或不可用）"
	echo
	echo "-- QUIC 优先探测与自动回退状态 --"
	local qauto_sw qmeta qsample qup qage
	qauto_sw=$(dbus get ss_basic_quic_auto 2>/dev/null)
	echo "  开关 ss_basic_quic_auto    = [${qauto_sw:-0}]"
	echo "  策略 ss_runtime_quic_policy = [$(dbus get ss_runtime_quic_policy 2>/dev/null)]  (quic_allowed=放行QUIC / prefer_tcp=优先TCP / unavailable=不适用 / off=关闭)"
	echo "  样本 ss_runtime_quic_state  = [$(dbus get ss_runtime_quic_state 2>/dev/null)]"
	qmeta=$(dbus get ss_runtime_quic_meta 2>/dev/null)
	echo "  明细 ss_runtime_quic_meta   = [$qmeta]"
	qsample=$(printf '%s\n' "$qmeta" | awk '{for(i=1;i<=NF;i++)if($i~/^sample_up=/){sub(/^sample_up=/,"",$i);print $i;exit}}')
	qup=$(cut -d. -f1 /proc/uptime 2>/dev/null)
	qage="未知"
	case "$qsample:$qup" in ''|:*|*:|*[!0-9:]*) ;; *) [ "$qup" -lt "$qsample" ] || qage="$((qup - qsample)) 秒" ;; esac
	echo "  QUIC 样本年龄：$qage（sample_up 为样本发布时间；ok_up 仅为最近成功时刻）"
	if [ -r /tmp/ss_quic_probe.owner ]; then
		echo "  探针桥所有权 (/tmp/ss_quic_probe.owner)：$(sed -n '1p' /tmp/ss_quic_probe.owner 2>/dev/null)"
	else
		echo "  探针桥所有权 (/tmp/ss_quic_probe.owner)：无"
	fi
	if iptables -t filter -S SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1; then
		echo "  跨模式 filter/SHADOWSOCKS_QUIC_GUARD："
		iptables -nvL SHADOWSOCKS_QUIC_GUARD -t filter 2>/dev/null | sed 's/^/    /'
	fi
	echo -----------------------------------------------------------------------------------------------------------------------------------
	echo
	# filter层境外流量兜底guard（大陆白名单模式）
	if [ "$ss_basic_mode" == "2" ]; then
		echo ------------------------------------------------------ filter表 SHADOWSOCKS_FWD 链（按ACL范围兜底TCP/QUIC） -------------------------------------------------------
		iptables -nvL SHADOWSOCKS_FWD -t filter
		for guard_chain in SHADOWSOCKS_FWD_GFW SHADOWSOCKS_FWD_CHN SHADOWSOCKS_FWD_GAM SHADOWSOCKS_FWD_GLO SHADOWSOCKS_FWD_HOM; do
			iptables -nvL "$guard_chain" -t filter
		done
		echo
		if ss_has_cmd ip6tables; then
			echo ------------------------------------------------------ filter表 SHADOWSOCKS_IPV6 链 -------------------------------------------------------
			ip6tables -nvL SHADOWSOCKS_IPV6 -t filter
			echo
		fi
	fi
	echo -----------------------------------------------------------------------------------------------------------------------------------
	echo
	echo "④ 内核瓶颈与 Xray 运行观测（Merlin 380 / 2.6.36.4）："
	echo -----------------------------------------------------------------------------------------------------------------------------------
	local ct_cnt="" ct_max="" ct_udp="" ct_udp_st="" ctf_dis="" ctf_force="" ctf_loaded="no"
	[ -r /proc/sys/net/netfilter/nf_conntrack_count ] && ct_cnt=$(cat /proc/sys/net/netfilter/nf_conntrack_count 2>/dev/null)
	[ -r /proc/sys/net/netfilter/nf_conntrack_max ] && ct_max=$(cat /proc/sys/net/netfilter/nf_conntrack_max 2>/dev/null)
	[ -r /proc/sys/net/netfilter/nf_conntrack_udp_timeout ] && ct_udp=$(cat /proc/sys/net/netfilter/nf_conntrack_udp_timeout 2>/dev/null)
	[ -r /proc/sys/net/netfilter/nf_conntrack_udp_timeout_stream ] && ct_udp_st=$(cat /proc/sys/net/netfilter/nf_conntrack_udp_timeout_stream 2>/dev/null)
	echo "  conntrack 占用：${ct_cnt:-未知} / ${ct_max:-未知}（UDP timeout=${ct_udp:-未知}s, stream=${ct_udp_st:-未知}s）"
	if ss_has_cmd nvram; then
		ctf_dis=$(nvram get ctf_disable 2>/dev/null)
		ctf_force=$(nvram get ctf_disable_force 2>/dev/null)
	fi
	if [ -r /proc/modules ] && awk '$1=="ctf" || $1=="fa" {found=1} END {exit !found}' /proc/modules 2>/dev/null; then
		ctf_loaded="yes"
	fi
	echo "  Broadcom CTF/FA：ctf_disable=[${ctf_dis:-未设}] ctf_disable_force=[${ctf_force:-未设}] 内核模块已加载=[$ctf_loaded]"
	echo "    说明：模块已加载仅表示内核存在 ctf/fa，不代表已证实特定流量被加速绕过。"
	if [ -n "$XRAY" ]; then
		local xpid xrss="" xsize="" xthr="" xenv=""
		xpid=$(printf '%s\n' "$XRAY" | awk '{print $1}')
		if [ -r "/proc/$xpid/status" ]; then
			xrss=$(awk '/^VmRSS:/ {print $2 " " $3; exit}' "/proc/$xpid/status" 2>/dev/null)
			xsize=$(awk '/^VmSize:/ {print $2 " " $3; exit}' "/proc/$xpid/status" 2>/dev/null)
			xthr=$(awk '/^Threads:/ {print $2; exit}' "/proc/$xpid/status" 2>/dev/null)
		fi
		if ss_has_cmd tr && [ -r "/proc/$xpid/environ" ]; then
			xenv=$(tr '\000' '\n' < "/proc/$xpid/environ" 2>/dev/null | grep -E '^(GOMEMLIMIT|GOGC)=' | tr '\n' ' ')
		fi
		echo "  Xray 进程资源（pid=$xpid）：VmRSS=[${xrss:-未知}] VmSize=[${xsize:-未知}] Threads=[${xthr:-未知}] ${xenv}"
	fi
	local is_xray_node=0
	if [ "$ss_basic_type" = "3" ] || [ "$ss2022_active" = "1" ] || { [ "$ss_basic_type" = "4" ] && { [ "$ss_basic_trojan_binary" = "Trojan" ] || [ "$ss_basic_trojan_binary" = "Trojan-Go" ]; }; }; then
		is_xray_node=1
	fi
	if [ "$is_xray_node" = "1" ] || [ -n "$XRAY" ]; then
		local xjq="" xcfg="${SS_V2RAY_CONFIG_FILE:-/koolshare/ss/v2ray.json}" xlog="error" xsummary=""
		if [ -x /koolshare/bin/jq ]; then
			xjq="/koolshare/bin/jq"
		elif ss_has_cmd jq; then
			xjq="jq"
		fi
		if [ -r "$xcfg" ] && [ -n "$xjq" ]; then
			xlog=$("$xjq" -r 'if (.log.loglevel // "") == "" then "error" else .log.loglevel end' "$xcfg" 2>/dev/null)
			[ -n "$xlog" ] || xlog="error"
			xsummary=$("$xjq" -r '
				def non_empty($d): if (. // "") == "" then $d else . end;
				def vless_flow($x):
					if ($x.settings.vnext | type) == "array" then ($x.settings.vnext[0].users[0].flow | non_empty("none"))
					else ($x.settings.flow | non_empty("none")) end;
				(.outbounds // [] | map(select((.tag // "") != "fragment")) | .[0] // {}) as $o
				| ((.outbounds // [] | map(select(.tag == "agentout-udp")) | .[0]) // {}) as $ou
				| ((.inbounds // [] | map(select(.tag == "in-redir")) | .[0])
				   // (.inbounds // [] | map(select(.port == 3333 and (.settings.network // "") == "tcp")) | .[0])
				   // (.inbounds // [] | map(select(.port == 3333)) | .[0])
				   // {}) as $in
				| "protocol=[" + ($o.protocol | non_empty("unknown")) + "] "
				  + (if ($o.protocol // "") == "vless" then "schema=[" + (if ($o.settings.vnext | type) == "array" then "vnext" else "flat" end) + "] " else "" end)
				  + "network=[" + ($o.streamSettings.network | non_empty("tcp")) + "] "
				  + (if ($o.streamSettings.tcpSettings.header.type // "") != "" then "tcpHeader=[" + $o.streamSettings.tcpSettings.header.type + "] " else "" end)
				  + "security=[" + ($o.streamSettings.security | non_empty("none")) + "] "
				  + "flow=[" + vless_flow($o) + "] "
				  + (if ($o.protocol // "") == "vless" and (($o.settings.vnext | type) == "array") then "packetEncoding=[" + ($o.settings.vnext[0].users[0].packetEncoding | non_empty("none")) + "] " else "" end)
				  + (if ($ou.tag // "") == "agentout-udp" then "udp_flow=[" + vless_flow($ou) + "] " else "" end)
				  + "mux=[" + (if $o.mux.enabled == true then "on" else "off" end) + "] "
				  + "sniffing=[" + (if $in.sniffing.enabled == true then "on" else "off" end) + "] "
				  + "loglevel=[" + (.log.loglevel | non_empty("error")) + "]"
			' "$xcfg" 2>/dev/null)
			[ -n "$xsummary" ] && echo "  Xray 有效出站摘要（脱敏，源自磁盘配置）：$xsummary"
		else
			echo "  Xray 有效出站摘要（脱敏，源自磁盘配置）：配置文件不存在或 jq 不可用"
		fi
		echo "  Xray 流量嗅探开关：ss_basic_xray_sniffing=[${ss_basic_xray_sniffing:-0}]"
		if [ ! -e /tmp/v2ray_log.log ]; then
			echo "  Xray 错误日志（/tmp/v2ray_log.log）：日志文件不存在"
		elif [ -s /tmp/v2ray_log.log ]; then
			echo "  Xray 最近错误日志（/tmp/v2ray_log.log 尾 20 行）："
			awk '{ buf[NR % 20] = $0; n = NR } END { start = (n > 20 ? n - 20 + 1 : 1); for (i = start; i <= n; i++) print "    " buf[i % 20] }' /tmp/v2ray_log.log 2>/dev/null
		else
			echo "  Xray 错误日志（/tmp/v2ray_log.log）：文件为空（无 ${xlog} 级日志输出）"
		fi
		echo "    说明：当前 loglevel=[${xlog}] 仅记录该级别及以上日志；普通 xtls-rprx-vision 拒绝 UDP/443 属于 Info 级，默认不会写入此文件。"
	fi
	echo -----------------------------------------------------------------------------------------------------------------------------------
	echo
}

probe_xray_version(){
	local req="$1" bin="${SS_XRAY_BIN:-/koolshare/bin/xray}" ver=""
	dbus remove ss_xray_probe_req >/dev/null 2>&1
	if [ -x "$bin" ]; then
		ver=$("$bin" -version 2>/dev/null | head -n 1 | awk '{sub(/^v/, "", $2); print $2}')
		ver=${ver#v}
		case "$ver" in
			''|*[!0-9A-Za-z._-]*) ver="" ;;
		esac
	fi
	[ -n "$ver" ] && dbus set "ss_basic_xray_version=$ver" >/dev/null 2>&1
	dbus set "ss_runtime_xray_probe=v=1 req=$req ver=${ver:-unknown}" >/dev/null 2>&1
	return 0
}

diagnostic_report(){
	local token="$1" key
	[ -z "$token" ] || printf 'SS_DIAG %s\n' "$token"
	echo "正在读取本机进程和 IPv4 路由…"
	if ! ss_basic_enable=$(dbus get ss_basic_enable); then
		echo "读取插件启用状态失败，请检查 dbus 服务。"
		[ -z "$token" ] || printf 'SS_DIAG_ERROR %s\n' "$token"
		return 1
	fi
	if [ "$ss_basic_enable" = "1" ]; then
		for key in ssconf_basic_node ss_basic_type ss_basic_mode ss_basic_method ss_basic_rss_protocol ss_basic_rss_obfs \
			ss_basic_koolgame_udp ss_basic_v2ray_use_json ss_basic_trojan_binary ss_basic_udp_sync \
			ss_basic_xray_sniffing ss_basic_dns_hijack ss_basic_dnsmasq_fastlookup ss_basic_ssh_bypass ss_basic_ssh_port \
			ss_dns_china ss_foreign_dns ss_basic_xray_version ss_basic_hysteria_version \
			ss_basic_naive_version ss_basic_anytls_version; do
			export "$key=$(dbus get "$key")"
		done
		check_status
	else
		echo "插件未启用。"
	fi
	[ -z "$token" ] || printf 'SS_DIAG_END %s\n' "$token"
}

probe_req=$(dbus get ss_xray_probe_req 2>/dev/null)
case "$probe_req" in
	''|*[!0-9-]*) ;;
	*)
		probe_xray_version "$probe_req"
		exit 0
		;;
esac

# The firmware streams command output to /cmdRet_check.htm. Keep the last report
# in its existing file for command-line users and cached versions of the page.
token=$(dbus get ss_runtime_diag_request)
case "$token" in ''|*[!0-9-]*) token= ;; esac
[ ! -t 1 ] || token=
report_dir=$(ss_private_dir /tmp/ss_proc_status) || { diagnostic_report "$token"; exit $?; }
trap 'rm -rf "$report_dir"' EXIT
trap 'exit 1' HUP INT TERM
umask 077
diagnostic_report "$token" 2>&1 | tee "$report_dir/report" || exit 1
printf 'XU6J03M6\n' >> "$report_dir/report" && mv -f "$report_dir/report" /tmp/ss_proc_status.log
