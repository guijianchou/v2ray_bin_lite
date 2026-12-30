#!/bin/sh
set -eu
BIN=/emu/bin
SAMPLES=${SAMPLES:-5}
TIMEOUT_MS=${TIMEOUT_MS:-6000}

# Confirm the packaged start_dns lines still match what we launch.
grep -F 'dns2socks 127.0.0.1:23456 "${ss_dns2socks_user:-8.8.8.8:53}" "127.0.0.1:$DNSF_PORT"' /emu/plugin/ssconfig.sh >/dev/null
grep -F 'chinadns-ng -N -l "$DNSF_PORT" -c "$CDN#$DNSC_PORT" -t 127.0.0.1#1055 -g /tmp/gfwlist.txt -m /koolshare/ss/rules/cdn.txt -M' /emu/plugin/ssconfig.sh >/dev/null

"$BIN/emu_net" dns 127.0.0.1 5353 /emu/maps/china.map &
echo $! > /tmp/china-dns.pid
"$BIN/emu_net" dns 127.0.0.1 5354 /emu/maps/foreign.map &
echo $! > /tmp/foreign-dns.pid
sleep 0.2

percentile() {
	# stdin: numbers, $1 percentile 50 or 95
	sort -n | awk -v p="$1" '
		{ a[NR]=$1 }
		END {
			if (NR==0) { print "-"; exit }
			idx=int((p/100)*(NR-1)+1.5)
			if (idx<1) idx=1
			if (idx>NR) idx=NR
			printf "%.1f", a[idx]
		}'
}

run_cell() {
	mode=$1
	proxy=$2
	domain=$3
	expect=$4
	kind=$5
	okn=0
	timeoutn=0
	wrong=0
	poison=0
	: > /tmp/lat.txt
	i=1
	while [ "$i" -le "$SAMPLES" ]; do
		line=$("$BIN/emu_net" query 127.0.0.1 53 "$domain" "$TIMEOUT_MS" || true)
		ms=$(echo "$line" | sed -n 's/.*ms=\([0-9.]*\).*/\1/p')
		ip=$(echo "$line" | sed -n 's/.*ip=\([^ ]*\).*/\1/p')
		ok=$(echo "$line" | sed -n 's/.*ok=\([01]\).*/\1/p')
		[ -n "$ms" ] && echo "$ms" >> /tmp/lat.txt
		if [ "$ok" != 1 ] || [ "$ip" = "-" ] || [ -z "$ip" ]; then
			timeoutn=$((timeoutn + 1))
		else
			okn=$((okn + 1))
			if [ "$ip" != "$expect" ]; then
				wrong=$((wrong + 1))
				# China upstream fake / poisoned answer leaking through.
				if [ "$ip" = "1.2.3.4" ] || [ "$ip" = "8.8.8.8" ] || [ "$ip" = "1.2.3.5" ]; then
					poison=$((poison + 1))
				fi
			fi
		fi
		i=$((i + 1))
	done
	p50=$(percentile 50 < /tmp/lat.txt)
	p95=$(percentile 95 < /tmp/lat.txt)
	echo "EMU_CELL mode=$mode proxy=$proxy kind=$kind domain=$domain expect=$expect ok=$okn timeout=$timeoutn wrong=$wrong poison=$poison p50=$p50 p95=$p95"
}

rss_cpu() {
	pid=$1
	name=$2
	if [ -n "$pid" ] && [ -d "/proc/$pid" ]; then
		rss=$(awk '/VmRSS:/ {print $2}' "/proc/$pid/status")
		cpu=$(awk '{print $14+$15}' "/proc/$pid/stat")
		echo "EMU_PROC name=$name pid=$pid rss_kb=${rss:-0} cpu_ticks=${cpu:-0}"
	else
		echo "EMU_PROC name=$name pid=- rss_kb=0 cpu_ticks=0"
	fi
}

for mode in dns2socks chinadns-ng; do
	for proxy in normal blackhole refuse; do
		/emu/stop_stack.sh
		killall emu_net 2>/dev/null || true
		"$BIN/emu_net" dns 127.0.0.1 5353 /emu/maps/china.map &
		"$BIN/emu_net" dns 127.0.0.1 5354 /emu/maps/foreign.map &
		"$BIN/emu_net" socks 127.0.0.1 23456 "$proxy" &
		echo $! > /tmp/socks.pid
		sleep 0.2
		if ! /emu/launch_stack.sh "$mode"; then
			echo "EMU_CELL mode=$mode proxy=$proxy kind=stack domain=- expect=- ok=0 timeout=$SAMPLES wrong=0 poison=0 p50=- p95=-"
			continue
		fi
		run_cell "$mode" "$proxy" bilibili.com 223.5.5.10 cdn
		run_cell "$mode" "$proxy" www.bilibili.com 223.5.5.11 cdn_suffix
		run_cell "$mode" "$proxy" bilibili.cn 223.5.5.13 cdn_tld_cn
		run_cell "$mode" "$proxy" nocdn-china.com 223.5.5.12 chnroute_nocdn
		run_cell "$mode" "$proxy" google.com 142.250.1.1 gfw
		run_cell "$mode" "$proxy" example.com 93.184.216.34 foreign
		run_cell "$mode" "$proxy" poisoned.example 93.184.216.99 poisoned
		if [ "$mode" = chinadns-ng ]; then
			rss_cpu "$(cat /tmp/chinadns-ng.pid 2>/dev/null)" chinadns-ng
			if ipset test chnroute 223.5.5.11 >/dev/null 2>&1; then
				echo "EMU_CHNROUTE_TEST mode=$mode proxy=$proxy hit=1"
			else
				echo "EMU_CHNROUTE_TEST mode=$mode proxy=$proxy hit=0"
			fi
		fi
		rss_cpu "$(cat /tmp/dns2socks.pid 2>/dev/null)" dns2socks
	done
done

# If chinadns-ng uses chnroute, a no-cdn China name should stop being accepted
# from the China upstream once the set is empty and the proxy is a blackhole.
/emu/stop_stack.sh
ipset flush chnroute
killall emu_net 2>/dev/null || true
"$BIN/emu_net" dns 127.0.0.1 5353 /emu/maps/china.map &
"$BIN/emu_net" dns 127.0.0.1 5354 /emu/maps/foreign.map &
"$BIN/emu_net" socks 127.0.0.1 23456 blackhole &
sleep 0.2
if /emu/launch_stack.sh chinadns-ng; then
	run_cell chinadns-ng blackhole_empty_chnroute nocdn-china.com 223.5.5.12 chnroute_nocdn
fi

/emu/stop_stack.sh
killall emu_net 2>/dev/null || true
