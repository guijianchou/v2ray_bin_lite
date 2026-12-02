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

# Old web pages and firmware hooks retain their ordinary stdout and exit status.
SS_APPLY_ID=
if [ -n "${SS_CONFIG_APPLY_RECORD:-}" ]; then
	SS_APPLY_ID=$(printf '%s' "$SS_CONFIG_APPLY_RECORD" | base64_decode 2>/dev/null |
		jq -er '.ss_runtime_apply_id // empty' 2>/dev/null)
fi
case "$SS_APPLY_ID" in
	''|*[!0-9-]*|-*|*-|*-*-*) exec sh /koolshare/ss/ssconfig.sh restart ;;
	*-*) ;;
	*) exec sh /koolshare/ss/ssconfig.sh restart ;;
esac
[ "${#SS_APPLY_ID}" -le 32 ] || exec sh /koolshare/ss/ssconfig.sh restart
export SS_APPLY_ID

run_without_archive(){
	printf 'SS_APPLY %s\n' "$SS_APPLY_ID"
	echo "启停日志归档不可用，本次输出仅可在运行窗口查看。"
	sh /koolshare/ss/ssconfig.sh restart
	local code=$?
	printf 'SS_APPLY_END %s %s\n' "$SS_APPLY_ID" "$code"
	exit "$code"
}
. /koolshare/scripts/ss_compat.sh
work=$(ss_private_dir /tmp/koolss_apply_log) || run_without_archive
trap 'rm -rf "$work"' EXIT
trap 'exit 1' HUP INT TERM

# Keep the log separate from the ss prefix used by snapshots and backups.
# Only the current owner can replace the last report. Never hold this short
# publication lock while the actual start/stop runs.
log_lock=/var/lock/koolss_log.lock
( umask 077; : >> "$log_lock" ) || run_without_archive
exec 7>> "$log_lock"
flock -x 7 || run_without_archive
case "$(dbus get koolss_log_data)" in
	"$SS_APPLY_ID "*) exit 0 ;;
esac
if [ "$(dbus get ss_config_apply)" != "$SS_CONFIG_APPLY_RECORD" ]; then
	printf 'SS_APPLY %s\nSS_APPLY_END %s 75\n' "$SS_APPLY_ID" "$SS_APPLY_ID"
	exit 75
fi
dbus set "koolss_log_data=$SS_APPLY_ID running" >/dev/null || { flock -u 7; run_without_archive; }
flock -u 7
printf 'SS_APPLY %s\n' "$SS_APPLY_ID"
{
	sh /koolshare/ss/ssconfig.sh restart 7>&-
	code=$?
	printf '%s\n' "$code" > "$work/status"
	printf '\nSS_CAPTURE_DONE %s\n' "$SS_APPLY_ID"
} 2>&1 | LC_ALL=C awk -v file="$work/tail" -v id="$SS_APPLY_ID" '
	$0 == "SS_CAPTURE_DONE " id { exit }
	{ print; fflush(); body = body $0 "\n"; if (length(body) > 12289) body = substr(body, length(body)-12288) }
	END { printf "%s", body > file }
'
rc=$(cat "$work/status") || rc=1
if flock -x 7 && [ "$(dbus get koolss_log_data)" = "$SS_APPLY_ID running" ]; then
	# DBus builds differ in their maximum value size. Verify delivery and retry
	# a shorter tail if necessary. Drop the first partial line at a byte boundary.
	for limit in 12288 3072 768; do
		cut=0
		if [ "$(wc -c < "$work/tail")" -gt "$limit" ]; then
			cut=1
			tail -c "$limit" "$work/tail" | sed '1d' > "$work/part"
		else
			cp "$work/tail" "$work/part"
		fi
		body=$(base64_encode < "$work/part" | tr -d '\r\n')
		[ -n "$body" ] || [ ! -s "$work/part" ] || continue
		record="$SS_APPLY_ID $rc $cut ${#body}:${body}"
		dbus set "koolss_log_data=$record" >/dev/null 2>&1 &&
			[ "$(dbus get koolss_log_data)" = "$record" ] && break
	done
	if [ "$(dbus get koolss_log_data)" != "$record" ] || [ -z "$record" ]; then
		dbus set "koolss_log_data=$SS_APPLY_ID $rc missing" >/dev/null
	fi
fi
flock -u 7
printf 'SS_APPLY_END %s %s\n' "$SS_APPLY_ID" "$rc"
exit "$rc"
