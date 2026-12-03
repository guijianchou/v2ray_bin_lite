# Shadowsocks 5.4.1 全链路拆解与内核能力审计

> 这是当前实现的源码地图、运行链路说明与后续决策依据。文档版本 **5.4.1**，整理日期 **2026-12-02**。本次仅编写文档，不修改程序、配置、二进制、版本文件或构建产物。

## 1. 阅读入口与基线

| 项目 | 本文采用的基线 |
|---|---|
| 当前程序 | `shadowsocks/`，版本文件为 `5.4.1` |
| Git 提交 | `044ef42191e06298f0afb6458aa7f14e1adcd7ed` |
| 提交说明 | `Fix manual Xray startup, polish status IP/UDP badges and action log titles for 5.4.1` |
| 原始项目快照 | `Source/v2ray_bin-main/`，其插件版本文件为 `4.38.3`；它不是本项目 5.4.1，也不能由目录名推断为上游当前 HEAD |
| 目标平台 | Netgear R7000 / koolshare Merlin 380 / ARMv7 / Linux 2.6.36.4；安装脚本另检查 `armv7l` 与 X7.2 以上固件门槛 |
| 当前 Xray | `26.6.1`，程序报告 `7680237-dirty`、`go1.26.4 linux/arm` |
| Xray SHA-256 | `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| 最关注的组合 | VLESS + TCP/RAW + Reality + `xtls-rprx-vision` |
| 实机验证边界 | 本轮未连接用户路由器，未修改路由、防火墙或服务端；本机 QEMU 核验不能代替真实旧内核与远端握手 |

源码锚点：[版本文件](../shadowsocks/ss/version)、[分发清单](../shadowsocks/ss/binaries.list)、[二进制来源清单](../tools/binary-manifest.json)、[安装脚本](../shadowsocks/install.sh)。

为方便以后单独维护，每类链路有独立章节。按下面顺序阅读可以从点击按钮一直追到远端连接，再回到状态显示。

| 章节 | 解决的问题 |
|---|---|
| [01 UI、控制与生命周期](architecture-5.4.1/01-ui-control-lifecycle.md) | 页面初始化、导航、节点编辑、草稿、保存队列、DBus、请求标识、日志、快照、锁、启动/停止/WAN/NAT |
| [02 协议与核心](architecture-5.4.1/02-protocols-and-cores.md) | 每种节点字段如何进入 JSON/命令行，核心监听什么、TCP/UDP 如何封装、测试与实际运行差异 |
| [03 DNS、防火墙与 UDP](architecture-5.4.1/03-dns-firewall-udp.md) | 国内外判定、DNS 各方案、名单、ACL、NAT、TPROXY、策略路由、兜底与探针 |
| [04 运维、分发与验证](architecture-5.4.1/04-operations-and-verification.md) | 安装、迁移、备份、恢复、更新、定时任务、出口 IP、诊断、打包及测试边界 |
| [05 Source 对照与 Xray 能力决策](architecture-5.4.1/05-source-xray-capability-review.md) | 原始项目与本分支差异、allowInsecure 修改、Reality/证书区别、裁剪核心能力、可以补齐与建议放弃的功能 |
| [06 Xray 二进制核验记录](architecture-5.4.1/06-xray-binary-evidence.md) | 49 个配置探针、TLS 指纹正反实验、局部传输发包与 Vision UDP443 实验及其验证边界 |
| [07 源文件与函数索引](architecture-5.4.1/07-source-index.md) | 当前脚本/页面/资源/构建工具的责任、输入输出，以及主要函数的源码导航 |
| [08 问题复核与隔离复现](architecture-5.4.1/08-verified-findings.md) | 按当前普通 Vision 使用前提逐项复现、收窄影响，区分确定缺陷与可选补强 |
| [09 实机诊断补充](architecture-5.4.1/09-router-snapshot-review.md) | 结合用户提供的路由器快照解释 TPROXY 计数、DNS degraded、资源与日志；区分实机事实与尚未触发的修补点 |
| [10 最终推荐优化方向](architecture-5.4.1/10-final-recommendations.md) | 汇总 Source 对照、代码与实机证据，确定六项方向、适用条件、实施边界与验收；最终推荐以本章为准 |

旧的 `architecture-5.3.6.md` 与 `review-5.3.*.md` 保留为历史记录。历史测试结果、README 旧段落、原始项目宣传描述，不直接代表 5.4.1 的实际行为。最近 UI/UX 改动的作者信息不参与正确性判断；本文以当前调用链与可复核证据为准。

## 2. 全程序不是一个代理进程，而是六层协作

```mermaid
flowchart TD
    A[浏览器 ASP 页面与 JS/CSS] --> B[固件 applydb.cgi / DBus / 命令执行接口]
    B --> C[控制脚本 / 生命周期锁 / 稳定配置快照]
    C --> D[协议配置生成与核心进程]
    C --> E[DNS 配置 / ipset / iptables / RPDB]
    F[LAN 与路由器流量] --> E
    E --> D
    D --> G[远端代理节点与最终目标]
    D --> H[本机监听 / 进程 / 日志]
    E --> H
    H --> I[探针与运行时 DBus / NVRAM]
    I --> A
    J[规则 / 核心 / 安装包更新] --> C
