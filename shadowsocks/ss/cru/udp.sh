#!/bin/sh
# UDP 状态分为配置结果与运行时就绪情况；QUIC 档也必须检查真实链路。
# 计数只能证明本机入口/TPROXY 命中，不能证明远端回应或游戏端到端成功。
source /koolshare/scripts/base.sh
. /koolshare/scripts/ss_socket.sh

MIN_INTERVAL=0
if [ "${1:-}" = "--min-interval" ]; then
	case "${2:-}" in
		''|*[!0-9]*) MIN_INTERVAL=0 ;;
		*) MIN_INTERVAL="$2" ;;
	esac
fi
STAMP_FILE="${SS_UDP_PROBE_STAMP:-/tmp/ss_udp_probe.last}"
LOCK_FILE="${SS_UDP_PROBE_LOCK:-/var/lock/koolss_udp_probe.lock}"
if ! ( : >> "$LOCK_FILE" ) 2>/dev/null; then
	LOCK_FILE="/tmp/koolss_udp_probe.lock"
fi
PROBE_LOCKED=0
if type flock >/dev/null 2>&1 && ( : >> "$LOCK_FILE" ) 2>/dev/null; then
	exec 9>> "$LOCK_FILE"
	if [ "$MIN_INTERVAL" -gt 0 ]; then
		flock -n 9 2>/dev/null || exit 0
		PROBE_LOCKED=1
	else
		flock -x 9 2>/dev/null && PROBE_LOCKED=1
	fi
fi
if [ "$MIN_INTERVAL" -gt 0 ] && [ -r "$STAMP_FILE" ]; then
	LAST_RUN=$(cat "$STAMP_FILE" 2>/dev/null)
	NOW_PRE=$(date +%s 2>/dev/null)
	case "$LAST_RUN" in ''|*[!0-9]*) LAST_RUN=0 ;; esac
	case "$NOW_PRE" in ''|*[!0-9]*) NOW_PRE=0 ;; esac
	[ "$LAST_RUN" -gt 0 ] && [ "$NOW_PRE" -ge "$LAST_RUN" ] && [ $((NOW_PRE - LAST_RUN)) -lt "$MIN_INTERVAL" ] && exit 0
fi

STATE_LOCK_FILE="${SS_UDP_STATE_LOCK:-/var/lock/koolss_udp_state.lock}"
if ! ( : >> "$STATE_LOCK_FILE" ) 2>/dev/null; then
	STATE_LOCK_FILE="/tmp/koolss_udp_state.lock"
fi
if type flock >/dev/null 2>&1 && ( : >> "$STATE_LOCK_FILE" ) 2>/dev/null; then
	exec 6>> "$STATE_LOCK_FILE"
	flock -x 6 2>/dev/null || true
	STATE=$(dbus get ss_runtime_udp_state 2>/dev/null)
	STATE_TEXT=$(dbus get ss_runtime_udp_text 2>/dev/null)
	ENABLE=$(dbus get ss_basic_enable 2>/dev/null)
	TOKEN=$(dbus get ss_runtime_udp_token 2>/dev/null)
	flock -u 6 2>/dev/null || true
	exec 6>&-
else
	STATE=$(dbus get ss_runtime_udp_state 2>/dev/null)
	STATE_TEXT=$(dbus get ss_runtime_udp_text 2>/dev/null)
	ENABLE=$(dbus get ss_basic_enable 2>/dev/null)
	TOKEN=$(dbus get ss_runtime_udp_token 2>/dev/null)
fi
case "$TOKEN" in
	rebuilding-*) exit 0 ;;
