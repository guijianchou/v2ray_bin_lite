#!/bin/sh
# Hysteria2 的可调参数随节点保存；迁移日志在写入节点字段前持久化，支持断电后续传。

ss_hy2_valid_node(){
	case "$1" in 0) return 0 ;; ''|0*|*[!0-9]*) return 1 ;; *) return 0 ;; esac
}

ss_hy2_current_node(){
	local node
	node=$(dbus get ssconf_basic_node)
	if ss_hy2_valid_node "$node" && [ "$node" != "0" ]; then
		printf '%s' "$node"
	else
		# 只供没有正常节点编号的旧 current 配置使用，不加入节点列表。
		printf 0
	fi
}

ss_hy2_default_json(){
	# {"bandwidth":{"up":"100 mbps","down":"200 mbps"}}
	printf '%s' 'eyJiYW5kd2lkdGgiOnsidXAiOiIxMDAgbWJwcyIsImRvd24iOiIyMDAgbWJwcyJ9fQ=='
}

ss_hy2_decode_json(){
	local decoded
	[ -n "$1" ] || return 1
	decoded=$(printf '%s' "$1" | base64_decode 2>/dev/null) || return 1
	printf '%s' "$decoded" | jq -e -s 'length == 1 and (.[0] | type == "object")' >/dev/null 2>&1 || return 1
	printf '%s' "$decoded"
}

ss_hy2_infer_mode(){
	local decoded
	decoded=$(ss_hy2_decode_json "$1") || return 1
	printf '%s' "$decoded" | jq -r 'if has("bandwidth") then "brutal" elif .congestion.type == "reno" then "reno" else "bbr" end'
}

ss_hy2_has_node_settings(){
	local node="$1" suffix key
	for suffix in json cc_mode fast_open lazy; do
		key="ssconf_basic_hy2_${suffix}_${node}"
		# list 可区分字段不存在与字段存在但为空；两者都不能退回共享配置。
		dbus list "$key" | awk -F= -v key="$key" '$1 == key {found=1} END {exit !found}' && return 0
	done
	return 1
}

ss_hy2_store_missing(){
	local key="$1" value="$2" existing
	existing=$(dbus get "$key")
	[ -z "$existing" ] || return 0
	dbus set "$key=$value" >/dev/null 2>&1 || return 1
	[ "$(dbus get "$key")" = "$value" ]
}

ss_hy2_fill_node(){
	local node="$1" json="$2" mode="$3" fast="$4" lazy="$5"
	local suffix key value existed rollback="" failed=0
	ss_hy2_valid_node "$node" || return 1
	ss_hy2_decode_json "$json" >/dev/null || return 1
	case "$mode" in brutal|bbr|reno) ;; *) return 1 ;; esac
	case "$fast:$lazy" in 0:0|0:1|1:0|1:1) ;; *) return 1 ;; esac
	for suffix in cc_mode fast_open lazy json; do
		key="ssconf_basic_hy2_${suffix}_${node}"
		[ -z "$(dbus get "$key")" ] || continue
		case "$suffix" in json) value="$json" ;; cc_mode) value="$mode" ;; fast_open) value="$fast" ;; lazy) value="$lazy" ;; esac
		existed=0
		dbus list "$key" | awk -F= -v key="$key" '$1 == key {found=1} END {exit !found}' && existed=1
		rollback="$suffix:$existed $rollback"
		ss_hy2_store_missing "$key" "$value" || { failed=1; break; }
	done
	[ "$failed" = 1 ] || return 0
	# 单节点写入失败时撤销本次新增项；既有独立值不动，空键恢复为空，保留来源供重试。
	for key in $rollback; do
		suffix=${key%:*}; existed=${key#*:}
		key="ssconf_basic_hy2_${suffix}_${node}"
		if [ "$existed" = 1 ]; then
			dbus set "$key=" >/dev/null 2>&1
		else
			dbus remove "$key" >/dev/null 2>&1
		fi
	done
	return 1
}

ss_hy2_init_node(){
	local node="$1" json mode fast lazy
	ss_hy2_valid_node "$node" || return 1
	ss_hy2_resume_node "$node" || return 1
	json=$(dbus get "ssconf_basic_hy2_json_$node")
	mode=$(dbus get "ssconf_basic_hy2_cc_mode_$node")
	fast=$(dbus get "ssconf_basic_hy2_fast_open_$node")
	lazy=$(dbus get "ssconf_basic_hy2_lazy_$node")
	if [ -z "$json" ]; then
		case "$mode" in bbr|reno) json=e30= ;; *) json=$(ss_hy2_default_json) ;; esac
	fi
	[ -n "$mode" ] || mode=$(ss_hy2_infer_mode "$json") || return 1
	[ -n "$fast" ] || fast=1
	[ -n "$lazy" ] || lazy=1
	ss_hy2_fill_node "$node" "$json" "$mode" "$fast" "$lazy"
}

