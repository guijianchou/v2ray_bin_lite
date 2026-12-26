#!/bin/sh
# IPv4 DNS helpers. nslookup belongs to the firmware; do not depend on timeout/netstat applets.

ss_dns_cdn_cache(){
	(
	local source="$1" cache="$2" resolver="$3" port="$4" digest header current folder
	digest=$(ss_content_md5 < "$source") || exit 1
	header="# CDN $digest $resolver#$port"
	if [ -s "$cache" ] && IFS= read -r current < "$cache" && [ "$current" = "$header" ]; then
		echo_date "复用 CDN 加速列表，加速 DNS：$resolver"
		exit 0
	fi
	folder=$(ss_private_dir "$cache.new") || exit 1
	trap 'rm -rf "$folder"' EXIT
	trap 'exit 1' HUP TERM INT
	# Keep the key and the rows in one file. A reader always sees a completed version.
	LC_ALL=C sort -u "$source" > "$folder/domains" || exit 1
	awk -v header="$header" -v endpoint="$resolver#$port" '
		BEGIN {print header}
		NF {print "server=/." $0 "/" endpoint}
	' "$folder/domains" > "$folder/cache" || exit 1
	mv -f "$folder/cache" "$cache" || exit 1
	echo_date "已生成 CDN 加速列表，加速 DNS：$resolver"
	)
}

ss_dns_normalize_domains(){
	awk '
	{
		sub(/#.*/, ""); gsub(/^[ \t\r]+|[ \t\r]+$/, ""); d=tolower($0)
		sub(/\.$/, "", d)
		if (d == "" || length(d)>253 || d !~ /\./ || d ~ /[^a-z0-9.-]/ || d ~ /^[0-9.]+$/) next
		n=split(d,a,"."); ok=1
		for(i=1;i<=n;i++) if(length(a[i])<1 || length(a[i])>63 || a[i] ~ /^-/ || substr(a[i],length(a[i]),1)=="-") ok=0
		if(ok && !seen[d]++) print d
	}'
}

ss_dns_answer_ipv4(){
	# Only answer sections, never the resolver address, CNAME text, or IPv6 answers.
	awk '
	function valid(ip, a,n,i) {
		n=split(ip,a,"."); if(n!=4) return 0
		for(i=1;i<=4;i++) if(a[i] !~ /^[0-9]+$/ || a[i]>255 || length(a[i])>3) return 0
		return a[1]!=0 && a[1]<224
	}
	/^Name:/ {answer=1; next}
	answer && /^Address([ \t]+[0-9]+)?:/ {
		for(i=2;i<=NF;i++) if(valid($i) && !seen[$i]++) print $i
	}'
}

ss_dns_deadline(){
	# The caller owns all listed children and waits for them before returning.
	local seconds="$1" children="$2" marker="${3:-}" sleeper child identity identities="" token
	for child in $children; do
		identity=$(ss_dns_process_identity "$child") || continue
		identities="$identities $child:$identity"
	done
	trap 'kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null; exit 0' TERM INT
	sleep "$seconds" & sleeper=$!
	wait "$sleeper"
	for token in $identities; do
		child=${token%%:*}; identity=${token#*:}
		if [ "$(ss_dns_process_identity "$child")" = "$identity" ]; then
			[ -z "$marker" ] || : > "$marker"
			kill -9 "$child" 2>/dev/null
		fi
	done
}

ss_dns_process_identity(){
	awk '{sub(/^.*\) /, ""); if($1!="Z" && $20 ~ /^[0-9]+$/) {print $20; found=1}} END {exit !found}' "/proc/$1/stat" 2>/dev/null
}

ss_dns_now(){
	# Monotonic seconds: NTP adjustments must not extend the startup budget.
	cut -d. -f1 /proc/uptime
}

ss_dns_query_ipv4(){
	local domain="$1" resolver="$2" seconds="${3:-2}" folder query guard status=1
	SS_DNS_QUERY_REASON="invalid_domain"
	case "$seconds" in 1|2|3|4|5|6|7|8) ;; *) seconds=2 ;; esac
	[ "$(printf '%s\n' "$domain" | ss_dns_normalize_domains)" = "$domain" ] || return 1
	folder=$(ss_private_dir /tmp/ss-dns-query) || { SS_DNS_QUERY_REASON="temp_failed"; return 1; }
	nslookup "$domain" "$resolver" >"$folder/answer" 2>/dev/null & query=$!
	ss_dns_deadline "$seconds" "$query" "$folder/timed_out" >/dev/null 2>&1 & guard=$!
	wait "$query" 2>/dev/null && status=0
	kill "$guard" 2>/dev/null
	wait "$guard" 2>/dev/null
	if [ "$status" = 0 ]; then
		ss_dns_answer_ipv4 <"$folder/answer" >"$folder/ips"
		if [ -s "$folder/ips" ]; then
			cat "$folder/ips"
			SS_DNS_QUERY_REASON="ipv4_ok"
		else
			status=1
			SS_DNS_QUERY_REASON="no_ipv4"
		fi
	elif [ -f "$folder/timed_out" ]; then
		SS_DNS_QUERY_REASON="timeout"
	else
		SS_DNS_QUERY_REASON="query_failed"
	fi
	rm -rf "$folder"
	return "$status"
}