esac
PROBE=off
PTEXT=""
UDP_PKTS=""
GAME_PKTS=""
NEW_TP_PREV=""
NEW_TP_PREV_T=""
NEW_GAME_PREV=""
NEW_GAME_PREV_T=""
SOCKET_SAMPLE=""
CORE_SNAPSHOT=""
write_out(){
	local stamp_now cur_enable cur_state cur_token locked=0 dns_script compat_script dns_snap="" dns_state=""
	if type flock >/dev/null 2>&1 && ( : >> "$STATE_LOCK_FILE" ) 2>/dev/null; then
		exec 6>> "$STATE_LOCK_FILE"
		flock -x 6 2>/dev/null && locked=1
	fi
	cur_enable=$(dbus get ss_basic_enable 2>/dev/null)
	cur_state=$(dbus get ss_runtime_udp_state 2>/dev/null)
	cur_token=$(dbus get ss_runtime_udp_token 2>/dev/null)
	if [ "$cur_enable" != "$ENABLE" ] || [ "$cur_state" != "$STATE" ] || [ "$cur_token" != "$TOKEN" ]; then
		if [ "$locked" = "1" ]; then flock -u 6 2>/dev/null || true; exec 6>&-; fi; exit 0
	fi
	stamp_now=$(date +%s 2>/dev/null)
	case "$stamp_now" in ''|*[!0-9]*) ;; *) printf '%s\n' "$stamp_now" > "$STAMP_FILE" 2>/dev/null ;; esac
	dbus set ss_runtime_udp_probe="$PROBE" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_token="$TOKEN" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_text="$PTEXT" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_time="$(date '+%H:%M:%S')" >/dev/null 2>&1
	if [ -n "$CORE_SNAPSHOT" ]; then
		dbus set ss_runtime_core_snapshot="$CORE_SNAPSHOT" >/dev/null 2>&1
	fi
	if [ -n "$SOCKET_SAMPLE" ]; then
		dbus set ss_runtime_udp_socket_sample="$SOCKET_SAMPLE" >/dev/null 2>&1
	else
		dbus remove ss_runtime_udp_socket_sample >/dev/null 2>&1
	fi
	if [ -n "$UDP_PKTS" ]; then
		dbus set ss_runtime_udp_pkts="$UDP_PKTS" >/dev/null 2>&1
	else
		dbus remove ss_runtime_udp_pkts >/dev/null 2>&1
	fi
	if [ -n "$GAME_PKTS" ]; then
		dbus set ss_runtime_udp_game_pkts="$GAME_PKTS" >/dev/null 2>&1
	else
		dbus remove ss_runtime_udp_game_pkts >/dev/null 2>&1
	fi
	if [ -n "$NEW_TP_PREV" ]; then
		dbus set ss_runtime_udp_probe_tproxy_prev="$NEW_TP_PREV" >/dev/null 2>&1
		dbus set ss_runtime_udp_probe_tproxy_prev_t="$NEW_TP_PREV_T" >/dev/null 2>&1
	fi
	if [ -n "$NEW_GAME_PREV" ]; then
		dbus set ss_runtime_udp_probe_game_prev="$NEW_GAME_PREV" >/dev/null 2>&1
		dbus set ss_runtime_udp_probe_game_prev_t="$NEW_GAME_PREV_T" >/dev/null 2>&1
	fi
	if [ "$locked" = "1" ]; then flock -u 6 2>/dev/null || true; exec 6>&-; fi
	# Release the UDP probe lock before any DNS recheck that acquires koolss.lock (fd8).
	# Strict lock DAG: koolss.lock (fd8) -> koolss_udp_probe.lock (fd9) -> koolss_udp_state.lock (fd6).
	if [ "$PROBE_LOCKED" = "1" ]; then flock -u 9 2>/dev/null || true; exec 9>&-; PROBE_LOCKED=0; fi
	# If startup DNS verification left a transient degraded/unknown state, run a rate-limited guarded recheck.
	if [ "${SS_UDP_SKIP_DNS_RECHECK:-0}" != "1" ]; then
		dns_script="${SS_DNS_SCRIPT:-/koolshare/scripts/ss_dns.sh}"
		compat_script="${SS_COMPAT_SCRIPT:-/koolshare/scripts/ss_compat.sh}"
		if [ "$ENABLE" = "1" ] && [ -r "$dns_script" ] && type nslookup >/dev/null 2>&1; then
			dns_snap=$(dbus get ss_runtime_dns_snapshot 2>/dev/null)
			if [ -n "$dns_snap" ]; then
				dns_state=$(printf '%s\n' "$dns_snap" | awk '{v="";s="";for(i=1;i<=NF;i++){split($i,a,"=");if(a[1]=="v")v=a[2];if(a[1]=="state")s=a[2]}if(v=="1" && (s=="ready"||s=="degraded"||s=="off"||s=="unknown"))print s; else print "unknown"}')
			else
				dns_state=$(dbus get ss_runtime_dns_query_state 2>/dev/null)
			fi
			if [ "$dns_state" = "degraded" ] || [ "$dns_state" = "unknown" ]; then
				type ss_private_dir >/dev/null 2>&1 || { [ -r "$compat_script" ] && . "$compat_script"; }
				. "$dns_script"
				ss_dns_recheck_runtime 60 >/dev/null 2>&1 || true
			fi
		fi
	fi
	exit 0
}

