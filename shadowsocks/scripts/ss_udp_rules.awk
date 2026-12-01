# Select the actual IPv4 UDP path, including ACL order and direct RETURNs.
# Unused mode chains are intentionally excluded; one healthy unused chain must
# never hide a missing active chain, nor make an all-direct ACL fail readiness.
$1=="-A" {
    chain=$2
    if(chain=="PREROUTING" && $NF=="SHADOWSOCKS") {keep[NR]=1; hooks++}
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
    for(chain in active) if(!found[chain] || bad[chain]) exit 1
    for(i=1;i<=NR;i++) if(keep[i] || active[chains[i]]) print rows[i]
}
