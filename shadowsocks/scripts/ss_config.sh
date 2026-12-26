#!/bin/sh

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

# applydb.cgi/httpd may invoke scripts without /koolshare/bin in PATH; base64_decode,
# base64_encode and jq are installed there.
if [ -f /koolshare/scripts/base.sh ]; then
	. /koolshare/scripts/base.sh
elif [ -d /koolshare/bin ]; then
	PATH="/koolshare/bin:/koolshare/scripts:$PATH"
	export PATH
fi

valid_apply_id(){
	case "$1" in
		''|*[!0-9-]*|-*|*-|*-*-*) return 1 ;;
		*-*) [ "${#1}" -le 32 ] ;;
		*) return 1 ;;
	esac
}

# Web UI saves submit one atomic record; wan-start/boot reads live DBus after locking.
if ps 2>/dev/null | grep /jffs/scripts/wan-start | grep -v grep >/dev/null 2>&1; then
	unset SS_CONFIG_APPLY_RECORD SS_CONFIG_FROM_UI SS_APPLY_RECORD_TRUNCATED
else
	SS_CONFIG_APPLY_RECORD=$(dbus get ss_config_apply)
	SS_CONFIG_FROM_UI=1
	export SS_CONFIG_APPLY_RECORD SS_CONFIG_FROM_UI
fi

# Old web pages and firmware hooks retain their ordinary stdout and exit status.
SS_APPLY_ID=
SS_RECORD_ID=
SS_RUNTIME_APPLY_ID=
SS_RUNTIME_APPLY_LEN=
SS_APPLY_RECORD_TRUNCATED=0
if [ -n "${SS_CONFIG_APPLY_RECORD:-}" ]; then
	SS_RECORD_ID=$(printf '%s' "$SS_CONFIG_APPLY_RECORD" | base64_decode 2>/dev/null |
		jq -er '.ss_runtime_apply_id // empty' 2>/dev/null)
	valid_apply_id "$SS_RECORD_ID" || SS_RECORD_ID=
fi
if [ "${SS_CONFIG_FROM_UI:-}" = 1 ]; then
	SS_RUNTIME_APPLY_ID=$(dbus get ss_runtime_apply_id)
	valid_apply_id "$SS_RUNTIME_APPLY_ID" || SS_RUNTIME_APPLY_ID=
	SS_RUNTIME_APPLY_LEN=$(dbus get ss_runtime_apply_len)
	case "$SS_RUNTIME_APPLY_LEN" in ''|*[!0-9]*) SS_RUNTIME_APPLY_LEN= ;; esac
fi
if [ -n "$SS_RECORD_ID" ]; then
	SS_APPLY_ID=$SS_RECORD_ID
	if [ -n "$SS_RUNTIME_APPLY_ID" ] && [ "$SS_RUNTIME_APPLY_ID" != "$SS_RECORD_ID" ]; then
		if awk -v rt="${SS_RUNTIME_APPLY_ID%%-*}" -v rec="${SS_RECORD_ID%%-*}" 'BEGIN { exit ((rt + 0) > (rec + 0) ? 0 : 1) }' </dev/null; then
			SS_APPLY_ID=$SS_RUNTIME_APPLY_ID
			SS_APPLY_RECORD_TRUNCATED=1
		elif [ "${SS_RUNTIME_APPLY_ID%%-*}" = "${SS_RECORD_ID%%-*}" ] &&
			[ -n "$SS_RUNTIME_APPLY_LEN" ] &&
			[ "${#SS_CONFIG_APPLY_RECORD}" != "$SS_RUNTIME_APPLY_LEN" ]; then
			SS_APPLY_ID=$SS_RUNTIME_APPLY_ID
			SS_APPLY_RECORD_TRUNCATED=1
		fi
	fi
elif [ -n "$SS_RUNTIME_APPLY_ID" ]; then
	SS_APPLY_ID=$SS_RUNTIME_APPLY_ID
	SS_APPLY_RECORD_TRUNCATED=1
fi
valid_apply_id "$SS_APPLY_ID" || exec sh /koolshare/ss/ssconfig.sh restart
if [ "$SS_APPLY_RECORD_TRUNCATED" = 1 ]; then
	SS_CONFIG_APPLY_RECORD=""
	export SS_CONFIG_APPLY_RECORD SS_APPLY_RECORD_TRUNCATED
fi
export SS_APPLY_ID

run_without_archive(){
	printf 'SS_APPLY %s\n' "$SS_APPLY_ID"
	echo "启停日志归档不可用，本次输出仅可在运行窗口查看。"
	if [ "$SS_APPLY_RECORD_TRUNCATED" = 1 ]; then
		echo "提示：单条配置快照超出路由器 DBus 长度限制，已自动切换为实时配置双次校验。"
	fi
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
mkdir -p "$(dirname "$log_lock")" 2>/dev/null
( umask 077; : >> "$log_lock" ) || run_without_archive
exec 7>> "$log_lock"
flock -x 7 || run_without_archive
case "$(dbus get koolss_log_data)" in
	"$SS_APPLY_ID "*) exit 0 ;;
