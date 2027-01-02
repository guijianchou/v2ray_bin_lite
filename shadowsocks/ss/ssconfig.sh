#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

# 安装器会从 /tmp/shadowsocks/ss 执行新版本 stop，按脚本位置加载同包 helper。
. "$(dirname "$0")/../scripts/ss_xray_config.sh"
. "$(dirname "$0")/../scripts/ss_socket.sh"
. "$(dirname "$0")/../scripts/ss_hy2.sh"
. "$(dirname "$0")/../scripts/ss_dns.sh"
. "$(dirname "$0")/../scripts/ss_lifecycle.sh"
. "$(dirname "$0")/../scripts/ss_config_snapshot.sh"
. "$(dirname "$0")/../scripts/ss_quic_guard.sh"

source /koolshare/scripts/base.sh
source helper.sh
ACTION=${1:-$ACTION}
LOCK_FILE=/var/lock/koolss.lock
# Variable definitions
. "$(dirname "$0")/../scripts/ss_compat.sh"
LOG_FILE=/tmp/syslog.log
CONFIG_FILE=/koolshare/ss/ss.json
V2RAY_CONFIG_FILE_TMP="/tmp/v2ray_tmp.json"
V2RAY_CONFIG_FILE="/koolshare/ss/v2ray.json"
NAIVE_CONFIG_FILE="/koolshare/ss/naive.json"
NAIVE2_CONFIG_FILE="/koolshare/ss/naive2.json"
HY2_CONFIG_FILE="/koolshare/ss/hysteria.json"
HY2_GLOBAL_CONFIG_FILE="/tmp/hysteria_global.json"
LOCK_FILE=/var/lock/koolss.lock
DNSF_PORT=7913
DNSC_PORT=53
initialize_runtime(){
dbus set ss_basic_version_local=`cat /koolshare/ss/version`
ISP_DNS1=$(nvram get wan0_dns|sed 's/ /\n/g'|grep -v 0.0.0.0|grep -v 127.0.0.1|sed -n 1p)
ISP_DNS2=$(nvram get wan0_dns|sed 's/ /\n/g'|grep -v 0.0.0.0|grep -v 127.0.0.1|sed -n 2p)
IFIP_DNS1=`echo $ISP_DNS1|grep -E "([0-9]{1,3}[\.]){3}[0-9]{1,3}|:"`
IFIP_DNS2=`echo $ISP_DNS2|grep -E "([0-9]{1,3}[\.]){3}[0-9]{1,3}|:"`
gfw_on=`ss_config_list ss_acl_mode_|cut -d "=" -f 2 | grep -E "1"`
chn_on=`ss_config_list ss_acl_mode_|cut -d "=" -f 2 | grep -E "2|3|4"`
all_on=`ss_config_list ss_acl_mode_|cut -d "=" -f 2 | grep -E "5"`
lan_ipaddr=$(nvram get lan_ipaddr)
ip_prefix_hex=`nvram get lan_ipaddr | awk -F "." '{printf ("0x%02x", $1)} {printf ("%02x", $2)} {printf ("%02x", $3)} {printf ("00/0xffffff00\n")}'`
[ "$ss_basic_mode" == "4" ] && ss_basic_mode=3
game_on=`ss_config_list ss_acl_mode|cut -d "=" -f 2 | grep 3`
# 有逐主机 ACL 时，「剩余主机」也是有效的游戏模式需求。
[ "$ss_acl_default_mode" == "3" ] && [ -n "$(ss_config_list ss_acl_mode_)" ] && game_on=3
[ -n "$game_on" ] || [ "$ss_basic_mode" == "3" ] || [ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ] && mangle=1
ss_basic_password=$(printf '%s' "$ss_basic_password" | base64_decode)
ARG_V2RAY_PLUGIN=""

if [ "$ss_basic_type" == "0" ];then
	case $ss_basic_method in
		2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305|none) SS2022="Y";;
		*)             SS2022="N";;
	esac
fi
[ "$SS2022" == "Y" ] && ss_basic_type="3"

	# 兼容3.8.9及其以下
	[ -z "$ss_basic_type" ] && {
		if [ -n "$ss_basic_rss_protocol" ];then
			ss_basic_type="1"
		else
			if [ -n "$ss_basic_koolgame_udp" ];then
				ss_basic_type="2"
			else
				if [ -n "$ss_basic_v2ray_use_json" ];then
					ss_basic_type="3"
				else
					ss_basic_type="0"
				fi
			fi
		fi
	}

# 游戏模式仅支持SS协议(ss-libev, type 0)节点：其它协议(SSR/V2Ray/Xray/Trojan/Naive/Hysteria2/
# AnyTLS，含经xray运行的SS2022)跑游戏模式的全量UDP透明代理对路由器负载过重，UDP需求已由
# 「同步UDP与TCP」三档(关闭/仅代理QUIC/全量UDP)覆盖。非SS节点下强制回退并按新状态重算mangle。
if [ "$ss_basic_type" != "0" ];then
	if [ "$ss_basic_mode" == "3" ];then
		echo_date "游戏模式仅支持SS协议节点，已自动回退为大陆白名单模式！UDP需求请使用【同步UDP与TCP】功能。"
		ss_basic_mode=2
		dbus set ss_basic_mode=2
	fi
	if [ -n "$game_on" ];then
		echo_date "访问控制中的游戏模式主机仅支持SS协议节点，其TCP按大陆白名单处理，UDP按【同步UDP与TCP】档位处理。"
		game_on=""
	fi
	# 剩余主机默认模式若为游戏模式同样降级（仅运行时，UI由主模式联动刷新）
	[ "$ss_acl_default_mode" == "3" ] && ss_acl_default_mode=2
	# game_on已清空且mode!=3，mangle仅由「同步UDP与TCP」档位决定
	mangle=""
	[ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ] && mangle=1
fi

# 5.3.0-beta2 删除“全部/2”，复选框只保存 0/1。旧值 2 与空值/损坏值归一为默认开启；
# 0 是用户明确取消勾选，必须保留。
case "$ss_basic_dns_hijack" in
	0|1) ;;
	2)
		echo_date "【DNS劫持】：旧【全部】档已删除，已迁移为仅劫持 UDP/53 的【默认】档。"
		;;
	*) echo_date "【DNS劫持】：配置值无效，已恢复为【默认】档。" ;;
esac
if [ "$ss_basic_dns_hijack" != "0" ] && [ "$ss_basic_dns_hijack" != "1" ];then
	ss_basic_dns_hijack="1"
	dbus set ss_basic_dns_hijack=1
fi

# UDP透明入站能力校验："同步UDP与TCP"三档(0关闭/2仅QUIC/1全量)与游戏模式共用此判定，
# 档位即开关，无额外门禁。支持透明UDP的核心：
# - ss-redir系(type 0/1: ss-redir/rss-redir)：ss-redir原生 -U + mangle TPROXY→3333；
# - Xray系(type 3: v2ray/xray/ss2022, type 4: Trojan/Trojan-Go)：dokodemo拆分入站
#   in-redir(tcp,redirect)+in-tproxy(udp,tproxy带sockopt.tproxy)，见xray_in_redir/xray_in_tproxy，
#   祖传"单inbound tcp,udp缺sockopt.tproxy导致UDP黑洞"已从结构上消除。
# naive/anytls 走到这里是本插件未配置透明UDP入站；Hysteria2 则是下面单列的内核架构限制，
# 不能再归因成“缺配置”或“构建不认 udpTProxy”。本项目 AnyTLS 的 -nat 实现仅有 IPv4 TCP。
# 注意filter层兜底guard的适用范围：apply_forward_guard 首行就是 [ "$ss_basic_mode" == "2" ] || return 0，
# 即"境外QUIC被拦截促TCP回退"只在【大陆白名单/游戏模式】成立；gfwlist/全局/回国模式下没有这道
# guard，降级后境外UDP（含QUIC）就是明文直连——凡对用户描述此行为处一律要带上模式限定，不能含糊承诺。
# 失败路径均fail-safe：内核无TPROXY/fwmark冲突由load_tproxy探测后降级mangle，不黑洞；
# 是否"不泄漏"取决于主模式是否为2（见上），由 write_udp_runtime_state 按模式回写真实文案。
# 运行时UDP状态追踪：档位在下面会被多处就地降级（节点核心能力、内核TPROXY可用性、fwmark/table冲突），
# 且这些降级只改内存变量、不写dbus，于是Web端永远显示用户选的档位而不是实际生效的档位。
# 这里先记下"用户请求值"与"降级原因"，由apply_nat_rules结尾统一回写 ss_runtime_udp_* 供状态面板显示。
SS_UDP_REQ="$ss_basic_udp_sync"
SS_UDP_DEGRADE=""
udp_tproxy_supported="0"

# ---- Hysteria2 的透明 UDP：本固件内核上【结构性不可用】，已在 5.3.0 下线 ----
# 这不是"插件没配"，也不是"这份构建不认 udpTProxy"，更不是服务端不给 UDP ——
# 前两轮实机把这三种猜测都排除了（服务端握手明确返回 udpEnabled=true）。
# 真正的成因在内核：
#   hysteria 的 udpTProxy 只把每个 (src,dst) 的【首包】交给 0.0.0.0:3333 那个通配监听器，
#   随后 tproxy.DialUDP() 建一个 connected 的 IP_TRANSPARENT socket，
#   指望内核把该四元组的后续包直接投递给它（见 app/internal/tproxy/udp_linux.go:36-38 的注释）。
#   这个"接管"靠的是 xt_TPROXY 的两段查找：先按原始四元组查 established socket，
#   查不到才回落到 --on-port 指定的 listener。UDP 的 established 那一段是 2.6.37 才进主线的，
#   而本插件只支持 Merlin AM380 的 2.6.36.4 内核 —— 那一段不存在。
# 于是每一个游戏包都落回通配监听器，hysteria 对【每个包】都新建一次会话：
#   每包一个新 SessionID -> 服务端按 SessionID 分配出站 socket -> 游戏服务器看到的源端口每包都在变
#   -> 会话永远建立不起来；同时几十个孤儿 session 空转到 20s 超时才关，白烧 CPU 和服务端资源。
# 实机证据（debug 日志，同一 src/dst 对 11 秒内 22 次 connect，20 秒后逐条 closed）见 README。
#
# Xray 为什么不受影响：dokodemo-door 的 tproxy 入站根本不依赖内核接管 ——
# 所有包都留在那一个通配监听器上，逐包读 IP_ORIGDSTADDR，(src,dst)->session 的 demux
# 在【用户态】自己做，与内核版本无关。所以 VLESS/VMess/Trojan 走 Xray 的 UDP 是好的。
#
# 因此这里对 Hysteria2 一律判 0。要恢复需要给 hysteria 打用户态 demux 补丁并重新编译，
# 那属于换二进制的范畴，不是本插件配置层能解决的问题（方案与补丁思路见 README）。
case "$ss_basic_type" in
	0|1|3) udp_tproxy_supported="1" ;;
	4) case "$ss_basic_trojan_binary" in
	     Trojan|Trojan-Go) udp_tproxy_supported="1" ;;
	     # Hysteria2 不在此列：见上面整段说明。界面上的 UDP 开关与日志级别档位
	     # 已随 5.3.0 一并移除，不再留一个"打开也没用"的旋钮误导人。
	   esac ;;
esac

# ---- 传输层能不能承载 UDP：只看核心类型是不够的 ----
# 上面那个 case 判的是"核心有没有透明UDP入站监听器"，但那只是本机这一侧。
# 还有第二个前提：UDP 能不能真的穿过隧道到服务端。ss-libev 系（type 0/1）挂 SIP003 插件时
# 这个前提不成立：
#   ss_arg() 在 ss_basic_ss_v2ray_plugin==2 时拼出 --plugin obfs-local（simple-obfs），
#   而 start_ss_redir 是 `$BIN -c $CONFIG_FILE $ARG_V2RAY_PLUGIN -u ...`。
#   simple-obfs 是【纯 TCP】的 SIP003 插件，没有 UDP 通路；ss-redir 的 -u 会把 UDP
#   直接发到 server:port、完全绕过插件。服务端那个端口在等 obfs 包装过的流量
#   （或者那根本是 CDN 边缘），于是 UDP 进黑洞。
#
# 后果分两档看，这正好解释了"仅代理QUIC 实测通过、QUIC+Game 却会掉线"：
#   仅代理QUIC(档2)：QUIC 被黑洞 -> 浏览器拿不到 UDP 应答 -> 自动回退 TCP -> 经插件正常走。
#                    用户看到网页能开、源IP也藏住了，【黑洞是隐形的】。
#                    也就是说"档2 实测通过"并不能证明该节点能承载 UDP。
#   QUIC+Game(档3)：Game 端口的 UDP 没有 TCP 回退路径，游戏直接不通。
#                   若节点是 CDN/CF 前置的，还在往 CDN 边缘打它不认识的 UDP，
#                   被限流/封禁后连 TCP 一起失败 —— 表现就是"换完节点一会就掉线"。
#
# 所以这里把它并入能力判定并给独立的降级原因，让状态栏能说清到底卡在哪一层。
if [ "$udp_tproxy_supported" == "1" ] && { [ "$ss_basic_type" == "0" ] || [ "$ss_basic_type" == "1" ]; }    && [ "$ss_basic_ss_v2ray_plugin" == "2" ] && [ -n "$ss_basic_ss_v2ray_plugin_opts" ]; then
	udp_tproxy_supported="0"
	SS_UDP_PLUGIN_BLOCK=1
fi

if [ "$udp_tproxy_supported" != "1" ]; then
	if [ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ] || [ -n "$game_on" ] || [ "$ss_basic_mode" == "3" ]; then
	  # Hysteria2 单独说：它不是"插件没配"，是本固件内核缺 UDP established 接管，
	  # hysteria 的 udpTProxy 架构在这个内核上必然退化成一包一会话。归因与处置都和别的降级不同。
	  if [ "$ss_basic_type" == "4" ] && [ "$ss_basic_trojan_binary" == "Hysteria2" ]; then
		echo_date "当前是 Hysteria2 节点：本固件内核(2.6.36.4)的 xt_TPROXY 不做 UDP 的 established 接管，"
		echo_date "而 hysteria 的 udpTProxy 恰好依赖它 —— 实测每个游戏包都会被当成新会话，"
		echo_date "服务端每包换一个出站源端口，游戏永远连不上，同时几十个孤儿会话空转烧CPU。"
		echo_date "所以 5.3.0 起 Hysteria2 一律只做TCP透明代理，界面上的UDP开关已移除。"
		echo_date "要用「同步UDP与TCP」/游戏UDP，请改用 Xray 系节点（VLESS/VMess/Trojan）——"
		echo_date "它的 dokodemo-door 在用户态自己做 (src,dst) 分流，不依赖内核接管，本内核上工作正常。"
		SS_UDP_DEGRADE="hy2_udp_kernel"
	  else
		# 兜底话术必须随主模式变化：filter层guard只在主模式2建链，别的模式下没有任何QUIC拦截。
		if [ "$ss_basic_mode" == "2" ]; then
			echo_date "本插件未为当前节点类型(naive/hysteria2/anytls)配置透明UDP入站，UDP同步/游戏UDP无法透明代理，已降级纯TCP（境外QUIC由filter层拦截促TCP回退，其余境外UDP直连）。"
		else
			echo_date "本插件未为当前节点类型(naive/hysteria2/anytls)配置透明UDP入站，UDP同步/游戏UDP无法透明代理，已降级纯TCP（当前主模式没有filter层兜底，境外UDP含QUIC一律明文直连）。"
		fi
		SS_UDP_DEGRADE="node"
		if [ "$SS_UDP_PLUGIN_BLOCK" == "1" ];then
			echo_date "！！！更正上一行的归因：本节点核心(ss-redir)本身是有透明UDP能力的，卡在【传输层】——"
			echo_date "！！！当前启用了 SIP003 插件 simple-obfs，它是纯TCP插件没有UDP通路，"
			echo_date "！！！而 ss-redir 的 -u 会把 UDP 直接发往 server:port 绕过插件，服务端不认这种流量。"
			echo_date "！！！若该节点是 CDN/CF 前置的，持续发送不被识别的 UDP 还可能招致限流，进而连 TCP 一起不稳。"
			echo_date "！！！要用 Game 端口代理，请改用不依赖 SIP003 插件的节点（如 Xray 的 VLESS/VMess，UDP 在流内隧道化）。"
			SS_UDP_DEGRADE="plugin"
		fi
	  fi
	fi
	ss_basic_udp_sync="0"
	mangle=""
	# Hysteria2 与透明UDP保持互斥；CLI/旧备份绕过界面时也持久化关闭。
	if [ "$ss_basic_type" == "4" ] && [ "$ss_basic_trojan_binary" == "Hysteria2" ]; then
		dbus set ss_basic_udp_sync=0
	fi
fi

# SSR(type 1) 的 obfs 是协议内置的，部分 obfs（如 tls1.2_ticket_auth）同样是 TCP 语义，
# 服务端是否接受 UDP 取决于其实现，本地无法可靠判定 —— 只告警不强制降级，避免过度限制。
if [ "$ss_basic_type" == "1" ] && [ -n "$ss_basic_rss_obfs" ] && [ "$ss_basic_rss_obfs" != "plain" ]    && { [ "$ss_basic_udp_sync" == "3" ] || [ -n "$game_on" ] || [ "$ss_basic_mode" == "3" ]; }; then
	echo_date "提示：SSR节点当前 obfs 为【$ss_basic_rss_obfs】，部分 obfs 是TCP语义、服务端可能不接受UDP。"
	echo_date "提示：Game端口若出现丢包或一会儿掉线，请先把 obfs 换成 plain 或改用其它协议节点验证。"
fi

# 普通 xtls-rprx-vision（非 -udp443）会在 Xray 内核中主动拒绝 UDP/443（QUIC），但允许非 443 UDP：
# - 若用户开启【QUIC 优先探测，失败自动回退 TCP】（ss_basic_quic_auto=1）且当前为受控手动
#   VLESS+TCP+(TLS/REALITY)+Vision 节点、档位为 2（仅QUIC）或 3（QUIC+Game）：
#   TCP 保留原流控，UDP 透明入站与探针使用客户端派生出站 xtls-rprx-vision-udp443（服务端保持普通
#   xtls-rprx-vision 即可）；启动初期先优先 TCP，HTTP/3 实测通过后才放行 UDP/443。
# - 未开启自动探测（默认）时：
#   - 档位 2 或档位 3 无有效 Game 端口：自动跳过 QUIC TPROXY，免除黑洞与超时等待，并由跨模式
#     filter/SHADOWSOCKS_QUIC_GUARD 直接拒绝应代理的 UDP/443 促回退 TCP。
#   - 档位 3（含有效 Game 端口）或档位 1（全量 UDP）：保留非 443 UDP/Game 透明代理，仅在 mangle 跳过 UDP/443。
SS_VISION_NO_UDP443=0
SS_VISION_ORIG_PLAIN=0
SS_QUIC_AUTO_ACTIVE=0
SS_QUIC_AUTO_REASON=""
SS_QUIC_PROBE_PORT1=23461
SS_QUIC_PROBE_PORT2=23462
[ "${ss_basic_quic_auto:-0}" = "1" ] || ss_basic_quic_auto="0"
if [ "$ss_basic_type" = "3" ] && [ "$SS2022" != "Y" ]; then
	if [ "$ss_basic_v2ray_use_json" = "1" ]; then
		if [ -n "$ss_basic_v2ray_json" ] && printf '%s' "$ss_basic_v2ray_json" | base64_decode 2>/dev/null | ss_xray_is_plain_vision_stdin; then
			SS_VISION_NO_UDP443=1
			SS_VISION_ORIG_PLAIN=1
		fi
	elif [ "$ss_basic_v2ray_use_json" = "0" ] && [ "$ss_basic_v2ray_protocol" = "vless" ]; then
		local _vnet="${ss_basic_v2ray_network:-tcp}" _vsec="${ss_basic_v2ray_network_security:-none}"
		local _vhead _vflow
		_vhead=$(ss_xray_trim "${ss_basic_v2ray_headtype_tcp:-none}")
		[ -n "$_vhead" ] || _vhead="none"
		_vflow=$(ss_xray_trim "${ss_basic_v2ray_network_flow:-}")
		if [ "$_vnet" = "tcp" ] && [ "$_vhead" != "http" ] && { [ "$_vsec" = "tls" ] || [ "$_vsec" = "reality" ]; } && [ "$_vflow" = "xtls-rprx-vision" ]; then
			SS_VISION_NO_UDP443=1
			SS_VISION_ORIG_PLAIN=1
		fi
	fi
fi
if [ "$ss_basic_quic_auto" = "1" ]; then
	if [ "$mangle" != "1" ] || { [ "$ss_basic_udp_sync" != "2" ] && [ "$ss_basic_udp_sync" != "3" ]; }; then
		SS_QUIC_AUTO_REASON="tier_not_applicable"
	elif ss_xray_quic_auto_eligible || { [ "$ss_basic_type" = "3" ] && [ "$SS2022" != "Y" ] && [ "$ss_basic_v2ray_use_json" = "1" ] && [ -n "$ss_basic_v2ray_json" ] && printf '%s' "$ss_basic_v2ray_json" | base64_decode | ss_xray_custom_quic_auto_eligible_stdin; }; then
		SS_QUIC_AUTO_ACTIVE=1
		SS_VISION_NO_UDP443=0
		echo_date "已启用 QUIC 优先探测（自动回退 TCP）：TCP 保留原流控，UDP 入站使用客户端 xtls-rprx-vision-udp443 出站（服务端保持普通 xtls-rprx-vision 即可）；启动初期先优先 TCP，HTTP/3 实测通过后放行 QUIC。"
	else
		if [ "$ss_basic_type" = "3" ] && [ "$ss_basic_v2ray_use_json" = "1" ]; then
			SS_QUIC_AUTO_REASON="custom_json"
			echo_date "提示：当前自定义 Xray JSON 默认出站不符合单目标 VLESS+TCP+(TLS/REALITY)+Vision 条件（或存在冲突 tag），QUIC 优先探测未启用，保持原固定 UDP 策略。"
		else
			SS_QUIC_AUTO_REASON="unsupported_node"
			echo_date "提示：QUIC 优先探测当前仅支持 VLESS+TCP+(TLS/REALITY)+Vision 节点（含单主出站自定义 JSON），当前节点保持原固定 UDP 策略。"
		fi
	fi
fi
ss_apply_vision_static_fallback

return 0
}

ss_apply_vision_static_fallback(){
	if [ "$SS_QUIC_AUTO_ACTIVE" != "1" ] && [ "${SS_VISION_ORIG_PLAIN:-0}" = "1" ]; then
		SS_VISION_NO_UDP443=1
	fi
	if [ "$SS_QUIC_AUTO_ACTIVE" != "1" ] && [ "$SS_VISION_NO_UDP443" = "1" ] && [ "$mangle" = "1" ]; then
		if [ "$ss_basic_udp_sync" = "2" ]; then
			if [ "$ss_basic_mode" = "2" ]; then
				echo_date "当前节点使用普通 xtls-rprx-vision（不支持转发 UDP/443 QUIC）：已自动跳过 QUIC TPROXY，避免黑洞超时；境外 QUIC 由 filter 守卫直接拒绝促浏览器快速回退 TCP。"
			else
				echo_date "当前节点使用普通 xtls-rprx-vision（不支持转发 UDP/443 QUIC）：已自动跳过 QUIC TPROXY，并启用跨模式 UDP/443 filter 守卫促回退 TCP（如需代理 QUIC，请开启【QUIC 优先探测】或在客户端改用 xtls-rprx-vision-udp443，服务端保持普通 xtls-rprx-vision 即可）。"
			fi
			# Only exclude 443. Blacklisted non-443 UDP still has a valid Vision path.
		elif [ "$ss_basic_udp_sync" = "3" ] && type validate_game_ports >/dev/null 2>&1 && [ -z "$(validate_game_ports "$ss_basic_udp_sync_game_port")" ]; then
			echo_date "当前节点使用普通 xtls-rprx-vision 且未配置有效 Game 端口：已自动跳过 QUIC TPROXY，避免黑洞超时。"
			# Invalid Game ports do not remove the independent blacklist UDP hook.
		fi
	fi
	return 0
}

# SSH 跳过匹配目的 TCP 端口；不解析 ssh 协议，也不改动其它插件的规则。
validate_ssh_port(){
	case "$1" in ''|0*|*[!0-9]*) return 1 ;; esac
	[ "${#1}" -le 5 ] && [ "$1" -ge 1 ] && [ "$1" -le 65535 ] || return 1
	printf '%s' "$1"
}

normalize_ssh_bypass(){
	SSH_BYPASS_PORT=""
	[ "$ss_basic_ssh_bypass" == "1" ] || return 0
	SSH_BYPASS_PORT=$(validate_ssh_port "${ss_basic_ssh_port:-22}") || {
		SSH_BYPASS_PORT=22
		echo_date "SSH端口配置无效，本次使用默认 TCP/22。"
	}
}