sample_core_runtime(){
	local meta_file="${SS_CORE_META_FILE:-/tmp/ss_core_meta.owner}"
	local c_gen="" c_pid="" c_stime="" c_core="" c_ver="" c_limit="" c_start_up="" c_log="" c_socks="" c_extra=""
	local cur_stime="" alive=0 tcp3333=0 socks_ok=1 rss_kb="-" free_kb="-" up_s="-" now_up="" log_err=0
	local tcp_pkts="-" tx_b="-" rx_b="-" traffic_pair="" nat_out="" mangle_out="" c_state="ok" sample_time=""
	[ -r "$meta_file" ] || return 0
	read -r c_gen c_pid c_stime c_core c_ver c_limit c_start_up c_log c_socks c_extra < "$meta_file" || return 0
	[ -z "$c_extra" ] || return 0
	case "$c_pid:$c_stime:$c_limit:$c_start_up" in *[!0-9:]*|:*|*::*|*:) return 0 ;; esac
	case "$c_core" in ''|*[!0-9A-Za-z._-]*) return 0 ;; esac
	case "$c_ver" in ''|*[!0-9A-Za-z._-]*) c_ver="-" ;; esac
	cur_stime=$(ss_process_start_time "$c_pid" 2>/dev/null) || cur_stime=""
	if [ -n "$cur_stime" ] && [ "$cur_stime" = "$c_stime" ]; then
		alive=1
		if ss_process_ports_ready "$c_pid" 3333 "" >/dev/null 2>&1; then
			tcp3333=1
		fi
		if [ -r "/proc/$c_pid/status" ]; then
			rss_kb=$(awk '/^VmRSS:/ {print $2; exit}' "/proc/$c_pid/status" 2>/dev/null)
			case "$rss_kb" in ''|*[!0-9]*) rss_kb="-" ;; esac
		fi
		now_up=$(cut -d. -f1 "${SS_UPTIME_FILE:-/proc/uptime}" 2>/dev/null)
		case "$now_up" in
			''|*[!0-9]*) up_s="-" ;;
			*)
				if [ "$now_up" -ge "$c_start_up" ]; then
					up_s=$((now_up - c_start_up))
				else
					up_s=0
				fi
				;;
		esac
	fi
	if [ "$c_socks" = "23456" ]; then
		ss_tcp_listening 23456 >/dev/null 2>&1 && socks_ok=1 || socks_ok=0
	fi
	if [ -r "${SS_MEMINFO_FILE:-/proc/meminfo}" ]; then
		free_kb=$(awk '/^(MemFree|Buffers|Cached):/ {s+=$2; ok=1} END {if(ok) printf "%.0f", s}' "${SS_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null)
		case "$free_kb" in ''|*[!0-9]*) free_kb="-" ;; esac
	fi
	if [ -n "$c_log" ] && [ "$c_log" != "-" ] && [ -s "$c_log" ]; then
		log_err=1
	fi
	if nat_out=$(iptables -t nat -nvxL 2>/dev/null); then
		tcp_pkts=$(printf '%s\n' "$nat_out" | awk '
			/^Chain SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM|OUT) / { in_c=1; next }
			/^Chain / { in_c=0; next }
			in_c && $3=="REDIRECT" && /3333/ { s += $1 + 0; ok=1 }
			END { if (ok) printf "%.0f", s; else print "0" }
		')
		case "$tcp_pkts" in ''|*[!0-9]*) tcp_pkts="-" ;; esac
	fi
	if mangle_out=$(iptables -t mangle -nvxL 2>/dev/null); then
		traffic_pair=$(printf '%s\n' "$mangle_out" | awk '
			/^Chain SHADOWSOCKS_STAT_OUT / { c="out"; has_out=1; next }
			/^Chain SHADOWSOCKS_STAT_IN /  { c="in";  has_in=1;  next }
			/^Chain / { c=""; next }
			c=="out" && $3=="RETURN" { tx += $2 + 0 }
			c=="in"  && $3=="RETURN" { rx += $2 + 0 }
			END { if (has_out && has_in) printf "%.0f %.0f", tx + 0, rx + 0; else printf "- -" }
		')
		tx_b=${traffic_pair%% *}
		rx_b=${traffic_pair#* }
		case "$tx_b" in ''|*[!0-9]*) tx_b="-" ;; esac
		case "$rx_b" in ''|*[!0-9]*) rx_b="-" ;; esac
	fi
	if [ "$alive" != "1" ] || [ "$tcp3333" != "1" ]; then
		c_state="crit"
	elif [ "$log_err" = "1" ]; then
		c_state="warn"
	elif [ "$c_limit" -gt 0 ] && [ "$rss_kb" != "-" ] && awk -v r="$rss_kb" -v lim="$c_limit" 'BEGIN { exit !((r + 0) * 100 >= (lim + 0) * 1024 * 80) }' </dev/null; then
		c_state="warn"
	elif [ "$free_kb" != "-" ] && [ "$free_kb" -lt 30720 ]; then
		c_state="warn"
	fi
	sample_time=$(date '+%H:%M:%S' 2>/dev/null || echo '--:--:--')
	CORE_SNAPSHOT="v=1 gen=$c_gen core=$c_core ver=$c_ver state=$c_state alive=$alive tcp3333=$tcp3333 socks=$socks_ok rss_kb=$rss_kb free_kb=$free_kb limit_mb=$c_limit up_s=$up_s log_err=$log_err tcp_pkts=$tcp_pkts tx_b=$tx_b rx_b=$rx_b time=$sample_time"
}

