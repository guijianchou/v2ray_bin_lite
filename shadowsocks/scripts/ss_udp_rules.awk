# Select the actual IPv4 UDP path, including ACL order and direct RETURNs.
# Unused mode chains are intentionally excluded; one healthy unused chain must
# never hide a missing active chain, nor make an all-direct ACL fail readiness.
function may_lan_udp(row, a,n,i,neg,proto,iface) {
    n=split(row,a," "); neg=0
    for(i=3;i<=n;i++) {
        if(a[i]=="!") {neg=1; continue}
        if(a[i]=="-p") {
            proto=a[++i]
            if((!neg && proto!="udp" && proto!="all" && proto!="17") || (neg && (proto=="udp" || proto=="17"))) return 0
        } else if(a[i]=="-i") {
            iface=a[++i]
            if((!neg && iface !~ /^br/ && iface!="+") || (neg && iface=="br+")) return 0
        } else if((a[i]=="--dport" || a[i]=="--dports") && i<n) {
            if(!neg && a[++i]=="53") {
                # UDP DNS always returns before transparent proxying, on every tier.
                return 0
            }
        }
        neg=0
    }
    return 1
}
function terminal(row, depth, a,n,i,target,how,j) {
    if(depth>16) return 1
    n=split(row,a," "); target=""; how=""
    for(i=3;i<n;i++) if(a[i]=="-j" || a[i]=="-g") {how=a[i]; target=a[i+1]; break}
    if(target=="") return 0
    if(target ~ /^(LOG|NFLOG|MARK|CONNMARK|DSCP|TOS|TTL|HL|TCPMSS|CHECKSUM)$/) return 0
    if(target=="RETURN") return depth==0
    if(target ~ /^(ACCEPT|DROP|REJECT|TPROXY|QUEUE|NFQUEUE)$/ || how=="-g") return 1
    # A jump to a chain containing only RETURN/log/mark rules is harmless here.
    # Unknown targets and conditional terminal rules cannot prove reachability.
    if(!(target in declared)) return 1
    for(j=1;j<=NR;j++) if(chains[j]==target && may_lan_udp(rows[j]) && terminal(rows[j],depth+1)) return 1
    return 0
}
$1=="-N" {declared[$2]=1}
$1=="-A" {
    chain=$2
    declared[chain]=1
    if(chain=="PREROUTING" && $NF=="SHADOWSOCKS") {keep[NR]=1; hooks++; last_hook=NR}
    if(chain=="SHADOWSOCKS") {
        keep[NR]=1; main++
        for(i=3;i<NF;i++) if(($i=="-j" || $i=="-g") && $(i+1) ~ /^SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM)$/) active[$(i+1)]=1
    }
    rows[NR]=$0; chains[NR]=chain
    if(chain ~ /^SHADOWSOCKS_(GFW|CHN|GAM|GLO|HOM)$/) {
        udp=port=mark=target=0
        for(i=3;i<NF;i++) {
            if($i=="-p" && $(i+1)=="udp") udp=1
            if($i=="-j" && $(i+1)=="TPROXY") target=1
            if($i=="--on-port" && $(i+1)=="3333") port=1
            if($i=="--tproxy-mark" && $(i+1) ~ /^(0x0*7|7)(\/0xffffffff)?$/) mark=1
        }
        if(target) {found[chain]++; if(!udp || !port || !mark) bad[chain]=1}
    }
}
END {
    if(!hooks || !main) exit 1
    for(i=1;i<last_hook;i++) if(chains[i]=="PREROUTING" && !keep[i] && may_lan_udp(rows[i]) && terminal(rows[i],0)) exit 2
    for(chain in active) if(!found[chain] || bad[chain]) exit 1
    for(i=1;i<=NR;i++) if(keep[i] || active[chains[i]]) print rows[i]
}