get_lan_cidr(){
	netmask=`nvram get lan_netmask`
	local x=${netmask##*255.}
	set -- 0^^^128^192^224^240^248^252^254^ $(( (${#netmask} - ${#x})*2 )) ${x%%.*}
	x=${1%%$3*}
	suffix=$(( $2 + (${#x}/4) ))
	#prefix=`nvram get lan_ipaddr | cut -d "." -f1,2,3`
	echo $lan_ipaddr/$suffix
}

get_wan0_cidr(){
	netmask=`nvram get wan0_netmask`
	local x=${netmask##*255.}
	set -- 0^^^128^192^224^240^248^252^254^ $(( (${#netmask} - ${#x})*2 )) ${x%%.*}
	x=${1%%$3*}
	suffix=$(( $2 + (${#x}/4) ))
	prefix=`nvram get wan0_ipaddr`
	if [ -n "$prefix" -a -n "$netmask" ];then
		echo $prefix/$suffix
	else
		echo ""
	fi
}

get_server_resolver(){
	local RESOLVER=""
	if [ "$ss_basic_server_resolver" == "1" ];then
		if ss_dns_valid_ipv4 "$ISP_DNS1";then
			RESOLVER="$ISP_DNS1"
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

ss_clear_consumed_apply_record(){
	if [ -n "${SS_CONFIG_APPLY_CONSUMED:-}" ] && [ "$(dbus get ss_config_apply)" = "$SS_CONFIG_APPLY_CONSUMED" ]; then
		dbus remove ss_config_apply >/dev/null 2>&1
	fi
	if [ -n "${SS_APPLY_ID:-}" ] && [ "$(dbus get ss_runtime_apply_id)" = "$SS_APPLY_ID" ]; then
		dbus remove ss_runtime_apply_id >/dev/null 2>&1
		dbus remove ss_runtime_apply_len >/dev/null 2>&1
		if [ "${SS_APPLY_RECORD_TRUNCATED:-}" = 1 ]; then
			dbus remove ss_config_apply >/dev/null 2>&1
		fi
	fi
}

set_lock(){
	ss_stage_begin
	ss_lifecycle_lock || exit 1
	[ "${SS_RUNTIME_INITIALIZED:-}" != 1 ] || return 0
	case "$ACTION" in
		stop|flush_nat)
			ss_basic_dnsmasq_fastlookup=$(dbus get ss_basic_dnsmasq_fastlookup)
			ip_prefix_hex=$(nvram get lan_ipaddr | awk -F "." '{printf ("0x%02x", $1)} {printf ("%02x", $2)} {printf ("%02x", $3)} {printf ("00/0xffffff00\n")}')
			SS_RUNTIME_INITIALIZED=1
			return 0
			;;
	esac
	SS_CONFIG_APPLY_CONSUMED=""
	if [ "${SS_CONFIG_FROM_UI:-}" = 1 ]; then
		local current_record
		current_record=$(dbus get ss_config_apply)
		if [ "${SS_APPLY_RECORD_TRUNCATED:-}" = 1 ]; then
			if [ -n "${SS_APPLY_ID:-}" ] && [ "$(dbus get ss_runtime_apply_id)" != "$SS_APPLY_ID" ]; then
				echo_date "本次操作已被后续配置取代。"
				ss_lifecycle_unlock
				exit 75
			fi
			SS_CONFIG_APPLY_RECORD=""
		else
			if [ -n "${SS_APPLY_ID:-}" ] && [ "$SS_CONFIG_APPLY_RECORD" != "$current_record" ]; then
				echo_date "本次操作已被后续配置取代。"
				ss_lifecycle_unlock
				exit 75
			fi
			SS_CONFIG_APPLY_RECORD=$current_record
		fi
	fi
	SS_CONFIG_APPLY_CONSUMED="${SS_CONFIG_APPLY_RECORD:-}"
	# Legacy HY2 migration occurs under the lifecycle lock, before the read-only snapshot.
	if [ -z "${SS_CONFIG_APPLY_RECORD:-}" ]; then
		ss_hy2_migrate_legacy || { ss_lifecycle_unlock; exit 1; }
		if [ "$(dbus get ss_basic_type)" = 4 ] && [ "$(dbus get ss_basic_trojan_binary)" = Hysteria2 ]; then
			ss_hy2_init_node "$(ss_hy2_current_node)" || { ss_lifecycle_unlock; exit 1; }
		fi
	fi
	if ! ss_config_capture || ! ss_config_import; then
		echo_date "配置正在改变或格式无效，本次应用已中止；现有服务保持运行。"
		logger "[科学上网]: 配置正在改变或格式无效，本次应用已中止；现有服务保持运行。"
		ss_lifecycle_unlock
		exit 1
	fi
	initialize_runtime
	ss_stage_elapsed "锁等待与配置快照"
	SS_RUNTIME_INITIALIZED=1
}

unset_lock(){
	ss_lifecycle_unlock
}

ss_firewall_hold_is_active(){
	[ -s "${SS_FIREWALL_HOLD_FILE:-/tmp/ss_firewall_hold.active}" ]
}

ss_firewall_hold_promote_if_active(){
	ss_firewall_hold_is_active || return 0
	ss_guard_promote_hook SS_HOLD all
}

close_in_five(){
	if [ "${SS_PRESERVE_FIREWALL_ON_ERROR:-0}" = 1 ]; then
		ss_firewall_hold_promote_if_active >/dev/null 2>&1 || :
		echo_date "防火墙保护无法完成切换；保留当前核心、接管规则及过渡保护，请修复冲突后重新应用或显式关闭插件。"
		dbus set ss_runtime_udp_probe=fail >/dev/null 2>&1
		dbus set ss_runtime_udp_probe_text="防火墙保护切换失败，保留已有接管；请重新应用配置" >/dev/null 2>&1
		unset_lock
		exit 1
	fi
	echo_date "插件将在5秒后自动关闭！！"
	sleep 1
	echo_date 5
	sleep 1
	echo_date 4
	sleep 1
	echo_date 3
	sleep 1
	echo_date 2
	sleep 1
	echo_date 1
	sleep 1
	echo_date 0
	if [ "${SS_LIFECYCLE_PRESERVE_ENABLE:-}" != 1 ]; then
		dbus set ss_basic_enable="0"
		dbus remove ss_config_apply >/dev/null 2>&1
	fi
	# Failed apply must release HOLD after flush_nat. Rebuild keeps HOLD only
	# while SS_APPLY_IN_PROGRESS=1 and the plugin is not being disabled.
	SS_APPLY_IN_PROGRESS=0
	if disable_ss >/dev/null; then
		echo_date "插件已关闭！！"
	else
		echo_date "插件停止未完成，仍有防火墙保护待清理；请修复冲突后再次关闭。"
	fi
	echo_date ======================= 梅林固件 - 【科学上网】 ========================
	unset_lock
	exit 1
}

# ================================= ss stop ===============================
restore_conf(){
	echo_date 删除ss相关的名单配置文件.
	local path
	SS_DNS_CONFIG_REMOVED=0
	set -- /jffs/configs/dnsmasq.d/gfwlist.conf /jffs/configs/dnsmasq.d/cdn.conf \
		/jffs/configs/dnsmasq.d/custom.conf /jffs/configs/dnsmasq.d/wblist.conf \
		/jffs/configs/dnsmasq.d/ss_host.conf /jffs/configs/dnsmasq.d/ss_server.conf \
		/jffs/configs/dnsmasq.conf.add /jffs/scripts/dnsmasq.postconf /tmp/ss_dnsmasq.plan
	for path in "$@"; do
		if [ -e "$path" ] || [ -L "$path" ]; then SS_DNS_CONFIG_REMOVED=1; break; fi
	done
	rm -f "$@" /tmp/sscdn.conf /tmp/custom.conf /tmp/wblist.conf /tmp/ss_host.conf \
		/tmp/smartdns.conf /tmp/ss-cdns.json
}

# 仅终止主运行代理进程，避免 killall 误杀并发 ss_webtest.sh 测速核心；
# 同时逐 PID 发送信号并校验 starttime，优先以短退让等待退出，避免每次重启白等 1 秒。
ss_kill_main_core(){
	local name="$1" label="$2" pids pid cmdline targets="" entry ident alive=0 tries=0
	pids=$(pidof "$name" 2>/dev/null)
	[ -n "$pids" ] || return 0
	for pid in $pids; do
		if [ -r "/proc/$pid/cmdline" ]; then
			cmdline=$(tr '\000' ' ' < "/proc/$pid/cmdline" 2>/dev/null)
			case "$cmdline" in
				*ss-webtest*|*tmp_v2ray.json*|*tmp_hysteria.json*|*tmp2_naive.json*|*127.0.0.1:23458*) continue ;;
			esac
		fi
		ident=$(ss_process_start_time "$pid" 2>/dev/null) || ident=""
		targets="${targets:+$targets }${pid}:${ident}"
	done
	[ -n "$targets" ] || return 0
	echo_date "关闭${label}进程..."
	for entry in $targets; do
		pid=${entry%%:*}
		kill "$pid" >/dev/null 2>&1
	done
	if type usleep >/dev/null 2>&1; then
		while [ "$tries" -lt 6 ]; do
			alive=0
			for entry in $targets; do
				pid=${entry%%:*}; ident=${entry#*:}
				if kill -0 "$pid" >/dev/null 2>&1; then
					if [ -z "$ident" ] || [ "$(ss_process_start_time "$pid" 2>/dev/null)" = "$ident" ]; then
						alive=1; break
					fi
				fi
			done
			[ "$alive" = "0" ] && return 0
			usleep 50000 2>/dev/null || break
			tries=$((tries + 1))
		done
	else
		for entry in $targets; do
			pid=${entry%%:*}; ident=${entry#*:}
			if kill -0 "$pid" >/dev/null 2>&1; then
				if [ -z "$ident" ] || [ "$(ss_process_start_time "$pid" 2>/dev/null)" = "$ident" ]; then
					alive=1; break
				fi
			fi
		done
		[ "$alive" = "0" ] && return 0
		sleep 1
	fi
	for entry in $targets; do
		pid=${entry%%:*}; ident=${entry#*:}
		if kill -0 "$pid" >/dev/null 2>&1; then
			if [ -z "$ident" ] || [ "$(ss_process_start_time "$pid" 2>/dev/null)" = "$ident" ]; then
				kill -9 "$pid" >/dev/null 2>&1
			fi
		fi
	done
}

kill_process(){
	SS_DNS_SOCKS_READY=0
	unset SS_EXIT_CORE_PID SS_EXIT_CORE_TIME SS_EXIT_SOCKS_PID SS_EXIT_SOCKS_TIME SS_EXIT_PORT
	ss_udp_forget_core
	ss_kill_main_core xray XRay
	ssredir=`pidof ss-redir`
	if [ -n "$ssredir" ];then 
		echo_date 关闭ss-redir进程...
		killall ss-redir >/dev/null 2>&1
	fi

	ss_kill_main_core naive naiveproxy
	ss_kill_main_core hysteria Hysteria2
	ss_kill_main_core anytls AnyTLS

	rssredir=`pidof rss-redir`
	if [ -n "$rssredir" ];then 
		echo_date 关闭ssr-redir进程...
		killall rss-redir >/dev/null 2>&1
	fi
	sslocal=`ps | grep -w ss-local | grep -v "grep" | grep -w "23456" | awk '{print $1}'`
	if [ -n "$sslocal" ];then 
		echo_date 关闭ss-local进程:23456端口...
		kill $sslocal  >/dev/null 2>&1
	fi

	ssrlocal=`ps | grep -w rss-local | grep -v "grep" | grep -w "23456" | awk '{print $1}'`
	if [ -n "$ssrlocal" ];then 
		echo_date 关闭ssr-local进程:23456端口...
		kill $ssrlocal  >/dev/null 2>&1
	fi
	sstunnel=`pidof ss-tunnel`
	if [ -n "$sstunnel" ];then 
		echo_date 关闭ss-tunnel进程...
		killall ss-tunnel >/dev/null 2>&1
	fi
	rsstunnel=`pidof rss-tunnel`
	if [ -n "$rsstunnel" ];then 
		echo_date 关闭rss-tunnel进程...
		killall rss-tunnel >/dev/null 2>&1
	fi
	chinadns_process=`pidof chinadns`
	if [ -n "$chinadns_process" ];then 
		echo_date 关闭chinadns2进程...
		killall chinadns >/dev/null 2>&1
	fi
	chinadns1_process=`pidof chinadns1`
	if [ -n "$chinadns1_process" ];then 
		echo_date 关闭chinadns1进程...
		killall chinadns1 >/dev/null 2>&1
	fi
	chinadnsNG_process=$(pidof chinadns-ng)
	if [ -n "$chinadnsNG_process" ]; then
		echo_date 关闭chinadns-ng进程...
		killall chinadns-ng >/dev/null 2>&1
	fi
	cdns_process=`pidof cdns`
	if [ -n "$cdns_process" ];then 
		echo_date 关闭cdns进程...
		killall cdns >/dev/null 2>&1
	fi
	dns2socks_process=`pidof dns2socks`
	if [ -n "$dns2socks_process" ];then 
		echo_date 关闭dns2socks进程...
		killall dns2socks >/dev/null 2>&1
	fi
	smartdns_process=$(pidof smartdns)
	if [ -n "$smartdns_process" ]; then
		echo_date 关闭smartdns进程...
		killall smartdns >/dev/null 2>&1
	fi
	https_dns_proxy_process=`pidof https_dns_proxy`
	if [ -n "$https_dns_proxy_process" ];then 
		echo_date 关闭https_dns_proxy进程...
		killall https_dns_proxy >/dev/null 2>&1
	fi
	haveged_process=`pidof haveged`
	if [ -n "$haveged_process" ];then 
		echo_date 关闭haveged进程...
		killall haveged >/dev/null 2>&1
	fi
}

# 旧负载均衡页生成的是 SS/SSR 的 127.0.0.1:ss_lb_port 节点。
# 保留旧端口用于退役识别，不能把所有用户自建的本地代理都判作负载均衡。
is_retired_haproxy_node(){
	case "$ss_basic_type" in
		0|1|"") ;;
		3) [ "$SS2022" = "Y" ] || return 1 ;;
		*) return 1 ;;
	esac
	[ "$ss_basic_server" = "127.0.0.1" ] || return 1
	local retired_lb_port
	retired_lb_port=$(ss_config_get ss_lb_port)
	[ -n "$retired_lb_port" ] && [ "$ss_basic_port" = "$retired_lb_port" ]
}

# 旧聚合导出只含出站，依赖已移除的 routing/observatory 补全。
# 启动前查原始 DBus JSON，WAN/nat-start 跳过生成缓存配置时也必须拒绝。
is_retired_xray_aggregate_node(){
	[ "$ss_basic_type" = "3" ] && [ "$SS2022" != "Y" ] && [ "$ss_basic_v2ray_use_json" = "1" ] || return 1
	printf '%s' "$ss_basic_v2ray_json" | base64_decode | ss_xray_is_retired_aggregate
}
# ================================= ss start ==============================

resolv_server_ip(){
	local original="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}" resolver ok=0
	local SS_BOOTSTRAP_IP="" SS_BOOTSTRAP_IPS="" SS_BOOTSTRAP_RESOLVER=""
	if type ss_reject_ipv6_server >/dev/null 2>&1; then
		ss_reject_ipv6_server "$original" || return 1
	fi
	[ "$ss_basic_type" != 3 ] || [ "$ss_basic_v2ray_use_json" != 1 ] || return 0
	resolver=$(get_server_resolver)
	ss_basic_server_ip=""
	SS_SERVER_BOOTSTRAP_IPS=""
	SS_SERVER_BOOTSTRAP_RESOLVER=""
	if type ss_dns_bootstrap_ipv4_resolve >/dev/null 2>&1; then
		ss_dns_bootstrap_ipv4_resolve "$original" "$resolver" && ok=1
	elif SS_BOOTSTRAP_IP=$(ss_dns_bootstrap_ipv4 "$original" "$resolver"); then
		SS_BOOTSTRAP_IPS="$SS_BOOTSTRAP_IP"
		SS_BOOTSTRAP_RESOLVER="$resolver"
		ok=1
	fi
	if [ "$ok" = "1" ]; then
		ss_basic_server_ip="$SS_BOOTSTRAP_IP"
		SS_SERVER_BOOTSTRAP_IPS="$SS_BOOTSTRAP_IPS"
		SS_SERVER_BOOTSTRAP_RESOLVER="$SS_BOOTSTRAP_RESOLVER"
		ss_basic_server="$SS_BOOTSTRAP_IP"
		dbus set "ss_basic_server_ip=$SS_BOOTSTRAP_IP"
		if ! ss_dns_valid_ipv4 "$original"; then
			if type ss_dns_apply_node_record >/dev/null 2>&1; then
				ss_dns_apply_node_record "$original" "$SS_BOOTSTRAP_IP" "$SS_BOOTSTRAP_RESOLVER" /jffs/configs/dnsmasq.d/ss_server.conf /tmp/ss_host.conf
			else
				if ss_dns_valid_ipv4 "$SS_BOOTSTRAP_RESOLVER"; then
					printf 'server=/%s/%s#53\n' "$original" "$SS_BOOTSTRAP_RESOLVER" > /jffs/configs/dnsmasq.d/ss_server.conf
				else
					rm -f /jffs/configs/dnsmasq.d/ss_server.conf
				fi
				printf 'address=/%s/%s\n' "$original" "$SS_BOOTSTRAP_IP" > /tmp/ss_host.conf
			fi
			if [ -n "$SS_BOOTSTRAP_RESOLVER" ] && [ "$SS_BOOTSTRAP_RESOLVER" != "$resolver" ]; then
				echo_date "节点主DNS(${resolver:-无效})不可用，已切换为实际生效的回退DNS(${SS_BOOTSTRAP_RESOLVER})。"
			elif [ -z "$SS_BOOTSTRAP_RESOLVER" ]; then
				echo_date "节点域名通过系统解析成功，不固定失效的专用DNS上游。"
			fi
		fi
		echo_date "节点服务器 IPv4：$SS_BOOTSTRAP_IP"
		return 0
	fi
	dbus remove ss_basic_server_ip
	echo_date "节点服务器解析失败（有界查询及后备均无有效IPv4），已阻止启动。"
	return 1
}

ss_arg(){
	# v2ray-plugin
	if [ -n "$ss_basic_ss_v2ray_plugin_opts" ];then
		if [ "$ss_basic_ss_v2ray_plugin" == "2" ];then
			ARG_V2RAY_PLUGIN="--plugin obfs-local --plugin-opts $ss_basic_ss_v2ray_plugin_opts"	
		else
			ARG_V2RAY_PLUGIN=""
		fi
	fi
}
# create shadowsocks config file...
create_ss_json(){
	case "$ss_basic_type" in 0|1) ;; *) return 0 ;; esac
	if ! ss_libev_write_config "$CONFIG_FILE" "$ss_basic_type" 0.0.0.0 3333; then
		echo_date "SS/SSR配置生成失败，请检查服务器、端口及加密方式。"
		return 1
	fi
}

get_type_name() {
	case "$1" in
		0)
			echo "shadowsocks-libev"
		;;
		1)
			echo "shadowsocksR-libev"
		;;
		2)
			echo "koolgame"
		;;
		3)
			echo "v2ray"
		;;
		4)
			echo "trojan"
		;;
		5)
			echo "naive"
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
			echo "chinadns1"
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

ss_dns_mode_label(){
	[ "$ss_basic_mode" = "6" ] && { echo "直连DNS"; return 0; }
	case "$1" in
		1) echo "cdns" ;;
		2) echo "chinadns2" ;;
		3) echo "dns2socks" ;;
		4)
			if [ "$ss_basic_type" = "1" ] || [ -n "$ss_basic_rss_obfs" ]; then
				echo "ssr-tunnel"
			else
				echo "ss-tunnel"
			fi
			;;
		5) echo "chinadns1" ;;
		6) echo "https_dns_proxy" ;;
		7) echo "v2ray_dns" ;;
		8) echo "直连DNS" ;;
		9) echo "SmartDNS" ;;
		10) echo "ChinaDNS-NG" ;;
		*) echo "dns2socks" ;;
	esac
}

start_sslocal(){
	[ "$SS_DNS_SOCKS_READY" != 1 ] || return 0
	local status=0 pidfile=/var/run/sslocal1.pid
	case "$ss_basic_type" in
		0|1)
			rm -f "$pidfile"
			set -- -l 23456 -c "$CONFIG_FILE" -f "$pidfile"
			if [ "$ss_basic_type" = 1 ]; then
				rss-local "$@" 8>&- >/dev/null 2>&1 || status=$?
			else
				if [ "$ss_basic_ss_v2ray_plugin" = 2 ] && [ -n "$ss_basic_ss_v2ray_plugin_opts" ]; then
					set -- "$@" --plugin obfs-local --plugin-opts "$ss_basic_ss_v2ray_plugin_opts"
				fi
				ss-local "$@" 8>&- >/dev/null 2>&1 || status=$?
			fi
			[ "$status" = 0 ] && ss_wait_core_ready "$pidfile" 23456 "" || {
				echo_date "DNS所需SOCKS进程未能建立本次监听23456。"; return 1;
			}
			;;
		5) ss_dns_launch naive 23456 "" naive "$NAIVE2_CONFIG_FILE" || return 1 ;;
		3|4) : ;; # Main core readiness already verified its own SOCKS inbound.
		*) return 1 ;;
	esac
	SS_DNS_SOCKS_READY=1
}

ss_dns_normalize_mode(){
	local previous="$ss_foreign_dns"
	if [ "$ss_basic_mode" = 6 ]; then
		ss_foreign_dns=8
	else
		case "$ss_foreign_dns" in
			4) [ "$ss_basic_type" = 0 ] && [ "$ss_basic_ss_v2ray_plugin" != 2 ] || ss_foreign_dns=3 ;;
			7) [ "$ss_basic_type" = 3 ] && [ "$SS2022" != Y ] || ss_foreign_dns=3 ;;
			5) [ "$ss_dns_china" != 13 ] || ss_foreign_dns=3 ;;
			1|2|3|6|9|10) ;;
			*) ss_foreign_dns=3 ;;
		esac
	fi
	if [ "$previous" != "$ss_foreign_dns" ]; then
		echo_date "DNS方案${previous:-未设置}不适用当前节点，改用方案$ss_foreign_dns。"
		dbus set "ss_foreign_dns=$ss_foreign_dns"
	fi
}

ss_dns_launch(){
	local name="$1" tcp="$2" udp="$3" pid identity
	shift 3
	"$@" 8>&- >/dev/null 2>&1 & pid=$!
	identity=$(ss_process_start_time "$pid")
	if ! ss_wait_core_ready "$pid" "$tcp" "$udp"; then
		[ -z "$identity" ] || [ "$(ss_process_start_time "$pid")" != "$identity" ] || kill "$pid" 2>/dev/null
		echo_date "$name 未能建立本次启动所需监听（TCP:$tcp UDP:$udp）。"
		return 1
	fi
	return 0
}

start_dns(){
	local client_ip public_ip ss_real_server_ip dns_config
	ss_dns_normalize_mode
	if type ss_dns_mode_label >/dev/null 2>&1; then
		dbus set ss_runtime_dns_mode="$(ss_dns_mode_label "$ss_foreign_dns")" >/dev/null 2>&1
	fi
	case "$ss_foreign_dns" in
		1)
			dns_config=/tmp/ss-cdns.json
			jq '.global.daemon = false' /koolshare/ss/rules/cdns.json >"$dns_config" || return 1
			ss_dns_launch cdns "" "$DNSF_PORT" cdns -c "$dns_config" || return 1
			;;
		2)
			public_ip=$(nvram get wan0_realip_ip)
			client_ip="${public_ip:-${ss_basic_publicip:-114.114.114.114}}"
			ss_real_server_ip="${ss_basic_server_ip:-8.8.8.8}"
			ipset test chnroute "$ss_real_server_ip" >/dev/null 2>&1 && ss_real_server_ip=8.8.8.8
			ss_dns_launch chinadns "" "$DNSF_PORT" chinadns -p "$DNSF_PORT" -s "${ss_chinadns_user:-114.114.114.114,8.8.8.8}" -e "$client_ip,$ss_real_server_ip" -c /koolshare/ss/rules/chnroute.txt || return 1
			;;
		3)
			start_sslocal || return 1
			ss_dns_launch dns2socks "" "$DNSF_PORT" dns2socks 127.0.0.1:23456 "${ss_dns2socks_user:-8.8.8.8:53}" "127.0.0.1:$DNSF_PORT" || return 1
			;;
		4)
			rm -f /var/run/sstunnel.pid
			ss-tunnel -c "$CONFIG_FILE" -l "$DNSF_PORT" -L "${ss_sstunnel_user:-8.8.8.8:53}" -u -f /var/run/sstunnel.pid 8>&- >/dev/null 2>&1 || return 1
			ss_wait_core_ready /var/run/sstunnel.pid "" "$DNSF_PORT" || return 1
			;;
		5|10)
			start_sslocal || return 1
			ss_dns_launch dns2socks "" 1055 dns2socks 127.0.0.1:23456 "${ss_chinadns1_user:-8.8.8.8:53}" 127.0.0.1:1055 || return 1
			if [ "$ss_foreign_dns" = 5 ]; then
				ss_dns_launch chinadns1 "" "$DNSF_PORT" chinadns1 -p "$DNSF_PORT" -s "$CDN,127.0.0.1:1055" -d -c /koolshare/ss/rules/chnroute.txt || return 1
			else
				sed -e '/^server=/d' -e 's/ipset=\/.//g' -e 's/\/gfwlist//g' /koolshare/ss/rules/gfwlist.conf > /tmp/gfwlist.txt
				ss_dns_launch chinadns-ng "" "$DNSF_PORT" chinadns-ng -N -l "$DNSF_PORT" -c "$CDN#$DNSC_PORT" -t 127.0.0.1#1055 -g /tmp/gfwlist.txt -m /koolshare/ss/rules/cdn.txt -M || return 1
			fi
			;;
		6)
			ss_real_server_ip="${ss_basic_server_ip:-8.8.8.8}"
			ipset test chnroute "$ss_real_server_ip" >/dev/null 2>&1 && ss_real_server_ip=8.8.8.8
			ss_dns_launch https_dns_proxy "" "$DNSF_PORT" https_dns_proxy -u nobody -p "$DNSF_PORT" -b 8.8.8.8,1.1.1.1,8.8.4.4,1.0.0.1 -e "$ss_real_server_ip/16" -r 'https://cloudflare-dns.com/dns-query?ct=application/dns-json&' || return 1
			;;
		7) : ;; # Xray startup already verifies its own UDP DNS inbound.
		8) echo_date "回国模式使用直连DNS。" ;;
		9) start_sslocal || return 1 ;;
		*) return 1 ;;
	esac
	if [ "$ss_dns_china" = 13 ] || [ "$ss_foreign_dns" = 9 ]; then
		local smart_ports=""
		sed '/^#/d; /^$/d' /koolshare/ss/rules/smartdns_template.conf > /tmp/smartdns.conf
		if [ "$ss_dns_china" != 13 ]; then sed -i '/china/d' /tmp/smartdns.conf; else smart_ports="5335"; fi
		if [ "$ss_foreign_dns" != 9 ]; then sed -i '/foreign/d' /tmp/smartdns.conf; else smart_ports="$smart_ports $DNSF_PORT"; fi
		ss_dns_launch smartdns "$smart_ports" "$smart_ports" smartdns -f -c /tmp/smartdns.conf || return 1
	fi
	return 0
}
#--------------------------------------------------------------------------------------

detect_domain(){
	[ -n "$(printf '%s\n' "$1" | ss_dns_normalize_domains)" ]
}

create_dnsmasq_conf(){
	ss_dns_normalize_mode
	if [ "$ss_dns_china" == "1" ];then
		if [ "$ss_basic_mode" == "6" ];then
			# 使用回国模式的时候，ISP dns是国外的，所以这里直接用114取代
			CDN="114.114.114.114"
		else
			if [ -n "$IFIP_DNS1" ];then
				# 用chnroute去判断运营商DNS是否为局域网(国外)ip地址，有些二级路由的是局域网ip地址，会被ChinaDNS 判断为国外dns服务器，这个时候用114取代之
				ipset test chnroute $IFIP_DNS1 > /dev/null 2>&1
				if [ "$?" != "0" ];then
					# 运营商DNS：ISP_DNS1是局域网(国外)ip
					CDN="114.114.114.114"
				else
					# 运营商DNS：ISP_DNS1是国内ip
					CDN="$ISP_DNS1"
				fi
			else
				# 运营商DNS：ISP_DNS1不是ip格式，用114取代之
				CDN="114.114.114.114"
			fi
		fi
	fi
	[ "$ss_dns_china" == "2" ] && CDN="223.5.5.5"
	[ "$ss_dns_china" == "3" ] && CDN="223.6.6.6"
	[ "$ss_dns_china" == "4" ] && CDN="114.114.114.114"
	[ "$ss_dns_china" == "5" ] && CDN="114.114.115.115"
	[ "$ss_dns_china" == "6" ] && CDN="1.2.4.8"
	[ "$ss_dns_china" == "7" ] && CDN="210.2.4.8"
	[ "$ss_dns_china" == "8" ] && CDN="117.50.11.11"
	[ "$ss_dns_china" == "9" ] && CDN="117.50.22.22"
	[ "$ss_dns_china" == "10" ] && CDN="180.76.76.76"
	[ "$ss_dns_china" == "11" ] && CDN="119.29.29.29"
	[ "$ss_dns_china" == "12" ] && {
		[ -n "$ss_dns_china_user" ] && CDN="$ss_dns_china_user" || CDN="114.114.114.114"
	}
	if [ "$ss_dns_china" == "13" ];then
		CDN="127.0.0.1"
		DNSC_PORT=5335
	fi
	# delete pre settings
	rm -rf /tmp/sscdn.conf
	rm -rf /tmp/custom.conf
	rm -rf /tmp/wblist.conf
	rm -rf /tmp/gfwlist.conf
	rm -rf /tmp/gfwlist.txt
	rm -rf /jffs/configs/dnsmasq.d/custom.conf
	rm -rf /jffs/configs/dnsmasq.d/wblist.conf
	rm -rf /jffs/configs/dnsmasq.d/cdn.conf
	rm -rf /jffs/configs/dnsmasq.d/gfwlist.conf
	rm -rf /jffs/scripts/dnsmasq.postconf
	rm -rf /tmp/smartdns.conf
	
	# custom dnsmasq settings by user
	if [ -n "$ss_dnsmasq" ];then
		echo_date 添加自定义dnsmasq设置到/tmp/custom.conf
		echo "$ss_dnsmasq" | base64_decode | sort -u >> /tmp/custom.conf
	fi

	# these sites need to go ss inside router
	if [ "$ss_basic_mode" != "6" ];then
		echo "#for router itself" >> /tmp/wblist.conf
		echo "server=/.google.com.tw/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.google.com.tw/router" >> /tmp/wblist.conf
		echo "server=/dns.google.com/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/dns.google.com/router" >> /tmp/wblist.conf
		echo "server=/.github.com/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.github.com/router" >> /tmp/wblist.conf
		echo "server=/.github.io/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.github.io/router" >> /tmp/wblist.conf
		echo "server=/.raw.githubusercontent.com/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.raw.githubusercontent.com/router" >> /tmp/wblist.conf
		echo "server=/.adblockplus.org/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.adblockplus.org/router" >> /tmp/wblist.conf
		echo "server=/.entware.net/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.entware.net/router" >> /tmp/wblist.conf
		echo "server=/.apnic.net/127.0.0.1#7913" >> /tmp/wblist.conf
		echo "ipset=/.apnic.net/router" >> /tmp/wblist.conf
	fi
	
	# append white domain list, not through ss
	wanwhitedomain=$(printf '%s' "$ss_wan_white_domain" | base64_decode | ss_dns_normalize_domains)
	# 回国模式的白名单先确定直连上游，不能等后面的 gfwlist 分支才补默认值。
	if [ "$ss_basic_mode" = 6 ]; then
		case "$ss_direct_user" in ''|*:*) ss_direct_user="8.8.8.8#53" ;; esac
	fi
	if [ -n "$ss_wan_white_domain" ];then
		echo_date 应用域名白名单
		echo "#for white_domain" >> /tmp/wblist.conf
		for wan_white_domain in $wanwhitedomain
		do
			detect_domain "$wan_white_domain"
			if [ "$?" == "0" ];then
				# 回国模式下，用外国DNS，否则用中国DNS。
				if [ "$ss_basic_mode" != "6" ];then
					echo "$wan_white_domain" | sed "s/^/server=&\/./g" | sed "s/$/\/$CDN#$DNSC_PORT/g" >> /tmp/wblist.conf
					echo "$wan_white_domain" | sed "s/^/ipset=&\/./g" | sed "s/$/\/white_list/g" >> /tmp/wblist.conf
				else
					echo "$wan_white_domain" | sed "s/^/server=&\/./g" | sed "s/$/\/$ss_direct_user/g" >> /tmp/wblist.conf
					echo "$wan_white_domain" | sed "s/^/ipset=&\/./g" | sed "s/$/\/white_list/g" >> /tmp/wblist.conf
				fi
			else
				echo_date ！！检测到域名白名单内的【"$wan_white_domain"】不是域名格式！！此条将不会添加！！
			fi
		done
	fi
	
	# 非回国模式下，apple 和 microsoft需要中国cdn
	if [ "$ss_basic_mode" != "6" ]; then
		echo "#for special site (Mandatory China DNS)" >>/tmp/wblist.conf
		for wan_white_domain2 in "apple.com" "microsoft.com" "dns.msftncsi.com"; do
			echo "$wan_white_domain2" | sed "s/^/server=&\/./g" | sed "s/$/\/$CDN#$DNSC_PORT/g" >>/tmp/wblist.conf
			echo "$wan_white_domain2" | sed "s/^/ipset=&\/./g" | sed "s/$/\/white_list/g" >>/tmp/wblist.conf
		done
	fi

	# append black domain list, through ss
	wanblackdomain=$(printf '%s' "$ss_wan_black_domain" | base64_decode | ss_dns_normalize_domains)
	if [ -n "$ss_wan_black_domain" ];then
		echo_date 应用域名黑名单
		echo "#for black_domain" >>/tmp/wblist.conf
		for wan_black_domain in $wanblackdomain; do
			detect_domain "$wan_black_domain"
			if [ "$?" == "0" ]; then
				if [ "$ss_basic_mode" != "6" ]; then
					echo "$wan_black_domain" | sed "s/^/server=&\/./g" | sed "s/$/\/127.0.0.1#$DNSF_PORT/g" >>/tmp/wblist.conf
					echo "$wan_black_domain" | sed "s/^/ipset=&\/./g" | sed "s/$/\/black_list/g" >>/tmp/wblist.conf
				else
					echo "$wan_black_domain" | sed "s/^/server=&\/./g" | sed "s/$/\/$CDN#$DNSC_PORT/g" >>/tmp/wblist.conf
					echo "$wan_black_domain" | sed "s/^/ipset=&\/./g" | sed "s/$/\/black_list/g" >>/tmp/wblist.conf
				fi
			else
				echo_date ！！检测到域名黑名单内的【"$wan_black_domain"】不是域名格式！！此条将不会添加！！
			fi
		done
	fi

	# 使用cdn.conf和gfwlist的策略
	# cdn.conf的作用：cdn.conf内包含了4万多条国内的网站，基本包含了普通人的所有国内上网需求，使用cdn.conf会让里面指定的网站强制走中国DNS的解析
	# gfwlist的主用：gfwlist内包含了已知的被墙网站，大部分人的翻墙需求（google, youtube, netflix, etc...），能得到满足，使用gfwlist会让里面指定的网站走国外的dns解析（墙内出去需要防污染，墙外进来直连即可）
	# 1.1 在国内优先模式下（在墙内出去），dnsmasq的全局dns是中国的，所以不需要cdn.conf，此时对路由的dnsmasq的负担也较小，但是为了保证国外被墙的网站解析无污染，使用gfwlist来解析国外被墙网站（此处需要防污染的软件来获得正确dns，如dns2socks的转发方式，chinadns的过滤方式，cdns的edns的特殊获取方式等），这样如果遇到gfwlist漏掉的，或者上普通未被墙的国外网站可能速度较慢；
	# 1.2 在国内优先模式下（在墙外回来），dnsmasq的全局dns是中国的，所以不需要cdn.conf，此时对路由的dnsmasq的负担也较小，但是为了保证国外被墙的网站解析无污染，使用gfwlist来解析国外被墙网站（因为本来身在国外，直连国外当地dns即可，如果转发，则会让这些请求在国内vps上去做，导致污染，如果使用chinadns过滤，则无需指定通过转发的），但是这样会导致很多国外网站的访问是从国内的vps发起的，导致一些国外网站的体验不好
	
	# 2.1 在国外优先的模式下（在墙内出去），dnsmasq的全局dns是国外的（此处需要使用防污染的软件来获得正确的dns），但是要保证国内的网站的解析效果，只好引入cdn.conf，此时路由的负担也会较大，这样国内的网站解析效果完全靠cdn.tx，一般来说能普通人的所有国内上网需求
	# 2.2 在国外优先的模式下（在墙外回来），dnsmasq的全局dns是国外的（此处只需要直连国外当地的dns服务器即可！），但是要保证国内的网站的解析效果，只好引入cdn.conf，此时路由的负担也会较大，这样国内的网站解析效果完全靠cdn.conf，一般来说翻墙回来都是看国内影视剧和音乐等需要，cdn.conf应该能够满足。

	# 总结
	# 国内优先模式，使用gfwlist，不用cdn.conf，国内cdn好，国外cdn差，路由器负担小
	# 国外优先模式，不用gfwlist，使用cdn.conf，国内cdn好，国外cdn好，路由器负担大（dns2socks ss-tunnel，cdns）
	# 国外优先模式，如果dns自带了国内cdn，不用gfwlist，不用cdn.conf，国内cdn好，国外cdn好，路由器负小（chinadns1 chinadns2）

	# 使用场景 
	# 1.1 gfwlist模式：该模式的特点就是只有gfwlist内的网站走代理，所以dns部分也应该是相同的策略，即国内优先模式。
	# 1.2 在gfwlist模式下，如果访问控制内有主机走chnroute模式，那么怎么办？也许这台主机希望获得更好的国外访问效果？原来ks的策略是如果检测到这种情况则切换到国外优先，并且保持gfwlist存在（因为主模式下的主机在iptables内必须匹配gfwlist的ipset）；
	# 2.1 chnroute模式：除了国内的IP不走代理，其余都应该走代理，即使是某个国外的网站未被墙，因为用户的初衷是为了获得更好的国外访问效果才使用chnroute模式，所以dns部分也应该是类似的策略，即国外优先模式：
	# 2.2 在chnroute模式下，如果访问控制内有主机走gfwlist模式，那么怎么办？这台机器应该指望着获得更好的国内访问效果？原来ks的策略是如果检测这种情况，保持国外优先不变的情况下，再引入gfwlist（因为这些gfwlist的主机在iptables内必须匹配gfwlist的ipset）；
	# 对于访问控制存在上面的情况，都是向着国外优先

	# 指定策略
	# 1 一刀切的自动方案：和原KS方案相同，不过对于回国模式需要做出修改，国外的dns不能由软件转发等，直连就行了（fix）
	# 2 用户自己选择，一刀切的方案很多情况下都会走到国外优先上去，这对路由器的负担是很大的，而多数人的上网需求国内优先就足够了，一些人需要国外访问快（代理够快的情况下），可以自行选择国外优先（todo）
	# 3 所以最终保留自动方案，增加国内优先和国外优先的选择方案（todo）

	if [ "$ss_basic_mode" == "6" ];then
		# 回国模式中，因为国外DNS无论如何都不会污染的，所以采取的策略是直连就行，默认国内优先即可
		echo_date 自动判断在回国模式中使用国内优先模式，不加载cdn.conf
	else
		if [ "$ss_basic_mode" == "1" -a -z "$chn_on" -a -z "$all_on" ] || [ "$ss_basic_mode" == "6" ];then
			# gfwlist模式的时候，且访问控制主机中不存在 大陆白名单模式 游戏模式 全局模式，则使用国内优先模式
			# 回国模式下自动判断使用国内优先
			echo_date 自动判断使用国内优先模式，不加载cdn.conf
		else
			# 其它情况，均使用国外优先模式，以下区分是否加载cdn.conf
			# if [ "$ss_foreign_dns" == "2" ] || [ "$ss_foreign_dns" == "5" ] || [ "$ss_foreign_dns" == "9" -a "$ss_dns_china" == "13" ]; then
			if [ "$ss_foreign_dns" == "2" -o "$ss_foreign_dns" == "5" -a "$ss_dns_china" != "13" -o "$ss_foreign_dns" == "10" ]; then
				# 因为chinadns1 chinadns2自带国内cdn，所以也不需要cdn.conf
				echo_date 自动判断dns解析使用国外优先模式...
				echo_date 国外解析方案【$(get_dns_name $ss_foreign_dns)】自带国内cdn，无需加载cdn.conf，路由器开销小...
			else
				echo_date 自动判断dns解析使用国外优先模式...
				echo_date 国外解析方案【$(get_dns_name $ss_foreign_dns)】，需要加载cdn.conf提供国内cdn...
				echo_date 提示：cdn.conf规则量较大，如CPU占用偏高可考虑【替换为dnsmasq-fastlookup】（详见Web端说明）。
				# cdn列表按"cdn.txt内容md5+加速DNS"缓存于/tmp：同一次开机内切换节点/重启插件直接复用，
				# 免去11万+行的sed/sort/去重开销(ARMv7上数秒)；cdn.txt更新或更换加速DNS后自动重新生成。
				ss_dns_cdn_cache /koolshare/ss/rules/cdn.txt /tmp/sscdn.cache "$CDN" "$DNSC_PORT" || {
					echo_date "生成 CDN 加速列表失败。"
					return 1
				}
				ln -sf /tmp/sscdn.cache /tmp/sscdn.conf
			fi
		fi
	fi

	#ln_conf
	if [ -f /tmp/custom.conf ];then
		#echo_date 创建域自定义dnsmasq配置文件软链接到/jffs/configs/dnsmasq.d/custom.conf
		ln -sf /tmp/custom.conf /jffs/configs/dnsmasq.d/custom.conf
	fi
	if [ -f /tmp/wblist.conf ];then
		#echo_date 创建域名黑/白名单软链接到/jffs/configs/dnsmasq.d/wblist.conf
		ln -sf /tmp/wblist.conf /jffs/configs/dnsmasq.d/wblist.conf
	fi
	
	if [ -f /tmp/sscdn.conf ];then
		#echo_date 创建cdn加速列表软链接/jffs/configs/dnsmasq.d/cdn.conf
		ln -sf /tmp/sscdn.conf /jffs/configs/dnsmasq.d/cdn.conf
	fi

	if [ "$ss_basic_mode" == "1" ];then
		echo_date 创建gfwlist的软连接到/jffs/etc/dnsmasq.d/文件夹.
		ln -sf /koolshare/ss/rules/gfwlist.conf /jffs/configs/dnsmasq.d/gfwlist.conf
	elif [ "$ss_basic_mode" == "2" ] || [ "$ss_basic_mode" == "3" ];then
		if [ -n "$gfw_on" ];then
			echo_date 创建gfwlist的软连接到/jffs/etc/dnsmasq.d/文件夹.
			ln -sf /koolshare/ss/rules/gfwlist.conf /jffs/configs/dnsmasq.d/gfwlist.conf
		fi
	elif [ "$ss_basic_mode" == "6" ];then
		# 回国模式下默认方案是国内优先，所以gfwlist里的网站不能由127.0.0.1#7913来解析了，应该是国外当地直连
		if [ -n "`echo $ss_direct_user|grep :`" ];then
			echo_date 国外直连dns设定格式错误，将自动更正为8.8.8.8#53.
			ss_direct_user="8.8.8.8#53"
			dbus set ss_direct_user="8.8.8.8#53"
		fi
		echo_date 创建回国模式专用gfwlist的软连接到/jffs/etc/dnsmasq.d/文件夹.
		[ -z "$ss_direct_user" ] && ss_direct_user="8.8.8.8#53"
		cat /koolshare/ss/rules/gfwlist.conf|sed "s/127.0.0.1#7913/$ss_direct_user/g" > /tmp/gfwlist.conf
		ln -sf /tmp/gfwlist.conf /jffs/configs/dnsmasq.d/gfwlist.conf
	fi

	# Persist the frozen DNS mode/ACL plan so dnsmasq.postconf consumes the same snapshot.
	{
		printf 'ss_basic_mode=%s\n' "$ss_basic_mode"
		printf 'ss_dns_china=%s\n' "$ss_dns_china"
		printf 'ss_dns_china_user=%s\n' "$ss_dns_china_user"
		printf 'ss_direct_user=%s\n' "$ss_direct_user"
		printf 'gfw_on=%s\n' "$([ -n "$gfw_on" ] && echo 1)"
		printf 'chn_on=%s\n' "$([ -n "$chn_on" ] && echo 1)"
		printf 'all_on=%s\n' "$([ -n "$all_on" ] && echo 1)"
	} > /tmp/ss_dnsmasq.plan 2>/dev/null || :
	#echo_date 创建dnsmasq.postconf软连接到/jffs/scripts/文件夹.
	[ ! -L "/jffs/scripts/dnsmasq.postconf" ] && ln -sf /koolshare/ss/rules/dnsmasq.postconf /jffs/scripts/dnsmasq.postconf
}

