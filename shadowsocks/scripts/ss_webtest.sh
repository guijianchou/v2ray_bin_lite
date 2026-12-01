#!/bin/sh

. /koolshare/scripts/ss_socket.sh
. "$(dirname "$0")/ss_xray_config.sh"
. "$(dirname "$0")/ss_hy2.sh"

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

source /koolshare/scripts/base.sh
eval `dbus export ssconf_basic`
alias echo_date='echo 【$(TZ=UTC-8 date -R +%Y年%m月%d日\ %X)】:'

case "$ssconf_basic_test_domain" in
	https://www.google.com.hk/)
		latency_test_url="https://www.google.com/generate_204"
	;;
	https://www.gstatic.com/generate_204)
		latency_test_url="https://www.gstatic.com/generate_204"
	;;
	*)
		latency_test_url="https://www.google.com/generate_204"
	;;
esac

agent="Mozilla/5.0 (Macintosh; Intel Mac OS X 10.9; rv:32.0) Gecko/20100101 Firefox/32.0"

speed_test_curl(){
	sleep 1

	local proxy_host="127.0.0.1"
	local proxy_port="23458"
	local warm_timeout=5
	local score_timeout=5
	local retry_timeout=5

	local raw=""
	local score1_ms=""
	local score2_ms=""
	local score3_ms=""
	local best_ms=""
	local result=""
	local has_timeout=0

	curl_probe() {
		local tag="$1"
		local timeout_sec="$2"

		curl -k -A "$agent" -I "$latency_test_url" -o /dev/null \
			--socks5-hostname ${proxy_host}:${proxy_port} \
			--connect-timeout "$timeout_sec" \
			--max-time "$timeout_sec" \
			--write-out "${tag}|%{exitcode}|%{http_code}|%{time_total}\n" \
			-s 2>/dev/null
	}

	parse_probe_ms() {
		local line="$1"
		local exit_code=""
		local http_code=""
		local time_total=""

		exit_code=$(echo "$line" | awk -F'|' '{print $2}')
		http_code=$(echo "$line" | awk -F'|' '{print $3}')
		time_total=$(echo "$line" | awk -F'|' '{print $4}')

		if [ "$exit_code" = "28" ]; then
			echo "timeout"
			return 0
		fi

		if [ "$exit_code" = "0" ] && [ -n "$time_total" ] && { [ "$http_code" = "200" ] || [ "$http_code" = "204" ] || [ "$http_code" = "301" ] || [ "$http_code" = "302" ]; }; then
			awk -v t="$time_total" 'BEGIN{
				ms = int(t * 1000 + 0.5);
				if (ms > 5000) print "timeout";
				else print ms;
			}'
			return 0
		fi

		echo ""
		return 1
	}

	pick_better_ms() {
		local a="$1"
		local b="$2"

		if [ -z "$a" ]; then
			echo "$b"
			return 0
		fi
		if [ -z "$b" ]; then
			echo "$a"
			return 0
		fi
		if [ "$a" = "timeout" ]; then
			echo "$b"
			return 0
		fi
		if [ "$b" = "timeout" ]; then
			echo "$a"
			return 0
		fi
		if [ "$a" -le "$b" ] 2>/dev/null; then
			echo "$a"
		else
			echo "$b"
		fi
	}

	score_latency() {
		local ms="$1"
		if [ -z "$ms" ] || [ "$ms" = "failed" ] || [ "$ms" = "timeout" ]; then
			echo ""
		elif [ "$ms" -le 400 ] 2>/dev/null; then
			echo "S"
		elif [ "$ms" -le 700 ] 2>/dev/null; then
			echo "A"
		elif [ "$ms" -le 1000 ] 2>/dev/null; then
			echo "B"
		elif [ "$ms" -le 1500 ] 2>/dev/null; then
			echo "C"
		else
			echo "D"
		fi
	}

	# 1) warmup：只预热，不计分
	raw=$(curl_probe "warm" "$warm_timeout")
	if [ "$(parse_probe_ms "$raw")" = "timeout" ]; then
		has_timeout=1
	fi

	# 2) score1
	raw=$(curl_probe "score1" "$score_timeout")
	score1_ms=$(parse_probe_ms "$raw")
	if [ "$score1_ms" = "timeout" ]; then
		has_timeout=1
	fi

	# 3) score2
	raw=$(curl_probe "score2" "$retry_timeout")
	score2_ms=$(parse_probe_ms "$raw")
	if [ "$score2_ms" = "timeout" ]; then
		has_timeout=1
	fi

	# 4) score3（新增）
	raw=$(curl_probe "score3" "$retry_timeout")
	score3_ms=$(parse_probe_ms "$raw")
	if [ "$score3_ms" = "timeout" ]; then
		has_timeout=1
	fi

	# 5) 最终结果：只看后两次的最优值，更接近稳定使用状态
	best_ms=$(pick_better_ms "$score2_ms" "$score3_ms")

	# 如果后两次都没值，就回退到 score1
	[ -z "$best_ms" ] && best_ms="$score1_ms"

	if [ -n "$best_ms" ]; then
		if [ "$best_ms" = "timeout" ]; then
			result="timeout"
		else
			local grade=""
			grade=$(score_latency "$best_ms")
			if [ -n "$grade" ]; then
				result="${best_ms} ms [${grade}]"
			else
				result="${best_ms} ms"
			fi
		fi
	else
		if [ "$has_timeout" = "1" ]; then
			result="timeout"
		else
			result="failed"
		fi
	fi

	dbus set ssconf_basic_webtest_$nu="$result"
}