ss_hy2_snapshot_get(){
	printf '%s\n' "$2" | awk -v key="$1" 'index($0, key "=") == 1 { print substr($0, length(key) + 2); exit }'
}

ss_hy2_load_profile(){
	local node="$1" current_only="$2" snapshot prefix suffix type binary password selected
	HY2_PROFILE_NODE= HY2_PROFILE_SERVER= HY2_PROFILE_PORT= HY2_PROFILE_PASSWORD= HY2_PROFILE_SNI= HY2_PROFILE_INSECURE=
	HY2_NODE_JSON= HY2_NODE_CC_MODE= HY2_NODE_FAST_OPEN= HY2_NODE_LAZY=
	ss_hy2_valid_node "$node" || return 1
	if [ "${SS_CONFIG_FROZEN:-}" = 1 ]; then
		snapshot=$SS_CONFIG_SNAPSHOT
	else
	if [ "$node" = 0 ]; then
		[ "$(dbus get ss_basic_trojan_binary)" = Hysteria2 ] || return 1
	else
		[ "$(dbus get "ssconf_basic_trojan_binary_$node")" = Hysteria2 ] || return 1
	fi
	ss_hy2_init_node "$node" || return 1
	# 一次读取端点和高级配置；不能混用早先export的ss_basic与后来选中的节点。
	snapshot=$(dbus list ss) || return 1
	fi
	if [ "$current_only" = current ]; then
		selected=$(ss_hy2_snapshot_get ssconf_basic_node "$snapshot")
		ss_hy2_valid_node "$selected" || selected=0
		[ "$selected" = "$node" ] || return 1
	fi
	if [ "$node" = 0 ]; then
		prefix=ss_basic_; suffix=""
	else
		prefix=ssconf_basic_; suffix="_$node"
	fi
	type=$(ss_hy2_snapshot_get "${prefix}type${suffix}" "$snapshot")
	binary=$(ss_hy2_snapshot_get "${prefix}trojan_binary${suffix}" "$snapshot")
	[ "$node" != 0 ] || [ "$type" = 4 ] || return 1
	case "$type:$binary" in 4:Hysteria2|:Hysteria2) ;; *) return 1 ;; esac
	HY2_PROFILE_SERVER=$(ss_hy2_snapshot_get "${prefix}server${suffix}" "$snapshot")
	HY2_PROFILE_PORT=$(ss_hy2_snapshot_get "${prefix}port${suffix}" "$snapshot")
	password=$(ss_hy2_snapshot_get "${prefix}password${suffix}" "$snapshot")
	HY2_PROFILE_PASSWORD=$(printf '%s' "$password" | base64_decode 2>/dev/null) || return 1
	HY2_PROFILE_SNI=$(ss_hy2_snapshot_get "${prefix}trojan_sni${suffix}" "$snapshot")
	HY2_PROFILE_INSECURE=$(ss_hy2_snapshot_get "${prefix}allowinsecure${suffix}" "$snapshot")
	[ -n "$HY2_PROFILE_INSECURE" ] || HY2_PROFILE_INSECURE=0
	HY2_NODE_JSON=$(ss_hy2_snapshot_get "ssconf_basic_hy2_json_$node" "$snapshot")
	HY2_NODE_CC_MODE=$(ss_hy2_snapshot_get "ssconf_basic_hy2_cc_mode_$node" "$snapshot")
	HY2_NODE_FAST_OPEN=$(ss_hy2_snapshot_get "ssconf_basic_hy2_fast_open_$node" "$snapshot")
	HY2_NODE_LAZY=$(ss_hy2_snapshot_get "ssconf_basic_hy2_lazy_$node" "$snapshot")
	[ -n "$HY2_PROFILE_SERVER" ] && [ -n "$HY2_PROFILE_PORT" ] && [ -n "$HY2_PROFILE_PASSWORD" ] || return 1
	ss_hy2_decode_json "$HY2_NODE_JSON" >/dev/null || return 1
	case "$HY2_NODE_CC_MODE" in brutal|bbr|reno) ;; *) return 1 ;; esac
	case "$HY2_NODE_FAST_OPEN:$HY2_NODE_LAZY:$HY2_PROFILE_INSECURE" in 0:0:0|0:0:1|0:1:0|0:1:1|1:0:0|1:0:1|1:1:0|1:1:1) ;; *) return 1 ;; esac
	HY2_PROFILE_NODE="$node"
}