start_haveged(){
	echo_date "启动haveged，为系统提供更多的可用熵！"
	haveged -w 1024 8>&- >/dev/null 2>&1
}

auto_start(){
	# nat_auto_start
	mkdir -p /jffs/scripts
	# creating iptables rules to nat-start
	if [ ! -f /jffs/scripts/nat-start ]; then
	cat > /jffs/scripts/nat-start <<-EOF
		#!/bin/sh
		/usr/bin/onnatstart.sh
		
		EOF
	fi
	
	writenat=$(cat /jffs/scripts/nat-start | grep "ssconfig")
	if [ -z "$writenat" ];then
		echo_date 添加nat-start触发事件...用于ss的nat规则重启后或网络恢复后的加载...
		sed -i '2a sh /koolshare/ss/ssconfig.sh' /jffs/scripts/nat-start
		chmod +x /jffs/scripts/nat-start
	fi

	# wan_auto_start
	# Add service to auto start
	if [ ! -f /jffs/scripts/wan-start ]; then
		cat > /jffs/scripts/wan-start <<-EOF
			#!/bin/sh
			/usr/bin/onwanstart.sh
			
			EOF
	fi
	
	startss=$(cat /jffs/scripts/wan-start | grep "/koolshare/scripts/ss_config.sh")
	if [ -z "$startss" ];then
		echo_date 添加wan-start触发事件...用于ss的各种程序的开机启动...
		sed -i '2a sh /koolshare/scripts/ss_config.sh' /jffs/scripts/wan-start
	fi
	chmod +x /jffs/scripts/wan-start
}

start_ss_redir(){
	if [ "$ss_basic_type" == "1" ];then
		echo_date 开启ssr-redir进程，用于透明代理.
		BIN=rss-redir
	elif  [ "$ss_basic_type" == "0" ];then
		if [ "$ss_basic_ss_v2ray_plugin" = "1" ]; then
			echo_date "当前安装包未包含 v2ray-plugin，请改用 simple-obfs、关闭插件或切换 Xray 节点。"
			close_in_five
		fi
		# ss-libev需要大于160的熵才能正常工作
		start_haveged
		echo_date 开启ss-redir进程，用于透明代理.
		ss_arg
		BIN=ss-redir
	fi

	# Start ss-redir
	local redir_status=0
	local redir_udp_ports=""
	# 守护进程必须写入新PID，旧文件不能作为本次启动成功的证据。
	rm -f /var/run/shadowsocks.pid || close_in_five
	set -- -c "$CONFIG_FILE"
	if [ "$ss_basic_type" = "0" ] && [ "$ss_basic_ss_v2ray_plugin" = "2" ] && [ -n "$ss_basic_ss_v2ray_plugin_opts" ]; then
		set -- "$@" --plugin obfs-local --plugin-opts "$ss_basic_ss_v2ray_plugin_opts"
	fi
	if [ "$mangle" == "1" ];then
		redir_udp_ports=3333
		# tcp udp go ss
		echo_date $BIN的 tcp 走$BIN.
		echo_date $BIN的 udp 走$BIN.
		set -- "$@" -u
	else
		# tcp only go ss
		echo_date $BIN的 tcp 走$BIN.
		echo_date $BIN的 udp 未开启.
	fi
	"$BIN" "$@" -f /var/run/shadowsocks.pid 8>&- >/dev/null 2>&1 || redir_status=$?
	if [ "$redir_status" != "0" ]; then
		echo_date "$BIN 启动失败（退出码 $redir_status），停止加载DNS与代理规则。"
		close_in_five
	fi
	if ! ss_wait_core_ready /var/run/shadowsocks.pid 3333 "$redir_udp_ports"; then
		echo_date "$BIN 未能建立本次启动所需的TCP/UDP监听，停止加载DNS与代理规则。"
		close_in_five
	fi
	echo_date $BIN 启动完毕！.
}

get_function_switch() {
	case "$1" in
		1)
			echo "true"
		;;
		*)
			echo "false"
		;;
	esac
}

resolve_node_ip4json(){
	local node_protocol node_server resolver ok=0
	local SS_BOOTSTRAP_IP="" SS_BOOTSTRAP_IPS="" SS_BOOTSTRAP_RESOLVER=""
	node_protocol=$(jq -r '(.outbounds // [] | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}).protocol // empty' "$V2RAY_CONFIG_FILE") || return 1
	case "$node_protocol" in
		vless) node_server=$(jq -r '(.outbounds // [] | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}).settings | (.vnext[0].address // .address // empty)' "$V2RAY_CONFIG_FILE") ;;
		vmess) node_server=$(jq -r '(.outbounds // [] | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}).settings.vnext[0].address // empty' "$V2RAY_CONFIG_FILE") ;;
		socks|trojan|trojan-go|shadowsocks) node_server=$(jq -r '(.outbounds // [] | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}).settings.servers[0].address // empty' "$V2RAY_CONFIG_FILE") ;;
		*) echo_date "自定义出站无可自动解析的节点，请确保其出口地址已加入白名单。"; return 0 ;;
	esac
	resolver=$(get_server_resolver)
	ss_basic_server_ip=""
	SS_SERVER_BOOTSTRAP_IPS=""
	SS_SERVER_BOOTSTRAP_RESOLVER=""
	if type ss_dns_bootstrap_ipv4_resolve >/dev/null 2>&1; then
		ss_dns_bootstrap_ipv4_resolve "$node_server" "$resolver" && ok=1
	elif SS_BOOTSTRAP_IP=$(ss_dns_bootstrap_ipv4 "$node_server" "$resolver"); then
		SS_BOOTSTRAP_IPS="$SS_BOOTSTRAP_IP"
		SS_BOOTSTRAP_RESOLVER="$resolver"
		ok=1
	fi
	if [ "$ok" != "1" ]; then
		echo_date "自定义JSON节点解析失败（无有效IPv4），已阻止启动。"
		return 1
	fi
	ss_basic_server_ip="$SS_BOOTSTRAP_IP"
	SS_SERVER_BOOTSTRAP_IPS="$SS_BOOTSTRAP_IPS"
	SS_SERVER_BOOTSTRAP_RESOLVER="$SS_BOOTSTRAP_RESOLVER"
	dbus set "ss_basic_server_ip=$SS_BOOTSTRAP_IP"
	if ! ss_dns_valid_ipv4 "$node_server"; then
		if type ss_dns_apply_node_record >/dev/null 2>&1; then
			ss_dns_apply_node_record "$node_server" "$SS_BOOTSTRAP_IP" "$SS_BOOTSTRAP_RESOLVER" /jffs/configs/dnsmasq.d/ss_server.conf /tmp/ss_host.conf
		else
			if ss_dns_valid_ipv4 "$SS_BOOTSTRAP_RESOLVER"; then
				printf 'server=/%s/%s#53\n' "$node_server" "$SS_BOOTSTRAP_RESOLVER" > /jffs/configs/dnsmasq.d/ss_server.conf
			else
				rm -f /jffs/configs/dnsmasq.d/ss_server.conf
			fi
			printf 'address=/%s/%s\n' "$node_server" "$SS_BOOTSTRAP_IP" > /tmp/ss_host.conf
		fi
		if [ -n "$SS_BOOTSTRAP_RESOLVER" ] && [ "$SS_BOOTSTRAP_RESOLVER" != "$resolver" ]; then
			echo_date "自定义JSON节点主DNS(${resolver:-无效})不可用，已切换为实际生效的回退DNS(${SS_BOOTSTRAP_RESOLVER})。"
		elif [ -z "$SS_BOOTSTRAP_RESOLVER" ]; then
			echo_date "自定义JSON节点域名通过系统解析成功，不固定失效的专用DNS上游。"
		fi
	fi
	return 0
}


# Xray透明入站构造器：把祖传的单个 dokodemo(tcp,udp) 拆成 in-redir(tcp,redirect)+
# in-tproxy(udp,tproxy)。缺 sockopt.tproxy="tproxy" 正是UDP被TPROXY送进3333却黑洞的根因。
# 输出紧凑单行合法JSON，便于嵌入普通heredoc与转义的custom TEMPLATE字符串。
xray_in_redir(){
	local sniff=""
	# 内置 merlin_client 裁剪版 Xray 禁用了 quic 嗅探，TCP 透明入站仅启用 http/tls 嗅探。
	[ "${ss_basic_xray_sniffing:-0}" = "1" ] && sniff=',"sniffing":{"enabled":true,"destOverride":["http","tls"],"routeOnly":false}'
	printf '{"tag":"in-redir","listen":"0.0.0.0","port":3333,"protocol":"dokodemo-door","settings":{"network":"tcp","followRedirect":true},"streamSettings":{"sockopt":{"tproxy":"redirect"}}%s}' "$sniff"
}
xray_in_tproxy(){
	printf '%s' '{"tag":"in-tproxy","listen":"0.0.0.0","port":3333,"protocol":"dokodemo-door","settings":{"network":"udp","followRedirect":true},"streamSettings":{"sockopt":{"tproxy":"tproxy"}}}'
}

ss_xray_memlimit(){
	local mem_kb
	mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' "${SS_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null)
	case "$mem_kb" in ''|*[!0-9]*) mem_kb=0 ;; esac
	if [ "$mem_kb" -gt 600000 ]; then
		echo "256MiB"
	elif [ "$mem_kb" -gt 300000 ]; then
		echo "160MiB"
	else
		echo "80MiB"
	fi
}

ss_xray_assemble_custom(){
	local raw_file="$1" out_file="$2" socks_port=23456 dns_port=""
	if [ "$ss_foreign_dns" == "7" ]; then
		socks_port=""
		dns_port="$DNSF_PORT"
	fi
	# 1) 统一 OUTBOUNDS 为非空数组，并前置校验主出站结构（避免简式写法停旧核心后才在节点解析失败）
	if ! ss_xray_validate_custom_outbounds "$raw_file"; then
		echo_date "${SS_XRAY_CUSTOM_ERR:-自定义JSON缺少有效outbounds配置。}"
		return 1
	fi
	if ! ss_xray_write_custom "$raw_file" "$out_file" "$socks_port" 1 "$mangle" "$dns_port" "${SS_QUIC_AUTO_ACTIVE:-0}" "$SS_QUIC_PROBE_PORT1" "$SS_QUIC_PROBE_PORT2"; then
		echo_date "自定义Xray配置文件组装失败。"
		rm -f "$out_file"
		return 1
	fi
	return 0
}

ss_xray_test_config(){
	local cfg_file="$1" bin_dir="${SS_BIN_DIR:-/koolshare/bin}"
	local test_md5_file="${SS_XRAY_TEST_MD5_FILE:-/tmp/ss_xray_tested.md5}"
	local cfg_md5="" bin_md5="" cur_sig="" prev_sig="" test_err="" xray_bin="xray"
	[ -r "$cfg_file" ] || return 1
	cfg_md5=$(ss_content_md5 < "$cfg_file" 2>/dev/null) || cfg_md5=""
	if [ -r "$bin_dir/xray" ]; then
		if [ "${SS_XRAY_BIN_MD5_CACHE:-0}" = "1" ] && [ "${SS_XRAY_BIN_MD5_PATH:-}" = "$bin_dir/xray" ] && [ -n "${SS_XRAY_BIN_MD5_VAL:-}" ]; then
			bin_md5="$SS_XRAY_BIN_MD5_VAL"
		else
			bin_md5=$(ss_content_md5 < "$bin_dir/xray" 2>/dev/null) || bin_md5=""
			if [ "${SS_XRAY_BIN_MD5_CACHE:-0}" = "1" ] && [ -n "$bin_md5" ]; then
				SS_XRAY_BIN_MD5_PATH="$bin_dir/xray"
				SS_XRAY_BIN_MD5_VAL="$bin_md5"
			fi
		fi
	fi
	[ -n "$cfg_md5" ] && [ -n "$bin_md5" ] && cur_sig="${cfg_md5}:${bin_md5}"
	[ -r "$test_md5_file" ] && prev_sig=$(cat "$test_md5_file" 2>/dev/null)
	if [ -n "$cur_sig" ] && [ "$cur_sig" = "$prev_sig" ]; then
		echo_date "复用已通过校验的 Xray 配置（内容未变更）。"
		return 0
	fi
	[ -x "$bin_dir/xray" ] && xray_bin="$bin_dir/xray"
	if test_err=$(cd "$bin_dir" && GOMEMLIMIT=$(ss_xray_memlimit) GOGC=50 "$xray_bin" run -test -config="$cfg_file" 2>&1); then
		echo_date Xray配置文件通过测试!!!
		if [ -n "$cur_sig" ]; then
			(umask 077; printf '%s\n' "$cur_sig" > "$test_md5_file.$$") && mv -f "$test_md5_file.$$" "$test_md5_file" 2>/dev/null || rm -f "$test_md5_file.$$"
		fi
		return 0
	fi
	echo_date Xray配置文件没有通过测试，请检查设置!!!
	[ -n "$test_err" ] && echo_date "Xray校验详情：$(printf '%s\n' "$test_err" | tail -n 3 | tr '\n' ' ')"
	return 1
}

ss_choose_quic_probe_ports(){
	local p cand1="" cand2=""
	SS_QUIC_PROBE_PORT1=23461
	SS_QUIC_PROBE_PORT2=23462
	[ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] || return 0
	for p in 23461 23462 23463 23464 23465 23466 23467 23468 23469 23470; do
		ss_port_listening_inodes udp "$p" 0 >/dev/null 2>&1 && continue
		if [ -z "$cand1" ]; then
			cand1="$p"
		elif [ -z "$cand2" ]; then
			cand2="$p"
			break
		fi
	done
	if [ -n "$cand1" ] && [ -n "$cand2" ]; then
		SS_QUIC_PROBE_PORT1="$cand1"
		SS_QUIC_PROBE_PORT2="$cand2"
		return 0
	fi
	echo_date "警告：无法为 QUIC 探针找到两个空闲回环 UDP 端口，本次停用自动探测并重新应用原节点静态 UDP 策略。"
	SS_QUIC_AUTO_ACTIVE=0
	SS_QUIC_AUTO_REASON="probe_ports_busy"
	ss_apply_vision_static_fallback
	return 1
}

create_v2ray_json(){
	rm -rf "$V2RAY_CONFIG_FILE_TMP"
	rm -rf "$V2RAY_CONFIG_FILE"
	if [ "$ss_basic_v2ray_use_json" == "0" ]; then
		local ss_basic_server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}" socks_port=23456 dns_port=""
		if [ "$ss_foreign_dns" = "7" ]; then socks_port=""; dns_port="$DNSF_PORT"; fi
		[ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && ss_choose_quic_probe_ports || :
		if ! ss_xray_write_manual "$ss_basic_v2ray_protocol" "$V2RAY_CONFIG_FILE" "$socks_port" 1 "$mangle" "$dns_port" "${SS_QUIC_AUTO_ACTIVE:-0}" "$SS_QUIC_PROBE_PORT1" "$SS_QUIC_PROBE_PORT2"; then
			echo_date "Xray节点配置无效；请检查协议、传输、REALITY及Fragment设置。"
			close_in_five
			return 1
		fi
		echo_date "V2Ray/Xray 配置文件写入成功: $V2RAY_CONFIG_FILE"
		if [ "${ss_basic_xray_sniffing:-0}" = "1" ]; then
			echo_date "Xray 透明入站流量嗅探已开启（HTTP/TLS）。"
		fi
		if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
			echo_date "QUIC 自动探测双出站已生成：TCP 保留原出站，UDP/探针（127.0.0.1:${SS_QUIC_PROBE_PORT1}/${SS_QUIC_PROBE_PORT2}）经 agentout-udp（xtls-rprx-vision-udp443）。"
		elif ss_xray_is_plain_vision_config "$V2RAY_CONFIG_FILE" && [ "$mangle" = "1" ]; then
			echo_date "提示：当前有效出站使用普通 xtls-rprx-vision，Xray 会主动拒绝 UDP/443（QUIC）；mangle 链将自动跳过 UDP/443 交由兜底回退 TCP，并保留其余非 443 UDP 透明代理。"
		fi
		if ! ss_xray_test_config "$V2RAY_CONFIG_FILE"; then
			rm -rf "$V2RAY_CONFIG_FILE"
			close_in_five
			return 1
		fi
	elif [ "$ss_basic_v2ray_use_json" == "1" ]; then
		echo_date 使用自定义的v2ray json配置文件...
		if ! printf '%s' "$ss_basic_v2ray_json" | base64_decode >"$V2RAY_CONFIG_FILE_TMP"; then
			echo_date "自定义JSON解码失败。"
			rm -rf "$V2RAY_CONFIG_FILE_TMP"
			return 1
		fi
		echo_date 解析V2Ray配置文件...
		[ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && ss_choose_quic_probe_ports || :
		if ! ss_xray_assemble_custom "$V2RAY_CONFIG_FILE_TMP" "$V2RAY_CONFIG_FILE"; then
			rm -rf "$V2RAY_CONFIG_FILE_TMP" "$V2RAY_CONFIG_FILE"
			return 1
		fi
		echo_date "V2Ray/Xray 配置文件写入成功: $V2RAY_CONFIG_FILE"
		if [ "${ss_basic_xray_sniffing:-0}" = "1" ]; then
			echo_date "Xray 透明入站流量嗅探已开启（HTTP/TLS）。"
		fi
		if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
			echo_date "QUIC 自动探测双出站已生成：TCP 保留原自定义出站，UDP/探针（127.0.0.1:${SS_QUIC_PROBE_PORT1}/${SS_QUIC_PROBE_PORT2}）经 agentout-udp（xtls-rprx-vision-udp443）。"
		elif ss_xray_is_plain_vision_config "$V2RAY_CONFIG_FILE" && [ "$mangle" = "1" ]; then
			echo_date "提示：当前自定义出站使用普通 xtls-rprx-vision，Xray 会主动拒绝 UDP/443（QUIC）；mangle 链将自动跳过 UDP/443 交由兜底回退 TCP，并保留其余非 443 UDP 透明代理。"
		fi

		# 检测用户json的服务器ip地址
		resolve_node_ip4json || return 1

		if ! ss_xray_test_config "$V2RAY_CONFIG_FILE"; then
			rm -rf "$V2RAY_CONFIG_FILE_TMP"
			rm -rf "$V2RAY_CONFIG_FILE"
			close_in_five
			return 1
		fi
	fi
	return 0
}

create_trojan_json(){
	local ss_basic_server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}"
	if ! ss_xray_write_manual trojan "$V2RAY_CONFIG_FILE" 23456 1 "$mangle" ""; then
		echo_date "trojan配置生成失败，请检查节点设置。"
		close_in_five
		return 1
	fi
	if ! ss_xray_test_config "$V2RAY_CONFIG_FILE"; then
		rm -rf "$V2RAY_CONFIG_FILE"
		close_in_five
		return 1
	fi
}


create_trojango_json(){
	local ss_basic_server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}"
	if ! ss_xray_write_manual trojan-go "$V2RAY_CONFIG_FILE" 23456 1 "$mangle" ""; then
		echo_date "trojan-go配置生成失败，请检查节点设置。"
		close_in_five
		return 1
	fi
	if ! ss_xray_test_config "$V2RAY_CONFIG_FILE"; then
		rm -rf "$V2RAY_CONFIG_FILE"
		close_in_five
		return 1
	fi
}

create_naive_json(){
	local server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}"
	if ! ss_naive_write_config "$NAIVE_CONFIG_FILE" redir://0.0.0.0:3333 "$ss_basic_naive_protocol" "$ss_basic_naive_user" "$ss_basic_password" "$server" "$ss_basic_port" ||
	   ! ss_naive_write_config "$NAIVE2_CONFIG_FILE" socks://127.0.0.1:23456 "$ss_basic_naive_protocol" "$ss_basic_naive_user" "$ss_basic_password" "$server" "$ss_basic_port"; then
		echo_date "Naive配置生成失败。"
		close_in_five
		return 1
	fi
}


create_ss2022_json(){
	local ss_basic_server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}"
	if ! ss_xray_write_manual shadowsocks "$V2RAY_CONFIG_FILE" 23456 1 "$mangle" ""; then
		echo_date "shadowsocks配置生成失败，请检查节点设置。"
		close_in_five
		return 1
	fi
	if ! ss_xray_test_config "$V2RAY_CONFIG_FILE"; then
		rm -rf "$V2RAY_CONFIG_FILE"
		close_in_five
		return 1
	fi
}


hy2_validate_switch(){
	case "$2" in
		0|1) return 0 ;;
		*) echo_date "Hysteria2 配置校验失败：$1 开关只能是 0 或 1。"; return 1 ;;
	esac
}

hy2_validate_ipv4(){
	awk -v value="$1" 'BEGIN {
		if (split(value, octets, ".") != 4) exit 1
		for (i = 1; i <= 4; i++) {
			if (octets[i] !~ /^[0-9]+$/ || (length(octets[i]) > 1 && substr(octets[i], 1, 1) == "0") || octets[i] > 255) exit 1
		}
	}'
}

hy2_validate_server_host(){
	local host="$1"
	local ipv6=""
	local ipv4_tail=""
	local domain=""
	local old_ifs="$IFS"
	local label=""
	[ -n "$host" ] && [ ${#host} -le 254 ] || return 1
	case "$host" in
		\[*\])
			ipv6="${host#\[}"
			ipv6="${ipv6%\]}"
			case "$ipv6" in
				''|*[!0-9A-Fa-f:.]*|*:::*) return 1 ;;
			esac
			case "$ipv6" in
				*.*)
					ipv4_tail="${ipv6##*:}"
					[ "$ipv4_tail" != "$ipv6" ] && hy2_validate_ipv4 "$ipv4_tail" || return 1
					ipv6="${ipv6%:*}:0:0"
					;;
			esac
			awk -v value="$ipv6" 'BEGIN {
				if (index(value, ":") == 0) exit 1
				rest = value
				compressed = 0
				while ((pos = index(rest, "::")) > 0) {
					compressed++
					rest = substr(rest, pos + 2)
				}
				if (compressed > 1) exit 1
				n = split(value, parts, ":")
				groups = 0
				for (i = 1; i <= n; i++) {
					if (length(parts[i]) == 0) continue
					if (length(parts[i]) > 4 || parts[i] !~ /^[0-9A-Fa-f]+$/) exit 1
					groups++
				}
				if (compressed == 1) exit !(groups < 8)
				exit !(groups == 8)
			}' || return 1
			;;
		*'['*|*']'*|*:*) return 1 ;;
		*)
			domain="$host"
			case "$domain" in
				*.) domain="${domain%.}" ;;
			esac
			[ -n "$domain" ] && [ ${#domain} -le 253 ] || return 1
			case "$domain" in
				*[!0-9.]*)
					case "$domain" in
						.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;;
					esac
					IFS='.'
					set -- $domain
					IFS="$old_ifs"
					for label in "$@"; do
						[ ${#label} -le 63 ] || return 1
						case "$label" in
							''|-*|*-|*[!A-Za-z0-9-]*) return 1 ;;
						esac
					done
					;;
				*) hy2_validate_ipv4 "$domain" || return 1 ;;
			esac
			;;
	esac
	return 0
}

hy2_validate_port_spec(){
	local label="$1"
	local port_spec="$2"
	local old_ifs="$IFS"
	local item=""
	local start=""
	local end=""
	case "$port_spec" in
		''|*[!0-9,-]*|,*|*,|*,,*) echo_date "Hysteria2 配置校验失败：$label 必须是单端口或逗号分隔的端口段。"; return 1 ;;
	esac
	IFS=','
	set -- $port_spec
	IFS="$old_ifs"
	for item in "$@"; do
		case "$item" in
			''|*[!0-9-]*|*-*-*|-*|*-) echo_date "Hysteria2 配置校验失败：$label 端口段格式不合法。"; return 1 ;;
			*-*) start="${item%%-*}"; end="${item#*-}" ;;
			*) start="$item"; end="$item" ;;
		esac
		if ! awk -v start="$start" -v end="$end" 'BEGIN { exit !(start >= 1 && start <= 65535 && end >= start && end <= 65535) }'; then
			echo_date "Hysteria2 配置校验失败：$label 的所有端点必须递增且位于 1-65535。"
			return 1
		fi
	done
	return 0
}

hy2_core_version(){
	/koolshare/bin/hysteria version 2>&1 | awk '/Version:/ {gsub(/^v/, "", $2); print $2; exit}'
}

hy2_validate_global_json(){
	local config_file="$1"
	local core_version=""
	if ! jq -e '
		type == "object" and length > 0 and
		(length == ([keys[] | select(. == "obfs" or . == "congestion" or . == "bandwidth")] | length)) and
		((has("obfs") | not) or (.obfs |
			type == "object" and
			(if .type == "salamander" then
				length == 2 and
				(length == ([keys[] | select(. == "type" or . == "salamander")] | length)) and
				(.salamander | type == "object" and length == 1 and (.password | type == "string" and (@base64 | length) >= 8))
			elif .type == "gecko" then
				(length == ([keys[] | select(. == "type" or . == "gecko")] | length)) and
				(.gecko |
					type == "object" and
					(length == ([keys[] | select(. == "password" or . == "minPacketSize" or . == "maxPacketSize")] | length)) and
					(.password | type == "string" and (@base64 | length) >= 8) and
					((has("minPacketSize") | not) or ((.minPacketSize | type) == "number" and (.minPacketSize % 1) == 0 and .minPacketSize > 0)) and
					((has("maxPacketSize") | not) or ((.maxPacketSize | type) == "number" and (.maxPacketSize % 1) == 0 and .maxPacketSize > 0)) and
					((.minPacketSize // 512) <= (.maxPacketSize // 1200)) and
					((.maxPacketSize // 1200) <= 2048))
			else false end))) and
		((has("congestion") | not) or (.congestion |
			type == "object" and
			(if .type == "bbr" then
				(length == ([keys[] | select(. == "type" or . == "bbrProfile")] | length)) and
				((has("bbrProfile") | not) or (.bbrProfile == "standard" or .bbrProfile == "conservative" or .bbrProfile == "aggressive"))
			elif .type == "reno" then
				length == 1 and (length == ([keys[] | select(. == "type")] | length))
			else false end))) and
		((has("bandwidth") | not) or (.bandwidth |
			type == "object" and length > 0 and
			(length == ([keys[] | select(. == "up" or . == "down")] | length)) and
			((has("up") | not) or (.up | type) == "string") and
			((has("down") | not) or (.down | type) == "string")))
	' "$config_file" >/dev/null 2>&1; then
		echo_date "Hysteria2 设定校验失败：混淆、拥塞控制或带宽参数不合法。"
		return 1
	fi
	if ! jq -r '.bandwidth.up // empty, .bandwidth.down // empty' "$config_file" 2>/dev/null |
		awk '/^[1-9][0-9]*[[:space:]]+mbps$/ { next } { exit 1 }'; then
		echo_date "Hysteria2 设定校验失败：带宽必须使用正整数加 mbps，例如 100 mbps。"
		return 1
	fi

	if jq -e 'has("congestion")' "$config_file" >/dev/null 2>&1; then
		core_version=`hy2_core_version`
		if [ -z "$core_version" ] || [ "`ss_versioncmp "$core_version" 2.8.1`" == "1" ]; then
			echo_date "Hysteria2 设定校验失败：congestion 需要 Hysteria v2.8.1+，当前版本为 ${core_version:-未知}。"
			return 1
		fi
	fi
	if jq -e '.obfs.type == "gecko"' "$config_file" >/dev/null 2>&1; then
		[ -n "$core_version" ] || core_version=`hy2_core_version`
		if [ -z "$core_version" ] || [ "`ss_versioncmp "$core_version" 2.9.2`" == "1" ]; then
			echo_date "Hysteria2 设定校验失败：gecko 需要 Hysteria v2.9.2+，当前版本为 ${core_version:-未知}。"
			return 1
		fi
	fi
	return 0
}

hy2_normalize_cc_json(){
	local config_file="$1"
	local output_file="$2"
	local cc_mode="$3"
	case "$cc_mode" in
		brutal)
			if jq -e 'has("bandwidth")' "$config_file" >/dev/null 2>&1; then
				return 0
			fi
			jq '. + {bandwidth: {up: "100 mbps", down: "200 mbps"}}' "$config_file" >"$output_file"
			;;
		bbr)
			jq '
				del(.bandwidth) |
				if (.congestion.type == "bbr" and
					(.congestion.bbrProfile == "conservative" or .congestion.bbrProfile == "aggressive"))
				then . else del(.congestion) end
			' "$config_file" >"$output_file"
			;;
		reno)
			jq 'del(.bandwidth) | .congestion = {type: "reno"}' "$config_file" >"$output_file"
			;;
		*)
			return 1
			;;
	esac || {
		rm -f "$output_file"
		return 1
	}
	if ! mv "$output_file" "$config_file"; then
		rm -f "$output_file"
		return 1
	fi
	return 0
}

hy2_validate_cc_mode_json(){
	local config_file="$1"
	local cc_mode="$2"
	case "$cc_mode" in
		brutal)
			jq -e 'has("bandwidth")' "$config_file" >/dev/null 2>&1
			;;
		bbr)
			jq -e '
				(has("bandwidth") | not) and
				((has("congestion") | not) or .congestion.type == "bbr")
			' "$config_file" >/dev/null 2>&1
			;;
		reno)
			jq -e '
				(has("bandwidth") | not) and .congestion.type == "reno"
			' "$config_file" >/dev/null 2>&1
			;;
		*)
			return 1
			;;
	esac
}

hy2_validate_final_json(){
	local config_file="$1"
	local global_check="${config_file}.global-check"
	if ! jq -e '
		type == "object" and
		(length == ([keys[] | select(. == "server" or . == "auth" or . == "tls" or . == "fastOpen" or . == "lazy" or . == "socks5" or . == "tcpRedirect" or . == "obfs" or . == "congestion" or . == "bandwidth")] | length)) and
		(.server | type == "string" and length > 0) and
		(.auth | type == "string" and length > 0) and
		(.tls | type == "object" and length == 2 and (.sni | type == "string") and (.insecure | type == "boolean")) and
		(.fastOpen | type == "boolean") and (.lazy | type == "boolean") and
		(.socks5 | type == "object" and length == 1 and (.listen | type == "string" and length > 0)) and
		(.tcpRedirect | type == "object" and length == 1 and (.listen | type == "string" and length > 0)) and
		(has("udpTProxy") | not)
	' "$config_file" >/dev/null 2>&1; then
		rm -f "$global_check"
		return 1
	fi
	if ! jq 'del(.server, .auth, .tls, .fastOpen, .lazy, .socks5, .tcpRedirect)' "$config_file" >"$global_check" 2>/dev/null; then
		rm -f "$global_check"
		return 1
	fi
	if jq -e 'length > 0' "$global_check" >/dev/null 2>&1 && ! hy2_validate_global_json "$global_check"; then
		rm -f "$global_check"
		return 1
	fi
	rm -f "$global_check"
	return 0
}

