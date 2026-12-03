# Shadowsocks 5.4.3：VLESS / Reality / Vision 与 TCP、UDP 链路审计

> 审计日期：2026-12-02（America/Los_Angeles）。范围：当前工作区、5.4.2 基线、本地 Source 原项目、包内实际 ARM Xray。仅审计与编写本文，没有修改程序、测试、配置、二进制、打包产物或路由器。主要使用方式为 VLESS + TCP/RAW + Reality + 普通 `xtls-rprx-vision`，不以切换 `-udp443` 变体作为本次解决方案。

> 增补日期：2026-12-03（America/Los_Angeles）。第13–14节补充17:27设备状态、出口IP显示问题与PluginPing当前源码对照；附件时间保留设备原文，不推定为本机时区。

## 1. 判断与审计基线

**5.4.3 的修补大部分有效，手动 Reality/Vision 节点的生成、预检、监听归属和状态清理比 Source 完整。但不能认定本版已经全面闭环：新增 UDP443 绕过策略有两处确定回归；DNS 发布、同 ID 配置状态还有缺口；自定义出站排序存在已验证的直连隐患。**

这些问题主要在插件策略与生命周期层。没有证据表明需要先更换 Xray、放弃普通 Vision，或重写已有 TPROXY 接管实现。

| 项目 | 本次采用的基线 |
|---|---|
| 插件版本文件 | `shadowsocks/ss/version` = `5.4.3` |
| 比较基线 | `ec4b165a818509c044bf6d7b7255cb9160b0f5fe`，5.4.2 提交 |
| 最终 Git HEAD | `7015fc2a04d9a61d949ab227bf6bad36bd4c2483`，5.4.3 提交 |
| 5.4.3 状态 | 审计开始时为未提交修改；审计期间外部操作提交了该版本，本审计没有执行提交 |
| Source 原项目 | 本地 `Source/v2ray_bin-main`，插件版本 `4.38.3`；不代表上游当前最新提交 |
| 实际 Xray | `26.6.1 / 7680237-dirty / go1.26.4 linux/arm`，本轮重新运行二进制确认 |
| 三份 Xray SHA-256 | 当前包、Source 插件包、Source v26.6.1 归档均为 `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| 硬件/固件目标 | 用户既有环境：R7000、Merlin 380、Linux 2.6.36.4 |
| 当前验证环境 | Windows + WSL；ARM 二进制用 QEMU；脚本和防火墙动作隔离；没有登录路由器 |

程序基线记录在 `C:\Users\Zen\AppData\Local\Temp\merlin543-review\baseline.json`。收尾按其中 130 个程序、测试、工具及 README 文件的 SHA-256 复核，全部未变；因此实验结果仍适用于上述最终提交。本文是本轮新增仓库文件，未提交。下列行号对应这份 5.4.3 工作区，后续修改后需要重新定位。

## 2. 上轮六项问题究竟修到哪里

| 5.4.2 问题 | 5.4.3 复核 | 本轮证据与限制 |
|---|---|---|
| R1：旧 IP 仍在 A 集合时不刷新 resolver/新增 A | **原反例已修** | 原反例换成当前 `check_ip` 重跑；旧 A、新 A、成功备用 DNS 都入 white_list，专用 resolver 更新；连续两次仅第一次重载 DNS |
| R2：旧 revision + 空 generation 可跨重建查询 | **原反例已修，发布并发仍有缺口** | 空 generation、rebuilding 均跳过，查询 0 次；但最后 guard 后的发布未受锁保护，见 F04 |
| R3：候选失败却显示候选节点运行中 | **不同节点 ID 已修，同 ID/无 active 仍不完整** | active=1、candidate=2 时显示旧节点和重试；active=candidate=1 时无法识别失败的新配置，见 F05 |
| R4：关闭 Mux 后隐藏的 0/-1 并发值挡住 Vision | **已修** | UI 与后台均只验证有效 Mux；普通 Vision + 隐藏 0/-1 生成成功，真实 ARM 核心配置通过 |
| R5：密码被 trim | **已修** | SS、Trojan、Hysteria2，主表单/编辑/新增共 9 个独立路径保留首尾空格；核心凭据仍由 jq 参数编码 |
| R6：新 token 混用旧 UDP 文本/时间/计数 | **原反例已修** | rebuilding/active/stop 发布清空旧样本；前端识别 token 不一致与 rebuilding，隐藏旧 flow、42/99 计数和旧时间 |

额外修补也有效：预检临时目录创建失败时返回失败并保留旧实例；`-test` 优先执行明确的核心路径；主运行和测速复用 custom 生成器；TERM 后短退让再核对进程身份；诊断区分磁盘配置、非 Xray 状态和空字符串。不能将这些进展简化为“只改了文案”。

## 3. 确认的问题，按影响排序

### F01 / P1：UDP443 跳过 TPROXY 后，非大陆白名单模式没有阻断兜底

触发：普通 Vision、同步 UDP 开启，主模式为 GFW=1、全局=5 或回国=6，目标属于该模式应代理范围。全量、仅 QUIC、有效 QUIC+Game 都覆盖。

代码证据：

- [ssconfig.sh:2960](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2960)：mangle 主链对普通 Vision 的 UDP443 提前 RETURN。
- [ssconfig.sh:3051](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3051)：普通 Vision 不再建立单独 UDP443 入口；仅 QUIC 还会直接关闭 mangle。
- [ssconfig.sh:2421](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2421)：filter/FORWARD guard 只在主模式 `2` 下建立。

用实际 `initialize_runtime + apply_nat_rules` 生成规则，再逐链解释同一包，对比结果：

| 同一应代理目标 | 5.4.2 | 5.4.3 |
|---|---|---|
| TCP | REDIRECT → Xray | REDIRECT → Xray |
| UDP443，GFW/全局/回国 | TPROXY → Xray，普通 Vision 拒绝 | mangle RETURN，插件 FORWARD 也不拦截 |

因此新版开放了正常系统转发路径，可能绕过代理、暴露原出口 IP；**它不是保证回退 TCP 的实现**。本轮证明的是插件规则行为，没有声称实际 WAN 已成功送达，外部固件/防火墙规则仍可能拦截。QUIC 自身通常加密，也不能把绕过代理写成“QUIC 内容明文”。

建议：对“本应走代理的 UDP443”建立与 TCP 一致的目标、ACL、白名单边界，明确执行快速拒绝；或者在未完成配套策略前保留既有接管语义。不要为修复此项直接全局封禁所有 LAN UDP443，也不要要求用户改 flow。

验收必须覆盖主模式 1/2/5/6、逐主机 ACL、默认 ACL、白名单与黑名单重叠、NEW/已建立会话，以及 REJECT 不可用时的 DROP 分支。

### F02 / P1（自定义配置限定）：fragment-first 被误判为后续 VLESS 主出站，实际可能直连

本版 [识别器:42](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:42) 和 [节点解析:1206](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1206) 跳过 `tag=fragment`，把其后的首个出站视为有效主出站；但 [custom 组装:224](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:224) 保留 outbounds 原顺序，丢弃顶层 routing。没有路由选择时，Xray 默认使用数组第一项。

最小反例为 `outbounds=[freedom(tag=fragment), vless(tag=agentout, Reality, Vision)]`。即使原 JSON 用 routing 指向 agentout，routing 也会被丢弃。

**真实包内 ARM 核心、本机 HTTP 正反对照：**

| 输入排序 | 主运行生成配置 | 测速生成配置 | 本地 HTTP 接收数 |
|---|---|---|---|
| fragment/freedom 在前 | `-test` 通过；HTTP 200 | `-test` 通过；HTTP 200 | 各 1 次，直接经 freedom |
| VLESS 在前，节点端口故意无人监听 | `-test` 通过；连接重置 | `-test` 通过；连接重置 | 均为 0 |

本版分类器对两种排序都判断为普通 Vision。说明“识别到了后面的 Reality 节点”不等于“流量经该节点出去”，测速成功也不能证明走了它。

这是 **5.4.2 与 Source 普通 custom 路径已有的排序隐患**，不是 5.4.3 新增的直连行为。本轮用 5.4.2 原组装器重跑，仍得到 HTTP 200。5.4.3 新增了错误的主出站识别与 UDP 策略联动，未拒绝已有的误路由配置。

手动生成器始终把 `agentout` 放前，普通手填 VLESS/Reality 不触发此例。建议在 custom 契约中确定唯一默认出站，生成、bootstrap、UDP 能力判定和测速共用同一结果；可以拒绝歧义输入、明确规范顺序，或在当前核心支持范围内生成受控 tag 路由。仅跳过某个名称不能改变 Xray 的默认选择；也不能盲目重排可能带引用关系的任意 JSON。

### F03 / P2：为了排除 UDP443，误关黑名单非 443 UDP

触发：普通 Vision + “仅 QUIC”，或“QUIC+Game”但没有有效 Game 端口，同时使用应代理黑名单目标的非 443 UDP；这里排除交给 DNS 链处理的 UDP53，以及明确直连/白名单豁免。

[ssconfig.sh:256](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:256) 将 `ss_basic_udp_sync=0; mangle=""`。但旧档位实际是“UDP443 + 黑名单所有 UDP 端口”，当前保留的 [黑名单入口:3050](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3050) 也明确这一契约。普通 Vision 本身不禁止所有非 443 UDP。

实际规则对照：黑名单目标 UDP27015，5.4.2 → TPROXY；5.4.3 → CHN 下被 filter REJECT，其余主模式由插件放行正常转发。有效 Game 档或全量档仍可 TPROXY。

建议只移除不支持的 443，保留黑名单非 443 UDP 入站与规则。如果产品确实想取消“仅 QUIC”档的黑名单 UDP 能力，需要显式修改契约，不能把这项整体关闭描述为仅跳过 QUIC。

### F04 / P2：DNS 最终检查到状态发布之间仍有竞态

[ss_dns.sh:237](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:237) 最后一次 guard 成功后，调用 date 并分别写 state/source/time；[失败分支:247](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:247) 相同。发布没有与停止/重建共享锁。

用当前原函数、两个独立 Bash 进程、文件模拟 DBus，精确安排时序：旧 verifier 完成最后 guard → 暂停 → 原 `disable_ss` 执行 → enable=0、generation 移除、query=off → 恢复旧 verifier。成功和失败两条路径分别将 off 写回 ready、degraded，2/2 复现。

影响是 DNS 状态和诊断错误，没有证据表明旧结果会恢复代理进程或流量规则。R2 的空 generation/重建入口检查确实已修，此项是仍未闭合的发布窗口。

建议查询在锁外进行，最终发布取短锁并在锁内重验身份；stop/rebuild 用同一发布协议。避免让持生命周期锁的父进程同步等待再取同锁的子进程；UDP 已有独立短发布锁，可参考其职责划分。

### F05 / P2：active_node 只有 ID，不能证明同一节点的新配置已加载

[Main_Ss_Content.asp:2836](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:2836) 只比较 `ss_runtime_active_node` 与已保存节点 ID；没有 active 时退回候选 ID。

实际执行完整 ASP 脚本的结果：

| 场景 | 页面结果 |
|---|---|
| 旧节点 ID=1，候选 ID=2，预检失败 | 旧节点运行中，候选显示重试：已修 |
| 同 ID=1，修改了服务器/认证，候选失败，旧实例保留 | 候选行仍“运行中”，应用按钮 disabled |
| 没有 active 身份，但 enable=1、存在已保存候选 | 候选行仍“运行中”，应用按钮 disabled |

后一个状态可出现在首次应用被预检拒绝，或升级后缺少新运行字段。这里没有把进程实际生死当作 UI fixture 已证明的事实；确认的是页面在这组合法状态下不能区分它们。后端预检失败返回也没有建立“无 active=未运行”的明确状态。

建议运行身份至少包含 node ID + 有效配置 revision/digest + generation + 成功发布状态；同 ID 编辑要能显示“旧配置仍运行，新配置未生效”。诊断“与已保存节点一致”也只能代表 ID 相同，不能扩大成参数相同。全局应用仍可能重试，这不是整个 UI 永久无法操作。

## 4. 从 UI 到服务就绪：逐层职责与失效边界

```mermaid
flowchart TD
    A[主表单 / 节点编辑] --> B[字段与协议组合校验]
    B --> C[保存队列 / DBus 候选]
    C --> D[ss_config 请求身份与日志]
    D --> E[生命周期锁 / 配置快照]
    E --> F[有效协议和 UDP 策略归一]
    F --> G[Xray 候选生成与核心 test]
    G -->|失败| H[保留旧实例 / 返回未切换]
    G -->|成功| I[失效旧代际 / 停旧进程与规则]
    I --> J[节点 DNS / 绕行集合 / DNS 配置]
    J --> K[正式 Xray / PID 与监听归属检查]
    K --> L[DNS 重载 / NAT / TPROXY / RPDB / guard]
    L --> M[发布运行身份 / UDP 状态 / 后台 DNS 与出口检测]
    J -->|失败| N[清理并关闭插件]
    K -->|失败| N
    L -->|关键 TCP 失败| N