esac
if [ "$SS_APPLY_RECORD_TRUNCATED" = 1 ]; then
	if [ "$(dbus get ss_runtime_apply_id)" != "$SS_APPLY_ID" ]; then
		printf 'SS_APPLY %s\nSS_APPLY_END %s 75\n' "$SS_APPLY_ID" "$SS_APPLY_ID"
		exit 75
	fi
else
	cur_record=$(dbus get ss_config_apply)
	cur_apply_id=$(dbus get ss_runtime_apply_id)
	if [ "$cur_record" != "$SS_CONFIG_APPLY_RECORD" ] ||
		{ [ -n "$SS_RUNTIME_APPLY_ID" ] && [ -n "$cur_apply_id" ] && [ "$cur_apply_id" != "$SS_APPLY_ID" ]; }; then
		printf 'SS_APPLY %s\nSS_APPLY_END %s 75\n' "$SS_APPLY_ID" "$SS_APPLY_ID"
		exit 75
	fi
fi
dbus set "koolss_log_data=$SS_APPLY_ID running" >/dev/null || { flock -u 7; run_without_archive; }
flock -u 7
printf 'SS_APPLY %s\n' "$SS_APPLY_ID"
{
	if [ "$SS_APPLY_RECORD_TRUNCATED" = 1 ]; then
		echo "提示：单条配置快照超出路由器 DBus 长度限制，已自动切换为实时配置双次校验。"
	fi
	# Write restart output to a file so background descendants cannot keep the
	# capture pipe open after restart returns. Stream the file for live logs.
	: > "$work/live"
	sh /koolshare/ss/ssconfig.sh restart 7>&- >> "$work/live" 2>&1 &
	restart_pid=$!
	printed=0
	while kill -0 "$restart_pid" 2>/dev/null; do
		live_lines=$(wc -l < "$work/live" 2>/dev/null | tr -d ' \t')
		case "$live_lines" in ''|*[!0-9]*) live_lines=0 ;; esac
		if [ "$live_lines" -gt "$printed" ]; then
			sed -n "$((printed + 1)),${live_lines}p" "$work/live"
			printed=$live_lines
		fi
		if type usleep >/dev/null 2>&1; then
			usleep 100000
		else
			sleep 1
		fi
	done
	wait "$restart_pid"
	code=$?
	live_lines=$(wc -l < "$work/live" 2>/dev/null | tr -d ' \t')
	case "$live_lines" in ''|*[!0-9]*) live_lines=0 ;; esac
	if [ "$live_lines" -gt "$printed" ]; then
		sed -n "$((printed + 1)),${live_lines}p" "$work/live"
	fi
	printf '%s\n' "$code" > "$work/status"
	printf '\nSS_CAPTURE_DONE %s\n' "$SS_APPLY_ID"
} 2>&1 | LC_ALL=C awk -v file="$work/tail" -v id="$SS_APPLY_ID" '
	$0 == "SS_CAPTURE_DONE " id { exit }
	{ print; fflush(); body = body $0 "\n"; if (length(body) > 12289) body = substr(body, length(body)-12288) }
	END { printf "%s", body > file }
'
rc=$(cat "$work/status" 2>/dev/null) || rc=1
case "$rc" in ''|*[!0-9]*) rc=1 ;; esac
if flock -x 7 && [ "$(dbus get koolss_log_data)" = "$SS_APPLY_ID running" ]; then
	# DBus builds differ in their maximum value size. Verify delivery and retry
	# a shorter tail if necessary. Drop the first partial line at a byte boundary
	# using pure awk so BusyBox builds without tail -c still archive cleanly.
	record=""
	tail_bytes=$(wc -c < "$work/tail" 2>/dev/null | tr -d ' \t')
	case "$tail_bytes" in ''|*[!0-9]*) tail_bytes=0 ;; esac
	for limit in 12288 3072 1400 768; do
		cut=0
		if [ "$tail_bytes" -gt "$limit" ]; then
			cut=1
			LC_ALL=C awk -v limit="$limit" '
				{ buf = buf $0 "\n" }
				END {
					if (length(buf) > limit) {
						buf = substr(buf, length(buf) - limit + 1)
						nl = index(buf, "\n")
						if (nl > 0) buf = substr(buf, nl + 1)
					}
					printf "%s", buf
				}
			' "$work/tail" > "$work/part"
		else
			cp "$work/tail" "$work/part"
		fi
		body=$(base64_encode < "$work/part" | tr -d '\r\n')
		[ -n "$body" ] || [ ! -s "$work/part" ] || continue
		record="$SS_APPLY_ID $rc $cut ${#body}:${body}"
		dbus set "koolss_log_data=$record" >/dev/null 2>&1 &&
			[ "$(dbus get koolss_log_data)" = "$record" ] && break
	done
	if [ -z "$record" ] || [ "$(dbus get koolss_log_data)" != "$record" ]; then
		dbus set "koolss_log_data=$SS_APPLY_ID $rc missing" >/dev/null
	fi
fi
flock -u 7
printf 'SS_APPLY_END %s %s\n' "$SS_APPLY_ID" "$rc"
exit "$rc"