# flush previous test value in the table
webtest=`dbus list ssconf_basic_webtest_ | sort -n -t "_" -k 4|cut -d "=" -f 1`
if [ ! -z "$webtest" ];then
	for line in $webtest
	do
		dbus remove "$line"
	done
fi

get_function_switch() {
	case "$1" in
		1)
			echo "true"
		;;
		*)
			echo "false"
		;;
	esac
}

# Populate the same shared generator inputs from this node only.
ss_webtest_load_profile(){
	local field value
	for field in server port password method v2ray_uuid v2ray_alterid v2ray_security v2ray_network v2ray_network_security v2ray_network_host v2ray_network_path v2ray_network_tlshost v2ray_network_flow v2ray_headtype_tcp v2ray_serviceName fingerprint allowinsecure xray_publicKey xray_shortId v2ray_mux_enable v2ray_mux_concurrency fragment trojan_sni trojan_network; do
		value=$(eval 'printf %s "${ssconf_basic_'"$field"'_'"$nu"'-}"')
		export "ss_basic_$field=$value"
	done
	ss_basic_server="$array1"; ss_basic_port="$array2"; ss_basic_password="$array3"; ss_basic_method="$array4"
}

create_v2ray_json(){

	rm -f /tmp/tmp_v2ray.json
	rm -f /tmp/tmp_user.json
	rm -f /tmp/tmp_v2ray.final.json

	# =========================================================
	# 1) 优先处理：使用自定义 JSON 配置的节点
	# =========================================================
		local use_json=$(eval echo \$ssconf_basic_v2ray_use_json_$nu)
	if [ "$use_json" = "1" ]; then
		echo_date "webtest: 使用自定义 JSON 节点..."

		local RAW_JSON=$(eval echo \$ssconf_basic_v2ray_json_$nu | base64_decode)
		echo "$RAW_JSON" > /tmp/tmp_user.json
		if ss_xray_is_retired_aggregate < /tmp/tmp_user.json; then
			echo_date "webtest: 旧Xray本地聚合节点已退役，请改选普通节点；本次不启动测速核心。"
			rm -f /tmp/tmp_user.json
			return 1
		fi

		echo_date "webtest: 普通 JSON 节点，原样使用 + 追加 23458 socks inbound ..."

		jq '
			.inbounds = (
				[
					{
						"tag": "webtest-socks",
						"port": 23458,
						"listen": "0.0.0.0",
						"protocol": "socks",
						"settings": {
							"auth": "noauth",
							"udp": false,
							"ip": "127.0.0.1",
							"clients": null
						}
					}
				] + (.inbounds // [])
			)
		' /tmp/tmp_user.json > /tmp/tmp_v2ray.json

		rm -f /tmp/tmp_user.json
		return 0
	fi

	ss_webtest_load_profile
	ss_xray_write_manual "$array13" /tmp/tmp_v2ray.json 23458 0 "" ""

}

create_trojan_json(){
	ss_webtest_load_profile
	ss_xray_write_manual trojan /tmp/tmp_v2ray.json 23458 0 "" ""
}


create_trojango_json(){
	ss_webtest_load_profile
	ss_xray_write_manual trojan-go /tmp/tmp_v2ray.json 23458 0 "" ""
}

create_naive_json(){
	ss_naive_write_config /tmp/tmp2_naive.json socks://127.0.0.1:23458 "$array15" "$array16" "$array3" "$array1" "$array2"
}

hy2_webtest_core_version(){
	/koolshare/bin/hysteria version 2>&1 | awk '/Version:/ {gsub(/^v/, "", $2); print $2; exit}'
}

hy2_webtest_validate_ipv4(){
	awk -v value="$1" 'BEGIN {
		if (split(value, octets, ".") != 4) exit 1
		for (i = 1; i <= 4; i++) {
			if (octets[i] !~ /^[0-9]+$/ || (length(octets[i]) > 1 && substr(octets[i], 1, 1) == "0") || octets[i] > 255) exit 1
		}
	}'
}

