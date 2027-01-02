#!/bin/sh

# Read decoded JSON from stdin. These tags were reserved by the removed local
# aggregate generator. Ordinary blackhole outbounds and other xagg_* tags remain
# valid; this check does not remove or rewrite the user's saved JSON.
# The firmware jq has no regex library, so check the numbered suffix as ASCII.
ss_xray_is_retired_aggregate(){
	jq -e '
		((.outbounds? | if type == "array" then . else [] end)
		 + (.outbound? | if type == "object" then [.] else [] end))
		| any(.[];
			(.tag? | if type == "string"
			 then (. == "xagg_meta" or
				(startswith("xagg_") and
				 (.[5:] | length > 0 and
				  (explode | all(.[]; . >= 48 and . <= 57)))))
			 else false end))
	' >/dev/null 2>&1
}

ss_xray_trim(){
	printf '%s' "$1" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//'
}

# IPv4-only plugin: reject IPv6 literals, including the bracket form used by Hysteria2.
ss_server_is_ipv6(){
	local host="$1"
	case "$host" in
		\[*\]*) host=${host#\[}; host=${host%\]} ;;
	esac
	case "$host" in
		*:*) return 0 ;;
	esac
	return 1
}

ss_reject_ipv6_server(){
	local host="$1"
	if ss_server_is_ipv6 "$host"; then
		echo_date "本插件不支持 IPv6 节点地址，请改用域名或 IPv4。" >&2
		return 1
	fi
	return 0
}

# Extract the effective non-empty outbounds array from a decoded custom Xray JSON
# file (or stdin). Detection and generation share this legacy fallback contract.
# Both runtime and webtest enforce the same outbounds-only contract (dropping
# arbitrary top-level routing/dns/policy/stats/observatory fields).
ss_xray_extract_outbounds(){
	jq -ec '
	if (.outbounds? | type) == "array" and (.outbounds | length) > 0 then
		.outbounds
	elif (.outbound? | type) == "object" then
		[ .outbound ]
	else
		empty
	end
	' "$@" 2>/dev/null
}

