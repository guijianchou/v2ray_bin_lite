#!/bin/sh
# 固件 /proc 直接提供监听状态，不依赖 koolbox/netstat 的动态库或可选 applet。
ss_tcp_listening() {
	local ss_socket_port="$1" ss_socket_hex ss_socket_table
	case "$ss_socket_port" in ''|*[!0-9]*|0*) return 1 ;; esac
	[ "${#ss_socket_port}" -le 5 ] && [ "$ss_socket_port" -le 65535 ] || return 1
	ss_socket_hex=$(printf '%04X' "$ss_socket_port")
	for ss_socket_table in /proc/net/tcp /proc/net/tcp6; do
		[ -r "$ss_socket_table" ] || continue
		awk -v port="$ss_socket_hex" '
			$4 == "0A" { split($2, addr, ":"); if (toupper(addr[2]) == port) found=1 }
			END { exit !found }
		' "$ss_socket_table" && return 0
	done
	return 1
}

# 仅检查本次启动进程拥有的 socket，避免同名旧进程或其它程序占端口造成假成功。
ss_process_start_time(){
	local pid="$1"
	case "$pid" in ''|0*|*[!0-9]*) return 1 ;; esac
	kill -0 "$pid" 2>/dev/null || return 1
	# comm 字段可含空格/括号，去掉最后一个 ") " 之前的内容后，第20列是 starttime。
	awk '{ sub(/^.*\) /, ""); if ($1 != "Z" && $20 ~ /^[0-9]+$/) { print $20; found=1 } }
	     END { exit !found }' "/proc/$pid/stat" 2>/dev/null
}

ss_port_listening_inodes(){
	local protocol="$1" port="$2" wildcard="${3:-0}" hex state table found="" part
	case "$port" in ''|0*|*[!0-9]*) return 1 ;; esac
	[ "${#port}" -le 5 ] && [ "$port" -le 65535 ] || return 1
	case "$protocol" in tcp) state=0A ;; udp) state=07 ;; *) return 1 ;; esac
	hex=$(printf '%04X' "$port")
	for table in "/proc/net/$protocol" "/proc/net/${protocol}6"; do
		[ -r "$table" ] || continue
		part=$(awk -v port="$hex" -v state="$state" -v wildcard="$wildcard" '
			$4 == state && $10 ~ /^[0-9]+$/ && $10 != "0" {
				split($2, addr, ":")
				if (toupper(addr[2]) == port && (wildcard != 1 || addr[1] ~ /^0+$/)) {
					if (!seen[$10]++) printf "%s ", $10
				}
			}
		' "$table" 2>/dev/null)
		[ -n "$part" ] && found="${found}${part}"
	done
	[ -n "$found" ] || return 1
	printf '%s\n' "${found% }"
}

ss_process_owns_port(){
	local pid="$1" protocol="$2" port="$3" inodes="$4" wildcard="${5:-0}" target_inodes inode
	target_inodes=$(ss_port_listening_inodes "$protocol" "$port" "$wildcard") || return 1
	for inode in $inodes; do
		case " $target_inodes " in *" $inode "*) return 0 ;; esac
	done
	return 1
}

ss_process_find_port_fd(){
	local pid="$1" protocol="$2" port="$3" wildcard="${4:-0}" target_inodes="$5" fd target inode
	[ -d "/proc/$pid/fd" ] || return 1
	if [ -z "$target_inodes" ]; then
		target_inodes=$(ss_port_listening_inodes "$protocol" "$port" "$wildcard") || return 1
	fi
	for fd in /proc/"$pid"/fd/*; do
		# BusyBox ash can skip logs, pipes and event descriptors without forking readlink.
		[ -S "$fd" ] || continue
		target=$(readlink "$fd" 2>/dev/null) || continue
		case "$target" in
			socket:\[*\])
				inode=${target#socket:\[}; inode=${inode%\]}
				case "$inode" in ''|*[!0-9]*) continue ;; esac
				case " $target_inodes " in
					*" $inode "*)
						printf '%s %s\n' "${fd##*/}" "$inode"
						return 0
						;;
				esac
				;;
		esac
	done
	return 1
}