hy2_prepare_current_profile(){
	if [ -n "$SS_CONFIG_SNAPSHOT" ]; then
		ss_hy2_load_profile "${ssconf_basic_node:-0}" current
		return $?
	fi
	local node
	node=$(ss_hy2_current_node)
	if ! ss_hy2_migrate_legacy; then
		echo_date "Hysteria2 节点设定迁移失败，旧配置已保留。"
		ss_hy2_has_node_settings "$node" || return 1
	fi
	if ! ss_hy2_load_profile "$node" current; then
		echo_date "Hysteria2 当前节点不存在、已改变或配置不完整，已阻止应用。"
		return 1
	fi
}

create_hy2_json(){
	local config_base="${HY2_CONFIG_FILE}.base"
	local config_tmp="${HY2_CONFIG_FILE}.tmp"
	local config_default="${HY2_CONFIG_FILE}.default"
	local server_host=""
	local insecure="false"
	local fast_open="false"
	local lazy="false"
	local hy2_cc_mode hy2_json
	rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
	if [ "$ss_basic_type" == "4" ] && [ "$ss_basic_trojan_binary" == "Hysteria2" ]; then
		if [ "$HY2_APPLY_PROFILE" != 1 ]; then
			hy2_prepare_current_profile || return 1
		fi
		hy2_json="$HY2_NODE_JSON"
		hy2_cc_mode="$HY2_NODE_CC_MODE"
		hy2_validate_switch "fastOpen" "$HY2_NODE_FAST_OPEN" || return 1
		hy2_validate_switch "lazy" "$HY2_NODE_LAZY" || return 1
		hy2_validate_switch "TLS insecure" "$HY2_PROFILE_INSECURE" || return 1

		server_host="$HY2_PROFILE_SERVER"
		if [ -z "$server_host" ] || [ -z "$HY2_PROFILE_PASSWORD" ]; then
			echo_date "Hysteria2 配置校验失败：服务器地址和认证密码不能为空。"
			return 1
		fi
		if ! hy2_validate_server_host "$server_host"; then
			echo_date "Hysteria2 配置校验失败：服务器地址必须是合法域名、IPv4 或方括号 IPv6。"
			return 1
		fi
		hy2_validate_port_spec "服务器端口" "$HY2_PROFILE_PORT" || return 1

		insecure=`get_function_switch "$HY2_PROFILE_INSECURE"`
		fast_open=`get_function_switch "$HY2_NODE_FAST_OPEN"`
		lazy=`get_function_switch "$HY2_NODE_LAZY"`

		echo_date 生成Hysteria2配置文件...
		if ! jq -n \
			--arg server "${server_host}:$HY2_PROFILE_PORT" \
			--arg auth "$HY2_PROFILE_PASSWORD" \
			--arg sni "$HY2_PROFILE_SNI" \
			--argjson insecure "$insecure" \
			--argjson fast_open "$fast_open" \
			--argjson lazy "$lazy" '
			{
				server: $server,
				auth: $auth,
				tls: {sni: $sni, insecure: $insecure},
				fastOpen: $fast_open,
				lazy: $lazy,
				socks5: {listen: "127.0.0.1:23456"},
				tcpRedirect: {listen: "0.0.0.0:3333"}
			}
		' >"$config_base"; then
			echo_date "Hysteria2 配置生成失败。"
			rm -f "$config_base" "$config_tmp"
			return 1
		fi

		if [ -n "$hy2_json" ]; then
			ss_hy2_decode_json "$hy2_json" >"${HY2_GLOBAL_CONFIG_FILE}.tmp" || return 1
			if jq -e 'length > 0' "${HY2_GLOBAL_CONFIG_FILE}.tmp" >/dev/null 2>&1 && ! hy2_validate_global_json "${HY2_GLOBAL_CONFIG_FILE}.tmp"; then
				rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
				return 1
			fi
			if [ -z "$hy2_cc_mode" ]; then
				if jq -e 'has("bandwidth")' "${HY2_GLOBAL_CONFIG_FILE}.tmp" >/dev/null 2>&1; then
					hy2_cc_mode="brutal"
				else
					hy2_cc_mode=`jq -r 'if .congestion.type == "bbr" then "bbr" elif .congestion.type == "reno" then "reno" else "bbr" end' "${HY2_GLOBAL_CONFIG_FILE}.tmp" 2>/dev/null`
				fi
			fi
			if ! mv "${HY2_GLOBAL_CONFIG_FILE}.tmp" "$HY2_GLOBAL_CONFIG_FILE"; then
				echo_date "Hysteria2 设定临时文件写入失败。"
				rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
				return 1
			fi
			if ! jq -s '.[0] * .[1]' "$config_base" "$HY2_GLOBAL_CONFIG_FILE" >"$config_tmp"; then
				echo_date "Hysteria2 设定合并失败。"
				rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE"
				return 1
			fi
			echo_date Hysteria2设定合并成功
		else
			if ! mv "$config_base" "$config_tmp"; then
				echo_date "Hysteria2 基础配置临时文件写入失败。"
				rm -f "$config_base" "$config_tmp"
				return 1
			fi
		fi
		[ -n "$hy2_cc_mode" ] || hy2_cc_mode="brutal"
		case "$hy2_cc_mode" in
			brutal|bbr|reno) ;;
			*)
				echo_date "Hysteria2 配置校验失败：拥塞控制模式必须是 brutal、bbr 或 reno。"
				rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
				return 1
				;;
		esac
		if ! hy2_normalize_cc_json "$config_tmp" "$config_default" "$hy2_cc_mode"; then
			echo_date "Hysteria2 拥塞控制配置归一失败。"
			rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
			return 1
		fi
		if ! hy2_validate_cc_mode_json "$config_tmp" "$hy2_cc_mode"; then
			echo_date "Hysteria2 拥塞控制配置与所选模式不一致，已拒绝应用。"
			rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
			return 1
		fi
		if ! hy2_validate_final_json "$config_tmp"; then
			echo_date "Hysteria2 最终配置校验失败，已拒绝应用。"
			rm -f "$config_base" "$config_tmp" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
			return 1
		fi
		if ! mv "$config_tmp" "$HY2_CONFIG_FILE"; then
			echo_date "Hysteria2 最终配置写入失败，已拒绝应用。"
			rm -f "$config_base" "$config_tmp" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
			return 1
		fi
		rm -f "$config_base" "$config_default" "$HY2_GLOBAL_CONFIG_FILE" "${HY2_GLOBAL_CONFIG_FILE}.tmp"
		echo_date Hysteria2 配置文件写入成功到 "$HY2_CONFIG_FILE"
	fi
	return 0
}

start_xray_core() {
	if [ "$ss_basic_type" == "4" ]; then
		start_trojan
	elif [ "$SS2022" == "Y" ]; then
		start_ss2022		
	else
		start_xray
	fi
}

xray_wait_ready(){
	local pid="$1" tcp_ports="3333 23456" udp_ports=""
	[ "$mangle" = "1" ] && udp_ports=3333
	if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
		udp_ports="$udp_ports $SS_QUIC_PROBE_PORT1 $SS_QUIC_PROBE_PORT2"
	fi
	# 普通/自定义Xray在DNS模式7使用内置UDP DNS入站替代SOCKS。
	if [ "$2" = "dns" ]; then
		tcp_ports=3333
		udp_ports="$udp_ports $DNSF_PORT"
	fi
	ss_wait_core_ready "$pid" "$tcp_ports" "$udp_ports"
}

# DNS7 Xray and Naive normally have no SOCKS inbound in their base JSON. Use
# the same process and node for the probe. A failed optional configuration
# falls through to the caller's original launch, including its readiness checks.
ss_start_optional_socks(){
	local binary="$1" config="$2" port=23456 work pid identity udp=""
	[ -s "$config" ] || return 1
	if ss_tcp_listening "$port"; then
		case "$binary:$ss_foreign_dns" in naive:3|naive:5|naive:9|naive:10) return 1 ;; esac
		port=$((40000 + $$ % 16000))
		ss_tcp_listening "$port" && return 1
	fi
	work=$(ss_private_dir /tmp/ss-core-probe) || return 1
	if [ "$binary" = xray ]; then
		jq --arg port "$port" '.inbounds += [{tag:"in-exit-probe", protocol:"socks",
			listen:"127.0.0.1", port:($port|tonumber), settings:{auth:"noauth",udp:false}}]' "$config" > "$work/config.json" &&
			set -- xray run "-config=$work/config.json" || { rm -rf "$work"; return 1; }
		udp=$DNSF_PORT
		if [ "$mangle" = 1 ]; then
			udp="3333 $udp"
			[ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && udp="$udp $SS_QUIC_PROBE_PORT1 $SS_QUIC_PROBE_PORT2"
		fi
	else
		jq --arg port "$port" '.listen = [.listen, ("socks://127.0.0.1:" + $port)]' "$config" > "$work/config.json" &&
			set -- naive "$work/config.json" || { rm -rf "$work"; return 1; }
	fi
	"$@" 8>&- >/dev/null 2>&1 & pid=$!
	identity=$(ss_process_start_time "$pid")
	if ss_wait_core_ready "$pid" "3333 $port" "$udp"; then
		rm -rf "$work"
		SS_EXIT_PORT=$port
		SS_EXIT_SOCKS_PID=$SS_EXIT_CORE_PID
		SS_EXIT_SOCKS_TIME=$SS_EXIT_CORE_TIME
		if [ "$binary" = naive ] && [ "$port" = 23456 ]; then SS_DNS_SOCKS_READY=1; fi
		echo_date "$binary 启动成功，pid：$pid"
		return 0
	fi
	if [ -n "$identity" ] && [ "$(ss_process_start_time "$pid")" = "$identity" ]; then
		kill -KILL "$pid" 2>/dev/null
	fi
	wait "$pid" 2>/dev/null
	rm -rf "$work"
	echo_date "可选 SOCKS 监听不可用，恢复原核心配置。"
	return 1
}

ss_publish_exit_owner(){
	local file=${SS_EXIT_OWNER_FILE:-/tmp/ss_exit_socks.owner} mode=shared
	[ -n "$SS_EXIT_CORE_PID" ] && [ -n "$SS_EXIT_CORE_TIME" ] || return 0
	if [ -z "$SS_EXIT_SOCKS_PID" ]; then
		case "$ss_basic_type" in 0) mode=ss ;; 1) mode=ssr ;; *) return 0 ;; esac
	fi
	(umask 077; printf '%s %s %s %s %s %s %s\n' "$1" "$SS_EXIT_CORE_PID" "$SS_EXIT_CORE_TIME" \
		"$mode" "${SS_EXIT_SOCKS_PID:-0}" "${SS_EXIT_SOCKS_TIME:-0}" "${SS_EXIT_PORT:-0}" >"$file.$$" &&
		printf '%s\n' "${ss_basic_ss_v2ray_plugin:-0}" "$ss_basic_ss_v2ray_plugin_opts" >>"$file.$$") &&
		mv -f "$file.$$" "$file"
}

ss_publish_quic_owner(){
	local file="${SS_QUIC_OWNER_FILE:-/tmp/ss_quic_probe.owner}" gen="$1" rev="$2"
	rm -f "$file"
	[ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ] || return 0
	[ -n "$SS_EXIT_CORE_PID" ] && [ -n "$SS_EXIT_CORE_TIME" ] || return 1
	if (umask 077; printf '%s %s %s %s %s %s\n' "$gen" "$rev" "$SS_EXIT_CORE_PID" "$SS_EXIT_CORE_TIME" \
		"$SS_QUIC_PROBE_PORT1" "$SS_QUIC_PROBE_PORT2" >"$file.$$") && mv -f "$file.$$" "$file"; then
		return 0
	fi
	rm -f "$file.$$" >/dev/null 2>&1
	return 1
}

ss_core_identity(){
	local memlimit="" ver="" bin_dir="${SS_BIN_DIR:-/koolshare/bin}"
	SS_CORE_LABEL="SS"
	SS_CORE_BIN="ss-redir"
	SS_CORE_VER="-"
	SS_CORE_LIMIT_MB=0
	SS_CORE_LOG="-"
	case "$ss_basic_type:$ss_basic_trojan_binary" in
		0:*)
			if [ "$SS2022" = "Y" ]; then
				SS_CORE_LABEL="Xray"; SS_CORE_BIN="xray"; SS_CORE_LOG="/tmp/v2ray_log.log"
			else
				SS_CORE_LABEL="SS"; SS_CORE_BIN="ss-redir"
			fi
			;;
		1:*)
			SS_CORE_LABEL="SSR"; SS_CORE_BIN="rss-redir"
			;;
		3:*|4:Trojan|4:Trojan-Go)
			SS_CORE_LABEL="Xray"; SS_CORE_BIN="xray"; SS_CORE_LOG="/tmp/v2ray_log.log"
			;;
		4:Hysteria2)
			SS_CORE_LABEL="HY2"; SS_CORE_BIN="hysteria"
			;;
		4:AnyTLS)
			SS_CORE_LABEL="AnyTLS"; SS_CORE_BIN="anytls"; SS_CORE_LOG="/tmp/anytls.log"
			;;
		5:*)
			SS_CORE_LABEL="Naive"; SS_CORE_BIN="naive"
			;;
	esac
	if [ "$SS_CORE_LABEL" = "Xray" ]; then
		memlimit=$(ss_xray_memlimit 2>/dev/null)
		memlimit=${memlimit%MiB}
		case "$memlimit" in ''|*[!0-9]*) memlimit=80 ;; esac
		SS_CORE_LIMIT_MB="$memlimit"
	fi
	if type dbus >/dev/null 2>&1; then
		case "$SS_CORE_BIN" in
			xray|hysteria|naive|anytls)
				ver=$(dbus get "ss_basic_${SS_CORE_BIN}_version" 2>/dev/null)
				;;
		esac
	fi
	if [ -z "$ver" ] && [ -x "$bin_dir/$SS_CORE_BIN" ]; then
		case "$SS_CORE_BIN" in
			xray|naive)
				ver=$("$bin_dir/$SS_CORE_BIN" -version 2>/dev/null | head -n 1 | awk '{sub(/^v/, "", $2); print $2}')
				;;
			hysteria)
				ver=$("$bin_dir/$SS_CORE_BIN" version 2>/dev/null | awk '/Version:/ {sub(/^v/, "", $2); print $2; exit}')
				;;
			anytls)
				ver=$("$bin_dir/$SS_CORE_BIN" -version 2>/dev/null | head -n 1 | awk '{sub(/^v/, "", $NF); print $NF}')
				;;
			ss-redir|rss-redir)
				ver=$("$bin_dir/$SS_CORE_BIN" -h 2>&1 | awk '/shadowsocks/ {print $2; exit}')
				;;
		esac
		ver=${ver#v}
		case "$ver" in
			''|*[!0-9A-Za-z._-]*) ver="" ;;
			*)
				if type dbus >/dev/null 2>&1; then
					case "$SS_CORE_BIN" in
						xray|hysteria|naive|anytls)
							dbus set "ss_basic_${SS_CORE_BIN}_version=$ver" >/dev/null 2>&1
							;;
					esac
				fi
				;;
		esac
	fi
	ver=${ver#v}
	case "$ver" in ''|*[!0-9A-Za-z._-]*) ver="-" ;; esac
	SS_CORE_VER="$ver"
}

ss_publish_core_meta(){
	local gen="$1" file="${SS_CORE_META_FILE:-/tmp/ss_core_meta.owner}"
	local start_up=0 rss_kb="-" free_kb="-" log_err=0 socks_port=0 socks_ok=1 c_state="ok" now="" tx_init="-" rx_init="-"
	[ -n "$SS_EXIT_CORE_PID" ] && [ -n "$SS_EXIT_CORE_TIME" ] || return 0
	ss_core_identity
	start_up=$(cut -d. -f1 "${SS_UPTIME_FILE:-/proc/uptime}" 2>/dev/null)
	case "$start_up" in ''|*[!0-9]*) start_up=0 ;; esac
	[ "${SS_EXIT_PORT:-0}" = "23456" ] && socks_port=23456
	if (umask 077; printf '%s %s %s %s %s %s %s %s %s\n' \
		"$gen" "$SS_EXIT_CORE_PID" "$SS_EXIT_CORE_TIME" \
		"$SS_CORE_LABEL" "$SS_CORE_VER" "$SS_CORE_LIMIT_MB" \
		"$start_up" "$SS_CORE_LOG" "$socks_port" >"$file.$$") && mv -f "$file.$$" "$file"; then
		:
	else
		rm -f "$file.$$" >/dev/null 2>&1
	fi
	if [ -r "/proc/$SS_EXIT_CORE_PID/status" ]; then
		rss_kb=$(awk '/^VmRSS:/ {print $2; exit}' "/proc/$SS_EXIT_CORE_PID/status" 2>/dev/null)
		case "$rss_kb" in ''|*[!0-9]*) rss_kb="-" ;; esac
	fi
	if [ -r "${SS_MEMINFO_FILE:-/proc/meminfo}" ]; then
		free_kb=$(awk '/^(MemFree|Buffers|Cached):/ {s+=$2; ok=1} END {if(ok) printf "%.0f", s}' "${SS_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null)
		case "$free_kb" in ''|*[!0-9]*) free_kb="-" ;; esac
	fi
	if [ "$SS_CORE_LOG" != "-" ] && [ -s "$SS_CORE_LOG" ]; then
		log_err=1
	fi
	if [ "$log_err" = 1 ]; then
		c_state="warn"
	elif [ "$SS_CORE_LIMIT_MB" -gt 0 ] && [ "$rss_kb" != "-" ]; then
		if [ $((rss_kb * 100)) -ge $((SS_CORE_LIMIT_MB * 1024 * 80)) ]; then
			c_state="warn"
		fi
	fi
	if [ "$c_state" = "ok" ] && [ "$free_kb" != "-" ] && [ "$free_kb" -lt 30720 ]; then
		c_state="warn"
	fi
	if [ "${SS_TRAFFIC_STATS_ACTIVE:-0}" = "1" ]; then
		tx_init="0"
		rx_init="0"
	fi
	now=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
	dbus set "ss_runtime_core_snapshot=v=1 gen=$gen core=$SS_CORE_LABEL ver=$SS_CORE_VER state=$c_state alive=1 tcp3333=1 socks=$socks_ok rss_kb=$rss_kb free_kb=$free_kb limit_mb=$SS_CORE_LIMIT_MB up_s=0 log_err=$log_err tcp_pkts=0 tx_b=$tx_init rx_b=$rx_init time=$now" >/dev/null 2>&1
}

start_xray() {
	# xray start
	cd /koolshare/bin
	local xrayPID dns_mode="" memlimit
	memlimit=$(ss_xray_memlimit)
	rm -f /tmp/v2ray_log.log >/dev/null 2>&1
	if [ "$ss_foreign_dns" = "7" ]; then
		dns_mode=dns
		GOMEMLIMIT="$memlimit" GOGC=50 ss_start_optional_socks xray "$V2RAY_CONFIG_FILE" && return 0
	fi
	GOMEMLIMIT="$memlimit" GOGC=50 xray run -config="$V2RAY_CONFIG_FILE" 8>&- >/dev/null 2>&1 &
	xrayPID=$!
	if ! xray_wait_ready "$xrayPID" "$dns_mode"; then
		echo_date "xray 未能建立本次启动所需的TCP/UDP监听！"
		[ -s /tmp/v2ray_log.log ] && { echo_date "Xray 错误日志尾部："; tail -n 5 /tmp/v2ray_log.log; }
		close_in_five
	fi
	echo_date "xray启动成功，pid：$xrayPID（GOMEMLIMIT=$memlimit, GOGC=50）"
}

start_trojan() {
	# trojan start
	cd /koolshare/bin
	local memlimit
	memlimit=$(ss_xray_memlimit)
	rm -f /tmp/v2ray_log.log >/dev/null 2>&1
	GOMEMLIMIT="$memlimit" GOGC=50 xray run -config=/koolshare/ss/v2ray.json 8>&- >/dev/null 2>&1 &
	local trojanPID=$!
	if ! xray_wait_ready "$trojanPID"; then
		echo_date "Trojan未能建立本次启动所需的TCP/UDP监听！"
		[ -s /tmp/v2ray_log.log ] && { echo_date "Xray 错误日志尾部："; tail -n 5 /tmp/v2ray_log.log; }
		close_in_five
	fi
	echo_date "trojan启动成功，pid：$trojanPID（GOMEMLIMIT=$memlimit, GOGC=50）"
}

start_trojango() {
	# trojan-go start by xray core
	cd /koolshare/bin
	local memlimit
	memlimit=$(ss_xray_memlimit)
	rm -f /tmp/v2ray_log.log >/dev/null 2>&1
	GOMEMLIMIT="$memlimit" GOGC=50 xray run -config=$V2RAY_CONFIG_FILE 8>&- >/dev/null 2>&1 &
	local trojangoPID=$!
	if ! xray_wait_ready "$trojangoPID"; then
		echo_date "Trojan-Go Xray未能建立本次启动所需的TCP/UDP监听！"
		[ -s /tmp/v2ray_log.log ] && { echo_date "Xray 错误日志尾部："; tail -n 5 /tmp/v2ray_log.log; }
		close_in_five
	fi
	echo_date "Trojan-Go Xray启动成功，pid：$trojangoPID（GOMEMLIMIT=$memlimit, GOGC=50）"
}


start_naiveproxy() {
	# naiveproxy start
	cd /koolshare/bin
	if ss_start_optional_socks naive "$NAIVE_CONFIG_FILE"; then return 0; fi
	naive $NAIVE_CONFIG_FILE 8>&- >/dev/null 2>&1 &
	local naivePID=$!
	if ! ss_wait_core_ready "$naivePID" 3333 ""; then
		echo_date "NaiveProxy未能建立本次启动所需的TCP监听！"
		close_in_five
	fi
	echo_date NaiveProxy启动成功，pid：$naivePID
}

# 拉起 hysteria 并确认本进程的重定向/SOCKS监听；失败返回1，由调用方清理。
hy2_spawn() {
	export QUIC_GO_DISABLE_ECN=true
	cd /koolshare/bin
	hysteria -c $HY2_CONFIG_FILE -l error --disable-update-check 8>&- >/dev/null 2>&1 &
	local hy2PID=$!
	ss_wait_core_ready "$hy2PID" "3333 23456" "" || return 1
	echo_date Hysteria2启动成功，pid：$hy2PID
	return 0
}

start_hy2() {
	if [ -z "$ss_basic_trojan_sni" ]; then
		echo_date "Hysteria2 需要填写 SNI，不能为空。"
		close_in_five
	fi
	if ! hy2_validate_final_json "$HY2_CONFIG_FILE"; then
		echo_date "Hysteria2 最终配置校验失败，已阻止启动。"
		close_in_five
	fi
	hy2_spawn && return 0
	echo_date "Hysteria2进程启动失败！"
	close_in_five
}

start_anytls(){
	cd /koolshare/bin
	if [ -z "$ss_basic_trojan_sni" ]; then
		echo_date "AnyTLS 需要填写 SNI，不能为空。"
		close_in_five
	fi
	set -- -socks 127.0.0.1:23456 -nat 0.0.0.0:3333 -s "${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}:$ss_basic_port" -p "$ss_basic_password"
	[ -n "$ss_basic_trojan_sni" ] && set -- "$@" -sni "$ss_basic_trojan_sni"
	[ "$ss_basic_allowinsecure" = "1" ] && set -- "$@" -insecure
	anytls "$@" 8>&- >> /tmp/anytls.log 2>&1 &
	local anytlsPID=$!
	if ! ss_wait_core_ready "$anytlsPID" "3333 23456" ""; then
		echo_date "AnyTLS未能建立本次启动所需的TCP监听，请查看/tmp/anytls.log。"
		close_in_five
	fi
	echo_date AnyTLS启动成功，pid：$anytlsPID
}

start_ss2022() {
	# Shadowsocks 2022  start
	cd /koolshare/bin
	local memlimit
	memlimit=$(ss_xray_memlimit)
	rm -f /tmp/v2ray_log.log >/dev/null 2>&1
	GOMEMLIMIT="$memlimit" GOGC=50 xray run -config=/koolshare/ss/v2ray.json 8>&- >/dev/null 2>&1 &
	local ss2022PID=$!
	if ! xray_wait_ready "$ss2022PID"; then
		echo_date "Shadowsocks 2022未能建立本次启动所需的TCP/UDP监听！"
		[ -s /tmp/v2ray_log.log ] && { echo_date "Xray 错误日志尾部："; tail -n 5 /tmp/v2ray_log.log; }
		close_in_five
	fi
	echo_date "Shadowsocks 2022 启动成功，pid：$ss2022PID（GOMEMLIMIT=$memlimit, GOGC=50）"
}

write_cron_job(){
	cru d ssupdate >/dev/null 2>&1
	if [ "1" == "$ss_basic_rule_update" ]; then
		echo_date 添加shadowsocks规则定时更新任务，每天"$ss_basic_rule_update_time"自动检测更新规则.
		cru a ssupdate "15 $ss_basic_rule_update_time * * * /bin/sh /koolshare/scripts/ss_rule_update.sh"
	else
		echo_date shadowsocks规则定时更新任务未启用！
	fi
	# UDP代理状态探测：主界面状态栏第4行的数据源。apply 收尾已经跑过一次，这里加个低频
	# 定时刷新，让"链路就绪→已有流量"以及运行中出现的异常（别的组件抢了fwmark/table310、
	# 代理核心崩了不再监听UDP/3333）能在界面上体现出来，而不是一直停在启动瞬间的快照。
	cru d ssudpstat >/dev/null 2>&1
	cru a ssudpstat "*/5 * * * * /bin/sh /koolshare/ss/cru/udp.sh"
	cru d ss_exit_ip >/dev/null 2>&1
	cru a ss_exit_ip "1-56/5 * * * * /bin/sh /koolshare/scripts/ss_exit_ip.sh"
	cru d ss_quic_probe >/dev/null 2>&1
	if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
		cru a ss_quic_probe "2-57/5 * * * * /bin/sh /koolshare/scripts/ss_quic_probe.sh"
	fi
}

kill_cron_job(){
	cru d ss_exit_ip >/dev/null 2>&1
	cru d ss_quic_probe >/dev/null 2>&1
	if [ -n "`cru l|grep ssupdate`" ];then
		echo_date 删除shadowsocks规则定时更新任务...
		cru d ssupdate >/dev/null 2>&1
	fi
	if [ -n "`cru l|grep ssudpstat`" ];then
		echo_date 删除UDP代理状态探测任务...
		cru d ssudpstat >/dev/null 2>&1
	fi
}
#--------------------------------------nat part begin------------------------------------------------
load_tproxy(){
	MODULES="nf_tproxy_core xt_TPROXY xt_socket xt_comment"
	OS=$(uname -r)
	echo_date 加载TPROXY模块，用于udp转发...
	# best-effort加载：内核内建(built-in)模块不出现在lsmod属正常，不据此判失败。
	# (修复原版计数bug：j未定义、-ne 3却有4个模块、内建模块被误判缺失而close_in_five硬中止启动)
	for MODULE in $MODULES; do
		if ! lsmod | grep -q "$MODULE"; then
			insmod /lib/modules/${OS}/kernel/net/netfilter/${MODULE}.ko >/dev/null 2>&1
		fi
	done
	# 权威探测：用未挂接的临时链实测内核/xtables是否真正接受TPROXY target。
	# 比"数lsmod"可靠——内建模块、老内核命名差异都不会误判；探测后立即删除，不承载业务流量。
	iptables -t mangle -F SS_TPROXY_TEST >/dev/null 2>&1
	iptables -t mangle -X SS_TPROXY_TEST >/dev/null 2>&1
	iptables -t mangle -N SS_TPROXY_TEST >/dev/null 2>&1
	if iptables -t mangle -A SS_TPROXY_TEST -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x07 >/dev/null 2>&1; then
		iptables -t mangle -F SS_TPROXY_TEST >/dev/null 2>&1
		iptables -t mangle -X SS_TPROXY_TEST >/dev/null 2>&1
		return 0
	fi
	iptables -t mangle -F SS_TPROXY_TEST >/dev/null 2>&1
	iptables -t mangle -X SS_TPROXY_TEST >/dev/null 2>&1
	echo_date "内核不接受TPROXY target(缺xt_TPROXY或老内核不支持)，UDP透明代理不可用，降级为TCP-only。"
	return 1
}


# 精确匹配插件的策略规则，不把任意 lookup 310 都当成本插件所有。
udp_route_rule(){
	ip rule show 2>/dev/null | awk -v operation=owned -f /koolshare/scripts/ss_udp_policy.awk
}

delete_udp_route_rules(){
	# 完整签名兼容旧版自动分配的优先级。逐条指定 pref 删除；同 pref 有
	# 外部规则时不猜测内核的删除匹配顺序，保留整组并让启动检测降级。
	local preserve="$1" rules owned pref group n=0
	rules=$(ip rule show 2>/dev/null) || return 1
	owned=$(printf '%s\n' "$rules" | awk -v operation=owned -f /koolshare/scripts/ss_udp_policy.awk) || return 1
	for pref in $(printf '%s\n' "$owned" | cut -d : -f 1); do
		[ -n "$pref" ] || continue
		[ "$pref" = "$preserve" ] && continue
		[ "$n" -lt 32 ] || return 1
		group=$(printf '%s\n' "$rules" | awk -v p="$pref" '$1+0==p')
		if [ "$group" != "$(printf '%s\n' "$group" | awk -v operation=owned -f /koolshare/scripts/ss_udp_policy.awk)" ]; then
			return 1
		fi
		ip rule del priority "$pref" fwmark 0x07 table 310 >/dev/null 2>&1 || return 1
		n=$((n + 1))
	done
	return 0
}

clear_udp_route(){
	local rules routes route_rc=0 del_rc=0
	rm -f "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}" "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}.txn"
	rm -f "${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
	delete_udp_route_rules || del_rc=1
	# 任意策略仍引用 table310 或策略读取失败时保留本地路由，包括不能安全删除的同 pref 组。
	if rules=$(ip rule show 2>/dev/null); then
		if ! printf '%s\n' "$rules" | grep -qE 'lookup 310( |$)'; then
			routes=$(ip route show table 310 2>&1) || route_rc=$?
			if [ "$route_rc" = 0 ]; then
				if printf '%s\n' "$routes" | grep -qE '^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$'; then
					ip route del local 0.0.0.0/0 dev lo table 310 >/dev/null 2>&1 || del_rc=1
				fi
			else
				case "$routes" in
					*"FIB table does not exist"*) ;;
					*) del_rc=1 ;;
				esac
			fi
		fi
	else
		del_rc=1
	fi
	return "$del_rc"
}

udp_conflicting_rules(){
	# pref 100 仅作用于本插件完整 mark=7。local 表保留优先；更早的源地址、
	# 接口及通用策略同样可能抢走 TPROXY 包，不删除第三方策略来强行接管。
	awk -v priority=100 -f /koolshare/scripts/ss_udp_policy.awk
}

