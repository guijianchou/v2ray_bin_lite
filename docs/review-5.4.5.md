# 5.4.5 审计：自定义 VLESS / Reality / Vision、QUIC 探测与故障回退

> 审计日期：2026-12-03，America/Los_Angeles。路由器日志中的时间保留设备原值。只审计、执行隔离验证并新增本文，没有修改程序代码、测试、配置、二进制或路由器，没有构建、提交、部署。
>
> 审计最初是 HEAD `311799e` 上的 5.4.5 工作区修改。期间外部提交为 `05255d70185836a50111cc9fff6d073e653793d1`，当时与初始 158 个受跟踪文件的 SHA-256 全部一致。随后外部追加 `290819e811ea87b27c4bba0123f5b242ec184304`，仅修改 README、`ss_dns.sh` 和 `test_544_quic_auto.py`；本文分别标明完整回归与追加 DNS 验证的范围。行号以后一提交为准。

## 1. 结论

**5.4.5 的正常工作链路已得到代码、真实 ARM 核心实验和用户实机日志的相互印证：自定义 JSON 保持普通 Vision 作为 TCP 出站，派生允许 UDP443 的出站，经真实 HTTP/3 探测成功后放行 QUIC。最新实机同时确认 LAN UDP443 进入 TPROXY、DNS 现场查询成功、出口 IPv4 探测成功。**

**仍不能接受 README“完整闭合 W1/W2、R1–R7”的结论。最重要的剩余问题是 guard 安装失败或运行中失效后的处置：部分分支仍放回系统转发，不能保证促应用回退 TCP。** 另有普通 Vision 静态回退误关黑名单非 443 UDP、自定义 JSON 归一化不一致、DNS 丢弃样本误报成功等可复现问题。

最新日志没有显示上述异常分支正在发生。应把“这次部署正常”和“全部故障情形已经修好”分开判断。当前架构值得保留，下一轮宜优先补齐异常处理，而非换核、改服务器 flow 或扩大代理范围。

## 2. 最新实机证据：22:32:53 状态采集与截图

来源：[最新日志](</C:/Users/Zen/.codex/attachments/eb331fa5-a3cd-4727-8855-3ad341bbaa89/Pasted text.txt>)；另结合用户提供的最新截图。截图文件可被后续截图覆盖，本文只记录本次可见结果，不复制其中节点身份信息。

### 2.1 已经证明的事项

| 环节 | 最新证据 | 解释与边界 |
|---|---|---|
| 运行模式 | 5.4.5、自定义 JSON、大陆白名单、QUIC 档、自动选项 1 | 与用户当前使用方式一致 |
| 核心身份 | PID `13897`，starttime `2035968` | SOCKS、UDP 核心和 QUIC 探针 owner 指向同一进程及启动时间 |
| 运行代次 | `1796308279-12997`，revision `5768564d9c28f93e6dc86221967526af` | 三类 owner、QUIC meta、出口报告一致；不是上一轮 PID 的残留数据 |
| 实际出站 | `vless / tcp / reality`，TCP flow 普通 Vision，UDP flow `-udp443`，Mux off | 普通 Vision TCP 与允许 UDP443 的派生出站确实同时存在 |
| 远端 QUIC | `passed / quic_allowed`，Cloudflare，`ver=3 code=200 ms=737`，22:31:28，`fail=0 pass=1` | 符合 HTTP/3 与预期响应校验，是真实 H3 样本，不只是端口存在 |
| LAN 接管 | UDP443 PREROUTING、CHN 跳转、CHN TPROXY 均 `1505` 包、约 `361K` 字节 | 新一轮运行已实际接管 LAN UDP443；回环 H3 探针不经过 `br+` 入口，不能把这些包都解释为探针自测 |
| 规则开关 | mangle 主链有 DNS53/白名单豁免，没有 UDP443 RETURN | 与 `quic_allowed` 一致，443 进入 TPROXY |
| 策略路由 | pref100、mark7 → table310，`local default dev lo` | 透明 UDP 的本地投递路径存在 |
| UDP socket | inode `388538`，owner 为上述 Xray，端口 3333 | `/proc/net/udp6` 和 `:::3333` 的显示本身不是 IPv4 接管失败；IPv4 TPROXY 已命中 |
| DNS | 22:33:04，`source=recheck`、`ready`、解析正常 | 本次现场复测成功；dnsmasq UDP53、fastlookup 挂载及配置 `--test` 均正常 |
| 出口 IPv4 | 22:31:31，`tool=ss-curl`、`cn=bilibili:ok`、`fg=dual:ok`、`fg_fail=0` | 私有 curl 已实际参与探测，不能再沿用“只安装、未使用”的旧结论 |
| 资源 | RSS `25680 kB`（约 25.1 MiB），8 线程，GOGC50/GOMEMLIMIT80MiB；conntrack `960/300000`（0.32%） | 此快照没有显示内存或 conntrack 耗尽；没有 CPU/吞吐/长时间采样，不能据此证明高负载稳定性 |

