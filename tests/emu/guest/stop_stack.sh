#!/bin/sh
for f in /tmp/dnsmasq.pid /tmp/chinadns-ng.pid /tmp/dns2socks.pid; do
	[ -f "$f" ] && kill "$(cat "$f")" 2>/dev/null
done
killall dnsmasq chinadns-ng dns2socks 2>/dev/null
sleep 0.2
rm -f /tmp/dnsmasq.pid /tmp/chinadns-ng.pid /tmp/dns2socks.pid
