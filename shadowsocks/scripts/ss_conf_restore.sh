#!/bin/sh
# Validate the complete backup before stopping or changing the current service.
source /koolshare/scripts/base.sh
. "$(dirname "$0")/ss_migrate.sh"
. "$(dirname "$0")/ss_hy2.sh"
. "$(dirname "$0")/ss_lifecycle.sh"
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

restore_work=$(mktemp -d /tmp/ss_conf_restore.XXXXXX) || exit 1
restore_changed=0
restore_stopped=0
restore_locked=0

restore_managed_key(){
	case "$1" in
		*version*|ssserver_*|ssid_*|ss_basic_state_china|ss_basic_state_foreign) return 1 ;;
		ss_*|ssconf_*|ssr_*) return 0 ;;
		*) return 1 ;;
	esac
}

restore_clear(){
	local line key
	dbus list ss > "$restore_work/current" || return 1
	while IFS= read -r line || [ -n "$line" ]; do
		key=${line%%=*}
		restore_managed_key "$key" || continue
		dbus remove "$key" || return 1
	done < "$restore_work/current"
}

restore_load(){
	local line
	while IFS= read -r line || [ -n "$line" ]; do
		# One quoted argument: quotes, dollar signs and backticks remain literal data.
		dbus set "$line" || return 1
	done < "$1"
}

restore_rollback(){
	local failed=0
	echo_date "恢复失败，正在还原原配置..."
	restore_clear || failed=1
	restore_load "$restore_work/original" || failed=1
	restore_changed=0
	if [ "$failed" != 0 ]; then
		echo_date "原配置未能完整还原，请检查存储空间和 DBus 日志。"
		return 1
	fi
	if [ "$restore_stopped" = 1 ]; then
		SS_LIFECYCLE_PRESERVE_ENABLE=1 sh /koolshare/ss/ssconfig.sh start || return 1
	fi
}

restore_cleanup(){
	local result=$?
	trap - EXIT HUP INT TERM
	[ "$restore_changed" = 0 ] || restore_rollback || result=1
	[ "$restore_locked" = 0 ] || ss_lifecycle_unlock
	rm -rf "$restore_work"
	exit "$result"
}
trap restore_cleanup EXIT
trap 'exit 1' HUP INT TERM

if [ ! -s /tmp/ss_conf_backup.txt ] || ! LC_ALL=C awk '
	{ sub(/\r$/, "") }
	!index($0, "=") { exit 1 }
	{
		key=substr($0, 1, index($0, "=")-1)
		if (key !~ /^(ss_|ssconf_|ssr_|ssid_|ssserver_)[A-Za-z0-9_]+$/ || seen[key]++) exit 1
		if ($0 ~ /[\001-\010\013\014\016-\037\177]/) exit 1
		if (key ~ /(^ssid_|^ssserver_|_webtest_|_ping_|^ss_node_table|_state_|version)/) next
		if (key == "ss_config_apply" || key == "ss_basic_enable" || key ~ /^ss_runtime_/) next
		print; count++
	}
	END { if (!count) exit 1 }
' /tmp/ss_conf_backup.txt > "$restore_work/validated"; then
	echo_date "备份文件缺失、为空或格式无效；原配置未改动。"
	exit 1
fi

ss_lifecycle_lock || exit 1
restore_locked=1
# CGI writes do not take this lock. Require two identical reads before backup.
restore_stable=0
for restore_try in 1 2 3 4 5; do
	dbus list ss > "$restore_work/read" || exit 1
	LC_ALL=C sort "$restore_work/read" > "$restore_work/original" || exit 1
	dbus list ss > "$restore_work/read" || exit 1
	LC_ALL=C sort "$restore_work/read" > "$restore_work/check" || exit 1
	if cmp -s "$restore_work/original" "$restore_work/check"; then restore_stable=1; break; fi
done
[ "$restore_stable" = 1 ] || { echo_date "配置正在变化，请稍后重试恢复。"; exit 1; }
if ! sh /koolshare/ss/ssconfig.sh stop; then
	echo_date "插件停止失败，原配置未改动。"
	exit 1
fi
restore_stopped=1
restore_changed=1
echo_date "开始恢复配置..."
restore_clear || exit 1
restore_load "$restore_work/validated" || exit 1
dbus set ss_basic_enable=0 || exit 1
ss_remove_retired_settings || exit 1
case "$(dbus get ss_basic_dns_hijack)" in
	0|1) ;;
	*) dbus set ss_basic_dns_hijack=1 || exit 1 ;;
esac
[ -n "$(dbus get ss_basic_ssh_bypass)" ] || dbus set ss_basic_ssh_bypass=0 || exit 1
[ -n "$(dbus get ss_basic_ssh_port)" ] || dbus set ss_basic_ssh_port=22 || exit 1
ss_hy2_migrate_legacy || exit 1
dbus remove ss_basic_hy2_udp || exit 1
dbus remove ss_basic_hy2_log_level || exit 1
dbus set "ss_basic_version_local=$(cat /koolshare/ss/version)" || exit 1
restore_changed=0
ss_remove_retired_subscription_jobs
rm -f /tmp/ss_conf_backup.txt
echo_date "配置恢复成功！插件保持关闭，请检查设置后应用。"
exit 0