QUIC guard 计数为 0 与代理工作正常并不矛盾：成功 TPROXY 的包走本地 INPUT，不经过供未接管流量使用的 FORWARD guard。最新摘录没有完整 FORWARD 主链及所有 guard 子链，不能仅凭“1 references”证明所有顺序边界。

截图显示“有流量、1505 包”，详细页在 22:33:08 显示 `ok`、累计仍 1505、这一采样区间没有新增，二者一致：前者对应之前的采样增量，后者对应后一次。不能把 `ok` 解释成 QUIC 失败，也不能把累计计数解释成持续存在业务流量。

截图“国外 1401 ms”来自 [foreign.sh 的 httping](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/foreign.sh:5>)，目标是 `www.google.com.tw`。H3 的 737 ms 则是另一个目标、另一时刻的 curl 总耗时。两者都不是专用 UDP 游戏 RTT；不能拿这两项直接推断 QUIC 退化、节点丢包或内核瓶颈。

### 2.2 与上一份 22:13:37 日志的关系

上一轮 PID `14320`、generation `1796306961-13434`、H3 22:10:11 成功、TPROXY 累计 61；但 DNS 在 22:13:52 的新 `recheck` 为 `degraded`。最新一轮是重新启动后的新进程、新 generation，DNS 现在为 `ready`。

因此：DNS 失败在本次没有重现；不能把两个 generation 的 61→1505 当成同一计数器的连续增量，也不能把上一份 DNS 失败说成仅仅残留启动状态。它当时确实执行了现场复测。

最新追加代码把 DNS 目标从 Google 改为 `github.com`，失败后测 `www.wikipedia.org`；现场复测从一次 3 秒改为最多两次、每次 5 秒、中间 1 秒。它增加了容忍度和备用目标。README 把此前问题归因于 BusyBox nslookup 串行 PTR；现有日志没有原始 nslookup 输出、退出码与逐步耗时，**本轮不把该具体根因认定为已证实**。

代价是现场复测的查询等待预算约为 11 秒（5＋1＋5），另外还有进程处理及发布锁等待；11 秒不是详细状态页总耗时的硬上限。后续可优先完善分项耗时与失败原因，避免仅靠延长超时掩盖真实解析问题。

### 2.3 启动日志能说明什么

最新尾部实际是应用配置/启动日志：22:30:55 开始、22:31:02 生成自定义双出站、22:31:07 核心就绪、22:31:12 加载 TPROXY、22:31:16 guard 就绪、22:31:19 启动结束。脚本累计计时为 25 秒。22:31:28 H3 成功，随后出口探测成功。

这说明本次启动顺序及正常放行结果一致；日志没有软件包解压、逐文件校验等安装证据，也没有主动制造远端 UDP 失败、恢复后再次放行或游戏测试的记录。错误日志为空只表示没有记录 error 级事件；普通 Vision 拒绝 UDP443 是 Info 级，不能单独以空错误日志证明所有 UDP 均成功。