```

### 2.1 UI 层

- 主页面 `Main_Ss_Content.asp` 负责节点、全局设定、访问控制、名单、维护操作、状态与日志。
- `Main_SsLocal_Content.asp` 是独立 SOCKS 服务控制页面；它不等价于透明代理主链。
- `ss-menu.js`、`shadowsocks.css`、`ss-tables.css`、Layer 资源负责交互和表现。
- 页面中可见值、正在编辑的草稿、已写入 DBus 的值、当前核心真正使用的值，可能处于不同阶段。
- UI 的提交完成、后台脚本完成、本地监听就绪、远端网络可用是四个不同的事件。

### 2.2 固件控制层

- `applydb.cgi`、`ssupload.cgi`、`/ss_status`、`/cmdRet_check.htm`、`base.sh` 等来自宿主固件。
- 仓库可以说明调用参数与使用方式，不能替这些外部组件证明服务端鉴权、原子写入或内部执行顺序。
- DBus 是配置与运行状态的共享存储，不是包含所有 CGI 写入者的全局数据库事务。
- NVRAM 中的国内/国外连通性文本与 DBus 中的出口地址、UDP 状态各有生产者。

### 2.3 控制脚本层

- `ssconfig.sh` 是主编排器。
- `ss_config.sh` 接网页动作、包装请求日志、调用主编排器。
- `ss_lifecycle.sh` 管理共享生命周期锁。
- `ss_config.sh` 核对请求 ID 和应用记录长度；`ss_config_snapshot.sh` 校验记录内容或稳定双读 DBus，再冻结配置。
- `ss_compat.sh` 提供 BusyBox/旧系统所需的通用实现。
- `ss_socket.sh` 将“有进程”提升为“指定进程确实拥有指定监听”的就绪判断。
- 主应用链仍会先清旧进程、再生成/验证新配置；并非旧配置持续在线直到新配置全部预检通过的切换事务。

### 2.4 DNS 与内核转发层

- `dnsmasq` 与可选 DNS 辅助进程产出地址和动态 ipset。
- `chnroute` 是大陆 IPv4 CIDR 集，不是实时地理定位服务。
- TCP 主要通过 `nat` REDIRECT 进入本地核心。
- UDP 主要通过 `mangle` TPROXY、mark 7、优先级 100 的策略规则、table 310 本地路由进入核心。
- FORWARD 守卫处理某些未被透明代理接走的流量；它不能处理已交给核心后被协议内部拒绝的流量。
- IPv6 没有与 IPv4 等价的透明代理闭环；当前部分 IPv6 防护不能被解释成 IPv6 分流支持。

### 2.5 核心与协议层

- Xray 承担 VMess、VLESS、Trojan、修改版 Trojan-Go、SS2022 等分支。
- `ss-redir` / `rss-redir` 承担普通 SS/SSR；simple-obfs 影响其传输能力。
- Naive、Hysteria2、AnyTLS 使用独立核心，各有独立配置、就绪与清理路径。
- “核心支持某协议”不代表当前表单能生成它；“表单能保存”也不代表组合能被核心接受。
- 当前包的 Xray 是第三方裁剪构建；官方同版本功能表只能作为对照，不能替代包内二进制核验。

### 2.6 观测与维护层

- HTTPing 连通性、HTTPS 出口 IP、本地 UDP 路径检查、DNS 查询检查、节点 Web 测试及诊断报告各回答不同问题。
- 核心在线更新和恢复配置各有自己的回滚流程；规则更新、安装整包、普通保存应用没有相同的事务边界。
- 软件包、规则、核心二进制是三条更新链；页面“检查更新”不直接安装程序。

## 3. 典型 VLESS + Reality + Vision 一次访问的完整轨迹

```mermaid
sequenceDiagram
    participant U as 用户/浏览器
    participant S as 控制脚本
    participant N as dnsmasq/ipset/iptables
    participant X as Xray
    participant R as 远端 Reality 节点
    U->>S: 保存节点与全局设置，请求应用
    S->>S: 锁、配置快照、归一化、清旧状态
    S->>N: 解析节点地址并准备绕行与 DNS
    S->>X: 生成 VLESS/Reality 出站和本地入站
    X-->>S: 核心 PID 与监听就绪
    S->>N: 建立 TCP/UDP 策略与守卫
    U->>N: 客户端 DNS 查询与新连接
    N->>X: TCP REDIRECT 或 UDP TPROXY
    X->>R: Reality 认证与 VLESS 请求
    R->>R: 连接最终目的地址或发送 UDP
    R-->>X: 回包
    X-->>U: 还原客户端会话