[ "$ENABLE" = "1" ] || { PTEXT="插件未启用"; write_out; }
sample_core_runtime
case "$STATE" in
	""|disabled|off) PTEXT="当前未启用UDP透明代理"; write_out ;;
	degraded_node|degraded_plugin) PROBE=unsupported; PTEXT="$STATE_TEXT"; write_out ;;
	degraded_kernel) PROBE=fail; PTEXT="$STATE_TEXT"; write_out ;;
	quic|quic_game|full|game) ;;
	*) PROBE=warn; PTEXT="UDP状态未知，请重新应用配置"; write_out ;;
esac

proc_udp_has_3333(){
	ss_udp_core_ready
}
udp_probe_conflicting_rules(){
	# 启动和运行时共用同一IPv4判据。这里只报告，不修改第三方策略。
	awk -v priority=100 -f /koolshare/scripts/ss_udp_policy.awk
}
MISS=""
add_miss(){ MISS="${MISS:+$MISS;}$1"; }
udp3333_ok=0
i=0
while [ "$i" -lt 4 ]; do
	if proc_udp_has_3333; then udp3333_ok=1; break; fi
	i=$((i + 1))
	[ "$i" -lt 4 ] && sleep 1
done
[ "$udp3333_ok" = "1" ] || add_miss "本次核心未持有可接收LAN流量的UDP/3333监听（身份或绑定地址不符）"
POLICY_RULES_RC=0
POLICY_RULES=$(ip rule show 2>/dev/null) || POLICY_RULES_RC=$?
if [ "$POLICY_RULES_RC" != "0" ]; then
	add_miss "无法读取系统策略规则（ip rule show 失败）"
else
	if ! printf '%s\n' "$POLICY_RULES" | grep -qE '^100:[[:space:]]+from all fwmark (0x0*7|7)(/0xffffffff)? lookup 310[[:space:]]*$'; then
		add_miss "缺少优先级100的fwmark 0x07到table310策略规则，请重新应用配置"
	fi
	if ! POLICY_CONFLICTS=$(printf '%s\n' "$POLICY_RULES" | udp_probe_conflicting_rules); then
		add_miss "无法检查UDP策略优先级"
	elif [ -n "$POLICY_CONFLICTS" ]; then
		add_miss "优先级100之前或同级存在其它策略规则冲突，或fwmark 0x07/table310被占用"
	fi
fi
LOCAL_ROUTES_RC=0
LOCAL_ROUTES=$(ip route show table 310 2>/dev/null) || LOCAL_ROUTES_RC=$?
if [ "$LOCAL_ROUTES_RC" != "0" ]; then
	add_miss "无法读取table310路由（ip route show失败）"
else
	if ! printf '%s\n' "$LOCAL_ROUTES" | grep -qE '^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$'; then
		add_miss "缺少table310本机默认路由"
	fi
	if [ -n "$(printf '%s\n' "$LOCAL_ROUTES" | grep -vE '^$|^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$')" ]; then
		add_miss "table310中存在其它路由"
	fi
