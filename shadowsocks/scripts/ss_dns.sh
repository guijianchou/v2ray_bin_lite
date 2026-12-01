#!/bin/sh
# IPv4 DNS helpers. nslookup belongs to the firmware; do not depend on timeout/netstat applets.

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
	local seconds="$1" children="$2" sleeper child identity identities="" token
	for child in $children; do
		identity=$(ss_dns_process_identity "$child") || continue
		identities="$identities $child:$identity"
	done
	trap 'kill "$sleeper" 2>/dev/null; wait "$sleeper" 2>/dev/null; exit 0' TERM INT
	sleep "$seconds" & sleeper=$!
	wait "$sleeper"
	for token in $identities; do
		child=${token%%:*}; identity=${token#*:}
		[ "$(ss_dns_process_identity "$child")" = "$identity" ] && kill -9 "$child" 2>/dev/null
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
	case "$seconds" in 1|2|3|4|5) ;; *) seconds=2 ;; esac
	[ "$(printf '%s\n' "$domain" | ss_dns_normalize_domains)" = "$domain" ] || return 1
	folder=$(mktemp -d /tmp/ss-dns-query.XXXXXX) || return 1
	nslookup "$domain" "$resolver" >"$folder/answer" 2>/dev/null & query=$!
	ss_dns_deadline "$seconds" "$query" >/dev/null 2>&1 & guard=$!
	wait "$query" 2>/dev/null && status=0
	kill "$guard" 2>/dev/null
	wait "$guard" 2>/dev/null
	if [ "$status" = 0 ]; then
		ss_dns_answer_ipv4 <"$folder/answer" >"$folder/ips"
		[ -s "$folder/ips" ] && cat "$folder/ips" || status=1
	fi
	rm -rf "$folder"
	return "$status"
}

ss_dns_warm_lists(){
	# Synchronous bounded work: no detached writer can populate a later restart's sets.
	(
	local folder pids="" guard="" budget="${SS_DNS_WARM_BUDGET:-8}" parallel="${SS_DNS_WARM_PARALLEL:-3}"
	local start now remaining limit index=0 total=0 attempted=0 success=0 failed=0 timed=0
	local batch domain setname pid status elapsed ip owner="$$" owner_identity
	case "$budget" in 1|2|3|4|5|6|7|8|9|10) ;; *) budget=8 ;; esac
	case "$parallel" in 1|2|3|4) ;; *) parallel=3 ;; esac
	folder=$(mktemp -d /tmp/ss-dns-warm.XXXXXX) || exit 0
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
		limit=2; [ "$remaining" -ge "$limit" ] || limit="$remaining"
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