ss_dns_valid_ipv4(){
	awk -v ip="$1" 'BEGIN {
		n=split(ip,a,"."); if(n!=4) exit 1;
		for(i=1;i<=4;i++) if(a[i]!~/^[0-9]+$/ || a[i]>255 || length(a[i])>3 || (length(a[i])>1 && substr(a[i],1,1)=="0")) exit 1;
		exit !(a[1]>0 && a[1]<224)
	}'
}

# At most two seconds per stage (primary, independent fallback, system resolver).
# Empty/invalid answers are failures even when nslookup exits successfully.
# Populates caller-scoped SS_BOOTSTRAP_IP (first IPv4), SS_BOOTSTRAP_IPS (all valid IPv4s),
# and SS_BOOTSTRAP_RESOLVER (the validated IPv4 resolver that actually succeeded, or empty
# when the host was already an IPv4 or only system resolveip succeeded).
ss_dns_bootstrap_ipv4_resolve(){
	local host="$1" resolver="$2" answer line ips="" first="" folder query guard status
	SS_BOOTSTRAP_IP=""
	SS_BOOTSTRAP_IPS=""
	SS_BOOTSTRAP_RESOLVER=""
	if ss_dns_valid_ipv4 "$host"; then
		SS_BOOTSTRAP_IP="$host"
		SS_BOOTSTRAP_IPS="$host"
		return 0
	fi
	host=$(printf '%s\n' "$host" | ss_dns_normalize_domains)
	[ -n "$host" ] || return 1
	ss_dns_valid_ipv4 "$resolver" || resolver=114.114.114.114
	if answer=$(ss_dns_query_ipv4 "$host" "$resolver" 2); then
		for line in $answer; do
			if ss_dns_valid_ipv4 "$line"; then
				[ -n "$first" ] || first="$line"
				case " $ips " in *" $line "*) ;; *) ips="${ips:+$ips }$line" ;; esac
			fi
		done
		if [ -n "$first" ]; then
			SS_BOOTSTRAP_IP="$first"
			SS_BOOTSTRAP_IPS="$ips"
			SS_BOOTSTRAP_RESOLVER="$resolver"
			return 0
		fi
	fi
	if [ "$resolver" != 223.5.5.5 ] && answer=$(ss_dns_query_ipv4 "$host" 223.5.5.5 2); then
		for line in $answer; do
			if ss_dns_valid_ipv4 "$line"; then
				[ -n "$first" ] || first="$line"
				case " $ips " in *" $line "*) ;; *) ips="${ips:+$ips }$line" ;; esac
			fi
		done
		if [ -n "$first" ]; then
			SS_BOOTSTRAP_IP="$first"
			SS_BOOTSTRAP_IPS="$ips"
			SS_BOOTSTRAP_RESOLVER="223.5.5.5"
			return 0
		fi
	fi
	folder=$(ss_private_dir /tmp/ss-bootstrap) || return 1
	resolveip -4 -t 2 "$host" >"$folder/answer" 2>/dev/null & query=$!
	ss_dns_deadline 2 "$query" >/dev/null 2>&1 & guard=$!
	status=1; wait "$query" 2>/dev/null && status=0
	kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null
	if [ "$status" = 0 ]; then
		while IFS= read -r answer || [ -n "$answer" ]; do
			if ss_dns_valid_ipv4 "$answer"; then
				[ -n "$first" ] || first="$answer"
				case " $ips " in *" $answer "*) ;; *) ips="${ips:+$ips }$answer" ;; esac
			fi
		done <"$folder/answer"
	fi
	rm -rf "$folder"
	if [ -n "$first" ]; then
		SS_BOOTSTRAP_IP="$first"
		SS_BOOTSTRAP_IPS="$ips"
		SS_BOOTSTRAP_RESOLVER=""
		return 0
	fi
	return 1
}