```

| 环节 | 当前实现与判定 |
|---|---|
| UI | [readXrayForm:851](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:851) 归一服务器、端口、UUID、Reality key/shortId；拒绝不支持组合；flow 不适用时清空；密码不 trim |
| 保存/操作 | [ss_config.sh](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_config.sh) 负责请求记录、日志与动作；[ss_config_snapshot.sh:20](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_config_snapshot.sh:20) 捕获配置，同一次启动读同一快照，避免混合新旧值 |
| 有效配置 | [initialize_runtime:31](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:31) 计算类型、兼容降级与 UDP 能力；本版普通 Vision 特例就在此处，F03 来自过度归零 |
| 停机前预检 | [3542](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3542) 用私有目录生成候选并执行实际核心 test；临时目录失败也中止，不再跳过；配置合法不代表网络可达 |
| 预检缓存 | [1297](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1297) 绑定配置内容 MD5+核心内容 MD5；apply 内减少重复读取核心，更新/安装会清失效缓存。缓存身份不等于可信来源签名 |
| 停旧 | [ss_kill_main_core:452](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:452) TERM 后短轮询，再比较 PID/starttime 后 KILL；排除 webtest。真实自有进程实验验证普通退出、强杀和测速保护 |
| 解析与绕行 | [614](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:614) 的 bootstrap 记录全部 A 和成功 resolver；[2538](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2538) 纳入 white_list，避免节点连接被再次代理 |
| 正式配置 | [1333](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1333) 每次从同一快照重建；手动恢复原节点域名，专用 DNS 使用成功 resolver；Reality serverName 独立保留，不因 bootstrap IP 改写 |
| 启动就绪 | [xray_wait_ready:1865](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1865)、[ss_socket.sh:85](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_socket.sh:85) 核对进程身份和所需 TCP/UDP 监听 owner，并要求稳定采样；只看 pidof 或 3333 被占用不算通过 |
| 下发规则 | [load_nat:3337](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3337) 预解析名单并安装规则；关键 TCP 错误中止，UDP 错误撤销 UDP/降级，DNS 劫持事务单独保留错误状态 |
| 发布 | [3702](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3702) 写 config revision/active node；后置 generation 绑定后台出口/DNS。UDP token 独立；F04/F05 显示当前还没有完整一致的运行身份模型 |

**稳定性仍值得做的一步：候选准备不只限于 JSON。** 当前 [3608](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3608) 已 kill 旧核心，[3665](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3665) 才解析新节点。本轮原函数隔离执行得到 `PRECHECK_PASS → KILL → DNS_FAIL → KILL → enable=0`。说明配置合法但 DNS 失败会关闭服务，没有恢复最后成功代理。这是继承的结构边界，不是 5.4.3 新回归。

先将可安全完成的节点解析、依赖和端点准备放入停旧前阶段，再设计最后成功快照的有限恢复。不要把核心 `-test` 或失败清理称作完整回滚。服务端不可达、认证不匹配、Reality 握手错误也不由 `-test` 验证。

## 5. 实际 TCP / UDP 数据链

### 5.1 TCP 主链

`LAN TCP → nat/PREROUTING → SSH/直连白名单等豁免 → 主机 ACL → GFW/CHN/GLO/HOM 目标集合 → REDIRECT :3333 → in-redir(tcp, followRedirect, tproxy=redirect) → agentout(VLESS) → TCP/RAW + Reality + Vision → 服务端 → 目标`。

入口与模式判断在 [apply_nat_rules:2880](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2880)、[lan_acess_control:2648](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2648)。国内外主要由 chnroute IPv4 集合及模式决定，域名通过 dnsmasq/ipset 补入名单。它不是地理 API 实时判断；同一 CDN/共享 IP 会受名单归属影响。white_list 优先于 black_list。

路由器自身 TCP 走单独的 [SHADOWSOCKS_OUT:3014](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3014)：SSH、节点/白名单先豁免，再处理 router 集合与带标记的流量。不能把 LAN 全量接管的描述直接套到路由器所有本机流量。

普通手动配置 [ss_xray_config.sh:195](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:195) 第一出站为 agentout；TCP/Reality/Vision 的实际生成在本轮通过核心测试。Mux 被禁用，隐藏旧并发值不影响；Reality 字段进入 realitySettings，普通 TLS 的 allowInsecure 不会进入该对象。

可选 sniffing 仅在 TCP redirect 入站启用 HTTP/TLS、`routeOnly:false`。它可能把目标 IP 恢复为域名交给远端处理，但不会重新执行已经走过的 iptables 国内外判定，不能拉回已直连的流量；不支持 QUIC sniffing，也不修改 Reality 的 serverName。

### 5.2 非 443 UDP 主链

`LAN br+ UDP → mangle/PREROUTING 按档位导入 → UDP53/UDP443/白名单豁免 → ACL/目标模式 → TPROXY :3333 + mark 0x07 → RPDB pref100/table310 的 local route → in-tproxy(udp, followRedirect, tproxy=tproxy) → Xray 用户态会话 → VLESS 在外层 TCP/Reality 内承载 UDP → 服务端 UDP 目标 → 原会话回包`。

[入站:217](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:217) 明确区分 TCP redirect 与 UDP tproxy。同样使用端口 3333，但属于不同协议 socket，不能因为端口相同就当成一个 TCP 转换器。TPROXY 保留原目的信息，不会把目标 UDP443 改成另一端口。

[load_tproxy:2076](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2076) 与 [setup_udp_route:2143](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2143) 检查模块、实际规则能力、标记/策略优先级/table310 冲突，先装 local route 再装规则，失败撤销自己的部分。外部冲突规则保留并降级，避免为了强行接管删除其他插件策略。

普通 Vision 允许非 443 UDP，不等于“每种 UDP 应用都已经端到端验证”。外层是 TCP，丢包重传和队头阻塞可能增加游戏抖动；关闭 Xray Mux 也不会把外层 TCP 变成原生 UDP。是否达到游戏需求，需要服务器 UDP 支持、回包、NAT 映射、负载和长空闲恢复共同验证。

### 5.3 UDP443 在 5.4.3 已经改了行为

此前“开启同步后由 TPROXY 接管”对 5.4.1/5.4.2 的相应规则成立；接管以后普通 Vision 仍会拒绝 UDP443。本版新增跳过逻辑，**普通 Vision 的 UDP443 现在一般不会再送入 TPROXY**，所以不能沿用旧版现场计数解释。

下表前提：IPv4、NEW 会话、目标在对应模式代理范围内、命中相应 ACL 端口范围、未显式直连且未命中白名单；CHN guard 成功建立且 REJECT target 可用。非 443 UDP 列均排除 UDP53。TPROXY 表示生成规则选择本机透明接管，未证明 socket 已收包或远端成功；REJECT 不可用时可能降为 DROP，见下文。

| 主模式 | 同步档位 | UDP443 | 黑名单非 443 UDP | 普通 Game 非 443 |
|---|---|---|---|---|
| CHN=2 | 仅 QUIC=2 | filter REJECT | **filter REJECT，F03** | 不接管 |
| CHN=2 | QUIC+Game=3，有效端口 | filter REJECT | TPROXY | 所填端口 TPROXY |
| CHN=2 | 全量=1 | filter REJECT | TPROXY | TPROXY |
| GFW=1 / 全局=5 / 回国=6 | 仅 QUIC=2 | **插件不拦，F01** | **插件不拦，F03** | 不接管 |
| GFW=1 / 全局=5 / 回国=6 | QUIC+Game=3，有效端口 | **插件不拦，F01** | TPROXY | 所填端口 TPROXY |
| GFW=1 / 全局=5 / 回国=6 | 全量=1 | **插件不拦，F01** | TPROXY | TPROXY |

“QUIC+Game 无有效端口”同仅 QUIC 降级。同步关闭不代表全面阻断 UDP；一般仍回系统转发，CHN guard 对它负责的范围另行限制。Game 指指定端口功能，不能与主模式/ACL 的“游戏模式”混为一谈：非 SS 的游戏模式/ACL 已先归一为 CHN，这是既有设计，不是本轮新问题。

**依赖 filter 的三个边界：** [2435](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2435) 先允许 ESTABLISHED；[2399](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2399) 的 REJECT 不可用时回退 DROP；chnroute 未就绪或 guard 安装失败不会挂入口。因此不能承诺所有旧会话立即回退、不能承诺“毫秒级”，也不应为此清空整个路由器 conntrack。应用是否支持 TCP 回退还取决于应用自身。

### 5.4 DNS 是相邻链路，不等于 UDP 同步成功

1. 节点 bootstrap：[ss_dns.sh:109](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:109) 负责限时解析和回退，得到实际 resolver、选中 IPv4、全部 A；IP 检查任务现在即使旧 IP 仍有效也刷新新增 A/解析器。
2. LAN DNS：UDP53 先退出 TPROXY，交给 DNS 劫持和本机 dnsmasq，避免普通 DNS 被错误当作游戏 UDP。
3. 国外 DNS：常用方案为 `dnsmasq → dns2socks → 127.0.0.1:23456 的 Xray SOCKS → DNS 上游`；DNS7 则使用受控回环 dokodemo UDP DNS 入站。DNS7 不是被裁掉的 Xray DNS app。
4. 状态：本地进程/监听就绪、DNS 劫持规则就绪、实际一次查询成功是不同状态；后台查询 ready 可能含缓存，不证明每次均完成无缓存远端往返。

用户此前确认的 `nslookup www.google.com 127.0.0.1` 返回 A/AAAA，仅证明当次本地查询成功；旧快照的 degraded 不能再直接解释为持续故障。AAAA 答案也不证明 IPv6 流量由插件代理。

## 6. Merlin 380 上该保留什么，限制在哪里

| 层 | 当前结论 | 稳定性/扩展方向 |
|---|---|---|
| 老内核 TPROXY | 能力需要模块、规则、RPDB、透明 socket 共同满足；Xray 与 HY2 实现不同 | 保留 Xray 用户态 UDP 会话路径和失败降级，不因内核老就全部禁用 UDP |
| HY2 透明 UDP | 本项目既有实现因旧内核 UDP established socket 接管限制而禁用 | 保持当前边界；不要用 HY2 外层 QUIC 能工作推导其 LAN UDP TPROXY 可用 |
| UDP443 普通 Vision | 是 flow 行为，非 Linux 模块缺失 | 把“代理能力”与“拒绝促回退策略”分开；优先修 F01/F03 |
| iptables/ipset | 老用户态/模块能力有限；multiport 只有 15 槽，范围占两槽 | 保留端口校验、错误检查、批量集合写入与有界预解析；不要默认引入 nftables/eBPF/TUN 大改 |
| CPU/内存 | ARM 老设备的加解密、GC、每包规则和复制均有成本 | 优先指定实际 Game 端口，按需全量；用吞吐/CPU/RSS/抖动对照后再调参数 |
| 现代 TCP 功能 | BBR 等需要内核支持 | 换新版 Go/Xray 不能给 2.6.36.4 自动补齐；不要把开关存在当成功启用 |
| IPv6 | 目前透明分流主链为 IPv4；CHN 有独立 IPv6 外网限制 | [IPv6 guard:2299](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2299) 不等于完整 IPv6 ACL/代理；扩展 IPv6 必须作为独立项目验收 |
| 核心裁剪 | FakeDNS、Xray DNS app、Stats/API、部分路由/出站被裁掉 | 保持外部 dnsmasq/ipset 分流；不能仅加 UI 就恢复模块 |
| 二进制来源 | Source 提供的是修改版 ELF，当前树没有对应完整 Go 修改补丁/构建锁 | 固定 hash、来源、能力矩阵；更新前保留旧包及专项测试，版本号相同不代表构建相同 |

本轮再次确认 [内存函数:1265](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1265) 的低内存档仍为 80MiB，启动仍设 GOGC=50。用户此前实机也确认了这两个环境变量。GOMEMLIMIT 是 Go 管理内存软限制，不是 RSS 硬上限；不能凭 VmSize 大于 80MiB 判定失效。当前没有新的真机 GC/延迟/吞吐证据，暂不建议盲调 GC、bufferSize、connIdle 或关闭 CTF。

`connIdle=180`、内核 UDP conntrack 超时、服务器 NAT 超时、游戏心跳是不同层。已有监听/TPROXY 计数都不能单独证明长空闲回包稳定。CTF 模块存在也不能证明代理流量被硬件旁路，需要逐流证据。

## 7. 对照 Source，哪些改进不应回退

| 链路 | Source 4.38.3 | 当前 5.4.3 |
|---|---|---|
| 透明入站 | [1549](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:1549) 混合 tcp,udp，缺当前明确的 UDP tproxy sockopt | TCP redirect / UDP tproxy 分离，按实际 UDP 策略生成 |
| 核心检查 | [1842](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:1842) grep `Configuration OK`，启动结构先停旧 | 退出码判断、停旧前候选预检、内容身份缓存、正式监听归属验证 |
| UDP 路由 | [2680](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2680) 直接加 fwmark/table310 | 明确优先级、冲突识别、归属清理、失败降级 |
| 模式语义 | [2687](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2687) 仅建主模式链，随后统一按非 chnroute 接管 | 预建各模式链，按 GFW/CHN/GLO/HOM 和 ACL 分发 |
| UDP 入口 | [2714](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2714) 不限接口挂全 UDP | br+、按档位/黑名单导入，适合控制老设备负载；本版 F03 需修 |
| 黑名单 UDP | [2689](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2689) 所有端口强制代理 | 本来保留相同契约；本版 QUIC 归零导致非 443 回退 |
| 节点 IP 轮换 | [ss_reboot_job.sh:106](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/scripts/ss_reboot_job.sh:106) IP 相同不再处理 | 即使 IP 不换也刷新有效 DNS/所有 A，避免不必要重载 |
| 自定义配置 | [1828](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:1828) 普通路径只装 outbounds；原测速另有顶层语义 | 主运行/测速一致采用共享 outbounds-only；仍需解决默认出站 F02 |
| 切换失败 | [3020](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:3020) kill 后再解析/生成 | 前置配置验证已改善；DNS/实际启动失败仍无最后成功代理恢复 |
| 可观测性 | 没有当前 token/owner/revision 完整机制 | UDP 规则、RPDB、owner、计数、新鲜度更细；DNS 发布与 active 身份继续补齐 |

Source 可用于厘清继承行为与功能意图，不能作为“原版有所以应原样搬回”的依据。回退单入站、无检查规则下发、旧聚合或无限全量 UDP，会丢掉已经验证的改进。

## 8. 可扩展功能与应暂缓的方向

本轮 Xray hash 与先前 5.4.1/5.4.2 能力实验一致，下面对较远扩展沿用 [核心能力报告](/C:/Users/Zen/Repos/Codings/Merlin/docs/architecture-5.4.1/05-source-xray-capability-review.md) 与 [二进制证据](/C:/Users/Zen/Repos/Codings/Merlin/docs/architecture-5.4.1/06-xray-binary-evidence.md)，没有把历史 49 项探针冒充本轮重跑。主链和新增字段边界已本轮复测。

| 方向 | 判断与条件 |
|---|---|
| 保持 TCP/RAW + Reality + 普通 Vision | 第一优先；修策略、身份、失败恢复，不需要为本轮问题换 flow |
| Game UDP | 保留非 443 指定端口，补真实回包/空闲恢复/负载测量；界面分别表达 QUIC 处理和 Game 可用性 |
| 统一有效配置模型 | 值得优先做：默认出站、端点集合、flow 能力、实际 UDP 档位共用一个解析结果，避免 UI/检测/生成各自猜测 |
| TLS 证书 pin | 当前核心先前已验证正反 pin；可以补普通 TLS 表单 `pinnedPeerCertSha256`，不作为 Reality 的必需字段 |
| Reality publicKey/password 别名 | 当前 publicKey 正常使用；没有紧急改名必要，可补输入兼容。43 字符检查验证格式，不能证明与服务端配对 |
| Reality 高级签名字段、新 VLESS 加密 | 核心历史配置探针接受部分能力，但无完整远端兼容证据；保留研究项，别扰动现有 none+Reality 主链 |
| XHTTP | 当前包有相应能力，值得按真实需求独立接入；先用空 flow，明确 mode/path/host、所有上下行端点 DNS/绕行、主运行与测速一致，再真机验收 |
| gRPC + Reality | 当前配置通过，残留 Vision 被清掉；核心会警告 gRPC deprecated，不宜作为新主力性能优化方向 |
| WS + TLS / HTTPUpgrade | 兼容或按需评估；不能套用普通 TCP Vision 的结论；WS + Reality 应继续拒绝 |
| 自定义多出站/多端点 | 仅查看跳过 `tag=fragment` 后的第一出站，取其首个 vnext/server 地址；不会继续寻找后续可识别节点或枚举 downloadSettings。先修 F02 和端点枚举，再谈扩展 |
| FakeDNS / 核心 DNS / Stats API / WireGuard | 当前裁剪包不具备完整能力，放弃仅改页面接入的路线；真正需要则是换构建与平台评估 |
| 旧 h2/http、旧 QUIC transport | 当前核心已移除的能力不恢复；“旧 QUIC 传输移除”与“代理应用 UDP443”是两回事 |
| mKCP | 历史包内实验能发包，插件主动不提供；不是老内核绝对不支持，但不属于本次 Reality 主链优先项 |
| HY2 UDP / IPv6 全面透明代理 / 聚合调度 | 暂缓；需要独立平台/规则/状态/失败恢复设计，不能顺手恢复旧功能 |

`allowInsecure` 修改版兼容行为只影响普通 TLS 校验，不能修复 Reality key、shortId、serverName 配对。Source [380 说明](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/readme.md:10) 明确核心被修改/裁剪，但当前仓库没有对应完整补丁，不能宣称“已审核第三方全部 Go 源码”。

UI [5533](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:5533) 仍写“服务端与客户端均改为 xtls-rprx-vision-udp443”。官方该变体是客户端放行 UDP443 后去掉后缀的处理，不能笼统要求服务端也填同名变体；这属于次级文案准确性问题。用户当前不采用此变体，不把它列为修复主线。

## 9. 这次实际验证了什么

| 验证层 | 本轮结果 | 能证明什么 |
|---|---|---|
| Python 回归 | 15 个模块、172 tests，全部通过，无 skip | 新旧加固、路由/guard、UDP owner/漂移/RPDB、DNS、快照/锁、监听就绪、失败清理 |
| UI 回归 | 3 个 Node 脚本通过，其中完整保存回归 80 项 | 实际 ASP 脚本在 DOM/请求 mock 中的行为，不是浏览器渲染或实机 HTTP |
| 独立 UI 反例 | 同 ID/无 active 两种误报 + 不同 ID 正向；3 协议×3 密码路径 | F05 和 R5 的独立复核；临时 HY2 fixture 补齐必要带宽后最终通过 |
| UDP 规则对照 | 44 组真实函数生成场景 | 当前与 5.4.2 的模式/档位/ACL/名单/会话判定；F01/F03，不是实际 WAN 抓包 |
| UDP 状态 | 3 组发布 + 3 组 UI | 重建/运行/停止及代际混合的 R6 原反例已修 |
| DNS 生命周期 | R1/R2 原反例重放，2 个最终发布竞态，预检临时目录失败与 DNS 失败边界 | 修复是否有效、并发状态窗口、失败时是否保留旧服务；路由器动作隔离 |
| 真实进程终止 | 3 个自有进程 | TERM 正常退出、忽略 TERM 后 KILL、webtest 保留；测试进程已回收 |
| 真实 ARM 核心 | 14 个生成器场景：8 接受并过核心测试，6 个非法输入按预期拒绝；另真实生成公钥通过 | 手动 Reality/Vision、隐藏 Mux、非法 key/UUID、残留 flow 等；不是服务端认证验收 |
| 自定义真实流量 | 两种排序×主/测，另 5.4.2 反例；本地 HTTP 正反对照 | 默认 freedom 的确能直接转发；合法 JSON 不保证所选出站正确 |
| 包与语法 | 25 个二进制 verify；12 个 shell 文件 Bash 语法通过；git diff --check 通过 | 未 build/sync；Bash 语法通过不等于所有旧 BusyBox ash 运行语义已实机覆盖 |

复核命令主要为 `PYTHONDONTWRITEBYTECODE=1 PYTHONPATH=tests python3 -m unittest ... -v`、`node --test tests/test_ui_save.cjs tests/test_ui_socks5.cjs tests/test_ui.cjs`、`python tools/build_package.py verify`。隔离测试与日志均在 [TEMP 证据目录](/C:/Users/Zen/AppData/Local/Temp/merlin543-review)，关键文件为：

- `regression.log`、`ui-regression.log`、`ui-extra-results.json`。
- `udp/verify_rules.py`、`udp/rules-results.json` 和逐场景生成规则日志；`state-results.json`、`ui-results.json`。
- `dns-lifecycle/results.json`、`old-counterexamples-results.json`、`precheck-boundary-results.json`、`kill-results.json`，旁边保留复现脚本。
- `xray/results.json`、`xray/extra-results.json` 及生成 JSON、局部运行脚本。

现有 tests 全通过和本报告发现缺口不矛盾：新测试明确断言“普通 Vision 仅 QUIC 时关闭 mangle”，却没有检查黑名单非 443 的旧契约；fragment-first 测试检查了解析地址，没有检查最终默认出站。需要在未来修补时增加外部可观察结果和错误配置的正反对照，避免仅复述实现。

## 10. 后续投入顺序与实机验收门槛

1. **先修 F01/F03：** 统一普通 Vision 的 UDP443 拒绝范围，保留非 443 的有效同步能力；所有主模式与 ACL 的实际包去向一致。它们最直接影响当前使用链路。
2. **自定义用户先修 F02：** 默认出站的生成、识别、bootstrap、测速统一。只用手动节点可后置，但扩展 XHTTP/多端点前必须解决。
3. **补 F04/F05：** DNS 发布锁与完整运行配置身份，避免把旧实例、新候选和旧观测混在一起。
4. **再做受控切换保护：** 可安全前置的 DNS/端点准备与最后成功配置恢复，减少一次配置或网络抖动使整个服务关闭。
5. **最后做性能和新协议：** 基于 Merlin 实机数据优化，不用同一轮改 GC、缓存、超时、全量 UDP 和核心版本。

对用户当前普通 Vision 使用方式：若主模式是 CHN，使用“QUIC+Game + 实际需要的非 443 端口”比无差别全量更适合老设备；这只是当前路径判断，未替用户改配置。若是 GFW/全局，不应把 5.4.3 的 QUIC 自动跳过当作已解决出口一致性。没有游戏/非 443 UDP 需求时，也不要把打开“仅 QUIC”解释成真正代理 QUIC。

发布前建议至少完成以下实机验收；本轮未执行，不能写成已通过：

| 实机项目 | 需要同时观察的结果 |
|---|---|
| TCP/Reality 基础 | 真实服务器握手、出口 IP、下载/浏览、长连接和重新连接 |
| UDP 非 443 | 可控 echo/真实游戏，双向多包、源端口稳定、短空闲与超过 180 秒空闲恢复 |
| UDP443 策略 | LAN/WAN 抓包、TPROXY/guard 计数、浏览器实际回退耗时、出口 IP，覆盖 CHN 和全局/GFW |
| 模式/ACL/名单 | 白名单、黑名单、直连设备、不同设备模式与范围；不误拦国内或明确直连流量 |
| 生命周期 | 连续切换/停启/WAN 重建、坏 key、DNS 失败、规则失败，确认旧代际不回写、页面与真实配置一致 |
| 长时间资源 | CPU、RSS/Go 内存、conntrack、UDP 丢包/抖动、峰值与恢复；既有 GOGC=50/80MiB 作为对照 |

最终定位：当前 TCP 主链的结构与防错值得保留；非 443 UDP 的 TPROXY 骨架也无需推倒。5.4.3 首要工作是收紧新 UDP 策略的适用范围和运行状态一致性，然后才是平台受限条件下的性能与协议扩展。

## 11. 用户补充的 5.4.3 实机快照复核

来源：[运行状态附件](</C:/Users/Zen/.codex/attachments/968e580e-79ca-4ca8-9c91-0a38b0ed941d/Pasted text.txt>)。附件原始路由器时间为 `2026-12-03 14:59:40`，UDP 探针为 `14:59:55`；这里保留设备原文时间，不当作审计所在地时间。本文复核时本地仍是提交 `7015fc2`，没有操作路由器。

**这份现场证据支持：当前使用 CHN + 普通 Vision + 有效 QUIC+Game，UDP443 由 filter 拒绝，所选非 443 UDP 继续进入 TPROXY。没有先测试 QUIC 代理、失败再切换的过程。**

| 项目 | 现场值 | 可以得出的结论 |
|---|---|---|
| 主模式/核心 | 大陆白名单；Xray 26.6.1，PID 32436 | 属于存在 CHN guard 的模式，F01 的非 CHN 条件不成立 |
| 协议摘要 | vless / tcp / reality / xtls-rprx-vision / mux off | 磁盘配置符合用户主力组合；摘要没有直接证明 PID 加载的内容与磁盘逐字相同 |
| UDP 档位 | quic_game；7777-7778,27015,3478 | 有效非 443 端口保留，未走 F03 的仅 QUIC/无有效 Game 归零分支 |
| UDP 入链规则 | br+ 的上述 Game 端口 + black_list；没有普通 UDP443 入口 | 普通 UDP443 从开始就不导入该 mangle 链 |
| UDP443 拒绝 | filter/SHADOWSOCKS_FWD_CHN：12 包、15336 字节，REJECT icmp-port-unreachable | 拒绝规则确实命中了应拒绝的 UDP443；不是仅有规则但从未生效 |
| 非 443 UDP 接管 | Game 入口 105 包/6156 字节；CHN 非大陆 TPROXY 同为 105/6156 | 这次较早采样的规则计数吻合，命中了本地透明接管目标；不是远端成功回包证明 |
| 后续现场探针 | TPROXY=109，Game入口=109，flow，最近23秒新增23包 | 后续仍有接管命中；与前面105属于不同采样时间 |
| UDP 路由 | pref100，fwmark0x7→table310，local default dev lo | 与当前插件预期策略路由一致 |
| UDP listener | owner记录 PID32436/fd9/inode11980671，udp6记录同inode、端口3333 | 记录与监听相互对应，现场探针通过本地检查；udp6通配监听本身不等于完整IPv6透明代理 |
| TCP | CHN black_list REDIRECT=1，非chnroute REDIRECT=143 | TCP代理入口有命中；NAT计数不代表全部TCP数据包，也不能把它们对应为那12个UDP包的回退连接 |
| DNS | dnsmasq存活、UDP53、fastlookup on、语法检查exit0；ready/startup 14:58:21 | 组件和启动时查询状态正常；不是14:59:55重新查询成功的证据 |
| 资源 | RSS25096kB约24.5MiB，VmSize约572.3MiB，9线程；conntrack972/300000约0.324% | 本次未显示RSS异常膨胀或conntrack条目接近上限；没有CPU/吞吐/长期趋势结论 |

### 11.1 三处计数差异不是这份快照中的故障

**mangle 的 UDP443 RETURN=0，但 filter 拒绝=12：** 普通 UDP443 不匹配所填 Game 端口，也没有独立443 hook；黑名单入口计数为0。因此这些包无需先经过 mangle/SHADOWSOCKS 的443 RETURN，就会进入后续正常转发路径，再被 CHN filter 拒绝。这两处计数不要求相等。

**前面105，后面109：** [诊断脚本:360](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:360) 先打印规则，随后 [420](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:420) 才调用 UDP 探针。它是顺序采样，不是原子快照；期间计数增加与输出相符，不能把4包差值算作丢包。

**prev仍为86，当前109：** `109-86=23`，与报告增量一致。[udp.sh:245](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:245) 在至少60秒、首次基线或计数回绕等条件下才推进保存基线；当前窗口23秒，继续保留86符合代码。这里的prev更准确是“计算增量使用的保存基线”，不是每次打开诊断都立即变成最新109。

### 11.2 仍不能从这份快照推出的结论

- 12是UDP443规则命中包数，不是12个QUIC连接，也没有载荷解析证明每包都是QUIC；没有浏览器时序，不能声称TCP回退已完成或只耗时毫秒级。
- 109是本地TPROXY计数；需要实际业务或服务器回包才能确认UDP往返。3478等端口可以承载STUN等业务，不能仅凭“Game”标签认定是真实游戏流量。
- filter另有6包非443 UDP RETURN，符合指定端口以外保留直连的策略，不能据此认定漏代理；另有1包TCP REJECT，只能证明guard挡住一个到达此处的TCP包，缺少五元组/conntrack信息，不能确定原因。
- ESTABLISHED RETURN=100不是100个UDP443包，不能把它当成已经证实的QUIC泄漏；该豁免边界仍然存在，但快照未标出其中的协议/目标。
- DNS字段仍是startup 14:58:21，而当前代码有诊断复测入口。附件没有给出generation、跳过原因或部署脚本hash，无法判断为何未显示recheck；不要把它误报为DNS失效，也不要把旧ready当成刚刚复测。
- 本次进程资源行没有GOMEMLIMIT/GOGC。先前用户实机曾确认50/80MiB，但不能据此证明这次PID32436的环境；也不能仅凭诊断未输出断言参数没有生效。
- Xray error日志为空与本链路一致：UDP443在防火墙阶段已被拒绝，未必进入Xray；即使其他路径触发普通Vision拒绝，其Info日志也不会出现在error门槛下。空日志不是所有请求成功的证明。
- 三个dns2socks PID仅凭本表不能确定是独立实例、线程表示或残留，需要各自cmdline/PPid和监听归属；没有依据要求直接杀进程。

**对当前实际配置的判断：** F01/F03这两个新增回归的触发条件均未出现在本快照，不能把它们描述为用户此刻已经遭遇的故障。现场已证明UDP443拒绝规则有命中、指定非443 UDP的本地接管也有命中；剩余未验证的是客户端回退结果、远端UDP回包和长期负载稳定性。其他配置/切换边界仍按前文保留，不因一份稳定运行快照撤销。

## 12. 第二份现场快照：更换节点后仍为普通 Vision

来源：[第二份运行状态附件](</C:/Users/Zen/.codex/attachments/a54de134-7f80-456f-994d-0c0c56c0fb3d/Pasted text.txt>)。设备原文时间为 `2026-12-03 15:37:07`，UDP探针为`15:37:12`。只读复核，本地代码仍为`7015fc2`。

**本次没有显示切换到 `xtls-rprx-vision-udp443`。磁盘配置摘要仍为普通 Vision，实际规则也仍跳过 UDP443 并由 CHN filter 拒绝；指定非443 UDP的本地接管保持活跃。**

| 项目 | 前份快照 | 本份快照 | 判断 |
|---|---|---|---|
| active node | 6 | 18 | 已选择并发布不同节点ID |
| Xray PID / starttime | 32436 / 126978382 | 19174 / 127199496 | 不是同一运行实例，不能跨两份快照相减累计计数 |
| config revision | 18a2… | 7095… | 配置身份已变化 |
| 协议/档位 | 普通Vision，CHN，QUIC+Game | 相同；端口仍7777-7778,27015,3478 | 没有该变体的现场验收证据 |
| UDP443 filter拒绝 | 12包 | 23包，29394字节 | 本实例的拒绝规则确有命中；不是累计新增11包的证明 |
| 后续TPROXY / Game入口 | 109 / 109 | 312 / 324 | 本次有部分入口包未选择代理，需按分流语义解释 |
| DNS | ready / startup 14:58:21 | ready / startup 15:35:10 | 各自为启动查询结果；仍未显示诊断复测来源 |
| RSS / conntrack | 约24.5MiB / 972 | 约25.6MiB / 1179（上限300000，约0.393%） | 本次没有显示RSS异常膨胀或conntrack接近上限，不能当成同实例内存趋势 |

### 12.1 Game入口324、TPROXY312，为什么不等于丢12包

三组数据相互对应：

| 采样 | Game入口 | TPROXY | 差额 |
|---|---:|---:|---:|
| 保存的增量基线 | 202 | 190 | 12 |
| 先打印的iptables规则 | 320（17364字节） | 308（16788字节） | 12（576字节） |
| 后运行的UDP探针 | 324 | 312 | 12 |

`324-202=122`，`312-190=122`，与“最近47秒新增122包”一致。当前观察窗口两类计数同增，没有差额持续扩大的证据。47秒小于基线正常推进的60秒窗口，prev继续保留202/190符合代码；采样与输出跨秒也不能按文本时刻推定精确执行耗时。

已展示的规则中，入口先按Game端口导入，再跳CHN；DNS53、UDP443、white_list RETURN均为0，CHN黑名单TPROXY为0，非chnroute TPROXY为308。[ssconfig.sh:2999](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2999) 只接管黑名单或非chnroute目标，属于chnroute且非黑名单的包会到链尾返回正常路由。因此差额最直接的解释是名单分流，而不是丢包。

但是各链顺序采样，没有逐包目的地址，不能声称已逐包证明12包均发往国内游戏服务器或最终直连成功。**入口和TPROXY不是发包/回包统计对，禁止用12÷324计算UDP丢包率。**

### 12.2 本次可确认与需要保留的边界

- UDP策略路由仍是pref100/mark0x7/table310/local dev lo；owner记录PID19174、fd9、inode12066750与UDP3333记录对应，现场probe为flow。没有出现本地监听缺失、规则未建立的报告。
- TCP非chnroute REDIRECT为214包；filter还有2包TCP REJECT。后者说明兜底处理过未被接管的TCP包，缺少五元组和连接状态，不能确定是持续故障，也不能假定是QUIC的成功回退。
- filter中23包UDP443被拒绝、9包其他UDP RETURN，符合当前普通Vision与选择性端口策略；端口集合“Game”本身不识别应用。
- DNS组件、UDP53、fastlookup挂载、配置语法均正常。query仍标记startup，不将其描述为本页刚完成的DNS复测；GOMEMLIMIT/GOGC仍未出现在资源行，原因未确认。
- Xray错误日志为空只表示没有该文件中的error级输出。没有服务端回包、客户端连接时序和负载记录，仍不能据此验收UDP往返、游戏延迟或长期稳定性。

本次优先结论是：节点运行身份已经改变，普通Vision的本地TCP/指定UDP分流有实际计数，UDP443继续拒绝；没有从这份快照中确认新增链路故障。若要判断游戏体验，下一层证据应来自具体游戏连接/目标端口、双向回包和延迟，而不是要求入口与TPROXY累计值完全相等。

## 13. 第三份现场快照与“国外 IPv4 不可用”排查

来源：[截图](/C:/Users/Zen/Desktop/Merlin/1.PNG)、[17:27运行状态](</C:/Users/Zen/.codex/attachments/d8bc00a9-2f4f-4799-92d6-3d14bfb66dfb/Pasted text.txt>)。截图显示国外 `IPv4 不可用`、绿色 `372 ms`、`17:25:58`；国内 `39.180.146.20`、绿色 `118 ms`。运行状态的设备时间为 `2026-12-03 17:27:31`，UDP现场采样为 `17:27:35`。这两个时刻不应混为一次原子采样。

**已确认：截图把“出口地址查询”和“网站连通性探测”并列展示。“IPv4 不可用”不是已经判定整个国外 IPv4 连接失败。完整前端隔离复现可同时得到这个标签与绿色372ms。现有附件没有出口报告、SOCKS owner和curl错误，因此还不能指定用户本次查询失败的具体网络原因。**

### 13.1 页面实际有两套数据链路

| 页面内容 | 代码数据链路 | 成功条件及证据边界 |
|---|---|---|
| 国外绿色372ms、17:25:58 | `/ss_status` → `connectionReading(lines[0])` → `ss_state2` | 前端提取返回文字中的毫秒数和时间，不执行出口IP查询；17:25:58属于这份连通性结果 |
| 国内绿色118ms | `/ss_status` → `connectionReading(lines[1])` → `ss_state3` | 同上，与Bilibili/PConline出口查询独立 |
| 国内/国外出口IPv4 | `/dbconf?p=ss_runtime` → `ss_runtime_exit_generation`、`ss_runtime_exit_report` → `showExitAddresses()` | 报告必须匹配当前代际、恰好三个字段且IP合法；否则等待或显示“不可用” |

前端依据：[connectionReading:3420](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:3420)、[/ss_status回调:3458](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:3458)、[出口显示:1316](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:1316)。截图国内地址有效，支持“该次出口报告匹配、国外字段无有效IP”的解释；仅凭截图仍不能还原原始report。

仓库内的 [foreign.sh:5](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/foreign.sh:5) 对 `www.google.com.tw` 执行 `httping -s -Z -c1 -f -t 3`，取第二行、匹配 `200 OK`、抽取耗时，写 `nvram ss_foreign_state`；`china.sh` 对百度执行同类检测。`LOGTIME` 在执行请求前记录。当前前端注释及返回格式与这条遗留链路一致；但固件侧 `/ss_status` handler 和脚本触发实现没有包含在本仓库，不能仅凭4–8秒前端轮询断言固件每次都完成了新探测。

Source 对照：[原foreign.sh](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/cru/foreign.sh:5) 的请求和成功判定相同；[原页面:2653](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/webs/Main_Ss_Content.asp:2653) 已轮询 `/ss_status`，直接展示返回值。5.4.3保留这一契约，改写状态呈现，并增加独立出口IP显示。Source没有当前 `ss_exit_ip.sh` 这条新增报告链路。

`httping`没有显式SOCKS参数；当前 [ssconfig.sh:921](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:921) 将Google台湾域名解析结果加入router集合，路由器OUTPUT另有接管规则。它和强制SOCKS的出口查询路径也不完全相同。绿色值不能解释为ICMP ping、纯节点RTT、UDP测试或LAN ACL/TPROXY全链验收。

### 13.2 国外出口为什么比网站可访问更容易报“不可用”

[ss_exit_ip.sh:18](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:18) 每次curl使用 `-4 -fsS --proto '=https' --connect-timeout 3 --max-time 6 --max-filesize 16384`，要求HTTP 200；没有 `--retry`。国外请求通过 [trace_ip:35](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:35) 强制 `--noproxy '' --socks5 127.0.0.1:端口`，前后检查监听实例是否仍存活。

[foreign_ip:48](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:48) 的实际顺序为：

1. 查询 `https://1.1.1.1/cdn-cgi/trace`。失败立即结束，不查询第二个地址。
2. 查询 `https://www.cloudflare.com/cdn-cgi/trace`。失败也结束。
3. 两边各提取一个合法IPv4，要求完全相同；两边都有有效loc时，还要求loc相同。缺少loc本身不一定失败。
4. 满足上述条件才发布国外IPv4。任一失败经 [73行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:73) 归并为 `foreign=-`。

