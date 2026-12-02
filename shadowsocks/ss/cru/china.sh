#!/bin/sh
source /koolshare/scripts/base.sh
LOGTIME=$(date "+%Y-%m-%d %H:%M:%S")

# 主界面通过 /ss_status 轮询国内/国外连通性时，顺带节流刷新 UDP 运行时状态，
# 使打开或刷新页面都能看到最新采样，而不只依赖 5 分钟 cron。
if [ -f /koolshare/ss/cru/udp.sh ]; then
	sh /koolshare/ss/cru/udp.sh --min-interval 15 </dev/null >/dev/null 2>&1 &
fi

ret=`/koolshare/bin/httping www.baidu.com -s -Z -c1 -f -t 3 2>/dev/null|sed -n '2p'|sed 's/seq=0//g'|sed 's/([0-9]\+\sbytes),\s//g'`
S1=`echo "$ret"|grep -Eo "200 OK"`
if [ -n "$S1" ]; then
	S2=`echo $ret|sed 's/time=//g'|awk '{printf "%.0f ms\n",$(NF -3)}'`
	log="国内链接 【${LOGTIME}】 <span class='ss-chip ss-chip-ok'>✓&nbsp;&nbsp;${S2}</span>"
else
	log="国内链接 【${LOGTIME}】 <span class='ss-chip ss-chip-crit'> X</span>"
fi
nvram set ss_china_state="$log"