## 3. 上轮问题逐项复核

| 上轮编号 | 5.4.5 结论 | 本轮验证 |
|---|---|---|
| W1：跳过首个 fragment/freedom 后选择代理，TCP 与探针出口不一致 | 原反例已修复 | 自动资格与生成器都要求实际 `outbounds[0]`；fragment-first/freedom-first 被排除，正常主出站及其辅助 fragment 依赖保留 |
| W2：派生出站继承 Mux，UDP443 被本机拒绝 | 原反例已修复 | 自定义 UDP 副本 `del(.mux)`；真实 ARM Xray 向本地 TLS 记录器发送 Vision/XUDP command3，未出现旧 UDP443 本机拒绝 |
| R1：guard 失败后仍让 UDP443 返回系统路由 | **未闭合，P1** | 新增了错误/降级状态，但启动失败、运行中丢失、查询失败/空输出/顺序失效均有剩余反例 |
| R2：规则基线写失败使状态机锁死 | 主要反例已修复 | 开门、关门两方向写失败均回滚 gate；恢复写入后下一轮可自愈；缺 baseline 与同 policy 漂移也会拒绝提交 |
| R3：探针端口耗尽未恢复普通 Vision 静态保护 | 原反例已修复 | 恢复 `SS_VISION_NO_UDP443=1`；guard 正常时拒绝 443，有效 Game/黑名单非 443 仍接管；静态路径旧 F03 另见下文 |
| R4：确认轮证书/站点错误被当成路径失败 | 原反例已修复 | 首轮路径失败、确认轮 curl60，最近成功仍在 TTL 内：保持 `quic_allowed`、标 `probe_error`，没有新增 443 RETURN |
| R5：meta 写失败破坏出口缓存失败次数上限 | 缓存反例已修；同代发布一致性仍部分不足 | meta 失败时 worker rc1，旧外国 IP 清为 `-`；report/meta 两次写之间仍可读到混合快照 |
| R6：DNS 旧 worker 晚写覆盖停止状态 | 原反例已修复 | 两独立进程与真实 flock，分别控制发布先得锁和停止先得锁，最终均 off、generation 删除 |
| R7：详细状态把实际 QUIC 开关打印为 0 | 原反例已修复 | 直接读取 DBus，新实机日志为 1；新增 DNS 复测文案存在另一个丢弃样本误判问题 |
| BusyBox 命令检测 | 修改方向及已测路径成立 | `type`/路径查找替代 `command -v`；禁用 command 的 Bash/Dash 实验通过；最新实机确认 ss-curl 和环境诊断可用 |

“原反例已修复”指已复测的具体触发条件，不等于所有读写错误或全部协议组合均验收。尤其 W2 只去掉派生 UDP 出站的 Mux，用户自定义 TCP 主出站的 Mux 仍按其原值保留；本次实机主出站恰好为 off。

## 4. 仍需修补的可复现问题

### F545-01 / P1：guard 失效后的降级仍可开放系统转发

代码：[启动失败处理](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3304>)、[清除 UDP 接管](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3319>)、[运行时 guard 校验](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:226>)、[同策略缺失处理](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:304>)。

已复现四类入口：

1. 普通 Vision、自动开启、仅 QUIC，guard 安装失败：脚本停 auto 并清空 UDP 规则/路由。GFW、全局、回国场景得到插件 `mangle RETURN + filter RETURN`；CHN 的 ESTABLISHED 也失去早期 guard。系统后续规则若允许，流量可按系统路由转发。
2. 普通 Vision、有效 Game：保留非 443 Game/黑名单 TPROXY，但移除 443 hook；guard 同时失败时 443 仍返回系统路由，文案却说“跳过 UDP443 促回退 TCP”。
3. 已经 `prefer_tcp` 且 443 RETURN 存在，运行中 guard 被移除：即使 FORWARD 查询成功并明确没有 guard，worker 只发布 `probe_error/guard_missing`，保留原 gate，未消除开放路径。
4. `quic_guard_present` 把 `iptables -S FORWARD` 失败或空输出当成功；只找 jump 字符串，也接受位于 ESTABLISHED ACCEPT 之后的 hook。完整 worker 在这些条件下仍可新增 gate、发布 `prefer_tcp`。

