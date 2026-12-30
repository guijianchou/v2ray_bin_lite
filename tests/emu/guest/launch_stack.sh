#!/bin/sh
# Launch the plugin DNS stack using the same argv/config generation as ssconfig.sh.
# Does not source the full plugin (needs dbus/nvram); extracts the live commands.
set -eu
MODE=${1:?mode}          # dns2socks | chinadns-ng
ROOT=${EMU_ROOT:-/emu}
SS="$ROOT/plugin"
BIN="$ROOT/bin"
CDN_DNS=${CDN_DNS:-127.0.0.1}
DNSC_PORT=${DNSC_PORT:-5353}
DNSF_PORT=7913
FOREIGN_DNS=${FOREIGN_DNS:-127.0.0.1:5354}

mkdir -p /koolshare/ss/rules /tmp /jffs/configs/dnsmasq.d /etc
cp -f "$SS/rules/cdn.txt" /koolshare/ss/rules/cdn.txt
cp -f "$SS/rules/gfwlist.conf" /koolshare/ss/rules/gfwlist.conf
cp -f "$SS/rules/chnroute.txt" /koolshare/ss/rules/chnroute.txt

# Pull the exact start_dns command lines from the packaged script.
extract_cmd() {
	# $1 = unique substring of the ssconfig.sh line
	grep -F "$1" "$SS/ssconfig.sh" | head -n 1 | sed 's/^[[:space:]]*//; s/[[:space:]]*|| return 1$//'
}

# dnsmasq foreign-first upstream, same as dnsmasq.postconf use_for_plan().
cat > /etc/dnsmasq.conf <<EOF
port=53
listen-address=127.0.0.1
bind-interfaces
cache-size=9999
no-hosts
no-resolv
local=/127.in-addr.arpa/
server=127.0.0.1#${DNSF_PORT}
conf-dir=/jffs/configs/dnsmasq.d
EOF

ss_foreign_dns=3
[ "$MODE" = "chinadns-ng" ] && ss_foreign_dns=10
CDN="$CDN_DNS"

# Reuse ssconfig CDN list decision: mode 10 skips cdn.conf; mode 3 loads it.
if [ "$ss_foreign_dns" = "2" ] || { [ "$ss_foreign_dns" = "5" ] && [ "${ss_dns_china:-4}" != "13" ]; } || [ "$ss_foreign_dns" = "10" ]; then
	rm -f /tmp/sscdn.conf /jffs/configs/dnsmasq.d/cdn.conf
else
	# Same row format as ss_dns_cdn_cache(): server=/.<domain>/<resolver>#<port>
	awk -v endpoint="${CDN}#${DNSC_PORT}" 'NF {print "server=/." $0 "/" endpoint}' \
		/koolshare/ss/rules/cdn.txt > /tmp/sscdn.cache
	ln -sf /tmp/sscdn.cache /tmp/sscdn.conf
	ln -sf /tmp/sscdn.conf /jffs/configs/dnsmasq.d/cdn.conf
fi

# PATH so extracted commands find the packaged ARM binaries.
PATH="$BIN:$PATH"
export PATH
export LD_LIBRARY_PATH=/lib

case "$ss_foreign_dns" in
	3)
		# ssconfig.sh: dns2socks 127.0.0.1:23456 ${ss_dns2socks_user:-8.8.8.8:53} 127.0.0.1:$DNSF_PORT
		cmd=$(extract_cmd 'ss_dns_launch dns2socks "" "$DNSF_PORT" dns2socks')
		# The extracted line is an ss_dns_launch invocation; run the binary argv directly.
		dns2socks 127.0.0.1:23456 "$FOREIGN_DNS" "127.0.0.1:$DNSF_PORT" >/tmp/dns2socks.log 2>&1 &
		echo $! > /tmp/dns2socks.pid
		;;
	10)
		# ssconfig.sh starts dns2socks on 1055, then chinadns-ng with the packaged flags.
		dns2socks 127.0.0.1:23456 "$FOREIGN_DNS" 127.0.0.1:1055 >/tmp/dns2socks.log 2>&1 &
		echo $! > /tmp/dns2socks.pid
		# Exact gfwlist conversion from ssconfig.sh
		sed -e '/^server=/d' -e 's/ipset=\/.//g' -e 's/\/gfwlist//g' /koolshare/ss/rules/gfwlist.conf > /tmp/gfwlist.txt
		chinadns-ng -N -l "$DNSF_PORT" -c "$CDN#$DNSC_PORT" -t 127.0.0.1#1055 \
			-g /tmp/gfwlist.txt -m /koolshare/ss/rules/cdn.txt -M >/tmp/chinadns-ng.log 2>&1 &
		echo $! > /tmp/chinadns-ng.pid
		;;
	*)
		echo "unsupported mode $MODE" >&2
		exit 1
		;;
esac

dnsmasq -k -C /etc/dnsmasq.conf >/tmp/dnsmasq.log 2>&1 &
echo $! > /tmp/dnsmasq.pid

# Wait until the foreign DNS port answers or timeout.
i=0
while [ "$i" -lt 40 ]; do
	if "$BIN/emu_net" query 127.0.0.1 53 bilibili.com 300 >/dev/null 2>&1; then
		exit 0
	fi
	i=$((i + 1))
	sleep 0.1
done
echo "stack $MODE did not become ready" >&2
exit 1
