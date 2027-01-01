#! /bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn
. /koolshare/scripts/ss_compat.sh
. /koolshare/scripts/ss_migrate.sh

TARGET_BIN=$(cat /koolshare/ss/binaries.list) || exit 1
[ -n "$TARGET_BIN" ] || exit 1
LEGACY_BIN="haproxy client_linux_arm5 koolgame pdu speederv1 speederv2 udp2raw"

if ! sh /koolshare/ss/ssconfig.sh stop; then
	echo_date "插件未能完整停止，卸载中止；保留防火墙恢复脚本和状态文件，请排除冲突后重试。"
	exit 1
fi
ss_remove_retired_subscription_jobs
sh /koolshare/scripts/ss_conf_remove.sh
sleep 1

# 如果dnsmasq是mounted状态，先恢复（精确匹配挂载点；惰性卸载不打断运行中的进程，由restart换血）
MOUNTED=$(mount | grep " on /usr/sbin/dnsmasq ")
if [ -n "$MOUNTED" ];then
	echo_date 恢复dnsmasq-fastlookup为原版dnsmasq
	umount -l /usr/sbin/dnsmasq 2>/dev/null || { killall dnsmasq >/dev/null 2>&1; umount /usr/sbin/dnsmasq >/dev/null 2>&1; }
	service restart_dnsmasq >/dev/null 2>&1
fi
LEGACY_BIN_DIR=$(cd /koolshare/bin 2>/dev/null && pwd -P)
for binary in $LEGACY_BIN; do
	[ -n "$LEGACY_BIN_DIR" ] || break
	for legacy_pid in $(pidof "$binary" 2>/dev/null); do
		case "$(readlink /proc/$legacy_pid/exe 2>/dev/null)" in
			"$LEGACY_BIN_DIR/$binary"|"$LEGACY_BIN_DIR/$binary (deleted)") kill "$legacy_pid" 2>/dev/null ;;
		esac
	done
done

ss_remove_owned_links /koolshare
rm -rf /koolshare/ss/*
rm -rf /koolshare/scripts/ss_*
rm -rf /koolshare/webs/Main_Ss*
cd /koolshare/bin && rm -f $TARGET_BIN $LEGACY_BIN && cd /tmp
rm -f /koolshare/configs/haproxy.cfg /tmp/ss_udp_status.log
rm -rf /koolshare/res/layer
rm -f /koolshare/res/shadowsocks.css /koolshare/res/ss-tables.css
rm -rf /koolshare/res/icon-shadowsocks.png
rm -rf /koolshare/res/ss-menu.js
rm -rf /koolshare/res/all.png
rm -rf /koolshare/res/gfw.png
rm -rf /koolshare/res/gfwlist.png
rm -rf /koolshare/res/chn.png
rm -rf /koolshare/res/game.png
rm -rf /koolshare/res/gameV2.png
rm -rf /koolshare/res/ss_proc_status.htm
rm -rf /koolshare/res/ss_udp_status.htm

# remove start up command
# auto_start() 写的是 /jffs/scripts/ 下的 nat-start 与 wan-start，不是 /koolshare/scripts/：
#   nat-start  ← `sed -i '2a sh /koolshare/ss/ssconfig.sh'`
#   wan-start  ← `sed -i '2a sh /koolshare/scripts/ss_config.sh'`
# 上游这两行既写错了目录、又用 `ssconfig.sh` 去匹配 wan-start 里的 `ss_config.sh`
# （下划线对不上），结果卸载后两条钩子原样留在固件里，每次开机/拨号都去跑已被删掉的脚本。
# 保留对 /koolshare/scripts 的清理，兼容历史版本可能写在那里的残留。
sed -i '/ss_config.sh/d;/ssconfig.sh/d' /jffs/scripts/wan-start >/dev/null 2>&1
sed -i '/ss_config.sh/d;/ssconfig.sh/d' /jffs/scripts/nat-start >/dev/null 2>&1
sed -i '/ss_config.sh/d;/ssconfig.sh/d' /koolshare/scripts/wan-start >/dev/null 2>&1
sed -i '/ss_config.sh/d;/ssconfig.sh/d' /koolshare/scripts/nat-start >/dev/null 2>&1

# 运行时状态键（界面状态栏用）。这些键不属于用户配置，卸载后留着会让重装前的
# 旧状态显示在新装的界面上。
for k in koolss_log_data ss_runtime_diag_request ss_runtime_test_busy ss_runtime_test_done ss_runtime_test_error \
         ssconf_basic_test_request ss_local_submit_id ss_runtime_apply_id ss_runtime_apply_len \
         ss_runtime_active_node ss_runtime_udp_state ss_runtime_udp_text ss_runtime_udp_token ss_runtime_udp_probe \
         ss_runtime_udp_probe_token ss_runtime_udp_probe_text ss_runtime_udp_probe_time \
         ss_runtime_udp_pkts ss_runtime_udp_game_pkts ss_runtime_udp_socket_sample \
         ss_runtime_udp_probe_game_prev ss_runtime_udp_probe_game_prev_t \
         ss_runtime_udp_probe_tproxy_prev ss_runtime_udp_probe_tproxy_prev_t \
         ss_runtime_dns_state ss_runtime_dns_text ss_runtime_dns_fastlookup ss_runtime_dns_mode \
         ss_runtime_dns_query_state ss_runtime_dns_query_time ss_runtime_dns_query_source ss_runtime_dns_query_reason ss_runtime_dns_snapshot \
         ss_runtime_config_revision ss_runtime_exit_generation ss_runtime_exit_report ss_runtime_exit_meta ss_runtime_exit_snapshot ss_config_apply \
         ss_runtime_core_snapshot ss_runtime_update_check ss_update_check_req \
         ss_runtime_quic_state ss_runtime_quic_policy ss_runtime_quic_meta \
         ss_runtime_dns_arbiter ss_runtime_dns_fallback \
         ss_runtime_hy2_udp_unsupported ss_runtime_hy2_server_udp \
         ss_basic_hy2_udp ss_basic_hy2_log_level; do
	dbus remove "$k" >/dev/null 2>&1
done
rm -f /tmp/hysteria.log /tmp/v2ray_log.log /tmp/ss_chnroute.md5 /tmp/ss_xray_tested.md5 /tmp/ss_rules_numbers.md5 /tmp/ss_udp_core.owner /tmp/ss_exit_socks.owner /tmp/ss_quic_probe.owner /tmp/ss_core_meta.owner /tmp/ss_udp_rules.expected /tmp/ss_udp_rules.expected.txn /tmp/ss_udp_probe.last /tmp/koolss_udp_probe.lock /tmp/koolss_udp_state.lock /tmp/koolss-quic-probe.lock /var/lock/koolss-quic-probe.lock /tmp/ss_dns_recheck.last /tmp/ss-cdns.json /tmp/ss_dnsmasq.plan >/dev/null 2>&1
rm -rf /tmp/ss_update_check.lock >/dev/null 2>&1
rm -f /tmp/ss_quic_guard.expected /tmp/ss_firewall_hold.active /tmp/ss_firewall_hold.active.phase >/dev/null 2>&1

dbus remove softcenter_module_shadowsocks_home_url
dbus remove softcenter_module_shadowsocks_install
dbus remove softcenter_module_shadowsocks_md5
dbus remove softcenter_module_shadowsocks_version

dbus remove ss_basic_enable
dbus remove ss_basic_version_local
dbus remove ss_basic_version_web