这不是“Xray 自己会转 TCP”的问题：RETURN 只是停止该链处理，既不拒绝 UDP，也不触发应用改协议。**只有有效拒绝/阻断，或者继续可靠接管，才与预期相符。** 本轮证明的是规则结果；未做实际 WAN 泄漏抓包，不能断言用户本次正在直连。

建议：把 guard 有效性、gate、基线保存和最终状态作为同一提交条件。查询失败必须视为未知/不可用，验证完整挂接顺序与必要子链；切换前缺 guard 应保留已验证的接管，已处于 bypass 时则恢复可验证接管或安装符合 ACL/名单的临时拒绝。不能以“清空规则＋更新提示”作为回退完成。测试需断言最终包路径，而不仅是 `AUTO=0` 或清理函数被调用。

### F545-02 / P2：普通 Vision 静态回退误关黑名单的非 443 UDP

代码：[ss_apply_vision_static_fallback](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:284>)。

auto 关闭或退出自动模式后，普通 Vision＋仅 QUIC，或 QUIC+Game 但 Game 端口无效，会把整个 `ss_basic_udp_sync` 设为 0、清空 `mangle`。原来“仅 QUIC＋黑名单目标 UDP”中的黑名单非 443 部分一起消失。

原函数规则模型验证黑名单 UDP27015：正常自动模式为 TPROXY；静态回退后，全局等模式返回系统路由，CHN 由 filter 拒绝而不是代理。有效 Game 下可保留这些流量，不能把问题泛化成全部游戏不可用。

Source 的 [黑名单 UDP 规则](</C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2689>) 是全端口 TPROXY；这不是原项目要求禁用所有黑名单 UDP。建议分别计算“是否接管 443”和“是否保留 Game/黑名单非 443”，不要用一个 `mangle` 开关表达两件事。

### F545-03 / P2：自定义 JSON 的空数组＋旧字段归一化不一致

代码：[有效出站提取](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:28>)、[普通 Vision 检测](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:42>)、[自动资格](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:70>)。

触发输入结构：`{"outbounds":[],"outbound":{有效的普通 Vision 出站}}`。提取器允许空数组时回退旧 `outbound`；另外两处使用 jq `//`，空数组并不会触发回退。

用实际初始化与生成链复现：`ACTIVE=0 VISION=0 ORIG=0 MANGLE=1 REASON=custom_json`；实际生成普通 Vision UDP 入站，没有派生出站/路由，也没有静态 443 RETURN，UDP443 进入随后会拒绝它的普通 Vision 核心路径。

这是限定输入的边界问题；用户截图的正常非空 `outbounds` 不受影响。建议所有检测都读取同一份已规范化出站数组，避免“资格检查用一套、生成用另一套”。

### F545-04 / P2：DNS 旧样本被丢弃，却显示“解析正常”

代码：[最终失败发布结果处理](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:280>)、[详细状态文案](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:395>)。

查询过程中 generation 改变，helper 正确拒绝发布过期结果，但把“丢弃”转换为返回 0。详细状态脚本将 0 统一解释为“已执行（解析正常）”。原 helper＋原显示函数已复现：实际查询失败、旧 degraded 状态保留，页面却输出本次解析正常。

建议独立表示成功、失败、跳过/失效；generation 不再匹配的样本不参与健康结论。最新实机 `ready / recheck 22:33:04` 有更新后的状态与时间，**不能将它直接归入这个反例**。

### 4.5 较低优先级加固与既有边界

