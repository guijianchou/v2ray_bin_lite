# 5.3.6 全链路、模块边界与平台限制

复核日期：2026-12-01。对象为当前 `shadowsocks/`；平台为 R7000 / Merlin 380 / Linux 2.6.36.4。本轮按职责拆解并分析代码，没有执行模块重构或修改发布源码；IPv6 不纳入扩展范围。

结论：IPv4 的配置、DNS、TCP REDIRECT、UDP TPROXY 主链路已经具备，5.3.6 的局部修复和保护有实际价值。下一阶段最优先的是把这些局部保护连接为完整的操作事务：**配置快照一致、应用互斥可靠、恢复先验证、DNS 有实际就绪判据、运行探针能证明流量可达核心。** 当前仍有本轮新确认的问题，不能把上轮回归通过解释为任意并发或任意协议/DNS 组合都已可靠。

## 1. 当前代码按职责拆解

| 职责 | 当前入口 | 已有保护 / 剩余边界 |
|---|---|---|
| 表单、节点、ACL、草稿 | `webs/Main_Ss_Content.asp`，5853 行；`Main_SsLocal_Content.asp` | HY2 独立值、保存基线、协议校验已经实现；请求重叠、编辑会话和服务器端版本尚未统一管理。 |
| 配置存储与触发 | 固件 `applydb.cgi` → DBus → `scripts/ss_config.sh` | CGI 本身不在仓库，字段原子写入和任务串行性不能作为已验证前提。 |
| 生命周期协调 | `ss/ssconfig.sh`，3415 行 | 启动、停止、核心选择、DNS、规则、计划任务仍集中在一个脚本。部分参数在锁前计算，部分生成器又读取实时 DBus。 |
| 配置生成 | `scripts/ss_xray_config.sh`，115 行；`ssconfig.sh` 的 SS/SSR、HY2 生成器 | Xray/Naive 正式运行与测速已共享编码；SS/SSR、HY2 验证仍存在分散实现。 |
| HY2 节点与迁移 | `scripts/ss_hy2.sh`，228 行；`ss_migrate.sh` | 有完整节点快照和可恢复迁移记录；这类机制尚未泛化到全配置和所有操作。 |
| DNS 与名单 | `ssconfig.sh` 的 DNS 启动/配置；`scripts/ss_dns.sh`，135 行 | 预热有界并发，使用本机 DNS 分流；节点启动解析、DNS 服务就绪、域名集合老化是不同问题。 |
| 防火墙与路由 | `ssconfig.sh` 的 NAT/mangle/filter；`ss_udp_policy.awk`、`ss_udp_rules.awk` | TCP/UDP 写入失败有处理，策略规则清理保护第三方；DNS 劫持链还没有同等级提交检查。 |
| 健康与测速 | `ss_socket.sh`、`ss/cru/udp.sh`、`ss_proc_status.sh`、`ss_webtest.sh` | 正式启动校验进程和 socket 所有权；运行期 UDP 和测速仍存在端口存在即通过的局部判据。 |
| 更新、备份、发布 | `ss_rule_update.sh`、`ss_v2ray_xray.sh`、`ss_conf_restore.sh`、`tools/build_package.py` | 整包上游覆盖已禁用；本地构建固定 AnyTLS 来源。恢复、在线核心更新仍需要覆盖整个操作的事务和回退。 |

行数只用于定位模块规模，不代表性能成本。Shell 分拆的目标应是收敛输入、输出和副作用；不能只把同一组全局变量搬到多个文件。

## 2. 控制链路：保存到应用

```mermaid
flowchart TD
    UI[主页面 / 节点编辑 / ACL] --> CGI[applydb.cgi 写入 DBus]
    CGI --> Entry[ss_config.sh 根据 enable 启动或停止]
    Entry --> Read[ssconfig.sh 锁前导出配置和计算能力]
    Read --> Lock[获取应用锁]
    Lock --> Stop[停止旧核心 / 恢复 DNS / 清除旧规则]
    Stop --> Prepare[节点地址解析 / 创建 ipset / DNS 配置]
    Prepare --> Generate[按协议生成核心配置]
    Generate --> Core[启动核心]
    Core --> Ready[核验本次 PID / starttime / socket 所有权]
    Ready --> DNS[启动 DNS 上游 / 重启 dnsmasq]
    DNS --> Warm[黑白名单预解析]
    Warm --> Rules[下发 TCP NAT / UDP 路由 / guard / DNS 劫持]
    Rules --> State[运行状态 / 定时任务 / 后置脚本]
    State --> Observe[页面状态 / UDP 低频探针 / 日志]
    Generate -.部分生成器再次读取实时 DBus.-> CGI
```