# Validate that the primary proxy outbound uses a supported address layout for
# plugin bootstrap/reboot/stat helpers: VLESS accepts either legacy settings.vnext
# or Xray 25.9.11+/26.12.22+ flat settings (address/port/id); VMess keeps vnext
# and Trojan/SOCKS/SS keep servers. Skips only a helper freedom outbound tagged "fragment".
ss_xray_validate_custom_outbounds(){
	local outbounds status
	SS_XRAY_CUSTOM_ERR=""
	outbounds=$(ss_xray_extract_outbounds "$@") || { SS_XRAY_CUSTOM_ERR="自定义JSON缺少有效outbounds配置。"; return 1; }
	status=$(printf '%s\n' "$outbounds" | jq -r '
		def trim:
			if type == "string" then
				explode
				| until(length == 0 or (.[0] != 32 and .[0] != 9 and .[0] != 10 and .[0] != 13); .[1:])
				| until(length == 0 or (.[-1] != 32 and .[-1] != 9 and .[-1] != 10 and .[-1] != 13); .[:-1])
				| implode
			else "" end;
		def valid_port:
			(type == "number") and (. >= 1) and (. <= 65535)
			and ((tostring | index(".")) == null)
			and ((tostring | index("e")) == null)
			and ((tostring | index("E")) == null);
		(map(select((.protocol // "") != "freedom" or (.tag // "") != "fragment")) | .[0] // {}) as $o
		| ($o.protocol // "") as $p
		| ($o.settings | if type == "object" then . else {} end) as $s
		| def has_vnext:
			(($s.vnext | type) == "array" and ($s.vnext | length) > 0
			 and (($s.vnext[0] | if type == "object" then .address else null end) | trim | length > 0));
		  def has_flat_vless:
			(($s | has("vnext") | not)
			 and (($s.address | trim | length) > 0)
			 and ($s.port | valid_port)
			 and (($s.id | trim | length) > 0));
		  def addr:
			if $p == "vless" then
				if has_vnext then ($s.vnext[0].address // "")
				elif (($s.address | type) == "string") then $s.address
				else "" end
			elif $p == "vmess" then ($s.vnext[0].address // "")
			elif ($p == "socks" or $p == "trojan" or $p == "trojan-go" or $p == "shadowsocks") then ($s.servers[0].address // "")
			else "" end;
		  def ipv6: (addr | index(":")) != null;
		  def ws_host:
			if ($o.streamSettings.network // "") == "ws" then
				(($o.streamSettings.wsSettings.host | trim) as $h1
				 | if $h1 != "" then $h1
				   else (($o.streamSettings.wsSettings.headers.Host | trim) as $h2
				         | if $h2 != "" then $h2 else ($o.streamSettings.wsSettings.headers.host | trim) end)
				   end)
			else "" end;
		  def sni:
			(($o.streamSettings.security // "none") as $sec
			 | if $sec == "tls" then
				(($o.streamSettings.tlsSettings.serverName | trim) as $sn
				 | if $sn != "" then $sn else ws_host end)
			   elif $sec == "reality" then ($o.streamSettings.realitySettings.serverName | trim)
			   else "ok" end);
		  if ipv6 then "IPV6"
		  elif $p == "vless" then
			if (has_vnext or has_flat_vless) then
				if ((($o.streamSettings.security // "none") == "tls" or ($o.streamSettings.security // "none") == "reality") and sni == "") then "SNI" else "OK" end
			else "BAD_VLESS" end
		  elif $p == "vmess" then
			if has_vnext then
				if ((($o.streamSettings.security // "none") == "tls" or ($o.streamSettings.security // "none") == "reality") and sni == "") then "SNI" else "OK" end
			else "BAD_VNEXT:" + $p end
		  elif ($p == "socks" or $p == "trojan" or $p == "trojan-go" or $p == "shadowsocks") then
			if (($s.servers | type) == "array" and ($s.servers | length) > 0
			    and (($s.servers[0] | if type == "object" then .address else null end) | trim | length > 0)) then
				if ((($o.streamSettings.security // "none") == "tls" or ($o.streamSettings.security // "none") == "reality") and sni == "") then "SNI" else "OK" end
			else "BAD_SERVERS:" + $p end
		  else "OK" end
	' 2>/dev/null) || { SS_XRAY_CUSTOM_ERR="自定义JSON出站结构解析失败。"; return 1; }
	case "$status" in
		OK) return 0 ;;
		BAD_VLESS)
			SS_XRAY_CUSTOM_ERR="自定义JSON的 vless 主出站缺少有效节点结构（需要标准 settings.vnext[0].address 或 flat settings.address/port/id），请检查配置。"
			return 1 ;;
		BAD_VNEXT:*)
			SS_XRAY_CUSTOM_ERR="自定义JSON的 ${status#BAD_VNEXT:} 主出站缺少标准 settings.vnext[0].address 结构（本插件暂不支持简式 settings.address 写法），请改用标准 vnext/users 结构。"
			return 1 ;;
		BAD_SERVERS:*)
			SS_XRAY_CUSTOM_ERR="自定义JSON的 ${status#BAD_SERVERS:} 主出站缺少标准 settings.servers[0].address 结构（本插件暂不支持简式 settings.address 写法），请改用标准 servers 结构。"
			return 1 ;;
		IPV6)
			SS_XRAY_CUSTOM_ERR="本插件不支持 IPv6 节点地址，请改用域名或 IPv4。"
			return 1 ;;
		SNI)
			SS_XRAY_CUSTOM_ERR="自定义JSON的 TLS/REALITY 出站缺少 SNI（serverName），请补全后再保存。"
			return 1 ;;
		*)
			SS_XRAY_CUSTOM_ERR="自定义JSON出站结构无效。"
			return 1 ;;
	esac
}

# Returns 0 when the actual default outbound (index 0) uses ordinary
# xtls-rprx-vision (which Xray unconditionally rejects for UDP/443 QUIC traffic).
ss_xray_is_plain_vision_stdin(){
	local outbounds
	outbounds=$(ss_xray_extract_outbounds) || return 1
	printf '%s\n' "$outbounds" | jq -e '
		(.[0] // {}) as $o
		| ($o.protocol == "vless")
		  and ((if ($o.settings.vnext | type) == "array" then ($o.settings.vnext[0].users[0].flow // "")
		        else ($o.settings.flow // "") end) == "xtls-rprx-vision")
	' >/dev/null 2>&1
}

ss_xray_is_plain_vision_config(){
	[ -r "$1" ] && ss_xray_is_plain_vision_stdin < "$1"
}

# Returns 0 when the current manual node settings are eligible for QUIC auto-probe:
# manual VLESS + TCP (non-HTTP) + TLS/REALITY with xtls-rprx-vision or -udp443.
ss_xray_quic_auto_eligible(){
	local net="${ss_basic_v2ray_network:-tcp}" sec="${ss_basic_v2ray_network_security:-none}" head flow
	[ "$ss_basic_type" = "3" ] && [ "$SS2022" != "Y" ] && [ "$ss_basic_v2ray_use_json" = "0" ] &&
		[ "$ss_basic_v2ray_protocol" = "vless" ] || return 1
	head=$(ss_xray_trim "${ss_basic_v2ray_headtype_tcp:-none}")
	[ -n "$head" ] || head="none"
	flow=$(ss_xray_trim "${ss_basic_v2ray_network_flow:-}")
	[ "$net" = "tcp" ] && [ "$head" != "http" ] && { [ "$sec" = "tls" ] || [ "$sec" = "reality" ]; } &&
		{ [ "$flow" = "xtls-rprx-vision" ] || [ "$flow" = "xtls-rprx-vision-udp443" ]; }
}

# Returns 0 when a decoded custom Xray JSON on stdin has an eligible default outbound
# (outbounds[0] itself — never skipping a leading fragment/freedom outbound) that is
# single-target VLESS (vnext or flat) + TCP (non-HTTP) + TLS/REALITY + Vision with no colliding agentout-udp tag.
ss_xray_custom_quic_auto_eligible_stdin(){
	local outbounds
	outbounds=$(ss_xray_extract_outbounds) || return 1
	printf '%s\n' "$outbounds" | jq -e '
		def vless_flow:
			if (.settings.vnext | type) == "array" then (.settings.vnext[0].users[0].flow // "")
			else (.settings.flow // "") end;
		. as $outs
		| ($outs | length > 0)
		  and ($outs | all(.[]; (.tag // "") != "agentout-udp"))
		  and (($outs[0] // {}) as $o
		       | ($o.protocol == "vless")
		         and (($o.settings | type) == "object")
		         and (((($o.settings.vnext | type) == "array") and (($o.settings.vnext | length) == 1)
		               and (($o.settings.vnext[0].users | type) == "array") and (($o.settings.vnext[0].users | length) == 1))
		              or (($o.settings | has("vnext") | not)
		                  and (($o.settings.address | type) == "string") and (($o.settings.address | length) > 0)
		                  and (($o.settings.id | type) == "string") and (($o.settings.id | length) > 0)))
		         and (($o.streamSettings.network // "tcp") == "tcp")
		         and (($o.streamSettings.tcpSettings.header.type // "none") != "http")
		         and ((($o.streamSettings.security // "none") == "tls") or (($o.streamSettings.security // "none") == "reality"))
		         and ((($o | vless_flow) == "xtls-rprx-vision")
		              or (($o | vless_flow) == "xtls-rprx-vision-udp443")))
	' >/dev/null 2>&1
}

# Shared by runtime and webtest. Generate JSON with jq arguments, never by
# interpolating credentials/headers into JSON text. Uses firmware jq 1.5.
ss_xray_outbounds(){
	local protocol="$1" network="${ss_basic_v2ray_network:-tcp}"
	local security="${ss_basic_v2ray_network_security:-none}"
	local host_first server port sni flow concurrency alterid uuid publickey shortid tcpheader mux_enabled fingerprint
	server=$(ss_xray_trim "$ss_basic_server")
	port=$(ss_xray_trim "$ss_basic_port")
	uuid=$(ss_xray_trim "$ss_basic_v2ray_uuid")
	alterid=$(ss_xray_trim "${ss_basic_v2ray_alterid:-0}")
	[ -n "$alterid" ] || alterid="0"
	host_first=$(printf '%s' "$ss_basic_v2ray_network_host" | sed 's/,.*//;s/^[[:space:]]*//;s/[[:space:]]*$//')
	sni=$(ss_xray_trim "$ss_basic_v2ray_network_tlshost")
	flow=$(ss_xray_trim "${ss_basic_v2ray_network_flow:-}")
	fingerprint=$(ss_xray_trim "${ss_basic_fingerprint:-}")
	tcpheader=$(ss_xray_trim "${ss_basic_v2ray_headtype_tcp:-none}")
	[ -n "$tcpheader" ] || tcpheader="none"
	publickey=$(ss_xray_trim "$ss_basic_xray_publicKey")
	shortid=$(ss_xray_trim "$ss_basic_xray_shortId")
	if [ -z "$server" ]; then
		echo_date "节点服务器地址不能为空。" >&2; return 1
	fi
	ss_reject_ipv6_server "$server" || return 1
	case "$port" in
		''|0*|*[!0-9]*) echo_date "节点端口无效（必须为 1-65535 整数）：$port" >&2; return 1 ;;
	esac
	if [ "${#port}" -gt 5 ] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
		echo_date "节点端口无效（必须为 1-65535 整数）：$port" >&2; return 1
	fi
	case "$protocol" in
	vmess|vless)
		if [ -z "$uuid" ]; then
			echo_date "节点用户 ID（UUID）不能为空。" >&2; return 1
		fi
		if [ "$protocol" = "vmess" ]; then
			case "$alterid" in
				''|*[!0-9]*) echo_date "VMess alterId 无效（必须为非负整数）：$alterid" >&2; return 1 ;;
			esac
		fi
		case "$network" in
			h2|kcp) echo_date "当前Xray不支持旧 $network 模板；请使用服务器支持的TCP/WS/gRPC或自定义JSON。" >&2; return 1 ;;
			tcp|ws|grpc) ;;
			*) echo_date "不支持的传输协议：$network" >&2; return 1 ;;
		esac
		if [ "$security" = "reality" ]; then
			if [ "$protocol" != "vless" ]; then
				echo_date "REALITY仅支持VLESS节点。" >&2; return 1
			fi
			if [ "$network" = "ws" ]; then
				echo_date "REALITY仅支持TCP或gRPC传输，不支持WebSocket。" >&2; return 1
			fi
			if [ "$network" = "tcp" ] && [ "$tcpheader" = "http" ]; then
				echo_date "REALITY不支持TCP HTTP伪装头。" >&2; return 1
			fi
			case "$publickey" in
				''|*[!A-Za-z0-9_-]*) echo_date "REALITY publicKey 必须为 43 位无填充 Base64URL 字符串。" >&2; return 1 ;;
			esac
			if [ "${#publickey}" -ne 43 ]; then
				echo_date "REALITY publicKey 必须为 43 位无填充 Base64URL 字符串。" >&2; return 1
			fi
			if [ -n "$shortid" ]; then
				case "$shortid" in
					*[!0-9a-fA-F]*) echo_date "REALITY shortId 必须为偶数位十六进制字符串（最多16位）。" >&2; return 1 ;;
				esac
				if [ "${#shortid}" -gt 16 ] || [ $(( ${#shortid} % 2 )) -ne 0 ]; then
					echo_date "REALITY shortId 必须为偶数位十六进制字符串（最多16位）。" >&2; return 1
				fi
			fi
		fi
		[ -z "$sni" ] && [ "$network" = "ws" ] && sni="$host_first"
		;;
	trojan|trojan-go)
		security=tls; network=tcp; sni=$(ss_xray_trim "$ss_basic_trojan_sni"); flow=""
		if [ "$protocol" = "trojan-go" ]; then
			[ "$ss_basic_trojan_network" = "1" ] && network=ws
			[ -z "$sni" ] && sni="$host_first"
		fi
		;;
	shadowsocks) security=none; network=tcp; flow="" ;;
	*) return 1 ;;
	esac
	[ "$security" = "none" ] && security=""
	[ "$flow" = "none" ] && flow=""
	if [ "$security" = "reality" ]; then
		case "$fingerprint" in
			""|none) fingerprint="chrome" ;;
		esac
	fi
	if [ "$security" = "tls" ] || [ "$security" = "reality" ]; then
		if [ -z "$sni" ]; then
			echo_date "TLS/REALITY 需要填写 SNI（serverName），不能为空。" >&2
			return 1
		fi
	fi
	if [ -n "$flow" ]; then
		if [ "$protocol" != "vless" ] || [ "$network" != "tcp" ] || [ "$tcpheader" = "http" ] || { [ "$security" != "tls" ] && [ "$security" != "reality" ]; }; then
			echo_date "提示：当前传输/安全组合不支持流控（$flow），已自动忽略残留流控字段。" >&2
			flow=""
		fi
	fi
	if [ "$ss_basic_fragment" = "1" ] && { [ "$security" != "tls" ] || [ "$protocol" = "trojan-go" ] || [ "$protocol" = "shadowsocks" ]; }; then
		echo_date "Fragment仅支持VMess/VLESS/Trojan的TLS传输。" >&2; return 1
	fi
	mux_enabled="${ss_basic_v2ray_mux_enable:-0}"
	case "$protocol" in
		vmess|vless|trojan-go) ;;
		*) mux_enabled="0" ;;
	esac
	if [ -n "$flow" ] && [ "$mux_enabled" = "1" ]; then
		echo_date "提示：VLESS 流控（$flow）与 Mux 多路复用不兼容，已自动关闭 Mux。" >&2
		mux_enabled="0"
	fi
	if [ "$mux_enabled" = "1" ]; then
		concurrency=$(ss_xray_trim "${ss_basic_v2ray_mux_concurrency:-8}")
		[ -n "$concurrency" ] || concurrency="8"
		case "$concurrency" in
			''|0*|*[!0-9]*) echo_date "Mux 并发数无效（必须为正整数）：$concurrency" >&2; return 1 ;;
		esac
		if [ "${#concurrency}" -gt 4 ] || [ "$concurrency" -lt 1 ] || [ "$concurrency" -gt 1024 ]; then
			echo_date "Mux 并发数无效（范围 1-1024）：$concurrency" >&2; return 1
		fi
	else
		concurrency="8"
	fi
	jq -n \
		--arg protocol "$protocol" --arg server "$server" --arg port "$port" \
		--arg password "$ss_basic_password" --arg method "$ss_basic_method" \
		--arg uuid "$uuid" --arg alterid "$alterid" \
		--arg cipher "${ss_basic_v2ray_security:-auto}" --arg network "$network" --arg security "$security" \
		--arg host "$host_first" --arg hosts "$ss_basic_v2ray_network_host" --arg path "$ss_basic_v2ray_network_path" \
		--arg service "$ss_basic_v2ray_serviceName" --arg sni "$sni" --arg flow "$flow" \
		--arg fingerprint "$fingerprint" --arg insecure "$ss_basic_allowinsecure" \
		--arg publickey "$publickey" --arg shortid "$shortid" \
		--arg tcpheader "$tcpheader" --arg mux "$mux_enabled" \
		--arg concurrency "$concurrency" --arg fragment "$ss_basic_fragment" '
		def enabled($v): $v == "1";
		def tls: {allowInsecure:enabled($insecure),serverName:$sni}
			+ (if $protocol == "trojan-go" then {alpn:["http/1.1"]} else {} end)
			+ (if $fingerprint == "" or $fingerprint == "none" then {} else {fingerprint:$fingerprint} end);
		def transport: {network:$network,security:$security}
			+ (if $security == "tls" then {tlsSettings:tls}
			   elif $security == "reality" then {realitySettings:{serverName:$sni,fingerprint:$fingerprint,publicKey:$publickey,shortId:$shortid,spiderX:""}} else {} end)
			+ (if $network == "ws" then {wsSettings:{path:(if $protocol == "trojan-go" and $path != "" and ($path|startswith("/")|not) then "/"+$path else $path end),host:$host}}
			   elif $network == "grpc" then {grpcSettings:{multiMode:true,idle_timeout:13,serviceName:$service}}
			   elif $network == "tcp" and $tcpheader == "http" and ($protocol == "vmess" or $protocol == "vless") then
			     {tcpSettings:{header:{type:"http",request:{path:["/"],headers:{Host:($hosts|split(","))}}}}} else {} end)
			+ (if enabled($fragment) then {sockopt:{dialerProxy:"fragment"}} else {} end);
		def user: if $protocol == "vmess" then {id:$uuid,alterId:($alterid|tonumber),security:$cipher}
			else {id:$uuid,encryption:"none",level:1}
				+ (if $flow == "" then {} else {flow:$flow} end)
				+ (if $protocol == "vless" and $mux != "1" then {packetEncoding:"xudp"} else {} end)
			end;
		def settings:
			if $protocol == "vmess" or $protocol == "vless" then {vnext:[{address:$server,port:($port|tonumber),users:[user]}]}
			elif $protocol == "shadowsocks" then {servers:[{address:$server,port:($port|tonumber),method:$method,password:$password}]}
			else {servers:[{address:$server,port:($port|tonumber),password:$password}]}
			 + (if $protocol == "trojan-go" then {trojanGoMux:{enabled:enabled($mux),concurrency:($concurrency|tonumber),idle_timeout:60}} else {} end) end;
		[{tag:"agentout",protocol:$protocol,settings:settings,streamSettings:transport}
		 + (if $protocol == "vmess" or $protocol == "vless" then {mux:{enabled:enabled($mux),concurrency:($concurrency|tonumber)}}
		    elif $protocol == "trojan-go" then {mux:{enabled:false,concurrency:1}} else {} end)]
		+ (if enabled($fragment) then [{tag:"fragment",protocol:"freedom",settings:{fragment:{packets:"tlshello",length:"50-100",interval:"10-20"}},streamSettings:{sockopt:{mark:255}}}] else [] end)
	'
}

ss_xray_write_manual(){
	local protocol="$1" output="$2" socks_port="$3" redir="$4" udp="$5" dns_port="$6"
	local quic_auto="${7:-0}" qport1="${8:-23461}" qport2="${9:-23462}"
	local sniffing="${ss_basic_xray_sniffing:-0}" outbounds
	outbounds=$(ss_xray_outbounds "$protocol") || return 1
	if [ "$quic_auto" = "1" ] && [ "$udp" = "1" ] && [ "$protocol" = "vless" ]; then
		case "$qport1:$qport2" in
			''|0*|*:0*|*[!0-9:]*) return 1 ;;
		esac
		[ "$qport1" -ge 1 ] && [ "$qport1" -le 65535 ] && [ "$qport2" -ge 1 ] && [ "$qport2" -le 65535 ] && [ "$qport1" != "$qport2" ] || return 1
	else
		quic_auto="0"
	fi
	jq -n --argjson outbounds "$outbounds" --arg socks "$socks_port" --arg redir "$redir" --arg udp "$udp" \
		--arg dns "$dns_port" --arg sniff "$sniffing" --arg qauto "$quic_auto" --arg qp1 "$qport1" --arg qp2 "$qport2" '
		def sniff_cfg: if $sniff == "1" then {sniffing:{enabled:true,destOverride:["http","tls"],routeOnly:false}} else {} end;
		(($qauto == "1") and ($udp == "1") and (($outbounds[0].protocol // "") == "vless")
		 and ((($outbounds[0].settings.vnext[0].users[0].flow // "") == "xtls-rprx-vision")
		      or (($outbounds[0].settings.vnext[0].users[0].flow // "") == "xtls-rprx-vision-udp443"))) as $use_qauto
		| (if $use_qauto then
			[$outbounds[0], ($outbounds[0] | .tag = "agentout-udp" | .settings.vnext[0].users[0].flow = "xtls-rprx-vision-udp443")] + $outbounds[1:]
		   else $outbounds end) as $final_outbounds
		| {
			log:{access:"/dev/null",error:"/tmp/v2ray_log.log",loglevel:"error"},
			policy:{levels:{
				"0":{handshake:4,connIdle:180,uplinkOnly:1,downlinkOnly:2,bufferSize:4},
				"1":{handshake:4,connIdle:180,uplinkOnly:1,downlinkOnly:2,bufferSize:4}
			}},
			outbounds:$final_outbounds,
			inbounds:
			 ((if $socks != "" then [{tag:"in-socks",listen:"127.0.0.1",port:($socks|tonumber),protocol:"socks",settings:{auth:"noauth",udp:($redir == "1"),ip:"127.0.0.1"}}] else [] end)
			 + (if $redir == "1" then [{tag:"in-redir",listen:"0.0.0.0",port:3333,protocol:"dokodemo-door",settings:{network:"tcp",followRedirect:true},streamSettings:{sockopt:{tproxy:"redirect"}}} + sniff_cfg] else [] end)
			 + (if $udp == "1" then [{tag:"in-tproxy",listen:"0.0.0.0",port:3333,protocol:"dokodemo-door",settings:{network:"udp",followRedirect:true},streamSettings:{sockopt:{tproxy:"tproxy"}}}] else [] end)
			 + (if $use_qauto then [
				{tag:"in-quic-probe-1",listen:"127.0.0.1",port:($qp1|tonumber),protocol:"dokodemo-door",settings:{address:"www.cloudflare.com",port:443,network:"udp"}},
				{tag:"in-quic-probe-2",listen:"127.0.0.1",port:($qp2|tonumber),protocol:"dokodemo-door",settings:{address:"www.google.com",port:443,network:"udp"}}
			   ] else [] end)
			 + (if $dns != "" then [{tag:"in-dns",listen:"127.0.0.1",port:($dns|tonumber),protocol:"dokodemo-door",settings:{address:"8.8.8.8",port:53,network:"udp"}}] else [] end))
		}
		+ (if $use_qauto then {routing:{rules:[{type:"field",inboundTag:["in-tproxy","in-quic-probe-1","in-quic-probe-2"],outboundTag:"agentout-udp"}]}} else {} end)
	' > "$output.tmp" || { rm -f "$output.tmp"; return 1; }
	mv -f "$output.tmp" "$output"
}

ss_xray_write_custom(){
	local raw_file="$1" output="$2" socks_port="$3" redir="$4" udp="$5" dns_port="$6"
	local quic_auto="${7:-0}" qport1="${8:-23461}" qport2="${9:-23462}"
	local sniffing="${ss_basic_xray_sniffing:-0}" outbounds
	ss_xray_validate_custom_outbounds "$raw_file" || return 1
	outbounds=$(ss_xray_extract_outbounds "$raw_file") || return 1
	# Normalize empty/none REALITY fingerprint, drop conflicting Mux on VLESS Vision
	# outbounds (matching manual mode, for both vnext and flat), and add xudp for
	# legacy vnext VLESS when Mux is off while keeping any user-supplied packetEncoding.
	outbounds=$(printf '%s\n' "$outbounds" | jq -c '
		map(
			(if ((.streamSettings.security // "") == "reality")
			    and ((.streamSettings.realitySettings | type) == "object")
			    and (((.streamSettings.realitySettings.fingerprint // "") == "")
			         or ((.streamSettings.realitySettings.fingerprint // "") == "none")) then
				.streamSettings.realitySettings.fingerprint = "chrome"
			 else . end)
			| (if (.protocol == "vless") and ((.mux.enabled // false) == true)
			      and ((((.settings.vnext | type) == "array")
			            and ([.settings.vnext[]? | .users[]? | (.flow // "")]
			                 | any(.[]; . == "xtls-rprx-vision" or . == "xtls-rprx-vision-udp443")))
			           or (((.settings | type) == "object")
			               and ((.settings | has("vnext") | not))
			               and (((.settings.flow // "") == "xtls-rprx-vision")
			                    or ((.settings.flow // "") == "xtls-rprx-vision-udp443")))) then
				del(.mux)
			   else . end)
			| (if (.protocol == "vless") and ((.mux.enabled // false) != true)
			      and ((.settings.vnext | type) == "array") then
				.settings.vnext |= map(
					if (.users | type) == "array" then
						.users |= map(if has("packetEncoding") then . else . + {packetEncoding:"xudp"} end)
					else . end
				)
			   else . end)
		)
	') || return 1
	if [ "$quic_auto" = "1" ] && [ "$udp" = "1" ]; then
		case "$qport1:$qport2" in
			''|0*|*:0*|*[!0-9:]*) return 1 ;;
		esac
		[ "$qport1" -ge 1 ] && [ "$qport1" -le 65535 ] && [ "$qport2" -ge 1 ] && [ "$qport2" -le 65535 ] && [ "$qport1" != "$qport2" ] || return 1
	else
		quic_auto="0"
	fi
	jq -n --argjson outbounds "$outbounds" --arg socks "$socks_port" --arg redir "$redir" --arg udp "$udp" \
		--arg dns "$dns_port" --arg sniff "$sniffing" --arg qauto "$quic_auto" --arg qp1 "$qport1" --arg qp2 "$qport2" '
		def sniff_cfg: if $sniff == "1" then {sniffing:{enabled:true,destOverride:["http","tls"],routeOnly:false}} else {} end;
		def vless_flow:
			if (.settings.vnext | type) == "array" then (.settings.vnext[0].users[0].flow // "")
			else (.settings.flow // "") end;
		($outbounds[0] // {}) as $primary
		| (($qauto == "1") and ($udp == "1")
		   and ($outbounds | all(.[]; (.tag // "") != "agentout-udp"))
		   and ($primary.protocol == "vless")
		   and (($primary.settings | type) == "object")
		   and (((($primary.settings.vnext | type) == "array") and (($primary.settings.vnext | length) == 1)
		         and (($primary.settings.vnext[0].users | type) == "array") and (($primary.settings.vnext[0].users | length) == 1))
		        or (($primary.settings | has("vnext") | not)
		            and (($primary.settings.address | type) == "string") and (($primary.settings.address | length) > 0)
		            and (($primary.settings.id | type) == "string") and (($primary.settings.id | length) > 0)))
		   and (($primary.streamSettings.network // "tcp") == "tcp")
		   and (($primary.streamSettings.tcpSettings.header.type // "none") != "http")
		   and ((($primary.streamSettings.security // "none") == "tls") or (($primary.streamSettings.security // "none") == "reality"))
		   and ((($primary | vless_flow) == "xtls-rprx-vision")
		        or (($primary | vless_flow) == "xtls-rprx-vision-udp443"))) as $use_qauto
		| (if $use_qauto then
			$outbounds + [($primary | .tag = "agentout-udp"
			               | (if (.settings.vnext | type) == "array" then
			                    .settings.vnext[0].users[0] |= (.flow = "xtls-rprx-vision-udp443" | if has("packetEncoding") then . else . + {packetEncoding:"xudp"} end)
			                  else
			                    .settings.flow = "xtls-rprx-vision-udp443"
			                  end)
			               | del(.mux))]
		   else $outbounds end) as $final_outbounds
		| {
			log:{access:"/dev/null",error:"/tmp/v2ray_log.log",loglevel:"error"},
			policy:{levels:{
				"0":{handshake:4,connIdle:180,uplinkOnly:1,downlinkOnly:2,bufferSize:4},
				"1":{handshake:4,connIdle:180,uplinkOnly:1,downlinkOnly:2,bufferSize:4}
			}},
			inbounds:
			 ((if $socks != "" then [{tag:"in-socks",listen:"127.0.0.1",port:($socks|tonumber),protocol:"socks",settings:{auth:"noauth",udp:($redir == "1"),ip:"127.0.0.1"}}] else [] end)
			 + (if $redir == "1" then [{tag:"in-redir",listen:"0.0.0.0",port:3333,protocol:"dokodemo-door",settings:{network:"tcp",followRedirect:true},streamSettings:{sockopt:{tproxy:"redirect"}}} + sniff_cfg] else [] end)
			 + (if $udp == "1" then [{tag:"in-tproxy",listen:"0.0.0.0",port:3333,protocol:"dokodemo-door",settings:{network:"udp",followRedirect:true},streamSettings:{sockopt:{tproxy:"tproxy"}}}] else [] end)
			 + (if $use_qauto then [
				{tag:"in-quic-probe-1",listen:"127.0.0.1",port:($qp1|tonumber),protocol:"dokodemo-door",settings:{address:"www.cloudflare.com",port:443,network:"udp"}},
				{tag:"in-quic-probe-2",listen:"127.0.0.1",port:($qp2|tonumber),protocol:"dokodemo-door",settings:{address:"www.google.com",port:443,network:"udp"}}
			   ] else [] end)
			 + (if $dns != "" then [{tag:"in-dns",listen:"127.0.0.1",port:($dns|tonumber),protocol:"dokodemo-door",settings:{address:"8.8.8.8",port:53,network:"udp"}}] else [] end))
		}
		| . + {outbounds: $final_outbounds}
		+ (if $use_qauto then {routing:{rules:[{type:"field",inboundTag:["in-tproxy","in-quic-probe-1","in-quic-probe-2"],outboundTag:"agentout-udp"}]}} else {} end)
	' > "$output.tmp" || { rm -f "$output.tmp"; return 1; }
	mv -f "$output.tmp" "$output"
}

ss_naive_write_config(){
	local output="$1" listen="$2" protocol="$3" username="$4" password="$5" server="$6" port="$7"
	case "$protocol" in https|quic) ;; *) echo_date "Naive协议只支持https/quic。"; return 1 ;; esac
	jq -n --arg listen "$listen" --arg protocol "$protocol" --arg username "$username" --arg password "$password" --arg server "$server" --arg port "$port" '
		{listen:$listen,proxy:($protocol+"://"+($username|@uri)+":"+($password|@uri)+"@"+$server+":"+$port)}
	' > "$output.tmp" || { rm -f "$output.tmp"; return 1; }
	mv -f "$output.tmp" "$output"
}

# SS/SSR runtime and webtest share the same serializer. Never interpolate
# credentials or plugin parameters into JSON source text.
ss_libev_write_config(){
	local output="$1" kind="$2" address="$3" port="$4"
	case "$kind" in 0|1) ;; *) return 1 ;; esac
	jq -en --arg kind "$kind" --arg server "$ss_basic_server" --arg port "$ss_basic_port" \
		--arg address "$address" --arg localport "$port" --arg password "$ss_basic_password" \
		--arg method "$ss_basic_method" --arg protocol "$ss_basic_rss_protocol" \
		--arg protocol_param "$ss_basic_rss_protocol_param" --arg obfs "$ss_basic_rss_obfs" \
		--arg obfs_param "$ss_basic_rss_obfs_param" '
		def port: tonumber | select(. == floor and . >= 1 and . <= 65535);
		{server:$server,server_port:($port|port),local_address:$address,local_port:($localport|port),
		 password:$password,timeout:600,method:$method}
		+ (if $kind == "1" then {protocol:$protocol,protocol_param:$protocol_param,obfs:$obfs,obfs_param:$obfs_param} else {} end)
		| select(.server != "" and .method != "")
	' >"$output.tmp" || { rm -f "$output.tmp"; return 1; }
	mv -f "$output.tmp" "$output"
}
