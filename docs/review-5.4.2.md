# Shadowsocks 5.4.2 链路与修复复核

> 日期：2026-12-02。只做代码审阅、Source 对照和隔离验证，未修程序。重点使用方式：VLESS + TCP/RAW + Reality + 普通 `xtls-rprx-vision`；不建议借本次修补更换 flow。

## 1. 结论、基线与验证边界

**5.4.2 对上轮六项建议做了实质修补，主要反例已经修复；仍有五项具体缺口，以及一项 UDP 重建期间的暂态显示问题。** 不应把这一版评价为只改文案，也不能把 README 中的“已修复”扩大成所有分支和并发时序均已覆盖。

| 基线 | 本轮采用的内容 |
|---|---|
| 当前版本 | `shadowsocks/ss/version` 为 `5.4.2` |
| 当前提交 | `ec4b165a818509c044bf6d7b7255cb9160b0f5fe` |
| 比较基线 | `044ef42191e06298f0afb6458aa7f14e1adcd7ed`，5.4.1；其后 `0876711` 提交的是此前审计文档 |
| Source | 本地 `Source/v2ray_bin-main`，插件版本 `4.38.3`；不是推定的上游最新版本 |
| 包内 Xray | `26.6.1 / 7680237-dirty / go1.26.4 linux/arm` |
| Xray 内容身份 | 当前包、Source 插件包、Source v26.6.1 归档 SHA-256 均为 `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| 平台 | R7000 / Merlin 380 / Linux 2.6.36.4；本轮没有连接路由器，没有执行远端 Reality 握手验收 |

审计开始时 5.4.2 尚未提交，期间外部操作将它提交为上述版本。本轮记录的 129 个程序、测试、工具及 README 文件哈希未变化，验证结果仍对应最终提交；本审计没有执行 Git 提交或修改暂存区。

旧 [5.4.1 总览](architecture-5.4.1.md) 和 [最终建议](architecture-5.4.1/10-final-recommendations.md) 是历史基线；其指向工作区的源文件行号可能因 5.4.2 变动而偏移。查当前实现以本报告的锚点为准，查旧实现以对应 Git 提交为准。

### 1.1 上轮问题关闭情况

| 原编号/方向 | 5.4.2 结论 | 核验结果与边界 |
|---|---|---|
| F01 节点 DNS 回退未贯通 | **启动路径原反例已修；运行中轮换仍未完整** | 成功 resolver 和全部有效 A 纳入配置/绕行；定时任务的“旧 IP 仍存在”分支跳过刷新，见 R1 |
| F02 组合校验、隐藏 flow | **主要反例已修** | WS+Reality 被生成器拒绝；不适用的旧 Vision 被剥离；正确 TCP/Reality/Vision 保留且核心测试通过。新增隐藏 Mux 值问题见 R4 |
| F03 自定义 JSON 测速与主运行不同 | **原反例已修** | 两边采用 outbounds-only，已做真实本机 HTTP 正反对照；不再承诺保留任意顶层字段 |
| F04 UDP 读错变零 | **原反例已修** | 失败为 unknown，保留有效基线；恢复同计数无假增量，Game 读错不触发假告警 |
| F05 停机后旧 UDP 探针晚写 | **正常 flock 路径原反例已修** | 两进程真实锁实验确认旧写被阻断；重建期间 UI 仍显示旧样本，见 R6 |
| F06 重打包缺 CSS | **已修** | `ss_pack.sh` 已纳入 `ss-tables.css`，资源依赖回归通过 |
| H01 停机前预检与恢复 | **部分完成** | Xray 候选生成和核心测试已前置；DNS、启动、规则失败仍无完整旧代理回滚；运行身份显示未跟进，见 R3 |
| H02 核心身份缓存 | **原反例已修** | 签名改为配置 MD5+核心内容 MD5；更新/回滚/安装失效。它是缓存身份判断，不是来源签名 |
| DNS 检测时间与复测 | **已增加，有新竞态** | 时间/来源、限时复测有效；空 generation 可绕过完整代际保护，见 R2 |
| 诊断真实组件/日志语义 | **明显改善** | 不再无条件打印退役组件；出站脱敏摘要、环境变量、日志缺失/空文件已覆盖；仍未证明配置文件就是该 PID 的加载内容 |

## 2. 本版代码职责拆分

| 文件 | 改动承担的责任 | 审计重点 |
|---|---|---|
| [Main_Ss_Content.asp](../shadowsocks/webs/Main_Ss_Content.asp#L819) | 组合能力、字段清理、DNS 时间、UDP unknown、自定义 JSON 说明 | 隐藏字段是否影响保存，是否区分保存意图与运行实例，密码是否被静默改写 |
| [ss_xray_config.sh](../shadowsocks/scripts/ss_xray_config.sh#L24) | 字段整理、协议生成、flow/Mux 规则、受控入站、自定义出站提取 | 表单与后端一致性、实际启用参数的检查、核心接受情况 |
| [ssconfig.sh](../shadowsocks/ss/ssconfig.sh#L406) | 主进程清理、DNS 结果接线、候选预检、缓存、UDP 发布协议、启停编排 | 预检发生的位置、副作用、失败后的旧实例与配置状态、锁顺序 |
| [ss_dns.sh](../shadowsocks/scripts/ss_dns.sh#L109) | 返回完整 bootstrap 结果、记录实际 DNS、启动查询/复测 | 解析结果贯通、完整代际身份、查询与发布时序 |
| [ss_reboot_job.sh](../shadowsocks/scripts/ss_reboot_job.sh#L116) | 节点 IP 定时检查、回退解析、DNS-only 刷新 | 地址集合变化、解析器变化、早退分支与锁内身份核验 |
| [ss_socket.sh](../shadowsocks/scripts/ss_socket.sh#L28) | 监听 inode 查找、fd 匹配、UDP owner 缓存 | PID/starttime、监听地址、旧两字段文件兼容、缓存重新验证 |
| [ss/cru/udp.sh](../shadowsocks/ss/cru/udp.sh#L35) | 探针快照、短发布锁、token、有效计数、DNS 恢复触发 | 失败不变零，旧结果不晚写；旧结果是否仍被前端消费 |
| [ss_proc_status.sh](../shadowsocks/scripts/ss_proc_status.sh#L137) | 安装组件检查、实时 DNS 复测、核心摘要、内存环境、日志说明 | “当前”的含义、凭据脱敏、采样耗时与真实实例身份 |
| [ss_webtest.sh](../shadowsocks/scripts/ss_webtest.sh#L250) | 自定义 outbounds-only 与测速内存参数 | 主/测的有效出站行为一致、并发核心不被主启停误杀 |
| [ss_v2ray_xray.sh](../shadowsocks/scripts/ss_v2ray_xray.sh#L46) | 核心更新/回滚时失效预检缓存 | 替换前后内容身份与缓存一致 |
| [ss_pack.sh](../shadowsocks/scripts/ss_pack.sh#L53)、[install.sh](../shadowsocks/install.sh#L142)、[uninstall.sh](../shadowsocks/uninstall.sh#L65) | CSS 分发、升级缓存清理、新运行键/临时文件清理 | 路由器重打包与本地 builder 分别验收 |
| [test_542_hardening.py](../tests/test_542_hardening.py)、其余修改测试 | 14 项本版加固回归和已有用例适配 | 主要修补有行为测试；本报告新增边界并未由既有测试覆盖 |

`tools/build_package.py` 的本版变更为版本示例；本轮只执行 `verify`，没有执行会同步二进制/写归档的 `build` 或 `sync`。

## 3. 从保存到真实转发的 5.4.2 链路

### 3.1 表单、保存、快照和候选检查

```mermaid
flowchart TD
    A[主表单或节点编辑] --> B[组合校验和有效字段整理]
    B --> C[保存队列 / DBus 写入候选配置]
    C --> D[ss_config 请求日志与操作身份]
    D --> E[生命周期锁 / 稳定配置快照]
    E --> F[Xray 候选 JSON 与核心测试]
    F -->|失败| G[返回失败 保留旧核心与规则]
    F -->|成功| H[失效旧代际 停旧进程 撤旧配置]
    H --> I[节点解析 / ipset / DNS / 正式核心配置]
    I --> J[核心与监听归属就绪]
    J --> K[DNS重载 / TCP与UDP规则 / UDP同步探针]
    K --> L[发布revision和generation / 后台出口IP与DNS查询]
    G --> M[仍需处理已保存候选与实际运行身份差异]