ss_hy2_resume_node(){
	local node="$1" record rest json mode fast lazy suffix existing expected
	ss_hy2_valid_node "$node" || return 1
	record=$(dbus get "ssconf_basic_hy2_migrate_pending_$node")
	[ -n "$record" ] || return 0
	# Base64与三个标量均不含|；单键日志避免日志自身出现多字段半成品。
	case "$record" in v1\|*\|*\|*\|*) ;; *) return 1 ;; esac
	rest=${record#v1|}; json=${rest%%|*}; rest=${rest#*|}
	mode=${rest%%|*}; rest=${rest#*|}
	fast=${rest%%|*}; lazy=${rest#*|}
	ss_hy2_decode_json "$json" >/dev/null || return 1
	case "$mode:$fast:$lazy" in brutal:0:0|brutal:0:1|brutal:1:0|brutal:1:1|bbr:0:0|bbr:0:1|bbr:1:0|bbr:1:1|reno:0:0|reno:0:1|reno:1:0|reno:1:1) ;; *) return 1 ;; esac
	# 只恢复有本次日志证明的半成品；用户后来改过的独立值不能被旧日志混合。
	for suffix in json cc_mode fast_open lazy; do
		existing=$(dbus get "ssconf_basic_hy2_${suffix}_${node}")
		case "$suffix" in json) expected="$json" ;; cc_mode) expected="$mode" ;; fast_open) expected="$fast" ;; lazy) expected="$lazy" ;; esac
		[ -z "$existing" ] || [ "$existing" = "$expected" ] || return 1
	done
	ss_hy2_fill_node "$node" "$json" "$mode" "$fast" "$lazy" || return 1
	dbus remove "ssconf_basic_hy2_migrate_pending_$node" >/dev/null 2>&1 || return 1
	[ -z "$(dbus get "ssconf_basic_hy2_migrate_pending_$node")" ]
}

ss_hy2_migrate_legacy(){
	local keys json mode fast lazy key node nodes="" current node_type record
	# 恢复日志先于共享键检测；即使共享来源已清理，也可完成已开始的迁移。
	for key in $(dbus list ssconf_basic_hy2_migrate_pending_ | cut -d= -f1); do
		case "$key" in ssconf_basic_hy2_migrate_pending_*) ;; *) continue ;; esac
		node=${key#ssconf_basic_hy2_migrate_pending_}
		ss_hy2_valid_node "$node" || continue
		ss_hy2_resume_node "$node" || return 1
	done
	keys=$(dbus list ss_basic_hy2_ | cut -d= -f1 | awk '$0 == "ss_basic_hy2_global_json" || $0 == "ss_basic_hy2_cc_mode" || $0 == "ss_basic_hy2_fast_open" || $0 == "ss_basic_hy2_lazy"')
	[ -n "$keys" ] || return 0
	json=$(dbus get ss_basic_hy2_global_json)
	mode=$(dbus get ss_basic_hy2_cc_mode)
	fast=$(dbus get ss_basic_hy2_fast_open)
	lazy=$(dbus get ss_basic_hy2_lazy)
	if [ -n "$json" ]; then
		ss_hy2_decode_json "$json" >/dev/null || return 1
		[ -n "$mode" ] || mode=$(ss_hy2_infer_mode "$json") || return 1
	else
		[ -n "$mode" ] || mode=brutal
		case "$mode" in bbr|reno) json=e30= ;; *) json=$(ss_hy2_default_json) ;; esac
	fi
	[ -n "$fast" ] || fast=1
	[ -n "$lazy" ] || lazy=1
	case "$mode:$fast:$lazy" in brutal:0:0|brutal:0:1|brutal:1:0|brutal:1:1|bbr:0:0|bbr:0:1|bbr:1:0|bbr:1:1|reno:0:0|reno:0:1|reno:1:0|reno:1:1) ;; *) return 1 ;; esac
	for key in $(dbus list ssconf_basic_trojan_binary_ | cut -d= -f1); do
		case "$key" in ssconf_basic_trojan_binary_*) ;; *) continue ;; esac
		node=${key#ssconf_basic_trojan_binary_}
		ss_hy2_valid_node "$node" && [ "$node" != "0" ] || continue
		[ "$(dbus get "$key")" = Hysteria2 ] || continue
		node_type=$(dbus get "ssconf_basic_type_$node")
		case "$node_type" in ''|4) ;; *) continue ;; esac
		nodes="$nodes $node"
	done
	if [ "$(dbus get ss_basic_type)" = 4 ] && [ "$(dbus get ss_basic_trojan_binary)" = Hysteria2 ]; then
		current=$(ss_hy2_current_node)
		case " $nodes " in *" $current "*) ;; *) nodes="$nodes $current" ;; esac
	fi
	for node in $nodes; do
		if ss_hy2_has_node_settings "$node"; then
			# 独立节点只在被使用时补齐和校验；坏B节点不能阻断正常A。
			continue
		else
			record="v1|$json|$mode|$fast|$lazy"
			dbus set "ssconf_basic_hy2_migrate_pending_$node=$record" >/dev/null 2>&1 || return 1
			[ "$(dbus get "ssconf_basic_hy2_migrate_pending_$node")" = "$record" ] || return 1
			ss_hy2_resume_node "$node" || return 1
		fi
	done
	# 只有所有目标保存成功后才删除共享来源；失败时保留原配置供重试。
	for key in ss_basic_hy2_global_json ss_basic_hy2_cc_mode ss_basic_hy2_fast_open ss_basic_hy2_lazy; do
		dbus remove "$key" >/dev/null 2>&1 || return 1
	done
}