setup_udp_route(){
	local rules routes foreign route_rc=0 added_route=0 added_rule=0
	rm -f "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}" "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}.txn"
	rules=$(ip rule show 2>/dev/null) || {
		echo_date "读取系统策略路由（ip rule show）失败，UDP透明代理降级。"
		SS_UDP_DEGRADE="route"
		return 1
	}
	foreign=$(printf '%s\n' "$rules" | udp_conflicting_rules) || { SS_UDP_DEGRADE="route"; return 1; }
	if [ -n "$foreign" ]; then
		echo_date "UDP策略优先级、fwmark 0x07 或 table310 与其它策略规则冲突，保留外部规则并降级。"
		SS_UDP_DEGRADE="fwmark"
		return 1
	fi
	routes=$(ip route show table 310 2>&1) || route_rc=$?
	if [ "$route_rc" != 0 ]; then
		case "$routes" in
			*"FIB table does not exist"*) routes="" ;;
			*)
				echo_date "读取 table310 路由失败，UDP透明代理降级。"
				SS_UDP_DEGRADE="route"
				return 1 ;;
		esac
	fi
	if [ -n "$(printf '%s\n' "$routes" | grep -vE '^$|^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$')" ]; then
		echo_date "table310 中有其它路由，UDP降级以免覆盖现有路由。"
		SS_UDP_DEGRADE="table310"
		return 1
	fi
	# 先本地路由后策略规则；任何一步失败都不能继续挂接 TPROXY。
	if ! printf '%s\n' "$routes" | grep -qE '^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$'; then
		if ! ip route add local 0.0.0.0/0 dev lo table 310; then
			SS_UDP_DEGRADE="route"
			return 1
		fi
		added_route=1
	fi
	# 先建立明确优先级的新规则，再精确移除旧自动优先级规则。
	if ! printf '%s\n' "$rules" | awk -v operation=owned -f /koolshare/scripts/ss_udp_policy.awk | grep -q '^100:'; then
		if ! ip rule add priority 100 fwmark 0x07 table 310; then
			[ "$added_route" = "1" ] && ip route del local 0.0.0.0/0 dev lo table 310 >/dev/null 2>&1
			SS_UDP_DEGRADE="route"
			return 1
		fi
		added_rule=1
	fi
	if ! delete_udp_route_rules 100; then
		SS_UDP_DEGRADE="fwmark"
		clear_udp_route
		return 1
	fi
	# 最终回读核验：确认策略规则、无冲突状态及 table310 本地路由实际落地后才放行 TPROXY。
	if ! rules=$(ip rule show 2>/dev/null) || ! foreign=$(printf '%s\n' "$rules" | udp_conflicting_rules); then
		echo_date "UDP策略规则最终回读失败，已回滚并降级。"
		SS_UDP_DEGRADE="route"
		clear_udp_route || {
			[ "$added_rule" = "1" ] && ip rule del priority 100 fwmark 0x07 table 310 >/dev/null 2>&1
			[ "$added_route" = "1" ] && ip route del local 0.0.0.0/0 dev lo table 310 >/dev/null 2>&1
		}
		return 1
	fi
	if [ -n "$foreign" ]; then
		echo_date "UDP策略规则最终回读发现冲突，已回滚并降级。"
		SS_UDP_DEGRADE="fwmark"
		clear_udp_route
		return 1
	fi
	if ! printf '%s\n' "$rules" | awk -v operation=owned -f /koolshare/scripts/ss_udp_policy.awk | grep -q '^100:'; then
		echo_date "UDP策略规则最终回读未确认优先级100条目，已回滚并降级。"
		SS_UDP_DEGRADE="route"
		clear_udp_route
		return 1
	fi
	if ! routes=$(ip route show table 310 2>/dev/null) ||
		! printf '%s\n' "$routes" | grep -qE '^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$' ||
		[ -n "$(printf '%s\n' "$routes" | grep -vE '^$|^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$')" ]; then
		echo_date "table310 路由最终回读校验失败，已回滚并降级。"
		SS_UDP_DEGRADE="table310"
		clear_udp_route || {
			[ "$added_rule" = "1" ] && ip rule del priority 100 fwmark 0x07 table 310 >/dev/null 2>&1
			[ "$added_route" = "1" ] && ip route del local 0.0.0.0/0 dev lo table 310 >/dev/null 2>&1
		}
		return 1
	fi
	return 0
}

save_udp_rules(){
	local file="${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}" rules selected
	# 从实际 -S 输出建立基线，避免 --dport/--dports、掩码等内核规范化差异。
	# 只保存已连接的主链、ACL及模式链；未使用模式链不参与就绪判断。
	rm -f "$file" "${file}.txn"
	rules=$(iptables -t mangle -S 2>/dev/null) || return 1
	selected=$(printf '%s\n' "$rules" | awk -f /koolshare/scripts/ss_udp_rules.awk) || return 1
	(umask 077; printf '%s\n' "$selected" > "$file.$$") && mv -f "$file.$$" "$file" && return 0
	rm -f "$file.$$" "$file"
	return 1
}

udp_iptables(){
	iptables "$@" && return 0
	UDP_RULE_FAILED=1
	return 1
}

clear_udp_rules(){
	local entry chain
	rm -f "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}" "${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}.txn"
	# 只拆除跳到插件主链的 hook，保留其它 mangle 规则。
	for entry in $(iptables -t mangle -nL PREROUTING --line-numbers 2>/dev/null | awk '$2=="SHADOWSOCKS" {print $1}' | sort -rn); do
		iptables -t mangle -D PREROUTING "$entry" >/dev/null 2>&1
	done
	iptables -t mangle -F SHADOWSOCKS >/dev/null 2>&1
	iptables -t mangle -X SHADOWSOCKS >/dev/null 2>&1
	for chain in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
		iptables -t mangle -F "$chain" >/dev/null 2>&1
		iptables -t mangle -X "$chain" >/dev/null 2>&1
	done
}

flush_nat(){
	local flush_failed=0 nat_pre_failed=0 mangle_pre_failed=0 dns_pre_failed=0
	local nat_pre="" nat_indexs="" nat_index="" mangle_pre="" mangle_indexs="" mangle_index=""
	local dns_pre="" chromecast_nu="" chromecast_index="" VLAN_INDEXS="" VLAN_INDEX="" MCHAIN=""
	local table_dump=""
	echo_date 清除iptables规则和ipset...
	# flush rules and set if any
	if nat_pre=$(iptables -nvL PREROUTING -t nat 2>/dev/null); then
		nat_indexs=$(printf '%s\n' "$nat_pre" | sed 1,2d | sed -n '/SHADOWSOCKS/=' | sort -rn)
		for nat_index in $nat_indexs
		do
			iptables -t nat -D PREROUTING "$nat_index" >/dev/null 2>&1 || { nat_pre_failed=1; flush_failed=1; }
		done
	else
		nat_pre_failed=1
		flush_failed=1
	fi
	if [ "$nat_pre_failed" = 0 ]; then
		iptables -t nat -F SHADOWSOCKS > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_EXT > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_GFW > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS_GFW > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_CHN > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS_CHN > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_GAM > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS_GAM > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_GLO > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS_GLO > /dev/null 2>&1
		iptables -t nat -F SHADOWSOCKS_HOM > /dev/null 2>&1 && iptables -t nat -X SHADOWSOCKS_HOM > /dev/null 2>&1
	fi

	if mangle_pre=$(iptables -nvL PREROUTING -t mangle 2>/dev/null); then
		mangle_indexs=$(printf '%s\n' "$mangle_pre" | sed 1,2d | sed -n '/SHADOWSOCKS/=' | sort -rn)
		for mangle_index in $mangle_indexs
		do
			iptables -t mangle -D PREROUTING "$mangle_index" >/dev/null 2>&1 || { mangle_pre_failed=1; flush_failed=1; }
		done
	else
		mangle_pre_failed=1
		flush_failed=1
	fi
	if [ "$mangle_pre_failed" = 0 ]; then
		iptables -t mangle -F SHADOWSOCKS >/dev/null 2>&1 && iptables -t mangle -X SHADOWSOCKS >/dev/null 2>&1
		iptables -t mangle -F SS_TPROXY_TEST >/dev/null 2>&1 && iptables -t mangle -X SS_TPROXY_TEST >/dev/null 2>&1
		# SHADOWSOCKS_QUIC：本版本已不再创建（"仅QUIC"改成用 --dport 443 直接 hook 进 SHADOWSOCKS，
		# 不再单独建链）。这里【只保留清理】，用于把早期版本残留在路由器上的旧链收干净，
		# 不要因为"代码里没人建它"就删掉这行，否则升级上来的用户会留一条孤链。
		iptables -t mangle -F SHADOWSOCKS_QUIC >/dev/null 2>&1 && iptables -t mangle -X SHADOWSOCKS_QUIC >/dev/null 2>&1
		# 清理全部 mangle 模式 action 链（apply_nat_rules 现在预建全部 5 个）
		for MCHAIN in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
			iptables -t mangle -F "$MCHAIN" >/dev/null 2>&1 && iptables -t mangle -X "$MCHAIN" >/dev/null 2>&1
		done
	fi
	# 精确删除本插件的 nat/OUTPUT 规则，不再整表 flush OUTPUT（避免误删其他插件/用户的 OUTPUT 规则）
	iptables -t nat -D OUTPUT -p tcp -m set --match-set router dst -j REDIRECT --to-ports 3333 >/dev/null 2>&1
	iptables -t nat -D OUTPUT -p tcp -m mark --mark "$ip_prefix_hex" -j SHADOWSOCKS_EXT >/dev/null 2>&1
	while iptables -t nat -D OUTPUT -p tcp -j SHADOWSOCKS_OUT >/dev/null 2>&1; do :; done
	iptables -t nat -F SHADOWSOCKS_OUT >/dev/null 2>&1
	iptables -t nat -X SHADOWSOCKS_OUT >/dev/null 2>&1
	iptables -t nat -F SHADOWSOCKS_EXT > /dev/null 2>&1
	iptables -t nat -X SHADOWSOCKS_EXT > /dev/null 2>&1
	# 清理DNS劫持规则和链
	if dns_pre=$(iptables -t nat -L PREROUTING -v -n --line-numbers 2>/dev/null); then
		chromecast_nu=$(printf '%s\n' "$dns_pre" | grep "SHADOWSOCKS_DNS_" | awk '{print $1}' | sort -rn)
		if [ -n "$chromecast_nu" ]; then
			for chromecast_index in $chromecast_nu
			do
				iptables -t nat -D PREROUTING "$chromecast_index" >/dev/null 2>&1 || { dns_pre_failed=1; flush_failed=1; }
			done
		fi
	else
		dns_pre_failed=1
		flush_failed=1
	fi
	if [ "$dns_pre_failed" = 0 ]; then
		VLAN_INDEXS=$(ifconfig 2>/dev/null | grep -E "^br" | awk '{print $1}' | sed 's/^br//g')
		for VLAN_INDEX in $VLAN_INDEXS
		do
			iptables -t nat -F "SHADOWSOCKS_DNS_${VLAN_INDEX}" >/dev/null 2>&1 && iptables -t nat -X "SHADOWSOCKS_DNS_${VLAN_INDEX}" >/dev/null 2>&1
		done
		if table_dump=$(iptables -t nat -S 2>/dev/null); then
			for VLAN_INDEX in $(printf '%s\n' "$table_dump" | awk '$1=="-N" && $2 ~ /^SHADOWSOCKS_DNS_[0-9]+$/ {print $2}'); do
				iptables -t nat -F "$VLAN_INDEX" >/dev/null 2>&1 && iptables -t nat -X "$VLAN_INDEX" >/dev/null 2>&1
			done
		fi
	fi

	iptables -t mangle -D QOSO0 -m mark --mark "$ip_prefix_hex" -j RETURN >/dev/null 2>&1
	clear_traffic_stats
	# 清理 filter/FORWARD 的兜底 guard 及其 ACL 模式链（IPv4）。
	clear_forward_guard
	clear_quic_guard
	# Failed guard repairs can leave a complete alternate guard attached. Remove
	# it before flushing its live sets; apply's frozen HOLD owns protection now.
	ss_guard_clear_namespace SS_QR || flush_failed=1
	# 升级清理：只拆除旧“全部”档中可证明归属插件的 DNSF、DoT/DoH bypass 与 ss_doh。
	# 无所有权标记的 PREROUTING DNAT 不能与用户规则可靠区分，由函数内的边界说明处理。
	clean_legacy_dns_force
	if type ip6tables >/dev/null 2>&1; then
		while ip6tables -t filter -D FORWARD -j SHADOWSOCKS_IPV6 >/dev/null 2>&1; do :; done
		ip6tables -t filter -F SHADOWSOCKS_IPV6 >/dev/null 2>&1
		ip6tables -t filter -X SHADOWSOCKS_IPV6 >/dev/null 2>&1
	fi
	# 最终回读核验：区分“本来不存在”与“存在但删除失败”，捕获任意残留插件入口或链。
	if ! table_dump=$(iptables -t nat -S 2>/dev/null) ||
		printf '%s\n' "$table_dump" | awk '
			$1=="-N" && ($2=="SHADOWSOCKS" || $2 ~ /^SHADOWSOCKS_(EXT|OUT|GFW|CHN|GAM|GLO|HOM)$/ || $2 ~ /^SHADOWSOCKS_DNS_[0-9]+$/) {bad=1}
			$1=="-A" && ($2=="PREROUTING" || $2=="OUTPUT") && ($NF=="SHADOWSOCKS" || $NF=="SHADOWSOCKS_EXT" || $NF=="SHADOWSOCKS_OUT" || $NF ~ /^SHADOWSOCKS_DNS_[0-9]+$/ || ($2=="OUTPUT" && $0 ~ /--match-set router dst/ && $0 ~ /-j REDIRECT/)) {bad=1}
			END {exit !bad}'; then
		flush_failed=1
	fi
	if ! table_dump=$(iptables -t mangle -S 2>/dev/null) ||
		printf '%s\n' "$table_dump" | awk '
			$1=="-N" && ($2=="SHADOWSOCKS" || $2=="SS_TPROXY_TEST" || $2=="SHADOWSOCKS_QUIC" || $2 ~ /^SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM)$/) {bad=1}
			$1=="-A" && $2=="PREROUTING" && $NF=="SHADOWSOCKS" {bad=1}
			END {exit !bad}'; then
		flush_failed=1
	fi
	if ! table_dump=$(iptables -t filter -S 2>/dev/null) ||
		printf '%s\n' "$table_dump" | awk '
			$1=="-N" && ($2=="SHADOWSOCKS_FWD" || $2 ~ /^SHADOWSOCKS_FWD_(GFW|CHN|GAM|GLO|HOM)$/ || $2=="SHADOWSOCKS_QUIC_GUARD" || $2 ~ /^SHADOWSOCKS_QGUARD_(GFW|CHN|GAM|GLO|HOM)$/ || $2 ~ /^SS_QR_/) {bad=1}
			$1=="-A" && $2=="FORWARD" && ($NF=="SHADOWSOCKS_FWD" || $NF=="SHADOWSOCKS_QUIC_GUARD" || $NF ~ /^SS_QR_/) {bad=1}
			END {exit !bad}'; then
		flush_failed=1
	fi
	# 仅在防火墙规则确认无残留时清理 ipset，避免破坏仍在被引用的集合。
	if [ "$flush_failed" = 0 ]; then
		if [ "${1:-}" != "keep_chnroute" ]; then
			ipset -F chnroute >/dev/null 2>&1 && ipset -X chnroute >/dev/null 2>&1
			rm -f "${SS_CHNROUTE_MD5_FILE:-/tmp/ss_chnroute.md5}" >/dev/null 2>&1
		fi
		ipset -F white_list >/dev/null 2>&1 && ipset -X white_list >/dev/null 2>&1
		ipset -F black_list >/dev/null 2>&1 && ipset -X black_list >/dev/null 2>&1
		ipset -F gfwlist >/dev/null 2>&1 && ipset -X gfwlist >/dev/null 2>&1
		ipset -F router >/dev/null 2>&1 && ipset -X router >/dev/null 2>&1
	fi
	if [ "$mangle_pre_failed" = 0 ]; then
		clear_udp_route || flush_failed=1
	fi
	[ "$flush_failed" = 0 ]
}

# 大陆白名单规则基于 IPv4 chnroute。启用 IPv6 时，客户端会绕过全部
# IPv4 iptables 规则，因此在该模式下拒绝把 IPv6 转发到外网，让客户端
# 立即回退到可被透明代理接管的 IPv4；同时保留 LAN 网段之间的 IPv6 互访。
apply_ipv6_leak_guard(){
	[ "$ss_basic_mode" == "2" ] || return 0
	[ "$(nvram get ipv6_service)" != "disabled" ] || return 0
	type ip6tables >/dev/null 2>&1 || return 0

	ip6tables -t filter -N SHADOWSOCKS_IPV6 >/dev/null 2>&1
	ip6tables -t filter -F SHADOWSOCKS_IPV6 >/dev/null 2>&1
	if [ -n "$SSH_BYPASS_PORT" ]; then
		if ! ip6tables -t filter -A SHADOWSOCKS_IPV6 -p tcp --dport "$SSH_BYPASS_PORT" -j RETURN; then
			echo_date "IPv6 SSH豁免写入失败，跳过IPv6 guard以免阻断已要求直连的SSH。"
			ip6tables -t filter -X SHADOWSOCKS_IPV6 >/dev/null 2>&1
			return 0
		fi
	fi
	# 出接口是 LAN 桥的 IPv6（内网互访）放行，只拦经路由器转发到外部的 IPv6
	ip6tables -t filter -A SHADOWSOCKS_IPV6 -o br+ -j RETURN >/dev/null 2>&1
	ip6tables -t filter -A SHADOWSOCKS_IPV6 -j REJECT --reject-with icmp6-adm-prohibited >/dev/null 2>&1 || \
		ip6tables -t filter -A SHADOWSOCKS_IPV6 -j DROP >/dev/null 2>&1
	ip6tables -t filter -I FORWARD 1 -j SHADOWSOCKS_IPV6 >/dev/null 2>&1
	echo_date "大陆白名单模式：已启用IPv6外网限制（保留内网及已配置的SSH直连端口）。"
}

# 校验并规范化Game端口表达式("27015,7777-7778")为iptables multiport格式("27015,7777:7778")。
# 合法：逗号分隔，每段为单端口或"低-高"端口段，端口1-65535，段内低≤高，multiport总槽位≤15(端口段占2)。
# 非法或为空时无输出且返回1——调用方必须以输出非空为下发规则的前提，语法检查不通过绝不加规则。
#
# 【禁止前导零】首位必须是1-9。原因是 libxtables 的 xtables_strtoul() 用 strtoul(s,&end,0)
# 解析端口，base 0 会按 C 字面量规则识别前缀：
#   "07777" -> 按八进制解析 = 4095，用户以为代理了 7777，实际代理了 4095（静默错端口）；
#   "08"    -> strtoul 在 '8' 处停下，end 非空 -> iptables 直接报 invalid port，规则加不上。
# 光靠 test -ge/-le 拦不住（shell 按十进制读，07777 会被判定为合法的 7777），必须在形状层就禁掉。
validate_game_ports(){
	local input=$(echo "$1" | sed 's/[[:space:]]//g')
	[ -z "$input" ] && return 1
	# 整体形状预检：只允许数字/短横线/逗号的合法组合，且每段首位为1-9（杜绝前导零与八进制歧义）
	echo "$input" | grep -qE '^[1-9][0-9]{0,4}(-[1-9][0-9]{0,4})?(,[1-9][0-9]{0,4}(-[1-9][0-9]{0,4})?)*$' || return 1
	local out="" seg lo hi slots=0
	local OLD_IFS="$IFS"
	IFS=','
	for seg in $input; do
		case "$seg" in
			*-*)
				lo=${seg%-*}
				hi=${seg#*-}
				[ "$lo" -ge 1 ] && [ "$lo" -le 65535 ] && [ "$hi" -ge 1 ] && [ "$hi" -le 65535 ] && [ "$lo" -le "$hi" ] || { IFS="$OLD_IFS"; return 1; }
				out="${out},${lo}:${hi}"
				slots=$((slots + 2))
				;;
			*)
				[ "$seg" -ge 1 ] && [ "$seg" -le 65535 ] || { IFS="$OLD_IFS"; return 1; }
				out="${out},${seg}"
				slots=$((slots + 1))
				;;
		esac
		[ "$slots" -gt 15 ] && { IFS="$OLD_IFS"; return 1; }
	done
	IFS="$OLD_IFS"
	echo "${out#,}"
}

# 统计 Game 端口表达式实际覆盖多少个端口。
# 存在的理由：槽位限制拦不住"宽端口段"—— 例如 1024-65535 只占 2 个槽位、
# 每段端口值也都合法，校验会原样放过，但它的实际效果已经等同于「全量UDP」，
# 而用户以为自己选的是低负载的「仅代理QUIC+Game」。这类写法不该直接拒绝
# （确实有游戏用很宽的段），但必须把负载真相说出来。
count_game_ports(){
	local seg lo hi n=0
	local OLD_IFS="$IFS"
	IFS=','
	for seg in $1; do
		case "$seg" in
			*:*) lo=${seg%:*}; hi=${seg#*:}; n=$((n + hi - lo + 1)) ;;
			*)   n=$((n + 1)) ;;
		esac
	done
	IFS="$OLD_IFS"
	echo "$n"
}

# guard 的父链和模式链均为本插件专用；先断开入口、解除引用，再删子链。
clear_forward_guard(){
	while iptables -t filter -D FORWARD -i br+ -j SHADOWSOCKS_FWD >/dev/null 2>&1; do :; done
	iptables -t filter -F SHADOWSOCKS_FWD >/dev/null 2>&1
	iptables -t filter -X SHADOWSOCKS_FWD >/dev/null 2>&1
	local chain
	for chain in SHADOWSOCKS_FWD_GFW SHADOWSOCKS_FWD_CHN SHADOWSOCKS_FWD_GAM SHADOWSOCKS_FWD_GLO SHADOWSOCKS_FWD_HOM; do
		iptables -t filter -F "$chain" >/dev/null 2>&1
		iptables -t filter -X "$chain" >/dev/null 2>&1
	done
	FORWARD_GUARD_ACTIVE=0
}

forward_guard_rule(){
	iptables -t filter "$@" >/dev/null 2>&1 || { FORWARD_GUARD_FAILED=1; return 1; }
}

# 老内核可能没有 REJECT 模块；只有 REJECT 和 DROP 都失败才放弃整套 guard。
forward_guard_reject(){
	local kind="$1"
	shift
	iptables -t filter "$@" -j REJECT --reject-with "$kind" >/dev/null 2>&1 || forward_guard_rule "$@" -j DROP
}

# 与 NAT 的 ACL 一样：端口未命中继续下一条；命中代理模式后 goto，
# 子链 RETURN 时直接结束本插件匹配，不能再落到默认模式扩大代理范围。
forward_guard_dispatch(){
	local source="$1" mode="$2" ports="$3" target proto
	[ "$ports" == "all" ] && ports=""
	target=$(get_action_chain "$mode")
	[ -n "$target" ] || { FORWARD_GUARD_FAILED=1; return 1; }
	[ "$target" == "RETURN" ] || target="SHADOWSOCKS_FWD_${target#SHADOWSOCKS_}"
	for proto in tcp udp; do
		forward_guard_rule -A SHADOWSOCKS_FWD $(factor "$source" "-s") -p "$proto" $(factor "$ports" "-m multiport --dport") -$(get_jump_mode "$mode") "$target"
	done
}

# 只在主模式为大陆白名单时启用 IPv4 FORWARD 兜底。
# 每个 ACL 的代理目标与 NAT 一致：白名单优先、黑名单其次，再按模式分流。
# 仅拒绝应代理却漏过本地接管的 TCP 与 QUIC；黑名单 UDP 全端口拒绝。
# DNS、SSH 绕过和 ACL 明确直连保留；其它 UDP 没有 TCP 回退路径，保持直连。
apply_forward_guard(){
	FORWARD_GUARD_ACTIVE=0
	[ "$ss_basic_mode" == "2" ] || return 0
	# 空 chnroute 会误判大陆目标，不能开启兜底。
	if ! ipset list chnroute 2>/dev/null | grep -qE '^[0-9]'; then
		echo_date "警告：chnroute集未就绪，跳过filter层兜底guard。"
		return 0
	fi
	local acl_list acl_i acl_m acl_ip acl_port def_mode def_port chain
	clear_forward_guard
	FORWARD_GUARD_FAILED=0
	forward_guard_rule -N SHADOWSOCKS_FWD
	if [ -n "$SSH_BYPASS_PORT" ]; then
		forward_guard_rule -A SHADOWSOCKS_FWD -p tcp --dport "$SSH_BYPASS_PORT" -j RETURN
	fi
	# ESTABLISHED 仅为性能优化，两种 match 都不可用时继续检查完整规则。
	iptables -t filter -A SHADOWSOCKS_FWD -m conntrack --ctstate ESTABLISHED -j RETURN >/dev/null 2>&1 || \
		iptables -t filter -A SHADOWSOCKS_FWD -m state --state ESTABLISHED -j RETURN >/dev/null 2>&1 || :
	forward_guard_rule -A SHADOWSOCKS_FWD -p udp --dport 53 -j RETURN
	forward_guard_rule -A SHADOWSOCKS_FWD -p tcp --dport 53 -j RETURN
	forward_guard_rule -A SHADOWSOCKS_FWD -m set --match-set white_list dst -j RETURN

	for chain in SHADOWSOCKS_FWD_GFW SHADOWSOCKS_FWD_CHN SHADOWSOCKS_FWD_GAM SHADOWSOCKS_FWD_GLO SHADOWSOCKS_FWD_HOM; do
		forward_guard_rule -N "$chain"
		forward_guard_reject tcp-reset -A "$chain" -m set --match-set black_list dst -p tcp
		forward_guard_reject icmp-port-unreachable -A "$chain" -m set --match-set black_list dst -p udp
		case "$chain" in
			SHADOWSOCKS_FWD_GFW) forward_guard_rule -A "$chain" -m set ! --match-set gfwlist dst -j RETURN ;;
			SHADOWSOCKS_FWD_CHN|SHADOWSOCKS_FWD_GAM) forward_guard_rule -A "$chain" -m set --match-set chnroute dst -j RETURN ;;
			SHADOWSOCKS_FWD_HOM) forward_guard_rule -A "$chain" -m set ! --match-set chnroute dst -j RETURN ;;
		esac
		forward_guard_reject tcp-reset -A "$chain" -p tcp
		forward_guard_reject icmp-port-unreachable -A "$chain" -p udp --dport 443
		# 单独计数代理目标范围内未接管的其它 UDP，供运行状态诊断使用。
		forward_guard_rule -A "$chain" -p udp -j RETURN
		forward_guard_rule -A "$chain" -j RETURN
	done

	acl_list=$(ss_config_list ss_acl_mode_ 2>/dev/null | cut -d "=" -f 1 | cut -d "_" -f 4 | sort -n)
	for acl_i in $acl_list; do
		acl_m=$(ss_config_get ss_acl_mode_$acl_i)
		acl_ip=$(ss_config_get ss_acl_ip_$acl_i)
		acl_port=$(ss_config_get ss_acl_port_$acl_i)
		[ "$acl_m" == "3" ] && [ "$ss_basic_type" != "0" ] && acl_m=2
		forward_guard_dispatch "$acl_ip" "$acl_m" "$acl_port"
	done
	# UDP 默认分支可能把 ss_acl_default_mode 改成 0；从 DBus 取 TCP 的原始模式。
	# 无逐主机 ACL 时，NAT 使用主模式，忽略保存的“剩余主机”模式。
	def_mode="$ss_basic_mode"
	[ -n "$acl_list" ] && def_mode=$(ss_config_get ss_acl_default_mode)
	[ -n "$def_mode" ] || def_mode="$ss_basic_mode"
	[ "$def_mode" == "3" ] && [ "$ss_basic_type" != "0" ] && def_mode=2
	def_port=$(ss_config_get ss_acl_default_port)
	[ -n "$def_port" ] || def_port="$ss_acl_default_port"
	forward_guard_dispatch "" "$def_mode" "$def_port"
	forward_guard_rule -A SHADOWSOCKS_FWD -j RETURN
	# 任一关键规则失败都不挂入口，避免遗漏 ACL/白名单/DNS 豁免的半套配置。
	if [ "$FORWARD_GUARD_FAILED" != "1" ]; then
		forward_guard_rule -I FORWARD 1 -i br+ -j SHADOWSOCKS_FWD
	fi
	if [ "$FORWARD_GUARD_FAILED" == "1" ]; then
		clear_forward_guard
		echo_date "filter层兜底guard写入失败，已撤销本次guard，避免误拦直连流量。"
		return 0
	fi
	FORWARD_GUARD_ACTIVE=1
	echo_date "大陆白名单模式：已按访问控制的主机、端口和目标模式启用TCP/QUIC兜底。"
}

# 跨模式早期 UDP/443（QUIC）守卫：位于 FORWARD 链首、早于 ESTABLISHED 放行。
# TPROXY 成功接管的包走本机 INPUT，不会进入 FORWARD；仅当 UDP/443 被 mangle 跳过
# （普通 Vision 固定跳过，或自动 QUIC 处于待测/回退 TCP 状态）时，应代理目标的 UDP/443
# 会落入此链并收到 ICMP port-unreachable 立即促浏览器回退 TCP，直连/白名单/非代理目标原样放行。
clear_quic_guard(){
	local n=0 chain
	while [ "$n" -lt 16 ] && iptables -t filter -D FORWARD -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1; do
		n=$((n + 1))
	done
	iptables -t filter -F SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1
	iptables -t filter -X SHADOWSOCKS_QUIC_GUARD >/dev/null 2>&1
	for chain in SHADOWSOCKS_QGUARD_GFW SHADOWSOCKS_QGUARD_CHN SHADOWSOCKS_QGUARD_GAM SHADOWSOCKS_QGUARD_GLO SHADOWSOCKS_QGUARD_HOM; do
		iptables -t filter -F "$chain" >/dev/null 2>&1
		iptables -t filter -X "$chain" >/dev/null 2>&1
	done
	QUIC_GUARD_ACTIVE=0
	rm -f "${SS_QUIC_GUARD_FILE:-/tmp/ss_quic_guard.expected}"
}

quic_guard_rule(){
	iptables -t filter "$@" >/dev/null 2>&1 || { QUIC_GUARD_FAILED=1; return 1; }
}

quic_guard_reject(){
	iptables -t filter "$@" -j REJECT --reject-with icmp-port-unreachable >/dev/null 2>&1 || quic_guard_rule "$@" -j DROP
}

quic_guard_dispatch(){
	local source="$1" mode="$2" ports="$3" target
	[ "$ports" == "all" ] && ports=""
	target=$(get_action_chain "$mode")
	[ -n "$target" ] || { QUIC_GUARD_FAILED=1; return 1; }
	[ "$target" == "RETURN" ] || target="SHADOWSOCKS_QGUARD_${target#SHADOWSOCKS_}"
	quic_guard_rule -A SHADOWSOCKS_QUIC_GUARD $(factor "$source" "-s") -p udp $(factor "$ports" "-m multiport --dport") -$(get_jump_mode "$mode") "$target"
}

apply_quic_guard(){
	QUIC_GUARD_ACTIVE=0
	clear_quic_guard
	local need_guard=0
	if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ]; then
		need_guard=1
	elif [ "${SS_VISION_NO_UDP443:-0}" = "1" ] && { [ "$SS_UDP_REQ" = "1" ] || [ "$SS_UDP_REQ" = "2" ] || [ "$SS_UDP_REQ" = "3" ]; }; then
		need_guard=1
	fi
	[ "$need_guard" = "1" ] || return 0
	local acl_list acl_i acl_m acl_ip acl_port def_mode def_port chain need_chn=0
	acl_list=$(ss_config_list ss_acl_mode_ 2>/dev/null | cut -d "=" -f 1 | cut -d "_" -f 4 | sort -n)
	def_mode="$ss_basic_mode"
	[ -n "$acl_list" ] && def_mode=$(ss_config_get ss_acl_default_mode)
	[ -n "$def_mode" ] || def_mode="$ss_basic_mode"
	[ "$def_mode" == "3" ] && [ "$ss_basic_type" != "0" ] && def_mode=2
	case "$ss_basic_mode:$def_mode" in *2*|*3*|*6*) need_chn=1 ;; esac
	for acl_i in $acl_list; do
		acl_m=$(ss_config_get ss_acl_mode_$acl_i)
		[ "$acl_m" == "3" ] && [ "$ss_basic_type" != "0" ] && acl_m=2
		case "$acl_m" in 2|3|6) need_chn=1 ;; esac
	done
	if [ "$need_chn" = "1" ] && ! ipset list chnroute 2>/dev/null | grep -qE '^[0-9]'; then
		echo_date "警告：chnroute集未就绪，无法安装跨模式 UDP/443 守卫。"
		return 1
	fi
	QUIC_GUARD_FAILED=0
	quic_guard_rule -N SHADOWSOCKS_QUIC_GUARD
	quic_guard_rule -A SHADOWSOCKS_QUIC_GUARD -m set --match-set white_list dst -j RETURN
	for chain in SHADOWSOCKS_QGUARD_GFW SHADOWSOCKS_QGUARD_CHN SHADOWSOCKS_QGUARD_GAM SHADOWSOCKS_QGUARD_GLO SHADOWSOCKS_QGUARD_HOM; do
		quic_guard_rule -N "$chain"
		quic_guard_reject -A "$chain" -m set --match-set black_list dst -p udp
		case "$chain" in
			SHADOWSOCKS_QGUARD_GFW) quic_guard_rule -A "$chain" -m set ! --match-set gfwlist dst -j RETURN ;;
			SHADOWSOCKS_QGUARD_CHN|SHADOWSOCKS_QGUARD_GAM) quic_guard_rule -A "$chain" -m set --match-set chnroute dst -j RETURN ;;
			SHADOWSOCKS_QGUARD_HOM) quic_guard_rule -A "$chain" -m set ! --match-set chnroute dst -j RETURN ;;
		esac
		quic_guard_reject -A "$chain" -p udp
		quic_guard_rule -A "$chain" -j RETURN
	done
	for acl_i in $acl_list; do
		acl_m=$(ss_config_get ss_acl_mode_$acl_i)
		acl_ip=$(ss_config_get ss_acl_ip_$acl_i)
		acl_port=$(ss_config_get ss_acl_port_$acl_i)
		[ "$acl_m" == "3" ] && [ "$ss_basic_type" != "0" ] && acl_m=2
		quic_guard_dispatch "$acl_ip" "$acl_m" "$acl_port"
	done
	def_port=$(ss_config_get ss_acl_default_port)
	[ -n "$def_port" ] || def_port="$ss_acl_default_port"
	quic_guard_dispatch "" "$def_mode" "$def_port"
	quic_guard_rule -A SHADOWSOCKS_QUIC_GUARD -j RETURN
	if [ "$QUIC_GUARD_FAILED" != "1" ]; then
		quic_guard_rule -I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD
	fi
	if [ "$QUIC_GUARD_FAILED" == "1" ]; then
		clear_quic_guard
		echo_date "跨模式 UDP/443 守卫写入失败，已撤销本次守卫，避免误拦直连流量。"
		return 1
	fi
	if ! ss_quic_guard_capture || ! ss_quic_guard_check; then
		QUIC_GUARD_ACTIVE=0
		return 1
	fi
	ss_guard_clear_namespace SS_QR || return 1
	QUIC_GUARD_ACTIVE=1
	echo_date "跨模式 UDP/443（QUIC）守卫已就绪：未接管应代理 QUIC 时自动拒绝促客户端快速回退 TCP。"
	return 0
}

