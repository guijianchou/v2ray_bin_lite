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

ss_process_owns_port(){
	local pid="$1" protocol="$2" port="$3" inodes="$4" wildcard="${5:-0}" hex table state
	case "$port" in ''|0*|*[!0-9]*) return 1 ;; esac
	[ "${#port}" -le 5 ] && [ "$port" -le 65535 ] || return 1
	case "$protocol" in tcp) state=0A ;; udp) state=07 ;; *) return 1 ;; esac
	hex=$(printf '%04X' "$port")
	for table in "/proc/net/$protocol" "/proc/net/${protocol}6"; do
		[ -r "$table" ] || continue
		awk -v port="$hex" -v state="$state" -v inodes="$inodes" -v wildcard="$wildcard" '
			BEGIN { n=split(inodes, ids, " "); for (i=1;i<=n;i++) owned[ids[i]]=1 }
			$4 == state && ($10 in owned) {
				split($2, addr, ":"); if (toupper(addr[2]) == port && (wildcard!=1 || addr[1] ~ /^0+$/)) found=1
			}
			END { exit !found }
		' "$table" && return 0
	done
	return 1
}

ss_process_ports_ready(){
	local pid="$1" tcp_ports="$2" udp_ports="$3" wildcard="${4:-0}" fd target inode inodes="" port
	[ -d "/proc/$pid/fd" ] || return 1
	for fd in /proc/"$pid"/fd/*; do
		# BusyBox ash can skip logs, pipes and event descriptors without forking readlink.
		[ -S "$fd" ] || continue
		target=$(readlink "$fd" 2>/dev/null) || continue
		case "$target" in
			socket:\[*\])
				inode=${target#socket:\[}; inode=${inode%\]}
				case "$inode" in ''|*[!0-9]*) continue ;; esac
				inodes="$inodes $inode"
				;;
		esac
	done
	[ -n "$inodes" ] || return 1
	for port in $tcp_ports; do
		ss_process_owns_port "$pid" tcp "$port" "$inodes" || return 1
	done
	for port in $udp_ports; do
		ss_process_owns_port "$pid" udp "$port" "$inodes" "$wildcard" || return 1
	done
	return 0
}

ss_udp_forget_core(){
	rm -f "${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
}

ss_udp_record_core(){
	local pid="$1" identity="$2" file="${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
	ss_process_ports_ready "$pid" "" 3333 1 || return 1
	[ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
	(umask 077; printf '%s %s\n' "$pid" "$identity" > "$file.$$") && mv -f "$file.$$" "$file" && return 0
	rm -f "$file.$$" "$file"
	return 1
}

ss_udp_core_ready(){
	local pid identity extra file="${SS_UDP_OWNER_FILE:-/tmp/ss_udp_core.owner}"
	[ -r "$file" ] || return 1
	read -r pid identity extra < "$file"
	case "$pid:$identity:$extra" in *[!0-9:]*|:*|*::* ) return 1 ;; esac
	[ -z "$extra" ] && [ -n "$identity" ] || return 1
	[ "$(ss_process_start_time "$pid")" = "$identity" ] || return 1
	ss_process_ports_ready "$pid" "" 3333 1 || return 1
	[ "$(ss_process_start_time "$pid")" = "$identity" ]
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
