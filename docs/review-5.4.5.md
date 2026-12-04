# 5.4.5 审计：自定义 VLESS / Reality / Vision、QUIC 探测与故障回退

> 审计日期：2026-12-03，America/Los_Angeles。路由器日志中的时间保留设备原值，最新为设备时间 2026-12-04 13:15:42。本次只更新本文并在 TEMP 执行隔离验证，没有修改程序代码、仓库测试、配置、二进制或路由器，没有构建、提交、推送、部署。
>
> 当前复核基线：`dd94145f485221ddbc32be9f652a069bc37775d7`。上一轮主体代码对应 `05255d7`，后续 `290819e` 调整 DNS 目标、查询预算和测试；`dd94145` 合并 README/CHANGELOG 及审计文档。当前程序代码与 DNS 追加审计时一致。本次仍重新执行各遗留问题的反例与关键修复对照，结果见 §7.4；旧全量回归独立标明，不冒称本次全量重跑。代码行号以当前工作区为准。

## 1. 结论

**5.4.5 的正常工作链路已得到代码、真实 ARM 核心实验和用户实机日志的相互印证：自定义 JSON 保持普通 Vision 作为 TCP 出站，派生允许 UDP443 的出站，经真实 HTTP/3 探测成功后放行 QUIC。最新实机同时确认 LAN UDP443 进入 TPROXY、DNS 现场查询成功、出口 IPv4 探测成功。**

**最重要的剩余问题是 guard 安装失败或运行中失效后的处置：部分分支仍放回系统转发，不能保证促应用回退 TCP。** 另有普通 Vision 静态回退误关黑名单非 443 UDP、自定义 JSON 归一化不一致、DNS 丢弃样本误报成功等问题，本次均重新复现。此前 README 的“全部闭合”表述已经在 `dd94145` 撤下，当前 README/CHANGELOG 已承认待修补项；不能再把旧宣传文案当作当前缺陷。

最新长时间运行日志支持当前配置的持续可用性：两份采集相隔 **13 小时 7 分 54 秒**，Xray PID/starttime、socket inode、generation/revision 一致，最新 H3、DNS、出口探测均成功。它没有显示上述异常分支正在发生，但也没有主动验证这些分支。另发现同一 UDP socket 的累计接收丢弃计数 **72→122**，应增加观测；现有资料不足以确定原因或计算业务丢包率。当前架构值得保留，下一轮宜优先补齐异常处理和可观测性。

## 2. 最新实机证据：13 小时运行对比

本节比较 [00:07:48 状态](</C:/Users/Zen/.codex/attachments/eb9dd036-2405-475e-9fb0-95b8d8c4937e/Pasted text.txt>) 与 [13:15:42 状态](</C:/Users/Zen/.codex/attachments/b4473d53-d2f5-4b80-a78e-94a9ceeb028f/Pasted text.txt>)，时间均为设备 2026-12-04 原值。另结合 13:15:21 的用户截图：JP-10、自定义 JSON、大陆白名单、QUIC 有流量且已放行。截图可能被后续覆盖，本文不复制 UUID 等节点身份信息。

### 2.1 两个时点的同一运行实例

| 项目 | 00:07 采集 | 13:15 采集 | 判读 |
|---|---|---|---|
| Xray PID / starttime | 10261 / 88470 | 相同 | 比单独 PID 更有力地支持没有核心重启；不代替完整进程历史 |
| generation | 1796311945-9044 | 相同 | 未见重新应用配置的代次变化 |
| revision / 当前节点 | be813e384b2f9241dd6683b46c121fb9 / 5 | 相同 | 与已保存节点一致 |
| UDP owner / inode | 10261 88470 11 18908 | 相同 | 同一个 UDP3333 socket，可比较它的累计计数 |
| SOCKS / 探针桥 | 同一核心；23456 / 23461、23462 | 相同 | 三类 owner 身份相符，没有看到旧进程记录混用 |
| 实际协议 | VLESS / TCP / Reality；主 flow 普通 Vision，UDP flow -udp443；Mux off | 相同 | 自动派生出站持续存在，无需用户把 TCP 节点改成 -udp443 |
| H3 | passed / quic_allowed；Cloudflare HTTP/3 200，550 ms，00:05:07；pass=8 | 同策略；623 ms，13:15:09；pass=156 | 最新样本是成功的 H3 请求；两点均 fail=0、degraded=0 |
| H3 ok_up | 2861 | 50262 | 最近成功的单调时钟值推进 47401 秒；不是独立运行时长或业务 RTT |
| LAN TPROXY 现场采样 | 5170；最近 45 秒 +13 | 44341；最近 45 秒 +182 | 累计新增 39171 个接管命中；最近仍有业务入口活动 |
| DNS | ready / recheck 00:07:50 | ready / recheck 13:15:44 | 两次都执行新查询；53 监听、fastlookup 挂载、配置 --test=0 持续正常 |
| 出口 IPv4 | ss-curl / dual:ok，00:05:10，fg_fail=0 | ss-curl / dual:ok，13:15:16，fg_fail=0 | 本次代理出口验证成功，截图显示值与报告一致 |
| Xray RSS | 26536 kB，约 25.9 MiB | 31836 kB，约 31.1 MiB | 增加 5300 kB，约 5.18 MiB；只有两点，不能判断泄漏或内存已达平台 |
| VmSize / 线程 | 586264 kB / 10 | 586520 kB / 12 | 虚拟地址增加 256 kB、线程 +2；不能把约 573 MiB 虚拟空间当成实际占用 |
| Go 环境 | GOGC=50 / GOMEMLIMIT=80MiB | 相同 | GOMEMLIMIT 是 Go 运行时软目标，不能当成进程 RSS 硬限制 |
| conntrack | 832 / 300000，约 0.277% | 932 / 300000，约 0.311% | 没有表满迹象；两点不代表峰值，并不建议继续加大上限 |
| UDP3333 socket drops | 72 | 122 | 同 inode 累计新增 50；见 §2.3 |
| error 日志 | 空 | 空 | 没有记录 error 级事件，不能排除 Info 级拒绝、瞬时重试或内核丢包 |

**本次可以把“正常路径能启动”提升为“同配置、同核心实例经过约 13 小时仍可用，并有期间业务计数增长”。** 仍不能称为连续高负载压测、零丢包、全部游戏可用或所有故障恢复已验收。TPROXY 约 13M 字节仅为该规则计到的入口方向，不是代理全部双向流量；PREROUTING 整表 7156M 也不能归给 Xray。

`pass=156` 是状态机成功轮次计数，成功确认、错误、恢复等分支会重置或改变它；它不是 156 个网站、156 条业务连接或精确运行时长。两份摘要也不能补出每个五分钟间隔的完整历史，更不能证明已经发生过降级和恢复。

### 2.2 截图、规则与采样计数逐项解释