hy2_webtest_validate_server_host(){
	local host="$1"
	local ipv6=""
	local ipv4_tail=""
	local domain=""
	local old_ifs="$IFS"
	local label=""
	[ -n "$host" ] && [ ${#host} -le 254 ] || return 1
	case "$host" in
		\[*\])
			ipv6="${host#\[}"
			ipv6="${ipv6%\]}"
			case "$ipv6" in
				''|*[!0-9A-Fa-f:.]*|*:::*) return 1 ;;
			esac
			case "$ipv6" in
				*.*)
					ipv4_tail="${ipv6##*:}"
					[ "$ipv4_tail" != "$ipv6" ] && hy2_webtest_validate_ipv4 "$ipv4_tail" || return 1
					ipv6="${ipv6%:*}:0:0"
					;;
			esac
			awk -v value="$ipv6" 'BEGIN {
				if (index(value, ":") == 0) exit 1
				rest = value
				compressed = 0
				while ((pos = index(rest, "::")) > 0) {
					compressed++
					rest = substr(rest, pos + 2)
				}
				if (compressed > 1) exit 1
				n = split(value, parts, ":")
				groups = 0
				for (i = 1; i <= n; i++) {
					if (length(parts[i]) == 0) continue
					if (length(parts[i]) > 4 || parts[i] !~ /^[0-9A-Fa-f]+$/) exit 1
					groups++
				}
				if (compressed == 1) exit !(groups < 8)
				exit !(groups == 8)
			}' || return 1
			;;
		*'['*|*']'*|*:*) return 1 ;;
		*)
			domain="$host"
			case "$domain" in
				*.) domain="${domain%.}" ;;
			esac
			[ -n "$domain" ] && [ ${#domain} -le 253 ] || return 1
			case "$domain" in
				*[!0-9.]*)
					case "$domain" in
						.*|*.|*..*|*[!A-Za-z0-9.-]*) return 1 ;;
					esac
					IFS='.'
					set -- $domain
					IFS="$old_ifs"
					for label in "$@"; do
						[ ${#label} -le 63 ] || return 1
						case "$label" in
							''|-*|*-|*[!A-Za-z0-9-]*) return 1 ;;
						esac
					done
					;;
				*) hy2_webtest_validate_ipv4 "$domain" || return 1 ;;
			esac
			;;
	esac
	return 0
}

hy2_webtest_validate_port_spec(){
	local port_spec="$1"
	local old_ifs="$IFS"
	local item=""
	local start=""
	local end=""
	case "$port_spec" in
		''|*[!0-9,-]*|,*|*,|*,,*) echo_date "webtest: Hysteria2 端口必须是单端口或逗号分隔的端口段。"; return 1 ;;
	esac
	IFS=','
	set -- $port_spec
	IFS="$old_ifs"
	for item in "$@"; do
		case "$item" in
			''|*[!0-9-]*|*-*-*|-*|*-) echo_date "webtest: Hysteria2 端口段格式不合法。"; return 1 ;;
			*-*) start="${item%%-*}"; end="${item#*-}" ;;
			*) start="$item"; end="$item" ;;
		esac
		if ! awk -v start="$start" -v end="$end" 'BEGIN { exit !(start >= 1 && start <= 65535 && end >= start && end <= 65535) }'; then
			echo_date "webtest: Hysteria2 端口端点必须递增且位于 1-65535。"
			return 1
		fi
	done
	return 0
}

