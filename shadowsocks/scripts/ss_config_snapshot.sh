#!/bin/sh
# The browser submits one atomic record. Boot/CLI reads DBus twice before freezing it.
# Values remain data: never evaluate DBus's shell export or configuration contents.
ss_config_filter(){
	awk '
		/^(ss_runtime_|ss_config_apply=|ss_basic_state_|ss_basic_.*_version=|ssserver_|ssid_|ssr_)/ {next}
		/_(webtest|ping)_/ {next}
		/^(ss_|ssconf_)[A-Za-z0-9_]*=/ {
			key=$0; sub(/=.*/, "", key)
			if (seen[key]++) bad=1
			print
			next
		}
		/^[A-Za-z_][A-Za-z0-9_]*=/ {next}
		NF {bad=1}
		END {exit bad}
	'
}

ss_config_capture(){
	local first second attempt=0 decoded
	if [ -n "${SS_CONFIG_APPLY_RECORD:-}" ]; then
		decoded=$(printf '%s' "$SS_CONFIG_APPLY_RECORD" | base64_decode 2>/dev/null) || return 1
		# Firmware jq lacks regex support. Check values using native substring searches:
		# turning long node JSON and domain lists into arrays of codepoints is costly on ARM.
		SS_CONFIG_SNAPSHOT=$(printf '%s' "$decoded" | jq -er '
			def valid_key:
				type == "string" and
				(startswith("ss_") or startswith("ssconf_")) and
				(explode | all(.[]; (. >= 48 and . <= 57) or (. >= 65 and . <= 90) or (. >= 97 and . <= 122) or . == 95));
			def valid_val:
				type == "string" and
				((index("\u0000") // index("\n") // index("\r")) == null);
			if type == "object" and (.ss_basic_enable == "0" or .ss_basic_enable == "1") then
				to_entries |
				if all(.[]; (.key | valid_key) and (.value | valid_val)) then
					[sort_by(.key)[] | select(.value != "") | .key + "=" + .value]
				else empty end
			else empty end
			| .[]
		' 2>/dev/null) || return 1
		SS_CONFIG_SNAPSHOT=$(printf '%s\n' "$SS_CONFIG_SNAPSHOT" | ss_config_filter) || return 1
	else
		while [ "$attempt" -lt 3 ]; do
			first=$(dbus list ss) || return 1
			first=$(printf '%s\n' "$first" | ss_config_filter) || return 1
			first=$(printf '%s\n' "$first" | LC_ALL=C sort)
			sleep 1
			second=$(dbus list ss) || return 1
			second=$(printf '%s\n' "$second" | ss_config_filter) || return 1
			second=$(printf '%s\n' "$second" | LC_ALL=C sort)
			if [ "$first" = "$second" ]; then SS_CONFIG_SNAPSHOT=$second; break; fi
			attempt=$((attempt + 1))
		done
		[ "$attempt" -lt 3 ] || return 1
	fi
	[ -n "$SS_CONFIG_SNAPSHOT" ] || return 1
	SS_CONFIG_REVISION=$(printf '%s' "$SS_CONFIG_SNAPSHOT" | ss_content_md5) || return 1
	SS_CONFIG_FROZEN=1
}

ss_config_get(){
	if [ "${SS_CONFIG_FROZEN:-}" = 1 ]; then
		printf '%s\n' "$SS_CONFIG_SNAPSHOT" | awk -v key="$1" 'index($0, key "=") == 1 {print substr($0, length(key)+2); exit}'
	else
		dbus get "$1"
	fi
}

ss_config_list(){
	if [ "${SS_CONFIG_FROZEN:-}" = 1 ]; then
		printf '%s\n' "$SS_CONFIG_SNAPSHOT" | awk -v prefix="$1" 'index($0, prefix) == 1'
	else
		dbus list "$1"
	fi
}

ss_config_import(){
	local line key value
	[ "${SS_CONFIG_FROZEN:-}" = 1 ] || return 1
	# Split via parameter expansion: IFS="=" read strips a single trailing "=" from Base64 values.
	while IFS= read -r line || [ -n "$line" ]; do
		[ -n "$line" ] || continue
		key=${line%%=*}
		value=${line#*=}
		export "$key=$value" || return 1
	done <<EOF
$SS_CONFIG_SNAPSHOT
EOF
	SS_CONFIG_SERVER_ORIGINAL=$ss_basic_server
}