1. **截图 44159、规则 44328、现场 probe 44341 并不冲突。** 截图为 13:15:21，详细采集从 13:15:42 开始，UDP 现场结果为 13:15:50。`44341−44159=182` 正好对应“最近 45 秒新增 182”。[udp.sh:233](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:233>) 仅在至少 60 秒、首次采样或计数回退时推进基线，所以这时 `prev=44159` 仍保留是预期行为。凌晨 `5170−5157=13` 也是同一逻辑。
2. **PREROUTING 44969、主链 44501、TPROXY 44328 不是丢包统计。** 白名单 RETURN 已有 467 包；进入 CHN 后还会将国内目标交回系统路由。多个命令顺序执行，计数也持续变化。此时 `44501−44328=173` 与 guard 子链入口 173 数值相同，和国内直连解释相容，但仅凭相等仍不能证明每个包的最终路径。
3. **guard 白名单 RETURN 467 是豁免；goto CHN 173 只是子链入口。** 日志未展开 `SHADOWSOCKS_QGUARD_CHN`，也未给出 FORWARD 主链完整顺序，不能说“拒绝了 173 个 QUIC 包”。有效 TPROXY 包改走 INPUT，本来就不会进入 FORWARD guard。
4. **普通 FWD_CHN 的 TCP REJECT 从 6 增到 53，累计 +47。** 这确实说明兜底拒绝规则命中过包；不是 47 条已代理连接失败。旧连接、名单变化、实际入口与 conntrack 状态等都需要时间和五元组证据才能区分，目前不定根因。UDP443 REJECT=0 也不能代表 QUIC guard 未拦截，因为两者是不同链。
5. **NAT TCP 与 mangle UDP 不可直接比数量。** NAT 通常在连接首包建立映射时处理，mangle 对经过规则的包计数；TCP REDIRECT10397 与 UDP TPROXY44328 不能直接计算业务比例、吞吐或 TCP 回退率。
6. **截图国外 660 ms、国内 41 ms 来自 httping。** [foreign.sh](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/foreign.sh:5>) 与 H3 的目标、时刻和测量方式均不同；623 ms 是 curl 请求总耗时，不是游戏 UDP RTT。550→623 ms 的两个样本也不足以认定性能退化。

### 2.3 新增观察项：同一 UDP socket 的 drops 增加