| 项目 | 已验证情况 | 建议 |
|---|---|---|
| 重建窗口 | `kill_process` → `flush_nat` → 清 guard → 重装；阶段模型中重建间隙 UDP443 的 mangle/filter 均 RETURN | 切节点/重载需单独设计过渡保护；本轮没有测量真实窗口时长，不用启动日志间隔冒充抓包结果 |
| baseline 校验依赖缺失 | [RULES_AWK 不可读时](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:257>) 跳过协议；AWK 与 baseline 都缺失的完整 worker 仍可删 gate 并发布 passed | 缺验证器时禁止切换，输出明确安装/文件异常；属于异常文件缺失场景，不否定正常 R2 回滚已修 |
| 同代出口快照不一致 | [meta 先写](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:261>)、[report 后写](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:270>)；两次写之间能读到旧有效 IP＋新 `ip_mismatch` | 统一快照或加入同代递增序号与读者一致性检查；generation 只能隔离不同运行代次 |
| DNS 原因可观测性 | 当前持久状态只有 ready/degraded、来源、时间，查询输出丢弃 | 记录目标、耗时、退出码、是否超时/无 IPv4，才能区分解析失败与 BusyBox 输出/等待问题 |
| `network: raw` | 实际 ARM 核心接受，当前自动资格只接受 `tcp` | 可作为后续兼容扩展，先验证别名及 header 处理再开放；不是当前 `network:tcp` 的故障 |

## 5. 当前完整链路与协议边界

### 5.1 配置、资格、启动

1. UI 保存节点、同步 UDP 档位及独立的 `ss_basic_quic_auto`；界面选项不等于最终有效状态。
2. 后台快照归一化，仅 Xray/VLESS、TCP 非 HTTP header、TLS/Reality、两种 Vision flow、档位 2/3 进入自动模式。自定义 JSON 要求实际默认出站为单 vnext、单 user，并且不占用 `agentout-udp` tag；允许保留其他辅助出站。
3. 自动模式保留 TCP 原 flow，临时取消普通 Vision 静态跳过 443；静态模式依原规则处理，不能把自动开关的行为套到 auto off。
4. 候选配置预检后，在 23461–23470 范围挑两个空闲 UDP 探针端口，实际生成配置仍经过最终验证。端口耗尽会停自动并恢复静态策略。
5. 自定义主运行只提取 outbounds，重建插件的 inbounds、policy、log 和必要 routing；并不原样执行用户 JSON 的任意顶层 routing/dns。派生 UDP 出站复制实际主出站、改 tag/flow、去掉 Mux，保留其 Reality 参数、服务器和 `dialerProxy` 依赖。
6. 启动单个 Xray，核对 PID、starttime、端口 owner；添加 UDP3333、mark7/table310、模式和 ACL 链，自动模式初始 443 RETURN 配合 filter guard。
7. 发布 generation/revision/owner，启动后台 H3 worker，并配置每五分钟 cron。停止/重建清旧身份；worker 在提交前重新核验身份、锁与规则基线。

依据：[资格入口](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:243>)、[选探针端口](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1371>)、[自定义派生出站](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:307>)、[定时探测](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2147>)。

### 5.2 三条路径要分别验收

```text
TCP 业务：
LAN TCP → nat/PREROUTING → 白名单/SSH/ACL/模式
        → REDIRECT3333 → in-redir → 原默认出站
        → VLESS + 普通 Vision + Reality（TCP）→ 服务端目标 TCP

QUIC 已放行：
LAN UDP443 → mangle/br+ → DNS/白名单/ACL/模式
           → TPROXY3333 + mark7 → table310 local → INPUT
           → in-tproxy → agentout-udp → XUDP 经 VLESS/Reality 的 TCP 连接
           → 服务端发 UDP → 目标 QUIC

主动 H3 样本：
ss-curl --http3-only → --connect-to 127.0.0.1:探针端口
                    → 固定目标 UDP bridge → agentout-udp
                    → 同一服务端 → Cloudflare/Google 的 UDP443
                    → HTTP/3 响应与证书校验
```

H3 的 `--connect-to` 保留目标 HTTPS 主机名/SNI；直接往回环桥发送 UDP，绕过 LAN 的 TPROXY、mark 与路由检查。因此 H3 成功与 LAN 本地接管成功需要两种证据；最新日志恰好同时提供 H3 成功和 1505 包 LAN 接管。