hy2_webtest_validate_global_json(){
	local config_file="$1"
	local core_version=""
	if ! jq -e '
		type == "object" and length > 0 and
		(length == ([keys[] | select(. == "obfs" or . == "congestion" or . == "bandwidth")] | length)) and
		((has("obfs") | not) or (.obfs |
			type == "object" and
			(if .type == "salamander" then
				length == 2 and
				(length == ([keys[] | select(. == "type" or . == "salamander")] | length)) and
				(.salamander | type == "object" and length == 1 and (.password | type == "string" and (@base64 | length) >= 8))
			elif .type == "gecko" then
				(length == ([keys[] | select(. == "type" or . == "gecko")] | length)) and
				(.gecko |
					type == "object" and
					(length == ([keys[] | select(. == "password" or . == "minPacketSize" or . == "maxPacketSize")] | length)) and
					(.password | type == "string" and (@base64 | length) >= 8) and
					((has("minPacketSize") | not) or ((.minPacketSize | type) == "number" and (.minPacketSize % 1) == 0 and .minPacketSize > 0)) and
					((has("maxPacketSize") | not) or ((.maxPacketSize | type) == "number" and (.maxPacketSize % 1) == 0 and .maxPacketSize > 0)) and
					((.minPacketSize // 512) <= (.maxPacketSize // 1200)) and
					((.maxPacketSize // 1200) <= 2048))
			else false end))) and
		((has("congestion") | not) or (.congestion |
			type == "object" and
			(if .type == "bbr" then
				(length == ([keys[] | select(. == "type" or . == "bbrProfile")] | length)) and
				((has("bbrProfile") | not) or (.bbrProfile == "standard" or .bbrProfile == "conservative" or .bbrProfile == "aggressive"))
			elif .type == "reno" then
				length == 1 and (length == ([keys[] | select(. == "type")] | length))
			else false end))) and
		((has("bandwidth") | not) or (.bandwidth |
			type == "object" and length > 0 and
			(length == ([keys[] | select(. == "up" or . == "down")] | length)) and
			((has("up") | not) or (.up | type) == "string") and
			((has("down") | not) or (.down | type) == "string")))
	' "$config_file" >/dev/null 2>&1; then
		echo_date "webtest: Hysteria2 设定参数不合法。"
		return 1
	fi
	if ! jq -r '.bandwidth.up // empty, .bandwidth.down // empty' "$config_file" 2>/dev/null |
		awk '/^[1-9][0-9]*[[:space:]]+mbps$/ { next } { exit 1 }'; then
		echo_date "webtest: Hysteria2 带宽必须使用正整数加 mbps。"
		return 1
	fi
	if jq -e 'has("congestion")' "$config_file" >/dev/null 2>&1; then
		core_version=`hy2_webtest_core_version`
		if [ -z "$core_version" ] || [ "`versioncmp "$core_version" 2.8.1`" == "1" ]; then
			echo_date "webtest: congestion 需要 Hysteria v2.8.1+，当前版本为 ${core_version:-未知}。"
			return 1
		fi
	fi
	if jq -e '.obfs.type == "gecko"' "$config_file" >/dev/null 2>&1; then
		[ -n "$core_version" ] || core_version=`hy2_webtest_core_version`
		if [ -z "$core_version" ] || [ "`versioncmp "$core_version" 2.9.2`" == "1" ]; then
			echo_date "webtest: gecko 需要 Hysteria v2.9.2+，当前版本为 ${core_version:-未知}。"
			return 1
		fi
	fi
	return 0
}

hy2_webtest_normalize_cc_json(){
	local config_file="$1"
	local output_file="$2"
	local cc_mode="$3"
	case "$cc_mode" in
		brutal)
			if jq -e 'has("bandwidth")' "$config_file" >/dev/null 2>&1; then
				return 0
			fi
			jq '. + {bandwidth: {up: "100 mbps", down: "200 mbps"}}' "$config_file" >"$output_file"
			;;
		bbr)
			jq '
				del(.bandwidth) |
				if (.congestion.type == "bbr" and
					(.congestion.bbrProfile == "conservative" or .congestion.bbrProfile == "aggressive"))
				then . else del(.congestion) end
			' "$config_file" >"$output_file"
			;;
		reno)
			jq 'del(.bandwidth) | .congestion = {type: "reno"}' "$config_file" >"$output_file"
			;;
		*)
			return 1
			;;
	esac || {
		rm -f "$output_file"
		return 1
	}
	if ! mv "$output_file" "$config_file"; then
		rm -f "$output_file"
		return 1
	fi
	return 0
}

hy2_webtest_validate_cc_mode_json(){
	local config_file="$1"
	local cc_mode="$2"
	case "$cc_mode" in
		brutal)
			jq -e 'has("bandwidth")' "$config_file" >/dev/null 2>&1
			;;
		bbr)
			jq -e '
				(has("bandwidth") | not) and
				((has("congestion") | not) or .congestion.type == "bbr")
			' "$config_file" >/dev/null 2>&1
			;;
		reno)
			jq -e '
				(has("bandwidth") | not) and .congestion.type == "reno"
			' "$config_file" >/dev/null 2>&1
			;;
		*)
			return 1
			;;
	esac
}