ss_quic_keep_tproxy(){
	local n=0 rules
	[ "$mangle" = 1 ] || return 1
	# Auto's already-started core keeps its derived UDP outbound. Static plain
	# Vision may reject 443 in userspace, but must not expose system forwarding.
	while [ "$n" -lt 16 ] && iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -j RETURN >/dev/null 2>&1; do n=$((n + 1)); done
	rules=$(iptables -t mangle -S SHADOWSOCKS 2>/dev/null) || return 1
	printf '%s\n' "$rules" | grep -qE -- '--dport 443 .*RETURN$|--dport 443 -j RETURN$' && return 1
	rules=$(iptables -t mangle -S PREROUTING 2>/dev/null) || return 1
	if ! printf '%s\n' "$rules" | grep -qE -- '^-A PREROUTING -i br\+ -p udp( -m udp)? --dport 443 -j SHADOWSOCKS$'; then
		iptables -t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS >/dev/null 2>&1 || return 1
	fi
	save_udp_rules || return 1
	SS_VISION_NO_UDP443=0
	return 0
}

# 5.2.x 的“全部”档已删除，但升级时必须拆掉它曾创建的规则与集合。
# 本函数只做旧版本残留清理；当前版本不会创建这些对象。
clean_legacy_dns_force(){
	while iptables -t nat -D SHADOWSOCKS -p tcp --dport 853 -j RETURN >/dev/null 2>&1; do :; done
	while iptables -t nat -D SHADOWSOCKS -p tcp --dport 443 -m set --match-set ss_doh dst -j RETURN >/dev/null 2>&1; do :; done
	while iptables -t mangle -D SHADOWSOCKS -p udp --dport 853 -j RETURN >/dev/null 2>&1; do :; done
	while iptables -t mangle -D SHADOWSOCKS -p udp --dport 443 -m set --match-set ss_doh dst -j RETURN >/dev/null 2>&1; do :; done
	while iptables -t filter -D FORWARD -i br+ -j SHADOWSOCKS_DNSF >/dev/null 2>&1; do :; done
	iptables -t filter -F SHADOWSOCKS_DNSF >/dev/null 2>&1
	iptables -t filter -X SHADOWSOCKS_DNSF >/dev/null 2>&1
	# 旧版直写 PREROUTING 的 53/DNAT 没有 comment 或自有链，和用户的 Pi-hole 规则
	# 可以逐 token 完全相同，无法从规则本身证明所有权。install.sh 会先用本版本 stop 拆除
	# 命名对象；仅当升级前存在插件 DNSF hook 时，才按每网桥/协议一条撤销旧 DNAT。
	# 这里不得再次扫描或猜删无标记规则。
	ipset -F ss_doh >/dev/null 2>&1 && ipset -X ss_doh >/dev/null 2>&1
}

# create ipset rules
create_ipset(){
	echo_date 创建ipset名单
	local setname chn_file="${SS_CHNROUTE_FILE:-/koolshare/ss/rules/chnroute.txt}"
	local md5_file="${SS_CHNROUTE_MD5_FILE:-/tmp/ss_chnroute.md5}" cur_md5="" prev_md5=""
	for setname in white_list black_list gfwlist router; do
		ipset -! create "$setname" nethash && ipset flush "$setname" || return 1
	done
	[ -s "$chn_file" ] || return 1
	ipset -! create chnroute nethash || return 1
	cur_md5=$(ss_content_md5 < "$chn_file" 2>/dev/null) || cur_md5=""
	[ -r "$md5_file" ] && prev_md5=$(cat "$md5_file" 2>/dev/null)
	if [ -n "$cur_md5" ] && [ "$cur_md5" = "$prev_md5" ] && ipset list chnroute 2>/dev/null | grep -qE '^[0-9]'; then
		echo_date "复用已加载的 chnroute ipset（规则未变更）。"
		return 0
	fi
	ipset flush chnroute || return 1
	awk 'NF {print "add chnroute " $0} END{print "COMMIT"}' "$chn_file" | ipset -R || return 1
	if [ -n "$cur_md5" ]; then
		(umask 077; printf '%s\n' "$cur_md5" > "$md5_file.$$") && mv -f "$md5_file.$$" "$md5_file" 2>/dev/null || rm -f "$md5_file.$$"
	fi
}

add_white_black_ip(){
	# One ipset restore process for built-ins, DNS exceptions, the node endpoint and user CIDRs.
	# Only IPv4 address tokens are emitted as data in the restore command stream.
	local black="" white="" user_black="" user_white="" ip
	if [ "$ss_basic_mode" != 6 ]; then
		black="149.154.0.0/16 91.108.4.0/22 91.108.56.0/24 109.239.140.0/24 67.198.55.0/24"
	fi
	white="0.0.0.0/8 10.0.0.0/8 100.64.0.0/10 127.0.0.0/8 169.254.0.0/16 172.16.0.0/12 192.168.0.0/16 224.0.0.0/4 240.0.0.0/4 223.5.5.5 223.6.6.6 114.114.114.114 114.114.115.115 1.2.4.8 210.2.4.8 117.50.11.11 117.50.22.22 180.76.76.76 119.29.29.29"
	[ -z "$IFIP_DNS1" ] || white="$white $ISP_DNS1"
	[ -z "$IFIP_DNS2" ] || white="$white $ISP_DNS2"
	white="$white $ss_basic_server_ip $SS_SERVER_BOOTSTRAP_IPS $SS_SERVER_BOOTSTRAP_RESOLVER $(get_wan0_cidr)"
	if [ -n "$ss_wan_black_ip" ]; then
		user_black="$(printf '%s' "$ss_wan_black_ip" | base64_decode | sed '/#/d')"
	fi
	if [ -n "$ss_wan_white_ip" ]; then
		user_white="$(printf '%s' "$ss_wan_white_ip" | base64_decode | sed '/#/d')"
	fi
	if ! (
		set -f
		for ip in $black $user_black; do
			case "$ip" in *[!0-9./-]*) continue ;; esac
			printf 'add black_list %s\n' "$ip"
		done
		for ip in $white $user_white; do
			case "$ip" in *[!0-9./-]*) continue ;; esac
			printf 'add white_list %s\n' "$ip"
		done
		printf 'COMMIT\n'
	) | ipset -! -R; then
		# A backend can reject one old user entry after having applied earlier rows.
		# Idempotently replay all rows so later entries, especially the node bypass, survive.
		(
			set -f
			for ip in $black; do ipset -! add black_list "$ip" || exit 1; done
			for ip in $white; do
				case "$ip" in *:*) continue ;; esac
				ipset -! add white_list "$ip" || exit 1
			done
			local skipped=0
			for ip in $user_black; do ipset -! add black_list "$ip" 2>/dev/null || skipped=$((skipped + 1)); done
			for ip in $user_white; do ipset -! add white_list "$ip" 2>/dev/null || skipped=$((skipped + 1)); done
			[ "$skipped" = 0 ] || echo_date "IP 名单中有 $skipped 项未被 ipset 接受，已跳过。"
		) || { echo_date "内置 IP 名单写入失败，终止本次启动。"; return 1; }
	fi

	# dnsmasq 已加载正式名单策略；有界预解析只补充实际查询到的 IPv4。
	ss_dns_warm_lists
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

get_mode_name() {
	case "$1" in
		0)
			echo "不通过SS"
		;;
		1)
			echo "gfwlist模式"
		;;
		2)
			echo "大陆白名单模式"
		;;
		3)
			echo "游戏模式"
		;;
		5)
			echo "全局模式"
		;;
		6)
			echo "回国模式"
		;;
	esac
}

factor(){
	if [ -z "$1" ] || [ -z "$2" ]; then
		echo ""
	else
		echo "$2 $1"
	fi
}

get_jump_mode(){
	case "$1" in
		0)
			echo "j"
		;;
		*)
			echo "g"
		;;
	esac
}

nat_iptables(){
	iptables "$@" && return 0
	echo_date "TCP代理规则写入失败：iptables $*；停止下发并关闭插件。"
	return 1
}

lan_acess_control(){
	# lan access control
	acl_nu=`ss_config_list ss_acl_mode_|cut -d "=" -f 1 | cut -d "_" -f 4 | sort -n`
	if [ -n "$acl_nu" ]; then
		for acl in $acl_nu
		do
			ipaddr=`ss_config_get ss_acl_ip_$acl`
			ipaddr_hex=$(printf '%s\n' "$ipaddr" | awk -F "." '{printf "0x%02x%02x%02x%02x\n", $1,$2,$3,$4}')
			ports=`ss_config_get ss_acl_port_$acl`
			proxy_mode=`ss_config_get ss_acl_mode_$acl`
			# 游戏模式仅限SS协议：非SS节点下该主机按大陆白名单处理(TCP走CHN链，UDP不做全量mangle)
			[ "$proxy_mode" == "3" ] && [ "$ss_basic_type" != "0" ] && proxy_mode=2
			if [ "$ports" == "all" ];then
				ports=""
				echo_date 加载ACL规则：【$ipaddr】【全部端口】模式为：$(get_mode_name $proxy_mode)
			else
				echo_date 加载ACL规则：【$ipaddr】【$ports】模式为：$(get_mode_name $proxy_mode)
			fi
			# 1 acl in SHADOWSOCKS for nat
			nat_iptables -t nat -A SHADOWSOCKS $(factor $ipaddr "-s") -p tcp $(factor $ports "-m multiport --dport") -$(get_jump_mode $proxy_mode) $(get_action_chain $proxy_mode) || return 1
			# 2 acl in OUTPUT（used by koolproxy）
			nat_iptables -t nat -A SHADOWSOCKS_EXT -p tcp  $(factor $ports "-m multiport --dport") -m mark --mark "$ipaddr_hex" -$(get_jump_mode $proxy_mode) $(get_action_chain $proxy_mode) || return 1
			# 3 acl in SHADOWSOCKS for mangle
			#
			# 原来这里是：游戏模式主机按自己的模式链分流，【其余一律 -p udp -j RETURN】。
			# 后果是「同步UDP与TCP」对任何出现在访问控制列表里的主机完全失效 —— 用户把手机
			# 加进 ACL 设成"全局模式"、再把同步UDP开到"全量"，那台手机的 UDP 一条都不会走代理，
			# 而日志照样报加载成功。ACL 恰恰是用户放这类设备的地方，所以这是该功能最大的窟窿。
			# 现在改成让每台 ACL 主机的 UDP 走它自己的模式链，与它的 TCP 语义对齐：
			# get_action_chain 0 天然是 RETURN，所以"不通过代理"的主机行为不变；
			# 五条 mangle 模式链已在上面预建齐全，不存在跳空链的问题。
			# 端口限定与 TCP 那条保持一致（$ports），限了端口的主机其余 UDP 落到链尾的
			# 【剩余主机】兜底规则，跟 TCP 的处理路径完全对称。
			#
			# 注意负载：这会让此前直连的 ACL 主机 UDP 进入 TPROXY。在"仅代理QUIC"档只多了
			# UDP/443，影响有限；"全量UDP"档下 BT/P2P 会明显抬高 CPU 与 conntrack —— 这本来
			# 就是用户选择该档位的既定代价，但需真机验证。
			#
			# 两个分支都必须带 mangle 守卫：新增的 TPROXY 探测/fwmark 冲突检测会在运行时把
			# mangle 清空，此时 mangle 的 SHADOWSOCKS 链根本没建，无守卫的 -A 会打出裸
			# iptables 报错而脚本仍报启动成功（原来只有 else 分支有守卫）。
			#
			# 【档位守卫，与链尾兜底规则(见下面 -A SHADOWSOCKS -p udp -j ...)同款】
			# 光有 mangle==1 不够：mangle 可能仅仅因为"存在游戏模式ACL主机"而置位
			# （脚本顶部 `[ -n "$game_on" ] || ... && mangle=1`），此时用户的
			# 【同步UDP与TCP】其实是【关闭】。若这里无条件按各主机自己的模式链分流，
			# 一台设成"全局模式"的ACL主机就会在用户明确选了【关闭】的情况下被全量代理UDP，
			# 而【剩余主机】因为链尾兜底有档位守卫、行为却是正确的直连 —— 同一台路由器上
			# 两类主机表现相反，用户完全无法归因。
			# 判据与链尾兜底保持一致，另加 proxy_mode==3：游戏模式主机本身就需要全量UDP，
			# 它是 mangle 置位的原因，不能被这道守卫挡掉。
			if [ "$mangle" == "1" ];then
				if [ "$proxy_mode" == "3" ] || [ "$ss_basic_mode" == "3" ] || [ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ];then
					udp_iptables -t mangle -A SHADOWSOCKS $(factor $ipaddr "-s") -p udp $(factor $ports "-m multiport --dport") -$(get_jump_mode $proxy_mode) $(get_action_chain $proxy_mode)
				else
					# 档位关闭时仅让本条匹配端口直连，端口落空仍须检查后续 ACL/默认游戏规则。
					udp_iptables -t mangle -A SHADOWSOCKS $(factor $ipaddr "-s") -p udp $(factor $ports "-m multiport --dport") -j RETURN
				fi
			fi
		done

		if [ "$ss_acl_default_port" == "all" ];then
			ss_acl_default_port=""
			[ -z "$ss_acl_default_mode" ] && dbus set ss_acl_default_mode="$ss_basic_mode" && ss_acl_default_mode="$ss_basic_mode"
			echo_date 加载ACL规则：【剩余主机】【全部端口】模式为：$(get_mode_name $ss_acl_default_mode)
		else
			echo_date 加载ACL规则：【剩余主机】【$ss_acl_default_port】模式为：$(get_mode_name $ss_acl_default_mode)
		fi
	else
		ss_acl_default_mode="$ss_basic_mode"
		if [ "$ss_acl_default_port" == "all" ];then
			ss_acl_default_port="" 
			echo_date 加载ACL规则：【全部主机】【全部端口】模式为：$(get_mode_name $ss_acl_default_mode)
		else
			echo_date 加载ACL规则：【全部主机】【$ss_acl_default_port】模式为：$(get_mode_name $ss_acl_default_mode)
		fi
	fi
	dbus remove ss_acl_ip
	dbus remove ss_acl_name
	dbus remove ss_acl_mode
	dbus remove ss_acl_port
	return 0
}

ss_udp_state_lock_file(){
	local lock="${SS_UDP_STATE_LOCK:-/var/lock/koolss_udp_state.lock}"
	if ! ( : >> "$lock" ) 2>/dev/null; then
		lock="/tmp/koolss_udp_state.lock"
	fi
	printf '%s\n' "$lock"
}

ss_udp_next_token(){
	local prefix="${1:-udp}" now
	SS_UDP_TOKEN_SEQ=$(( ${SS_UDP_TOKEN_SEQ:-0} + 1 ))
	now=$(date +%s 2>/dev/null)
	case "$now" in ''|*[!0-9]*) now=0 ;; esac
	printf '%s-%s-%s-%s\n' "$prefix" "$now" "$$" "$SS_UDP_TOKEN_SEQ"
}

ss_udp_state_publish_stop(){
	local st="$1" txt="$2" probe="$3" ptext="$4" prefix="${5:-disabled}" lock locked=0 key token
	lock=$(ss_udp_state_lock_file)
	token=$(ss_udp_next_token "$prefix")
	if type flock >/dev/null 2>&1 && ( : >> "$lock" ) 2>/dev/null; then
		exec 6>> "$lock"
		flock -x 6 2>/dev/null && locked=1
	fi
	dbus set ss_runtime_udp_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_state="$st" >/dev/null 2>&1
	dbus set ss_runtime_udp_text="$txt" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe="$probe" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_text="$ptext" >/dev/null 2>&1
	dbus remove ss_runtime_udp_probe_time >/dev/null 2>&1
	dbus remove ss_runtime_udp_socket_sample >/dev/null 2>&1
	for key in game_prev game_prev_t tproxy_prev tproxy_prev_t; do
		dbus remove "ss_runtime_udp_probe_$key" >/dev/null 2>&1
	done
	dbus remove ss_runtime_udp_pkts >/dev/null 2>&1
	dbus remove ss_runtime_udp_game_pkts >/dev/null 2>&1
	if [ "$locked" = "1" ]; then flock -u 6 2>/dev/null || true; exec 6>&-; fi
}

ss_udp_state_mark_rebuilding(){
	local lock locked=0 token
	lock=$(ss_udp_state_lock_file)
	token=$(ss_udp_next_token rebuilding)
	if type flock >/dev/null 2>&1 && ( : >> "$lock" ) 2>/dev/null; then
		exec 6>> "$lock"
		flock -x 6 2>/dev/null && locked=1
	fi
	dbus set ss_runtime_udp_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe="pass" >/dev/null 2>&1
	dbus remove ss_runtime_udp_probe_text >/dev/null 2>&1
	dbus remove ss_runtime_udp_probe_time >/dev/null 2>&1
	dbus remove ss_runtime_udp_socket_sample >/dev/null 2>&1
	dbus remove ss_runtime_udp_pkts >/dev/null 2>&1
	dbus remove ss_runtime_udp_game_pkts >/dev/null 2>&1
	if [ "$locked" = "1" ]; then flock -u 6 2>/dev/null || true; exec 6>&-; fi
}

# 把"本次实际生效的UDP代理状态"回写dbus，供Web主界面状态面板显示。
# 存在的意义：ss_basic_udp_sync 是用户的请求值，而实际生效档位会被节点核心能力(96-102)、
# 内核TPROXY探测与fwmark/table冲突检测(load_tproxy一段)就地降级，这些降级都不写dbus。
# 只回显 ss_basic_udp_sync 等于把这个偏差原样搬到界面上，所以这里回写的是降级后的真实状态。
# 必须在全部降级判定与hook下发之后调用。
write_udp_runtime_state(){
	local st="off" txt="" req="" key lock locked=0 token init_probe="pass"
	# 降级提示里点明"你选的是哪一档"，否则用户看到"UDP全部直连"会以为是自己没开
	case "$SS_UDP_REQ" in
		1) req="全量UDP" ;;
		2) req="仅代理QUIC" ;;
		3) req="仅代理QUIC+Game" ;;
		*) req="关闭" ;;
	esac
	[ "$ss_basic_mode" == "3" ] && req="游戏模式"
	if [ -n "$SS_UDP_DEGRADE" ]; then
		case "$SS_UDP_DEGRADE" in
			hy2_udp_kernel) st="degraded_node"; txt="不支持：Hysteria2 的 udpTProxy 依赖 xt_TPROXY 的 UDP established 接管，本固件内核(2.6.36.4)没有这一段（2.6.37 才引入），会退化成一包一会话导致游戏连不上，故已下线；TCP代理不受影响，要UDP请改用 Xray 系节点" ;;
			vision_quic) st="degraded_node"; txt="已跳过 QUIC TPROXY：当前节点使用普通 xtls-rprx-vision，Xray 核心会主动拒绝 UDP/443（QUIC），送入 TPROXY 只会形成黑洞等待超时；已避免送入 TPROXY（如需代理 QUIC，可开启【QUIC 优先探测】或在客户端流控改用 xtls-rprx-vision-udp443，服务端保持普通 xtls-rprx-vision 即可；如需代理游戏等非 443 端口请改选【仅代理QUIC+Game】或【全量UDP】）" ;;
			node)     st="degraded_node";   txt="已降级：本插件未为当前节点类型配置透明UDP入站（naive/hysteria2/anytls）——是缺配置而非核心无能力" ;;
			plugin)   st="degraded_plugin"; txt="已降级：节点启用了 SIP003 插件 simple-obfs，它没有UDP通路，UDP会绕过插件直发服务端而不被接受（CDN前置节点还可能因此招致限流）" ;;
			tproxy)   st="degraded_kernel"; txt="已降级：内核不接受TPROXY（缺xt_TPROXY或版本过老）" ;;
			fwmark)   st="degraded_kernel"; txt="已降级：fwmark 0x07 或 table310 的策略规则与其它组件冲突" ;;
			table310) st="degraded_kernel"; txt="已降级：路由表310被其它组件占用" ;;
			route)    st="degraded_kernel"; txt="已降级：UDP策略路由写入失败，未挂接TPROXY" ;;
			rules)    st="degraded_kernel"; txt="已降级：UDP规则写入失败，已撤销UDP接管" ;;
		esac
		txt="$txt。你选择的【$req】未能生效，本次没有UDP透明代理"
		if [ "$FORWARD_GUARD_ACTIVE" == "1" ]; then
			txt="$txt（filter按ACL主机、端口及目标模式拦截应代理的QUIC和黑名单UDP，其余UDP直连）"
		elif [ "$QUIC_GUARD_ACTIVE" == "1" ]; then
			txt="$txt（跨模式filter守卫按ACL主机、端口及目标模式拦截应代理的QUIC促回退TCP，其余UDP直连）"
		else
			txt="$txt（当前没有filter兜底，UDP按系统路由直连）"
		fi
		case "$st" in
			degraded_node|degraded_plugin) init_probe="unsupported" ;;
			degraded_kernel) init_probe="fail" ;;
		esac
	elif [ "$mangle" != "1" ]; then
		st="off"; txt="关闭：UDP不走代理"; init_probe="off"
	elif [ "$ss_basic_mode" == "3" ] || [ -n "$game_on" ]; then
		st="game"; txt="游戏模式主机：全量UDP按chnroute分流；其它主机仍按各自ACL及同步UDP档位分流"
	else
		case "$ss_basic_udp_sync" in
			1)
				if [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
					st="full"; txt="全量UDP（普通 xtls-rprx-vision 已自动跳过 UDP/443 促回退 TCP）：其余UDP按当前模式分流走代理（高负载）"
				else
					st="full"; txt="全量UDP：所有UDP按当前模式分流走代理（高负载）"
				fi
				;;
			2)
				if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ]; then
					st="quic"; txt="仅代理QUIC（自动探测回退模式：TCP保留原流控，UDP使用客户端 -udp443 出站；先测HTTP/3再放行QUIC，失败自动回退TCP）"
				elif [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
					st="quic"; txt="普通 Vision：UDP/443 由守卫拒绝促回退 TCP；黑名单非443 UDP 保持按模式和ACL代理"
				else
					st="quic"; txt="仅代理QUIC：UDP/443及黑名单目标UDP按当前模式和ACL分流，其余UDP直连"
				fi
				;;
			3) if [ -n "$GAME_PORTS" ]; then
					if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ]; then
						st="quic_game"; txt="仅代理QUIC+Game（QUIC自动探测回退模式）：QUIC经HTTP/3实测控制放行或回退TCP；Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】及黑名单非443目标UDP持续按模式和ACL走代理"
					elif [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
						st="quic_game"; txt="仅代理QUIC+Game（普通 xtls-rprx-vision 已自动跳过 UDP/443 促回退 TCP）：Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】及黑名单非443目标UDP按当前模式和ACL分流，其余UDP直连"
					else
						st="quic_game"; txt="仅代理QUIC+Game：UDP/443、Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】及黑名单目标UDP按当前模式和ACL分流，其余UDP直连"
					fi
				else
					if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ]; then
						st="quic"; txt="仅代理QUIC（QUIC自动探测回退模式；Game端口未配置或无效，本次仅对QUIC与黑名单目标UDP生效）"
					elif [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
						st="quic"; txt="普通 Vision：Game端口未配置或无效；UDP/443 由守卫拒绝促回退 TCP，黑名单非443 UDP 保持代理"
					else
						st="quic"; txt="仅代理QUIC：Game端口未配置或语法检查未通过，本次仅将UDP/443及黑名单目标UDP按模式和ACL分流，详见日志"
					fi
				fi ;;
			*) st="off"; txt="关闭：UDP不走代理"; init_probe="off" ;;
		esac
	fi
	if [ "${SS_QUIC_AUTO_REASON:-}" = guard_failed ] && [ "$mangle" = 1 ]; then
		if [ "${SS_QUIC_GUARD_FALLBACK_TPROXY:-0}" = "1" ]; then
			txt="$txt；QUIC守卫不可用，已停用自动回退并保留UDP/443接管"
		elif [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
			if [ "${FORWARD_GUARD_ACTIVE:-0}" = "1" ]; then
				txt="普通 Vision：QUIC守卫不可用，UDP/443 跳过 TPROXY 并由大陆白名单 FORWARD 兜底拒绝促回退 TCP；黑名单非443 UDP 保持代理"
			else
				txt="普通 Vision：QUIC守卫不可用且当前模式无 FORWARD 兜底，UDP/443 跳过 TPROXY 按系统路由直连；黑名单非443 UDP 保持代理"
			fi
		else
			txt="$txt；QUIC守卫不可用，已停用自动回退并保留UDP/443接管，普通Vision可能等待客户端超时回退"
		fi
	fi
	# 用独立短发布锁原子写入档位、新代际 token 并清空上一代探针样本，随后立刻释放，避免与同步调用的 cru/udp.sh 死锁。
	lock=$(ss_udp_state_lock_file)
	token=$(ss_udp_next_token active)
	if type flock >/dev/null 2>&1 && ( : >> "$lock" ) 2>/dev/null; then
		exec 6>> "$lock"
		flock -x 6 2>/dev/null && locked=1
	fi
	dbus set ss_runtime_udp_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_token="$token" >/dev/null 2>&1
	dbus set ss_runtime_udp_state="$st" >/dev/null 2>&1
	dbus set ss_runtime_udp_text="$txt" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe="$init_probe" >/dev/null 2>&1
	dbus remove ss_runtime_udp_probe_text >/dev/null 2>&1
	dbus remove ss_runtime_udp_probe_time >/dev/null 2>&1
	dbus remove ss_runtime_udp_socket_sample >/dev/null 2>&1
	# 规则重建后旧累计值不可作为本次流量基线。
	for key in game_prev game_prev_t tproxy_prev tproxy_prev_t; do
		dbus remove "ss_runtime_udp_probe_$key" >/dev/null 2>&1
	done
	dbus remove ss_runtime_udp_pkts >/dev/null 2>&1
	dbus remove ss_runtime_udp_game_pkts >/dev/null 2>&1
	if [ "$locked" = "1" ]; then flock -u 6 2>/dev/null || true; exec 6>&-; fi
	# 紧接着跑一次运行层实测，把 ss_runtime_udp_probe* 一起刷新，界面不必等到下一次 cron。
	# 探测逻辑只有 cru/udp.sh 一份实现（本函数管"配置层档位"，它管"此刻立起来了没有"），
	# 不在这里复制一遍，避免两处判据漂移。
	rm -f "${SS_UDP_PROBE_STAMP:-/tmp/ss_udp_probe.last}" >/dev/null 2>&1
	[ -f /koolshare/ss/cru/udp.sh ] && SS_UDP_SKIP_DNS_RECHECK=1 sh /koolshare/ss/cru/udp.sh 8>&- >/dev/null 2>&1
}