该桥把目标域名交给代理链，curl 的 `-4` 只约束其连接的本地 IPv4 桥，不证明服务端到探测网站一定使用 IPv4。服务端选择 IPv6 的探测与某个客户端解析到 IPv4 的网站仍可能有差异。

### 5.3 优先 TCP 与恢复

初始阶段并非先把每个用户 QUIC 请求拿去试错：用户侧先保留 443 RETURN＋guard 拒绝；后台独立 H3 样本通过才撤掉 RETURN。

Cloudflare H3 成功即完成该轮，失败才尝试 Google；两者未成功时依错误分类及 SOCKS/TCP 对照判断路径或节点失败。已经放行时首个路径失败通常在 3 秒后确认，连续失败才降级；站点/工具错误按最近成功样本 600 秒 TTL 处理。降级后要求两轮成功才能恢复。每五分钟 cron 意味着故障发现和恢复有轮询等待；不是逐连接、即时、无感切换。TTL 也要由运行中的 worker 检查，并非独立定时器保证到秒关门。

降级时添加 mangle UDP443 RETURN，再由有效的 FORWARD guard 拒绝应代理 443；支持回退的应用自行发起 TCP，经原 TCP 链处理。**Xray 不把一个 QUIC 应用请求转换成 HTTP/TCP，也不会把已经接管失败的原始 UDP 包重新送回系统转发。** F545-01 就发生在这套 guard 前提不成立时。

### 5.4 Game、普通 Vision 与 `-udp443`

| 使用情形 | 行为 |
|---|---|
| 普通 Vision、auto on、QUIC/QUIC+有效 Game | TCP 保持普通 flow，UDP/探针用派生 `-udp443`；动态 gate 只控制 443 |
| `-udp443`、auto on、符合资格 | 同样参与主动探测和降级，客户端原 flow 不妨碍生成 |
| 普通 Vision、auto off | 443 静态跳过，依 guard 促应用 TCP；有效 Game 非 443 可代理；仅 QUIC/无效 Game 的黑名单边界见 F545-02 |
| `-udp443`、auto off | 按固定 UDP 策略代理 443；不提供主动 H3 故障回退闭环 |
| 非 443 UDP 游戏 | 普通 Vision 原本即可承载，是否代理由档位、Game 端口、名单、ACL 决定 |
| Game 使用 UDP443 | 与 QUIC 共用 443 gate，降级会阻断；游戏未必支持 TCP 回退 |
| 全量 UDP 或资格不符 | 不进入本自动状态机，保留原固定策略，不能假设具有同等探测能力 |

`-udp443` 是客户端允许 UDP443 的后缀；发送给服务端仍是普通 Vision flow。真实 ARM wire 实验观察到普通 flow 和 command3。服务器保持普通 `xtls-rprx-vision` 即可，用户不需要为本模式将所有节点手动改名。

VLESS+Reality 的外层仍为 TCP，UDP 数据通过 XUDP 承载。丢包时仍受 TCP 重传与队头阻塞影响；H3 成功不等于游戏更低延迟，也不等于比 HTTP/2 更快。

### 5.5 DNS、出口与状态显示

当前 DNS：LAN UDP53 → DNS 劫持 → dnsmasq/fastlookup → 按域名配置选择国内 DNS 或 `127.0.0.1#7913`/dns2socks → 本地 SOCKS → 原 TCP 出站 → 远端 DNS。TCP53、DoH、DoT 不属于“默认只劫持 UDP53”的覆盖范围。

DNS 现场检查验证本机 127.0.0.1 查询路径；H3 通过自己的桥发送远端目标域名。因此上一轮“DNS degraded、H3 passed”可以同时成立，不能互相否定。最新 DNS 新样本成功则说明其本次查询也可用。