create_hy2_json(){
	if ! ss_hy2_migrate_legacy && ! ss_hy2_has_node_settings "$nu"; then
		echo_date "webtest: Hysteria2 旧设定迁移失败，已跳过该节点测速。"
		return 1
	fi
	if ! ss_hy2_load_profile "$nu"; then
		echo_date "webtest: Hysteria2 节点设定不合法或迁移失败，已跳过测速。"
		return 1
	fi
	local hy2_fast_open="$HY2_NODE_FAST_OPEN"
	local hy2_lazy="$HY2_NODE_LAZY"
	local hy2_insecure="$HY2_PROFILE_INSECURE"
	local hy2_global_json="$HY2_NODE_JSON"
	local hy2_cc_mode="$HY2_NODE_CC_MODE"
	local hy2_server="$HY2_PROFILE_SERVER" hy2_port="$HY2_PROFILE_PORT" hy2_auth="$HY2_PROFILE_PASSWORD" hy2_sni="$HY2_PROFILE_SNI"
	rm -f /tmp/tmp_hysteria.json /tmp/tmp_hysteria.base.json /tmp/tmp_hysteria_global.json /tmp/tmp_hysteria.final.json /tmp/tmp_hysteria.default.json
	[ -n "$hy2_fast_open" ] || hy2_fast_open=1
	[ -n "$hy2_lazy" ] || hy2_lazy=1
	[ -n "$hy2_insecure" ] || hy2_insecure=0
	case "$hy2_fast_open:$hy2_lazy:$hy2_insecure" in
		0:0:0|0:0:1|0:1:0|0:1:1|1:0:0|1:0:1|1:1:0|1:1:1) ;;
		*) echo_date "webtest: Hysteria2 开关参数不合法。"; return 1 ;;
	esac
	if [ -z "$hy2_server" ] || [ -z "$hy2_auth" ]; then
		echo_date "webtest: Hysteria2 服务器、端口或认证密码不合法。"
		return 1
	fi
	if ! hy2_webtest_validate_server_host "$hy2_server"; then
		echo_date "webtest: Hysteria2 服务器地址必须是合法域名、IPv4 或方括号 IPv6。"
		return 1
	fi
	hy2_webtest_validate_port_spec "$hy2_port" || return 1

	if ! jq -n \
		--arg server "${hy2_server}:${hy2_port}" \
		--arg auth "$hy2_auth" \
		--arg sni "$hy2_sni" \
		--argjson insecure "$(get_function_switch "$hy2_insecure")" \
		--argjson fast_open "$(get_function_switch "$hy2_fast_open")" \
		--argjson lazy "$(get_function_switch "$hy2_lazy")" '
		{
			server: $server,
			auth: $auth,
			tls: {sni: $sni, insecure: $insecure},
			fastOpen: $fast_open,
			lazy: $lazy,
			socks5: {listen: "127.0.0.1:23458"}
		}
	' >/tmp/tmp_hysteria.base.json; then
		echo_date "webtest: Hysteria2 配置生成失败。"
		return 1
	fi

	if [ -n "$hy2_global_json" ]; then
		ss_hy2_decode_json "$hy2_global_json" > /tmp/tmp_hysteria_global.json || return 1
		if jq -e 'length > 0' /tmp/tmp_hysteria_global.json >/dev/null 2>&1; then
			hy2_webtest_validate_global_json /tmp/tmp_hysteria_global.json || return 1
		fi
		if [ -z "$hy2_cc_mode" ]; then
			if jq -e 'has("bandwidth")' /tmp/tmp_hysteria_global.json >/dev/null 2>&1; then
				hy2_cc_mode="brutal"
			else
				hy2_cc_mode=`jq -r 'if .congestion.type == "bbr" then "bbr" elif .congestion.type == "reno" then "reno" else "bbr" end' /tmp/tmp_hysteria_global.json 2>/dev/null`
			fi
		fi
		jq -s '.[0] * .[1]' /tmp/tmp_hysteria.base.json /tmp/tmp_hysteria_global.json > /tmp/tmp_hysteria.final.json || return 1
	else
		if ! mv /tmp/tmp_hysteria.base.json /tmp/tmp_hysteria.final.json; then
			echo_date "webtest: Hysteria2 基础配置临时文件写入失败。"
			return 1
		fi
	fi
	[ -n "$hy2_cc_mode" ] || hy2_cc_mode="brutal"
	case "$hy2_cc_mode" in
		brutal|bbr|reno) ;;
		*) echo_date "webtest: Hysteria2 拥塞控制模式不合法。"; return 1 ;;
	esac
	if ! hy2_webtest_normalize_cc_json /tmp/tmp_hysteria.final.json /tmp/tmp_hysteria.default.json "$hy2_cc_mode"; then
		echo_date "webtest: Hysteria2 拥塞控制配置归一失败。"
		return 1
	fi
	if ! hy2_webtest_validate_cc_mode_json /tmp/tmp_hysteria.final.json "$hy2_cc_mode"; then
		echo_date "webtest: Hysteria2 拥塞控制配置与所选模式不一致。"
		return 1
	fi
	if ! jq 'del(.server, .auth, .tls, .fastOpen, .lazy, .socks5)' /tmp/tmp_hysteria.final.json > /tmp/tmp_hysteria_global.json; then
		echo_date "webtest: Hysteria2 最终设定提取失败。"
		return 1
	fi
	if jq -e 'length > 0' /tmp/tmp_hysteria_global.json >/dev/null 2>&1 && ! hy2_webtest_validate_global_json /tmp/tmp_hysteria_global.json; then
		echo_date "webtest: Hysteria2 最终设定校验失败。"
		return 1
	fi
	if ! jq -e '
		type == "object" and
		(.server | type == "string" and length > 0) and
		(.auth | type == "string" and length > 0) and
		(.tls.insecure | type == "boolean") and
		(.fastOpen | type == "boolean") and (.lazy | type == "boolean") and
		(.socks5.listen | type == "string" and length > 0)
	' /tmp/tmp_hysteria.final.json >/dev/null 2>&1; then
		echo_date "webtest: Hysteria2 最终配置校验失败。"
		return 1
	fi
	if ! mv /tmp/tmp_hysteria.final.json /tmp/tmp_hysteria.json; then
		echo_date "webtest: Hysteria2 最终配置写入失败。"
		return 1
	fi
	rm -f /tmp/tmp_hysteria.base.json /tmp/tmp_hysteria_global.json /tmp/tmp_hysteria.default.json
	return 0
}