fi
HOOKS=$(iptables -t mangle -S PREROUTING 2>/dev/null)
if ! printf '%s\n' "$HOOKS" | grep -qE '^-A PREROUTING .* -j SHADOWSOCKS$'; then
	add_miss "缺少插件mangle入口"
fi
# 每次应用保存真实生成的入口、ACL及所用模式链，逐条核验顺序和边界。
# 主链被删、ACL跳转被删或当前模式链被清空，都不能由其它正常链掩盖。
ALL_RULES=$(iptables -t mangle -S 2>/dev/null)
CURRENT_RULES=$(printf '%s\n' "$ALL_RULES" | awk -f /koolshare/scripts/ss_udp_rules.awk)
RULE_CHECK=$?
if [ "$RULE_CHECK" = 2 ]; then
	add_miss "插件入口前有可能截断LAN UDP的外部规则，请检查mangle PREROUTING及其跳转链"
elif [ "$RULE_CHECK" != 0 ]; then
	add_miss "插件模式链内TPROXY规则缺失或UDP/3333、标记0x07不匹配"
fi
EXPECTED_FILE="${SS_UDP_RULES_FILE:-/tmp/ss_udp_rules.expected}"
if [ ! -s "$EXPECTED_FILE" ]; then
	add_miss "缺少本次UDP规则基线，请重新应用配置"
elif [ "$RULE_CHECK" = 0 ] && [ "$CURRENT_RULES" != "$(cat "$EXPECTED_FILE")" ]; then
	add_miss "本次UDP入口、ACL或当前模式链发生变化，请重新应用配置"
fi
if [ -n "$MISS" ]; then
	PROBE=fail; PTEXT="UDP透明代理未就绪：$(echo "$MISS" | sed 's/;/、/g')"; write_out
fi

clean_uint(){
	case "$1" in
		''|*[!0-9]*) printf '0' ;;
		*) printf '%s' "$1" ;;
	esac
}
valid_uint(){
	case "$1" in
		''|*[!0-9]*) return 1 ;;
		*) return 0 ;;
	esac
}
sum_pkts(){
	awk 'function num(v) {
		if (v ~ /[Kk]$/) return substr(v,1,length(v)-1)*1000
		if (v ~ /[Mm]$/) return substr(v,1,length(v)-1)*1000000
		if (v ~ /[Gg]$/) return substr(v,1,length(v)-1)*1000000000
		return v+0
	} {s+=num($1)} END {printf "%.0f",s+0}'
}
read_tproxy_pkts(){
	local chain out part nums=""
	for chain in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
		out=$(iptables -t mangle -nvxL "$chain" 2>/dev/null) || return 1
		part=$(printf '%s\n' "$out" | awk '$3=="TPROXY" {print $1}')
		if [ -n "$part" ]; then
			nums="${nums}${part}
"
		fi
	done
	printf '%s' "$nums" | sum_pkts
}
read_game_pkts(){
	local out
	out=$(iptables -t mangle -nvxL PREROUTING 2>/dev/null) || return 1
	printf '%s\n' "$out" | awk '$3=="SHADOWSOCKS" && /multiport/ {print $1}' | sum_pkts
}
read_fwd_tail_pkts(){
	local chain out part nums=""
	for chain in SHADOWSOCKS_FWD_GFW SHADOWSOCKS_FWD_CHN SHADOWSOCKS_FWD_GAM SHADOWSOCKS_FWD_GLO SHADOWSOCKS_FWD_HOM; do
		out=$(iptables -t filter -nvxL "$chain" 2>/dev/null) || return 1
		part=$(printf '%s\n' "$out" | awk '$3=="RETURN" && $4=="udp" && $6=="*" && $7=="*" && $8=="0.0.0.0/0" && $9=="0.0.0.0/0" && NF==9 {print $1}')
		if [ -n "$part" ]; then
			nums="${nums}${part}
"
		fi
	done
	printf '%s' "$nums" | sum_pkts
}
NOW_T=$(date +%s 2>/dev/null)
case "$NOW_T" in ''|*[!0-9]*) NOW_T=0 ;; esac
SOCKET_UP=$(cut -d. -f1 /proc/uptime 2>/dev/null)
SOCKET_SAMPLE=$(ss_udp_drops_sample "$(dbus get ss_runtime_udp_socket_sample 2>/dev/null)" "$SOCKET_UP" 2>/dev/null) || SOCKET_SAMPLE=""
# 规则重建时 ssconfig 清空基线；这里还处理计数器回绕及损坏的历史值。
# 基线写入延迟到 write_out 短锁内提交，防止过期探针覆盖新代际基线。
measure_delta(){
	local key="$1" current prev previous_time
	current=$(clean_uint "$2")
	prev=$(dbus get "ss_runtime_udp_probe_${key}_prev" 2>/dev/null)
	previous_time=$(dbus get "ss_runtime_udp_probe_${key}_prev_t" 2>/dev/null)
	case "$prev" in ''|*[!0-9]*) prev="$current" ;; esac
	case "$previous_time" in ''|*[!0-9]*) previous_time="$NOW_T" ;; esac
	ELAPSED=$((NOW_T - previous_time))
	[ "$ELAPSED" -ge 0 ] || ELAPSED=0
	# BusyBox awk 在 printf 参数内直接使用 >=/三元运算可能解析失败并输出空串；先用显式数值变量求差。
	DELTA=$(awk -v now="$current" -v old="$prev" 'BEGIN { n = now + 0; o = old + 0; if (n >= o) d = n - o; else d = n; printf "%.0f", d }' </dev/null)
	DELTA=$(clean_uint "$DELTA")
	if [ "$ELAPSED" -ge 60 ] || [ "$previous_time" = "$NOW_T" ] || awk -v now="$current" -v old="$prev" 'BEGIN { n = now + 0; o = old + 0; if (n < o) exit 0; exit 1 }' </dev/null; then
		if [ "$key" = "tproxy" ]; then
			NEW_TP_PREV="$current"
			NEW_TP_PREV_T="$NOW_T"
		elif [ "$key" = "game" ]; then
			NEW_GAME_PREV="$current"
			NEW_GAME_PREV_T="$NOW_T"
		fi
	fi
}
PROBE=ok
if TP_PKTS=$(read_tproxy_pkts) && valid_uint "$TP_PKTS"; then
	UDP_PKTS="$TP_PKTS"
	measure_delta tproxy "$TP_PKTS"
	PTEXT="UDP链路就绪；插件TPROXY累计命中${TP_PKTS}包"
	if awk -v d="$DELTA" 'BEGIN { if ((d + 0) > 0) exit 0; exit 1 }' </dev/null; then
		PROBE=flow
		PTEXT="$PTEXT，最近${ELAPSED}秒新增${DELTA}包"
	else
		PTEXT="$PTEXT，本次采样尚无新增命中"
	fi