出口 IPv4 worker 通过本地 SOCKS 与 HTTPS 双目标交叉确认，绑定运行 generation，允许同代短暂失败缓冲；国内外连接耗时是另一组 httping 样本。UI 应保留这些来源的区分，不把 H3、IP 确认、DNS、本地 UDP 就绪合成一个未经限定的“全部正常”。

## 6. Source 对照与 Merlin 380 的优化取舍

本地 Source 插件版本为 **4.38.3**，不是本轮获取的上游最新插件。它提供旧同步 UDP/TPROXY 与组件来源，没有当前的主动 H3、双出站和动态 gate 控制面。当前 Xray 与 Source 来源文件对应，版本 **26.6.1 / 7680237-dirty / linux-arm**；Source 的裁剪说明位于 [380_armv5/readme.md](</C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/readme.md:10>)。

| 取舍 | 建议及依据 |
|---|---|
| 保留单 Xray＋双出站＋回环 UDP bridge | 现有 ARM 核心支持，真实 wire 与实机 H3 均有证据；无需增加第二个常驻核心 |
| 保留外部 iptables/ipset/TPROXY 分流 | 使用 Merlin 380 已有能力；当前生成只依赖裁剪核心支持的 inboundTag routing，不能假设完整版所有分流/Stats/observatory 均可用 |
| 保留 socket owner、RPDB 冲突检查、规则基线 | 远端 H3 成功不能替代本地 LAN 接管检查 |
| 优先事务和失败处理 | guard、gate、基线与状态一致性比继续增加协议/测速组件更直接改善稳定性 |
| 不因单次慢样本调 GOGC/内存/conntrack | 当前约 25 MiB RSS、conntrack0.32%，没有证据表明这些是瓶颈；先记录 CPU、握手时延、业务吞吐与长时资源曲线 |
| CTF/FA 单独验收 | 模块已加载、开关为0不能证明特定流量绕过；需受控真实流量与抓包，不凭模块存在下结论 |
| IPv6 单独设计 | 本版声明 IPv4 范围，缺 `SHADOWSOCKS_IPV6` 链不是当前 IPv4 TPROXY 故障；也不能据此宣称 IPv6 已受保护 |
| 核心扩展先测实际二进制 | 本地缺与 dirty 核心对应的完整 Go 源码/补丁；不能从官方功能表直接推断包内支持程度 |

Source 对 `allowInsecure` 的兼容定制与本次 Reality/QUIC gate 是不同层面的事。Reality 身份验证与普通 TLS 证书校验不能混为一谈，ss-curl 的 HTTPS 证书验证也不由 Xray 的 allowInsecure 开关控制。本轮不建议以关闭 curl 证书校验来掩盖探测失败。

已核对二进制 SHA-256：

- Xray：`7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`
- ss-curl：`f83d78b2ae2b49470c0bd30d87407ca200cfb32dc915ef2d4fbae3a434d509a1`

## 7. 验证结果与证据强度

### 7.1 5.4.5 主体快照（与 05255d7 文件一致）

| 检查 | 结果 |
|---|---|
| Python 完整回归 | **315 项：312 通过、1 失败、2 跳过**，285.040 秒 |
| 唯一失败 | `test_routing.RoutingTests.test_aggregate_generation_removed`，test_routing.py:220 仍断言源码含 `. + {outbounds: $outbounds}`，生成器已变为 `$final_outbounds` |
| 失败解释 | 前置禁止 observatory/balancers 的断言及其他生成/退役校验通过；这是实现文本断言未同步，不能据此声称聚合功能重新启用，也不能写“全绿” |
| 两项跳过 | AnyTLS 隔离 netns 转发测试；其他 AnyTLS TLS 检查本轮通过 |
| UI | `test_ui.cjs`、`test_ui_socks5.cjs` 通过；`test_ui_save.cjs` 81 项通过 |
| 来源校验 | `tools/build_package.py verify`，26 个二进制通过；没有执行 build/sync |
| Shell | 本轮改动脚本 `bash -n` 通过 |

UI 自动测试使用模拟 DOM；用户截图补充了本次可见主面板的实际显示，不能据此声称所有页面/弹窗/分辨率都完成视觉回归。

