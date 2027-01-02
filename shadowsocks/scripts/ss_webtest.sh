#!/bin/sh

. "$(dirname "$0")/ss_compat.sh"
. /koolshare/scripts/ss_socket.sh
. "$(dirname "$0")/ss_xray_config.sh"
. "$(dirname "$0")/ss_hy2.sh"
. "$(dirname "$0")/ss_dns.sh"
. "$(dirname "$0")/ss_config_snapshot.sh"

# shadowsocks script for AM380 merlin firmware
# by sadog (sadoneli@gmail.com) from koolshare.cn

source /koolshare/scripts/base.sh
# One task owns the fixed SOCKS port. Kernel releases this lock even on SIGKILL.
exec 7>/tmp/ss-webtest.lock
request=$(dbus get ssconf_basic_test_request)
case "$request" in ''|*[!0-9-]*) request= ;; esac
if ! flock -n 7; then
	[ -z "$request" ] || dbus set "ss_runtime_test_busy=$request"
	exit 0
fi
ss_webtest_exit(){
	local status=$?
	[ -z "$SS_WEBTEST_DIR" ] || rm -rf "$SS_WEBTEST_DIR"
	if [ -n "$request" ] && [ "$status" != 0 ]; then dbus set "ss_runtime_test_error=$request"; fi
}
SS_WEBTEST_DIR=""
trap ss_webtest_exit EXIT
trap 'exit 1' TERM INT HUP
unset SS_CONFIG_APPLY_RECORD
ss_hy2_migrate_legacy || exit 1
ss_config_capture && ss_config_import || exit 1
[ -z "$request" ] || [ "$request" = "$ssconf_basic_test_request" ] || exit 1
SS_WEBTEST_DIR=$(ss_private_dir /tmp/ss-webtest) || exit 1
chmod 700 "$SS_WEBTEST_DIR"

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

	ss_webtest_publish "$result"
}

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
		value=$(ss_config_get "ssconf_basic_${field}_$nu")
		export "ss_basic_$field=$value"
	done
	ss_basic_server="$array1"; ss_basic_port="$array2"; ss_basic_password="$array3"; ss_basic_method="$array4"
}

create_v2ray_json(){

	rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json"
	rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json"
	rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.final.json"

	# =========================================================
	# 1) 优先处理：使用自定义 JSON 配置的节点
	# =========================================================
		local use_json=$(ss_config_get "ssconf_basic_v2ray_use_json_$nu")
	if [ "$use_json" = "1" ]; then
		echo_date "webtest: 使用自定义 JSON 节点..."

		local RAW_JSON=$(ss_config_get "ssconf_basic_v2ray_json_$nu" | base64_decode)
		echo "$RAW_JSON" > "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json"
		if ss_xray_is_retired_aggregate < "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json"; then
			echo_date "webtest: 旧Xray本地聚合节点已退役，请改选普通节点；本次不启动测速核心。"
			rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json"
			return 1
		fi

		echo_date "webtest: 普通自定义 JSON 节点，按主运行统一契约仅提取 outbounds + 23458 socks inbound ..."

		if ! ss_xray_write_custom "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json" 23458 0 "" ""; then
			rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json"
			return 1
		fi

		rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_user.json"
		return 0
	fi

	ss_webtest_load_profile
	ss_xray_write_manual "$array13" "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json" 23458 0 "" ""

}

create_trojan_json(){
	ss_webtest_load_profile
	ss_xray_write_manual trojan "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json" 23458 0 "" ""
}


create_trojango_json(){
	ss_webtest_load_profile
	ss_xray_write_manual trojan-go "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json" 23458 0 "" ""
}