ss_dns_bootstrap_ipv4(){
	local SS_BOOTSTRAP_IP="" SS_BOOTSTRAP_IPS="" SS_BOOTSTRAP_RESOLVER=""
	ss_dns_bootstrap_ipv4_resolve "$1" "$2" || return 1
	printf '%s\n' "$SS_BOOTSTRAP_IP"
}

# Persist normalized node resolver pinning (only when an explicit IPv4 resolver succeeded)
# and record the resolved IPv4 in /tmp/ss_host.conf without symlinking it into dnsmasq.d.
ss_dns_apply_node_record(){
	local original="$1" server_ip="$2" effective_resolver="$3"
	local server_conf="${4:-/jffs/configs/dnsmasq.d/ss_server.conf}"
	local host_conf="${5:-/tmp/ss_host.conf}"
	local normalized
	normalized=$(printf '%s\n' "$original" | ss_dns_normalize_domains)
	[ -n "$normalized" ] || return 0
	if ss_dns_valid_ipv4 "$effective_resolver"; then
		mkdir -p "$(dirname "$server_conf")" 2>/dev/null || :
		printf 'server=/%s/%s#53\n' "$normalized" "$effective_resolver" > "$server_conf"
	else
		rm -f "$server_conf"
	fi
	printf 'address=/%s/%s\n' "$normalized" "$server_ip" > "$host_conf"
}

ss_dns_local_53_ready(){
	awk 'FNR>1 {n=split($2,a,":"); if(toupper(a[n])=="0035") {found=1; exit}} END {exit !found}' /proc/net/udp /proc/net/udp6 2>/dev/null
}

ss_dns_runtime_guard(){
	local revision="$1" generation="$2" require_both="${3:-0}" udp_token=""
	if [ "$require_both" = "1" ]; then
		[ -n "$revision" ] && [ -n "$generation" ] || return 1
	else
		[ -n "$revision$generation" ] || return 0
	fi
	[ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ] || return 1
	udp_token=$(dbus get ss_runtime_udp_token 2>/dev/null)
	case "$udp_token" in rebuilding-*) return 1 ;; esac
	[ -z "$revision" ] || [ "$(dbus get ss_runtime_config_revision 2>/dev/null)" = "$revision" ] || return 1
	[ -z "$generation" ] || [ "$(dbus get ss_runtime_exit_generation 2>/dev/null)" = "$generation" ] || return 1
	return 0
}

