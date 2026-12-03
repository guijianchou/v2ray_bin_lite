# 03 · DNS、国内外分流、防火墙与 TCP/UDP 同步

本文对应源码版本 **5.4.1**，基线提交 `044ef42`。它描述插件怎样取得节点地址、组织 DNS、形成 IPv4 集合、接管 TCP/UDP，以及怎样判断本机 UDP 接管是否完整。

本文中的“国内”“国外”是当前 IPv4 规则文件与 DNS 策略的技术分类，不能理解为实时地理位置、运营商所在地或远端服务器身份认证。主链路没有调用在线 IP 地理查询服务来决定每个数据包是否代理。

相关章节：

- [架构总览](../architecture-5.4.1.md)
- [01 · UI、控制与生命周期](01-ui-control-lifecycle.md)
- [02 · 协议与核心](02-protocols-and-cores.md)
- [04 · 运维、规则与验证](04-operations-and-verification.md)
- [05 · Xray 源码能力复核](05-source-xray-capability-review.md)
- [06 · Xray 二进制证据](06-xray-binary-evidence.md)

## 1. 先区分四个独立问题

分析“国内外 IP 判断”和“同步 UDP 与 TCP”时，应分别回答下面四个问题。

|问题|当前主要负责层|主要输入|结果|
|---|---|---|---|
|节点域名怎样找到可连接的 IPv4|启动脚本的 bootstrap DNS|原始节点域名、节点解析 DNS 选项|节点白名单 IPv4、运行期解析配置|
|业务域名交给哪个 DNS|dnsmasq、辅助 DNS 程序|主模式、ACL 模式、域名名单、DNS 选项|DNS 回答及部分动态 ipset 成员|
|目标 IPv4 直连还是代理|iptables 与 ipset|源设备、端口、白黑名单、chnroute/gfwlist|TCP REDIRECT 或 UDP TPROXY / RETURN|
|被接管 UDP 能不能通过协议送出去|代理核心及远端服务器|节点协议、flow、传输、核心能力|实际封装、拒绝或失败|

因此，DNS 查询成功不等于 UDP 代理成功；TPROXY 计数增长也不等于远端已经收到数据。

当前自动生成的 Xray 配置没有另外建立一套 GeoIP 路由来重复决定国内外。主要地域选择在内核防火墙层完成。

“同步 UDP 与 TCP”也不是把 UDP 改成 TCP，或保证两个协议有完全相同的路径。它表示为部分或全部 LAN UDP 建立透明接管，再让这些 UDP 使用与 TCP 相近的源设备 ACL、黑白名单及模式规则。

## 2. 启动时的真实先后顺序