两份 `/proc/net/udp6` 行尾分别为 `18908 2 cde38000 72`、`18908 2 cde38000 122`。已重新读取 [Linux v2.6.36.4 的 udp6 格式化代码](https://github.com/gregkh/linux/blob/v2.6.36.4/net/ipv6/udp.c#L1388)：最后一个十进制字段来自 `atomic_read(&sp->sk_drops)`（1403 行）；前面的 18908 才是 inode。源码存于 [本次证据](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/linux-2.6.36.4-udp6.c:1388>)。

按该内核格式，**同一 socket 在这段时间新增 50 次接收丢弃记账**。这是值得跟踪的实机信号，不能再描述成“完全没有内核丢弃证据”。但当前未取得 Merlin 厂商对应内核补丁，解释以该版本上游格式为依据；也没有同期 InErrors/RcvbufErrors、CPU/softirq、缓冲配置和业务抓包。

因此暂不能归因为 GOGC=50、4 KiB Xray buffer、内核太老、CTF 或接收缓冲太小，更不能计算 `50/39171` 为游戏或 QUIC 的端到端丢包率：计数层次、时刻、socket 覆盖范围、重传及远端方向均不相同。两次 tx/rx queue 都为零只是取样瞬间，无法否定中间突发排队。优化顺序应是先关联同 inode drops 增量与 UDP 错误、CPU、实际卡顿，再决定是否调整缓冲或探针调度；不要先放大 sysctl。

### 2.4 前几份日志保留为历史证据

- 设备 2026-12-03 22:13:37：PID14320、generation1796306961-13434，H3 成功，但 22:13:52 DNS 新 `recheck` 为 degraded；这是当时的真实复测失败，不是已经证实的旧状态残留。
- [22:32:53 日志](</C:/Users/Zen/.codex/attachments/eb331fa5-a3cd-4727-8855-3ad341bbaa89/Pasted text.txt>)：新 PID13897、generation1796308279-12997，H3 737 ms、TPROXY1505、DNS ready、RSS25680 kB。它与本节 00:07/13:15 的 PID10261 不同，不能跨代次计算 1505→44341 的增量。
- 22:32 那份尾部含应用/启动日志，累计 25 秒；00:07 和 13:15 两份没有启动日志，不能把 25 秒冒充后两次的启动测量或窗口抓包结果。
- `290819e` 把 DNS 探测改为 github.com 失败再查 www.wikipedia.org，每次 5 秒、中间 1 秒。最新查询成功支持这次运行可用；没有原始失败输出与逐段耗时，仍不认定此前唯一根因是 BusyBox 串行 PTR。查询预算约 11 秒，另有进程和锁等待，不是状态页硬上限。

## 3. 修复状态总表（历史实验与本次复核）

| 上轮编号 | 5.4.5 结论 | 验证依据（本次重跑范围见 §7.4） |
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

建议独立表示成功、失败、跳过/失效；generation 不再匹配的样本不参与健康结论。最新实机 `ready / recheck 13:15:44` 有更新后的状态与时间，**不能将它直接归入这个反例**。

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

H3 的 `--connect-to` 保留目标 HTTPS 主机名/SNI；直接往回环桥发送 UDP，绕过 LAN 的 TPROXY、mark 与路由检查。因此 H3 成功与 LAN 本地接管成功需要两种证据；最新日志同时提供 H3 成功和 44341 包 LAN 接管累计命中。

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

### 5.6 配置保存、预检、重建和后台发布的细分顺序

| 顺序 | 实际执行内容 | 对稳定性的意义与边界 |
|---|---|---|
| 1. 固定配置输入 | [ss_config_snapshot.sh:20](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_config_snapshot.sh:20>) 接收 UI 的单个 Base64 记录；boot/CLI 连读两次 DBus，稳定后冻结；排除 runtime，排序计算 revision | 防止生成过程混合两次保存。键、字符串和换行检查后用 `export key=value` 导入，没有 eval 配置内容 |
| 2. 归一化能力 | [ssconfig.sh:31](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:31>) 初始化；保存请求档位 SS_UDP_REQ，分别计算有效 mangle、普通 Vision、auto 资格 | UI 勾选只代表请求；无 UDP 能力、非法配置或端口耗尽可以产生有效值降级 |
| 3. 候选预检 | [3785](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3785>) 生成候选；[3834](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3834>) 在停止旧服务前检查 | 语法错误可保留旧实例。不是完整网络就绪回滚：旧实例停止后的端口抢占、资源不足、路由冲突仍可能失败 |
| 4. 候选核心验证 | [1335](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1335>) 配置和核心 MD5 共同决定验证缓存；候选使用默认探针端口做配置预检 | 使用核心实际退出码；`-test` 不检查实际端口空闲，也不保证随后绑定成功 |
| 5. 废止旧身份 | [3841](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3841>) 清 generation、出口/QUIC/DNS 旧状态，删 owner，UDP 标记 rebuilding | 旧 worker 即使请求完成，也要重新检查身份。不能只用 PID 判断，因为 PID 可复用 |
| 6. 停旧与清理 | kill_process → 清旧 cron → DNS/规则清理，保留可复用 chnroute 内容 | 原子配置快照不等于防火墙原子替换。§4.5 的重建过渡缺口仍存在 |
| 7. 节点、DNS、ipset | [3913](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3913>) 解析节点，创建集合和 DNS 配置 | 当前 JP-10 直接填 IPv4，省去节点域名 bootstrap；Reality serverName/publicKey/shortId/fingerprint 仍独立生效。客户端域名解析、嗅探后的目标域名与 H3 目标解析仍存在 |
| 8. 实际端口选择与配置生成 | [3919](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3919>) 每次重启都按同一快照重建，包括 WAN/firewall 重启；生成器调用 [1371](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1371>) 在 23461–23470 挑两个空闲探针端口，最终配置再验证 | 此时旧核心已停止。防止旧 JSON 留住上个节点、DNS 模式或监听；R3 端口耗尽的静态恢复对照本次通过，但不能视为恢复旧运行实例 |
| 9. 核心/DNS 就绪 | 启动一个 Xray，绑定 PID/starttime/socket owner；dns2socks 就绪，重启 dnsmasq | 所有权检查比 pidof 存在更强；当前 10673/10683/10684 多个 dns2socks PID 不能直接当成三套 Xray 或泄漏，需要结合各命令行用途 |
| 10. 挂接流量 | TPROXY 能力 → RPDB → mangle/NAT → baseline → guard → DNS 劫持 | 保留已加入的逐命令失败检查和所属规则清理；guard 失败的最终包路径是当前优先补修项 |
| 11. 发布运行代次 | [3964](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3964>) 建立出口与探针 owner，QUIC pending/prefer_tcp，发布 generation | worker 面向新实例采样。generation、revision、PID/starttime、UDP 端口需同时一致 |
| 12. 异步探测 | [3982](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3982>) 启动时出口、DNS、H3 后台任务关闭继承 fd8；另有每五分钟的本地 UDP、出口、H3 cron | 网络等待离开启停锁。cron 三任务同一整五分钟启动，可能形成 ARM 瞬时开销；DNS 没有独立五分钟任务，仅启动、详细页或 degraded 状态下限流复测 |

节点 IP、bootstrap DNS、保留地址和必要 WAN 地址进入 white_list，避免核心连接服务器时再被 OUTPUT 代理形成递归；当前完整自定义多出站支持不代表任意多级代理依赖都自动完成 bootstrap/豁免。已验证的是默认主出站与辅助 fragment/dialerProxy 的保留。

### 5.7 核心内的入站、出站、嗅探与返回方向

依据：[手动生成器](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:237>)、[自定义生成器](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:282>)。

| 入口 | 监听/设置 | 出站选择 | 证明范围 |
|---|---|---|---|
| in-redir | TCP3333，dokodemo-door / followRedirect / tproxy=redirect | 原默认出站，当前普通 Vision | LAN TCP 业务；可开启 HTTP/TLS 嗅探 |
| in-tproxy | UDP3333，followRedirect / tproxy=tproxy | auto 有效时 agentout-udp | 包括被接管的 QUIC、Game、黑名单非443 UDP；双出站的分流依据是 inboundTag，不只看目的443 |
| in-socks | 127.0.0.1:23456 | 原默认出站 | 当前 DNS、TCP 对照与出口检测复用它；SOCKS 可用不等于 LAN 透明链就绪 |
| in-quic-probe-1 | 127.0.0.1:选定 UDP 端口，固定 Cloudflare:443 | agentout-udp | 主 H3 样本，不经过 LAN ACL/TPROXY |
| in-quic-probe-2 | 另一本地 UDP 端口，固定 Google:443 | agentout-udp | 备用 H3 样本；第一目标成功时不会再测它 |
| 可选 DNS 入站 | 依 DNS 模式生成 | 依生成器配置 | 本次 dns2socks 模式不能与其他 DNS 模式混为一条路径 |

TCP3333 与 UDP3333 是两个不同协议的 socket，共用数字端口合理。`/proc/net/udp6`/`:::3333` 的双栈监听显示与本次 IPv4 TPROXY 命中相容，不表示 IPv6 透明代理已经实现。

自定义 JSON 的有效内容是 outbounds 数组（或兼容旧 outbound），顶层 inbounds/routing/dns/policy/stats/observatory 不原样使用。原默认出站保持首位；派生副本改 tag 和客户端 flow、删除 `.mux`，保留服务器、Reality 参数和必要出站依赖。手动 Vision 路径本来就限制 Mux。W2 的修复不意味着替用户删掉原自定义 TCP 出站的 Mux。

开启嗅探时仅 TCP in-redir 使用 `destOverride:[http,tls]`、`routeOnly:false`：可能将目的 IP 改为嗅探出的域名。iptables/ipset 的是否代理选择已经发生，嗅探不是再次按国家判定直连/代理。UDP 入站没有 QUIC 嗅探；当前裁剪核心的实测也拒绝 QUIC sniffing 配置。客户端 DNS 返回 IPv4、Xray 使用域名、服务器再解析目标，可能产生不同远端地址；定位问题应保留这层差异。

返回路径为目标 UDP → 服务端 UDP 会话 → XUDP/VLESS/Reality 的 TCP 连接 → 本地 Xray 会话映射 → LAN 客户端。TPROXY 的入口计数不包含对这整条返回路径的成功确认；H3 则仅为两个特定目标提供一次完整往返确认。应用 UDP443 不一定是 QUIC，更不保证支持 TCP 重试。

### 5.8 Linux 接管逐层拆解：入口、ACL、目的地址、INPUT/FORWARD

**“同步 UDP 与 TCP”同步的是选定 LAN UDP 的访问控制和目标分流策略。** TCP 仍由 NAT REDIRECT 接管，UDP 由 mangle TPROXY 接管；不会把路由器全部 UDP、任意游戏端口或所有系统流量自动纳入。

| 层次 | 代码与规则 | 具体行为 |
|---|---|---|
| 内核能力 | [load_tproxy:2166](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2166>) | 尝试加载模块后在未挂接的测试链实际插 TPROXY 规则；内建能力不必出现在 lsmod。失败不能只改绿灯状态 |
| 策略路由 | [setup_udp_route:2233](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2233>) | 检查优先级/mark/table 冲突，建立 table310 local dev lo，再挂 pref100 fwmark7；保留系统 local pref0。mark7 的其他用途冲突需拒绝而非覆盖 |
| 入口范围 | [3251](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3251>) | UDP 入口限定 br+；档2/3导入443、黑名单目的全端口和可选 Game。重复 position1 插入的最终顺序是 Game→443→黑名单；RETURN 后重叠 hook 可再次进入，入口计数未必唯一 |
| 主链豁免 | [3163](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3163>) | UDP53 先 RETURN，留给 NAT DNS 劫持；随后是初始/降级443 gate、white_list。gate 在白名单前时，FORWARD guard 仍保留白名单豁免 |
| 源主机/目的端口 | [lan_acess_control:2838](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2838>) | 按 ACL 编号顺序，匹配源地址与目的端口；端口不命中继续后续/default。直连用 jump RETURN，代理模式用 goto，子链 RETURN 不再落入更宽默认策略 |
| 模式选择 | [3201](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3201>) | 五种目的模式分别匹配 ipset，成功则 TPROXY3333并打mark7；默认主机也遵守默认端口范围 |
| 本地投递 | mark7→table310 local→INPUT→UDP3333 | 成功接管后不会进入 FORWARD guard；本机 INPUT/其他组件也可能影响接收，不能只查 FORWARD |
| 未接管转发 | 正常路由→FORWARD→早期 QUIC guard→普通 CHN guard/固件规则 | guard 对应代理目标拒绝，明确直连与白名单放行。mangle RETURN 自身既不拒绝，也不代表 TCP 回退成功 |
| 规则基线 | [save_udp_rules:2271](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2271>) | 对内核规范化 `iptables -S` 的相关入口/活动链保存基线；worker 切 gate 前后检查，写失败回滚。验证器缺失例外见 §4.5 |

目的模式在白名单、源 ACL、端口范围之后生效；内核只检查当前 IPv4 集合成员关系，没有对每个包执行国家查询。域名名单由 dnsmasq/ipset 动态补充，chnroute 来自规则数据，错误/过期规则或不同 DNS 地址会影响判定。

| 模式 | TCP REDIRECT / 候选 UDP TPROXY 的目标 |
|---|---|
| 0 不代理 | RETURN；明确直连 ACL 优先于尚未进入的模式链黑名单 |
| 1 GFW | black_list 或 gfwlist |
| 2 CHN | black_list 或不在 chnroute |
| 3 GAM | 目的范围与 CHN 相同；旧 SS 游戏模式的全 UDP 扩展只用于 SS，Xray 的模式3归一化为CHN |
| 5 GLO | 豁免后的所有目标 |
| 6 HOM | black_list 或在 chnroute |

white_list 优先于 black_list；“黑名单全端口 UDP”仍受 DNS53、直连 ACL 和端口范围等前置条件限制。**主模式“游戏模式”和同步档位“QUIC+Game”不是同一个开关**：后者给 Xray 增加指定游戏端口，仍按该设备的 CHN/GLO 等策略分流。

| 同步档位 | Xray 候选 UDP | 重要边界 |
|---|---|---|
| 0 | 无透明 UDP 入口 | CHN 通用 guard 仍可能拒绝应代理443/黑名单 UDP，不能等同所有 UDP 自由直连 |
| 2 仅 QUIC | UDP443＋黑名单目的的全端口 UDP | auto on 可派生允许443的出站；auto off普通Vision的 F545-02 特例待修 |
| 3 QUIC+Game | 档2＋通过校验的 Game 目的端口 | Game 非443不受动态443 gate影响；UDP443游戏会一起受影响 |
| 1 全量 | br+ 全部 UDP，经前置豁免/ACL/目的模式筛选 | 不进入当前自动 H3 模式；ARM CPU、conntrack和会话开销更大 |

Game 校验范围为 1–65535，不接受前导零；范围必须下界≤上界；multiport 最多15槽，范围占2槽。超过2048端口只警告不自动拒绝，宽范围可接近全量负载；规则真正写入失败会撤销 UDP 接管。有效 Game、无效 Game 的静态与自动降级对照已重跑，详见 §7.4。

### 5.9 两种 guard 和路由器 OUTPUT 的区别

跨模式 `SHADOWSOCKS_QUIC_GUARD` 专门处理 br+ 转发 UDP443，构造为 FORWARD 第1条，按白名单→源/端口ACL→目标模式执行 REJECT；老内核 REJECT 不可用时尝试 DROP。DROP 能阻断但不会即时返回 ICMP，应用回退可能等更久。它应早于 ESTABLISHED 接受，防止旧 QUIC conntrack 绕过；仅 grep 到链名不足以证明这一点。

普通 `SHADOWSOCKS_FWD` 仅在 CHN 主模式建立，先豁免 SSH、ESTABLISHED、DNS 和白名单，再按 ACL/模式拒绝应代理却未接管的 TCP/443 UDP及黑名单 UDP。该链可帮助兜底，但 ESTABLISHED 提前 RETURN 意味着它不能替代早期 QUIC guard。最新 REJECT53 是这条普通链的实际命中，不是 QUIC 自动降级轮次。

路由器本机 TCP 使用 [独立 SHADOWSOCKS_OUT](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3219>)：SSH→white_list→router集合→带 mark 的 SHADOWSOCKS_EXT。普通未标记且未入 router 集合的目标不自动全代理；没有安装覆盖路由器全部 UDP 的 mangle OUTPUT。DNS/H3/IP探针主动连接本地代理入口。LAN TCP NAT入口本身没有 UDP那样的 br+ 限制，仍需尊重固件 INPUT/NAT/端口转发的独立职责。

### 5.10 H3 状态机的错误、计时与提交条件

```mermaid
flowchart TD
    A[新代次 pending / prefer_tcp] --> B[H3 主目标；失败再测备用]
    B -->|首轮成功| C[passed / quic_allowed：移除443 RETURN]
    B -->|路径失败| D[prefer_tcp：保留RETURN与guard]
    C -->|下一轮路径失败| E[3秒后确认]
    E -->|成功| C
    E -->|再次路径失败| D
    D -->|降级后首次成功| F[recovering：仍优先TCP]
    F -->|下一成功轮| C
    C -->|站点或证书等错误| G[检查最近成功样本600秒TTL]
    G -->|尚有效| H[probe_error或site_error / 保留quic_allowed]
    H -->|下一探测轮| B
    G -->|过期| D
```

图仅说明探测决策；每次切换还须通过身份、规则基线与 gate 操作检查。相关代码见 [probe_h3_target:107](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:107>)、[run_h3_round:182](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:182>)、[commit_result:233](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:233>)。

| 分支 | 当前处理 | 诊断含义 |
|---|---|---|
| H3 请求 | 私有 ss-curl 需声明 HTTP3，`-q -4 -fsS --http3-only`，connect-timeout4、max-time5、max-filesize16384、无重定向，保留 HTTPS 验证 | 不读取用户 curlrc，不接受偷偷退到 HTTP/2；Cloudflare要求ver3/200且body含ip=，Google要求ver3/204 |
| curl2/3、51/60/77 | probe_error | 参数/构建、peer/证书/CA错误；不是一概远端 UDP 失败 |
| curl22或错误HTTP/body | site_error | 目标站响应不满足样本契约；需要与链路故障区分 |
| curl28/7/35及其他未列错误 | path_failed候选 | TLS35也被归入此类；该分类是状态机推断，不是根因定位 |
| 两个目标皆为非路径错误 | 不做TCP对照，按非路径分支处理 | 已放行且最近成功≤600秒时保留；超时标stale/prefer_tcp |
| H3有路径失败 | 用原SOCKS出口访问Google HTTPS204，最多5秒 | 对照成功→path_failed；请求失败→node_down。共享SOCKS获取失败返回2时仍归path_failed，不能据此判服务器全挂 |
| 工具完全不具备HTTP3 | 直接probe_error/prefer_tcp | 这个分支不复用TTL容忍，不应写成“所有工具错误都保持放行600秒” |
| 身份不符 | 退出，不发布旧样本 | 检查enable、generation/revision、rebuilding、PID/starttime和三个UDP监听owner；worker退出本身不会修复规则 |
| 已放行首次路径失败 | 默认3秒确认，再做一轮；连续失败后降级 | 不是第一个用户UDP包失败就切TCP；若确认为证书/站点错误，回TTL分支，R4修复成立 |
| 降级后的恢复 | 第一轮success为recovering，下一轮success才开门 | 默认cron每5分钟，恢复可能需要两个调度点；初始pending成功不必等两轮 |

一轮最坏网络等待约为 H3主5秒＋备用5秒＋TCP5秒；含3秒确认的两轮约33秒，另有调度、进程、身份读取和锁等待，**不是总墙钟硬上限**。故障发现还要等待下一次五分钟调度；TTL到期也必须由worker实际执行，不是独立watchdog到秒关门。当前本地UDP探针检测监听/RPDB/规则但不负责修复H3 gate或强制过期，所以“绿色缓存”应始终附采样年龄。

提交先取得生命周期锁再取UDP状态锁，重新核验身份，检查基线；改变gate后核对结果并保存新基线，保存失败回滚，最后写policy/state/meta。当前flock获取失败后部分代码仍继续，DBus三字段也非一次原子写；这两点属于需要后续故障注入的加固边界，本次不把它们冒称成已实机触发故障。已复现的是缺AWK、guard有效性不足及同代出口两文件/字段发布混读。

### 5.11 DNS、探测和 UI 各自验证什么

本次 DNS 模式为 dns2socks：[ssconfig.sh:837](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:837>) 根据模式启动本地7913，经127.0.0.1:23456送往配置的上游DNS（默认8.8.8.8:53）。dnsmasq 的 no-resolv 与 server=127.0.0.1#7913 是默认上游，域名列表仍可添加更具体国内DNS规则，不能仅凭两行主配置说所有域名都走国外。

LAN UDP53 NAT劫持、dnsmasq缓存/规则、dns2socks、SOCKS、Xray原TCP出站、远端DNS是相邻层；TCP53/DoH/DoT没有被默认UDP53劫持覆盖。dnsmasq `--test`只验证配置语法，fastlookup挂载只证明替换生效，ready/recheck才证明当次现场DNS查询成功。最新两份日志有新时间/ready，并不符合F545-04的旧状态残留反例。

| 指示 | 数据来源 | 不能替代的验证 |
|---|---|---|
| 国外/国内连接毫秒 | httping目标 | 不代表DNS全路径、游戏RTT或H3样本 |
| 出口IPv4 | 独立HTTPS worker，外国双目标确认 | 不证明LAN ACL/TPROXY正确；同代发布混读仍待修 |
| UDP ok / flow | owner、RPDB、规则基线及计数增量 | 不证明服务端UDP回应；flow不是socket drop为0 |
| QUIC passed / allowed | 回环bridge经派生出站的H3样本 | 不覆盖每个LAN设备、目标和游戏端口 |
| DNS ready / degraded | 本机127.0.0.1查询 | 不覆盖客户端DoH/DoT，也不等于所有域名都正确 |

保持这些来源分开、输出各自年龄和失败分类，比把所有绿点合成单一“全链路正常”更利于定位问题。详细状态现场采样自身有进程/查询开销；不宜在老CPU上高频刷新来代替持续轻量计数采集。

## 6. Source 对照与 Merlin 380 的优化取舍

本地 Source 插件版本为 **4.38.3**，不是本轮获取的上游最新插件。它提供旧同步 UDP/TPROXY 与组件来源，没有当前的主动 H3、双出站和动态 gate 控制面。当前 Xray 与 Source 来源文件对应，版本 **26.6.1 / 7680237-dirty / linux-arm**；Source 的裁剪说明位于 [380_armv5/readme.md](</C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/readme.md:10>)。

| 取舍 | 建议及依据 |
|---|---|
| 保留单 Xray＋双出站＋回环 UDP bridge | 现有 ARM 核心支持，真实 wire 与实机 H3 均有证据；无需增加第二个常驻核心 |
| 保留外部 iptables/ipset/TPROXY 分流 | 使用 Merlin 380 已有能力；当前生成只依赖裁剪核心支持的 inboundTag routing，不能假设完整版所有分流/Stats/observatory 均可用 |
| 保留 socket owner、RPDB 冲突检查、规则基线 | 远端 H3 成功不能替代本地 LAN 接管检查 |
| 优先事务和失败处理 | guard、gate、基线与状态一致性比继续增加协议/测速组件更直接改善稳定性 |
| 不因单次慢样本调 GOGC/内存/conntrack | 最新约 31.1 MiB RSS、conntrack0.311%；同 socket drops 增加50，需要关联CPU/错误计数/时序，现阶段不能归因或盲调 |
| CTF/FA 单独验收 | 模块已加载、开关为0不能证明特定流量绕过；需受控真实流量与抓包，不凭模块存在下结论 |
| IPv6 单独设计 | 本版声明 IPv4 范围，缺 `SHADOWSOCKS_IPV6` 链不是当前 IPv4 TPROXY 故障；也不能据此宣称 IPv6 已受保护 |
| 核心扩展先测实际二进制 | 本地缺与 dirty 核心对应的完整 Go 源码/补丁；不能从官方功能表直接推断包内支持程度 |

Source 对 `allowInsecure` 的兼容定制与本次 Reality/QUIC gate 是不同层面的事。Reality 身份验证与普通 TLS 证书校验不能混为一谈，ss-curl 的 HTTPS 证书验证也不由 Xray 的 allowInsecure 开关控制。本轮不建议以关闭 curl 证书校验来掩盖探测失败。

已核对二进制 SHA-256：

- Xray：`7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`
- ss-curl：`f83d78b2ae2b49470c0bd30d87407ca200cfb32dc915ef2d4fbae3a434d509a1`

### 6.1 与本地原项目逐环节对照

以下 Source 行号均指 [Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh](</C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh>)，不是远端最新代码。

| 环节 | Source 原逻辑 | 当前 5.4.5 | 审计取舍 |
|---|---|---|---|
| 配置读取 | 第6行 eval DBus export | ss_config_snapshot 冻结与校验输入 | 保留，降低混合快照及配置当代码执行的风险 |
| 启动顺序 | 3016附近先停止旧服务；3038附近 WAN 路径复用旧配置 | 3834先候选预检，3919每次重新生成 | 保留；仍要补停止后失败及重建过渡策略 |
| Xray 校验 | 1842 grep “Configuration OK.” | 核心返回码＋配置/二进制缓存身份＋最终生成再测 | 保留；配置接受不等于远端成功 |
| 核心就绪 | 2208附近以进程存在为主 | 监听、PID/starttime/socket所有权 | 保留，防串用进程或残留端口 |
| 自定义 JSON | 1827附近普通分支提取 outbounds | 共享生成器、同一主出站、双出站和探针路由 | outbounds-only是继承契约；F545-03应统一归一化，勿改成任意整份JSON执行 |
| 模块检查 | 2371附近加载并计数模块 | 2166实际插入测试TPROXY规则，兼顾内建支持 | 保留，比仅lsmod更符合老固件 |
| 策略路由 | 2680/2681写mark路由，未固定优先级 | 2233检查冲突、pref100、仅清自身规则并回滚 | 保留；不可用时须准确降级 |
| UDP入口 | 2714全接口UDP挂接 | 3251限定br+及档位端口，入口前置 | 保留，减少WAN/无关UDP进入ARM热路径 |
| 模式链 | 2687只为当前模式创建；2691固定!chnroute | 3178预建全部模式，GFW/GLO/HOM各用对应目标 | 保留，支持混合ACL，纠正旧模式不对称 |
| ACL | 2606–2609非游戏主机UDP直接RETURN，未完整跟随端口范围 | 2857/2891按源/目的端口同步TCP与UDP选择 | 保留；用goto避免子链RETURN后扩大默认范围 |
| 黑名单UDP | 2689全端口TPROXY | 正常档2/3保持，但静态普通Vision全关mangle破坏此语义 | 修F545-02，无需恢复旧项目其他缺陷 |
| OUTPUT清理 | 2429清整个nat OUTPUT，2697直接写基础链 | 3219专属链及自身hook清理 | 保留，避免影响其他插件 |
| 主动QUIC探测 | 无同等双出站/bridge/动态gate | 私有HTTP3 curl、两目标、TCP对照、确认/恢复、代次隔离 | 功能提升已获当前实机证据；优先补guard事务与失效观测 |
| 内核来源 | 380_armv5裁剪、兼容构建 | 继续使用同源26.6.1 ARM核心 | 不因插件版本变更推断内核新增功能；以包内二进制能力为准 |

原项目不是“所有异常处理都正确”的参考答案；对比的目的在于保留它有意保留的行为（如黑名单UDP）并验证当前新增控制面，而不是整体回退。

### 6.2 Merlin 380 / 2.6.36.4 的能力边界

- **可以继续用现有 Xray UDP TPROXY。** 当前 owner、策略路由、规则命中和H3实机证据已经证明此组合的正常路径。Xray用户态会话分派与Hysteria2依赖的UDP已连接socket接管路径不同，不能把后者的老内核限制直接套给前者。
- **保留单核心与外部 iptables/ipset。** 双出站不等于两份常驻Xray；不必为QUIC再常驻一套代理。当前核心可以使用inboundTag路由，但裁剪能力不能按官方完整版全盘假设。此前同SHA二进制的API/commander和QUIC sniffing配置实验明确拒绝，证据见 [核心能力结果](</C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/xray-capability-results.json>)。
- **不要把换Xray等同于升级Linux。** 新核心不会补出系统原本没有的nftables、eBPF、新式UDP offload或新版TCP拥塞控制；报告建议基于现有BusyBox、iptables、ipset和/proc接口。
- **4 KiB policy buffer与内核收包缓冲是不同层。** [生成policy](</C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:313>) 的bufferSize、Go堆目标、SO_RCVBUF/rmem、conntrack表各有职责，不能看到drops增加就把它们混调。connIdle180与conntrack UDP30/180秒相同或相近，也不表示同一个计时器；服务端UDP会话/NAT另有超时。
- **降低重复开销优先于增加探测频率。** 每五分钟UDP、H3和出口任务同时启动，需先记录峰值CPU、子进程数和持续时间，再考虑错峰。保持私有curl短生命周期、有限目标/重试；不建议为展示实时状态加入第二个核心或高频公网测速。
- **不把IPv6缺链归为当前IPv4故障。** 本版支持范围为IPv4；缺少SHADOWSOCKS_IPV6链可能与固件IPv6开关有关，日志不足以确定。若未来支持IPv6，应单独设计DNS/路由/ACL/guard/owner的完整策略，不靠udp6监听显示宣布完成。
- **CTF/FA保持待验。** loaded=yes、disable=0仅说明模块与配置存在；当前规则计数持续增长证明有流量走软件规则，不能由此证明所有流量都走或都绕过。受控流量与完整规则/抓包才能诊断特定绕过。

### 6.3 建议补全、保持和暂缓的功能

| 选择 | 方向 | 进入实现前的验收要求 |
|---|---|---|
| 优先补全 | guard/gate/baseline作为同一可验证提交；重建过渡保护 | 失败、缺链、查询未知、错误顺序、重启途中分别验证最终包路径与白名单/ACL豁免 |
| 优先补全 | 保留黑名单/有效Game非443；统一JSON归一化 | 普通Vision与-udp443、auto on/off、档2/3、空数组旧字段分别对照 |
| 优先补全 | DNS丢弃样本单列；状态序号/采样年龄；socket drops增量与诊断原因 | 无过期绿灯，不能将采集失败或丢弃当成功；不泄露节点凭据 |
| 保持 | 普通Vision作TCP、客户端派生-udp443作UDP、H3双目标、Mux隔离 | 当前正常配置可继续用；游戏按真实端口和往返验证 |
| 保持 | 现有IP集合、owner/PID starttime、RPDB冲突检查、低频探测 | 新优化不能丢失这些校验以换取更短启动数字 |
| 可选扩展 | `network:raw`兼容别名 | 包内核心已接受的历史配置实验不等于插件资格已支持，先统一tcp/raw归一化及header判断，再测完整生成链 |
| 暂缓 | 任意自定义顶层routing、全面核心内分流、Stats/API、QUIC sniffing | 当前插件仅提取outbounds；Stats/API与QUIC sniffing已有二进制明确禁用证据，需要匹配核心构建才能讨论开放 |
| 单独评估 | observatory/balancer | 历史核心实验仅证明相关配置接受，Source旧聚合分支也生成observatory；当前插件未开放，仍需专项运行、实际路由和资源成本验证，不能误写成已确认被核心裁掉 |
| 暂缓 | 全量UDP默认开启、宽Game范围、盲目增大conntrack/rmem、降低GC频率 | 需要实际CPU、丢弃原因、并发和延迟曲线；本次两点RSS与低conntrack占用不足以支持这些调参 |

## 7. 验证结果与证据强度

### 7.1 历史全量回归：5.4.5 主体快照（与 05255d7 文件一致）

| 检查 | 结果 |
|---|---|
| Python 完整回归 | **315 项：312 通过、1 失败、2 跳过**，285.040 秒 |
| 唯一失败 | `test_routing.RoutingTests.test_aggregate_generation_removed`，test_routing.py:220 仍断言源码含 `. + {outbounds: $outbounds}`，生成器已变为 `$final_outbounds` |
| 失败解释 | 前置禁止 observatory/balancers 的断言及其他生成/退役校验通过；这是实现文本断言未同步，不能据此声称聚合功能重新启用，也不能写“全绿” |
| 两项跳过 | AnyTLS 隔离 netns 转发测试；其他 AnyTLS TLS 检查在该轮通过 |
| UI | `test_ui.cjs`、`test_ui_socks5.cjs` 通过；`test_ui_save.cjs` 81 项通过 |
| 来源校验 | `tools/build_package.py verify`，26 个二进制通过；没有执行 build/sync |
| Shell | 当时版本变更涉及的脚本 `bash -n` 通过；审计未修改脚本 |

UI 自动测试使用模拟 DOM；用户截图补充了本次可见主面板的实际显示，不能据此声称所有页面/弹窗/分辨率都完成视觉回归。

独立验证使用生产函数或完整 worker，替换网络、iptables、DBus 等外部边界；没有操作宿主或路由器防火墙。覆盖 33 个规则场景、4 个 Game/静态回退边界、12 个 worker 故障场景、重建阶段模型、真实 ARM jq1.5/Xray 配置及本地 TLS wire 实验、真实 flock 两进程竞争。真实核心实验不含用户 Reality 服务器；其远端正常路径由用户实机 H3 日志补证。

### 7.2 历史追加验证：DNS 提交 290819e

该提交只改变 DNS 目标/查询预算和对应测试，没有改 Xray、QUIC、规则、UI 或二进制。完整 315 项结果属于此前主体快照；追加 DNS 改动单独验证，不把先前整套结果冒称为最新提交全量重跑。

追加定向回归 **21/21 通过，14.330 秒**，包括全部 18 项 DNS warmup 测试、5.4.4 的受影响用例及 5.4.2/5.4.3 的 DNS 状态用例。验证了首目标失败后用第二目标、每次 5 秒、间隔 1 秒，以及首目标成功立即返回。两个目标在本地 gfwlist 中都有规则，未命中 cdn.txt。

当时在 290819e 重新运行原隔离反例，确认 F545-04 的“丢弃失败查询却显示解析正常”仍存在；出口缓存写失败的原问题仍已修，同代 report/meta 分裂窗口仍存在。真实 flock 的 publish-first/stop-first 两种顺序再次均收敛至 off、generation 删除。新结果独立保存在 [DNS 追加验证](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/delta-290819e>)，保留此前证据。

该轮收尾按 290819e 基线复核 **159 个受跟踪文件，SHA-256 均未变化**；当时 Git 仅新增本文，详见 [最终完整性核对](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/final-integrity.json>)。原始 158 文件基线中的三项差异来自上述外部 DNS 提交，不能计作本轮审计修改。

### 7.3 仍缺少的实机验收

当前已确认正常启动、H3 成功、LAN 接管、DNS 与出口探测，并新增同实例约13小时的前后采样；尚未有以下实机证据：受控远端 UDP 失败后保持 TCP 可用、两轮恢复重新放行、Game 非 443 不中断、guard 丢失后的实际包路径、重建窗口 WAN 抓包、持续高负载及多时点资源曲线、socket drops新增原因。它们是后续验收项，不是断言当前用户网络正在出错。

### 7.4 本次 dd94145 逐项反例复测

所有结果重新写到 [merlin545-review-followup](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup>)，没有覆盖上一轮证据。调用当前生产函数或完整worker，以隔离的DBus/iptables/网络边界驱动；真实ARM jq1.5/Xray由qemu执行，锁竞争用两个实际进程与flock。**脚本退出0表示验证断言成立，其中包括“问题成功复现”，不表示产品无缺陷。** 没有连接用户路由器或修改任何防火墙。

| 复核对象 | 当前结果 | 反例/对照与证据 |
|---|---|---|
| F545-01：启动guard失败 | **仍复现** | 普通Vision＋auto＋仅QUIC，清掉接管后部分模式得到mangle RETURN/filter RETURN；有效Game分支仍保留Game/黑名单TPROXY，却留下443 RETURN/RETURN。见 [33场景](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/udp-reverify/rules-results.json>) 和 [4个Game边界](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/udp-reverify/rules-edge-results.json>) |
| F545-01：运行中guard未知/失效 | **仍复现** | 完整worker对查询错误、空输出、ESTABLISHED后挂接均接受guard并切prefer_tcp；已prefer_tcp时guard消失只改probe_error仍保留gate。阴性对照：原本接管且查询明确guard缺失时，会保留接管。见 [12个worker场景](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/udp-reverify/worker-results.json>) |
| F545-02：静态普通Vision | **仍复现** | 档2或档3无效Game整体禁用mangle，黑名单27015丧失TPROXY；有效Game时27015与7777仍接管。规则模型区分系统RETURN与CHN拒绝，未做WAN抓包 |
| F545-03：空数组＋legacy字段 | **仍复现，正常输入对照通过** | 空outbounds＋有效outbound得到ACTIVE=0/VISION=0/MANGLE=1；一个普通Vision出站、无路由、无443gate。正常非空outbounds得到ACTIVE=1/ORIG=1、双出站/桥/路由/初始gate。两者实际ARM Xray配置检查都rc0，说明预检接受并不能发现策略不一致。见 [生成与核心结果](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/xray-reverify/f545-03-reverify-results.json>) |
| F545-04：DNS丢弃失败样本 | **仍复现** | 查询失败且generation变化，helper rc0；实际诊断函数显示“解析正常”，持久状态却为degraded/source=startup/time=01:00:00。见 [DNS/出口3项](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/dns-reverify/edge-results.json>) |
| R2：基线保存失败 | **已修反例仍通过** | 开门、关门两个方向都回滚；恢复可写后下一轮自愈；缺baseline和同policy漂移拒绝提交 |
| R3：探针端口耗尽 | **已修反例仍通过** | 恢复普通Vision静态保护，guard可用时443为RETURN/REJECT；有效Game/黑名单非443保留。无效Game仍触发F545-02，不把两项混写为全部已修 |
| R4：确认轮curl60 | **已修反例仍通过** | 首轮path_failed、确认轮证书错误，最近成功仍在600秒内，保持quic_allowed/probe_error、fail=0，未新增443 RETURN。见 [确认轮结果](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/udp-reverify/confirmation-error-result.json>) |
| R5：出口meta写失败 | **原修复仍通过；同代混读仍复现** | 写失败rc1且缓存外国IP清为“-”；另一个受控窗口中meta已是ip_mismatch，report暂时仍含旧IP，随后才清空 |
| R6：DNS发布/停止竞争 | **已修反例仍通过** | publish-first与stop-first两个真实flock顺序，最终均off、generation已删除。见 [两进程结果](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/dns-reverify/dns-lock-results.json>) |
| 缺RULES_AWK＋baseline | **仍复现** | 完整worker仍删除gate、发布passed/quic_allowed；保留“异常文件缺失”限定 |
| 重建保护连续性 | **规则模型仍复现缺口** | steady REJECT→flush后RETURN→reapply后REJECT，见 [3阶段结果](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/udp-reverify/lifecycle-results.json>)；没有测量实机窗口或WAN实际转发 |

本次重跑包括33个规则场景、4个Game边界、12个完整worker场景、3个生命周期阶段、2种自定义输入/ARM配置检查、3个DNS/出口边界、2个真实锁竞争顺序和1个确认轮场景。W1/W2的旧完整配置矩阵和真实wire实验保留为历史证据，相关生产代码/核心未变；本次不声称重新做了所有wire实验或315项全量测试。当前实机持续H3成功另为普通Vision派生UDP出站提供外部正常路径证据。

## 8. 建议顺序、实机取证和证据索引

1. **先修 F545-01**：guard 失败/查询未知/顺序无效/运行中移除，要以最终流量路径验收，保留白名单和 ACL。
2. **随后修 F545-02、F545-03**：拆开 443 与非443接管开关，统一有效出站归一化。
3. **补状态准确性**：DNS 成功/失败/丢弃分离，记录失败原因；出口 report/meta 采用一致快照。
4. **并入首轮保护修补**：缺验证器禁止切换、重建全过程保护；以包路径验收，不只检查状态。
5. **再做可观测性与扩展**：关联socket drops、CPU/UDP错误、RSS曲线；验证探针错峰与恢复时延；最后评估raw别名。保持单核心与有限探测成本。

### 8.1 当前实测配置的建议

目前普通 `xtls-rprx-vision`＋Reality＋仅QUIC＋auto on 的正常路径有持续运行证据，**没有理由仅凭这份日志改成全量UDP、全体节点手改-udp443或直接调整Go/内核参数**。如果增加游戏，选QUIC+Game并填写实际UDP端口；非443游戏本来可用普通Vision，是否更稳定/更快仍取决于外层TCP、服务端UDP/NAT和具体游戏。

对下一轮修复的核心验收是：远端UDP失败但TCP仍可用时能够正确降级；降级后的两轮成功恢复；非443游戏不受443gate误伤；guard自身不可用、规则查询失败及重建时不出现未授权扩大直连范围。当前长时正常运行不会覆盖这些故障注入场景。

### 8.2 建议保留的只读现场样本

以下仅为用户后续手动取样建议，本次未执行。使用老BusyBox已有的cat/awk/iptables接口；在相同进程/starttime/socket下分别于空闲、业务活跃、出现卡顿时取样，优先找相关性。记录正常退出或重启后须重新选inode，不跨socket计算drops增量。

```sh
date
cat /proc/uptime
cat /tmp/ss_udp_core.owner
cat /tmp/ss_quic_probe.owner
cat /proc/net/udp
cat /proc/net/udp6
awk '/^Udp:/ {print}' /proc/net/snmp
[ ! -r /proc/net/snmp6 ] || awk '/^Udp6/ {print}' /proc/net/snmp6
cat /proc/loadavg
[ ! -r /proc/softirqs ] || cat /proc/softirqs
cat /proc/sys/net/core/rmem_default
cat /proc/sys/net/core/rmem_max
iptables -t filter -S FORWARD
iptables -t filter -nvxL SHADOWSOCKS_QUIC_GUARD
iptables -t filter -nvxL SHADOWSOCKS_QGUARD_CHN
iptables -t filter -nvxL SHADOWSOCKS_FWD_CHN
iptables -t mangle -nvxL SHADOWSOCKS_CHN
dbus get ss_runtime_quic_meta
```

部分厂商固件可能没有某些UDP统计字段或proc文件，缺失应记为“不可用”，不当作零错误。以上均不修改配置/计数；不要用 `iptables -Z` 清零来掩盖时间线。只读快照仍不能代替业务抓包，尤其 FWD TCP REJECT 的新增需要目的地址与连接时序才能定位。

### 8.3 证据保存范围

当前复核：[followup证据目录](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup>)；当前源码基线：[baseline.json](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/baseline.json>)。收尾完整性与文档链接核对写入 [final-integrity.json](</C:/Users/Zen/AppData/Local/Temp/merlin545-review-followup/final-integrity.json>)。已核对161个受跟踪文件：仅本文变化，其余160个SHA-256不变，无文件缺失或新增跟踪项；程序、测试、配置和二进制均保持原样。`git diff --check`通过。

证据目录：[merlin545-review](</C:/Users/Zen/AppData/Local/Temp/merlin545-review>)。TEMP 证据可能被系统清理，本文已记录关键输入、结果和限制。

- [原始文件基线](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/baseline.json>)、[最新提交基线](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/latest-baseline.json>)。
- [完整回归日志](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/regression.log>)。
- [规则场景](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/rules-results.json>)、[Game 边界](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/rules-edge-results.json>)、[worker 反例](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/worker-results.json>)、[重建阶段](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/udp/lifecycle-results.json>)。
- [确认轮错误分类复测](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/confirmation-error-result.json>)。
- [自定义配置矩阵](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/custom-results.json>)、[空数组旧字段完整链](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/empty-legacy-results.json>)、[真实 ARM wire](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/mux-wire-results.json>)、[辅助出站依赖保留](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/xray/dependency-and-baseline-results.json>)。
- [DNS/出口边界](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/edge-results.json>)、[真实锁竞争](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/dns-lock-results.json>)、[命令检测兼容实验](</C:/Users/Zen/AppData/Local/Temp/merlin545-review/exit-dns/compat-results.json>)。
