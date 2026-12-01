#!/bin/sh
# UDP 状态分为配置结果与运行时就绪情况；QUIC 档也必须检查真实链路。
# 计数只能证明本机入口/TPROXY 命中，不能证明远端回应或游戏端到端成功。
source /koolshare/scripts/base.sh

STATE=$(dbus get ss_runtime_udp_state 2>/dev/null)
STATE_TEXT=$(dbus get ss_runtime_udp_text 2>/dev/null)
ENABLE=$(dbus get ss_basic_enable 2>/dev/null)
PROBE=off
PTEXT=""
write_out(){
	dbus set ss_runtime_udp_probe="$PROBE" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_text="$PTEXT" >/dev/null 2>&1
	dbus set ss_runtime_udp_probe_time="$(TZ=UTC-8 date '+%H:%M:%S')" >/dev/null 2>&1
	exit 0
}
[ "$ENABLE" = "1" ] || { PTEXT="插件未启用"; write_out; }
case "$STATE" in
	""|disabled|off) PTEXT="当前未启用UDP透明代理"; write_out ;;
	degraded_node|degraded_plugin) PROBE=unsupported; PTEXT="$STATE_TEXT"; write_out ;;
	degraded_kernel) PROBE=fail; PTEXT="$STATE_TEXT"; write_out ;;
	quic|quic_game|full|game) ;;
	*) PROBE=warn; PTEXT="UDP状态未知，请重新应用配置"; write_out ;;
esac

proc_udp_has_3333(){
	for f in /proc/net/udp /proc/net/udp6; do
		[ -r "$f" ] || continue
		awk 'NR>1 { n=split($2,a,":"); if (toupper(a[n])=="0D05") { found=1; exit } }
		     END { exit(found ? 0 : 1) }' "$f" 2>/dev/null && return 0
	done
	return 1
}
udp_probe_conflicting_rules(){
	# 与 ssconfig.sh 的 udp_conflicting_rules 使用相同判据；启动后其它插件
	# 仍可能占用 table310 或增加能匹配 mark=7 的掩码规则。这里只报告，不修路由。
	awk '
	function number(s, n,i,c) {
		if (s !~ /^0[xX]/) return s+0
		s=tolower(substr(s,3)); n=0
		for(i=1;i<=length(s);i++) {c=index("0123456789abcdef",substr(s,i,1))-1; n=n*16+c}
		return n
	}
	function band(a,b, n,p) {
		n=0; p=1
		while(a>0 && b>0) {if(a%2 && b%2) n+=p; a=int(a/2); b=int(b/2); p*=2}
		return n
	}
	{
		if ($0 ~ /^[0-9]+:[[:space:]]+from all fwmark (0x0*7|7)(\/0xffffffff)? lookup 310[[:space:]]*$/) next
		conflict=($0 ~ /lookup 310( |$)/)
		for(i=1;i<NF;i++) if($i=="fwmark") {
			count=split($(i+1),parts,"/"); mark=number(parts[1]); mask=(count>1 ? number(parts[2]) : 4294967295)
			if(band(7,mask)==band(mark,mask)) conflict=1
		}
		if(conflict) print
	}'
}
MISS=""
add_miss(){ MISS="${MISS:+$MISS;}$1"; }
udp3333_ok=0
i=0
while [ "$i" -lt 4 ]; do
	if proc_udp_has_3333; then udp3333_ok=1; break; fi
	# 只有 /proc 不可读时才依赖可选的 netstat，避免梅林缺共享库时的误报。
	if [ ! -r /proc/net/udp ] && netstat -unl 2>/dev/null | grep -qE '[:.]3333[[:space:]]'; then
		udp3333_ok=1; break
	fi
	i=$((i + 1))
	[ "$i" -lt 4 ] && sleep 1
done
[ "$udp3333_ok" = "1" ] || add_miss "核心未监听UDP/3333"
POLICY_RULES=$(ip rule show 2>/dev/null)
if ! printf '%s\n' "$POLICY_RULES" | grep -qE '^[0-9]+:[[:space:]]+from all fwmark (0x0*7|7)(/0xffffffff)? lookup 310[[:space:]]*$'; then
	add_miss "缺少fwmark 0x07到table310的策略规则"
fi
if [ -n "$(printf '%s\n' "$POLICY_RULES" | udp_probe_conflicting_rules)" ]; then
	add_miss "fwmark 0x07或table310与其它策略规则冲突"
fi
LOCAL_ROUTES=$(ip route show table 310 2>/dev/null)
if ! printf '%s\n' "$LOCAL_ROUTES" | grep -qE '^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$'; then
	add_miss "缺少table310本机默认路由"
fi
if [ -n "$(printf '%s\n' "$LOCAL_ROUTES" | grep -vE '^$|^local (default|0\.0\.0\.0/0) dev lo([[:space:]]+scope host)?[[:space:]]*$')" ]; then
	add_miss "table310中存在其它路由"
fi
HOOKS=$(iptables -t mangle -S PREROUTING 2>/dev/null)
if ! printf '%s\n' "$HOOKS" | grep -qE '^-A PREROUTING .* -j SHADOWSOCKS$'; then
	add_miss "缺少插件mangle入口"
fi
# 只接受本插件 action 链中的规则，不让其它插件的 TPROXY 掩盖本插件缺件。
TP_RULES=$(iptables -t mangle -S 2>/dev/null | grep -E '^-A SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM) .* -j TPROXY ')
# 每条规则的协议、端口和标记必须同时正确，不能让其它正常模式链掩盖损坏的链。
if ! printf '%s\n' "$TP_RULES" | awk '
	NF {
		found=1; udp=port=mark=0
		for(i=1;i<NF;i++) {
			if($i=="-p" && $(i+1)=="udp") udp=1
			if($i=="--on-port" && $(i+1)=="3333") port=1
			if($i=="--tproxy-mark" && $(i+1) ~ /^(0x0*7|7)(\/0xffffffff)?$/) mark=1
		}
		if(!udp || !port || !mark) bad=1
	}
	END {exit(found && !bad ? 0 : 1)}'; then
	add_miss "插件模式链内TPROXY规则缺失或UDP/3333、标记0x07不匹配"