else
	UDP_PKTS="unknown"
	PTEXT="UDP链路就绪；插件TPROXY计数本次读取失败（保留上次基线，未计入增量）"
fi
if [ "$STATE" = "quic_game" ]; then
	if GAME_PKTS_VAL=$(read_game_pkts) && valid_uint "$GAME_PKTS_VAL"; then
		GAME_PKTS="$GAME_PKTS_VAL"
		measure_delta game "$GAME_PKTS"
		PTEXT="$PTEXT；Game端口入口累计${GAME_PKTS}包（按ACL/黑白名单分流，入口命中不代表游戏已代理）"
		# 只有整次应用后仍未命中Game端口且代理目标范围内存在未接管UDP时才提示检查；
		# 无法确认这些包属于游戏，不能把端口错误或只出不回当成确定结论。
		# 父链未匹配 ACL 的流量及模式链中的地区直连 RETURN 都不能计入。
		if FWD_TAIL=$(read_fwd_tail_pkts) && valid_uint "$FWD_TAIL"; then
			if [ "$GAME_PKTS" = "0" ] && awk -v n="$FWD_TAIL" 'BEGIN { if ((n + 0) > 200) exit 0; exit 1 }' </dev/null; then
				PROBE=warn
				PTEXT="$PTEXT；Game端口尚未命中，代理目标范围内未接管UDP累计${FWD_TAIL}包。若游戏正在运行，请核对真实目的端口；这些流量也可能来自其它应用。"
			fi
		else
			PTEXT="$PTEXT；未接管UDP计数本次读取失败，跳过Game未命中告警"
		fi
	else
		GAME_PKTS="unknown"
		PTEXT="$PTEXT；Game端口入口计数本次读取失败（保留上次基线，跳过未命中告警）"
	fi
fi
PTEXT="$PTEXT。此检查不验证远端UDP应答。"
write_out