**这是双端点一致性校验，不是主备回退，也不是两个独立服务商的冗余。** 国内才是Bilibili失败后回退PConline。国外两个地址均能访问但出口IP不同，也会显示不可用；此时可能是多出口或按目标分流，不能直接认定网络已断。

其他已核实依赖：`--socks5`在路由器本地解析域名，`-4`约束IPv4；curl仍校验目标Cloudflare的HTTPS证书。这与Reality握手和Xray改版保留的 `allowInsecure` 不是同一层，不能据此要求关闭目标证书校验。普通Vision限制的是代理UDP/443，这两次HTTPS查询走TCP，不受该UDP限制直接解释。

SOCKS保护依据：[ss_egress_socks.sh:27](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_egress_socks.sh:27) 校验generation、核心PID/starttime、SOCKS PID/starttime和实际端口；[ssconfig.sh:1918](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1918) 发布owner。这些保护应保留，不能为避免“不可用”绕过owner或静默改成直连。

### 13.3 本次确认的诊断及显示缺口

| 优先级 | 问题 | 可重复证明的后果 | 推荐方向 |
|---|---|---|---|
| P2 | 标签“IPv4 不可用”语义过宽 | 有效report内的`-`和runtime接口读取失败均能显示该词；绿色网站探测可同时存在 | 使用“出口IP未确认/查询失败”，将“状态读取失败”单列 |
| P2 | 丢失失败阶段 | curl stderr丢弃，HTTP/解析/IP不一致/owner失败均折叠成`-` | 保存有界reason、目标、curl退出码、HTTP状态及耗时；不记录节点凭据 |
| P2 | 单次失败覆盖上次成功 | 原worker在已有成功report时，下一轮一个端点失败就发布`-` | 同代际可保留带时间和“上次确认”标记的历史IP，有限重试；新代际不能冒用旧节点IP |
| P2 | 缺少样本年龄 | 2020年的成功连通性字符串仍显示绿色；匹配generation的出口report没有采样时间/TTL | 两种检测分别携带最近尝试/成功时间；过期变为未知/过期，不能维持当前成功语义 |
| P3 | 诊断按请求值列出不存在的mangle链 | 普通Vision＋仅QUIC主动降级后仍打印多行“No chain” | 按实际生效状态解释“本档位未创建”，把预期不存在与异常缺失分开 |