ss_dns_publish_runtime_state(){
	local state="$1" source="$2" revision="$3" generation="$4" require_both="$5"
	local reason="${6:-unknown}" lock="${SS_LIFECYCLE_LOCK:-/var/lock/koolss.lock}" locked=0 now_time="" rc=0
	local clean_reason="" snapshot=""
	if [ -n "$revision$generation" ]; then
		type flock >/dev/null 2>&1 || return 4
		if ! ( : >> "$lock" ) 2>/dev/null; then
			lock="/tmp/koolss.lock"
		fi
		( : >> "$lock" ) 2>/dev/null || return 4
		exec 8>> "$lock" || return 4
		flock -x 8 2>/dev/null || { exec 8>&-; return 4; }
		locked=1
	fi
	if ! ss_dns_runtime_guard "$revision" "$generation" "$require_both"; then
		[ "$locked" = "1" ] && { flock -u 8 2>/dev/null || :; exec 8>&-; }
		return 2
	fi
	now_time=$(date '+%H:%M:%S' 2>/dev/null)
	clean_reason=$(printf '%s' "$reason" | tr -s ' \t\r\n|' '_')
	[ -n "$clean_reason" ] || clean_reason="unknown"
	snapshot="v=1 state=$state source=$source time=${now_time:--} reason=$clean_reason rev=${revision:--} gen=${generation:--}"
	# Commit the single-key authority first. Modern UI, diagnostics and periodic recovery
	# read this snapshot exclusively so partial mirror writes can never splice old state + new time.
	if ! dbus set "ss_runtime_dns_snapshot=$snapshot" >/dev/null 2>&1; then
		dbus remove ss_runtime_dns_snapshot >/dev/null 2>&1 || :
		dbus set ss_runtime_dns_query_state="unknown" >/dev/null 2>&1 || :
		dbus remove ss_runtime_dns_query_time >/dev/null 2>&1 || :
		dbus remove ss_runtime_dns_query_source >/dev/null 2>&1 || :
		dbus remove ss_runtime_dns_query_reason >/dev/null 2>&1 || :
		[ "$locked" = "1" ] && { flock -u 8 2>/dev/null || :; exec 8>&-; }
		return 4
	fi
	# Snapshot is the authority. Legacy mirrors are compatibility-only.
	dbus set ss_runtime_dns_query_source="$source" >/dev/null 2>&1 || :
	dbus set ss_runtime_dns_query_reason="$clean_reason" >/dev/null 2>&1 || :
	[ -z "$now_time" ] || dbus set ss_runtime_dns_query_time="$now_time" >/dev/null 2>&1 || :
	dbus set ss_runtime_dns_query_state="$state" >/dev/null 2>&1 || :
	[ "$locked" = "1" ] && { flock -u 8 2>/dev/null || :; exec 8>&-; }
	return 0
}

ss_dns_discard_runtime(){
	SS_DNS_VERIFY_REASON="cancelled"
	# Background startup checks are advisory; interactive rechecks must distinguish cancellation.
	[ "$1" = "startup" ] && return 0
	return 2
}