apply_nat_rules(){
	#----------------------BASIC RULES---------------------
	echo_date 写入iptables规则到nat表中...
	# 创建SHADOWSOCKS nat rule
	nat_iptables -t nat -N SHADOWSOCKS || return 1
	# 扩展
	nat_iptables -t nat -N SHADOWSOCKS_EXT || return 1
	# 在 ACL 与黑名单之前豁免 SSH，且不在内置链里 RETURN，以免绕过其它插件。
	normalize_ssh_bypass
	if [ -n "$SSH_BYPASS_PORT" ]; then
		nat_iptables -t nat -A SHADOWSOCKS -p tcp --dport "$SSH_BYPASS_PORT" -j RETURN || return 1
		nat_iptables -t nat -A SHADOWSOCKS_EXT -p tcp --dport "$SSH_BYPASS_PORT" -j RETURN || return 1
		echo_date "SSH端口跳过已开启：目的 TCP/${SSH_BYPASS_PORT} 由本插件放行直连（局域网及路由器本机）。"
	fi
	# IP/cidr/白域名 白名单控制（不走ss）
	nat_iptables -t nat -A SHADOWSOCKS -p tcp -m set --match-set white_list dst -j RETURN || return 1
	nat_iptables -t nat -A SHADOWSOCKS_EXT -p tcp -m set --match-set white_list dst -j RETURN || return 1
	#-----------------------FOR GLOABLE---------------------
	# 创建gfwlist模式nat rule
	nat_iptables -t nat -N SHADOWSOCKS_GLO || return 1
	# 白名单最高优先(防御纵深，与主链SHADOWSOCKS的white RETURN一致，防经ACL直连mode链绕过)
	nat_iptables -t nat -A SHADOWSOCKS_GLO -p tcp -m set --match-set white_list dst -j RETURN || return 1
	# IP黑名单控制-gfwlist（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_GLO -p tcp -j REDIRECT --to-ports 3333 || return 1
	#-----------------------FOR GFWLIST---------------------
	# 创建gfwlist模式nat rule
	nat_iptables -t nat -N SHADOWSOCKS_GFW || return 1
	# 白名单最高优先(防御纵深)
	nat_iptables -t nat -A SHADOWSOCKS_GFW -p tcp -m set --match-set white_list dst -j RETURN || return 1
	# IP/CIDR/黑域名 黑名单控制（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_GFW -p tcp -m set --match-set black_list dst -j REDIRECT --to-ports 3333 || return 1
	# IP黑名单控制-gfwlist（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_GFW -p tcp -m set --match-set gfwlist dst -j REDIRECT --to-ports 3333 || return 1
	#-----------------------FOR CHNMODE---------------------
	# 创建大陆白名单模式nat rule
	nat_iptables -t nat -N SHADOWSOCKS_CHN || return 1
	# 白名单最高优先(防御纵深)
	nat_iptables -t nat -A SHADOWSOCKS_CHN -p tcp -m set --match-set white_list dst -j RETURN || return 1
	# IP/CIDR/域名 黑名单控制（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_CHN -p tcp -m set --match-set black_list dst -j REDIRECT --to-ports 3333 || return 1
	# cidr黑名单控制-chnroute（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_CHN -p tcp -m set ! --match-set chnroute dst -j REDIRECT --to-ports 3333 || return 1
	#-----------------------FOR GAMEMODE---------------------
	# 创建游戏模式nat rule
	nat_iptables -t nat -N SHADOWSOCKS_GAM || return 1
	# 白名单最高优先(防御纵深)
	nat_iptables -t nat -A SHADOWSOCKS_GAM -p tcp -m set --match-set white_list dst -j RETURN || return 1
	# IP/CIDR/域名 黑名单控制（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_GAM -p tcp -m set --match-set black_list dst -j REDIRECT --to-ports 3333 || return 1
	# cidr黑名单控制-chnroute（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_GAM -p tcp -m set ! --match-set chnroute dst -j REDIRECT --to-ports 3333 || return 1
	#-----------------------FOR HOMEMODE---------------------
	# 创建回国模式nat rule
	 nat_iptables -t nat -N SHADOWSOCKS_HOM || return 1
	# 白名单最高优先(防御纵深)
	nat_iptables -t nat -A SHADOWSOCKS_HOM -p tcp -m set --match-set white_list dst -j RETURN || return 1
	# IP/CIDR/域名 黑名单控制（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_HOM -p tcp -m set --match-set black_list dst -j REDIRECT --to-ports 3333 || return 1
	# cidr黑名单控制-chnroute（走ss）
	nat_iptables -t nat -A SHADOWSOCKS_HOM -p tcp -m set --match-set chnroute dst -j REDIRECT --to-ports 3333 || return 1

	# 在挂接流量前完成能力检查和策略路由；失败时不留半套透明代理。
	UDP_RULE_FAILED=0
	GAME_PORTS=""
	[ "$ss_basic_udp_sync" == "3" ] && GAME_PORTS=$(validate_game_ports "$ss_basic_udp_sync_game_port")
	if [ "$mangle" == "1" ]; then
		if ! load_tproxy; then
			mangle=""
			ss_udp_forget_core
			SS_UDP_DEGRADE="tproxy"
		elif ! setup_udp_route; then
			mangle=""
			ss_udp_forget_core
		fi
	fi
	if [ "$mangle" == "1" ]; then
		# mangle UDP 总入口
		udp_iptables -t mangle -N SHADOWSOCKS
		# DNS(UDP/53)优先RETURN，留给NAT层DNS劫持处理，避免LAN DNS查询被TPROXY误送入代理(B5)
		udp_iptables -t mangle -A SHADOWSOCKS -p udp --dport 53 -j RETURN
		if [ "${SS_VISION_NO_UDP443:-0}" = "1" ] || [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ]; then
			# 普通 Vision 固定跳过 UDP/443；自动 QUIC 探测模式初始同样先跳过 UDP/443（先探后放，优先 TCP），
			# 由 filter/SHADOWSOCKS_QUIC_GUARD 促快速回退 TCP，待 ss_quic_probe.sh 实测 HTTP/3 通过后再移除此规则。
			udp_iptables -t mangle -A SHADOWSOCKS -p udp --dport 443 -j RETURN
		fi
		# IP/cidr/白域名 白名单控制（不走ss）
		udp_iptables -t mangle -A SHADOWSOCKS -p udp -m set --match-set white_list dst -j RETURN
		# 预建全部模式的 mangle action 链，各填对应 UDP TPROXY 语义（镜像 nat 的 TCP 语义）。
		# 否则混合 ACL（如主模式白名单、某设备 ACL 为游戏模式）会跳转到未创建的 SHADOWSOCKS_GAM
		# 等链而报错、只留半套规则，脚本却仍报启动成功。
		local udp_full_entry=0
		if [ -n "$game_on" ] || [ "$ss_basic_mode" == "3" ] || [ "$ss_basic_udp_sync" == "1" ]; then
			udp_full_entry=1
		fi
		for MCHAIN in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
			udp_iptables -t mangle -N $MCHAIN
			# 主模式或 ACL 的游戏主机可以导入全量入口，但不能扩大其它主机的档位。
			# 仅当入口为全端口接入（存在游戏主机或主模式3）时才需在非 GAM 子链二次过滤；
			# 档 2/3 且无游戏主机时，PREROUTING 入口已只放行 443/GAME_PORTS/black_list，跳过重复查表。
			# 白名单已在 SHADOWSOCKS 主链入口放行，子链不再重复匹配 white_list 以降低 ARMv7 每包开销。
			if [ "$MCHAIN" != "SHADOWSOCKS_GAM" ]; then
				case "$ss_basic_udp_sync" in
					1) ;;
					2|3)
						if [ "$udp_full_entry" = "1" ]; then
							if [ -n "$GAME_PORTS" ]; then
								udp_iptables -t mangle -A "$MCHAIN" -p udp ! --dport 443 -m set ! --match-set black_list dst -m multiport ! --dports "$GAME_PORTS" -j RETURN
							else
								udp_iptables -t mangle -A "$MCHAIN" -p udp ! --dport 443 -m set ! --match-set black_list dst -j RETURN
							fi
						fi
						;;
					*) udp_iptables -t mangle -A "$MCHAIN" -p udp -j RETURN ;;
				esac
			fi
		done
		# GFW：黑名单 + gfwlist 命中走代理
		udp_iptables -t mangle -A SHADOWSOCKS_GFW -p udp -m set --match-set black_list dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		udp_iptables -t mangle -A SHADOWSOCKS_GFW -p udp -m set --match-set gfwlist dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		# CHN（大陆白名单）：黑名单 + 非大陆走代理
		udp_iptables -t mangle -A SHADOWSOCKS_CHN -p udp -m set --match-set black_list dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		udp_iptables -t mangle -A SHADOWSOCKS_CHN -p udp -m set ! --match-set chnroute dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		# GAM（游戏）：与大陆白名单同，境外 UDP 走代理
		udp_iptables -t mangle -A SHADOWSOCKS_GAM -p udp -m set --match-set black_list dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		udp_iptables -t mangle -A SHADOWSOCKS_GAM -p udp -m set ! --match-set chnroute dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		# GLO（全局）：全部 UDP 走代理
		udp_iptables -t mangle -A SHADOWSOCKS_GLO -p udp -j TPROXY --on-port 3333 --tproxy-mark 0x07
		# HOM（回国）：黑名单 + 大陆走代理
		udp_iptables -t mangle -A SHADOWSOCKS_HOM -p udp -m set --match-set black_list dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
		udp_iptables -t mangle -A SHADOWSOCKS_HOM -p udp -m set --match-set chnroute dst -j TPROXY --on-port 3333 --tproxy-mark 0x07
	fi
	#-------------------------------------------------------
	# 局域网黑名单（不走ss）/局域网黑名单（走ss）
	lan_acess_control || return 1
	#-----------------------FOR ROUTER---------------------
	# 本机出口统一进入插件专属链，SSH 端口和白名单（含节点服务器 IP）优先于 router 集合和标记代理。
	nat_iptables -t nat -N SHADOWSOCKS_OUT || return 1
	if [ -n "$SSH_BYPASS_PORT" ]; then
		nat_iptables -t nat -A SHADOWSOCKS_OUT -p tcp --dport "$SSH_BYPASS_PORT" -j RETURN || return 1
	fi
	nat_iptables -t nat -A SHADOWSOCKS_OUT -p tcp -m set --match-set white_list dst -j RETURN || return 1
	if [ "$ss_basic_mode" != "6" ]; then
		nat_iptables -t nat -A SHADOWSOCKS_OUT -p tcp -m set --match-set router dst -j REDIRECT --to-ports 3333 || return 1
	fi
	nat_iptables -t nat -A SHADOWSOCKS_OUT -p tcp -m mark --mark "$ip_prefix_hex" -j SHADOWSOCKS_EXT || return 1
	nat_iptables -t nat -A OUTPUT -p tcp -j SHADOWSOCKS_OUT || return 1
	
	# 把最后剩余流量重定向到相应模式的nat表中对应的主模式的链
	nat_iptables -t nat -A SHADOWSOCKS -p tcp $(factor $ss_acl_default_port "-m multiport --dport") -j $(get_action_chain $ss_acl_default_mode) || return 1
	nat_iptables -t nat -A SHADOWSOCKS_EXT -p tcp $(factor $ss_acl_default_port "-m multiport --dport") -j $(get_action_chain $ss_acl_default_mode) || return 1
	
	# 如果是主模式游戏模式，则把SHADOWSOCKS链中剩余udp流量转发给SHADOWSOCKS_GAM链
	# 如果主模式不是游戏模式，则不需要把SHADOWSOCKS链中剩余udp流量转发给SHADOWSOCKS_GAM，不然会造成其他模式主机的udp也走游戏模式
	###[ "$mangle" == "1" ] && ss_acl_default_mode=3
	[ "$ss_acl_default_mode" != "0" ] && [ "$ss_acl_default_mode" != "3" ] && [ "$ss_basic_udp_sync" != "1" ] && [ "$ss_basic_udp_sync" != "2" ] && [ "$ss_basic_udp_sync" != "3" ]  && ss_acl_default_mode=0
	[ "$mangle" == "1" ] && { [ "$ss_basic_mode" == "3" ] || [ "$ss_acl_default_mode" == "3" ] || [ "$ss_basic_udp_sync" == "1" ] || [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ]; } && udp_iptables -t mangle -A SHADOWSOCKS -p udp $(factor "$ss_acl_default_port" "-m multiport --dport") -j $(get_action_chain $ss_acl_default_mode)
	# 重定所有流量到 SHADOWSOCKS
	KP_NU=`iptables -nvL PREROUTING -t nat |sed 1,2d | sed -n '/KOOLPROXY/='|head -n1`
	[ "$KP_NU" == "" ] && KP_NU=0
	INSET_NU=`expr "$KP_NU" + 1`
	nat_iptables -t nat -I PREROUTING "$INSET_NU" -p tcp -j SHADOWSOCKS || return 1
	if [ "$mangle" == "1" ]; then
		# 仅QUIC(=2)/仅QUIC+Game(=3)且无游戏需求时，只把QUIC(UDP/443)（及3档校验通过的Game端口）
		# 导入透明代理链，其余UDP一律直连，避免BT/视频等大流量UDP涌入TPROXY拖垮路由器CPU。
		# 存在游戏模式主机时用全端口入口；各 action 链继续限制非游戏主机的同步档位。
		# 所有hook限定 -i br+：只接管LAN入站UDP，防WAN侧/其他接口的UDP误进TPROXY热路径。
		# 用 -I PREROUTING 1 插到最前(B2)：确保插件先于其它mangle规则看到LAN UDP，避免被抢先改道。
		if { [ "$ss_basic_udp_sync" == "2" ] || [ "$ss_basic_udp_sync" == "3" ]; } && [ -z "$game_on" ] && [ "$ss_basic_mode" != "3" ]; then
			# 黑名单目标是"强制走代理"语义，其UDP全端口一并导入代理链(黑名单条目少，不增负载)，
			# 与全量档一致；所有hook都跳SHADOWSOCKS，链内white-first + mode语义统一决策，
			# 因此Game端口同样按国内外分流：境外游戏服走代理，国内游戏服直连。
			udp_iptables -t mangle -I PREROUTING 1 -i br+ -p udp -m set --match-set black_list dst -j SHADOWSOCKS
			if [ "${SS_VISION_NO_UDP443:-0}" != "1" ]; then
				# 普通目标只把QUIC(UDP/443)导入代理，其余UDP直连，降低ARMv7负载。
				udp_iptables -t mangle -I PREROUTING 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS
			fi
			if [ -n "$GAME_PORTS" ]; then
				# 必须看返回码再打日志：语法过了 validate_game_ports 也不代表 iptables 一定接受
				# （槽位/内核multiport上限等），此前无条件打印"已导入代理"会在规则写失败时说谎。
				# 写失败会由统一回滚撤销UDP接管，不留下半套规则。
				if udp_iptables -t mangle -I PREROUTING 1 -i br+ -p udp -m multiport --dports $GAME_PORTS -j SHADOWSOCKS; then
					if [ "${SS_VISION_NO_UDP443:-0}" = "1" ]; then
						echo_date "仅代理QUIC+Game模式（普通 xtls-rprx-vision 已自动跳过 UDP/443 促回退 TCP）：Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】与黑名单非443目标UDP导入透明代理，其余UDP直连。"
					else
						echo_date "仅代理QUIC+Game模式：境外QUIC（UDP/443）、Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】与黑名单目标UDP导入透明代理，其余UDP直连。"
					fi
					# 宽端口段的负载提醒：槽位限制拦不住它，但它的实际效果接近全量UDP
					GAME_PORT_CNT=$(count_game_ports "$GAME_PORTS")
					if [ "$GAME_PORT_CNT" -gt 2048 ]; then
						echo_date "！！！注意：Game端口共覆盖 ${GAME_PORT_CNT} 个端口，范围过宽，实际负载已接近【全量UDP】档。"
						echo_date "！！！若路由器 CPU 吃紧或 conntrack 涨得厉害，请把端口收窄到游戏实际使用的范围。"
					fi
				else
					echo_date "！！！Game端口【$(echo $GAME_PORTS | sed 's/:/-/g')】的multiport规则写入失败，将撤销本次UDP接管。"
					GAME_PORTS=""
				fi
			elif [ "$ss_basic_udp_sync" == "3" ]; then
				if [ -n "$(echo "$ss_basic_udp_sync_game_port" | sed 's/[[:space:]]//g')" ]; then
					echo_date "Game端口【$ss_basic_udp_sync_game_port】语法非法（应如 27015,7777-7778；端口1-65535，总槽位≤15，不能有前导零），已忽略，不代理该端口！"
				fi
				echo_date "仅代理QUIC+Game模式：Game端口未配置或未通过语法检查，本次仅代理境外QUIC（UDP/443）与黑名单目标UDP，其余UDP直连。"
			else
				echo_date 仅代理QUIC模式：境外QUIC（UDP/443）与黑名单目标UDP导入透明代理，其余UDP直连以降低路由器负载。
			fi
		else
			udp_iptables -t mangle -I PREROUTING 1 -i br+ -p udp -j SHADOWSOCKS
		fi
	fi
	if [ "$mangle" == "1" ] && [ "$UDP_RULE_FAILED" != "1" ] && ! save_udp_rules; then
		UDP_RULE_FAILED=1
	fi
	if [ "$UDP_RULE_FAILED" == "1" ]; then
		echo_date "UDP规则写入失败，已撤销本次UDP接管；TCP规则继续使用。"
		clear_udp_rules
		clear_udp_route
		mangle=""
		GAME_PORTS=""
		SS_UDP_DEGRADE="rules"
	fi
	apply_forward_guard
	ss_firewall_hold_promote_if_active || {
		SS_PRESERVE_FIREWALL_ON_ERROR=1
		echo_date "无法将过渡保护提升到 FORWARD 首位；保留当前核心、接管规则及过渡保护。"
		return 1
	}
	SS_QUIC_GUARD_FALLBACK_TPROXY=0
	if ! apply_quic_guard; then
		was_quic_auto="${SS_QUIC_AUTO_ACTIVE:-0}"
		SS_QUIC_AUTO_ACTIVE=0
		SS_QUIC_AUTO_REASON="guard_failed"
		if [ "$mangle" != "1" ]; then
			echo_date "QUIC守卫失败，但UDP已降级；TCP规则继续使用。"
		elif [ "$was_quic_auto" = "1" ]; then
			if ! ss_quic_keep_tproxy; then
				SS_PRESERVE_FIREWALL_ON_ERROR=1
				echo_date "QUIC守卫失败且无法验证UDP接管；保留现有防火墙和核心，停止后续切换。"
				ss_firewall_hold_promote_if_active >/dev/null 2>&1 || :
				return 1
			fi
			SS_QUIC_GUARD_FALLBACK_TPROXY=1
			echo_date "QUIC守卫不可用：已停用自动回退，保留UDP/443 TPROXY与Game/黑名单接管，避免放回系统转发。"
		elif [ "${FORWARD_GUARD_ACTIVE:-0}" = "1" ]; then
			echo_date "QUIC守卫不可用：普通 Vision 保持 UDP/443 跳过（大陆白名单由 FORWARD 兜底拒绝），不把 UDP/443 送入会拒绝该流量的核心。"
		else
			echo_date "QUIC守卫不可用：普通 Vision 保持 UDP/443 跳过（当前模式无 FORWARD 兜底，UDP/443 将按系统路由直连），不把 UDP/443 送入会拒绝该流量的核心。"
		fi
	fi
	ss_firewall_hold_promote_if_active || {
		SS_PRESERVE_FIREWALL_ON_ERROR=1
		echo_date "无法将过渡保护提升到 FORWARD 首位；保留当前核心、接管规则及过渡保护。"
		return 1
	}
	apply_ipv6_leak_guard
	# QOS开启的情况下
	QOSO=`iptables -t mangle -S | grep -o QOSO | wc -l`
	RRULE=`iptables -t mangle -S | grep "A QOSO" | head -n1 | grep RETURN`
	if [ "$QOSO" -gt "1" ] && [ -z "$RRULE" ];then
		iptables -t mangle -I QOSO0 -m mark --mark "$ip_prefix_hex" -j RETURN
	fi
	# 全部降级判定与hook下发都已完成，此刻的状态才是本次真正生效的状态
	write_udp_runtime_state
	return 0
}

clear_dns_hijack(){
	local listing index chains chain failed=0
	listing=$(iptables -t nat -L PREROUTING -v -n --line-numbers 2>/dev/null) || return 1
	for index in $(printf '%s\n' "$listing" | awk '$4 ~ /^SHADOWSOCKS_DNS_[0-9]+$/ {print $1}' | sort -rn); do
		iptables -t nat -D PREROUTING "$index" >/dev/null 2>&1 || failed=1
	done
	# Never flush a chain that remains hooked after a failed detach.
	[ "$failed" = 0 ] || return 1
	chains=$(iptables -t nat -S 2>/dev/null) || return 1
	for chain in $(printf '%s\n' "$chains" | awk '$1=="-N" && $2 ~ /^SHADOWSOCKS_DNS_[0-9]+$/ {print $2}'); do
		iptables -t nat -F "$chain" >/dev/null 2>&1 || failed=1
		iptables -t nat -X "$chain" >/dev/null 2>&1 || failed=1
	done
	[ "$failed" = 0 ]
}

dns_hijack_control(){
	local bridge address chain
	DNS_HIJACK_BRIDGES=$(ifconfig | awk '$1 ~ /^br[0-9]+$/ {print $1}')
	[ -n "$DNS_HIJACK_BRIDGES" ] || return 1
	DNS_HIJACK_PLAN=""
	# Prepare every bridge's unhooked chain before committing any LAN entry.
	for bridge in $DNS_HIJACK_BRIDGES; do
		address=$(ifconfig "$bridge" | awk '/inet addr:/ {sub(/^.*inet addr:/, ""); print $1; exit}')
		printf '%s\n' "$address" | awk -F . 'NF==4 {for(i=1;i<=4;i++) if($i !~ /^[0-9]+$/ || $i>255) exit 1; if($1>0 && $1<224) ok=1} END {exit !ok}' || return 1
		chain="SHADOWSOCKS_DNS_${bridge#br}"
		iptables -t nat -N "$chain" >/dev/null 2>&1 || return 1
		iptables -t nat -A "$chain" -p udp -j DNAT --to "$address:53" || return 1
		DNS_HIJACK_PLAN="$DNS_HIJACK_PLAN $bridge:$address"
	done
}

dns_hijack_verify(){
	local rules entry bridge address chain
	rules=$(iptables -t nat -S 2>/dev/null) || return 1
	for entry in $DNS_HIJACK_PLAN; do
		bridge=${entry%%:*}; address=${entry#*:}; chain="SHADOWSOCKS_DNS_${bridge#br}"
		printf '%s\n' "$rules" | awk -v b="$bridge" -v c="$chain" -v addr="$address:53" '
		$1=="-A" {
			proto=iface=port=target=dest=""
			for(i=3;i<NF;i++) {
				if($i=="-p") proto=$(i+1); if($i=="-i") iface=$(i+1)
				if($i=="--dport") port=$(i+1); if($i=="-j") target=$(i+1)
				if($i=="--to-destination" || $i=="--to") dest=$(i+1)
			}
			if($2=="PREROUTING" && proto=="udp" && iface==b && port==53 && target==c) hook++
			if($2==c) {count++; if(proto=="udp" && target=="DNAT" && dest==addr) good++}
		}
		END {exit !(hook==1 && count==1 && good==1)}' || return 1
	done
}

# 默认劫持(default/1)：原 chromecast 行为，仅把 LAN 客户端 UDP/53 DNAT 到本机 dnsmasq。
dns_hijack_default(){
	local bridge index=$((${INSET_NU:-0} + 1))
	dns_hijack_control || return 1
	for bridge in $DNS_HIJACK_BRIDGES; do
		iptables -t nat -I PREROUTING "$index" -i "$bridge" -p udp -m udp --dport 53 -j "SHADOWSOCKS_DNS_${bridge#br}" || return 1
		index=$((index + 1))
	done
	dns_hijack_verify
}

# 回写当前 DNS 劫持状态，并同步 dnsmasq-fastlookup 的实际挂载状态。
write_dns_runtime_state(){
	local st="$1" txt="$2"
	dbus set ss_runtime_dns_state="$st" >/dev/null 2>&1
	dbus set ss_runtime_dns_text="$txt" >/dev/null 2>&1
	# 同时回写 dnsmasq-fastlookup 的【实际】状态。
	# 用户反馈过"明明开了替换、也确实替换了，DNS 这块两个选项依旧检测不出来" ——
	# 此前界面上确实无处可看：档位是用户的请求值，而是否真的挂上了取决于
	# mount_dnsmasq 的 --test 预检是否通过（不兼容会静默放弃替换只打一行日志）。
	# 这里把"请求"与"实际"的差异显式暴露出来：
	#   on            已挂载（替换生效）
	#   want_but_off  档位要求替换、但实际没挂上（--test 未通过，或挂载失败）
	#   off           档位不要求替换，也确实没挂
	local fl="off"
	if [ -n "$(mount | grep ' on /usr/sbin/dnsmasq ')" ];then
		fl="on"
	else
		case "$ss_basic_dnsmasq_fastlookup" in
			1|3) fl="want_but_off" ;;
			2)   [ -L "/jffs/configs/dnsmasq.d/cdn.conf" ] && fl="want_but_off" ;;
		esac
	fi
	dbus set ss_runtime_dns_fastlookup="$fl" >/dev/null 2>&1
}

chromecast(){
	if ! clear_dns_hijack; then
		echo_date "DNS劫持旧规则清理失败，保留代理并停止本次DNS规则下发。"
		write_dns_runtime_state "fail" "失败：DNS劫持旧规则未能完整清理，请检查iptables；代理继续运行"
		return 1
	fi
	# 升级清理：拆除旧版本“全部”档中可证明归属插件的 DoT/DoH 规则、DNSF 与集合。
	clean_legacy_dns_force
	# 复选框语义：0=关闭 / 1=默认（仅 UDP/53 劫持）。
	case "$ss_basic_dns_hijack" in
		1)
			echo_date 开启DNS劫持功能\(默认模式\)，防止DNS污染...
			if ! dns_hijack_default; then
				if clear_dns_hijack; then
					write_dns_runtime_state "fail" "失败：DNS劫持规则未完整建立，已撤销本次DNS劫持；代理继续运行"
				else
					write_dns_runtime_state "fail" "失败：DNS劫持规则写入及回滚失败，可能残留部分规则；请检查iptables"
				fi
				echo_date "DNS劫持规则提交失败，未发布开启状态；TCP/UDP代理继续运行。"
				return 1
			fi
			write_dns_runtime_state "default" "默认：只把 LAN 的 UDP/53 劫持到本机dnsmasq（挡不住 DoH/DoT）"
			;;
		*)
			echo_date DNS劫持功能未开启，建议开启！
			write_dns_runtime_state "off" "关闭：不劫持，客户端可自定义DNS（黑白名单域名可能因此失效）"
			;;
	esac
	return 0
}
# -----------------------------------nat part end--------------------------------------------------------

restart_dnsmasq(){
	# Restart dnsmasq
	echo_date 重启dnsmasq服务...
	service restart_dnsmasq 8>&- >/dev/null 2>&1
}

load_module(){
	xt=`lsmod | grep xt_set`
	OS=$(uname -r)
	if [ -f /lib/modules/${OS}/kernel/net/netfilter/xt_set.ko ] && [ -z "$xt" ];then
		echo_date "加载xt_set.ko内核模块！"
		insmod /lib/modules/${OS}/kernel/net/netfilter/xt_set.ko
	fi
}

# write number into nvram with no commit
write_numbers(){
	local rules_dir="${SS_RULES_DIR:-/koolshare/ss/rules}"
	local stamp_file="${SS_RULES_NUMBERS_STAMP:-/tmp/ss_rules_numbers.md5}"
	local ver_md5="" prev_md5=""
	[ -r "$rules_dir/version" ] && ver_md5=$(ss_content_md5 < "$rules_dir/version" 2>/dev/null)
	[ -r "$stamp_file" ] && prev_md5=$(cat "$stamp_file" 2>/dev/null)
	if [ -n "$ver_md5" ] && [ "$ver_md5" = "$prev_md5" ] &&
		[ -n "$(nvram get ipset_numbers 2>/dev/null)" ] &&
		[ -n "$(nvram get chnroute_numbers 2>/dev/null)" ] &&
		[ -n "$(nvram get cdn_numbers 2>/dev/null)" ]; then
		return 0
	fi
	nvram set update_ipset="$(sed -n '1p' "$rules_dir/version" 2>/dev/null | cut -d '#' -f 1)"
	nvram set update_chnroute="$(sed -n '2p' "$rules_dir/version" 2>/dev/null | cut -d '#' -f 1)"
	nvram set update_cdn="$(sed -n '4p' "$rules_dir/version" 2>/dev/null | cut -d '#' -f 1)"
	nvram set ipset_numbers=$(grep -c ipset "$rules_dir/gfwlist.conf" 2>/dev/null)
	nvram set chnroute_numbers=$(grep -c . "$rules_dir/chnroute.txt" 2>/dev/null)
	nvram set cdn_numbers=$(grep -c . "$rules_dir/cdn.txt" 2>/dev/null)
	if [ -n "$ver_md5" ]; then
		(umask 077; printf '%s\n' "$ver_md5" > "$stamp_file.$$") && mv -f "$stamp_file.$$" "$stamp_file" 2>/dev/null || rm -f "$stamp_file.$$"
	fi
}

set_ulimit(){
	ulimit -n 16384
	echo 1 > /proc/sys/vm/overcommit_memory
}

remove_ss_reboot_job(){
	if [ -n "`cru l|grep ss_reboot`" ]; then
		echo_date 删除插件自动重启定时任务...
		#cru d ss_reboot >/dev/null 2>&1
		sed -i '/ss_reboot/d' /var/spool/cron/crontabs/* >/dev/null 2>&1
	fi
}

set_ss_reboot_job(){
	if [[ "${ss_reboot_check}" == "0" ]]; then
		remove_ss_reboot_job
	elif [[	"${ss_reboot_check}" ==	"1"	]];	then
		echo_date 设置每天${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru	a ss_reboot	${ss_basic_time_min} ${ss_basic_time_hour}"	* *	* /koolshare/ss/ssconfig.sh	restart"
	elif [[	"${ss_reboot_check}" ==	"2"	]];	then
		echo_date 设置每周${ss_basic_week}的${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru	a ss_reboot	${ss_basic_time_min} ${ss_basic_time_hour}"	* *	"${ss_basic_week}" /koolshare/ss/ssconfig.sh restart"
	elif [[	"${ss_reboot_check}" ==	"3"	]];	then
		echo_date 设置每月${ss_basic_day}日${ss_basic_time_hour}时${ss_basic_time_min}分重启插件...
		cru	a ss_reboot	${ss_basic_time_min} ${ss_basic_time_hour} ${ss_basic_day}"	* *	/koolshare/ss/ssconfig.sh restart"
	elif [[	"${ss_reboot_check}" ==	"4"	]];	then
		if [[ "${ss_basic_inter_pre}" == "1" ]]; then
			echo_date 设置每隔${ss_basic_inter_min}分钟重启插件...
			cru	a ss_reboot	"*/"${ss_basic_inter_min}" * * * * /koolshare/ss/ssconfig.sh restart"
		elif [[	"${ss_basic_inter_pre}"	== "2" ]]; then
			echo_date 设置每隔${ss_basic_inter_hour}小时重启插件...
			cru	a ss_reboot	"0 */"${ss_basic_inter_hour}" *	* *	/koolshare/ss/ssconfig.sh restart"
		elif [[	"${ss_basic_inter_pre}"	== "3" ]]; then
			echo_date 设置每隔${ss_basic_inter_day}天${ss_basic_inter_hour}小时${ss_basic_time_min}分钟重启插件...
			cru	a ss_reboot	${ss_basic_time_min} ${ss_basic_time_hour}"	*/"${ss_basic_inter_day} " * * /koolshare/ss/ssconfig.sh restart"
		fi
	elif [[	"${ss_reboot_check}" ==	"5"	]];	then
		check_custom_time=$(ss_config_get ss_basic_custom | base64_decode)
		echo_date 设置每天${check_custom_time}时的${ss_basic_time_min}分重启插件...
		cru	a ss_reboot	${ss_basic_time_min} ${check_custom_time}" * * * /koolshare/ss/ssconfig.sh restart"
	else
		remove_ss_reboot_job
	fi
}

remove_ss_trigger_job(){
	if [ -n "`cru l|grep ss_tri_check`" ]; then
		echo_date 删除插件触发重启定时任务...
		#cru d ss_tri_check >/dev/null 2>&1
		sed -i '/ss_tri_check/d' /var/spool/cron/crontabs/* >/dev/null 2>&1
	fi
}

set_ss_trigger_job(){
	if [ "$ss_basic_tri_reboot_time" == "0" ] || [ -z "$ss_basic_tri_reboot_time" ];then
		remove_ss_trigger_job
	else
		if [ "$ss_basic_tri_reboot_policy" == "1" ];then
			echo_date 设置每隔$ss_basic_tri_reboot_time分钟检查服务器IP地址，如果IP发生变化，则重启科学上网插件...
		else
			echo_date 设置每隔$ss_basic_tri_reboot_time分钟检查服务器IP地址，如果IP发生变化，则重启dnsmasq...
		fi
		cru d ss_tri_check  >/dev/null 2>&1
		cru a ss_tri_check "*/$ss_basic_tri_reboot_time * * * * /koolshare/scripts/ss_reboot_job.sh check_ip"
	fi
}

clear_traffic_stats(){
	local n=0
	SS_TRAFFIC_STATS_ACTIVE=0
	while [ "$n" -lt 16 ] && iptables -t mangle -D INPUT -j SHADOWSOCKS_STAT_IN >/dev/null 2>&1; do n=$((n + 1)); done
	n=0
	while [ "$n" -lt 16 ] && iptables -t mangle -D OUTPUT -j SHADOWSOCKS_STAT_OUT >/dev/null 2>&1; do n=$((n + 1)); done
	iptables -t mangle -F SHADOWSOCKS_STAT_IN >/dev/null 2>&1
	iptables -t mangle -X SHADOWSOCKS_STAT_IN >/dev/null 2>&1
	iptables -t mangle -F SHADOWSOCKS_STAT_OUT >/dev/null 2>&1
	iptables -t mangle -X SHADOWSOCKS_STAT_OUT >/dev/null 2>&1
	return 0
}

ss_stat_add_port_rules(){
	local ip="$1" proto="$2" port_spec="$3" old_ifs="$IFS" seg="" ipt_seg="" p1="" p2="" added=0
	if [ -z "$port_spec" ]; then
		iptables -t mangle -A SHADOWSOCKS_STAT_OUT -d "$ip" -p "$proto" -j RETURN >/dev/null 2>&1 || return 1
		iptables -t mangle -A SHADOWSOCKS_STAT_IN -s "$ip" -p "$proto" -j RETURN >/dev/null 2>&1 || return 1
		return 0
	fi
	IFS=,
	for seg in $port_spec; do
		IFS="$old_ifs"
		seg=$(printf '%s' "$seg" | tr -d ' 	')
		[ -n "$seg" ] || { IFS=,; continue; }
		ipt_seg=$(printf '%s' "$seg" | tr '-' ':')
		case "$ipt_seg" in
			*:*)
				p1=${ipt_seg%%:*}; p2=${ipt_seg#*:}
				case "$p1:$p2" in *[!0-9:]*|:*|*:) IFS="$old_ifs"; return 1 ;; esac
				[ "$p1" -ge 1 ] && [ "$p2" -le 65535 ] && [ "$p1" -le "$p2" ] || { IFS="$old_ifs"; return 1; }
				;;
			*)
				case "$ipt_seg" in ''|*[!0-9]*) IFS="$old_ifs"; return 1 ;; esac
				[ "$ipt_seg" -ge 1 ] && [ "$ipt_seg" -le 65535 ] || { IFS="$old_ifs"; return 1; }
				;;
		esac
		iptables -t mangle -A SHADOWSOCKS_STAT_OUT -d "$ip" -p "$proto" --dport "$ipt_seg" -j RETURN >/dev/null 2>&1 || { IFS="$old_ifs"; return 1; }
		iptables -t mangle -A SHADOWSOCKS_STAT_IN -s "$ip" -p "$proto" --sport "$ipt_seg" -j RETURN >/dev/null 2>&1 || { IFS="$old_ifs"; return 1; }
		added=1
		IFS=,
	done
	IFS="$old_ifs"
	[ "$added" = 1 ]
}

apply_traffic_stats(){
	local raw_ips="" unique_ips="" ip="" count=0 stat_protos="" stat_ports="" proto="" added=0
	clear_traffic_stats
	raw_ips="${ss_basic_server_ip:-} ${SS_SERVER_BOOTSTRAP_IPS:-}"
	for ip in $raw_ips; do
		case "$ip" in
			*[!0-9.]*|''|*..*|.*|*.) continue ;;
		esac
		printf '%s\n' "$ip" | awk -F . 'NF==4 {for(i=1;i<=4;i++) if($i !~ /^[0-9]+$/ || $i>255) exit 1; if($1>0 && $1<224) ok=1} END {exit !ok}' || continue
		case " $unique_ips " in *" $ip "*) continue ;; esac
		unique_ips="${unique_ips:+$unique_ips }$ip"
		count=$((count + 1))
		[ "$count" -ge 8 ] && break
	done
	[ -n "$unique_ips" ] || return 0
	case "$ss_basic_type:$ss_basic_trojan_binary" in
		4:Hysteria2)
			stat_protos="udp"
			stat_ports="${HY2_PROFILE_PORT:-$ss_basic_port}"
			;;
		3:*)
			stat_protos="tcp udp"
			if [ "$ss_basic_v2ray_use_json" = "1" ] && [ -r "$V2RAY_CONFIG_FILE" ] && type jq >/dev/null 2>&1; then
				stat_ports=$(jq -r '(.outbounds // [] | map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}) | (.settings.vnext[0].port // .settings.servers[0].port // .settings.port // empty)' "$V2RAY_CONFIG_FILE" 2>/dev/null)
			else
				stat_ports="$ss_basic_port"
			fi
			;;
		*)
			stat_protos="tcp udp"
			stat_ports="$ss_basic_port"
			;;
	esac
	if ! iptables -t mangle -N SHADOWSOCKS_STAT_OUT >/dev/null 2>&1 ||
		! iptables -t mangle -N SHADOWSOCKS_STAT_IN >/dev/null 2>&1; then
		clear_traffic_stats
		return 1
	fi
	for ip in $unique_ips; do
		for proto in $stat_protos; do
			if ! ss_stat_add_port_rules "$ip" "$proto" "$stat_ports"; then
				clear_traffic_stats
				return 1
			fi
			added=1
		done
	done
	if [ "$added" != 1 ] ||
		! iptables -t mangle -I OUTPUT 1 -j SHADOWSOCKS_STAT_OUT >/dev/null 2>&1 ||
		! iptables -t mangle -I INPUT 1 -j SHADOWSOCKS_STAT_IN >/dev/null 2>&1; then
		clear_traffic_stats
		return 1
	fi
	SS_TRAFFIC_STATS_ACTIVE=1
	return 0
}

load_nat(){
	nat_ready=$(iptables -t nat -L PREROUTING -v -n --line-numbers|grep -v PREROUTING|grep -v destination)
	i=120
	until [ -n "$nat_ready" ]
	do
		i=$(($i-1))
		if [ "$i" -lt 1 ];then
			echo_date "错误：不能正确加载nat规则!"
			close_in_five
		fi
		sleep 1
		nat_ready=$(iptables -t nat -L PREROUTING -v -n --line-numbers|grep -v PREROUTING|grep -v destination)
	done
	echo_date "加载nat规则!"
	#create_ipset
	if [ "$mangle" = "1" ] && [ "$(nvram get ctf_disable)" = "0" ]; then
		echo_date "提示：当前已启用 UDP TPROXY，但 Broadcom CTF 仍开启（ctf_disable=0）。硬件加速可能绕过透明代理。本次只提示，不修改 ctf_disable。"
	fi
	add_white_black_ip || return 1
	apply_nat_rules || return 1
	# DNS劫持是独立事务：失败状态必须保留，不能用关闭插件掩盖；TCP错误仍向上传播。
	chromecast || echo_date "警告：DNS劫持未就绪，请查看DNS运行状态；已建立的代理规则保持运行。"
	# 本次节点会话流量纯计数规则为可观测性附属项，失败不影响主代理。
	apply_traffic_stats || true
	return 0
}