create_naive_json(){
	ss_naive_write_config "${SS_WEBTEST_DIR:-/tmp}/tmp2_naive.json" socks://127.0.0.1:23458 "$array15" "$array16" "$array3" "$array1" "$array2"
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
		if [ -z "$core_version" ] || [ "`ss_versioncmp "$core_version" 2.8.1`" == "1" ]; then
			echo_date "webtest: congestion 需要 Hysteria v2.8.1+，当前版本为 ${core_version:-未知}。"
			return 1
		fi
	fi
	if jq -e '.obfs.type == "gecko"' "$config_file" >/dev/null 2>&1; then
		[ -n "$core_version" ] || core_version=`hy2_webtest_core_version`
		if [ -z "$core_version" ] || [ "`ss_versioncmp "$core_version" 2.9.2`" == "1" ]; then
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
	if [ "$SS_CONFIG_FROZEN" != 1 ] && ! ss_hy2_migrate_legacy && ! ss_hy2_has_node_settings "$nu"; then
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
	rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.base.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.default.json"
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
	' >"${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.base.json"; then
		echo_date "webtest: Hysteria2 配置生成失败。"
		return 1
	fi

	if [ -n "$hy2_global_json" ]; then
		ss_hy2_decode_json "$hy2_global_json" > "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" || return 1
		if jq -e 'length > 0' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" >/dev/null 2>&1; then
			hy2_webtest_validate_global_json "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" || return 1
		fi
		if [ -z "$hy2_cc_mode" ]; then
			if jq -e 'has("bandwidth")' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" >/dev/null 2>&1; then
				hy2_cc_mode="brutal"
			else
				hy2_cc_mode=`jq -r 'if .congestion.type == "bbr" then "bbr" elif .congestion.type == "reno" then "reno" else "bbr" end' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" 2>/dev/null`
			fi
		fi
		jq -s '.[0] * .[1]' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.base.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" > "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" || return 1
	else
		if ! mv "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.base.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json"; then
			echo_date "webtest: Hysteria2 基础配置临时文件写入失败。"
			return 1
		fi
	fi
	[ -n "$hy2_cc_mode" ] || hy2_cc_mode="brutal"
	case "$hy2_cc_mode" in
		brutal|bbr|reno) ;;
		*) echo_date "webtest: Hysteria2 拥塞控制模式不合法。"; return 1 ;;
	esac
	if ! hy2_webtest_normalize_cc_json "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.default.json" "$hy2_cc_mode"; then
		echo_date "webtest: Hysteria2 拥塞控制配置归一失败。"
		return 1
	fi
	if ! hy2_webtest_validate_cc_mode_json "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" "$hy2_cc_mode"; then
		echo_date "webtest: Hysteria2 拥塞控制配置与所选模式不一致。"
		return 1
	fi
	if ! jq 'del(.server, .auth, .tls, .fastOpen, .lazy, .socks5)' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" > "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json"; then
		echo_date "webtest: Hysteria2 最终设定提取失败。"
		return 1
	fi
	if jq -e 'length > 0' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" >/dev/null 2>&1 && ! hy2_webtest_validate_global_json "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json"; then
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
	' "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" >/dev/null 2>&1; then
		echo_date "webtest: Hysteria2 最终配置校验失败。"
		return 1
	fi
	if ! mv "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.final.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.json"; then
		echo_date "webtest: Hysteria2 最终配置写入失败。"
		return 1
	fi
	rm -f "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.base.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria_global.json" "${SS_WEBTEST_DIR:-/tmp}/tmp_hysteria.default.json"
	return 0
}

create_ss2022_json(){
	ss_webtest_load_profile
	ss_xray_write_manual shadowsocks "${SS_WEBTEST_DIR:-/tmp}/tmp_v2ray.json" 23458 0 "" ""
}

ss_webtest_node_record(){
	# node numbers and field names are validated; values are never evaluated.
	awk -F= -v suffix="_$nu" '
		$1 ~ /^ssconf_basic_/ && $1 !~ /^ssconf_basic_(webtest|ping)_/ &&
		substr($1,length($1)-length(suffix)+1)==suffix {print}
	' | LC_ALL=C sort
}

ss_webtest_publish(){
	local current
	current=$(dbus list ssconf_basic | ss_webtest_node_record) || return 1
	if [ "$current" != "$SS_WEBTEST_NODE_RECORD" ]; then
		echo_date "webtest: 节点$nu在测速期间已修改，丢弃旧结果。"
		return 0
	fi
	# Companion profile lets the UI invalidate a result after a later node edit.
	dbus set "ssconf_basic_webtest_profile_$nu=$(printf '%s' "$SS_WEBTEST_NODE_RECORD" | base64_encode)"
	dbus set "ssconf_basic_webtest_$nu=$1"
}