出口查询在 [启动收尾:3719](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3719) 启动一次，由 [cron:2061](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2061) 每5分钟刷新；前端轮询不会主动重查出口。报告 [81行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:81) 只有 `generation domestic foreign`，相同结果还会跳过写入。新增时间/原因时应在同一快照原子发布，继续保留当前生命周期锁和generation检查。

### 13.4 17:27运行快照的正确解释

- 当前是节点5、revision `f66dcbc5ca81929721646c7a4e61bfd6`、Xray PID19634，VLESS/TCP/Reality/普通 `xtls-rprx-vision`，Mux关闭、sniffing开启。
- 本次已从此前“QUIC+Game”变为请求“仅代理QUIC”。[普通Vision归一化:249](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:249) 将其有效UDP透明代理关闭，报告 `degraded_node/unsupported`；没有mangle链、table310规则或UDP3333监听符合此分支，不是本次TPROXY启动失败的证据。
- CHN filter确实拒绝了204个UDP443包（261K），还有5个TCP REJECT、21个其他UDP RETURN；TCP非chnroute REDIRECT为1001。204是包数，不是连接数，不证明浏览器每次都已成功回退TCP。
- 诊断脚本 [357行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:357) 仍根据已保存的UDP请求档位决定是否打印mangle，造成预期无链也输出“No chain”。
- DNS组件及语法检查正常，`ready`仍标记 `startup 17:16:16`；不能据此证明17:25或17:27的Cloudflare域名解析/HTTPS成功。Xray error日志空也不能证明每次出口探测成功。
- RSS27284kB约26.6MiB，11线程，conntrack644/300000。本次快照没有显示条目容量或常驻内存异常，但不足以验收长期负载。