ss_post_start(){
	# 在SS插件启动成功后触发脚本
	mkdir -p /koolshare/ss/postscripts && cd /koolshare/ss/postscripts
	for i in $(find ./ -name 'P*' | sort) ;
	do
		trap "" INT QUIT TSTP EXIT
		echo_date ------------- 【科学上网】 启动后触发脚本: $i -------------
		if [ -r "$i" ]; then
			"$i" start 8>&-
		fi
		echo_date ----------------- 触发脚本: $i 运行完毕 -----------------
	done
}

ss_pre_stop(){
	# 在SS插件关闭前触发脚本
	mkdir -p /koolshare/ss/postscripts && cd /koolshare/ss/postscripts
	for i in $(find ./ -name 'P*' | sort -r) ;
	do
		trap "" INT QUIT TSTP EXIT
		echo_date ------------- 【科学上网】 关闭前触发脚本: $i ------------
		if [ -r "$i" ]; then
			"$i" stop 8>&-
		fi
		echo_date ----------------- 触发脚本: $i 运行完毕 -----------------
	done
}

detect(){
	# 检测jffs2脚本是否开启，如果没有开启，将会影响插件的自启和DNS部分（dnsmasq.postconf）
	if [ "`nvram get jffs2_scripts`" != "1" ];then
		echo_date "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
		echo_date "+     发现你未开启Enable JFFS custom scripts and configs选项！     +"
		echo_date "+    【软件中心】和【科学上网】插件都需要此项开启才能正常使用！！         +"
		echo_date "+     请前往【系统管理】- 【系统设置】去开启，并重启路由器后重试！！      +"
		echo_date "+++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++++"
		close_in_five
	fi
	
	# 检测是否在lan设置中是否自定义过dns,如果有给干掉
	if [ -n "`nvram get dhcp_dns1_x`" ];then
		nvram unset dhcp_dns1_x
		nvram commit
	fi
	if [ -n "`nvram get dhcp_dns2_x`" ];then
		nvram unset dhcp_dns2_x
		nvram commit
	fi
}

mount_dnsmasq(){
	# bind mount不影响运行中的进程，无需killall，换血由随后的service restart_dnsmasq完成。
	# 挂载前用fastlookup试析当前配置(--test)，不兼容则保留原版，避免替换后dnsmasq起不来断DNS。
	if ! /koolshare/bin/dnsmasq --test -C /etc/dnsmasq.conf >/dev/null 2>&1;then
		echo_date "【dnsmasq替换】：dnsmasq-fastlookup与当前dnsmasq配置不兼容，取消替换，继续使用原版dnsmasq！"
		return 1
	fi
	mount --bind /koolshare/bin/dnsmasq /usr/sbin/dnsmasq
}

umount_dnsmasq(){
	# 惰性卸载(-l)：运行中的进程不受影响，由随后的restart换回原版；循环清理可能叠加的多层挂载
	local umnt_i=0
	while mount | grep -q " on /usr/sbin/dnsmasq ";do
		umount -l /usr/sbin/dnsmasq 2>/dev/null || { killall dnsmasq >/dev/null 2>&1; umount /usr/sbin/dnsmasq >/dev/null 2>&1; }
		umnt_i=$((umnt_i + 1))
		[ "$umnt_i" -ge 5 ] && break
	done
}


mount_dnsmasq_now(){
	# 精确匹配挂载点，避免其它含"dnsmasq"字样的无关挂载(如别的插件bind的dnsmasq.conf)造成误判
	MOUNTED=$(mount | grep " on /usr/sbin/dnsmasq ")
	case $ss_basic_dnsmasq_fastlookup in
	0)
		if [ -n "$MOUNTED" ];then
			echo_date "【dnsmasq替换】：从dnsmasq-fastlookup切换为原版dnsmasq"
			umount_dnsmasq
		fi
		;;
	1|3)
		if [ -n "$MOUNTED" ];then
			echo_date "【dnsmasq替换】：dnsmasq-fastlookup已经替换过了！"
		else
			echo_date "【dnsmasq替换】：用dnsmasq-fastlookup替换原版dnsmasq！"
			mount_dnsmasq
		fi
		;;
	2)
		if [ -L "/jffs/configs/dnsmasq.d/cdn.conf" ];then
			if [ -z "$MOUNTED" ];then
				echo_date "【dnsmasq替换】：检测到cdn.conf，用dnsmasq-fastlookup替换原版dnsmasq！"
				mount_dnsmasq
			fi
		else
			if [ -n "$MOUNTED" ];then
				echo_date "【dnsmasq替换】：没有检测到cdn.conf，从dnsmasq-fastlookup切换为原版dnsmasq"
				umount_dnsmasq
			else
				echo_date "【dnsmasq替换】：没有检测到cdn.conf，不替换dnsmasq-fastlookup"
			fi
		fi
		;;
	esac
}

umount_dnsmasq_now(){
	MOUNTED=$(mount | grep " on /usr/sbin/dnsmasq ")
	case $ss_basic_dnsmasq_fastlookup in
	0|1|2)
		if [ -n "$MOUNTED" ];then
			echo_date "【dnsmasq替换】：从dnsmasq-fastlookup切换为原版dnsmasq"
			umount_dnsmasq
		fi
		;;
	3)
		if [ -n "$MOUNTED" ];then
			echo_date "【dnsmasq替换】：dnsmasq-fastlookup已经替换过了，插件关闭后保持替换！"
		else
			echo_date "【dnsmasq替换】：用dnsmasq-fastlookup替换原版dnsmasq！且插件关闭后保持替换！"
			mount_dnsmasq
		fi
		;;
	esac
}

ss_stage_begin(){
	local rest
	read -r SS_STAGE_START rest < /proc/uptime || return 0
	SS_STAGE_START=${SS_STAGE_START%.*}
	SS_STAGE_PREV=$SS_STAGE_START
}

ss_stage_elapsed(){
	local now rest
	[ -n "$SS_STAGE_START" ] && read -r now rest < /proc/uptime || return 0
	now=${now%.*}
	echo_date "阶段耗时：$1 $((now - SS_STAGE_PREV)) 秒，累计 $((now - SS_STAGE_START)) 秒。"
	SS_STAGE_PREV=$now
}

disable_ss(){
	ss_stage_begin
	dbus remove ss_runtime_exit_generation >/dev/null 2>&1
	dbus remove ss_runtime_exit_report >/dev/null 2>&1
	dbus remove ss_runtime_exit_meta >/dev/null 2>&1
	dbus remove ss_runtime_exit_snapshot >/dev/null 2>&1
	dbus remove ss_runtime_core_snapshot >/dev/null 2>&1
	dbus remove ss_runtime_dns_mode >/dev/null 2>&1
	dbus remove ss_runtime_quic_state >/dev/null 2>&1
	dbus remove ss_runtime_quic_policy >/dev/null 2>&1
	dbus remove ss_runtime_quic_meta >/dev/null 2>&1
	rm -f "${SS_QUIC_OWNER_FILE:-/tmp/ss_quic_probe.owner}" "${SS_CORE_META_FILE:-/tmp/ss_core_meta.owner}" >/dev/null 2>&1
	echo_date ======================= 梅林固件 - 【科学上网】 ========================
	echo_date
	echo_date ------------------------- 关闭【科学上网】 -----------------------------
	if [ "$(nvram get ss_mode)" != 0 ]; then nvram set ss_mode=0 && nvram commit; fi
	dbus set dns2socks=0
	dbus remove ss_basic_server_ip
	kill_process
	remove_ss_trigger_job
	remove_ss_reboot_job
	restore_conf
	# 先清空劫持/转发规则再动dnsmasq：若先卸载重启dnsmasq，DNS劫持规则仍把全网:53指向
	# 换血中的本机dnsmasq，会造成关闭插件瞬间的DNS中断窗口。
	if ! flush_nat; then
		echo_date "旧防火墙保护未能完整清理，保留过渡保护；请排除规则冲突后再次关闭。"
		return 1
	fi
	if [ "${SS_APPLY_IN_PROGRESS:-0}" != 1 ] && ! ss_firewall_hold_end; then
		echo_date "过渡防火墙保护未能完整清理；请修复冲突后再次关闭。"
		return 1
	fi
	ss_stage_elapsed "关闭进程与撤销路由"
	umount_dnsmasq_now
	restart_dnsmasq
	kill_cron_job
	ss_udp_state_publish_stop "disabled" "插件未启用" "off" "插件未启用" "disabled"
	dbus remove ss_runtime_active_node >/dev/null 2>&1
	dbus set ss_runtime_dns_state="off" >/dev/null 2>&1
	dbus set ss_runtime_dns_text="插件未启用" >/dev/null 2>&1
	dbus set ss_runtime_dns_query_state="off" >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_time >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_source >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_reason >/dev/null 2>&1
	dbus remove ss_runtime_dns_snapshot >/dev/null 2>&1
	dbus remove ss_runtime_dns_mode >/dev/null 2>&1
	dbus remove ss_runtime_core_snapshot >/dev/null 2>&1
	rm -f "${SS_DNS_RECHECK_STAMP:-/tmp/ss_dns_recheck.last}" "${SS_CORE_META_FILE:-/tmp/ss_core_meta.owner}" >/dev/null 2>&1
	# fastlookup 状态也要复位：上面已经卸载，界面不能继续显示已挂载。
	dbus set ss_runtime_dns_fastlookup="off" >/dev/null 2>&1
	ss_stage_elapsed "恢复 DNS 与停止任务"
	echo_date ------------------------ 【科学上网】已关闭 ----------------------------
}

is_retired_node_selected(){
	[ "$ss_basic_type" == "2" ] || is_retired_haproxy_node || is_retired_xray_aggregate_node
}

# 无副作用前置预检：在停掉现有核心与撤销防火墙前校验新候选配置，
# 坏配置直接中止切换并保持当前在线代理不中断；通过时复用同一 MD5 缓存。
ss_precheck_candidate_config(){
	local cand_dir="" cand_raw="" cand_cfg="" socks_port=23456 dns_port=""
	local ss_basic_server="${SS_CONFIG_SERVER_ORIGINAL:-$ss_basic_server}" rc=0 sni=""
	local cand_sni="${ss_basic_trojan_sni:-}" hy2_node="" hy2_srv=""
	if [ "$ss_basic_type" = "4" ] && [ "$ss_basic_trojan_binary" = "Hysteria2" ]; then
		if [ "${SS_CONFIG_FROZEN:-}" = 1 ] && type ss_hy2_snapshot_get >/dev/null 2>&1; then
			hy2_node=$(ss_hy2_snapshot_get ssconf_basic_node "$SS_CONFIG_SNAPSHOT")
			if ss_hy2_valid_node "$hy2_node" && [ "$hy2_node" != "0" ]; then
				hy2_srv=$(ss_hy2_snapshot_get "ssconf_basic_server_${hy2_node}" "$SS_CONFIG_SNAPSHOT")
				[ -n "$hy2_srv" ] && ss_basic_server="$hy2_srv"
				cand_sni=$(ss_hy2_snapshot_get "ssconf_basic_trojan_sni_${hy2_node}" "$SS_CONFIG_SNAPSHOT")
			fi
		elif type ss_hy2_current_node >/dev/null 2>&1 && type dbus >/dev/null 2>&1; then
			hy2_node=$(ss_hy2_current_node)
			if [ "$hy2_node" != "0" ] && [ "$(dbus get "ssconf_basic_trojan_binary_${hy2_node}")" = "Hysteria2" ]; then
				hy2_srv=$(dbus get "ssconf_basic_server_${hy2_node}")
				[ -n "$hy2_srv" ] && ss_basic_server="$hy2_srv"
				cand_sni=$(dbus get "ssconf_basic_trojan_sni_${hy2_node}")
			fi
		fi
	fi
	if type ss_reject_ipv6_server >/dev/null 2>&1 && ! ss_reject_ipv6_server "$ss_basic_server"; then
		echo_date "！！！新配置前置预检未通过，已保留当前运行中的代理与防火墙规则，未执行切换。"
		return 1
	fi
	case "$ss_basic_type:$ss_basic_trojan_binary:$SS2022:$ss_basic_v2ray_use_json" in
		3:*:Y:*|3:*:*:0|3:*:*:1|4:Trojan:*:*|4:Trojan-Go:*:*) ;;
		4:Hysteria2:*:*|4:AnyTLS:*:*)
			if type ss_xray_trim >/dev/null 2>&1; then
				sni=$(ss_xray_trim "$cand_sni")
			else
				sni=$(printf '%s' "$cand_sni" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')
			fi
			if [ -z "$sni" ]; then
				echo_date "${ss_basic_trojan_binary} 需要填写 SNI，不能为空。"
				echo_date "！！！新配置前置预检未通过，已保留当前运行中的代理与防火墙规则，未执行切换。"
				return 1
			fi
			return 0 ;;
		*) return 0 ;;
	esac
	cand_dir=$(ss_private_dir /tmp/ss-precheck) || {
		echo_date "！！！无法创建预检临时目录，已保留当前运行中的代理与防火墙规则，未执行切换。"
		return 1
	}
	cand_raw="$cand_dir/raw.json"
	cand_cfg="$cand_dir/v2ray.json"
	if [ "$ss_basic_type" = "3" ] && [ "$SS2022" = "Y" ]; then
		ss_xray_write_manual shadowsocks "$cand_cfg" 23456 1 "$mangle" "" && ss_xray_test_config "$cand_cfg" || rc=1
	elif [ "$ss_basic_type" = "3" ] && [ "$ss_basic_v2ray_use_json" = "0" ]; then
		if [ "$ss_foreign_dns" = "7" ]; then socks_port=""; dns_port="$DNSF_PORT"; fi
		ss_xray_write_manual "$ss_basic_v2ray_protocol" "$cand_cfg" "$socks_port" 1 "$mangle" "$dns_port" "${SS_QUIC_AUTO_ACTIVE:-0}" "$SS_QUIC_PROBE_PORT1" "$SS_QUIC_PROBE_PORT2" && ss_xray_test_config "$cand_cfg" || rc=1
	elif [ "$ss_basic_type" = "3" ] && [ "$ss_basic_v2ray_use_json" = "1" ]; then
		if printf '%s' "$ss_basic_v2ray_json" | base64_decode > "$cand_raw" && ss_xray_assemble_custom "$cand_raw" "$cand_cfg"; then
			ss_xray_test_config "$cand_cfg" || rc=1
		else
			rc=1
		fi
	elif [ "$ss_basic_type" = "4" ] && [ "$ss_basic_trojan_binary" = "Trojan" ]; then
		ss_xray_write_manual trojan "$cand_cfg" 23456 1 "$mangle" "" && ss_xray_test_config "$cand_cfg" || rc=1
	elif [ "$ss_basic_type" = "4" ] && [ "$ss_basic_trojan_binary" = "Trojan-Go" ]; then
		ss_xray_write_manual trojan-go "$cand_cfg" 23456 1 "$mangle" "" && ss_xray_test_config "$cand_cfg" || rc=1
	fi
	rm -rf "$cand_dir"
	if [ "$rc" != "0" ]; then
		echo_date "！！！新配置前置预检未通过，已保留当前运行中的代理与防火墙规则，未执行切换。"
		return 1
	fi
	return 0
}

apply_ss(){
	HY2_APPLY_PROFILE=""
	SS_DNS_SOCKS_READY=0
	SS_TRAFFIC_STATS_ACTIVE=0
	SS_XRAY_BIN_MD5_CACHE=1
	SS_XRAY_BIN_MD5_PATH=""
	SS_XRAY_BIN_MD5_VAL=""
	[ -n "$SS_STAGE_START" ] || ss_stage_begin
	# now stop first
	echo_date ======================= 梅林固件 - 【科学上网】 ========================
	echo_date
	echo_date ------------------------- 启动【科学上网】 -----------------------------
	if ! is_retired_node_selected; then
		if ! ss_precheck_candidate_config; then
			SS_START_ABORTED=1
			SS_XRAY_BIN_MD5_CACHE=0
			echo_date ------------------------ 【科学上网】 未切换 ------------------------
			return 1
		fi
	fi
	if ! ss_firewall_hold_begin; then
		SS_START_ABORTED=1
		SS_XRAY_BIN_MD5_CACHE=0
		echo_date "无法冻结当前防火墙保护，已保留旧核心和规则，未执行切换。"
		return 1
	fi
	SS_APPLY_IN_PROGRESS=1
	dbus remove ss_runtime_exit_generation >/dev/null 2>&1
	dbus remove ss_runtime_exit_report >/dev/null 2>&1
	dbus remove ss_runtime_exit_meta >/dev/null 2>&1
	dbus remove ss_runtime_exit_snapshot >/dev/null 2>&1
	dbus remove ss_runtime_core_snapshot >/dev/null 2>&1
	dbus remove ss_runtime_dns_mode >/dev/null 2>&1
	dbus remove ss_runtime_quic_state >/dev/null 2>&1
	dbus remove ss_runtime_quic_policy >/dev/null 2>&1
	dbus remove ss_runtime_quic_meta >/dev/null 2>&1
	rm -f "${SS_QUIC_OWNER_FILE:-/tmp/ss_quic_probe.owner}" "${SS_CORE_META_FILE:-/tmp/ss_core_meta.owner}" >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_state >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_time >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_source >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_reason >/dev/null 2>&1
	dbus remove ss_runtime_dns_snapshot >/dev/null 2>&1
	rm -f "${SS_DNS_RECHECK_STAMP:-/tmp/ss_dns_recheck.last}" >/dev/null 2>&1
	ss_udp_state_mark_rebuilding
	ss_pre_stop
	if [ "$(nvram get ss_mode)" != 0 ]; then nvram set ss_mode=0 && nvram commit; fi
	dbus set dns2socks=0
	kill_process
	remove_ss_trigger_job
	remove_ss_reboot_job
	restore_conf
	# 退役节点在生成 DNS 配置和代理规则前停止，避免指向已移除的进程。
	local retired_node_reason=""
	if [ "$ss_basic_type" == "2" ];then
		retired_node_reason="koolgame节点已不再支持"
	elif is_retired_haproxy_node;then
		retired_node_reason="HAProxy负载均衡节点已不再支持"
	elif is_retired_xray_aggregate_node;then
		retired_node_reason="Xray本地聚合节点已不再支持"
	fi
	if [ -n "$retired_node_reason" ];then
		echo_date "！！！$retired_node_reason，请改选普通节点。"
		echo_date "！！！为避免流量送入失效配置或不存在的进程，已跳过全部启动与规则下发。"
		echo_date "！！！请到【节点设置】改选SS/V2Ray/Xray/Trojan/Hysteria2/AnyTLS等其它类型节点后重新应用。"
		flush_nat || { SS_PRESERVE_FIREWALL_ON_ERROR=1; close_in_five; }
		if ss_firewall_hold_is_active && ! ss_firewall_hold_end; then
			echo_date "过渡防火墙保护未能完整清理；请修复冲突后再次关闭或重新应用。"
			SS_START_ABORTED=1
			SS_XRAY_BIN_MD5_CACHE=0
			return 1
		fi
		SS_APPLY_IN_PROGRESS=0
		umount_dnsmasq_now
		restart_dnsmasq
		kill_cron_job
		echo_date "！！！已清理插件规则并恢复DNS配置，本次未启用代理。"
		ss_udp_state_publish_stop "disabled" "插件未启动：$retired_node_reason" "fail" "插件未启动：$retired_node_reason，请改选普通节点" "retired"
		dbus remove ss_runtime_active_node >/dev/null 2>&1
		dbus set ss_runtime_dns_state="off" >/dev/null 2>&1
		dbus set ss_runtime_dns_text="插件未启动：$retired_node_reason" >/dev/null 2>&1
		dbus set ss_runtime_dns_query_state="off" >/dev/null 2>&1
		dbus remove ss_runtime_dns_query_time >/dev/null 2>&1
		dbus remove ss_runtime_dns_query_source >/dev/null 2>&1
		dbus remove ss_runtime_dns_query_reason >/dev/null 2>&1
		dbus remove ss_runtime_dns_snapshot >/dev/null 2>&1
		dbus remove ss_runtime_dns_mode >/dev/null 2>&1
		dbus remove ss_runtime_core_snapshot >/dev/null 2>&1
		SS_START_ABORTED=1
		SS_XRAY_BIN_MD5_CACHE=0
		echo_date ------------------------ 【科学上网】 未启动 ------------------------
		return 1
	fi
	# A running stock resolver needs no intermediate reload on a clean start.
	# Restart after removing any prior plugin configuration, or when dnsmasq is down.
	if [ "${SS_DNS_CONFIG_REMOVED:-1}" = 1 ] || ! pidof dnsmasq >/dev/null 2>&1; then
		restart_dnsmasq || close_in_five
	fi
	flush_nat keep_chnroute || { SS_PRESERVE_FIREWALL_ON_ERROR=1; close_in_five; }
	kill_cron_job
	ss_stage_elapsed "清理旧进程、DNS 与路由规则"
	#echo_date ------------------------ 【科学上网】已关闭 ----------------------------
	# start
	#echo_date ------------------------- 启动 【科学上网】 ----------------------------
	detect
	if [ "$ss_basic_type" = 4 ] && [ "$ss_basic_trojan_binary" = Hysteria2 ]; then
		hy2_prepare_current_profile || close_in_five
		HY2_APPLY_PROFILE=1
		# 解析DNS和生成核心配置使用同一节点快照；解析器可修改本地server为IP。
		ss_basic_server="$HY2_PROFILE_SERVER"
		SS_CONFIG_SERVER_ORIGINAL="$HY2_PROFILE_SERVER"
		ss_basic_port="$HY2_PROFILE_PORT"
		ss_basic_password="$HY2_PROFILE_PASSWORD"
		ss_basic_trojan_sni="$HY2_PROFILE_SNI"
		ss_basic_allowinsecure="$HY2_PROFILE_INSECURE"
	fi
	resolv_server_ip || close_in_five
	ss_stage_elapsed "节点配置与解析"
	load_module
	create_ipset || close_in_five
	create_dnsmasq_conf || close_in_five
	ss_stage_elapsed "ipset 与 DNS 配置"
	# Every restart compiles the same snapshot, including WAN/firewall restarts.
	# Cached JSON may otherwise retain a different node, DNS mode or UDP listener.
	case "$ss_basic_type:$ss_basic_trojan_binary" in
		0:*|1:*) create_ss_json || close_in_five ;;
		3:*)
			if [ "$SS2022" = Y ]; then create_ss2022_json || close_in_five
			else create_v2ray_json || close_in_five; fi ;;
		4:Trojan) create_trojan_json || close_in_five ;;
		4:Trojan-Go) create_trojango_json || close_in_five ;;
		4:Hysteria2) create_hy2_json || close_in_five ;;
		5:*) create_naive_json || close_in_five ;;
	esac
	[ "$ss_basic_type" == "0" ] || [ "$ss_basic_type" == "1" ] && start_ss_redir
	[ "$ss_basic_type" == "3" ] || [ "$ss_basic_type" == "4" -a "$ss_basic_trojan_binary" == "Trojan" ] && start_xray_core
	[ "$ss_basic_type" == "4" -a "$ss_basic_trojan_binary" == "Trojan-Go" ] && start_trojango
	[ "$ss_basic_type" == "5" ] && start_naiveproxy
	[ "$ss_basic_type" == "4" -a "$ss_basic_trojan_binary" == "Hysteria2" ] && start_hy2
	[ "$ss_basic_type" == "4" -a "$ss_basic_trojan_binary" == "AnyTLS" ] && start_anytls
	ss_stage_elapsed "核心配置与监听就绪"
	# type=2(koolgame)已在函数开头熔断返回，此处无需再排除；原版跳过start_dns是因为
	# koolgame进程自带7913 dns2ss，本分支既无该进程也不该走到这里。
	start_dns || close_in_five
	# dnsmasq替换(fastlookup)：bind mount不影响运行中的进程，由紧随的restart_dnsmasq完成换血；
	# 放在create_dnsmasq_conf之后、load_nat之前，重启后即为最终形态。
	mount_dnsmasq_now
	restart_dnsmasq || close_in_five
	ss_stage_elapsed "DNS 进程与 dnsmasq 重载"
	#===load nat start===
	load_nat || close_in_five
	if ! ss_firewall_hold_end; then
		# 新核心与新规则已接管，保留分支下仍同步当前运行身份，避免界面滞留在旧节点。
		dbus set "ss_runtime_config_revision=$SS_CONFIG_REVISION" >/dev/null 2>&1
		dbus set "ss_runtime_active_node=${ssconf_basic_node:-0}" >/dev/null 2>&1
		SS_PRESERVE_FIREWALL_ON_ERROR=1
		close_in_five
	fi
	SS_APPLY_IN_PROGRESS=0
	ss_stage_elapsed "名单预解析与防火墙"
	#===load nat end===
	dbus set "ss_runtime_config_revision=$SS_CONFIG_REVISION" >/dev/null 2>&1
	dbus set "ss_runtime_active_node=${ssconf_basic_node:-0}" >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_state >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_time >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_source >/dev/null 2>&1
	dbus remove ss_runtime_dns_query_reason >/dev/null 2>&1
	dbus remove ss_runtime_dns_snapshot >/dev/null 2>&1
	rm -f "${SS_DNS_RECHECK_STAMP:-/tmp/ss_dns_recheck.last}" >/dev/null 2>&1
	auto_start
	write_cron_job
	set_ss_reboot_job
	set_ss_trigger_job
	# post-start
	ss_post_start
	# Publish a fresh generation after the new rules and listeners are live. The
	# network requests run outside the apply lock and the command log.
	local exit_generation="$(date +%s)-$$" quic_owner_ok=0 qnow="" q_up=0
	ss_publish_exit_owner "$exit_generation"
	ss_publish_core_meta "$exit_generation"
	if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
		if ss_publish_quic_owner "$exit_generation" "$SS_CONFIG_REVISION" || ss_publish_quic_owner "$exit_generation" "$SS_CONFIG_REVISION"; then
			quic_owner_ok=1
		fi
	else
		ss_publish_quic_owner "$exit_generation" "$SS_CONFIG_REVISION" >/dev/null 2>&1 || :
	fi
	q_up=$(cut -d. -f1 /proc/uptime 2>/dev/null)
	case "$q_up" in ''|*[!0-9]*) q_up=0 ;; esac
	if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ]; then
		qnow=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
		if [ "$quic_owner_ok" = "1" ]; then
			dbus set ss_runtime_quic_policy="prefer_tcp" >/dev/null 2>&1
			dbus set ss_runtime_quic_state="pending" >/dev/null 2>&1
			dbus set ss_runtime_quic_meta="gen=$exit_generation rev=$SS_CONFIG_REVISION state=pending policy=prefer_tcp reason=init time=$qnow sample_up=$q_up fail=0 pass=0 degraded=0 ok_up=0" >/dev/null 2>&1
		else
			echo_date "警告：QUIC 探针所有权文件发布失败，自动探测暂不可用，当前保持优先 TCP（可重新应用配置恢复）。"
			dbus set ss_runtime_quic_policy="prefer_tcp" >/dev/null 2>&1
			dbus set ss_runtime_quic_state="probe_error" >/dev/null 2>&1
			dbus set ss_runtime_quic_meta="gen=$exit_generation rev=$SS_CONFIG_REVISION state=probe_error policy=prefer_tcp target=owner ver=0 code=0 ms=0 reason=owner_publish_failed time=$qnow sample_up=$q_up fail=0 pass=0 degraded=0 ok_up=0" >/dev/null 2>&1
		fi
	elif [ "${ss_basic_quic_auto:-0}" = "1" ]; then
		dbus set ss_runtime_quic_policy="unavailable" >/dev/null 2>&1
		dbus set ss_runtime_quic_state="unsupported" >/dev/null 2>&1
		dbus set ss_runtime_quic_meta="gen=$exit_generation rev=$SS_CONFIG_REVISION state=unsupported policy=unavailable reason=${SS_QUIC_AUTO_REASON:-not_applicable}" >/dev/null 2>&1
	else
		dbus set ss_runtime_quic_policy="off" >/dev/null 2>&1
		dbus set ss_runtime_quic_state="off" >/dev/null 2>&1
		dbus remove ss_runtime_quic_meta >/dev/null 2>&1
	fi
	if dbus set "ss_runtime_exit_generation=$exit_generation"; then
		sh /koolshare/scripts/ss_exit_ip.sh "$exit_generation" 8>&- </dev/null >/dev/null 2>&1 &
		# DNS 实测放在后台异步运行，避免代理冷握手或高延迟链路阻塞启停主流程；
		# 带当前 revision + generation 校验，确保旧启动或同配置二次重启不会覆盖新状态。
		ss_dns_verify_runtime "$SS_CONFIG_REVISION" "$exit_generation" 8>&- </dev/null >/dev/null 2>&1 &
		if [ "${SS_QUIC_AUTO_ACTIVE:-0}" = "1" ] && [ "$mangle" = "1" ] && [ "$quic_owner_ok" = "1" ]; then
			sh /koolshare/scripts/ss_quic_probe.sh "$exit_generation" 8>&- </dev/null >/dev/null 2>&1 &
		fi
	fi
	ss_stage_elapsed "启动项与后置脚本"
	HY2_APPLY_PROFILE=""
	SS_XRAY_BIN_MD5_CACHE=0
	echo_date ------------------------ 【科学上网】 启动完毕 ------------------------
}

# for debug
get_status(){
	echo_date 
	echo_date =========================================================
	echo_date "PID of this script: $$"
	echo_date "PPID of this script: $PPID"
	echo_date ========== 本脚本的PID ==========
	ps|grep $$|grep -v grep
	echo_date ========== 本脚本的PPID ==========
	ps|grep $PPID|grep -v grep
	echo_date ========== 所有运行中的shell ==========
	ps|grep "\.sh"|grep -v grep
	echo_date ------------------------------------

	WAN_ACTION=`ps|grep /jffs/scripts/wan-start|grep -v grep`
	NAT_ACTION=`ps|grep /jffs/scripts/nat-start|grep -v grep`
	WEB_ACTION=`ps|grep "ss_config.sh"|grep -v grep`
	[ -n "$WAN_ACTION" ] && echo_date 路由器开机触发koolss重启！
	[ -n "$NAT_ACTION" ] && echo_date 路由器防火墙触发koolss重启！
	[ -n "$WEB_ACTION" ] && echo_date WEB提交操作触发koolss重启！
	
	iptables -nvL PREROUTING -t nat
	iptables -nvL OUTPUT -t nat
	iptables -nvL SHADOWSOCKS -t nat
	iptables -nvL SHADOWSOCKS_EXT -t nat
	iptables -nvL SHADOWSOCKS_GFW -t nat
	iptables -nvL SHADOWSOCKS_CHN -t nat
	iptables -nvL SHADOWSOCKS_GAM -t nat
	iptables -nvL SHADOWSOCKS_GLO -t nat
}

# =========================================================================

trap 'unset_lock' EXIT
case $ACTION in
start)
	set_lock
	SS_START_STATUS=0
	if [ "$ss_basic_enable" == "1" ];then
		logger "[软件中心]: 启动科学上网插件！"
		set_ulimit >> "$LOG_FILE"
		apply_ss >> "$LOG_FILE"
		SS_START_STATUS=$?
		write_numbers >> "$LOG_FILE"
	else
		logger "[软件中心]: 科学上网插件未开启，不启动！"
	fi
	#get_status >> /tmp/ss_start.txt
	unset_lock
	exit "$SS_START_STATUS"
	;;
stop)
	set_lock
	ss_pre_stop
	disable_ss
	SS_STOP_STATUS=$?
	echo_date
	if [ "$SS_STOP_STATUS" = 0 ]; then
		echo_date 你已经成功关闭shadowsocks服务~
		echo_date See you again!
	else
		echo_date "停止未完成，现有防火墙保护与恢复文件已保留，请排除冲突后重试。"
	fi
	echo_date
	echo_date ======================= 梅林固件 - 【科学上网】 ========================
	#get_status >> /tmp/ss_start.txt
	unset_lock
	exit "$SS_STOP_STATUS"
	;;
restart)
	set_lock
	SS_START_STATUS=0
	if [ "$ss_basic_enable" = 1 ]; then
		set_ulimit
		apply_ss
		SS_START_STATUS=$?
		write_numbers
	else
		ss_pre_stop
		disable_ss
		SS_START_STATUS=$?
	fi
	ss_clear_consumed_apply_record
	echo_date
	[ "$SS_START_STATUS" == "0" ] && echo_date "Across the Great Wall we can reach every corner in the world!"
	echo_date
	echo_date ======================= 梅林固件 - 【科学上网】 ========================
	#get_status >> /tmp/ss_start.txt
	unset_lock
	exit "$SS_START_STATUS"
	;;
flush_nat)
	set_lock
	flush_nat
	SS_FLUSH_STATUS=$?
	unset_lock
	exit "$SS_FLUSH_STATUS"
	;;
*)
	set_lock
	SS_START_STATUS=0
	if [ "$ss_basic_enable" == "1" ];then
		set_ulimit
		apply_ss
		SS_START_STATUS=$?
		write_numbers
	fi
	#get_status >> /tmp/ss_start.txt
	unset_lock
	exit "$SS_START_STATUS"
	;;
esac