```

当前普通 VLESS 表单通过 [readXrayForm](../shadowsocks/webs/Main_Ss_Content.asp#L851) 清理 server、port、UUID、Reality 字段，并按有效传输决定 flow。WS+Reality、TCP HTTP+Reality、错误 shortId 等会被拦截；后台 [ss_xray_outbounds](../shadowsocks/scripts/ss_xray_config.sh#L44) 再检查，避免绕过 UI。

[ss_precheck_candidate_config](../shadowsocks/ss/ssconfig.sh#L3478) 在 [apply_ss](../shadowsocks/ss/ssconfig.sh#L3512) 停旧前生成候选；手动、custom、Trojan、Trojan-Go、SS2022 都进入测试。测试通过不启动候选监听，因此没有通过抢占 3333 来预检。实际配置生成后仍调用相同校验函数，相同配置和核心可复用结果。

Source [1841](../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1841) 是生成末尾测试，且 [3020](../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L3020) 早已停旧；5.4.1 手动路径又少了末尾测试。5.4.2 同时补覆盖并前置，属于真实加强。

保护范围仍是配置与核心构建检查。DNS bootstrap 在 [3588](../shadowsocks/ss/ssconfig.sh#L3588) 才执行，处于停旧之后；随后核心退出、监听失败、DNS 重载失败或规则失败也不是自动恢复最后可用代理。现有失败清理仍有效，不要将“有清理”和“有运行回滚”混为一谈。

### 3.2 节点 bootstrap 与 DNS

新 `ss_dns_bootstrap_ipv4_resolve` 依次使用主解析器、独立备用 `223.5.5.5`、有限时系统解析，返回三项：首个地址、完整有效 IPv4 集合、实际成功的显式 IPv4 resolver。固定 IPv4 无需解析。

[resolv_server_ip](../shadowsocks/ss/ssconfig.sh#L541) 和 [resolve_node_ip4json](../shadowsocks/ss/ssconfig.sh#L1130) 将这三项传到专用 DNS 配置与后续 [white_list](../shadowsocks/ss/ssconfig.sh#L2512)。仅系统解析成功时不再强绑先前失败的显式 resolver。最终 Xray 保持节点域名，Reality `serverName` 仍独立，未为了修 DNS 而误改握手名称。

这关闭了 5.4.1“备用查询成功但专用规则仍指向失败主 DNS”的启动反例。它没有把域名永久绑定到 bootstrap 那一刻的 IP；后续新答案仍需要维护，定时刷新缺口见 R1。仅系统解析成功、后续系统 DNS 路径再变化的场景，还应在真机验证；不能把删除失败规则等同于证明所有后续解析都成功。

客户端 DNS 仍按选择的方案运行。常用 dns2socks 路径为 `dnsmasq:53 → dns2socks:7913 → Xray SOCKS:23456 → 上游 DNS`；DNS7 通过 Xray 的 UDP DNS 入站，本版将其绑定到 `127.0.0.1`。节点自身 bootstrap 与客户端解析是不同链路。

### 3.3 常用 VLESS + Reality + 普通 Vision

生成结果保持 VLESS、TCP、Reality、普通 Vision。非空有效 flow 会关闭 Mux；TCP 与 UDP 分为 `in-redir` 和 `in-tproxy`，分别使用 `sockopt.tproxy=redirect/tproxy`。包内核心对正确组合的配置检查通过。

客户端 TCP 经过 ACL/名单/chnroute、NAT REDIRECT 到 3333，再由 VLESS/Reality 出站处理；UDP 按“同步 UDP 与 TCP”档位进入 mangle、TPROXY、mark 7、table 310 和 UDP/3333。国内外分类仍是规则集合与策略选择，未被节点 DNS 备用解析或页面出口 IP 替代。

本版没有改写普通 Vision 拒绝目标 UDP443 的核心行为。本地 TPROXY 接管和出站拒绝可以同时发生；监听端口 3333 不会改掉原目标 443。非 443 UDP 是否成功仍取决于节点协议、服务端与回包路径。本轮不把原有协议限制列作新缺陷，也不推断远端 Reality/UDP 已实测成功。

### 3.4 监听就绪与进程清理

新 [socket 查找](../shadowsocks/scripts/ss_socket.sh#L28) 先从 `/proc/net` 找目标监听 inode，再到目标进程 fd 匹配；[UDP owner](../shadowsocks/scripts/ss_socket.sh#L134) 保存 PID、starttime、fd、inode，旧两字段记录仍可使用完整查找。快路径仍重新核对监听表与 fd 链接，没有改成盲信缓存。

[ss_kill_main_core](../shadowsocks/ss/ssconfig.sh#L406) 按 PID 发信号，排除测速配置路径，改善旧 `kill -9 "$多PID字符串"` 以及 killall 误杀测速的问题。现有测试覆盖两个主 PID 被停、测速 PID 保留。后续仍可把字符串排除规则收敛为受管实例 PID/starttime 身份；本轮未发现现实 PID 复用导致误杀的复现，不列为已确认故障。

### 3.5 UDP 采样与发布

1. probe 锁 fd9 串行化采样；短状态锁 fd6 读取 enable/state/token 后立即释放。
2. `rebuilding-*` token 直接跳过，避免在规则半成品上采样。
3. owner、策略路由、规则/ACL 检查通过后读取精确计数。非零退出单独标为 unknown，保持旧有效基线。
4. [write_out](../shadowsocks/ss/cru/udp.sh#L65) 重取 fd6，对比 enable/state/token，再写样本和有效基线。
5. 父 apply 在 [2819](../shadowsocks/ss/ssconfig.sh#L2819) 释放 fd6，才同步运行 probe；probe 不获取父生命周期 fd8，因此没有此前担心的父等子、子等父死锁。
6. 发布后如 DNS 为 degraded，尝试限频复测；独立诊断也可发起复测。

真实 flock 的两进程隔离实验已证明：停止发布完成后恢复旧 probe，不会改写停止状态。失败采样/恢复的连续实验也没有假 flow。锁不可用时仍有无锁继续路径，所以结论限定为正常锁路径。旧 UI 样本未清理是另一层问题，见 R6。

### 3.6 自定义 JSON 与节点测速

主 [ss_xray_assemble_custom](../shadowsocks/ss/ssconfig.sh#L1205) 和测速 [ss_xray_write_custom](../shadowsocks/scripts/ss_xray_config.sh#L196) 都仅提取 outbounds/outbound；inbounds、log、policy 由插件接管。页面两处输入提示已说明不保留顶层 routing/dns/stats。

用当前 ARM 核心和本机 HTTP 服务做了两组对照：

| 输入 | 主运行 | 测速 |
|---|---|---|
| 首出站 blackhole，原 routing 指向第二个 freedom | 不保留 routing；目标 0 命中、连接重置 | 同样 0 命中、连接重置 |
| 首出站 freedom | HTTP 200，目标 1 命中 | HTTP 200，目标 1 命中 |

这确认两边现在执行同一出站选择语义，不是只检查 JSON 看起来相似。Source 主 [1827](../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1827) 与测速 [326](../Source/v2ray_bin-main/shadowsocks/scripts/ss_webtest.sh#L326) 保留策略不同，5.4.2 没有把这份旧分歧继续当作兼容要求。

测速绑定回环、使用私有目录/实例清理，另加低内存档位和 GOGC=50；这些是局部保护，不是已经证明高并发测速在 256 MiB 真机上无压力。主/测仍各有模板，后续可共用受控编译器减少漂移，但本轮没有发现其当前有效出站不同。

### 3.7 DNS 状态、诊断、更新和打包

启动 DNS 验证增加有限时的 UDP53 监听等待、最多两次 5 秒查询；复测一次 3 秒。记录 source/time，诊断主动复测，UDP 探针在 degraded 时限频 60 秒。前一次成功、失败原因和日期尚未完整保存；当前时间字段只有时分秒。

诊断已按文件存在情况列旧组件，增加脱敏 protocol/network/security/flow、Mux、sniffing、loglevel；`tr '\000' '\n'` 能正确读 GOGC/GOMEMLIMIT；日志不存在与空文件分开。摘要来自磁盘配置，不是读取进程内存；版本字符串也不等于执行文件哈希。误配候选被预检拒绝后，DBus 与旧实例不同的边界仍需说明。

预检缓存使用配置与二进制内容 MD5，更新/回滚/安装清缓存。CSS 已加入 router 重打包。当前包的 Xray 与 Source 三份哈希一致；仍是裁剪构建，不能据版本号推导官方完整 DNS/FakeDNS/API 等模块可用。Reality 与普通 TLS allowInsecure/pin 的区别没有改变。

## 4. 已验证的剩余问题

以下 R1–R5 为 P2：有明确条件、值得修补，但不能声称当前路由器已全部触发。R6 为 P3 暂态显示收尾。编号仅属于本报告。

### R1：节点 IP 未变时，失败 DNS 上游和新增 A 不刷新

位置：[ss_reboot_job.sh:144](../shadowsocks/scripts/ss_reboot_job.sh#L144)，真正更新在 [168](../shadowsocks/scripts/ss_reboot_job.sh#L168) 之后。

原函数隔离输入：旧记录 `198.51.100.10`，专用 resolver `1.2.3.4`；主查询失败，备用返回旧 IP 和新增 `198.51.100.11`。结果：函数返回 0，DBus/ipset/service 写入全部为空，专用 DNS 仍为 `1.2.3.4`。

原因是旧 IP 仍在新答案中即提前退出。无需重启不等于无需更新有效解析器和完整地址集合。这会使主 DNS 后来故障、备用仍返回旧地址时恢复不了专用 DNS；新增 A 的绕行也不会刷新。是否实际断连还取决于缓存、新连接和真实选择地址，不能一概称为回环。

Source 已按“地址不变不处理”组织控制流；5.4.1 扩大为“旧地址仍在任一答案中不处理”。5.4.2 新增的 resolver/A 全集更新仍位于早退之后，属于修补没有覆盖所有分支。

**建议与验收：** 在身份和锁校验后同步 resolver/有效地址，再独立决定是否重启。覆盖“旧 IP 仍在但 resolver 换了”“旧 IP 仍在但新增 A”“仅系统解析成功”“真正换 IP”；无变化时不要增加无必要重载。

### R2：DNS 复测在空 generation 窗口可能覆盖新实例状态

位置：[ss_dns.sh:257](../shadowsocks/scripts/ss_dns.sh#L257)、[guard:205](../shadowsocks/scripts/ss_dns.sh#L205)、[结果写入:243](../shadowsocks/scripts/ss_dns.sh#L243)。

[apply_ss:3527](../shadowsocks/ss/ssconfig.sh#L3527) 先删除 generation，但旧 revision 保留至新启动收尾。复测只要求 `rev+gen` 拼接非空，因此可以拿着“旧 revision + 空 generation”开始。guard 对空 generation 不比较；同配置重启的 revision 又相同，于是代际保护失效。

确定性原函数实验：复测进入时 generation 为空；查询期间模拟同配置新实例已发布 `generation=200-222/state=ready`；旧查询失败后结果变成 `degraded/source=recheck`，generation 仍为新实例。是旧探测覆盖新状态，不涉及改写转发规则。

**建议与验收：** 复测必须有完整有效运行身份，重建/停止期间跳过；发布时再核对，并统一发布的一致性。验证诊断复测、后台恢复与同配置重启交叠。Source/5.4.1 没有这个复测入口，是本版新增缺口。

### R3：预检失败保留旧服务，却把候选节点显示为运行中

位置：[apply_ss:3521](../shadowsocks/ss/ssconfig.sh#L3521)、[节点列表:2820](../shadowsocks/webs/Main_Ss_Content.asp#L2820)、[运行行按钮:2834](../shadowsocks/webs/Main_Ss_Content.asp#L2834)。

候选配置在 CGI 阶段已经保存进 DBus。预检失败返回 1，正确保留旧进程、规则、revision 和 generation，却没有独立记录或回显实际运行节点。页面只依据 `ssconf_basic_node + ss_basic_enable` 判断“运行中”。

原 apply/候选函数实验得到 `rc=1, aborted=1, selected=2, enable=1`，旧运行身份不变且无停进程动作。将这份状态交给完整生产页面脚本，节点 2 被标成“运行中”并禁用该行应用按钮，旧节点 1 反而显示“应用”。这是两个阶段组合验证；并未把模拟 DBus 当作真实固件 CGI。

另补正常保存入口：当前页面接受 `{"outbounds":[{"protocol":"audit-invalid-protocol","settings":{}}]}`，完整保存过程无 alert、POST=1；原 custom 生成器成功，当前包内核心预检返回 23、`unknown config id`。因此预检失败是正常页面可到达的分支，不依赖已经被 UI 阻止的 WS+Reality。

**建议与验收：** 区分已保存/待应用配置和实际运行节点、实际 revision；失败时明确显示“新配置未应用，旧节点仍运行”。不要为了统一显示而停止旧代理。覆盖新增候选、已有节点切换、同节点编辑失败、页面刷新和再次应用。日志能显示错误并不消除节点列表错误。

### R4：Mux 已关闭，隐藏的并发值仍阻断正确 Vision 节点

位置：[生成器:69](../shadowsocks/scripts/ss_xray_config.sh#L69)、[表单:878](../shadowsocks/webs/Main_Ss_Content.asp#L878)，显示控制见 [1726](../shadowsocks/webs/Main_Ss_Content.asp#L1726)。

本版在判定 Mux 实际启用、以及 Vision 强制关闭之前，无条件要求 concurrency 在 1–1024。完整页面 `verifyFields → save` 实验：TCP/Reality/Vision、Mux 未勾选、并发字段隐藏时，遗留 `0/-1` 均报错且 POST=0；默认 `8` 对照成功提交。

5.4.1 原生成器对同样配置生成成功，当前包内核心 `run -test` 也通过，确认是新增校验阻断不生效字段。对当前默认 8 的节点没有影响，不能称为所有 Vision 故障。

**建议与验收：** 只在实际启用 Mux 时检查其参数；关闭或被 Vision 强制关闭时规范化默认值或省略。覆盖主表单、节点编辑、后台旧配置、协议切换。校验“有效参数”，不要让隐藏残留值再次成为保存阻断点。

### R5：编辑密码类节点会静默去掉密码前后空白

位置：[节点编辑 SS:3058](../shadowsocks/webs/Main_Ss_Content.asp#L3058)、[Trojan:3091](../shadowsocks/webs/Main_Ss_Content.asp#L3091)，新增 Trojan 路径 [2751](../shadowsocks/webs/Main_Ss_Content.asp#L2751) 同样处理。

使用同一完整页面 fixture，对照 5.4.1 与 5.4.2，载入已保存密码 ` secret with spaces `，只改节点名字后提交：

| 路径 | 5.4.1 提交的密码 | 5.4.2 提交的密码 |
|---|---|---|
| SS 编辑 | 保留前后空格 | `secret with spaces` |
| Trojan 编辑 | 保留前后空格 | `secret with spaces` |
| Hysteria2 编辑 | 保留前后空格 | `secret with spaces` |

两版均无提示。密码是认证内容；不能把端口、域名的 trim 规则泛化到所有凭据。Source 编辑路径也直接编码原密码。主表单和部分新增路径原本已有 trim，此次确认的是编辑路径扩大了静默改写范围，不声称旧版所有入口都正确。

**建议与验收：** 密码按原字节保留；若产品禁止某类字符，应明确拒绝并说明，不能静默修改。以“只改名称后密码不变”做跨协议回归。普通 Vision UUID 使用不受此密码例直接影响。

### R6：UDP 重建期间仍可能显示上一代流量和计数

位置：[ss_udp_state_mark_rebuilding:2743](../shadowsocks/ss/ssconfig.sh#L2743)、[新档位发布:2810](../shadowsocks/ss/ssconfig.sh#L2810)、[前端旧文本回退:1349](../shadowsocks/webs/Main_Ss_Content.asp#L1349)。

新 token/档位发布时删除结构计数，但保留旧 probe/text/time；前端不对照 token，计数字段缺失时从旧文本提取。原发布函数加完整页面实验得到新 `quic_game`、新 active token、旧 `flow`、结构计数为空，但页面仍显示“有流量/42包”。rebuilding 阶段也只更新 token。

正常同步新探针完成后会纠正，影响是重建期间的旧样本显示；**不是旧探针成功绕过新锁，也不是永久污染或转发失败。** 建议重建时标为等待并清旧样本，或给结果附代际、前端只展示匹配样本。

## 5. 后续优化顺序

1. **先补运行身份与 DNS 一致性：R1、R2、R3。** 它们影响故障恢复和用户判断当前到底运行什么；普通 Reality 使用也相关。
2. **修条件性输入回归：R4、R5。** 范围较小，可独立完成；保留正确的端口、Reality 和协议组合校验。
3. **收尾观测：R6。** 无需改变 TPROXY，仅让状态属于正确代际。
4. **继续 H01 的可用性设计。** 候选临时目录创建失败在 [3485](../shadowsocks/ss/ssconfig.sh#L3485) 直接 return 0，保护会被跳过；这是静态可见的资源失败分支，尚未实际耗尽路由器资源。应明确失败策略，再处理 DNS/正式启动失败后的受控恢复，不宣称已有完整事务。
5. **降低维护分叉和补足诊断身份。** 主/测 custom 模板可共用；诊断可加入运行节点、配置 revision、执行文件身份，版本缓存与实际进程分开。DNS 元数据可增加日期、最后成功和区分原因。
6. **最后再做性能测量。** 新 socket 查找减少重复 fd readlink，测速内存限制也有作用，但没有 R7000 吞吐、CPU、GC、延迟时间序列，不能宣称性能提升幅度，暂不凭代码形状调 GOGC/GOMEMLIMIT/CTF。

本轮不建议恢复原版的单一 TCP/UDP 入站、只看 pidof 的启动判据、任意自定义顶层字段、退役聚合或加速器。不为了普通 TLS allowInsecure 的历史限制改变 Reality 认证配置。

## 6. 实际执行的验证

| 验证 | 结果 | 覆盖/限制 |
|---|---|---|
| `test_542_hardening.py` | 14 项通过 | 本版主要修补的已有回归，含 mocked DBus/网络工具与实际本地子进程 |
| 13 组定向 Python 模块 | 120 项通过 | 协议、runtime helper、监听、生命周期、核心更新、DNS、安装版本、退役、NAT 失败、UDP owner/path |
| UDP drift | 7 项通过 | 子审计执行；另跑的两项542用例已包含在上面的14项，不重复累计 |
| 页面保存 | 79 项通过 | 完整生产页面脚本+DOM/请求 mock；不是浏览器真机交互 |
| 页面基础及 SOCKS5 | 两个脚本通过 | 页面语法、SSH/HY2/UDP联动和 SOCKS5 校验/日志恢复 |
| 包来源 `build_package.py verify` | 25 个二进制通过 | 只读校验 Source/固定 AnyTLS 来源，未构建或安装 |
| 改动 Shell 语法 | 12 个文件 `bash -n` 通过 | 不替代 Merlin BusyBox ash 运行验证 |
| Xray 组合与 custom HTTP | 配置与本机正反对照符合前述结果 | 使用当前 ARM 二进制/QEMU，环回测试不证明远端 Reality 或旧内核吞吐 |
| UDP 连续采样/两进程锁 | 原假零/停止晚写反例不再出现 | iptables/路由 mock，真实 flock、共享文件 DBus |
| 新边界复现 | R1–R6 均取得具体结果 | 原函数/页面与确定性状态模拟；非用户路由器现场复现 |
| 5.4.1→5.4.2 `git diff --check` | **未通过** | ASP 第1839、2578行尾空白；未修。与运行正确性问题分开记录 |

定向 Python 具体模块：`test_protocol_support`、`test_runtime_helpers`、`test_core_readiness`、`test_lifecycle_and_snapshot`、`test_core_update`、`test_dns_status`、`test_dns_warmup`、`test_install_versions`、`test_repack_retired`、`test_retired_features`、`test_nat_failures`、`test_udp_listener_owner`、`test_udp_path_integrity`。最后一组含隔离 user/network namespace 的 RPDB 验证，成功不等于在路由器旧内核执行过。

本轮没有跑全仓库所有测试；没有构建/安装包、更新核心、改路由器设置、抓取用户凭据或验证真实服务端握手。旧实机 GOGC/GOMEMLIMIT、DNS、UDP 计数属于此前 5.4.1 快照，不能自动当作 5.4.2 已部署后的实测。

### 6.1 临时证据位置

以下实验只写本机 Windows TEMP，未修改仓库程序源码；部分脚本包含抽取的原函数。正文已保留关键输入和结果，不依赖 TEMP 永久存在。

| TEMP 相对位置 | 内容 |
|---|---|
| `merlin542-review/baseline.json` | 审计开始的129文件内容哈希和提交基线 |
| `merlin542-review/dns-lifecycle/` | R1/R2/候选失败的原函数脚本与 results.json；从共享路径再次读取确认 |
| `merlin542-review/ui-review.cjs`、`ui-541-result.txt`、`ui-542-result.txt` | 同一页面fixture对照编辑密码 |
| `merlin542-review/ui-precheck-review.cjs`、`ui-precheck-result.json` | 旧运行身份+新选择下的节点行渲染 |
| `merlin542-review/udp/` | 连续失败/恢复、两个进程真实flock停止发布验证、重建暂态与完整页面渲染结果 |
| `merlin542-xray-review-t03aad9t/results.json` | 实际 ARM 核心组合、旧生成器对照、custom HTTP 结果 |
| `merlin542-ui-mux-review.cjs`、`merlin542-ui-mux-review-results.json` | 隐藏 Mux -1/0/8 的完整保存路径 |
| `merlin542-custom-invalid-84kkzp8b/` | 当前页面提交成功、原 custom 生成成功、核心预检拒绝的正常入口 |

本轮新增文档仅本报告；程序、测试、Source、二进制、版本及构建工具保持审计开始时的内容。最终建议是保留已成立的修补，针对上述具体分支补齐，不回退整个 5.4.2。