独立验证使用生产函数或完整 worker，替换网络、iptables、DBus 等外部边界；没有操作宿主或路由器防火墙。覆盖 33 个规则场景、4 个 Game/静态回退边界、12 个 worker 故障场景、重建阶段模型、真实 ARM jq1.5/Xray 配置及本地 TLS wire 实验、真实 flock 两进程竞争。真实核心实验不含用户 Reality 服务器；其远端正常路径由用户实机 H3 日志补证。

### 7.2 后到 DNS 提交 290819e

该提交只改变 DNS 目标/查询预算和对应测试，没有改 Xray、QUIC、规则、UI 或二进制。完整 315 项结果属于此前主体快照；追加 DNS 改动单独验证，不把先前整套结果冒称为最新提交全量重跑。

追加定向回归 **21/21 通过，14.330 秒**，包括全部 18 项 DNS warmup 测试、5.4.4 的受影响用例及 5.4.2/5.4.3 的 DNS 状态用例。验证了首目标失败后用第二目标、每次 5 秒、间隔 1 秒，以及首目标成功立即返回。两个目标在本地 gfwlist 中都有规则，未命中 cdn.txt。

在最新提交重新运行原隔离反例，确认 F545-04 的“丢弃失败查询却显示解析正常”仍存在；出口缓存写失败的原问题仍已修，同代 report/meta 分裂窗口仍存在。真实 flock 的 publish-first/stop-first 两种顺序再次均收敛至 off、generation 删除。新结果独立保存在 [DNS 追加验证](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/delta-290819e>)，保留此前证据。

收尾按最新提交基线复核 **159 个受跟踪文件，SHA-256 均未变化**；Git 仅新增本文，详见 [最终完整性核对](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/final-integrity.json>)。原始 158 文件基线中的三项差异来自上述外部 DNS 提交，不能计作本轮审计修改。

### 7.3 仍缺少的实机验收

当前已确认正常启动、H3 成功、LAN 接管、DNS 与出口探测；尚未有以下实机证据：受控远端 UDP 失败后保持 TCP 可用、两轮恢复重新放行、Game 非 443 不中断、guard 丢失后的实际包路径、重建窗口 WAN 抓包、持续高负载及长时间资源采样。它们是后续验收项，不是断言当前用户网络正在出错。

## 8. 建议顺序与复查证据

1. **先修 F545-01**：guard 失败/查询未知/顺序无效/运行中移除，要以最终流量路径验收，保留白名单和 ACL。
2. **随后修 F545-02、F545-03**：拆开 443 与非443接管开关，统一有效出站归一化。
3. **补状态准确性**：DNS 成功/失败/丢弃分离，记录失败原因；出口 report/meta 采用一致快照。
4. **最后做扩展与调优**：raw 别名支持、重建过渡保护、依据实测确定轮询/恢复时延；保持单核心与有限探测成本。

证据目录：[merlin545-review](</C:/Users/Zen/AppData/Local/Temp/merlin545-review>)。TEMP 证据可能被系统清理，本文已记录关键输入、结果和限制。

- [原始文件基线](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/baseline.json>)、[最新提交基线](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/latest-baseline.json>)。
- [完整回归日志](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/regression.log>)。
- [规则场景](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/rules-results.json>)、[Game 边界](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/rules-edge-results.json>)、[worker 反例](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/worker-results.json>)、[重建阶段](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/lifecycle-results.json>)。
- [确认轮错误分类复测](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/confirmation-error-result.json>)。
- [自定义配置矩阵](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/custom-results.json>)、[空数组旧字段完整链](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/empty-legacy-results.json>)、[真实 ARM wire](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/mux-wire-results.json>)、[辅助出站依赖保留](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/dependency-and-baseline-results.json>)。
- [DNS/出口边界](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/edge-results.json>)、[真实锁竞争](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/dns-lock-results.json>)、[命令检测兼容实验](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/compat-results.json>)。