# Called after dnsmasq and routing are applied. A remote failure is degraded,
# unlike a missing local DNS process/listener, which aborts startup.
# Optional revision/generation prevent an async background check from overwriting a newer apply.
# Probe bundled foreign-list domains; record timeout/failure/no-IPv4 separately without
# assuming that a particular resolver's delay is caused by reverse-PTR lookups.
# Recheck returns 0=published success, 1=published failure, 2=cancelled, 4=publication error.
ss_dns_verify_runtime(){
	local revision="${1:-}" generation="${2:-}" source="${3:-startup}"
	local attempt=0 max_attempts=2 query_timeout=5 retry_delay=2 wait_53=0 require_both=0 pub_rc=0 probe_domain=""
	local query_reason="" reasons=""
	SS_DNS_VERIFY_REASON=""
	if [ "$source" = "recheck" ]; then
		max_attempts=2
		query_timeout=5
		retry_delay=1
		require_both=1
	else
		source="startup"
		# service restart_dnsmasq on Merlin 380 may finish asynchronously; wait boundedly for UDP/53.
		while [ "$wait_53" -lt 3 ]; do
			ss_dns_runtime_guard "$revision" "$generation" "$require_both" || { ss_dns_discard_runtime "$source"; return $?; }
			ss_dns_local_53_ready && break
			wait_53=$((wait_53 + 1))
			sleep 1
		done
	fi
	while [ "$attempt" -lt "$max_attempts" ]; do
		ss_dns_runtime_guard "$revision" "$generation" "$require_both" || { ss_dns_discard_runtime "$source"; return $?; }
		if [ "$attempt" = "0" ]; then
			probe_domain="github.com"
		else
			probe_domain="www.wikipedia.org"
		fi
		SS_DNS_QUERY_REASON="query_failed"
		if ss_dns_query_ipv4 "$probe_domain" 127.0.0.1 "$query_timeout" >/dev/null; then
			pub_rc=0
			SS_DNS_VERIFY_REASON="${reasons}${probe_domain}:ipv4_ok"
			ss_dns_publish_runtime_state ready "$source" "$revision" "$generation" "$require_both" "$SS_DNS_VERIFY_REASON" || pub_rc=$?
			[ "$pub_rc" != 2 ] || { ss_dns_discard_runtime "$source"; return $?; }
			[ "$pub_rc" = 0 ] || SS_DNS_VERIFY_REASON="publish_failed"
			return "$pub_rc"
		fi
		case "$SS_DNS_QUERY_REASON" in timeout|no_ipv4|temp_failed|invalid_domain) query_reason="$SS_DNS_QUERY_REASON" ;; *) query_reason="query_failed" ;; esac
		reasons="${reasons}${probe_domain}:${query_reason},"
		attempt=$((attempt + 1))
		[ "$attempt" -lt "$max_attempts" ] && sleep "$retry_delay"
	done
	pub_rc=0
	SS_DNS_VERIFY_REASON="${reasons%,}"
	ss_dns_publish_runtime_state degraded "$source" "$revision" "$generation" "$require_both" "$SS_DNS_VERIFY_REASON" || pub_rc=$?
	[ "$pub_rc" != 2 ] || { ss_dns_discard_runtime "$source"; return $?; }
	[ "$pub_rc" = 0 ] || { SS_DNS_VERIFY_REASON="publish_failed"; return "$pub_rc"; }
	[ "$source" = "startup" ] && echo_date "DNS实际查询未成功：本地服务已启动，但上游或网络暂不可达；代理继续运行。"
	return 1
}

# Controlled live recheck guarded by active revision + generation (skips during rebuild/stop).
ss_dns_recheck_runtime(){
	local min_interval="${1:-0}" stamp="${SS_DNS_RECHECK_STAMP:-/tmp/ss_dns_recheck.last}"
	local rev gen udp_token last_run now_s
	SS_DNS_VERIFY_REASON="cancelled"
	[ "$(dbus get ss_basic_enable 2>/dev/null)" = "1" ] || return 2
	udp_token=$(dbus get ss_runtime_udp_token 2>/dev/null)
	case "$udp_token" in rebuilding-*) return 2 ;; esac
	rev=$(dbus get ss_runtime_config_revision 2>/dev/null)
	gen=$(dbus get ss_runtime_exit_generation 2>/dev/null)
	[ -n "$rev" ] && [ -n "$gen" ] || return 2
	case "$min_interval" in ''|*[!0-9]*) min_interval=0 ;; esac
	if [ "$min_interval" -gt 0 ] && [ -r "$stamp" ]; then
		last_run=$(cat "$stamp" 2>/dev/null)
		now_s=$(date +%s 2>/dev/null)
		case "$last_run" in ''|*[!0-9]*) last_run=0 ;; esac
		case "$now_s" in ''|*[!0-9]*) now_s=0 ;; esac
		if [ "$last_run" -gt 0 ] && [ "$now_s" -ge "$last_run" ] && [ $((now_s - last_run)) -lt "$min_interval" ]; then
			SS_DNS_VERIFY_REASON="rate_limited"
			return 3
		fi
	fi
	now_s=$(date +%s 2>/dev/null)
	case "$now_s" in ''|*[!0-9]*) ;; *) printf '%s\n' "$now_s" > "$stamp" 2>/dev/null ;; esac
	ss_dns_verify_runtime "$rev" "$gen" recheck
}

