#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

# Web UI saves submit one atomic record; wan-start/boot reads live DBus after locking.
if ps 2>/dev/null | grep /jffs/scripts/wan-start | grep -v grep >/dev/null 2>&1; then
	unset SS_CONFIG_APPLY_RECORD SS_CONFIG_FROM_UI
else
	SS_CONFIG_APPLY_RECORD=$(dbus get ss_config_apply)
	SS_CONFIG_FROM_UI=1
	export SS_CONFIG_APPLY_RECORD SS_CONFIG_FROM_UI
fi
exec sh /koolshare/ss/ssconfig.sh restart