前文F03所述“普通Vision＋仅QUIC关闭整个mangle”的配置条件在本快照中成立；没有黑名单UDP命中，仍不能声称用户已遇到非443黑名单UDP业务故障。它与本次出口地址查询问题应分别记录。

## 14. 对照 PluginPing：可以借鉴什么，哪些不能照搬

参考用户指定的 [PluginPing项目](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping)。本次核对的是HEAD `e572ee2` 上的**当前工作区**，其中有未提交修改，INI版本为1.0.17；未核对用户正在加载的DLL，不能把源码行为等同于已部署二进制验收。未修改该项目。

### 14.1 代码对照

| 环节 | PluginPing当前源码 | Merlin 5.4.3 | 审计结论 |
|---|---|---|---|
| 国内IP | Bilibili成功即结束，失败才查PConline；DirectNoProxy | 同样端点和先后关系，curl noproxy | 基本骨架已有，无需因参考项目再增加相同端点 |
| 代理IP | 两次Cloudflare trace均成功且IP/非空loc一致 | 同样严格双trace | 参考项目也会因任一端点失败而无法确认出口 |
| 失败信息 | 保存stage、target、HTTP状态、错误、耗时、代理摘要、detail | 一个`-` | 结构化诊断最值得补齐 |
| 临时失败 | 默认前两次保留上次身份、写诊断，第三次清理；确定拒绝的路由另外处理 | 一次失败即清空显示 | 可迁移有限容错思路，但增加历史标识/年龄，不能跨新节点混用 |
| 请求间隔 | DIRECT默认完成后10s，连续失败后退避；PROXY完成后约1s继续，受可见性约束 | 启动及5分钟cron | 老ARM不宜照搬桌面高频双HTTPS请求；可采用少量短重试后恢复低频 |
| 路由变化 | 请求前后核对NetworkEpoch，过时结果丢弃；确认出口推进ProxyEpoch | 最终短锁内复核generation，禁止旧实例发布 | Merlin已有正确基础，应扩展而不是重写掉 |
| TCP业务健康 | Google HTTPS generate_204作为指定业务探测，Cloudflare备用仅诊断，不会替Google失败“救绿” | 遗留Google台湾httping；新增出口查询独立 | 保持业务探测和出口身份分离，给目标/协议/时间明确标签 |