主入口是 [ssconfig.sh 的 apply_ss](../../shadowsocks/ss/ssconfig.sh#L3321)。控制脚本先处理旧进程和旧规则，再建立新一代运行状态。

核心顺序如下：

1. 停旧核心、准备配置、检查退役节点类型。
2. 恢复旧 DNS 变更，清理旧 NAT；允许保留可复用的 `chnroute`。
3. 解析节点域名，取得 bootstrap IPv4。
4. 创建或复用 ipset。
5. 生成 dnsmasq 配置、名单文件和本次 DNS 计划。
6. 生成并启动本次协议对应的代理核心。
7. 启动外部 DNS 辅助程序，等待所需监听就绪。
8. 按 fastlookup 选项挂载 dnsmasq 二进制。
9. 重启 dnsmasq，使本次 DNS 文件生效。
10. 预热用户白黑域名，再安装 TCP、UDP、ACL、防泄漏和 DNS 劫持规则。
11. 发布运行配置修订号与 generation。
12. 异步检查出口 IP，并验证本机 DNS 查询路径。

对应源码位置：节点解析 [3391](../../shadowsocks/ss/ssconfig.sh#L3391)、ipset/DNS [3394](../../shadowsocks/ss/ssconfig.sh#L3394)、辅助 DNS [3418](../../shadowsocks/ss/ssconfig.sh#L3418)、dnsmasq 与 NAT [3421](../../shadowsocks/ss/ssconfig.sh#L3421)、异步结果 [3438](../../shadowsocks/ss/ssconfig.sh#L3438)。

这个顺序有两个实际作用：节点地址先加入直连白名单，降低代理回环风险；dnsmasq 先恢复查询能力，域名白黑名单才有机会在正式拦截前预热。

`load_nat()` 会等待系统 NAT 初始化；它不是绕过路由器原有防火墙立即插入规则。DNS 劫持失败会记录其自身失败状态，不等价于整个 TCP/UDP 代理都失败，见 [load_nat](../../shadowsocks/ss/ssconfig.sh#L3121)。

## 3. 配置、模式、端口和运行文件

### 3.1 与本章直接相关的配置

|配置或变量|意义|容易误解的地方|
|---|---|---|
|`ss_basic_mode`|主分流模式|主模式会影响 DNS 默认策略及防泄漏保护范围|
|`ss_basic_type`|节点/核心类别|协议能否透明代理 UDP 先受此项限制|
|`ss_basic_udp_sync`|UDP 同步档位|它决定候选范围，不绕过模式、ACL、白名单及核心限制|
|`ss_basic_udp_sync_game_port`|档位 3 的游戏目标端口|需要通过 multiport 语法和槽位检查|
|`SS_UDP_REQ`|保留启动时请求的 UDP 档位|用于区分用户请求和实际降级状态|
|`SS_UDP_DEGRADE`|记录降级原因|“UDP 关闭”可能来自能力降级，而非用户主动关闭|
|`ss_dns_china` / `ss_dns_china_user`|国内 DNS 选择 / 自定义地址|国内选项 13 是 SmartDNS 本机端口|
|`ss_foreign_dns`|国外 DNS 实现|序号是实现选择，不代表相同的网络路径|
|`ss_direct_user`|回国模式使用的外部直连 DNS|默认 `8.8.8.8#53`|
|`ss_acl_mode_*` / `ss_acl_ip_*` / `ss_acl_port_*`|设备 ACL|端口限制同时影响 TCP 和参与接管的 UDP|
|`ss_acl_default_mode` / `ss_acl_default_port`|剩余设备策略|不是简单复用全局主模式的固定规则|

初始化、旧值归一和协议能力判断见 [initialize_runtime](../../shadowsocks/ss/ssconfig.sh#L31)。

### 3.2 模式编号

|编号|模式|防火墙动作链|地域核心条件|
|---|---|---|---|
|0|不代理|`RETURN`|直接返回|
|1|GFWList|`SHADOWSOCKS_GFW`|黑名单或 gfwlist 命中才代理|
|2|大陆白名单|`SHADOWSOCKS_CHN`|黑名单或不在 chnroute 才代理|
|3|游戏模式|`SHADOWSOCKS_GAM`|地域条件同 CHN，原生 SS 游戏模式另有 UDP 行为|
|5|全局|`SHADOWSOCKS_GLO`|白名单外均代理|
|6|回国|`SHADOWSOCKS_HOM`|黑名单或在 chnroute 才代理|

旧模式 `4` 归一到 `3`。非 SS 节点的游戏模式会降到模式 `2`，包括 Xray；设备 ACL 的游戏模式也做相应处理。Xray 的 UDP 接管应通过 UDP 同步档位理解，不能套用原生 SS 游戏模式的全部行为。

模式到动作链的转换见 [get_action_chain](../../shadowsocks/ss/ssconfig.sh#L2456)，ACL 分派见 [lan_acess_control](../../shadowsocks/ss/ssconfig.sh#L2527)。

### 3.3 常用端口

|端口|用途|网络侧|
|---|---|---|
|`53`|dnsmasq LAN DNS / 系统 DNS 服务|TCP/UDP，DNS 劫持规则只覆盖 UDP|
|`3333`|透明代理入口|TCP REDIRECT、UDP TPROXY；Xray 分成两个 inbound|
|`23456`|本机 SOCKS 入口|dns2socks 等的代理出口|
|`7913`|国外 DNS 聚合入口|具体监听程序取决于国外 DNS 选项|
|`1055`|chinadns1 / ChinaDNS-NG 的受信 DNS 中间入口|dns2socks 本机入口|
|`5335`|国内 SmartDNS 入口|TCP/UDP，由 SmartDNS 模板启用|

`7913` 是插件约定的 DNS 转发端口，不应仅凭端口存在就判定使用了哪个 DNS 引擎。

### 3.4 重要运行文件

|路径|内容 / 用途|
|---|---|
|`/jffs/configs/dnsmasq.d/ss_server.conf`|节点域名的指定解析服务器|
|`/tmp/ss_host.conf`|脚本生成的节点域名到解析 IP 的 address 记录|
|`/tmp/ss_dnsmasq.plan`|本次生成时冻结的 DNS 策略输入|
|`/tmp/custom.conf`|用户 dnsmasq 自定义片段|
|`/tmp/wblist.conf`|用户及内置白黑域名的 DNS/ipset 指令|
|`/tmp/sscdn.conf`|由 CDN 域名列表生成的国内 DNS 指令|
|`/tmp/sscdn.cache`|CDN 文件内容与解析器组合缓存|
|`/tmp/ss_chnroute.md5`|当前 chnroute 导入内容的校验记录|
|`/tmp/ss_udp_core.owner`|透明 UDP 核心 PID 与进程启动时间|
|`/tmp/ss_udp_rules.expected`|本次成功安装的 UDP 防火墙规则基线|
|`/tmp/ss-cdns.json`|cdns 本次运行配置|
|`/tmp/gfwlist.txt`|ChinaDNS-NG 使用的提取后 GFW 域名|

`/tmp/ss_host.conf` 在当前源码中存在生成与清理路径，但没有查到与其他 dnsmasq 片段相同的挂载/链接消费路径。因此不能把它描述为“已经保证 dnsmasq 使用的静态 hosts 文件”。

## 4. 节点域名 bootstrap：先解决代理自身的地址

### 4.1 普通节点和自定义 JSON 的入口不同

普通节点入口是 [resolv_server_ip](../../shadowsocks/ss/ssconfig.sh#L533)。节点地址已经是有效 IPv4 时可直接使用；域名则进入有时限的 bootstrap 查询。

类型 `3` 的自定义 JSON 不走普通预解析路径，而由 [resolve_node_ip4json](../../shadowsocks/ss/ssconfig.sh#L1097) 检查首个 outbound，提取已支持协议结构里的服务器地址。

它认识 vmess、vless、socks、trojan、shadowsocks 等对应的 `vnext` 或 `servers` 字段。无法识别的 outbound 会提示手动处理节点白名单，不表示可以可靠覆盖任意复杂多出口 JSON。

解析成功后，脚本保存 `ss_basic_server_ip`，并为节点 IP 直连豁免提供输入。对于域名节点还生成专用 dnsmasq 解析片段。

需要区分“防火墙用于白名单的已解析 IP”和“最终 Xray outbound 里保留的原始主机名”。手工 Xray 配置生成保留原始主机名；bootstrap 不是把所有后续 DNS、地址漂移和多 IP 情况彻底消除。

### 4.2 bootstrap 的回退和时限

实现位于 [ss_dns_bootstrap_ipv4](../../shadowsocks/scripts/ss_dns.sh#L106)：

1. 输入已经是有效 IPv4，直接返回。
2. 域名规范化并检查语法。
3. 主解析器无效时改用 `114.114.114.114`。
4. 主解析器查询最多约 2 秒。
5. 主解析器不是 `223.5.5.5` 时，再用该地址查询，最多约 2 秒。
6. 仍失败则调用有时限的系统 `resolveip -4 -t 2` 回退。
7. 选择首个有效 IPv4。

查询输出解析只读取 `nslookup` 回答区域 `Name:` 之后的 IPv4，避免误把 DNS 服务器地址、CNAME 或 AAAA 当成节点地址，见 [ss_dns_answer_ipv4](../../shadowsocks/scripts/ss_dns.sh#L39)。

IPv4 校验拒绝无效八位组、带前导零的形式、首段 `0` 或 `224` 及以上等输入，见 [ss_dns_valid_ipv4](../../shadowsocks/scripts/ss_dns.sh#L96)。这仍不是对全部特殊用途公网地址的完整分类库。

查询超时管理记录子进程 PID 与启动时间，避免超时回收时误杀同 PID 的新进程；总预算使用 `/proc/uptime` 单调时间，减少系统时间跳变的影响，见 [ss_dns_deadline](../../shadowsocks/scripts/ss_dns.sh#L53)。

### 4.3 节点 DNS 序号不等于国内 DNS 序号

节点解析器选择函数 [get_server_resolver](../../shadowsocks/ss/ssconfig.sh#L271) 与国内 DNS 的大部分公共地址映射相似，但不是同一张配置表。

特别是：节点解析器内部序号 `13` 是 `8.8.8.8`；国内 DNS 序号 `13` 是本机 SmartDNS `5335`。UI 的节点解析器目前只提供 `1–12`，不能跨字段用序号推断含义。

bootstrap 的最终结果也不能代表远端 Reality 验证通过。它只回答“当前用哪个 IPv4 尝试建立到节点的连接”。

## 5. 国内 DNS：13 个选项的真实映射

主生成逻辑见 [create_dnsmasq_conf](../../shadowsocks/ss/ssconfig.sh#L753)，dnsmasq 重启后的处理见 [dnsmasq.postconf](../../shadowsocks/ss/rules/dnsmasq.postconf#L37)。

|`ss_dns_china`|目标|说明|
|---|---|---|
|1|ISP DNS|从 WAN 配置读取并检查；不合格回退至 114 系列|
|2|`223.5.5.5`|固定公共 DNS|
|3|`223.6.6.6`|固定公共 DNS|
|4|`114.114.114.114`|固定公共 DNS|
|5|`114.114.115.115`|固定公共 DNS|
|6|`1.2.4.8`|固定公共 DNS|
|7|`210.2.4.8`|固定公共 DNS|
|8|`117.50.11.11`|固定公共 DNS|
|9|`117.50.22.22`|固定公共 DNS|
|10|`180.76.76.76`|固定公共 DNS|
|11|`119.29.29.29`|固定公共 DNS|
|12|`ss_dns_china_user`|为空时回退 `114.114.114.114`|
|13|`127.0.0.1:5335`|SmartDNS 国内组|

ISP DNS 不只是读出就使用。脚本会检查其有效性和是否落入大陆路由集合；不符合要求、非大陆或相应私网情形走公共 DNS 回退。

主脚本使用 `ipset test chnroute` 检查归属；postconf 使用 `awk` 读取 chnroute 文件做对应判断。两处实现承担相同业务意图，却是两份代码，未来修改需要保持同步。

postconf 还处理第二个 ISP DNS，必要时回退 `114.114.115.115`。回国模式使用 114 这一对 DNS。

postconf 对未识别的 CDN DNS 还有 `223.5.5.5` 回退，主脚本的映射分支没有完全相同的总兜底。不能假设任意损坏配置在两处都会生成一模一样的地址。

## 6. 国外 DNS：10 个选项并非同一种代理路径

### 6.1 先做兼容性归一，再启动程序

[ss_dns_normalize_mode](../../shadowsocks/ss/ssconfig.sh#L661) 会改写不兼容的选择，并将变更写回 DBus。

|条件|实际处理|
|---|---|
|主模式为回国 `6`|国外 DNS 强制使用 `8` 直连方案|
|选择 `4`，但不是原生 SS 或启用了 simple-obfs|改为 `3` dns2socks|
|选择 `7`，但不是类型 `3` 或使用 SS2022 分支|改为 `3` dns2socks|
|选择 `5`，同时国内 DNS 为 `13` SmartDNS|改为 `3`，避免 chinadns1 的国内端口兼容问题|
|选择 `1/2/3/6/9/10`|接受对应选择|
|非回国模式下选择 `8`，或其他无效值|改为 `3` dns2socks|

UI 的已保存请求、启动后的有效 DBus 值、运行中的实际进程可能处于不同观察时刻。排障应同时看规范化日志、有效配置、监听及进程身份。

### 6.2 各实现的进程、上游和限制

|编号|名称|实际运行路径|主要限制 / 特性|
|---|---|---|---|
|1|cdns|从模板生成 `/tmp/ss-cdns.json`，监听 UDP 7913|模板列出 `203.80.96.10`、`208.67.222.222`、`8.8.8.8`、`9.9.9.9`，超时 2 秒|
|2|chinadns2|实际执行 `chinadns`，监听 UDP 7913|用 chnroute 文件及配置的上游；不是名称相同即可推断其内部实现|
|3|dns2socks|本机 SOCKS 23456 → DNS 上游，监听 `127.0.0.1:7913`|默认上游 `8.8.8.8:53`，明确经过 SOCKS|
|4|ss-tunnel|使用 SS 配置启动 UDP tunnel，监听 7913|仅归一后仍兼容的原生 SS 使用；默认上游 `8.8.8.8:53`|
|5|chinadns1|dns2socks 监听 1055，再与国内 DNS 交给 chinadns1|使用 chnroute 文件；SmartDNS 国内 5335 组合被归一掉|
|6|https_dns_proxy|HTTPS DNS helper 监听 7913|使用模板中的 Cloudflare 旧式 HTTPS JSON URL；命令没有显式 SOCKS 参数|
|7|v2ray_dns|Xray 自己监听 UDP 7913，以 dokodemo 转发到 `8.8.8.8:53`|不是 Xray 内置 app/dns 解析引擎|
|8|direct|不启动本机 7913 helper|回国模式专用，域名指令使用 `ss_direct_user`|
|9|SmartDNS|按模板启动 SmartDNS 国外组 7913|模板原生使用 UDP/TCP/TLS/HTTPS 上游；没有配置统一 SOCKS 代理|
|10|ChinaDNS-NG|dns2socks 1055 + ChinaDNS-NG 7913|国内服务器、受信服务器、GFW/CDN 域名表共同参与，内部判定需结合二进制实现|

启动总入口为 [start_dns](../../shadowsocks/ss/ssconfig.sh#L693)。

### 6.3 不能把“启动 SOCKS”理解为“所有 DNS 已经过 SOCKS”

[start_sslocal](../../shadowsocks/ss/ssconfig.sh#L635) 为需要 SOCKS 的路径准备本机 `23456`。

原生 SS/SSR 等可能启动独立 local helper；Xray、Trojan 等由主核心提供 SOCKS 入口。`SS_DNS_SOCKS_READY` 用于避免同次启动重复执行准备工作。

dns2socks 的命令明确指定 SOCKS 地址，因此其代理关系清楚。SmartDNS 选项也会先准备 SOCKS，但模板没有 `proxy-server` / `use-proxy` 一类配置把全部原生上游接到该 SOCKS。

因此，SmartDNS、https_dns_proxy、chinadns 等辅助程序发出的实际网络流量，还要看它们自身的上游协议，以及路由器本机 OUTPUT 的实际规则。不能只依据 UI 标签“国外 DNS”或 SOCKS 进程存在就证明全部查询都经过节点。

chinadns2 路径使用客户端公网地址和节点地址相关 ECS 参数；节点在大陆时会替换相关服务器参数为 `8.8.8.8`。https_dns_proxy 路径也构造节点 IP `/16` 的 ECS 信息，大陆节点采用相应替换。

这些 ECS 逻辑影响 DNS 上游如何返回地址，不等价于防火墙的国内外 IP 判定，也不是远端连接质量保证。

### 6.4 选项 7 的精确定义

当前打包 Xray 的能力证据显示，`app/dns` 与 DNS outbound 并未提供通常理解的内置解析引擎能力，详见 [二进制证据](06-xray-binary-evidence.md)。

选项 `7` 仍能成立，是因为插件创建一个 UDP `7913` 的 `dokodemo-door` 入站，把收到的 DNS 数据报按普通 UDP 代理转发到 `8.8.8.8:53`。

该路径是“承载 DNS 的 UDP 转发”。不要把它写成 Xray 按 `dns.servers` 做本机解析、缓存、域名分流或 GeoIP 判断。

普通 Vision 的特殊限制是目标 UDP/443；这个 DNS 转发的远端目标是 UDP/53。因此，两者应按目标端口分别讨论，不能由普通 Vision 拒绝 443 推导出所有代理 UDP DNS 都不可用。

### 6.5 helper 启动成功怎样判定

[ss_dns_launch](../../shadowsocks/ss/ssconfig.sh#L680) 以可追踪方式启动前台进程，保存 `$!`，并检查所需监听是否属于该进程。

失败回收以进程身份为边界，避免仅按名称或不可靠 PID 杀掉后来复用 PID 的进程。

这能证明本机辅助程序完成监听准备，但不能单独证明上游 DNS 可达。后续还有独立的运行期 DNS 查询检查。

## 7. SmartDNS 的模板能力和实际边界

SmartDNS 启动逻辑会去掉模板中的注释及空行，再根据国内选项是否为 `13`、国外选项是否为 `9`，删掉不需要的组配置。

一个 SmartDNS 进程可以承担国内、国外两组；启动检查会覆盖本次实际要求的 TCP/UDP 监听。见 [start_dns 的 SmartDNS 分支](../../shadowsocks/ss/ssconfig.sh#L738)。

模板位于 [smartdns_template.conf](../../shadowsocks/ss/rules/smartdns_template.conf)。当前主要设置包括：

|设置|当前值 / 含义|
|---|---|
|过期缓存服务|`serve-expired yes`|
|预取|`prefetch-domain yes`|
|缓存大小配置|`cache-size 512000`|
|AAAA 行为|`force-AAAA-SOA yes`|
|TTL 下限 / 上限|300 / 3600 秒|
|国外组监听|7913，TCP 与 UDP|
|国内组监听|`[::]:5335`，TCP 与 UDP|
|上游类型|UDP、TCP、TLS、HTTPS|

这些是模板配置值，不是已测出的实际内存占用、命中率或延迟。特别是大缓存和预取，在 ARMv7 路由器上的收益与开销应通过运行数据衡量。

强制 AAAA 返回 SOA 只影响经过该 SmartDNS 路径的查询。它不等于全网设备都无法使用 IPv6，也不能替代 IPv6 FORWARD 防护。

## 8. dnsmasq 怎样选择国内 / 国外默认 DNS

### 8.1 冻结 DNS 计划

主脚本在生成阶段写出 `/tmp/ss_dnsmasq.plan`，包含本次主模式、国内 DNS、自定义地址、回国直连 DNS，以及 GFW/CHN/全局 ACL 聚合标记。

[dnsmasq.postconf](../../shadowsocks/ss/rules/dnsmasq.postconf#L9) 只读取允许的计划字段。计划不存在时才回退读取实时 DBus。

这样可以减少“生成一半时 UI 又改了 DBus，postconf 读到另一组配置”的混用，但它不意味着所有并发状态写入都已经使用同一把生命周期锁。

### 8.2 默认解析器的模式选择

postconf 的主选择条件见 [153 行](../../shadowsocks/ss/rules/dnsmasq.postconf#L153)：

|主模式与 ACL 聚合|dnsmasq 默认策略|
|---|---|
|主模式 1，且没有 CHN / 全局 ACL 需求|国内 DNS 优先|
|主模式 6 回国|国内 DNS 优先|
|其他情况|国外 DNS 优先，通常为 `127.0.0.1#7913`|

“纯 GFWList 国内优先”能成立，是因为需要代理的域名由更具体的 gfwlist 指令覆盖默认上游。

主模式大陆白名单通常走国外默认解析，再用 CDN、白名单等域名规则把指定域名交回国内 DNS。

postconf 会先删除旧的 `no-resolv`、`servers-file`、`resolv-file`、`strict-order` 等相关行，避免旧模式残留，见 [108 行](../../shadowsocks/ss/rules/dnsmasq.postconf#L108)。

国内计划将原有特定缓存设置调整到 `9999`，写入 `no-resolv` 和本地反向解析规则。ISP DNS 选项会使用两个上游并设置 `all-servers`；其他国内选项使用对应单一地址/端口。

### 8.3 域名文件如何覆盖默认策略

|来源|普通非回国模式|回国模式|ipset 副作用|
|---|---|---|---|
|用户白域名|国内 DNS|`ss_direct_user`|回答 IPv4 加入 `white_list`|
|用户黑域名|国外 DNS 7913|国内 DNS|回答 IPv4 加入 `black_list`|
|内置 router 域名|国外 DNS 7913|不按普通模式生成|回答 IPv4 加入 `router`|
|apple / microsoft / dns.msftncsi.com|国内 DNS|普通分支不适用|加入 `white_list`|
|CDN 域名表|按组合生成国内 DNS 指令|不加载 CDN 方案|没有把这些域名直接加入 chnroute|
|GFWList 域名|国外 DNS 7913|转换为回国直连 DNS|按规则文件设置 gfwlist 成员|
|用户 dnsmasq 自定义片段|直接写入本次配置|同样可影响最终行为|取决于自定义内容|

内置 router 域名包括 `google.com.tw`、`dns.google.com`、`github.com`、`github.io`、`raw.githubusercontent.com`、`adblockplus.org`、`entware.net`、`apnic.net` 等，见 [812 行](../../shadowsocks/ss/ssconfig.sh#L812)。

用户域名输入经过去注释、去空白、去尾点、小写化、去重和 DNS 语法/长度检查，见 [ss_dns_normalize_domains](../../shadowsocks/scripts/ss_dns.sh#L27)。

域名白名单 / 黑名单的 `ipset=` 指令需要 DNS 回答经过对应 dnsmasq 路径才能填充集合。客户端直接使用 DoH、DoT、其他解析器、hosts 或缓存答案时，不保证及时得到相同集合成员。

### 8.4 GFWList 和 CDN 文件的加载条件

GFW 主模式总是建立对应 gfwlist 配置链接。主模式 `2/3` 只有存在 GFW ACL 时才加载；回国模式会把国外上游改为 `ss_direct_user`。当前对应分支没有为主模式 `5` 列出同样的 GFW 链接路径，见 [961 行](../../shadowsocks/ss/ssconfig.sh#L961)。

CDN 文件生成条件见 [916 行](../../shadowsocks/ss/ssconfig.sh#L916)：

- 回国模式不使用 CDN 文件。
- 纯 GFW、没有 CHN / 全局需求时，默认已是国内 DNS，不需要额外 CDN 表。
- 其他以国外 DNS 为默认的组合才考虑 CDN 表。
- chinadns2、符合条件的 chinadns1、ChinaDNS-NG 有自己的国内外处理组合，跳过相应外层 CDN 生成。

这里的 CDN 表只是域名到解析器的选择表。**它不会把解析得到的 IP 自动声明成“国内 IP”，也不会直接强制 TCP/UDP 直连。** 最终数据流仍看 ipset、ACL 和模式链。

## 9. DNS 缓存、预热和 fastlookup

### 9.1 CDN 生成缓存

[ss_dns_cdn_cache](../../shadowsocks/scripts/ss_dns.sh#L4) 的缓存键包含 CDN 源内容 MD5 与 `resolver#port`。

命中缓存时避免重新转换完整列表；不命中则排序去重，生成 `server=/.domain/endpoint` 行，再原子替换结果。

这优化的是配置生成开销，不是 DNS 上游响应缓存，也不是 chnroute 的 IP 分类缓存。

### 9.2 用户域名白黑名单预热

[ss_dns_warm_lists](../../shadowsocks/scripts/ss_dns.sh#L164) 在 dnsmasq 重启后、NAT 接管前运行。

它只针对用户白黑域名，不预热完整 GFWList 或 CDN 域名库。域名先规范化并去重，再通过本机 `127.0.0.1` 查询，使用本次已经生效的真实 DNS 策略。

|预算|当前行为|
|---|---|
|总时限|默认 8 秒，接受 1–10 秒范围|
|并发数|默认 3，接受 1–4 范围|
|单批等待|最多约 3 秒，且不超剩余总预算|
|时钟|`/proc/uptime` 单调时间|
|写 ipset|子进程只写临时回答，父进程汇总后执行|
|写入前校验|检查本次 apply 进程 PID 和启动时间|

这一设计减少旧一轮预热在新一轮启动后继续修改集合的风险。预算内没有回答的域名仍可在以后正常 dnsmasq 查询时填充集合；预热失败本身不是关闭整个代理的理由。

预热完成也不能保证所有 CDN 动态 IP、多地址轮换和客户端缓存都与白黑名单完全同步。

### 9.3 fastlookup 是替换 dnsmasq 二进制

[mount_dnsmasq](../../shadowsocks/ss/ssconfig.sh#L3193) 会先用待挂载二进制执行配置测试，测试失败保留原 dnsmasq；成功才把 `/koolshare/bin/dnsmasq` bind mount 到 `/usr/sbin/dnsmasq`。

|设置|启动时|停止时|
|---|---|---|
|0|保留系统版本|恢复系统版本|
|1|替换|恢复系统版本|
|2|只有 `cdn.conf` 链接存在时替换|恢复系统版本|
|3|替换|保留替换；必要时维持挂载|

bind mount 只改变路径对应文件，不会自动替换已经运行的进程。因此挂载发生在 dnsmasq 重启之前，见 [mount_dnsmasq_now](../../shadowsocks/ss/ssconfig.sh#L3214)。

卸载逻辑会处理有限层数的叠加挂载，并有后备卸载处理，见 [umount_dnsmasq](../../shadowsocks/ss/ssconfig.sh#L3203)。

运行状态区分实际 `on`、请求替换但未成功的 `want_but_off`、以及 `off`。UI 的请求值不能替代实际挂载结果。

## 10. DNS 劫持：按桥逐项安装与校验

DNS 劫持在启动初始化时将旧值规范为 `0/1`；旧 `2` 或无效值按当前策略转为 `1` 并持久化。

当前含义是关闭或启用按桥的 UDP/53 接管，不再保留旧式“所有 DNS”的第三种独立模式。

### 10.1 构建新规则

[dns_hijack_control](../../shadowsocks/ss/ssconfig.sh#L2911) 枚举 `br[0-9]+` 网络桥，检查每个桥的 IPv4，并构建独立 `SHADOWSOCKS_DNS_N` 链。

每个新链只包含对应桥 IP 的 UDP DNS DNAT 目标。先把尚未挂到入口的新链建好，再逐项挂接，最后读取实际 `iptables -t nat -S` 结果校验。

校验要求每个桥恰有一个 UDP/53 hook，相应子链恰有一个正确 DNAT；不能仅凭命令退出码为零就认定完整安装，见 [dns_hijack_verify](../../shadowsocks/ss/ssconfig.sh#L2927)。

### 10.2 清理与回滚边界

[clear_dns_hijack](../../shadowsocks/ss/ssconfig.sh#L2895) 识别本插件拥有的编号 hook，倒序删除，避免序号移动删错规则。

如果入口摘除失败，不会继续把仍被引用的链清空。对旧规则的清理也不通过猜测删除无法确认归属的外部无标记规则。

[chromecast](../../shadowsocks/ss/ssconfig.sh#L2983) 负责清理、应用、失败回滚和状态写入。即使回滚本身失败，也会记录失败状态；TCP/UDP 代理规则并不会因为 DNS 劫持独立失败就自动被描述为成功或全部失效。

### 10.3 覆盖范围

当前拦截的是 **UDP/53**，不是 TCP/53、DoH、DoT 或所有加密 DNS。

因此，下列现象都不能单凭 DNS 劫持已启用排除：客户端 TCP DNS 绕过、应用内置 DoH、缓存 IP 继续连接、IPv6 DNS 走其他路径。

## 11. IPv4 集合：国内外判断的主要数据来源

### 11.1 五个集合的职责

[create_ipset](../../shadowsocks/ss/ssconfig.sh#L2385) 创建以下 IPv4 集合：

|集合|主要输入|生命周期|
|---|---|---|
|`chnroute`|`/koolshare/ss/rules/chnroute.txt` 的 IPv4 CIDR|校验内容后可跨重启复用|
|`white_list`|内置保留/私网、国内 DNS、节点、WAN 网段、用户 IP、白域名回答|每轮 apply 重建|
|`black_list`|内置特定网段、用户 IP、黑域名回答|每轮 apply 重建|
|`gfwlist`|dnsmasq 处理 GFW 域名后的回答|每轮 apply 清空，随后动态填充|
|`router`|内置路由器域名回答|每轮 apply 清空，供本机 OUTPUT 使用|

chnroute 是 CIDR 集合匹配，不需要对每个包扫描文本文件。更新规则文件和成功重新导入集合，才会改变运行中这层分类依据。

### 11.2 chnroute 复用条件

只有“源文件 MD5 与记录相同”且“当前实际集合非空”同时成立时才复用。

文件非空是前提；需要重载时先清空集合，再批量 `ipset restore`，成功后原子更新 MD5 记录。仅有旧 MD5 文件、不存在实际集合或集合为空，不应当被当成有效缓存。

当前打包文件的审计快照是：`3908` 个 CIDR，版本 `2026-06-03`，MD5 `7ec6d609f4d70eb10ed136161c9690d7`。GFW/CDN 规则快照为 `2026-06-02`。这些是仓库内本次观察值，用户设备执行规则更新后可能不同。

独立 SOCKS 相关的 `chn.acl` 是另一份数据，当前快照为 `3802` 个 CIDR；不能用它的内容代替透明代理 chnroute。更新来源与一致性问题见 [运维章节](04-operations-and-verification.md)。

### 11.3 白名单和黑名单优先级

[add_white_black_ip](../../shadowsocks/ss/ssconfig.sh#L2407) 添加内置范围、用户范围、节点及 WAN 信息，再进行用户域名预热。

非回国模式的内置黑名单包括 `149.154.0.0/16`、`91.108.4.0/22`、`91.108.56.0/24`、`109.239.140.0/24`、`67.198.55.0/24`。

白名单包括保留/私网范围、指定国内 DNS、ISP DNS、节点地址及 WAN 子网等。用户 IP 列表由 base64 解码，过滤带 `#` 的行并限制字符；批量恢复失败时会补回必须的内置项，跳过不合格用户项。

TCP/UDP 主链首先处理白名单；模式链随后才处理黑名单和地域条件。因此同一目标同时命中白名单和黑名单时，不能把黑名单理解为压过前置白名单。

节点 IP 白名单是避免把代理到节点本身的外层连接再次送入透明入口的重要条件。节点域名后来解析到不同 IP、复杂 JSON 多出口地址、额外远端入口等，需要单独检查是否覆盖。

## 12. TCP：NAT REDIRECT 与设备 ACL

### 12.1 LAN TCP 的顺序

[apply_nat_rules](../../shadowsocks/ss/ssconfig.sh#L2674) 构建 NAT 主链、各模式链和路由器扩展链。

主链的主要优先级为：

1. 配置的 SSH 绕过端口。
2. `white_list` 直连。
3. 按序号排序的设备 ACL，包含源 IP 与目标端口。
4. 剩余设备默认模式和默认端口。

模式链执行下表中的地域/名单逻辑，匹配代理的 TCP 使用 `REDIRECT --to-ports 3333`。

|模式|模式链中需要代理的目标|
|---|---|
|GFW|`black_list` 或 `gfwlist`|
|CHN / GAM|`black_list` 或 `!chnroute`|
|GLO|前置白名单外所有匹配 TCP|
|HOM|`black_list` 或 `chnroute`|

SSH 端口经规范化校验，只接受无前导零的 `1–65535`，无效值回退 `22`，见 [normalize_ssh_bypass](../../shadowsocks/ss/ssconfig.sh#L238)。

TCP 规则通过 [nat_iptables](../../shadowsocks/ss/ssconfig.sh#L2521) 包装检查。关键 NAT 安装失败会向上返回并关闭失败的代理启动，避免把未完整安装当成有效运行。

### 12.2 ACL 为什么使用 goto

[get_jump_mode](../../shadowsocks/ss/ssconfig.sh#L2510) 对模式 `0` 使用 `-j`，其他模式使用 `-g`。

对已命中的代理 ACL，`goto` 表示进入该设备选定的模式链后，即使模式链判定目标应直连而返回，也不会继续落入父链后面另一条设备/默认代理策略。

否则，“设备要求大陆白名单、目标恰好属于国内而应直连”可能在返回主链后又被后续全局默认规则接走。

但 ACL 端口条件根本没匹配时，数据包没有进入该 goto，仍可以继续匹配后续 ACL 或剩余设备默认规则。这是端口条件和模式返回的两种不同情形。

没有设备 ACL 时，默认模式使用主模式；有 ACL 时，使用保存的剩余设备策略。默认端口同样参与规则生成。

### 12.3 LAN 入口与已有插件的相对位置

NAT PREROUTING 入口插入在检测到的 KOOLPROXY 链之后。

此 TCP hook 没有与 UDP 相同的 `-i br+` 限制。因此在分析其他接口进入的包时，应查看实际 NAT 链，而不能直接套用“只有 LAN bridge 会进入”的 UDP 结论。

### 12.4 路由器自身 TCP 是独立 OUTPUT 路径

OUTPUT 扩展规则见 [2805 行](../../shadowsocks/ss/ssconfig.sh#L2805)。

处理内容包括 SSH 绕过、白名单、非回国时的 `router` 集合，以及由 LAN 前缀相关标记导向 `SHADOWSOCKS_EXT` 的设备策略。

**路由器任意未标记本机 TCP，不会仅因为主模式是全局，就自动等同于 LAN 全局代理。** 应检查它是否匹配 router 集合、标记或其他本机规则。

这也是判断 DNS helper 实际出口时不能只看“主模式全局”的原因。

## 13. UDP 同步档位：先选候选，再按模式决定

### 13.1 四个用户档位

|档位|候选 UDP|仍然需要继续通过的判断|
|---|---|---|
|0 关闭|不因同步选项建立 UDP 接管|原生 SS 游戏模式是另一个需求来源|
|1 全量|LAN UDP|DNS/白名单排除、ACL、模式、协议能力|
|2 QUIC|UDP/443 与黑名单目标|相同 ACL/模式判断；并非“所有 443 强制代理”|
|3 QUIC + 游戏端口|UDP/443、用户游戏端口、黑名单目标|相同 ACL/模式判断；端口命中不保证远端支持|

UDP/53 在 UDP 主链靠前 `RETURN`，用于交由 DNS 专门路径处理。即使目标被列入黑名单，也不能据此认为其 UDP/53 会进入透明代理。

例如：大陆白名单模式 + 档位 2 + 国内 UDP/443，在没有黑名单覆盖时仍按国内规则直连；国外 UDP/7777 未命中黑名单且不在游戏端口中时，则根本不属于档位 2 的入口候选。

### 13.2 协议能力矩阵

|节点 / 组合|透明 UDP 支持策略|补充说明|
|---|---|---|
|原生 SS，正常兼容配置|可用|游戏模式还可产生全量 UDP 入口需求|
|SSR，正常兼容配置|可用|仍受当前插件/obfs 组合限制|
|Xray 类型 3|可用|实际 UDP 受所选 outbound、flow 和核心能力约束|
|Trojan / Trojan-Go 类型 4|对应受支持分支可用|不能泛化到所有类型 4 之外的协议|
|SS/SSR + simple-obfs|禁用透明 UDP|节点插件限制，保留请求与降级状态用于解释|
|Hysteria2|强制关闭并持久化 UDP 同步值|当前目标平台内核兼容限制|
|其他未启用能力的类型|运行期降级|不是端口监听出现就自动获得透明 UDP 能力|

能力判断集中在 [初始化 150 行](../../shadowsocks/ss/ssconfig.sh#L150) 和 [178 行](../../shadowsocks/ss/ssconfig.sh#L178)。

### 13.3 Xray 游戏模式的降级

Xray 不是原生 SS。主模式或设备 ACL 选择游戏模式时，实际地域模式降为大陆白名单 `2`。

初始化会清理由不支持的游戏模式产生的 `game_on`，再根据实际 UDP 同步档位重算 mangle 需求，见 [75 行](../../shadowsocks/ss/ssconfig.sh#L75)。

因此，常用 Xray + Reality 用户想接管非 443 游戏 UDP，应明确使用档位 `3` 并配置端口，或者使用档位 `1`；仅看到“游戏模式”保存值不足以证明已经全量接管 UDP。

### 13.4 游戏端口校验

[validate_game_ports](../../shadowsocks/ss/ssconfig.sh#L2209) 去除空格，检查单端口与范围，要求：

- 数值 `1–65535`，不接受前导零。
- 范围起点不大于终点。
- multiport 槽位不超过 15；一个范围占两个槽位。
- 输出转换成 iptables 接受的冒号范围表示。

覆盖端口数量超过 `2048` 会提示；该数量按输入范围求和，重叠范围不会被自动去重成精确集合基数，见 [count_game_ports](../../shadowsocks/ss/ssconfig.sh#L2243)。

游戏端口配置无效时，候选范围降为相当于档位 `2`，实际状态写为 `quic`。真正的 iptables 插入失败则会回滚整个 UDP 接管，二者不是同一种降级。

## 14. UDP TPROXY 的内核与路由前提

### 14.1 不以模块加载命令成功作为最终依据

[load_tproxy](../../shadowsocks/ss/ssconfig.sh#L1955) 尝试准备 `nf_tproxy_core`、`xt_TPROXY`、`xt_socket`、`xt_comment` 等能力。

决定是否可用的关键是实际建立未挂入口的 `SS_TPROXY_TEST` 测试链并尝试 TPROXY target。

因此，某个 `modprobe` 失败不一定等于不可用，功能也可能已编译进内核；反过来，模块名存在不代表实际规则能安装。

### 14.2 固定的 mark、优先级和路由表

成功接管需要以下组合：

|对象|预期值|
|---|---|
|TPROXY 目标端口|`3333`|
|TPROXY mark|`0x07`|
|策略路由优先级|`100`|
|策略路由选择|`fwmark 0x07` → `table 310`|
|表 310 路由|`local default dev lo scope host` 等价条目|

TPROXY 保留原目的地址与端口，mark + RPDB 把被选中的包交给本机透明 socket。这里的 `local default` 是本地投递路由，不是把目标地址 DNAT 成 `127.0.0.1`。

Xray 对 TCP redirect 和 UDP tproxy 使用独立 inbound，虽然两者端口都为 `3333`，见 [ss_xray_config.sh](../../shadowsocks/scripts/ss_xray_config.sh#L114)。

### 14.3 冲突检测比“有没有表 310”更严格

[setup_udp_route](../../shadowsocks/ss/ssconfig.sh#L2022) 先检查 RPDB 和表 310，只有表为空或符合预期本地路由形态时才继续。

[ss_udp_policy.awk](../../shadowsocks/scripts/ss_udp_policy.awk#L15) 检查外部规则对 mark、优先级和路由表的影响：

- 正常优先级 0 的 local 查询允许存在。
- 外部规则使用表 310 会被视为冲突风险。
- 外部规则在任意优先级匹配本插件 mark，会被识别。
- 更早或同优先级 `<=100` 且可能影响该流量的策略会被保守检查。
- mark/mask 用数值方式匹配；否定选择器采取保守冲突处理。

这是一套避免踩踏外部策略的保守判定，不是对 Linux 全部策略路由语义的完整可达性证明。

安装时先添加本地路由，再添加优先级 100 的规则；旧式自动优先级且确属本插件的规则有迁移处理，失败会回滚。

### 14.4 清理只针对确定归属的规则

[delete_udp_route_rules](../../shadowsocks/ss/ssconfig.sh#L1988) 使用完整选择器签名判断归属；同一优先级混有外部规则时保持谨慎，最多执行有限次删除。

[clear_udp_route](../../shadowsocks/ss/ssconfig.sh#L2008) 清除 owner、基线和本插件策略规则。只有没有其他规则引用表 310 时，才清除对应本地路由。

这避免把“解决本插件冲突”写成删除所有 fwmark 规则或清空整张外部策略表。

## 15. UDP 防火墙的完整路径与失败回滚

### 15.1 建链顺序

UDP 规则生成见 [apply_nat_rules 的 2739 行起](../../shadowsocks/ss/ssconfig.sh#L2739)。

1. 检查 TPROXY 能力。
2. 检查并安装策略路由。
3. 建立 mangle 主链与五种模式链。
4. 主链先排除 UDP/53，再排除 `white_list`。
5. 建立设备 ACL 和剩余设备默认规则。
6. 按实际档位安装 LAN PREROUTING hook。
7. 保存实际规则基线。
8. 安装相应 FORWARD、IPv6 等保护，发布运行状态。

`udp_iptables` 会累计规则失败。规则、路由或基线保存失败时会清理本轮 UDP 规则、策略路由和 owner，记录降级；TCP 可以继续按已成功的独立链路运行。

### 15.2 UDP 模式链的选择与 TCP 对齐部分

|UDP 模式链|TPROXY 条件|
|---|---|
|GFW|黑名单或 GFW 集合|
|CHN / GAM|黑名单或非 chnroute|
|GLO|全部进入该模式链的 UDP|
|HOM|黑名单或 chnroute|

主链已排除白名单，子链不再为每个目标重复相同白名单查询。

设备 ACL 继续使用源 IP、目标端口和模式，并对非 SS 游戏模式降级。只有协议和档位实际支持时才生成对应 mangle 接管。

### 15.3 入口候选与模式判断的双层关系

受限档位分别为黑名单、UDP/443、游戏端口建立 `PREROUTING -i br+ -p udp` hook。

这些 hook 使用 `-I PREROUTING 1` 逐条插入，最终有效顺序与执行插入的顺序相反。应看实际 `iptables -S`，不能仅按脚本阅读顺序解释入口计数。

如果一个候选包进入主链后被判断直连并返回，它可能继续匹配另一个也覆盖该包的候选 hook。TPROXY 是终结接管动作，但 RETURN 本身不是“整张表永远不再匹配”。

因此，多条入口 hook 的包计数相加不一定等于唯一业务包数。模式链 TPROXY target 计数更接近实际透明接管次数，但仍不是远端收包数。

原生 SS 游戏需求可建立全量 UDP 入口。在同时存在受限档位和非游戏模式时，非 GAM 子链会再次排除不属于 443、黑名单或游戏端口的流量，避免全量入口扩大其他设备的同步范围。

### 15.4 路由器自身 UDP 不在这条 LAN 接管链

当前没有对应 mangle OUTPUT UDP hook；UDP 接管入口限制为 `br+` 的 PREROUTING。

因此，路由器本机运行的 UDP 程序、DNS helper 直接发出的 UDP 上游请求、命令行 UDP 测试，不能自动视为与 LAN 客户端相同的透明同步路径。

本机 SOCKS 显式代理 UDP 是另一条调用路径，应按程序自身支持情况判断。

## 16. FORWARD 防泄漏与 IPv6 保护

### 16.1 IPv4 FORWARD guard 的启用范围

[apply_forward_guard](../../shadowsocks/ss/ssconfig.sh#L2298) 仅在**主模式为 2**且 chnroute 非空时启用。

它是未被 NAT/TPROXY 本地接管、仍要经过 FORWARD 的包的兜底保护，不是所有模式通用的第二个代理引擎。

链内优先放行 SSH、`ESTABLISHED`、TCP/UDP DNS 53 和白名单，再按 ACL/模式进行区域判断。

模式分支先处理黑名单的 TCP reset / UDP unreachable，再允许符合区域直连条件的包，随后拒绝剩余 TCP 和 UDP/443；其他未接管 UDP 会被计数并允许。

hook 只在完整构建成功后加到 `FORWARD -i br+`。构建失败会撤销 guard 自身，不将半条链当成可用防护，也不因此自动破坏已经成功的 TCP NAT。

### 16.2 ESTABLISHED 放行的精确影响

当前 [2314 行](../../shadowsocks/ss/ssconfig.sh#L2314) 的 `ESTABLISHED` 放行位于后续限制之前，源码未见在启用/切换时清理 conntrack 的配套动作。

当 UDP 同步关闭或降级时，之前已存在的直连 QUIC/黑名单 UDP 连接，可能因 conntrack 已建立而绕过新 guard 的拒绝规则。

这个问题不能泛化成“所有 UDP 一定泄漏”：TPROXY 成功接管的包被送往本机 INPUT/透明 socket，**不会继续经过 FORWARD**，也就不是该 ESTABLISHED 分支负责的流量。

同理，FORWARD 拒绝计数为零并不能证明没有 UDP 被代理；可能是包已在前面被 TPROXY 接走。

### 16.3 IPv6 guard 的范围更粗

[apply_ipv6_leak_guard](../../shadowsocks/ss/ssconfig.sh#L2178) 需要主模式 `2`、系统 IPv6 已启用且 `ip6tables` 可用。

它可放行 SSH，并允许输出到 `br+` 的流量，随后拒绝其他 FORWARD，拒绝 target 不可用时回退 DROP。

它没有复制 IPv4 的每设备 ACL，也没有建立 IPv6 chnroute 或透明代理对应物。因此其语义更接近主模式范围内的 IPv6 外发阻断。

主模式 `1/5/6` 不因为某个设备 ACL 为模式 `2` 就自动启用同样保护。原生 SS 主模式 `3` 也不满足实际 `mode=2` 条件；Xray 的游戏模式先降成 `2`，所以可能间接满足。

说明文字中的“大陆/游戏”不能覆盖真实条件，排障应以最终有效主模式和 ip6tables 规则为准。

## 17. 普通 VLESS + Reality + Vision 对 UDP 同步的决定性限制

用户最常用的组合是 **VLESS + Reality + `xtls-rprx-vision`**。需要把 Reality、Vision 和 UDP 同步分别看待。

Reality 负责相应连接的握手与安全传输配置；普通 Vision flow 在客户端路径上明确拒绝目标 **UDP/443**。防火墙成功安装无法取消这个核心限制。

当前 UI 已按普通 Vision 组合显示提示，见 [Main_Ss_Content.asp](../../shadowsocks/webs/Main_Ss_Content.asp#L1525)；脚本在 mangle 生效且使用普通 Vision 时也会输出提示，见 [ssconfig.sh](../../shadowsocks/ss/ssconfig.sh#L1152)，但仍保留 UDP 规则，以便处理不受该限制的其他 UDP。

|同步档位 + 普通 Vision|本机可能观察到的行为|不能据此得出的结论|
|---|---|---|
|档位 2|UDP/443 被 TPROXY 接管并计数，随后 Xray 拒绝；黑名单非 443 UDP 另行判断|“QUIC 档开启，所以 QUIC 已通过节点”|
|档位 3|443 同样受限，非 443 游戏 UDP 具备进一步代理的可能|“所有游戏端口和 QUIC 都已远端验证”|
|档位 1|全部候选 UDP 进入相应模式判断，443 仍受 flow 限制|“全量档能覆盖协议自身的拒绝”|
|档位 0|没有因同步选项建立 UDP TPROXY；guard 按其范围处理|“TCP 代理成功，所以所有 UDP 也跟随”|

浏览器遇到 QUIC 失败后可能转用 TCP，从用户体验上表现为页面仍能打开。这是应用回退行为，不能作为 QUIC 代理成功的证据。

被 TPROXY 接走的 UDP/443 不会再交给 FORWARD guard 来做同一条拒绝。因此观察到 guard 没有拒绝，不代表 Xray 没有在用户态拒绝。

`xtls-rprx-vision-udp443` 改变客户端对 UDP/443 的允许行为，但仍须验证实际服务端配置、兼容性和远端回包。不能把本机改一个字符串当成整条 Reality 链路已经验证。

5.4.1 二进制的本地回环试验复现了普通 Vision 拒绝 UDP/443；`vision-udp443` 对 443，以及普通 Vision 对非 443 的测试能够形成 VLESS 数据。它证明本地封装分支，**没有验证外部节点的 Reality 握手、服务端转发和回包**。详见 [06 章](06-xray-binary-evidence.md)。

有 flow 时生成器关闭 Mux，见 [ss_xray_config.sh](../../shadowsocks/scripts/ss_xray_config.sh#L58)。因此不能将“打开 Mux”当成本组合 UDP 的现成优化方向。

## 18. 为什么 Hysteria2 的限制不能套到 Xray

当前目标平台为 ARMv7 Merlin AM380，内核 `2.6.36.4`。

Hysteria2 透明 UDP 所需的 established UDP socket 查找能力与该旧内核不匹配；相关内核行为在后续版本才出现，因此插件明确关闭 Hysteria2 透明 UDP。

Xray 的用户态 UDP 分流模型不同，不应因 Hysteria2 在旧内核受限，就推导 Xray 同样必须关闭全部 UDP。

这里“established UDP socket 查找”的内核能力，与前面 FORWARD guard 的 conntrack `ESTABLISHED` 规则是两个不同层面的问题，虽然都使用 established 这个词。

Xray 能支持透明 UDP，也不等于全量 UDP 在该硬件上成本可以忽略。包率、连接数、socket 数、conntrack 压力和加密开销都可能成为限制；当前没有自动关闭 Broadcom CTF/FA 的统一逻辑，也没有由这些静态代码直接证明的吞吐量结论。

## 19. UDP 状态与探针：验证本机接管结构

### 19.1 请求、有效状态和探针结果分开保存

[write_udp_runtime_state](../../shadowsocks/ss/ssconfig.sh#L2616) 使用启动时保留的请求值、实际档位、降级原因及 guard 状态，生成 `ss_runtime_udp_state` 与 `ss_runtime_udp_text`。请求值和降级原因主要体现在状态说明中，不是另有一组同名数值 DBus 字段。

常见运行状态包括 `off`、`quic`、`quic_game`、`full`、`game`、`degraded_node`、`degraded_plugin`、`degraded_kernel`。

降级原因可以区分 Hysteria2 内核限制、节点类型、插件、TPROXY、fwmark、表 310、路由和规则安装失败。

启动时会重置计数基线和数值字段，删除旧探针时间戳，再执行探针。不能仅根据一个旧的 “UDP OK” 文本推断当前启动仍完整。

### 19.2 探针的检查顺序

实现为 [udp.sh](../../shadowsocks/ss/cru/udp.sh)。它主要验证：

1. 当前运行状态需要 UDP。
2. 核心对应的 wildcard UDP/3333 socket 仍存在且属于记录的进程身份。
3. 优先级 100、mark 7、表 310 的策略路由仍符合预期。
4. 没有检测到相冲突的外部策略。
5. 实际 mangle hook、主链、活动模式链与保存基线一致。
6. 活动链存在正确端口和 mark 的 TPROXY target。
7. 读取本机 TPROXY 包计数与游戏端口入口计数。

任一结构条件不满足即可报告失败；它不通过发送真实远端 UDP 请求来验证业务能力。

监听等待最多四次检查，中间三次约一秒等待，用于容忍有限的本机启动时序。它不是无限重启核心的恢复循环。

### 19.3 进程 owner 为什么包含启动时间

[ss_socket.sh](../../shadowsocks/scripts/ss_socket.sh#L19) 从 `/proc/PID/stat` 读取进程启动时间并排除 zombie。

socket 归属检查读取 `/proc/net/tcp` 或 `/proc/net/udp` 中符合状态与端口的 inode，再与目标 PID 的 fd socket 链接比对。TCP 要求监听状态，UDP 要求对应有效状态；透明 UDP 还要求 wildcard 绑定。

记录 owner 文件后，探针在查找 socket 前后都会确认 PID 与启动时间。这样避免仅因系统复用了旧 PID，就把其他进程的端口当成代理核心。

核心启动等待采用有限采样，并要求连续两次就绪后记录 owner，见 [ss_wait_core_ready](../../shadowsocks/scripts/ss_socket.sh#L98)。

这比 `netstat | grep 3333` 更能证明端口归属，但仍只证明本机 socket，不能证明协议握手与远端转发。

### 19.4 规则基线如何防止假阳性

[save_udp_rules](../../shadowsocks/ss/ssconfig.sh#L2060) 从实际 `iptables -S` 保存选定规则，使用临时文件和原子替换，避免把脚本计划当成已经安装的规则。

[ss_udp_rules.awk](../../shadowsocks/scripts/ss_udp_rules.awk#L4) 选择与 LAN UDP 有关的本插件 hook、主链和活动模式链，检查 TPROXY `3333/mark 7`。

它还递归查看外部跳转链中的终止动作，限制递归深度，识别位于本插件最后一个入口之前、可能先截走 LAN UDP 的外部规则。

该检查不验证远端 UDP，不验证所有 ipset 内容是否正确，也不是 iptables 任意复杂扩展语义的完整解释器。

### 19.5 计数器的含义

|指标|实际含义|常见误读|
|---|---|---|
|`ss_runtime_udp_pkts`|本机各活动模式链 TPROXY 包计数汇总|当成远端成功回包数|
|`ss_runtime_udp_game_pkts`|游戏端口入口命中计数|当成游戏 UDP 一定已代理|
|counter 为 0|当前发布的累计数值为 0|当成远端已验证或必然没有任何相关流量|
|指标缺失 / unknown|本次没有发布对应数值|当成精确的 0|
|计数增量|相邻有效采样的变化|当成所有时间窗口都连续完整|

结构检查失败或指标不适用时，探针会移除相应数值字段。通过结构检查后的计数读取使用空输入归零与 `clean_uint`，所以后续底层读取异常仍可能表现为 0；它不是对所有计数读取故障的完整区分。

探针用 awk 数值处理大计数，遇到计数回卷、时间戳相同或基线刷新条件时重设基线，初次采样以当前值作基线，避免凭空制造增量。

游戏端口无命中而观察到较多未处理代理范围 UDP 时会给出提示，但其他应用也可能产生这些 UDP；提示不是对某款游戏端口需求的自动识别。

### 19.6 并发与性能的剩余边界

探针锁默认位于 `/var/lock/koolss_udp_probe.lock`，必要时回退 `/tmp`。页面触发使用非阻塞和最小间隔，cron 使用阻塞路径。

具备 `flock` 且锁文件可用时，这个锁防止探针彼此同时运行；它不等价于启动/停止生命周期锁。探针读取状态和 enable 后，若停机或重建发生，旧探针仍可能写回过时结果。[08 隔离复现](08-verified-findings.md) 确认停机后的 DBus 污染和重建中的短暂混代；UI 在 disabled/off 时隐藏就绪徽标与计数，正常重启的新同步探针会等待旧探针后纠正，不能称为永久覆盖完整成功的新启动。

定时任务每 5 分钟运行一次探针，见 [write_cron_job](../../shadowsocks/ss/ssconfig.sh#L1938)；页面路径另有最小间隔触发，启动收尾也会同步检查。因此它不是每包运行的热路径，但可能与生命周期操作交叠。

因此，探针需要可靠的代际校验与发布协议。不能直接让子探针重新抢生命周期锁：父 apply 持锁并同步等待它，而且 exit generation 在同步探针返回后才发布。修补需处理父子调用与锁顺序，详见 [08](08-verified-findings.md)。

socket owner 检查会遍历核心 fd，并逐个检查 socket 链接。核心 socket 数量变大时，检查成本随之增加。缓存 inode 并先做快速身份确认可能优化成本，但需要保留 PID 启动时间和 socket 失效后的完整回退，当前尚未实现。

## 20. DNS 运行验证与 UDP 探针不是同一件事

[ss_dns_verify_runtime](../../shadowsocks/scripts/ss_dns.sh#L134) 查询 `www.google.com`，解析器为本机 `127.0.0.1`。

最多两次查询，每次最长约 5 秒，中间约 2 秒间隔；写状态前后检查 enable、generation 与 revision，避免把旧启动的 DNS 结果写到新状态。

成功写 ready，失败写 degraded；失败本身不关闭已经建立的代理。

这项检查覆盖“客户端式查询经过本机 dnsmasq 并得到有效 IPv4”的有限样本，不证明每个域名都正确、不证明所有 DNS 选项都走代理，也不验证 UDP/443。

与之相比，当前 UDP 探针主要验证内核接管结构，而且缺少同等完整的 generation 保护。两者在证据强度和并发边界上都不应混为一谈。

## 21. 已有保护与仍可优化的点

以下区分“当前已存在的行为”和“进一步优化建议”。建议不是本章已实施的改动。

|领域|当前已有保护|仍可优化的方向|
|---|---|---|
|节点 DNS|有限时回退、IPv4 回答解析、PID 身份保护|多出口 / 多地址节点白名单持续一致性；明确保留主机名后的地址变化处理|
|DNS 配置一致性|冻结计划、CDN 内容缓存、辅助进程监听归属检查|统一国内 DNS 映射及归一逻辑，减少两份实现差异|
|域名集合|输入清洗、有限预算预热、父进程统一写 ipset|更清晰地提示 DoH/DoT 与缓存导致的动态集合覆盖限制|
|DNS 劫持|按桥构建、安装后读回校验、失败回滚|UI 精确标明只覆盖 UDP/53，避免“全部 DNS 已接管”的误解|
|UDP 安装|TPROXY 实测、路由冲突检测、实际规则基线、失败清理|更多不同第三方策略组合的兼容样本；保持保守归属边界|
|普通 Vision|UI 与启动日志提示 UDP/443 受限|把限制进一步体现在有效能力状态与计数说明中，减少“QUIC 已同步”的错误预期|
|UDP 状态|区分请求、有效状态、降级原因及数值计数|用 generation/revision 阻止旧探针覆盖新启动或停机结果|
|socket 检查|PID + 启动时间 + inode 归属|带失效回退的 inode 快路径，降低大量 socket 时探针成本|
|FORWARD guard|模式 2 下按区域/ACL 兜底|明确既有 ESTABLISHED 连接的切换策略；避免无依据全量清 conntrack|
|IPv6|主模式 2 有粗粒度外发保护|UI 说明真实范围；是否增加设备粒度需独立设计与验证|
|性能|减少重复白名单查询、缓存规则转换和 chnroute|在真实路由器测包率、CPU、socket 与 conntrack，再决定默认档位|

对常用 Xray + Reality + 普通 Vision，后续实证支持优先修补节点 DNS 契约、UDP 计数失败处理与过期结果发布。UDP/443 接管后被核心拒绝是已知协议行为，已有提示；不能据此认定 TPROXY 接管有缺陷。owner 检查成本和提前拒绝是否改善回退，需要实机测量。

是否切换 `vision-udp443` 应由真实 QUIC 需求和服务端兼容性决定，不能当成对所有网络的无条件性能提升。全量 UDP 同样不应被描述为必然更快。

## 22. 只读排查：从配置到远端证据逐层核对

以下命令用于路由器上的**只读诊断参考**。本章编写过程没有连接用户路由器，也没有执行远程规则、进程或配置修改。

命令输出可能包含节点地址、设备 IP 和配置细节，对外分享时应按需要遮蔽。不要直接导出整个 DBus 或完整含凭据的代理 JSON。

### 22.1 先看请求和有效状态

```sh
dbus get ss_basic_mode
dbus get ss_basic_type
dbus get ss_basic_udp_sync
dbus get ss_runtime_udp_state
dbus get ss_runtime_udp_probe
dbus get ss_runtime_udp_pkts
dbus get ss_runtime_udp_game_pkts
```

先确认当前模式、核心和档位，再解释状态。`probe=ok` 只代表探针检查的本机结构通过，不代表远端 UDP 已验证。

### 22.2 DNS 计划和实际监听

```sh
cat /tmp/ss_dnsmasq.plan
ls -l /jffs/configs/dnsmasq.d/
cat /jffs/configs/dnsmasq.d/ss_server.conf
netstat -lnp
nslookup www.google.com 127.0.0.1
```

查看 `53`、`7913`、`1055`、`5335`、`23456` 是否与当前 DNS 选项对应。单纯端口监听存在不足以证明归属正确，严格归属由 owner/inode 检查完成。

`nslookup` 成功只说明该样本域名本次得到回答；要判断是否走 SOCKS/节点，需要结合选项对应 helper 参数、OUTPUT 规则以及包路径。

### 22.3 IP 归属与名单优先级

```sh
ipset list chnroute
ipset list white_list
ipset list black_list
ipset list gfwlist
ipset list router
cat /tmp/ss_chnroute.md5
md5sum /koolshare/ss/rules/chnroute.txt
```

针对具体目标可使用 `ipset test 集合名 目标IPv4`。先测试白名单，再测试黑名单和地域集合，按实际链顺序解释结果。

目标域名和目标 IP 应分别观察：同一域名可能返回多个地址，不同客户端也可能使用不同 DNS 缓存。一次命中不能代表全部未来地址。

### 22.4 TCP、UDP 入口和策略路由

```sh
iptables -t nat -S
iptables -t mangle -S
iptables -t filter -S
ip rule show
ip route show table 310
cat /tmp/ss_udp_core.owner
cat /tmp/ss_udp_rules.expected
```

重点核对 TCP `3333` REDIRECT、UDP `br+` 入口、UDP/53 与白名单 RETURN、ACL 的 goto、mark 7、优先级 100、表 310 本地路由，以及外部规则是否在前面截走流量。

这些读操作不会修复规则，也不会清空计数；适合保留故障现场。

### 22.5 计数与 IPv6

```sh
iptables -t mangle -L -n -v -x
iptables -t filter -L -n -v -x
ip6tables -t filter -S
```

在一次明确的 LAN 客户端操作前后分别读取计数，比较相关链变化。不要把全部 hook 计数相加直接当成唯一业务包数。

如果测试来自路由器自身，应先确认它是否经过相应 OUTPUT / SOCKS 路径；不要用本机 UDP 测试代替 LAN PREROUTING 测试。

### 22.6 最后才验证完整远端 UDP

完整验证至少需要明确：LAN 测试源、目标地址与端口、目标确实提供 UDP 回应、测试时的 flow、实际 Xray outbound、远端回包。

对普通 Vision，UDP/443 应按“预期受限”单独记录；非 443 UDP 的成功不能证明 QUIC 成功。对 `vision-udp443`，本地封装成功也不能替代远端 Reality 握手和服务端转发验证。

本文没有新增远端连通性结论。既有本地测试、静态检查和它们的边界见 [04 章](04-operations-and-verification.md) 与 [06 章](06-xray-binary-evidence.md)。

## 23. 维护时应保留的关键不变量

1. 节点自身外层连接必须有清晰的直连/防回环路径。
2. DNS 解析器选择与目标 IP 的防火墙地域分类必须分别说明。
3. 用户请求档位、有效档位、核心协议能力、探针结果必须可区分。
4. DNS/白名单/ACL 的优先级不能因增加 hook 或复用模式链意外改变。
5. UDP 策略路由与规则清理只删除确定归属的对象。
6. 本地监听、TPROXY 命中、协议封装、远端回包是不同等级证据。
7. 旧启动的异步结果不应覆盖新启动或停机状态；当前 UDP 探针仍需补齐这一点。
8. 配置生成成功与真实路由器运行成功必须分别报告。

本章记录当前链路及其边界，没有修改程序源代码、配置默认值、核心二进制或路由器运行状态。
