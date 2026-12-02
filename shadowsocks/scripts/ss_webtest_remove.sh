#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

request=$(dbus get ssconf_basic_test_request)
case "$request" in ''|*[!0-9-]*) request= ;; esac
exec 7>/tmp/ss-webtest.lock
if ! flock -n 7; then
	[ -z "$request" ] || dbus set "ss_runtime_test_busy=$request"
	exit 0
fi
keys=$(dbus list ssconf_basic_webtest_) || exit 1
printf '%s\n' "$keys" | cut -d= -f1 | while IFS= read -r key; do
	case "$key" in ssconf_basic_webtest_*) dbus remove "$key" || exit 1 ;; esac
done || { [ -z "$request" ] || dbus set "ss_runtime_test_error=$request"; exit 1; }
[ -z "$request" ] || dbus set "ss_runtime_test_done=$request"