ss_webtest_stop_core(){
	local child stat parent identity children="" entry
	[ -n "$SS_WEBTEST_PID" ] && [ -n "$SS_WEBTEST_IDENTITY" ] || return 0
	[ "$(ss_process_start_time "$SS_WEBTEST_PID")" = "$SS_WEBTEST_IDENTITY" ] || return 0
	# SIP003 helper processes are children of this invocation's ss-local.
	for stat in /proc/[0-9]*/stat; do
		parent=$(awk '{sub(/^.*\) /, ""); print $2}' "$stat" 2>/dev/null)
		[ "$parent" = "$SS_WEBTEST_PID" ] || continue
		child=${stat#/proc/}; child=${child%/stat}
		identity=$(ss_process_start_time "$child") || continue
		children="$children $child:$identity"
	done
	for entry in $children "$SS_WEBTEST_PID:$SS_WEBTEST_IDENTITY"; do
		child=${entry%%:*}; identity=${entry#*:}
		[ "$(ss_process_start_time "$child")" = "$identity" ] && kill "$child" 2>/dev/null
	done
	# Bounded cleanup: a misbehaving child must not hold the next node's port.
	sleep 1
	for entry in $children "$SS_WEBTEST_PID:$SS_WEBTEST_IDENTITY"; do
		child=${entry%%:*}; identity=${entry#*:}
		[ "$(ss_process_start_time "$child")" = "$identity" ] && kill -9 "$child" 2>/dev/null
	done
	wait "$SS_WEBTEST_PID" 2>/dev/null
	SS_WEBTEST_PID= SS_WEBTEST_IDENTITY=
	return 0
}

ss_webtest_launch(){
	"$@" 7>&- 8>&- >/dev/null 2>&1 & SS_WEBTEST_PID=$!
	SS_WEBTEST_IDENTITY=$(ss_process_start_time "$SS_WEBTEST_PID")
	[ -n "$SS_WEBTEST_IDENTITY" ] && ss_wait_core_ready "$SS_WEBTEST_PID" 23458 ""
}

start_webtest(){
(
	case "$nu" in ''|0*|*[!0-9]*) return 1 ;; esac
	local SS2022_webtest=N server_ip="" SS_WEBTEST_PID="" SS_WEBTEST_IDENTITY=""
	local SS_WEBTEST_NODE_RECORD field index=1
	SS_WEBTEST_NODE_RECORD=$(ss_config_list ssconf_basic | ss_webtest_node_record)
	[ -n "$SS_WEBTEST_NODE_RECORD" ] || return 1
	trap 'ss_webtest_stop_core' EXIT
	trap 'exit 1' TERM INT HUP
	for field in server port password method rss_protocol_param rss_obfs_param rss_protocol rss_obfs ss_v2ray_plugin ss_v2ray_plugin_opts mode type v2ray_protocol trojan_binary naive_protocol naive_user; do
		export "array$index=$(ss_config_get "ssconf_basic_${field}_$nu")"
		index=$((index + 1))
	done
	array3=$(printf '%s' "$array3" | base64_decode) || { ss_webtest_publish failed; return 1; }
	if [ "$array12" = 0 ]; then
		case "$array4" in 2022-blake3-aes-128-gcm|2022-blake3-aes-256-gcm|2022-blake3-chacha20-poly1305|none) SS2022_webtest=Y; array12=3 ;; esac
	fi
	case "$array11" in 1|2|3|5) ;; *) ss_webtest_publish failed; return 1 ;; esac
	case "$array12:$array14" in
		0:*|1:*)
			server_ip=$(ss_dns_bootstrap_ipv4 "$array1" 114.114.114.114) || { ss_webtest_publish failed; return 1; }
			ss_webtest_load_profile
			ss_basic_server="$server_ip"
			ss_basic_rss_protocol="$array7"; ss_basic_rss_protocol_param="$array5"
			ss_basic_rss_obfs="$array8"; ss_basic_rss_obfs_param="$array6"
			ss_libev_write_config "$SS_WEBTEST_DIR/tmp_ss.json" "$array12" 127.0.0.1 23458 || { ss_webtest_publish failed; return 1; }
			set -- -b 127.0.0.1 -l 23458 -c "$SS_WEBTEST_DIR/tmp_ss.json"
			if [ "$array12" = 1 ]; then
				ss_webtest_launch rss-local "$@" || { ss_webtest_publish failed; return 1; }
			else
				[ "$array9" != 1 ] || { ss_webtest_publish failed; return 1; }
				if [ "$array9" = 2 ] && [ -n "$array10" ]; then set -- "$@" --plugin obfs-local --plugin-opts "$array10"; fi
				ss_webtest_launch ss-local "$@" || { ss_webtest_publish failed; return 1; }
			fi
			;;
		3:*)
			if [ "$SS2022_webtest" = Y ]; then create_ss2022_json; else create_v2ray_json; fi || { ss_webtest_publish failed; return 1; }
			local wt_mem_kb wt_memlimit="48MiB"
			wt_mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' "${SS_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null)
			case "$wt_mem_kb" in ''|*[!0-9]*) wt_mem_kb=0 ;; esac
			if [ "$wt_mem_kb" -gt 600000 ]; then wt_memlimit="128MiB"
			elif [ "$wt_mem_kb" -gt 300000 ]; then wt_memlimit="96MiB"; fi
			GOMEMLIMIT="$wt_memlimit" GOGC=50 ss_webtest_launch xray run "-config=$SS_WEBTEST_DIR/tmp_v2ray.json" || { ss_webtest_publish failed; return 1; }
			;;
		4:Trojan|4:Trojan-Go)
			if [ "$array14" = Trojan ]; then create_trojan_json; else create_trojango_json; fi || { ss_webtest_publish failed; return 1; }
			local wt_mem_kb wt_memlimit="48MiB"
			wt_mem_kb=$(awk '/^MemTotal:/ {print $2; exit}' "${SS_MEMINFO_FILE:-/proc/meminfo}" 2>/dev/null)
			case "$wt_mem_kb" in ''|*[!0-9]*) wt_mem_kb=0 ;; esac
			if [ "$wt_mem_kb" -gt 600000 ]; then wt_memlimit="128MiB"
			elif [ "$wt_mem_kb" -gt 300000 ]; then wt_memlimit="96MiB"; fi
			GOMEMLIMIT="$wt_memlimit" GOGC=50 ss_webtest_launch xray run "-config=$SS_WEBTEST_DIR/tmp_v2ray.json" || { ss_webtest_publish failed; return 1; }
			;;
		4:Hysteria2)
			create_hy2_json || { ss_webtest_publish failed; return 1; }
			export QUIC_GO_DISABLE_ECN=true
			ss_webtest_launch hysteria -c "$SS_WEBTEST_DIR/tmp_hysteria.json" -l error --disable-update-check || { ss_webtest_publish failed; return 1; }
			;;
		4:AnyTLS)
			set -- -socks 127.0.0.1:23458 -s "$array1:$array2" -p "$array3"
			field=$(ss_config_get "ssconf_basic_trojan_sni_$nu"); [ -z "$field" ] || set -- "$@" -sni "$field"
			[ "$(ss_config_get "ssconf_basic_allowinsecure_$nu")" != 1 ] || set -- "$@" -insecure
			ss_webtest_launch anytls "$@" || { ss_webtest_publish failed; return 1; }
			;;
		5:*)
			create_naive_json || { ss_webtest_publish failed; return 1; }
			ss_webtest_launch naive "$SS_WEBTEST_DIR/tmp2_naive.json" || { ss_webtest_publish failed; return 1; }
			;;
		*) ss_webtest_publish failed; return 1 ;;
	esac
	speed_test_curl
)
}

# Only this owner clears/updates selected results; overlapping invocations exit
# before reading configuration, deleting files, or touching another task's cores.
if [ "$ssconf_basic_test_node" != 0 ]; then
	nu="$ssconf_basic_test_node"
	start_webtest
else
	server_nu=$(ss_config_list ssconf_basic_name_ | cut -d= -f1 | sed 's/^ssconf_basic_name_//' | sort -n)
	for nu in $server_nu; do start_webtest; done
fi
[ -z "$request" ] || dbus set "ss_runtime_test_done=$request"
