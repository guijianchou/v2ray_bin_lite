# 5.3.5 协议、特性、UDP 链路与名单预解析审计

审计日期：2026-12-01。以下为 5.3.5 的历史审计结果；F01–F18 后续处理见 [5.3.6 修复记录](review-5.3.6.md)。

对象为当前 `shadowsocks/`，参照 `Source/v2ray_bin-main/shadowsocks/`。本轮未修改发布源码、测试、版本、二进制或安装包。已退役的订阅、独立批量链接面板、负载均衡、加速组件、Xray 聚合不恢复。Hysteria2 保存时强制关闭“同步 UDP 与 TCP”的要求继续保留。

结论：保留协议的主要链路存在，但不能认定全部选项完整可用。本轮确认下面 18 组问题，其中有 Source 继承缺陷、现有增强逻辑的遗漏，以及 5.3.5 主表单保存基线的一项新回归。Source 只作为对照，不能用“原项目也这样”代替兼容性验证。

## 1. 协议与附加特性

### F01 · P1 · AnyTLS 实际未验证服务端证书

- 位置：[ssconfig.sh:2485](../shadowsocks/ss/ssconfig.sh#L2485)、[ss_webtest.sh:1212](../shadowsocks/scripts/ss_webtest.sh#L1212)。
- UI 显示“允许不安全”，但正式启动与测速均不消费该字段。包内 AnyTLS v0.0.13 的帮助也没有对应校验开关。
- 真实 ARM 核心经 QEMU 连接本地自签 TLS 服务，两次都完成握手并发送 64 字节应用数据。未勾选“允许不安全”并不能获得用户预期的证书验证。
- 继承 Source；两处 AnyTLS 二进制相同。修复需要支持证书验证的核心实现并正确传递设置，单改 UI 文案不足以补上验证。

### F02 · P1 · HTTP/2、旧 mKCP 模板与 Xray 26.6.1 不兼容

- 位置：[ssconfig.sh:1425](../shadowsocks/ss/ssconfig.sh#L1425)、[ssconfig.sh:1451](../shadowsocks/ss/ssconfig.sh#L1451)；UI 仍提供这些传输。
- 生产生成器生成的 VMess/VLESS × h2/kcp 共四份配置，实际 ARM Xray 均返回 exit 23。h2 报旧 HTTP transport 已移除；kcp 报旧 header/seed 已迁移至 finalmask。
- Source 的模板和分发核心也不配套，不能通过重新复制相同二进制解决。需核对服务端能力后迁移配置，或明确拒绝不再支持的组合，不能假设旧 h2 可无条件转换成 XHTTP 后仍连接旧服务器。

### F03 · P2 · VMess 页面允许选择无法生成的 REALITY

- 位置：[Main_Ss_Content.asp:5071](../shadowsocks/webs/Main_Ss_Content.asp#L5071)、[ssconfig.sh:1542](../shadowsocks/ss/ssconfig.sh#L1542)。
- VMess 可选 REALITY，但对应分支未生成 `realitySettings`；真实核心返回 exit 23 / `REALITY: Empty realitySettings`。VLESS REALITY 配置通过。
- 继承 Source；应按协议限制 UI 和后端校验。

### F04 · P2 · Fragment 开关未接入实际出站

- 位置：[ssconfig.sh:1468](../shadowsocks/ss/ssconfig.sh#L1468)、[ssconfig.sh:1599](../shadowsocks/ss/ssconfig.sh#L1599)、[ssconfig.sh:1761](../shadowsocks/ss/ssconfig.sh#L1761)。
- VMess 开启后没有 fragment 出站；VLESS/Trojan 虽追加了该出站，完整 JSON 没有 routing、dialerProxy 或 proxySettings 将实际拨号引入它。核心配置能通过，但流量继续走首个普通出站。
- 已检查实际生产生成的完整 JSON。继承 Source。

### F05 · P2 · Naive 凭据未转义，可生成非法 JSON

- 位置：[ssconfig.sh:1895](../shadowsocks/ss/ssconfig.sh#L1895)、[ss_webtest.sh:681](../shadowsocks/scripts/ss_webtest.sh#L681)。
- 密码 `pass"word` 经过生产生成器后，正式 redir、SOCKS 和测速配置全部无法解析 JSON；用户名/密码直接拼入字符串。
- 继承 Source。修复需使用 JSON 编码，同时检查 URL 用户信息编码；本轮确定复现的是 JSON 转义失败。

### F06 · P2 · 独立 Socks5 页的插件选项不能正确启动

- 位置：[ss_socks5.sh:23](../shadowsocks/scripts/ss_socks5.sh#L23)、[ss_socks5.sh:48](../shadowsocks/scripts/ss_socks5.sh#L48)。
- 页面 `Main_SsLocal_Content.asp` 保留直接访问和提交，只是隐藏导航。simple-obfs 判断误读主节点字段，且多个插件参数被整体双引号包装成一个 argv；v2ray-plugin 仍可选，但分发清单没有该文件。
- 抽取真实启动函数后捕获 argv：simple-obfs 可变成空参数，或单一字符串 `--plugin obfs-local --plugin-opts ...`。继承 Source；普通无插件路径与这里的问题区分处理。

## 2. 节点管理与测速

### F07 · P1 · 测速沿用前一节点的协议、地址和插件状态

- 位置：[ss_webtest.sh:1092](../shadowsocks/scripts/ss_webtest.sh#L1092)、[ss_webtest.sh:1100](../shadowsocks/scripts/ss_webtest.sh#L1100)、[ss_webtest.sh:1113](../shadowsocks/scripts/ss_webtest.sh#L1113)。
- 连续测试 SS2022 → HY2 → AnyTLS → Naive → VMess，生产调度函数五次全部进入 `create_ss2022_json`，因为 SS2022 标记未对所有节点重新初始化。
- 首个普通 SS IP 节点生成 `<-s><-p>`；域名节点之后的 IP 节点使用前一节点解析地址。普通 SS 还可能继承前一节点的 obfs 参数。
- 均继承 Source。测速结果可能代表错误节点，不能据此判断真实节点失效。应每节点创建独立测试上下文，而非只零散清变量。

### F08 · P2 · 测速配置与正式运行配置不一致

- 位置：[ss_webtest.sh:1127](../shadowsocks/scripts/ss_webtest.sh#L1127)、[ss_webtest.sh:300](../shadowsocks/scripts/ss_webtest.sh#L300)。
- SSR 正式配置有 `protocol_param`，测速 JSON 丢失它。需要此认证参数的节点可能正常运行却测速失败。
- WS 多 Host 的正式路径已取首 Host，测速仍将 `one.example,two.example` 同时作为 Host/SNI，并有动态赋值 `command not found`。
- SSR 问题继承 Source；WS 是旧问题只在正式路径修过、测速未同步。应让正式启动和测速共用同一协议字段生成逻辑，仅替换监听端口。

### F09 · P1 · 取消编辑 A 后的 VMess 文本会改写节点 B

- 位置：[Main_Ss_Content.asp:2894](../shadowsocks/webs/Main_Ss_Content.asp#L2894)、[Main_Ss_Content.asp:3022](../shadowsocks/webs/Main_Ss_Content.asp#L3022)。
- 复现：编辑 A，勾选 JSON、贴 VMess 链接，取消，再编辑普通 VLESS B，直接保存。B 的 JSON 开关显示关闭，提交却将 B 的服务器、端口、UUID、协议和传输改为 A 的 VMess 内容。
- 编辑器没有在无 JSON 的节点上清空旧文本，保存也未检查 JSON 开关。生产 JS 请求 payload 已确认。继承 Source。

### F10 · P1 · 主表单 VMess 输入导致活动配置与节点记录分离

- 位置：[Main_Ss_Content.asp:860](../shadowsocks/webs/Main_Ss_Content.asp#L860)、[Main_Ss_Content.asp:934](../shadowsocks/webs/Main_Ss_Content.asp#L934)。
- VMess 解析先写新值，随后节点通用循环又从旧 DOM 覆盖节点字段。实际提交新 `ss_basic_*`，但节点服务器等被差量过滤而保留旧值；节点 JSON 开关还被重新写成 1。
- 再选该节点就恢复旧地址/协议。真实 JS 已复现。继承 Source。
- 这里的 VMess 是现存 JSON 文本框明示支持的单节点兼容输入，与已删除的独立批量订阅/链接面板不同；修复不涉及恢复退役功能。

### F11 · P2 · TCP HTTP 节点打开编辑框即清空 Host

- 位置：[Main_Ss_Content.asp:1918](../shadowsocks/webs/Main_Ss_Content.asp#L1918)、[Main_Ss_Content.asp:2934](../shadowsocks/webs/Main_Ss_Content.asp#L2934)。
- 加载节点后调用传输切换函数，清掉已加载的 Host/path。不修改直接保存也提交空 Host，而后端确实使用 Host 生成 HTTP 请求头。
- 生产 JS 已复现；继承 Source。path 当前后端固定 `/`，本项明确的功能影响以 Host 丢失为准。

### F12 · P2 · 新回归：规则更新错误推进节点保存基线

- 位置：[Main_Ss_Content.asp:1062](../shadowsocks/webs/Main_Ss_Content.asp#L1062)、[Main_Ss_Content.asp:3236](../shadowsocks/webs/Main_Ss_Content.asp#L3236)。
- 主面板修改服务器未保存 → 点击更新规则成功 → 打开当前节点编辑器、不修改保存，主面板草稿被旧服务器覆盖。
- `push_data()` 将所有成功请求视为节点保存，规则更新其实没有提交节点字段。真实 JS 显示 baseline 先变成未保存草稿，随后合并把草稿丢掉。
- 这是 5.3.5 新增基线逻辑的问题，应只在确实保存该节点成功时推进基线。

## 3. QUIC / Game 与策略路由

### F13 · P2 · 新增高优先级源策略路由会抢走 UDP，探针仍报就绪

- 位置：[ssconfig.sh:2597](../shadowsocks/ss/ssconfig.sh#L2597)、[ssconfig.sh:2630](../shadowsocks/ss/ssconfig.sh#L2630)、[udp.sh:50](../shadowsocks/ss/cru/udp.sh#L50)。
- 插件启动后，其它 VPN/访客网组件添加 `priority 100 from 192.168.1.0/24 lookup 100`，真实 Linux 路由查询由 `local dev lo table 310 mark 7` 改为经 table100 外发。
- 当前检测只扫描 fwmark/table310 冲突，源地址规则不被识别，生产探针仍返回 `PROBE=ok`。
- 已在隔离网络命名空间调用生产路由函数复现，未改宿主机路由。预先存在的相同规则未复现此故障，因为自动分配优先级可能排在它前面；不能把触发条件泛化。

### F14 · P2 · 当前模式链清空后，其他链掩盖探针故障

- 位置：[udp.sh:92](../shadowsocks/ss/cru/udp.sh#L92)。
- 主模式 CHN、QUIC+Game 下清空 `SHADOWSOCKS_CHN`，Game/7777 不再命中 TPROXY。其他四条预建模式链还在，探针仍报就绪。
- 生产生成规则配合规则解释器确认 Game 路径为 RETURN，filter guard 也 RETURN，可静默直连；QUIC 通常仍被主 CHN guard 拦截并回退 TCP。
- 应按当前主模式、逐主机 ACL、端口范围检查所需跳转路径，不能只检查“剩余规则都合法”。本项没有做真实内核防火墙端到端测试。

### 当前实际链路与支持边界

```mermaid
flowchart LR
    A[LAN br+ IPv4 UDP] --> B[PREROUTING 档位入口]
    B --> C[SHADOWSOCKS: DNS53和白名单返回]
    C --> D[按源主机和目标端口匹配 ACL]
    D --> E[模式链: 档位与黑白名单/地区分流]
    E --> F[TPROXY UDP3333, mark 7]
    F --> G[策略规则与 table310 本地路由]
    G --> H[核心 UDP 入站]
    H --> I[节点服务端与目标]
    E --> J[未接管流量进入 FORWARD]
    J --> K[主 CHN 模式的 TCP/QUIC 兜底]
```

| 档位 | 当前实际行为 |
|---|---|
| 关闭 `0` | 普通主机 UDP 直连；SS-libev 游戏模式主机仍可走 GAM 全量 UDP |
| QUIC `2` | UDP/443，以及黑名单目标全部 UDP 端口；不是检查 QUIC 报文内容 |
| QUIC+Game `3` | QUIC 档加合法 Game 端口，仍服从 ACL、模式与地区分流；非法端口降回 QUIC |
| 全量 `1` | 全部 UDP 进入按主机、默认模式与地区分流的决策 |

白名单优先于黑名单，UDP/53 提前返回。Game 端口受 15 个 multiport 槽位限制，范围占两个槽位。这里的“Game 端口档”与旧“主模式游戏/ACL 游戏模式”不同：旧游戏模式仅 SS-libev，其他协议运行时回退 CHN；Game 端口档可用于具备 UDP 入站能力的其他支持协议。

透明 UDP 只覆盖 LAN `br+` 的 IPv4 入站。路由器自身 OUTPUT 目前仅有 TCP NAT，不接管本机 UDP；IPv6 没有透明代理。主 CHN 模式的 IPv4 guard 拦截应代理的 TCP、UDP/443 和黑名单 UDP，其他普通 UDP 在接管失败时仍可能直连。状态探针只验证部分本地条件，不验证节点服务端是否支持 UDP、远端应答或游戏会话稳定性。

## 4. 黑白名单预解析与 DNS

### F15 · P2 · 预解析串行阻塞代理规则加载，没有统一耗时上限

- 位置：[ssconfig.sh:2962](../shadowsocks/ss/ssconfig.sh#L2962)、[ssconfig.sh:3013](../shadowsocks/ss/ssconfig.sh#L3013)、[ssconfig.sh:3631](../shadowsocks/ss/ssconfig.sh#L3631)。
- 每个域名先等 `nslookup`，无显式超时；没有结果才执行 `resolveip -t 2`。白、黑名单按顺序逐个等待，重复项重复查询，无结果缓存、并发或整轮预算。
- `add_white_black_ip` 完成之后才调用 `apply_nat_rules`，因此查询等待表现为保存/启动卡在这些日志，期间代理规则尚未安装。
- 抽取真实函数，给每次主查询/备用查询分别注入 150/50ms 延迟：8 项耗时约 1.76 秒，8 次主查询+8 次备用查询，重复域名查询两次。这是模拟耗时，不是 R7000 实测时间。
- Source 没有这段主动预解析，这是现有增强逻辑的问题。具体现场哪个域名或上游慢，尚未获取实机计时。

### F16 · P2 · 预解析上游不遵循正式黑白名单 DNS 方向

- 位置：[ssconfig.sh:3009](../shadowsocks/ss/ssconfig.sh#L3009)，对照 [ssconfig.sh:929](../shadowsocks/ss/ssconfig.sh#L929)、[ssconfig.sh:959](../shadowsocks/ss/ssconfig.sh#L959)。
- 预解析白、黑名单统一用国内 CDN DNS，SmartDNS 被替换成 223.5.5.5。正式逻辑在普通模式下让黑名单走国外 DNS；回国模式让白名单走国外直连 DNS。
- 实际函数记录确认 mode2 和 mode6 的白、黑域名全部发往同一个国内 DNS。可能写入污染地址或与客户端所用 CDN 不同的地址，增加等待且无法可靠覆盖预期目标。
- 本地测试证明的是上游选择错误；没有宣称某个真实 DNS 当前正在污染。应统一预解析与正式解析策略。

### F17 · P1 · SmartDNS 自定义白名单指回 dnsmasq 自身

- 位置：[ssconfig.sh:931](../shadowsocks/ss/ssconfig.sh#L931)。
- 国内 DNS 选择 SmartDNS 时，CDN=127.0.0.1，正确端口为 5335；自定义白名单仍写死 `#53`。
- 实际生产生成器输出：`server=/.white.example/127.0.0.1#53`；同一份文件的内置 apple.com 则正确为 `#5335`。自定义白名单 DNS 指回本机 dnsmasq，不能到达选定 SmartDNS 上游，可能拒绝/超时。
- Source 也有这处写死端口，当前其它位置的 SmartDNS 修复未覆盖它。不能把此项简单当成公共 DNS 慢。

### F18 · P2 · 节点 IP 定时检查把查询失败当成地址变化

- 位置：[ss_reboot_job.sh:99](../shadowsocks/scripts/ss_reboot_job.sh#L99)、[ss_reboot_job.sh:111](../shadowsocks/scripts/ss_reboot_job.sh#L111)。
- 管道只看到末尾 awk 的退出码；查询失败得到空 NEW_IP 后，仍覆盖旧地址并触发重启。
- 实际函数模拟 nslookup 失败，`address=/node.example/203.0.113.7` 被写成 `address=/node.example/`，随后调用重启；下一轮因为旧地址为空而不能继续正常监控。
- 继承 Source。应只在获得有效地址并确认变化后替换记录；失败保留旧值并记录状态。

### 预解析性能改进建议

1. 按行清理注释、验证并归一化域名、去重；避免重复域名放大查询次数。
2. 先修 DNS 上游方向和 SmartDNS 端口，再做性能优化，否则只会更快地填入不一致结果。
3. 每次查询设明确截止时间，小并发（例如 2–4 个）加整轮预算；避免 R7000 同时启动大量解析进程。
4. 使用仍有效的缓存恢复初始名单；慢查询可放到有总预算的后续阶段。后台任务必须绑定本次启动标识，停止或切换节点后不得向新一轮集合写入旧结果。
5. 结果批量写入 ipset，记录域名数量、成功/失败、缓存命中和最慢项耗时，便于现场定位。

预解析只能覆盖实际查询到的 A 记录，无法保证任意子域、不同客户端 DoH 结果、后续 CDN 变化或 IPv6 都命中；不应继续把它描述成无条件“确保域名可靠直连”。

## 5. 保留协议支持矩阵

“配置通过”仅指真实包内 ARM 核心接受生成配置，不代表已经完成真实节点握手或 R7000 透明代理测试。

| 协议 | 实际运行核心 | 本轮结论 | 透明 UDP |
|---|---|---|---|
| SS | ss-redir / ss-local | 主链路保留；测速地址/插件状态有 F07 | 支持；simple-obfs 选项开启时当前策略禁用 |
| SSR | rss-redir / rss-local | 主链路保留；测速认证参数遗漏 F08 | 支持，仍取决于服务端 |
| SS2022 | Xray | ARM 配置检查通过；批量测速污染后续节点 | 支持 |
| VMess | Xray | TCP/WS/gRPC 配置通过；h2、旧 kcp、REALITY 失败 | 支持的有效配置可用 |
| VLESS | Xray | TCP/WS/gRPC/REALITY 配置通过；h2、旧 kcp 失败 | 支持的有效配置可用 |
| Trojan | Xray | TCP+TLS 配置通过；Fragment 无效 | 支持 |
| Trojan-Go | 当前定制 Xray | TCP、WS+trojanGoMux 配置通过；不是启动独立 trojan-go 程序 | 支持 |
| Hysteria2 | hysteria v2.14.0 | 独立配置、正式启动和单节点测速路径保留；受 F07 批量调度影响 | 按要求保持禁用 |
| AnyTLS | anytls v0.0.13 | SOCKS/TCP NAT 路径保留；证书验证 F01 | 当前未配置 |
| Naive | naive | redir/SOCKS 路径保留；凭据转义 F05 | 当前未配置 |

## 6. 验证证据与修复顺序

- 真实 Xray 配置检查 19 组：14 组通过、5 组失败；失败分别为 VMess/VLESS 的 h2/kcp 和 VMess REALITY。
- AnyTLS 使用包内 ARM 核心和本地自签 TLS 服务验证，不访问真实代理节点。
- UI 使用当前生产 JS、DOM 和请求模拟，直接检查提交 payload；根代理独立复跑确认四项。
- 策略路由使用隔离 Linux 网络命名空间；模式链检查使用生产生成规则和规则解释器。
- DNS/测速使用抽取的生产函数，替换外部命令以记录选择和失败行为。本轮没有重跑此前 168 项完整回归，也没有把上轮通过数量当作本轮新增覆盖。

持久证据（位于仓库之外）：

- Xray 矩阵与测速派发（本地审计文件：`merlin-protocol-audit-result.txt`）
- AnyTLS 自签证书（本地审计文件：`merlin-anytls-audit-result.txt`）
- 测速参数与 Naive 配置（本地审计文件：`merlin-webtest-audit-result.txt`）
- UI 可复跑脚本（本地审计文件：`merlin-full-ui-review/ui-feature-payloads.cjs`）
- 真实策略路由输出（本地审计文件：`merlin-udp-audit-nh0e3ymu/policy_route_repro.txt`）
- 当前模式链缺失输出（本地审计文件：`merlin-udp-audit-nh0e3ymu/mode_chain_repro.txt`）

建议先修节点数据污染/新回归、核心配置兼容性和 AnyTLS 证书行为；随后统一测速上下文与生成逻辑，修复 DNS 正确性和预解析耗时；再补齐 UDP 实际路由优先级与当前链可达性检查。所有修复完成后再扩大实机协议矩阵验证。当前 5.3.5 安装包并未包含这些新发现问题的修复。