源码入口：[国内主备:241](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PluginPing.cpp:241)、[国外双trace:461](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PublicIpProvider.cpp:461)、[诊断字段:398](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PublicIpProvider.cpp:398)、[失败保留/清理:219](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PluginPing.cpp:219)、[默认值:27](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/ConfigManager.h:27)、[代理调度与代际:662](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PluginPing.cpp:662)、[业务状态隔离:598](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/network_src/src/PluginNetwork.cpp:598)、[备用仅诊断:935](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/network_src/src/PluginNetwork.cpp:935)。

PluginPing的TCP耗时是HTTPS应用请求至响应头的往返，不只是TCP connect。WinHTTP四阶段默认各3000ms也不是整轮严格3秒，不能替代Merlin现有curl全程最大6秒的边界。

### 14.2 针对Merlin的建议契约

建议将三个层次分别表达：①指定网站经哪条路径可达；②出口身份是否已确认；③LAN透明转发/UDP本地接管是否就绪。受控SOCKS成功只能证明该SOCKS业务路径，不能代替LAN透明转发验收。

出口快照可包含 `generation / checked_at / last_success_at / state / ip / source / reason`。建议状态区分等待、已确认、暂时失败但有历史结果、过期、来源冲突和读取失败。保留严格双trace作为“已确认”条件；若以后接受单源结果，只能明确标记“单源待核验”，不能静默改成同等成功。IP不一致应显示“出口不一致”并保留各端点证据。