关键源码：[配置导出](../shadowsocks/ss/ssconfig.sh#L12)、[应用锁](../shadowsocks/ss/ssconfig.sh#L290)、[apply_ss](../shadowsocks/ss/ssconfig.sh#L3218)、[核心就绪判据](../shadowsocks/scripts/ss_socket.sh#L72)、[load_nat](../shadowsocks/ss/ssconfig.sh#L3042)。

这是一条“先停止、再构建”的链路。清除旧规则到挂接新规则期间，流量可能按系统路由直连；旧规则仍在而旧核心已停时，也可能暂时拒绝或丢包。它没有提供无缝切换或持续阻断保证。名单查询预算是 8 秒，不等于整个应用流程最多 8 秒：节点解析、服务重启、核心就绪等待、NAT 等待和用户后置脚本也占时间。

## 3. 数据链路：客户端到目标

```mermaid
flowchart TD
    LAN[LAN IPv4 客户端] -->|TCP| NAT[nat PREROUTING]
    NAT --> TCPPolicy[SSH 跳过 / 白名单 / 主机和端口 ACL / 默认模式]
    TCPPolicy -->|代理目标| Redirect[REDIRECT TCP 3333]
    TCPPolicy -->|不接管| Forward[系统路由和 FORWARD]

    LAN -->|UDP| Mangle[mangle PREROUTING 仅 br+]
    Mangle --> Tier[QUIC 443 / Game 端口 / 全量候选]
    Tier --> UDPPolicy[UDP53 返回 / 白名单 / ACL / 模式和目标]
    UDPPolicy -->|代理目标| Tproxy[TPROXY UDP 3333 / mark 7]
    Tproxy --> Route[priority 100 / table 310 / local dev lo]
    UDPPolicy -->|不接管| Forward
    Mangle -->|UDP53 经透明链返回| Hijack[可选 NAT DNS 劫持到路由器 53]

    Redirect --> Core[当前节点的代理核心]
    Route --> Core
    Core --> Tunnel[协议隧道到节点服务器]
    Tunnel --> Target[节点服务器连接最终目标]

    Forward --> Guard[仅主 CHN 模式按 ACL 执行兜底保护]
    Guard -->|允许| Direct[WAN 直连]
    Guard -->|应代理 TCP / QUIC / 黑名单 UDP| Reject[拒绝；QUIC 客户端可回退 TCP]

    Router[路由器本机程序] --> Output[TCP OUTPUT：SSH / router 集合 / 指定 mark]
    Output -->|命中| Redirect
    Output -->|未命中| Direct
    Router -->|本机 UDP| Direct
    Hijack --> Dnsmasq[dnsmasq]
```

图中的核心出口由用户选择的节点协议决定。TCP、UDP 都不意味着直接连接最终目标：代理链还要经过节点服务器，节点的远端转发和回包必须另行验证。内核 TPROXY 接收计数不等于远端收到，更不等于游戏会话成立。

| 节点 | TCP 使用的核心 / 承载 | 客户端 UDP 的透明代理 |
|---|---|---|
| SS / SSR | ss-redir / rss-redir | 原生 UDP；当前外置 simple-obfs 组合禁用 |
| SS2022 | Xray | Xray UDP TPROXY |
| VMess / VLESS | Xray，当前表单 TCP/WS/gRPC；REALITY 限 VLESS | Xray UDP TPROXY |
| Trojan / Trojan-Go | 当前均由定制 Xray 承载 | Xray UDP TPROXY |
| Hysteria2 | TCP REDIRECT → QUIC 隧道 | 本平台禁用 |
| AnyTLS | TCP REDIRECT → TLS 隧道 | 当前项目未实现 |
| Naive | TCP REDIRECT → HTTPS 或 QUIC 隧道 | 当前项目未实现 |

这些“可用”均指本地接线具备能力，仍要求节点服务端支持和实际远端回包。包内独立 `trojan-go` 文件目前没有用于节点启动；后续可单独审查安装、更新及旧用户脚本依赖后决定是否收缩分发，不应凭文件名直接删除。

准确边界：

- TCP PREROUTING 规则自身未限定 `br+`，接口覆盖比 UDP 广；图用 LAN 表示主要使用场景。
- TCP 优先级是 SSH 目的端口跳过、白名单、主机/端口 ACL、默认模式、目标集合。直连 ACL 会覆盖目标黑名单；这里的黑名单表示“强制代理目标”，不是丢弃目标。
- ACL 端口不匹配时可继续落到后续 ACL/默认规则；已经选择某个模式的流量按该模式返回，不再次落入默认模式扩大代理范围。
- UDP/53 提前返回，留给 DNS 路径。QUIC 档实际是目的 UDP/443，加黑名单目标全部 UDP；不解析 QUIC 报文，非 443 的 QUIC 要靠 Game 端口或全量档覆盖。
- QUIC+Game 增加指定目的端口，仍按 ACL/名单/地区分流。Game 端口使用 multiport，最多 15 个槽，范围占两个槽；这是当前 xtables 实现约束，不是“最多 15 个游戏”。
- 关闭同步 UDP 后，普通主机不接管 UDP，但 SS-libev 的旧游戏模式主机仍可全量接管；非 SS 的旧游戏模式会回退 CHN。Game 端口档与旧游戏模式不是同一个功能。
- 本机 OUTPUT 仅覆盖 TCP 的 `router` 集合或指定 mark；本机 UDP 没有透明接管。`router` 集合重定向先于 EXT 白名单，因此不能把 LAN 白名单优先级无条件套到本机全部出口。
- guard 只在主 CHN 模式建立，并在名单判断前放行 ESTABLISHED。它不能保证所有模式、全部 UDP、旧连接和切换期间都不直连。运行期核心退出而规则还在时，可能出现丢包/拒绝，也不能简单说会自动改直连。

源码：[TCP/UDP 规则生成](../shadowsocks/ss/ssconfig.sh#L2664)、[ACL](../shadowsocks/ss/ssconfig.sh#L2519)、[本机 OUTPUT](../shadowsocks/ss/ssconfig.sh#L2785)、[guard](../shadowsocks/ss/ssconfig.sh#L2310)。

## 4. DNS 是分流的数据来源

```mermaid
flowchart LR
    Client[客户端 DNS] -->|直接询问路由器或 UDP53 劫持| D[dnsmasq 53]
    D --> Policy[wblist / gfwlist / cdn / 默认上游]
    Policy --> China[国内 DNS 或 SmartDNS 5335]
    Policy --> Foreign[外国 DNS 服务 7913]
    Foreign -->|默认 dns2socks| Socks[核心 SOCKS 23456]
    Socks --> Proxy[代理节点上的 DNS 请求]
    Foreign -->|其它方案按各自配置| Other[Xray DNS / ChinaDNS / DoH / SmartDNS 等]
    D -->|解析得到 IPv4| Sets[white_list / black_list / gfwlist / router]
    Sets -.目标 IP 分类.-> Firewall[TCP / UDP 防火墙规则]
    Warm[启动预热：3 并发 / 单批 2 秒 / 查询预算 8 秒] -->|127.0.0.1| D
    Bootstrap[代理启动前解析节点域名] --> Resolver[指定服务器解析 DNS]
```

域名名单最终转换为 IP 集合，不是每个数据包检查域名。客户端缓存、DoH/DoT、未查询子域名、共享 CDN IP、DNS 地址变化都会影响匹配。UDP53 劫持不覆盖 TCP53/DoH/DoT；这些连接是否代理仍由一般流量规则决定。

预热现在沿用本机分流，未命中的域名由后续 DNS 补充。`nethash` 集合创建没有配置 TTL 老化，主要在重新应用时清空；地址长期变化可能使集合包含旧 IP。后续可评估运行环境支持的超时集合或受控周期重建，而不是让预解析结果无限增长。

“选择外国 DNS”不保证每一种方案都经代理。默认 dns2socks 有明确 SOCKS 链；SmartDNS 模板同时列有外国 UDP/TCP/TLS/HTTPS 上游，未配置 SOCKS 代理，且本机 UDP 不透明接管，其外国 UDP 查询会按本机路由发出。应在产品中明确每个 DNS 方案的实际出口。

SmartDNS 当前 `cache-size 512000` 且启用预取（[模板](../shadowsocks/ss/rules/smartdns_template.conf#L44)）。这是缓存上限，不表示启动立刻分配同等内存；但对 R7000 应按 RSS、查询量和命中率实测收紧，避免与代理核心、conntrack、规则缓存争夺资源。

## 5. 本轮新确认的问题：尚未修复

以下通过生产函数、完整页面脚本、临时文件树或规则解释器复现。不是 R7000 的新增实机结果，也不把设计边界全部称为缺陷。

| 编号 / 优先级 | 触发与证据 | 建议处理 |
|---|---|---|
| A01 / P1 应用锁 | [解锁后删除锁文件](../shadowsocks/ss/ssconfig.sh#L295)。真实 Linux flock 验证：等待者 B 进入旧 inode，C 对新 inode 加锁并同时进入。 | 锁文件长期保留；所有应用/恢复/更新共同遵循一个生命周期锁。 |
| A02 / P1 配置恢复 | [先删除当前设置](../shadowsocks/scripts/ss_conf_restore.sh#L20)，再读上传文件。文件缺失的完整流程模拟得到旧节点被删除、exit=0、仍提示恢复成功。 | 先读取并验证到 staging，备份当前状态，再锁内停止、提交和迁移；失败恢复原配置，禁止无条件成功提示。 |
| A03 / P1 配置快照 | [锁前 export](../shadowsocks/ss/ssconfig.sh#L12) 与 [生成时实时取 server](../shadowsocks/ss/ssconfig.sh#L1363) 混用；生成得到新服务器 + 旧端口/密码/SNI。 | 全部节点、全局设置和 ACL 使用同一版本的快照，生成器只消费该快照。 |
| A04 / P2 前端并发 | [增量提交](../shadowsocks/webs/Main_Ss_Content.asp#L1037) 中“提交新值、ACK 前改回原值再提交”丢掉回改；[编辑成功回调](../shadowsocks/webs/Main_Ss_Content.asp#L3001) 还会清空后来打开的 B 节点草稿。 | 保存串行化/请求版本，编辑窗口携带会话编号；旧 ACK 只更新自己的提交状态。 |
| A05 / P2 测速任务 | [start_webtest](../shadowsocks/scripts/ss_webtest.sh#L700) 共用 23458、临时 JSON 和清理匹配；重叠任务模拟出现第二核心绑定失败但沿用第一个监听给节点 2 评分。 | 任务互斥或独立目录/端口/PID，检查进程所有权；结果绑定节点配置版本。 |
| A06 / P2 更新意图 | [install_binary](../shadowsocks/scripts/ss_v2ray_xray.sh#L157) 使用下载开始时的 enable；下载期间用户关闭，仍 stop→restart。 | 提交前核验当前操作版本和 enable；停止、替换、回退、启动属于同一事务。 |
| A07 / P2 SS/SSR 编码 | [create_ss_json](../shadowsocks/ss/ssconfig.sh#L519) 仍直接拼字符串。密码含双引号时，两类配置均非法 JSON，生成函数仍 exit=0。 | 扩展共享 jq 编码和配置验证到 SS/SSR；正式运行与测速使用同一生成器。 |
| A08 / P2 DNS 能力矩阵 | [DNS=ss-tunnel](../shadowsocks/ss/ssconfig.sh#L697)：SSR 调用包内不存在的 `rss-tunnel`；Naive 没有对应处理，两者 start_dns 仍返回 0。 | UI/后端按协议能力统一限制或回退，并对所需 DNS 进程、端口和一次实际查询验收。 |
| A09 / P2 节点启动解析 | [resolv_server_ip](../shadowsocks/ss/ssconfig.sh#L475) 与 JSON 节点路径仍用无显式总预算的 nslookup 管道；模拟 nslookup exit=1 时最后 awk 返回 0，resolveip 后备未执行。 | 复用有界 IPv4 查询 helper，基于有效答案和原命令状态决定失败；统一启动解析和定时检查。 |
| A10 / P2 DNS 成功状态 | [DNS 链写入](../shadowsocks/ss/ssconfig.sh#L2881) 未检查失败，[chromecast](../shadowsocks/ss/ssconfig.sh#L2940) 仍发布 default。DNAT/入口故障注入均可复现。 | 分阶段提交、失败回滚、读取实际链后发布状态；把 DNS 服务失败纳入启动结果。 |
| A11 / P2 UDP 入口可达性 | [规则快照选择器](../shadowsocks/scripts/ss_udp_rules.awk#L6) 忽略入口前的外部 RETURN；生产规则解释器显示 Game 路径被截走，但探针仍 ok。 | 核验入口前终止/改道规则和实际可达性；报告冲突，不擅自删除第三方规则。 |
| A12 / P2 运行期监听归属 | [运行探针](../shadowsocks/ss/cru/udp.sh#L26) 只查 UDP3333；无关 Python 进程仅 bind 127.0.0.1:3333 就通过。 | 复用启动时的 PID/starttime/inode 所有权检查，并核对绑定地址及有效接管路径。 |

以上不推翻已修复的每节点 HY2、单次测速节点变量隔离和启动就绪检查；新缺口位于多个请求、多个任务或整个操作之间。

## 6. 增强方向与建议的模块接口

按下面顺序推进，避免重构和行为改变同时铺开：

1. **先修会造成配置损失或重叠应用的问题。** A01–A03，然后补配置恢复失败、等待锁、应用期间保存、下载期间关闭的交错测试。
2. **收敛配置编译和能力声明。** 一个能力表描述协议、传输、透明 UDP、DNS 方案、核心版本与参数；前端限制和后端校验引用同一份定义。把 SS/SSR 编码、DNS 不支持组合与启动解析纳入同一契约。
3. **把一次操作做完整。** `desired_revision` 表示用户期望，`applied_revision` 表示实际生效；恢复、更新和应用提交前比较版本。生成配置先放临时目录，通过校验后再切换；保留可恢复的上一版本。
4. **增强观测后再考虑自动修复。** 区分“配置接受、核心监听、规则可达、DNS 可用、远端应答”五种状态。UDP 主动检查应使用用户可控的回显/STUN/QUIC 目标、低频且可关闭；TCP HTTP 测速不能代替 UDP 检测。
5. **明确故障策略。** 可以设计显式的“故障时允许直连/严格阻断”选项，按模式、ACL、旧 conntrack 和切换窗口定义行为；不能只增加一条 REJECT 后宣称全覆盖，也不应清空全机 conntrack。
6. **最后按实测调性能。** 记录各启动阶段耗时、核心 RSS、DNS 缓存命中、conntrack 使用量、UDP 丢包、软中断与 RTT；先控制 Game 端口和缓存规模，再评估更复杂的核心优化。

建议的拆分边界（以下是后续方案，尚未移动源码）：

| 模块 | 输入 / 输出 | 应独占的副作用 |
|---|---|---|
| `config_snapshot` | DBus → 一个带 revision 的完整配置 | 读取存储；不启进程、不下发规则 |
| `capabilities` | 平台 + 核心版本 + 协议 → 支持/拒绝/降级理由 | 无 |
| `config_compile` | 配置快照 → 核心 JSON 和 DNS 配置 | 仅写操作临时目录 |
| `runtime` | 已验证配置 → PID/starttime/监听身份 | 启停本次拥有的进程 |
| `dns` | 解析策略 → 上游、名单结果、查询健康 | DNS 进程/配置和受控名单写入 |
| `policy_ipv4` | 同一快照 + 核心能力 → NAT/mangle/filter/RPDB | 仅插件所属对象，统一提交/撤销 |
| `health` | applied_revision + 进程身份 + 规则 → 分层健康状态 | 默认只读；低频主动探测另行明确 |
| `lifecycle` | apply/stop/restore/update + revision | 稳定锁、提交顺序、失败回退、日志与状态发布 |

`webtest` 作为独立任务使用 `config_compile` 和 `runtime`，不共享正式运行的配置路径、PID 或临时端口。页面仅编辑配置和展示上述状态，不维护第二套协议能力判断。

更新还有独立于并发的信任与回退问题：[核心下载](../shadowsocks/scripts/ss_v2ray_xray.sh#L50) 和 [规则下载](../shadowsocks/scripts/ss_rule_update.sh#L15) 使用 `curl -k`，校验值随同一来源下载；这能检查传输损坏，不能替代来源认证。核心直接替换后没有保留上一版本自动回退。建议使用受信 CA/签名或固定摘要清单，安装前完成格式、版本、配置试运行校验，并保留上一兼容核心。仅把 MD5 换成 SHA256、但仍从未认证的同一路径取摘要，并不能单独解决来源信任。

## 7. 内核与平台限制

本节区分内核机制、核心软件版本、固件用户态和本项目范围；“老路由器”不能代替具体原因。详细核验结论见下表。

| 项目 | 分类 | 当前实际含义 |
|---|---|---|
| HY2 原生 `udpTProxy` | 当前核心与旧内核的接口限制 | 按本项目平台记录，当前 2.6.36.4 缺少其依赖的 UDP established socket 接管；后续包反复落到通配监听，造成会话重建。继续禁用透明 UDP。结论针对未回移植该机制的内核实现，不能仅凭所有厂商的版本字符串一概判断。恢复需核心用户态会话分流改造或换适配内核，不是增加 JSON 字段。 |
| Xray / SS / SSR 透明 UDP | 有现成适配路径 | 本地 TPROXY/策略路由通过才启用；Xray 用用户态会话分流，不依赖上述 HY2 接管方式。远端是否开放 UDP 仍需测。 |
| HY2 协议自身 QUIC | 可用能力与透明入口分开 | TCP 透明代理进入 HY2 后，核心到节点仍使用 QUIC；关闭“同步 UDP 与 TCP”并没有禁用 HY2 的 QUIC 承载。 |
| HY2 BBR / Brutal / fastOpen | 用户态功能 | BBR/Brutal 作用于 QUIC；fastOpen 是代理握手响应等待行为。不能套用 Linux TCP BBR/TCP Fast Open 的内核最低版本直接判不可用。 |
| UDP GSO/GRO 等现代加速 | 性能能力与回退路径 | 老内核缺少现代批处理/卸载能力；核心若有回退则主要损失吞吐或增加 CPU，不能直接推导 QUIC 无法工作。当前 HY2 明确设置 `QUIC_GO_DISABLE_ECN=true`，避免把未启用加速当作实际能力。 |
| 新 Go 核心 | 官方支持范围与实际固件验证 | 包内 Xray/HY2 使用新 Go；ARM ELF/版本命令和 QEMU 成功不足以证明旧内核运行。需保留实际版本、构建来源和 R7000 启动/转发证据，不按版本号猜测必然失败。 |
| SS-libev / koolbox | 固件动态库限制 | SS-libev 依赖 uClibc；koolbox 依赖 `libptcsrv.so`。现有 `/proc` 检查避开 netstat 缺库，但不能证明每个 applet 都可执行。 |
| AnyTLS 证书验证 | 固件信任根限制 | 补丁默认验证，使用系统 CA；缺失时拒绝连接。ARM SOCKS/证书已本地验证，REDIRECT 同源码 native 隔离测试通过；ARM REDIRECT 与固件 CA 仍需实机确认。 |
| 旧 h2/mKCP、VMess REALITY | 核心/协议能力限制 | 与 Linux 2.6.36 无直接因果。旧模板不兼容 Xray 26.6.1；VMess REALITY 组合不可用。自定义 JSON 不保证旧服务端自动兼容新传输。 |
| Naive / AnyTLS 透明 UDP | 本项目实现范围 | 当前没有透明 UDP 入口接线；不能据此说协议自身不支持任何 UDP，也不能只调 iptables 就启用。 |
| simple-obfs + SS 的 UDP | 传输插件限制 | simple-obfs 是 TCP 插件，当前产品保守禁用这类节点的透明 UDP。是否另有独立 UDP 服务取决于服务端，不由 TCP 插件保证。 |
| 本机 UDP、IPv6、完整 DoH/DoT 接管 | 本项目范围 | 本机 UDP 未接管；IPv6 本轮明确不扩展；DNS 劫持仅 UDP53。它们不能统一归因于内核硬性不支持。 |

HY2 限制依据当前 [代码注释与能力判定](../shadowsocks/ss/ssconfig.sh#L126) 和仓库历史实机记录；本轮未重新登录路由器采样。性能上限也未做新的 R7000 吞吐测量，不提供推测的 Mbps 数字。

本轮对临时副本解包读取的实际构建信息：

| 核心 | 当前包构建 | 结论 |
|---|---|---|
| Xray 26.6.1 | Go 1.26.4、CGO=0、GOARM=5、`merlin_client`、源码 modified=true | 无动态库依赖；不能据此证明全部旧内核系统调用兼容。 |
| HY2 v2.14.0 | Go 1.26.11、CGO=0、GOARM=5、源码 modified=true | 无动态库依赖；Source 更新工作流下载官方 ARMv5 asset 再 UPX，未见 runtime 修补步骤。 |
| AnyTLS v0.0.13-merlin.1 | Go 1.23.12、CGO=0、GOARM=5 | 固定源码与本地补丁构建锁；真实固件运行仍需验证。 |
| ss-redir v3.3.6 | ARM uClibc | ELF 仍需要 `/lib/ld-uClibc.so.0`、libm、libgcc_s、libc，不能因构建参数名含 static 就称完全静态。 |

[Go 1.24 官方说明](https://go.dev/doc/go1.24#linux) 把 Linux 支持底线提高到 3.2，所以新 Go 核心超出 2.6.36 的官方支持范围。但 [Go 1.26.4 的 32 位 futex 实现](https://github.com/golang/go/blob/go1.26.4/src/runtime/os_linux32.go) 仍按内核版本选择新/旧 futex，[随机数实现](https://github.com/golang/go/blob/go1.26.4/src/crypto/internal/sysrand/rand_getrandom.go) 也允许 ENOSYS 后退回 urandom。本轮 `qemu-arm -r 2.6.36.4` 下两核心使用旧 futex 并建立监听；该参数只改变 uname，不模拟旧内核系统调用集合，因此只排除“见到新 futex 就认定必挂”的推断，不能当作旧内核验证通过。

HY2 的原始机制可对照 [Linux 2.6.36 TPROXY](https://github.com/torvalds/linux/blob/v2.6.36/net/netfilter/xt_TPROXY.c)、[2.6.37 TPROXY](https://github.com/torvalds/linux/blob/v2.6.37/net/netfilter/xt_TPROXY.c) 与 [HY2 v2.14.0 UDP TPROXY](https://github.com/apernet/hysteria/blob/app/v2.14.0/app/internal/tproxy/udp_linux.go)。[HY2 客户端](https://github.com/apernet/hysteria/blob/app/v2.14.0/core/client/client.go) 则明确在用户态设置 QUIC 拥塞控制，并在 fastOpen 时延后等待代理响应。外层 QUIC、内层 UDP、Linux TCP 的功能必须分开判断。

## 8. 验证范围与证据

- 本轮未重跑上轮全量回归；按新发现做定向验证。规则行为使用生产规则解释器，只有锁、socket 等本机机制使用真实 Linux；不是路由器内核的端到端测试。
- 根代理独立复跑了锁失效、UI 两项竞态、混合配置及 DNS/SS 编码故障注入；其他发现使用并行审计提供的完整脚本和输出。
- 原 5.3.6 安装包 SHA256 仍为 `e429b72885d5ac3d2aa6821c2afd758feb7f140620db52235f57fc8880a98851`。本轮只交付这份分析文档，未改版本或重打包。

定向证据位于本机临时目录，复现结果已在上文记录，脚本路径如下：

- `本地临时目录/merlin-lifecycle-lock-audit.py`
- `本地临时目录/merlin-lifecycle-ui-audit.cjs`
- `本地临时目录/merlin-lifecycle-config-audit.py`
- `本地临时目录/merlin-webtest-overlap-audit.py`
- `本地临时目录/merlin-restore-lifecycle-audit.py`
- `本地临时目录/merlin-core-update-lifecycle-audit.py`
- `本地临时目录/merlin-536-architecture-dns.py` 和 `merlin-536-architecture-dns-result.txt`
- `本地临时目录/merlin-536-ipv4-audit/routing_boundaries.py`、`routing_boundaries.txt`
- `本地临时目录/merlin-536-ipv4-audit/dns_hook_failure.py`、`dns_hook_failure.txt`
- `本地临时目录/merlin-runtime-audit/`：核心解包副本、构建信息与 syscall trace。
