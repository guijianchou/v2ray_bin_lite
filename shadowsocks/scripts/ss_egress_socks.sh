#!/bin/sh
# Borrow a SOCKS listener verified during this apply. Legacy ss-redir and
# rss-redir require their separate SOCKS client when DNS has not started it.
. "${scripts:-/koolshare/scripts}/ss_socket.sh"

ss_egress_socks_alive(){
	[ -n "$SS_EGRESS_CORE_TIME" ] && [ -n "$SS_EGRESS_SOCKS_TIME" ] &&
		[ "$(ss_process_start_time "$SS_EGRESS_CORE_PID")" = "$SS_EGRESS_CORE_TIME" ] &&
		[ "$(ss_process_start_time "$SS_EGRESS_SOCKS_PID")" = "$SS_EGRESS_SOCKS_TIME" ] &&
		ss_process_ports_ready "$SS_EGRESS_SOCKS_PID" "$SS_EGRESS_SOCKS_PORT" ""
}

ss_egress_close_socks(){
	if [ -n "$SS_EGRESS_CHILD" ]; then
		if [ -n "$SS_EGRESS_SOCKS_TIME" ] && [ "$(ss_process_start_time "$SS_EGRESS_CHILD")" = "$SS_EGRESS_SOCKS_TIME" ]; then
			kill "$SS_EGRESS_CHILD" 2>/dev/null
			if [ "$(ss_process_start_time "$SS_EGRESS_CHILD")" = "$SS_EGRESS_SOCKS_TIME" ]; then
				sleep 1
				[ "$(ss_process_start_time "$SS_EGRESS_CHILD")" != "$SS_EGRESS_SOCKS_TIME" ] || kill -KILL "$SS_EGRESS_CHILD" 2>/dev/null
			fi
		fi
		wait "$SS_EGRESS_CHILD" 2>/dev/null
	fi
	unset SS_EGRESS_CHILD SS_EGRESS_SOCKS_PID SS_EGRESS_SOCKS_TIME SS_EGRESS_SOCKS_PORT
}

ss_egress_open_socks(){
	local dir="$1" owner=${SS_EXIT_OWNER_FILE:-/tmp/ss_exit_socks.owner} gen mode plugin opts extra n
	{
		read -r gen SS_EGRESS_CORE_PID SS_EGRESS_CORE_TIME mode SS_EGRESS_SOCKS_PID SS_EGRESS_SOCKS_TIME SS_EGRESS_SOCKS_PORT extra &&
			IFS= read -r plugin && IFS= read -r opts
	} < "$owner" || return 1
	[ "$gen" = "$generation" ] && [ -z "$extra" ] && [ -n "$SS_EGRESS_CORE_TIME" ] &&
		[ "$(ss_process_start_time "$SS_EGRESS_CORE_PID")" = "$SS_EGRESS_CORE_TIME" ] || return 1
	case "$mode" in
		shared) ss_egress_socks_alive; return $? ;;
		ss) set -- ss-local ;;
		ssr) set -- rss-local ;;
		*) return 1 ;;
	esac
	SS_EGRESS_SOCKS_PORT=$((40000 + $$ % 16000))
	for n in 1 2 3 4; do
		ss_tcp_listening "$SS_EGRESS_SOCKS_PORT" || break
		SS_EGRESS_SOCKS_PORT=$((SS_EGRESS_SOCKS_PORT + 1))
	done
	# Copy the active remote credentials, protocol and SSR obfuscation from the
	# runtime config. Both the address and port passed to the helper are private.
	jq --arg p "$SS_EGRESS_SOCKS_PORT" '.local_address="127.0.0.1" | .local_port=($p|tonumber)' \
		/koolshare/ss/ss.json > "$dir/socks.json" || return 1
	set -- "$@" -c "$dir/socks.json"
	if [ "$mode" = ss ] && [ "$plugin" = 2 ] && [ -n "$opts" ]; then
		set -- "$@" --plugin obfs-local --plugin-opts "$opts"
	fi
	"$@" 7>&- 8>&- </dev/null >/dev/null 2>&1 & SS_EGRESS_CHILD=$!
	SS_EGRESS_SOCKS_PID=$SS_EGRESS_CHILD
	SS_EGRESS_SOCKS_TIME=$(ss_process_start_time "$SS_EGRESS_CHILD")
	ss_wait_core_ready "$SS_EGRESS_CHILD" "$SS_EGRESS_SOCKS_PORT" "" &&
		ss_egress_socks_alive && return 0
	ss_egress_close_socks
	return 1
}