这些是审计建议，尚未实现。PluginPing的 [EndpointStatus](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/StatusData.h:8) 也没有last_success/TTL字段，时间模型是对Merlin的补充设计，不能描述为参考项目现成具备。

不宜照搬的细节：

- PluginPing的Windows Auto代理、线程/WinHTTP/连接池/GetBestRoute2不适合直接搬进BusyBox shell。Merlin保持受控SOCKS、PID/starttime、generation及短发布锁即可。
- 默认约1秒PROXY刷新会持续产生两次新HTTPS连接，老ARM路由器宜用有限的切换后重试和正常低频刷新，具体频率需实机负载验收。
- PluginPing把DIRECT的country写成CN，把代理 `loc=CN` 折叠成N/A；新出口与DIRECT IP一致也可能判为拒绝路由。Merlin支持回国模式及国内节点，不能将这些桌面显示约定当成普适“国内/国外判定”。见 [RefreshProxy:325](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PluginPing.cpp:325)、[同IP判断:734](/C:/Users/Zen/Repos/Codings/TrafficMonitor/pluginping/ping_src/src/PluginPing.cpp:734)。
- `--noproxy`或DirectNoProxy只绕过应用显式代理，不能保证绕过下层透明路由；双trace相同也不单独证明一定跨境。当前页面的“国内/国外”是探测用途标签，不等于chnroute归属分类。
- PluginPing trace解析能接受IPv6；Merlin这条报告明确约束IPv4。暂不应把双栈结果混入同一个IPv4显示。

### 14.3 本轮验证与现场仍缺少的证据

本轮现有 `test_exit_ip.py` 6/6通过，包括真实procfs的SOCKS owner验收。TEMP对原完整worker做8组端点响应隔离验证：一致成功、首端点TLS失败、首端点超时、第二端点DNS失败、IP不一致、loc不一致、缺少loc但IP一致、此前成功后单次失败。已证明首端点失败不尝试第二端点、各错误均折叠为`-`、旧成功被覆盖。运行产物：[verify.py](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/exit-ip/verify.py)、[results.json](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/exit-ip/results.json)。

完整ASP fixture另复现4类状态：截图中的不可用与绿色372ms并存、旧成功时间仍绿色、runtime读取失败同样不可用、同代际出口报告无TTL。产物：[verify_exit_ui.cjs](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/exit-ui/verify_exit_ui.cjs)、[results.json](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/exit-ui/results.json)。这些是模拟响应/页面输入验证，未对路由器执行请求，不能把模拟TLS/DNS失败说成用户此次实际原因。