ss_process_ports_ready(){
	local pid="$1" tcp_ports="$2" udp_ports="$3" wildcard="${4:-0}"
	local port p_inodes groups="" all_inodes="" need=0
	local fd target inode remaining next_remaining group
	[ -d "/proc/$pid/fd" ] || return 1
	for port in $tcp_ports; do
		p_inodes=$(ss_port_listening_inodes tcp "$port" 0) || return 1
		need=$((need + 1))
		groups="${groups}${p_inodes}|"
		all_inodes="${all_inodes} ${p_inodes}"
	done
	for port in $udp_ports; do
		p_inodes=$(ss_port_listening_inodes udp "$port" "$wildcard") || return 1
		need=$((need + 1))
		groups="${groups}${p_inodes}|"
		all_inodes="${all_inodes} ${p_inodes}"
	done
	[ "$need" -gt 0 ] || return 1
	remaining="$groups"
	for fd in /proc/"$pid"/fd/*; do
		# BusyBox ash can skip logs, pipes and event descriptors without forking readlink.
		[ -S "$fd" ] || continue
		target=$(readlink "$fd" 2>/dev/null) || continue
		case "$target" in
			socket:\[*\])
				inode=${target#socket:\[}; inode=${inode%\]}
				case "$inode" in ''|*[!0-9]*) continue ;; esac
				case " $all_inodes " in *" $inode "*) ;; *) continue ;; esac
				next_remaining=""
				while [ -n "$remaining" ]; do
					group=${remaining%%|*}
					remaining=${remaining#*|}
					case " $group " in
						*" $inode "*) ;;
						*) next_remaining="${next_remaining}${group}|" ;;
					esac
				done
				remaining="$next_remaining"
				[ -n "$remaining" ] || return 0
				;;
		esac
	done
	return 1
}

ss_udp_forget_core(){
	rm -f "${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
}

ss_udp_record_core(){
	local pid="$1" identity="$2" file="${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}" found fd_num inode
	found=$(ss_process_find_port_fd "$pid" udp 3333 1) || return 1
	fd_num=${found%% *}
	inode=${found#* }
	[ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
	(umask 077; printf '%s %s %s %s\n' "$pid" "$identity" "$fd_num" "$inode" > "$file.$$") && mv -f "$file.$$" "$file" && return 0
	rm -f "$file.$$" "$file"
	return 1
}

ss_udp_core_ready(){
	local pid identity cached_fd cached_inode extra target_inodes target file="${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
	[ -r "$file" ] || return 1
	read -r pid identity cached_fd cached_inode extra < "$file"
	[ -z "$extra" ] || return 1
	case "$pid:$identity" in *[!0-9:]*|:*|*:) return 1 ;; esac
	if [ -n "$cached_fd$cached_inode" ]; then
		case "$cached_fd:$cached_inode" in *[!0-9:]*|:*|*:) return 1 ;; esac
	fi
	[ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
	target_inodes=$(ss_port_listening_inodes udp 3333 1) || return 1
	if [ -n "$cached_fd" ] && [ -n "$cached_inode" ]; then
		case " $target_inodes " in
			*" $cached_inode "*)
				if [ -S "/proc/$pid/fd/$cached_fd" ]; then
					target=$(readlink "/proc/$pid/fd/$cached_fd" 2>/dev/null)
					if [ "$target" = "socket:[$cached_inode]" ]; then
						[ "$(ss_process_start_time "$pid")" = "$identity" ] && return 0
						return 1
					fi
				fi
				;;
		esac
	fi
	ss_process_find_port_fd "$pid" udp 3333 1 "$target_inodes" >/dev/null || return 1
	[ "$(ss_process_start_time "$pid")" = "$identity" ]
}

# Linux UDP proc row: inode is field 10, cumulative sk_drops is field 13.
# Publish a single identity-bound sample; '-' delta means first/reset/unknown,
# never zero inferred from an unavailable field or a different socket.
ss_udp_drops_sample(){
	local previous="$1" now="$2" pid identity fd inode extra drops="" table part target
	ss_udp_core_ready || return 1
	read -r pid identity fd inode extra < "${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}" || return 1
	[ -z "$extra" ] && [ -n "$inode" ] || return 1
	case "$now:$inode:$fd" in *[!0-9:]*|:*|*::*) return 1 ;; esac
	target=$(readlink "/proc/$pid/fd/$fd" 2>/dev/null) || return 1
	[ "$target" = "socket:[$inode]" ] || return 1
	for table in "${SS_PROC_UDP_TABLE:-/proc/net/udp}" "${SS_PROC_UDP6_TABLE:-/proc/net/udp6}"; do
		[ -r "$table" ] || continue
		part=$(awk -v inode="$inode" 'NF==13 && $10==inode && $13 ~ /^[0-9]+$/ {print $13; exit}' "$table" 2>/dev/null) || return 1
		if [ -n "$part" ]; then drops="$part"; break; fi
	done
	[ -n "$drops" ] && [ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
	[ "$(readlink "/proc/$pid/fd/$fd" 2>/dev/null)" = "socket:[$inode]" ] || return 1
	printf '%s\n' "$previous" | awk -v pid="$pid" -v start="$identity" -v inode="$inode" -v drops="$drops" -v now="$now" '
		BEGIN {delta="-"; seconds="-"}
		$1==pid && $2==start && $3==inode && $4~/^[0-9]+$/ && $5~/^[0-9]+$/ {
			if ((drops+0)>=($4+0) && (now+0)>=($5+0)) {
				delta=sprintf("%.0f", (drops+0)-($4+0)); seconds=sprintf("%.0f", (now+0)-($5+0))
			}
		}
		END {printf "%s %s %s %s %s %s %s\n",pid,start,inode,drops,now,delta,seconds}'
}

# 参数1是前台核心的 $!，或由守护核心新建的 PID 文件。最长10次采样；连续两次
# 存活且监听完整才成功，正常增加约1秒。这里只证明本机就绪，不验证远端可达。
ss_wait_core_ready(){
	local process="$1" tcp_ports="$2" udp_ports="$3" pid="" candidate identity="" current attempt=0 ready=0
	case " $udp_ports " in *' 3333 '*) ss_udp_forget_core ;; esac
	while [ "$attempt" -lt 10 ]; do
		attempt=$((attempt + 1))
		case "$process" in
			/*) candidate=$(cat "$process" 2>/dev/null) ;;
			*) candidate="$process" ;;
		esac
		case "$candidate" in
			''|0*|*[!0-9]*)
				[ -z "$pid" ] || return 1
				ready=0
				;;
			*)
				[ -z "$pid" ] || [ "$pid" = "$candidate" ] || return 1
				pid="$candidate"
				current=$(ss_process_start_time "$pid") || return 1
				[ -z "$identity" ] || [ "$identity" = "$current" ] || return 1
				identity="$current"
				if ss_process_ports_ready "$pid" "$tcp_ports" "$udp_ports"; then
					# 读取/proc期间核心也可能退出或PID被复用，再核对一次。
					[ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
					ready=$((ready + 1))
					if [ "$ready" -ge 2 ]; then
						case " $udp_ports " in *' 3333 '*) ss_udp_record_core "$pid" "$identity" || return 1 ;; esac
						case " $tcp_ports " in *' 3333 '*) SS_EXIT_CORE_PID=$pid; SS_EXIT_CORE_TIME=$identity ;; esac
						case " $tcp_ports " in *' 23456 '*) SS_EXIT_SOCKS_PID=$pid; SS_EXIT_SOCKS_TIME=$identity; SS_EXIT_PORT=23456 ;; esac
						return 0
					fi
				else
					ready=0
				fi
				;;
		esac
		[ "$attempt" -ge 10 ] || sleep 1
	done
	return 1
}