ss_dns_warm_lists(){
	[ -n "$ss_wan_white_domain$ss_wan_black_domain" ] || return 0
	# Synchronous bounded work: no detached writer can populate a later restart's sets.
	(
	local folder pids="" guard="" budget="${SS_DNS_WARM_BUDGET:-8}" parallel="${SS_DNS_WARM_PARALLEL:-3}"
	local start now remaining limit index=0 total=0 attempted=0 success=0 failed=0 timed=0
	local batch domain setname pid status elapsed ip owner="$$" owner_identity
	case "$budget" in 1|2|3|4|5|6|7|8|9|10) ;; *) budget=8 ;; esac
	case "$parallel" in 1|2|3|4) ;; *) parallel=3 ;; esac
	folder=$(ss_private_dir /tmp/ss-dns-warm) || exit 0
	owner_identity=$(ss_dns_process_identity "$owner") || { rm -rf "$folder"; exit 0; }
	trap 'for pid in $pids $guard; do kill "$pid" 2>/dev/null; done; for pid in $pids $guard; do wait "$pid" 2>/dev/null; done; rm -rf "$folder"' EXIT
	trap 'exit 1' TERM INT HUP
	printf '%s' "$ss_wan_white_domain" | base64_decode | ss_dns_normalize_domains >"$folder/white"
	printf '%s' "$ss_wan_black_domain" | base64_decode | ss_dns_normalize_domains >"$folder/black"
	cat "$folder/white" "$folder/black" | sort -u >"$folder/domains"
	total=$(wc -l <"$folder/domains" | tr -d ' ')
	[ "$total" -gt 0 ] || exit 0
	echo_date "预解析域名黑白名单：${total}个去重域名，沿用本机DNS分流，最多${parallel}个并发，总预算${budget}秒。"
	start=$(ss_dns_now)
	while [ "$attempted" -lt "$total" ]; do
		now=$(ss_dns_now); remaining=$((budget - now + start))
		[ "$remaining" -gt 0 ] || break
		limit=3; [ "$remaining" -ge "$limit" ] || limit="$remaining"
		batch=0; pids=""; : >"$folder/batch"
		while [ "$batch" -lt "$parallel" ] && [ "$attempted" -lt "$total" ]; do
			attempted=$((attempted + 1)); batch=$((batch + 1)); index=$((index + 1))
			domain=$(sed -n "${attempted}p" "$folder/domains")
			# dnsmasq is already restarted with wblist.conf: it chooses the correct
			# China/foreign/SmartDNS upstream and port. Never bypass it with public DNS.
			nslookup "$domain" 127.0.0.1 >"$folder/answer.$index" 2>/dev/null & pid=$!
			pids="$pids $pid"
			printf '%s %s %s\n' "$pid" "$index" "$domain" >>"$folder/batch"
		done
		ss_dns_deadline "$limit" "$pids" >/dev/null 2>&1 & guard=$!
		while read -r pid index domain; do
			status=0; wait "$pid" 2>/dev/null || status=$?
			if [ "$status" = 0 ]; then
				ss_dns_answer_ipv4 <"$folder/answer.$index" >"$folder/ips.$index"
				if [ -s "$folder/ips.$index" ]; then
					success=$((success + 1))
					for setname in white black; do
						grep -Fxq "$domain" "$folder/$setname" || continue
						while read -r ip; do printf 'add %s_list %s\n' "$setname" "$ip"; done <"$folder/ips.$index" >>"$folder/restore"
					done
				else failed=$((failed + 1)); fi
			else
				failed=$((failed + 1))
				[ "$status" -lt 128 ] || timed=$((timed + 1))
			fi
		done <"$folder/batch"
		kill "$guard" 2>/dev/null; wait "$guard" 2>/dev/null
		pids=""; guard=""
	done
	# If the initiating apply process was killed, never write into another run's sets.
	[ "$(ss_dns_process_identity "$owner")" = "$owner_identity" ] || exit 0
	if [ -s "$folder/restore" ]; then
		# ipset is parent-only and batched; workers never mutate firewall state.
		{ sort -u "$folder/restore"; echo COMMIT; } | ipset -! -R >/dev/null 2>&1 || echo_date "预解析结果写入ipset失败，后续DNS查询仍会按名单规则补充。"
	fi
	elapsed=$(($(ss_dns_now) - start))
	echo_date "域名预解析完成：成功${success}，失败${failed}（超时${timed}），未查询$((total - attempted))，耗时${elapsed}秒；未命中项由后续DNS查询填充。"
	)
}