create_ss2022_json(){
	ss_webtest_load_profile
	ss_xray_write_manual shadowsocks /tmp/tmp_v2ray.json 23458 0 "" ""
}

start_webtest(){
(
	local SS2022_webtest=N ARG_V2RAY_PLUGIN="" server_ip=""
	array1=`dbus get ssconf_basic_server_$nu`
	array2=`dbus get ssconf_basic_port_$nu`
	array3=`dbus get ssconf_basic_password_$nu|base64_decode`
	array4=`dbus get ssconf_basic_method_$nu`
	array5=`dbus get ssconf_basic_rss_protocol_param_$nu`
	array6=`dbus get ssconf_basic_rss_obfs_param_$nu`
	array7=`dbus get ssconf_basic_rss_protocol_$nu`
	array8=`dbus get ssconf_basic_rss_obfs_$nu`
	array9=`dbus get ssconf_basic_ss_v2ray_plugin_$nu`
	array10=`dbus get ssconf_basic_ss_v2ray_plugin_opts_$nu`
	array11=`dbus get ssconf_basic_mode_$nu`
	array12=`dbus get ssconf_basic_type_$nu`	
	array13=`dbus get ssconf_basic_v2ray_protocol_$nu`
	array14=`dbus get ssconf_basic_trojan_binary_$nu`
	array15=`dbus get ssconf_basic_naive_protocol_$nu`
	array16=`dbus get ssconf_basic_naive_user_$nu`


	if [ "$array12" == "0" ];then
		case $array4 in
			2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305|none) SS2022_webtest="Y";;
			*)             SS2022_webtest="N";;
		esac
	fi
	[ "$SS2022_webtest" == "Y" ] && array12="3"

	# Only a cleanup marker; actual plugin arguments are built with set -- below.
	[ "$array9" = "2" ] && [ -n "$array10" ] && ARG_V2RAY_PLUGIN=obfs-local
	
	if [ "$array11" == "1" ] || [ "$array11" == "2" ] || [ "$array11" == "3" ] || [ "$array11" == "5" ];then
       # Resolve domain name to IP for SS and SSR
		if [ "$array12" == "1" ] || [ "$array12" == "0" ];then   
			IFIP=`echo $array1|grep -E "([0-9]{1,3}[\.]){3}[0-9]{1,3}|:"`
			server_ip="$array1"
			if [ -z "$IFIP" ];then
				server_ip=`resolveip -4 -t 2 "$array1" |awk 'NR==1{print}'`
			fi 
		fi

		if [ "$array12" == "1" ];then   #ssr
			jq -n --arg server "$server_ip" --arg port "$array2" --arg password "$array3" --arg method "$array4" --arg protocol "$array7" --arg protocol_param "$array5" --arg obfs "$array8" --arg obfs_param "$array6" '{server:$server,server_port:($port|tonumber),local_port:23458,password:$password,timeout:600,protocol:$protocol,protocol_param:$protocol_param,obfs:$obfs,obfs_param:$obfs_param,method:$method}' > /tmp/tmp_ss.json || { dbus set ssconf_basic_webtest_$nu=failed; return 0; }

			rss-local -b 0.0.0.0 -l 23458 -c /tmp/tmp_ss.json -f /var/run/sslocal2.pid >/dev/null 2>&1
			# result=`curl -o /dev/null -s -w %{time_connect}:%{time_starttransfer}:%{time_total}:%{speed_download} --socks5-hostname 127.0.0.1:23458 https://www.google.com/`
			speed_test_curl
			kill -9 `ps|grep -w rss-local|grep 23458|awk '{print $1}'` >/dev/null 2>&1
			rm -f /tmp/tmp_ss.json
			
		elif [ "$array12" == "0" ];then   #ss
			set -- -b 0.0.0.0 -l 23458 -s "$server_ip" -p "$array2" -k "$array3" -m "$array4"
			if [ "$array9" = "1" ]; then dbus set ssconf_basic_webtest_$nu=failed; return 0; fi
			if [ "$array9" = "2" ] && [ -n "$array10" ]; then set -- "$@" --plugin obfs-local --plugin-opts "$array10"; fi
			ss-local "$@" -f /var/run/sslocal3.pid >/dev/null 2>&1

			speed_test_curl
			ss_local_pid=$(ps|grep -w ss-local|grep 23458|awk '{print $1}')			
			if [ -n "$ARG_V2RAY_PLUGIN" ];then 
				v2ray_plugin_pid=$(top -b -n 1 | grep -E 'v2ray-plugin|obfs-local' | awk -v ss_local_pid="$ss_local_pid"  '$2 == ss_local_pid {print $1}')
				kill -9 $v2ray_plugin_pid  >/dev/null 2>&1
			fi	
			kill -9 $ss_local_pid >/dev/null 2>&1

		elif [ "$array12" == "3" ] && [ "$SS2022_webtest" != "Y" ];then   #v2ray
			if ! create_v2ray_json; then
				dbus set ssconf_basic_webtest_$nu="failed"
				return 0
			fi
			xray run -config=/tmp/tmp_v2ray.json >/dev/null 2>&1 &
			local i=0
			while [ "$i" -lt 20 ]
			do
				ss_tcp_listening 23458 && break
				sleep 1
				i=$((i + 1))
			done

			# 用户自定义 observatory 需要额外时间
			if jq -e '.observatory? // empty' /tmp/tmp_v2ray.json >/dev/null 2>&1; then
				sleep 5
			fi
			speed_test_curl
			kill -9 `ps|grep 'xray' |grep 'tmp_v2ray'|awk '{print $1}'` >/dev/null 2>&1
			rm -f /tmp/tmp_v2ray.json /tmp/v2ray_webtest_log.log

		elif [ "$array12" == "3" ] && [ "$SS2022_webtest" == "Y" ];then   #ShadowSocks 2022
			create_ss2022_json || { dbus set ssconf_basic_webtest_$nu=failed; return 0; }
			xray run -config=/tmp/tmp_v2ray.json >/dev/null 2>&1 &
			speed_test_curl
			kill -9 `ps|grep xray|grep 'tmp_v2ray'|awk '{print $1}'` >/dev/null 2>&1	
			rm -f /tmp/tmp_v2ray.json /tmp/v2ray_webtest_log.log
	
		elif [ "$array12" == "4" -a "$array14" == "Trojan" ];then   #trojan
			create_trojan_json || { dbus set ssconf_basic_webtest_$nu=failed; return 0; }
			xray run -config=/tmp/tmp_v2ray.json >/dev/null 2>&1 &
			speed_test_curl
			kill -9 `ps|grep xray|grep 'tmp_v2ray'|awk '{print $1}'` >/dev/null 2>&1	
			rm -f /tmp/tmp_v2ray.json	/tmp/v2ray_webtest_log.log

		elif [ "$array12" == "4" -a "$array14" == "Trojan-Go" ];then   #trojan go
			create_trojango_json || { dbus set ssconf_basic_webtest_$nu=failed; return 0; }
			xray run -config=/tmp/tmp_v2ray.json >/dev/null 2>&1 &
			local i=0
			while [ "$i" -lt 20 ]
			do
				ss_tcp_listening 23458 && break
				sleep 1
				i=$((i + 1))
			done
			speed_test_curl
			kill -9 `ps|grep xray|grep 'tmp_v2ray'|awk '{print $1}'` >/dev/null 2>&1
			rm -f /tmp/tmp_v2ray.json /tmp/v2ray_webtest_log.log

		elif [ "$array12" == "4" -a "$array14" == "Hysteria2" ];then   #Hysteria2
			if create_hy2_json; then
				export QUIC_GO_DISABLE_ECN=true
				hysteria -c /tmp/tmp_hysteria.json -l error --disable-update-check  >/dev/null 2>&1 &
				speed_test_curl
				kill -9 `ps|grep hysteria|grep 'tmp_hysteria'|awk '{print $1}'` >/dev/null 2>&1
			else
				dbus set ssconf_basic_webtest_$nu="failed"
			fi
			rm -f /tmp/tmp_hysteria.json /tmp/tmp_hysteria.base.json /tmp/tmp_hysteria_global.json /tmp/tmp_hysteria.final.json

		elif [ "$array12" == "4" -a "$array14" == "AnyTLS" ];then   #AnyTLS
			set -- -socks 127.0.0.1:23458 -s "${array1}:${array2}" -p "$array3"
			local sni="$(eval echo \$ssconf_basic_trojan_sni_$nu)"
			[ -n "$sni" ] && set -- "$@" -sni "$sni"
			[ "$(eval echo \$ssconf_basic_allowinsecure_$nu)" = "1" ] && set -- "$@" -insecure
			anytls "$@" >/dev/null 2>&1 &

			local i=0
			while [ "$i" -lt 10 ]
			do
				ss_tcp_listening 23458 && break
				sleep 1
				i=$((i + 1))
			done
			speed_test_curl
			kill -9 `ps|grep -w anytls|grep -w '23458'|awk '{print $1}'` >/dev/null 2>&1
			
		elif [ "$array12" == "5" ];then   #naive
			create_naive_json || { dbus set ssconf_basic_webtest_$nu=failed; return 0; }
			naive /tmp/tmp2_naive.json >/dev/null 2>&1 &
			speed_test_curl
			kill -9 `ps|grep 'naive' | grep 'tmp2_naive'|awk '{print $1}'` >/dev/null 2>&1
			rm -f  /tmp/tmp2_naive.json

		fi

	else
		dbus set ssconf_basic_webtest_$nu="failed"
	fi
)
}

# start testing
if [ "$ssconf_basic_test_node" != "0" ];then
	nu="$ssconf_basic_test_node"
	start_webtest
else
	server_nu=`dbus list ssconf_basic_name_ | sort -n -t "_" -k 4 | cut -d "=" -f 1 | cut -d "_" -f 4`
	for nu in $server_nu
	do
		start_webtest
	done
fi
