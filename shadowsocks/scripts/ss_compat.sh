#!/bin/sh
# Firmware 380 helpers shared by installed scripts and the offline installer.
echo_date(){
	printf '【%s】: %s\n' "$(TZ=UTC-8 date '+%Y年%m月%d日 %X')" "$*"
}

# ash retains the parent's $$ in background jobs. Use procfs to obtain the PID
# of this shell before claiming the name, so live workers have disjoint names.
ss_private_dir(){
	local prefix="$1" attempt=0 path worker stat
	read -r worker stat < /proc/self/stat || return 1
	case "$worker" in ''|*[!0-9]*) return 1 ;; esac
	while [ "$attempt" -lt 128 ]; do
		path="$prefix.$worker.$attempt"
		if (umask 077 && mkdir "$path") 2>/dev/null; then
			printf '%s\n' "$path"
			return 0
		fi
		[ -e "$path" ] || [ -L "$path" ] || break
		attempt=$((attempt + 1))
	done
	printf '无法创建临时目录 %s\n' "$prefix" >&2
	return 1
}

# Firmware 380 provides md5sum (also used to validate the shipped rule lists).
# Return an error on a missing/failed applet or malformed output.
ss_content_md5(){
	local digest
	digest=$(md5sum) || return 1
	digest=${digest%% *}
	case "$digest" in *[!0-9a-f]*) return 1 ;; esac
	[ "${#digest}" -eq 32 ] || return 1
	printf '%s\n' "$digest"
}