PluginPing另做最小纯策略实测：从当前 `PluginPing.cpp` 原文提取 `EndpointRuntime`、`ApplyEndpointRuntime`、`ApplyProxyTraceFailure`、`EffectiveResolveInterval`，直接包含现有头文件，用g++编译运行通过。第1/2次失败保留IP且不使身份失效，第3次清空/N/A并使身份失效；DIRECT失败后10s→60s退避、pending请求未完成不能比较/完成后可比较/清理均通过。未运行完整Windows worker、WinHTTP或RouteEpoch并发。产物及参考源码hash：[policy-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/pluginping/policy-results.json)、[verify_policy.py](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/pluginping/verify_policy.py)。这项实测只支持策略函数行为，不表示桌面频率适用于路由器。

最终只读复核：Merlin原基线中的130个程序/测试/工具/README文件SHA-256均未变化；Git仅新增本审计文档，程序diff为空。本轮97个本地文档链接目标均存在。PluginPing仅作读取及TEMP纯策略验证，既有未提交修改未被改动。

若要继续锁定本次现场原因，可在路由器运行下列只读诊断。它不调用出口worker、不写DBus/配置、不重启；会经当前owner记录的shared SOCKS请求两个目标，保留curl错误输出。owner只展示第一行，不输出后续插件参数。命令用于当前Xray共享SOCKS场景：

```sh
(
  probe_gen=$(dbus get ss_runtime_exit_generation)
  printf 'exit_generation=%s\n' "$probe_gen"
  printf 'exit_report=%s\n' "$(dbus get ss_runtime_exit_report)"
  sed -n '1p' /tmp/ss_exit_socks.owner
  read -r owner_gen core_pid core_time owner_mode socks_pid socks_time socks_port owner_extra < /tmp/ss_exit_socks.owner || exit 1
  [ "$owner_mode" = shared ] && [ "$owner_gen" = "$probe_gen" ] && [ -z "$owner_extra" ] || exit 1
  case "$socks_port" in ''|*[!0-9]*) exit 1 ;; esac
  for probe_url in 'https://1.1.1.1/cdn-cgi/trace' 'https://www.cloudflare.com/cdn-cgi/trace'; do
    printf '\nURL=%s SOCKS=127.0.0.1:%s\n' "$probe_url" "$socks_port"
    probe_body=$(curl -q -4 -fsS --proto '=https' --connect-timeout 3 --max-time 6 \
      --max-filesize 16384 --noproxy '' --socks5 "127.0.0.1:$socks_port" \
      -w '\nHTTP=%{http_code} TOTAL=%{time_total}\n' "$probe_url")
    probe_rc=$?
    printf '%s\n' "$probe_body" | awk '/^(ip=|loc=|HTTP=)/'
    printf 'curl_exit=%s\n' "$probe_rc"
  done
  printf 'exit_generation_after=%s\n' "$(dbus get ss_runtime_exit_generation)"
)
```

该辅助诊断为便于比较会尝试两个目标，和原worker首端点失败即结束不同；也没有替代生产脚本完整的PID/starttime/监听检查。若generation改变，不能把两次结果视为同一实例；若两端都成功且一致、页面仍失败，应继续核对owner检查、原report、计划任务及部署脚本一致性，而不是直接归因Cloudflare或Xray核心。

## 15. 第四份现场快照：17:50状态与17:27对照

来源：[最新详细状态](</C:/Users/Zen/.codex/attachments/018fa6ea-fe72-4904-a21d-52464d440ebf/Pasted text.txt>)。设备报告时间为 `2026-12-03 17:50:43`，UDP现场采样为 `17:50:46`；与上一份报告相隔23分12秒。本地HEAD仍为 `7015fc2`，程序未改。

**本份没有显示新的核心崩溃、内存增长或conntrack容量异常；TCP接管计数增加，普通Vision＋仅QUIC仍按已知策略关闭UDP透明入口。出口IPv4故障原因仍未由本份证明，因为诊断页没有输出该子系统的状态。DNS结果继续停在启动时间，应进一步核对复测为什么没有发布。**

| 项目 | 17:27 | 17:50 | 可以得出的结论 |
|---|---:|---:|---|
| Xray PID / 节点 | 19634 / 5 | 19634 / 5 | PID、节点及revision均相同，没有显示切换 |
| TCP非chnroute REDIRECT | 1001 | 2797 | 显示值增加1796，当前接管规则有命中 |
| CHN UDP443 REJECT | 204 | 229 | 显示值增加25，阻断策略仍有命中 |
| CHN TCP REJECT | 5 | 8 | 显示值增加3；缺少五元组与连接状态，具体原因未明 |
| CHN其他UDP RETURN | 21 | 60 | 显示值增加39，符合当前选择性直连策略 |
| Xray RSS | 27284kB | 26708kB | 约26.64→26.08MiB，下降576KiB |
| VmSize / 线程 | 586256kB / 11 | 相同 | 没有本次增长证据；虚拟地址空间不是物理内存占用 |
| conntrack | 644/300000 | 660/300000 | 当前约0.22%，没有接近条目上限 |
| DNS查询状态 | startup 17:16:16 / ready | 相同 | 到本次报告时已是34分27秒前的结果 |

表中的差值是两份输出数值相减。附件没有进程starttime、规则重建记录或连续监测，不能用相同PID严格证明期间没有重启，也不能把这些差值当作完整会话统计。NAT入口和filter拒绝不是相同采样总体，不能用8/2797等比例计算丢包率。

### 15.1 UDP现状保持不变

实际出站摘要仍为VLESS/TCP/Reality/普通 `xtls-rprx-vision`，Mux关闭，sniffing开启。`degraded_node / unsupported`、无mangle插件链、无table310规则、无UDP3333 owner/监听相互一致，符合 [ssconfig.sh:249](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:249) 将普通Vision的“仅代理QUIC”降为无UDP透明代理的分支。

这不是运行时先试QUIC、失败再动态切TCP，而是按节点能力预先跳过QUIC TPROXY，再由当前CHN filter拒绝匹配的UDP443；是否及多快改用TCP由客户端决定。非443游戏UDP在当前档位没有被透明代理，不能把日志中的unsupported推广为普通Vision不支持所有UDP。

“No chain”仍由 [ss_proc_status.sh:357](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:357) 按保存的请求档位打印，而实际已降级。这是已知诊断呈现缺口，未构成本次新增内核故障证据。

### 15.2 DNS旧时间比“ready”更需要注意

[ss_proc_status.sh:373](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:373) 只有找到helper和nslookup才调用 `ss_dns_recheck_runtime 0`，吞掉输出和错误，之后直接展示DBus字段。参数为0，所以不能用五分钟节流解释本页结果没有更新时间。

[ss_dns.sh:257](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:257) 的明确跳过条件包括：代理未启用、UDP token为 `rebuilding-*`、revision或exit_generation为空；查询前后guard发现enable/revision/generation变化也会不发布。若本轮正常完成发布，不论查询成功还是失败，[240行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:240) 或 [250行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:250) 都应写 `source=recheck` 并尝试更新时间。

因此本份没有“17:50上游DNS复测已成功发布”的证据。dnsmasq存活、UDP53监听、fastlookup挂载及语法检查exit0只证明各自本地条件。尚不能选定是跳过条件、部署脚本差异、DBus写入失败还是其他原因，也不能直接认定DNS业务已经故障。

有一个值得优先核对的共同条件：`ss_runtime_exit_generation` 缺失时，DNS recheck会跳过，[出口worker:59](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:59) 也不会执行有效代际查询。**这只是共同依赖，不是已证明字段缺失或已定位根因**；本附件没有这些字段，先前截图国内IP有效也不能直接证明17:50的代际状态。

### 15.3 下一步需要的最少只读信息

本份仍没有 `ss_runtime_exit_generation`、`ss_runtime_exit_report`、`/tmp/ss_exit_socks.owner` 或两个端点的curl错误，也没有新的页面截图，不能判断此前“IPv4不可用”是否已恢复。重复导出同一详细状态页不会补齐它未打印的字段。

可先在路由器终端读取以下状态，不执行apply/重启/worker、不写DBus或配置；owner只取无节点凭据的第一行：

```sh
for probe_key in ss_basic_enable ss_runtime_udp_token ss_runtime_config_revision ss_runtime_exit_generation ss_runtime_exit_report; do
  printf '%s=[%s]\n' "$probe_key" "$(dbus get "$probe_key")"
done
sed -n '1p' /tmp/ss_exit_socks.owner
command -v nslookup
```

若代际及owner信息齐全，再执行第14.3节的两路HTTPS只读诊断，以区分端点失败、响应冲突和状态发布问题。本轮仅比较附件并复核相关代码，未重跑此前测试，也未操作路由器。
