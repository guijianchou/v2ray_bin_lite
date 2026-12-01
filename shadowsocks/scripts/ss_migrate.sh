#!/bin/sh
# 安装、卸载和配置恢复共用的定向迁移；不改写节点内容。

ss_link_points_to(){
	local link="$1" expected="$2" target target_dir expected_dir
	[ -L "$link" ] || return 1
	target=$(readlink "$link") || return 1
	case "$target" in
		/*) ;;
		*) target="$(dirname "$link")/$target" ;;
	esac
	# 只解析父目录，目标文件已删除的软链也能识别；同时支持 /koolshare 本身是软链。
	target_dir=$(cd "$(dirname "$target")" 2>/dev/null && pwd -P) || return 1
	expected_dir=$(cd "$(dirname "$expected")" 2>/dev/null && pwd -P) || return 1
	[ "$target_dir/$(basename "$target")" = "$expected_dir/$(basename "$expected")" ]
}

ss_owned_alias(){
	local link="$1" root="$2" target
	case "$(basename "$link")" in
		rss-tunnel|base64|shuf|netstat|base64_decode)
			for target in rss-local koolbox base64_encode; do
				ss_link_points_to "$link" "$root/bin/$target" && return 0
			done
			;;
		S89Socks5.sh|S99socks5.sh)
			ss_link_points_to "$link" "$root/scripts/ss_socks5.sh" && return 0
			;;
	esac
	return 1
}

ss_remove_owned_links(){
	local root="$1" alias link
	for alias in rss-tunnel base64 shuf netstat base64_decode; do
		link="$root/bin/$alias"
		ss_owned_alias "$link" "$root" && rm -f "$link"
	done
	for alias in S89Socks5.sh S99socks5.sh; do
		link="$root/init.d/$alias"
		ss_owned_alias "$link" "$root" && rm -f "$link"
	done
	return 0
}

ss_install_owned_link(){
	local root="$1" link="$2" target="$3"
	if [ -L "$link" ]; then
		ss_owned_alias "$link" "$root" || return 0
		rm -f "$link" || return 1
	elif [ -e "$link" ]; then
		# 同名普通文件/目录属于未知来源，保留。
		return 0
	fi
	ln -s "$target" "$link"
}

ss_install_owned_links(){
	local root="$1" alias
	ss_install_owned_link "$root" "$root/bin/rss-tunnel" "$root/bin/rss-local" || return 1
	for alias in base64 shuf netstat; do
		ss_install_owned_link "$root" "$root/bin/$alias" "$root/bin/koolbox" || return 1
	done
	ss_install_owned_link "$root" "$root/bin/base64_decode" "$root/bin/base64_encode" || return 1
	ss_install_owned_link "$root" "$root/init.d/S99socks5.sh" "$root/scripts/ss_socks5.sh"
}

ss_remove_retired_node_options(){
	local suffix key index
	for suffix in ss_kcp_support ss_udp_support ss_kcp_opts ss_sskcp_server ss_sskcp_port \
		ss_ssudp_server ss_ssudp_port ss_ssudp_mtu ss_udp_opts use_kcp use_lb lbmode weight; do
		for key in $(dbus list "ssconf_basic_${suffix}_" | cut -d = -f 1); do
			case "$key" in ssconf_basic_${suffix}_*) ;; *) continue ;; esac
			index=${key#ssconf_basic_${suffix}_}
			case "$index" in ''|0*|*[!0-9]*) continue ;; esac
			dbus remove "$key" >/dev/null 2>&1
		done
	done
}

ss_remove_retired_subscription_jobs(){
	# 旧固件 cru 按任务名删除；只移除本插件已退役的节点订阅任务。
	command -v cru >/dev/null 2>&1 || return 0
	cru d ssnodeupdate >/dev/null 2>&1
}

ss_remove_retired_subscription_settings(){
	local key index legacy
	# 此开关也曾控制规则/核心/插件下载，迁移后保留这些现有更新的出口偏好。
	legacy=$(dbus get ss_basic_online_links_goss)
	case "$legacy" in
		0|1)
			if ! dbus list ss_basic_update_proxy | awk -F= '$1 == "ss_basic_update_proxy" {found=1} END {exit !found}'; then
				dbus set "ss_basic_update_proxy=$legacy" >/dev/null 2>&1 || return 1
				[ "$(dbus get ss_basic_update_proxy)" = "$legacy" ] || return 1
			fi
			;;
	esac
	for key in ss_online_action ss_online_links ss_base64_links \
		ssr_subscribe_mode ssr_subscribe_obfspara ssr_subscribe_obfspara_val \
		ss_basic_online_links_goss ss_basic_node_update ss_basic_node_update_day ss_basic_node_update_hr; do
		dbus remove "$key" >/dev/null 2>&1
	done
	for key in $(dbus list ss_online_group_ | cut -d = -f 1); do
		case "$key" in ss_online_group_*) ;; *) continue ;; esac
		index=${key#ss_online_group_}
		case "$index" in ''|0*|*[!0-9]*) continue ;; esac
		dbus remove "$key" >/dev/null 2>&1
	done
}

ss_remove_retired_settings(){
	local key
	ss_remove_retired_subscription_settings || return 1
	# Source 旧页面/生成器的明确字段；udp_sync、v2ray KCP传输、ss_lb_port仍保留。
	for key in \
		ss_basic_use_kcp ss_basic_kcp_conn ss_basic_kcp_encrypt ss_basic_kcp_extra \
		ss_basic_kcp_lport ss_basic_kcp_lserver ss_basic_kcp_method ss_basic_kcp_mode \
		ss_basic_kcp_mtu ss_basic_kcp_nocomp ss_basic_kcp_parameter ss_basic_kcp_password \
		ss_basic_kcp_port ss_basic_kcp_rcvwnd ss_basic_kcp_server ss_basic_kcp_sndwnd \
		ss_basic_udp_boost_enable ss_basic_udp_node ss_basic_udp_software \
		ss_basic_udp_upstream_mtu ss_basic_udp_upstream_mtu_value \
		ss_basic_udpv1_disable_filter ss_basic_udpv1_drop ss_basic_udpv1_duplicate_nu \
		ss_basic_udpv1_duplicate_time ss_basic_udpv1_jitter ss_basic_udpv1_lport \
		ss_basic_udpv1_lserver ss_basic_udpv1_mode ss_basic_udpv1_password \
		ss_basic_udpv1_report ss_basic_udpv1_rport ss_basic_udpv1_rserver \
		ss_basic_udpv2_disablechecksum ss_basic_udpv2_disableobscure ss_basic_udpv2_drop \
		ss_basic_udpv2_fec ss_basic_udpv2_interval ss_basic_udpv2_jitter \
		ss_basic_udpv2_lport ss_basic_udpv2_lserver ss_basic_udpv2_mode ss_basic_udpv2_mtu \
		ss_basic_udpv2_other ss_basic_udpv2_password ss_basic_udpv2_report \
		ss_basic_udpv2_rport ss_basic_udpv2_rserver ss_basic_udpv2_timeout \
		ss_basic_udp2raw_a ss_basic_udp2raw_authmode ss_basic_udp2raw_boost_enable \
		ss_basic_udp2raw_ciphermode ss_basic_udp2raw_keeprule ss_basic_udp2raw_lowerlevel \
		ss_basic_udp2raw_lport ss_basic_udp2raw_lserver ss_basic_udp2raw_other \
		ss_basic_udp2raw_password ss_basic_udp2raw_rawmode ss_basic_udp2raw_rport ss_basic_udp2raw_rserver \
		ss_lb_down ss_lb_enable ss_lb_heartbeat ss_lb_interval ss_lb_mode ss_lb_name \
		ss_lb_node ss_lb_passwd ss_lb_up ss_lb_weight \
		ss_basic_ss_kcp_support ss_basic_ss_udp_support ss_basic_ss_kcp_opts \
		ss_basic_ss_sskcp_server ss_basic_ss_sskcp_port ss_basic_ss_ssudp_server \
		ss_basic_ss_ssudp_port ss_basic_ss_ssudp_mtu ss_basic_ss_udp_opts \
		ss_basic_use_lb ss_basic_lbmode ss_basic_weight ss_kcp_node; do
		dbus remove "$key" >/dev/null 2>&1
	done
	ss_remove_retired_node_options
}