fi
if [ "$STATE" = "quic" ] || [ "$STATE" = "quic_game" ]; then
	if ! printf '%s\n' "$HOOKS" | grep -E -- '--dport 443( |$)' | grep -qE -- '-j SHADOWSOCKS$'; then
		add_miss "缺少QUIC UDP/443入口"
	fi
fi
if [ "$STATE" = "quic_game" ]; then
	if ! printf '%s\n' "$HOOKS" | grep -E -- '--dports ' | grep -qE -- '-j SHADOWSOCKS$'; then
		add_miss "缺少Game端口入口"
	fi
fi
if [ -n "$MISS" ]; then
	PROBE=fail; PTEXT="UDP透明代理未就绪：$(echo "$MISS" | sed 's/;/、/g')"; write_out
fi

sum_pkts(){
	awk 'function num(v) {
		if (v ~ /[Kk]$/) return substr(v,1,length(v)-1)*1000
		if (v ~ /[Mm]$/) return substr(v,1,length(v)-1)*1000000
		if (v ~ /[Gg]$/) return substr(v,1,length(v)-1)*1000000000
		return v+0
	} {s+=num($1)} END {printf "%.0f",s+0}'
}
TP_PKTS=$(
	for chain in SHADOWSOCKS_GFW SHADOWSOCKS_CHN SHADOWSOCKS_GAM SHADOWSOCKS_GLO SHADOWSOCKS_HOM; do
		iptables -t mangle -nvxL "$chain" 2>/dev/null | awk '$3=="TPROXY" {print $1}'
	done | sum_pkts
)
NOW_T=$(date +%s)
case "$NOW_T" in ''|*[!0-9]*) NOW_T=0 ;; esac
# 规则重建时 ssconfig 清空基线；这里还处理计数器回绕及损坏的历史值。
measure_delta(){
	local key="$1" current="$2" prev previous_time
	prev=$(dbus get "ss_runtime_udp_probe_${key}_prev" 2>/dev/null)
	previous_time=$(dbus get "ss_runtime_udp_probe_${key}_prev_t" 2>/dev/null)
	case "$prev" in ''|*[!0-9]*) prev="$current" ;; esac
	case "$previous_time" in ''|*[!0-9]*) previous_time="$NOW_T" ;; esac
	ELAPSED=$((NOW_T - previous_time))
	[ "$ELAPSED" -ge 0 ] || ELAPSED=0
	DELTA=$(awk -v now="$current" -v old="$prev" 'BEGIN {printf "%.0f", now>=old ? now-old : now}')
	if [ "$ELAPSED" -ge 60 ] || [ "$previous_time" = "$NOW_T" ] || awk -v now="$current" -v old="$prev" 'BEGIN {exit(now<old ? 0 : 1)}'; then
		dbus set "ss_runtime_udp_probe_${key}_prev=$current" >/dev/null 2>&1
		dbus set "ss_runtime_udp_probe_${key}_prev_t=$NOW_T" >/dev/null 2>&1
	fi
}
measure_delta tproxy "$TP_PKTS"
PROBE=ok
PTEXT="UDP链路就绪；插件TPROXY累计命中${TP_PKTS}包"
if [ "$DELTA" != "0" ]; then
	PROBE=flow
	PTEXT="$PTEXT，最近${ELAPSED}秒新增${DELTA}包"
else
	PTEXT="$PTEXT，本次采样尚无新增命中"
fi
if [ "$STATE" = "quic_game" ]; then
	GAME_PKTS=$(iptables -t mangle -nvxL PREROUTING 2>/dev/null | awk '$3=="SHADOWSOCKS" && /multiport/ {print $1}' | sum_pkts)
	measure_delta game "$GAME_PKTS"
	PTEXT="$PTEXT；Game端口入口累计${GAME_PKTS}包（按ACL/黑白名单分流，入口命中不代表游戏已代理）"
	# 只有整次应用后仍未命中Game端口且代理目标范围内存在未接管UDP时才提示检查；
	# 无法确认这些包属于游戏，不能把端口错误或只出不回当成确定结论。
	# 父链未匹配 ACL 的流量及模式链中的地区直连 RETURN 都不能计入。
	FWD_TAIL=$(
		for chain in SHADOWSOCKS_FWD_GFW SHADOWSOCKS_FWD_CHN SHADOWSOCKS_FWD_GAM SHADOWSOCKS_FWD_GLO SHADOWSOCKS_FWD_HOM; do
			iptables -t filter -nvxL "$chain" 2>/dev/null | awk '$3=="RETURN" && $4=="udp" && $6=="*" && $7=="*" && $8=="0.0.0.0/0" && $9=="0.0.0.0/0" && NF==9 {print $1}'
		done | sum_pkts
	)
	if [ "$GAME_PKTS" = "0" ] && awk -v n="$FWD_TAIL" 'BEGIN {exit(n>200 ? 0 : 1)}'; then
		PROBE=warn
		PTEXT="$PTEXT；Game端口尚未命中，代理目标范围内未接管UDP累计${FWD_TAIL}包。若游戏正在运行，请核对真实目的端口；这些流量也可能来自其它应用。"
	fi
fi
PTEXT="$PTEXT。此检查不验证远端UDP应答。"
write_out