```

按实际依赖顺序拆开：

1. 节点的服务器地址是连接代理服务器用的地址；Reality 的 `serverName` 是握手参数，两者可以不同。
2. UUID、Reality 公钥/密码别名、shortId、fingerprint、flow 必须与该服务端要求匹配。
3. 节点域名先用于 bootstrap 与绕过代理环路；当前实现的 bootstrap 成功与核心最终重新解析域名并不总是完全共用同一次结果。
4. 客户端访问网站时，DNS 选择、域名名单写入 ipset、目标 IPv4 是否落入 `chnroute`、源设备 ACL、目标端口范围共同决定是否透明代理。
5. 进入 TCP/3333 后，Xray 从原连接还原目的地址，使用当前默认出站封装。
6. TCP/Reality/Vision 仍通过外层 TCP 连接承载；Vision 是 VLESS 的流控/数据处理机制，不是 UDP 外层传输。
7. 进入 UDP/3333 后，Xray 还原 UDP 目的地，按出站协议封装到代理连接内。
8. 普通 `xtls-rprx-vision` 会拒绝目的端口为 443 的 UDP；它并不拒绝所有 UDP。
9. `xtls-rprx-vision-udp443` 是客户端允许 UDP/443 的变体；核心在发送协议 flow 前去掉后缀。服务端仍需具备相应 VLESS UDP 转发能力，真实路径仍需测通。
10. QUIC 是常见的 UDP/443 应用。全局“仅 QUIC”选择器只改变哪些包进入 TPROXY，不会改写 Vision 的上述规则。
11. 被核心拒绝的 UDP 包不会返回 FORWARD 再由守卫重新决策；网页显示本地 UDP 规则有效也不意味着 QUIC 成功。
12. Reality 不使用普通 `tlsSettings.allowInsecure` 作为认证开关；TLS 的 2026-06-01 限制不能直接套到 Reality 上。

各环节的字段、函数、限制及失败表现见 [协议章](architecture-5.4.1/02-protocols-and-cores.md) 与 [内核能力章](architecture-5.4.1/05-source-xray-capability-review.md)。

## 4. 全链路目录：从入口追到输出

| 编号 | 触发入口 | 关键链 | 输出/可观察证据 | 详见 |
|---|---|---|---|---|
| C01 | 打开主页面 | 获取配置→构建节点/ACL/状态→绑定事件 | 页面状态与草稿基线 | 01 |
| C02 | 新增/编辑节点 | 协议字段可见性→校验→编码→队列提交 | `ssconf_basic_*_<id>` | 01、02 |
| C03 | 切换活动节点 | 节点数据→活动 `ss_basic_*`→保存应用 | 新配置/请求日志 | 01 |
| C04 | 修改全局设置 | 草稿→提交快照→确认→脚本 | 期望值与运行值 | 01 |
| C05 | 保存并应用 | CGI→`ss_config.sh`→生命周期锁→`apply_ss` | 核心、DNS、iptables、终态 | 01 |
| C06 | 停止 | 清旧代际→停进程/撤 DNS 配置→清规则→恢复 dnsmasq | disabled、旧探针失效 | 01、03 |
| C07 | WAN/NAT 重建 | 固件 hook→锁内快照/检查 enable→完整应用 | 重建核心、DNS 与防火墙 | 01、03 |
| C08 | 节点 bootstrap | 选 resolver→IPv4 校验/回退→节点绕行 | `/tmp/ss_host.conf` 等 | 03 |
| C09 | 客户端 DNS | UDP53 劫持或主动查询→dnsmasq→国内/国外后端 | DNS 响应与动态 ipset | 03 |
| C10 | 国内外路由判定 | 源设备 ACL、模式、名单及 chnroute/gfwlist 共同决策；具体链顺序见 03 | 直连或代理 | 03 |
| C11 | LAN TCP | PREROUTING→源 ACL/目标规则→REDIRECT3333 | 核心 TCP 会话 | 02、03 |
| C12 | 路由器 TCP | OUTPUT→router 集及绕行规则 | 系统 HTTP/更新等路径 | 03、04 |
| C13 | LAN UDP | 档位候选→模式/名单→TPROXY→RPDB→3333 | 核心 UDP 封装 | 02、03 |
| C14 | UDP 降级/关闭 | 不装或撤销接管→特定主模式 FORWARD 守卫 | 拒绝/直连/回落行为 | 03 |
| C15 | DNS 劫持启停 | 命名链→挂接→读回核验→失败回滚 | UDP53 DNAT 状态 | 03 |
| C16 | HTTP 连通性 | `/ss_status`→china/foreign 脚本→httping | NVRAM 文本 | 01、04 |
| C17 | 出口 IP | 当前代际→受控 SOCKS/直接 HTTPS→双端点比对 | 单条带 generation 的报告 | 04 |
| C18 | UDP 状态 | listener owner→链与策略→计数基线→DBus | 档位、结构、包数、时间 | 03 |
| C19 | 节点 Ping | 按节点地址 ICMP 采样→结果写回 | ping/loss，不测代理认证 | 04 |
| C20 | 节点 Web 测试 | 测试配置→临时核心/SOCKS→HTTP 探测→清理 | 测试延迟，不测 LAN TPROXY | 02、04 |
| C21 | 详细诊断 | 请求 token→采样进程/配置/路由→报告 | 带开始/完成标记的快照 | 04 |
| C22 | 备份/恢复 | 固件下载/上传→全文件预检→锁→导入/回滚 | 恢复后默认关闭 | 04 |
| C23 | 核心更新 | 下载→MD5/版本→锁→替换→重启/回滚 | 新核心与版本缓存 | 04 |
| C24 | 规则更新 | 下载三个规则→逐项 hash→替换→重启 | 新 gfwlist/chnroute/cdn | 04 |
| C25 | 包版本检查 | 浏览器请求仓库版本与 Release→提供下载 | 离线安装链接 | 04 |
| C26 | 离线安装/卸载 | 平台检查→停服务→迁移/替换/清理 | 软件中心注册与文件 | 04 |
| C27 | 定时重启/节点 IP 变化 | cron→解析→二次身份核验→重新应用 | 计划或触发式重启 | 04 |
| C28 | 本地构建/路由器重打包 | 明确分发清单→打包→校验 | 安装档案及校验信息 | 04 |
| C29 | 独立 SOCKS | Local 页面或 init.d→独立脚本→本地 SOCKS 服务 | 单独的显式代理入口 | 01、02、04 |
| C30 | 历史功能迁移 | 识别退役字段/节点→删除设置或拒绝运行 | 保留节点身份、不复活退役组件 | 02、04、05 |
| C31 | 清除节点测试结果 | Web 测试共享锁/token→删除结果键；Ping 另有清除脚本 | 完成/忙碌/失败标记或移除 ping 字段 | 04 |

## 5. 必须分开的几个概念

### 5.1 “国内/国外 IP”有两种含义

**转发判定**使用 `chnroute`、名单、DNS 派生集合与 ACL。它判断此目标在当前策略中走哪条路。它既不查询页面上那两个出口 IP，也不要求每个海外网站都显示不同国家。

**状态显示**通过国内站点直接请求获取直连出口，通过当前代理 SOCKS 请求 Cloudflare 获取代理出口。国外栏的含义是“通过当前代理探测到的出口”，代码没有要求 `loc != CN`。两栏相同可能是同出口或链路配置问题，需要结合实际路径核查，不能仅靠颜色判断 IP 归属。

### 5.2 “UDP 同步”不是协议转换器

它同步的是设备/目标的策略选择，并按档位收窄 UDP 候选。它不会把所有 TCP 协议自动变成可用 UDP，不会修复 Reality/flow 不匹配，也不会为 Naive、AnyTLS、Hysteria2 自动增加适配当前旧内核的 UDP 透明入站。

### 5.3 “支持 Reality”不是“任意传输 + Vision 都有效”

TCP/RAW + Reality + Vision 是重点路径。Reality 支持的底层传输集合、裁剪核心实际编译的模块、Vision 对连接类型的要求，需要分别判断。WS + Reality 会被核心拒绝；gRPC + Reality 即使配置可解析，也不能由此推导 Vision 在该组合下的 TCP 会话可运行。

### 5.4 “校验成功”不是“服务端成功”

| 证据 | 能证明 | 不能证明 |
|---|---|---|
| UI 字段校验 | 满足页面现有校验规则 | 所有内核组合都有效 |
| `xray run -test` | 配置装载与部分组件构建通过 | 远端证书/Reality 认证、实际传输、吞吐 |
| PID 与监听归属 | 本地进程拥有端口 | 该节点可出网 |
| UDP 计数增加 | 本机匹配到被统计规则的包 | 远端成功发出/收到响应 |
| HTTPing 成功 | 指定 HTTP 目标在当时可达 | 任何站点和任何 UDP 应用都正常 |
| SOCKS 出口 IP 成功 | 这次受控代理 HTTP 请求有出口 | LAN ACL、TPROXY 和全部目的端口都正常 |
| 本机 TLS 对照实验 | 被测证书策略在此二进制上有实际作用 | Reality 握手与真实服务端业务 |

## 6. 5.4.1 当前重点与后续阅读方向

本版本已经修复手动 Xray 生成器关闭 sniffing 时误返回失败、Vision/Mux 提示混入 JSON 标准输出的问题；不能把之前审计发现继续列为未修复缺陷。回归位置可见 [协议测试](../tests/test_protocol_support.py)。

本轮文档保留以下值得后续处理的方向，具体条件与证据在各章展开：

1. 普通 Vision 接管后拒绝 UDP/443 属于当前协议行为，UI 已有提示；不列为必须修复的转发故障。是否提前拒绝以改善回退速度，需要实机证据。
2. UI/生成器/核心的协议组合校验需要统一，尤其 WS+Reality、Vision+非直接 TLS/Reality 传输。
3. 自定义 JSON 主运行与 Web 测试对顶层字段的保留策略不同。
4. 节点 bootstrap 回退结果与 Xray 后续解析应建立一致的地址与解析器契约。
5. UDP 探针的发布需要与生命周期代际对齐，状态查询成本也需要在真机上测量。
6. 旧连接的 `ESTABLISHED` 行为、IPv6 与加速旁路不能由新建规则的静态检查覆盖。
7. TLS pin、Reality 新字段、XHTTP 等能力应按这份裁剪二进制的真实结果分别决策。
8. 内核更新需要固定来源、完整哈希与能力回归；保留 allowInsecure 只是其中一个补丁，不是所有兼容性的保证。
9. 路由器 `ss_pack.sh` 的资源复制名单没有覆盖页面依赖的 `ss-tables.css`；本地构建路径与重打包路径需要单独验收。
10. 优化顺序应先保证配置与运行语义一致，再在 R7000 上测量 CPU、内存、连接数和断流情况，最后决定参数调整。

这些条目是审计与设计输入。后续 [08 复核章](architecture-5.4.1/08-verified-findings.md) 已增加隔离反例，明确节点 DNS、组合校验、自定义 JSON 和 UDP 观测的实际影响，并收窄重启竞态结论。[10 最终建议](architecture-5.4.1/10-final-recommendations.md) 结合 Source 与实机补充收敛了修补范围。本次没有执行修复，也没有把本机检查包装成路由器实测结论。
