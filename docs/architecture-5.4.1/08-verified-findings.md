# 08 5.4.1 问题复核、隔离复现与修补顺序

> 日期：2026-12-02。源码基线：`044ef42191e06298f0afb6458aa7f14e1adcd7ed`，版本 `5.4.1`。用户当前使用前提为 **VLESS + TCP + Reality + 普通 xtls-rprx-vision**，暂不考虑更换 flow。本轮只审计、更新文档；未修改程序、运行配置或二进制。返回[总览](../architecture-5.4.1.md)。

## 1. 结论与证据等级

本章重新检查此前建议的触发条件和完整调用链，并用临时环境运行原函数、原页面代码或包内 Xray。这里的“已复现”指本机隔离环境；没有连接用户路由器，也没有证明每项已在用户实机发生。

后续用户提供了路由器诊断快照，交叉解释见 [09 实机补充](09-router-snapshot-review.md)。该快照的 UDP 本机计数相互吻合，DNS degraded 属于启动查询结果；不能直接据此认定下列全部问题已经触发。

最终逐项 Source 对照、实机补充后的推荐范围与验收汇总见 [10 最终建议](10-final-recommendations.md)；本章保留反例、触发条件和实验边界。

| 编号 | 结论 | 已验证的影响 | 对当前普通 Vision 用法的优先级 |
|---|---|---|---|
| F01 | 节点 DNS 回退结果未贯通 | 备用 DNS 成功后，最终域名配置仍依赖失败的主 DNS | 高；使用域名节点时直接相关 |
| F02 | 协议组合校验与隐藏 flow 处理不足 | WS+Reality 可从页面保存但核心拒绝；切传输后旧 Vision 可隐藏残留并导致运行时失败 | 中高；编辑传输/安全层时触发，保持正确 TCP+Reality 不触发这些例子 |
| F03 | 自定义 JSON 测试与主运行语义不同 | 同一合法输入在测试配置成功访问目标，主配置因丢路由失败 | 中高；使用依赖顶层字段的自定义 JSON 时相关 |
| F04 | UDP 计数读取失败被当成零 | 假零、恢复后的假新增流量、假 Game 端口告警 | 中；影响观测和排障，不证明转发失效 |
| F05 | 旧 UDP 探针可以发布过期结果 | 停机后 DBus 污染；重建中短暂混用新档位和旧结果 | 中；正常重启的新同步探针会纠正，停机 UI 有抑制 |
| F06 | 路由器重打包遗漏 CSS | 页面依赖的 ss-tables.css 不进入重打包输出 | 低；确定且修补范围小 |
| H01 | 语义预检与失败恢复可加强 | DNS/协议失败发生时，旧服务已停止；默认关闭而非恢复旧配置 | 可用性补强；与 F01/F02 一起设计 |
| H02 | 自定义配置校验缓存只识别核心大小 | 同配置、同大小异内容核心可能跳过预检 | 条件性风险；未证明真实发布版本曾发生碰撞 |

### 1.1 本轮明确不列为故障的事项

- **TPROXY 接管 UDP/443 后，普通 Vision 在出站拒绝它**，属于当前 flow 行为。TPROXY 保留原始目标和 UDP 类型，本地接收端口 3333 不会把目的端口变成 3333，也不会把请求变成 TCP。
- 页面已经提供 Vision 提示，UDP 状态写的是“本机链路就绪”，探针文本明确“不验证远端 UDP 应答”。不能报告成“界面完全没有说明”或把本地 ok 当作错误承诺。
- 被 TPROXY 接管的包不会因 Xray 拒绝就自动转回 FORWARD 直连。提前 REJECT 是否改善应用回退速度是后续实机性能问题，不作为必须修复的转发缺陷。
- 没有本轮证据证明当前内存、GC、缓冲区或超时参数导致了用户的卡顿。也不根据旧内核版本就认定 Xray UDP 不可用。
- 关闭 sniffing 时生成器误返回失败、Vision/Mux 提示污染 JSON 的旧问题已在当前基线修正。

证据：[UDP 规则](../../shadowsocks/ss/ssconfig.sh#L2789)、[Vision 提示](../../shadowsocks/ss/ssconfig.sh#L1152)、[UI 本地状态语义](../../shadowsocks/webs/Main_Ss_Content.asp#L1321)、[探针边界文本](../../shadowsocks/ss/cru/udp.sh#L196)、[此前核心实验](06-xray-binary-evidence.md)。

## 2. F01：节点 DNS 回退未贯通

### 2.1 原代码的组合行为

1. [ss_dns_bootstrap_ipv4](../../shadowsocks/scripts/ss_dns.sh#L106) 先查主解析器，失败后查 `223.5.5.5`，再有限时调用系统解析。
2. [resolv_server_ip](../../shadowsocks/ss/ssconfig.sh#L533) 得到 IP 后记录 `ss_basic_server_ip`，但写入 `ss_server.conf` 的仍是原先选择的 resolver。
3. 同一函数写入 `/tmp/ss_host.conf` 的成功 IP 只是记录；当前链没有把该文件加载到 dnsmasq 配置中。
4. [手动 Xray 生成](../../shadowsocks/ss/ssconfig.sh#L1150) 恢复 `SS_CONFIG_SERVER_ORIGINAL`，使最终 outbound 继续使用节点域名。
5. [自定义节点解析](../../shadowsocks/ss/ssconfig.sh#L1097) 也保留最终出站域名并写出原 resolver。

### 2.2 本轮执行与结果

隔离运行原 DNS 帮助函数、配置生成与名单逻辑；文件路径映射到 TEMP，`nslookup`、DBus、ipset、服务操作使用 mock。主 DNS 固定失败，备用 DNS 返回文档地址 `198.51.100.77`。

| 用例 | bootstrap | 最终 Xray address | 生成到 dnsmasq 配置目录的片段 | 结果 |
|---|---|---|---|---|
| 手动域名节点 | 备用成功 | node.audit.invalid | server=/node.audit.invalid/114.114.114.114#53 | 继续引用失败主 DNS |
| 自定义域名节点 | 备用成功 | node.audit.invalid | 同上 | 同样复现 |
| 固定 IPv4 对照 | 无须域名查询 | 198.51.100.88 | 无该片段 | 不经过此缺口 |

手动/自定义两例均把 `198.51.100.77` 加入 white_list。`/tmp/ss_host.conf` 中存在 `address=/node.audit.invalid/198.51.100.77`，但生成后的 dnsmasq 配置目录无此文件的链接或引用。

这证明最终配置不一致。实际连接失败还要求：**节点是域名、核心的系统解析经过该 dnsmasq、主解析器持续失败且没有可用缓存等其他成功路径**。本轮没有模拟完整路由器 DNS 栈，不宣称所有域名节点都无法使用。

### 2.3 后续地址检查也应一起处理

[check_ip](../../shadowsocks/scripts/ss_reboot_job.sh#L123) 只查询原主解析器，未采用 bootstrap 回退。原主 DNS 仍失败的 mock 中，该任务退出 1、保留原记录、不触发重启。

“只重启 dnsmasq”分支在地址变化时更新 `/tmp/ss_host.conf`，随后重启 DNS；mock 轨迹没有更新 `ss_basic_server_ip` 或 white_list。它需要和实际连接地址一起考虑，但**地址不同不等于必然回环**，还取决于新地址是否被本机代理规则匹配。

建议定义统一契约：实际连接使用哪个地址、Reality serverName 保留什么值、哪些地址必须直连豁免，以及 DNS 轮换时怎样更新。不能只把域名替换为 IP 并连带改掉握手名称，也不能把加载静态 address 记录当作无需后续刷新的一次性修复。

## 3. F02：组合校验缺口可以从 UI 触发

### 3.1 WS + Reality：保存、生成、核心三个阶段不一致

临时 Node 用例复用现有测试的页面 fixture，执行完整生产 ASP 脚本中的 `verifyFields → updateXrayCapabilities → save`。从 VLESS TCP/Reality 改为 WS/Reality，观察到：

```text
alerts = []
postCount = 1
ss_basic_v2ray_network = ws
ss_basic_v2ray_network_security = reality
ssconf_basic_v2ray_network_1 = ws
ssconf_basic_v2ray_network_security_1 = reality
```

原共享生成器和主 `create_v2ray_json` 都返回 0；手动生成分支没有调用核心预检。将生成的文件交给当前包内 Xray：

```text
exit = 23
REALITY only supports RAW, XHTTP and gRPC for now.
```

这不是绕开页面直接写 DBus 的假设案例，正常页面保存可以到达。证据：[页面组合检查](../../shadowsocks/webs/Main_Ss_Content.asp#L815)、[生成器检查](../../shadowsocks/scripts/ss_xray_config.sh#L31)、[手动主分支](../../shadowsocks/ss/ssconfig.sh#L1149)。

最终 Source 对照还确认：旧 [create_v2ray_json:1841](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1841) 在 manual/custom 分支汇合后统一执行核心配置测试，当前测试位于 custom 分支内部，手动覆盖减少。旧 WAN 路径可跳过生成，且旧测试在停服务后，因此不能把原版描述为“每次启动均有无损预检”。应补正确的退出码预检，不回退复制旧输出 grep。

### 3.2 隐藏的旧 Vision 仍会提交

从 TCP/Reality/Vision 切为 WS/TLS 或 TCP/none 后，flow 行隐藏，但原 `xtls-rprx-vision` 仍进入活动字段和节点字段，保存没有报错。

进一步使用包内核心进行本机对照：

| 配置 | run -test | 运行期观察 |
|---|---|---|
| TCP + none，无 flow | 通过 | 模拟节点收到 VLESS 载荷 |
| TCP + none，残留 Vision | 通过 | 连接后拒绝，未写 VLESS 载荷 |
| WS + TLS，无 flow | 通过 | 本机 TLS 1.3 与 WS 升级成功，收到载荷帧 |
| WS + TLS，残留 Vision | 通过 | TLS/WS 建立后报 XTLS only supports TLS and REALITY directly for now |

模拟端不实现完整 VLESS 服务，载荷对照只证明封装/拒绝分支，不是远端互通测试。gRPC+Reality+Vision 仅做了配置接受检查，本章不将其泛化为已实测失败。

建议统一 UI 与生成器的协议/传输/安全层/flow 能力检查；协议切换时明确处理不再适用的字段；再用核心预检补充格式和模块检查。**只补 run -test 不足以解决运行期才拒绝的 flow 组合。**

用户始终保持正确 TCP+Reality+Vision 时，不因这些错误组合的存在就推断当前连接有故障。

## 4. F03：自定义 JSON 测试成功不代表主运行使用相同逻辑

[主配置](../../shadowsocks/ss/ssconfig.sh#L1224) 提取 outbounds 后套入插件顶层模板；[节点测试](../../shadowsocks/scripts/ss_webtest.sh#L250) 保留原顶层，仅替换 inbounds。

为排除“使用了裁剪核心不支持的路由”或“测试入站 tag 不匹配”，本轮输入使用：

- 第一出站 `default-block`，协议 blackhole。
- 第二出站 `selected-direct`，协议 freedom。
- 核心明确支持的 `inboundTag → outboundTag` 规则；inboundTag 同时包含 `original`、`in-socks`、`in-redir`、`in-tproxy`、`webtest-socks`。
- 最终 HTTP 目标仅位于 `127.0.0.1` 随机端口。

输入、正式生成配置、节点测试配置，三个文件的真实核心 `run -test` **全部通过**。

| 生成路径 | routing | 核心日志选出的出站 | 本机目标命中 | 客户端结果 |
|---|---|---|---:|---|
| 正式主函数 | 丢弃 | in-socks >> default-block | 0 | 连接 reset |
| Webtest 原函数 | 保留 | webtest-socks -> selected-direct | 1 | HTTP/1.0 200 OK，正文 AUDIT-LOCAL-OK |

运行测试时仅把本地入口调整为 loopback 随机端口、调整日志位置，未修改两份配置的出站和路由内容。它验证的是两条路径的实际配置语义差异，不依赖 LAN TPROXY，也不声称测试了 Reality。

建议先明确产品契约：自定义 JSON 是“仅自定义出站”还是“允许受控顶层字段”。前者应在两个入口一致裁剪并明确提示，后者需要白名单、核心能力验证、端点绕行和路由 tag 的一致管理。不能直接无条件保留全部顶层字段。

对始终使用手动表单的单个 Reality 节点，此项优先级可降低。

## 5. F04：UDP 计数采集失败造成假数据和假告警

使用原 `udp.sh` 与原规则/策略 awk，模拟规则结构完全正常，仅注入计数读取失败。探针的 `iptables -S` 仍成功；`iptables -nvxL` 返回 4。

根因是 [141 行的管道](../../shadowsocks/ss/cru/udp.sh#L141) 没有保存 iptables 失败状态，空输出经 `sum_pkts`/`clean_uint` 变成 0，[measure_delta](../../shadowsocks/ss/cru/udp.sh#L151) 又把它当成有效计数处理。

| 时刻 | 模拟真实累计 | 采集结果 | 发布结果 |
|---|---:|---|---|
| 正常样本 | 42 | 42 | 正常累计 42 |
| 计数命令失败 | 仍为 42 | 错误归零 | probe=ok、累计 0，历史基线变 0 |
| 恢复读取 | 仍为 42 | 42 | probe=flow，误报“最近2秒新增42包” |

Game 对照中，真实 Game 入口已有 9 包；读取失败使它变为 0。结合模拟 FORWARD 尾部累计 250，触发“Game端口尚未命中”提示。恢复成功读取后显示 9 包并取消该提示。

这属于可复现的诊断错误。测试注入了命令失败，并未证明用户路由器正在频繁出现该错误，也未证明转发中断。

建议把“采集失败”和“有效零值”分开；失败不更新上次成功基线，不基于无效样本产生流量增量或 Game 告警。前后端都需要保留采集有效性：[runtimePacketCount](../../shadowsocks/webs/Main_Ss_Content.asp#L1294) 在已就绪状态下缺少数字仍会回退为 0，也会解析旧文本，不能仅删除后端数字字段就认为未知值已正确显示。

## 6. F05：UDP 过期结果发布，实际影响必须收窄

### 6.1 两把锁和四个调用入口

UDP 探针有独立 flock，生命周期另有锁。调用者包括启动过程、cron、页面状态查询和详细状态页。独立探针锁串行化探针，不能阻止 stop 同时运行。

原探针在 [35 行](../../shadowsocks/ss/cru/udp.sh#L35) 读取状态，在 [42 行](../../shadowsocks/ss/cru/udp.sh#L42) 直接发布。隔离测试保留真实 flock，在最终发布前暂停旧探针，执行原 `disable_ss` 函数的 mock 副作用路径后恢复探针：

```text
关闭完成：enable=0, state=disabled, probe=off, 包数字段已删除
旧结果发布后：enable=0, state=disabled, probe=ok, 包数=42
```

### 6.2 不能夸大的地方

- [UI](../../shadowsocks/webs/Main_Ss_Content.asp#L1323) 看到 disabled/off 时抑制本地就绪徽标和包数。因此不能说停机后必然重新显示绿色就绪；确认的是 DBus 和详情文本污染。
- 正常重启在 [write_udp_runtime_state](../../shadowsocks/ss/ssconfig.sh#L2671) 同步运行新探针。正常 flock 下，新探针等待旧探针结束后修正结果。
- 复现的重建中间态为“新 quic_game 档位 + 旧 42 包”，新探针完成后已纠正为 0。没有证据支持“旧结果永久覆盖一次完整成功启动”。

### 6.3 修补时避免引入死锁

父 apply 持有生命周期锁并同步等待 UDP 子探针，同时对子进程关闭 fd 8。若直接要求子探针发布前重新取得生命周期锁，父子会互相等待。

此外，`ss_runtime_exit_generation` 在同步 UDP 探针返回之后才发布，不能直接照搬出口 IP 的代际方案。

应先设计启动同步采样与后台采样的发布协议：何时生成 UDP 生命周期 token、谁持有发布锁、如何继承或由父进程发布。检查 token 与写回之间仍需避免时序空隙。本章没有实施这种重构。

## 7. F06：路由器重打包漏掉 ss-tables.css

主页面 [18 行](../../shadowsocks/webs/Main_Ss_Content.asp#L18) 引用 `/res/ss-tables.css`，但 [ss_pack.sh 的资源复制段](../../shadowsocks/scripts/ss_pack.sh#L44) 不包含它。

本轮把已安装页面和资源放进临时目录，执行原资源复制语句，只把 `/koolshare` 改为临时根；未运行 tar、安装或删除真实文件。

```text
资源复制退出码 = 0
已安装 ss-tables.css = 存在
复制后的 ss-tables.css = 缺失
页面引用的本插件资源中，唯一缺失项 = /res/ss-tables.css
```

首次安装该重打包内容会缺失这份样式；覆盖安装可能被旧文件或浏览器缓存掩盖。工作区的本地 Python 打包器复制整个受管目录，不等于它也存在相同遗漏。

建议修正路由器资源清单，并在输出端按页面引用验收文件完整性。现有重打包测试只检查退役脚本过滤，没有覆盖该资源依赖。

## 8. H01：启动预检与失败恢复属于设计补强

不能说“程序完全不预检”。[set_lock](../../shadowsocks/ss/ssconfig.sh#L349) 已检查配置快照结构和一致性，失败时保留旧服务。

进入 [apply_ss](../../shadowsocks/ss/ssconfig.sh#L3321) 后，顺序仍为停旧进程、撤 DNS/规则，再解析节点、生成协议配置、启动核心。用原函数注入无效 h2、全部 DNS 失败，两例都记录到：

```text
kill_process → restore_conf → flush_nat
→ DNS 或协议语义失败
→ close_in_five → enable=0 → disable_ss
```

它正确避免了继续使用半成品配置，但未恢复最后可用代理。DNS/防火墙清理并不等同于恢复旧代理配置。

建议先增加不破坏旧实例的候选配置生成、组合验证与可前置的核心检查；再设计运行快照、DBus 意图及回滚的一致关系。解析/握手可能依赖旧服务状态，不能承诺所有联网验证都可简单搬到最前面。

## 9. H02：预检缓存的二进制身份不足

[缓存签名](../../shadowsocks/ss/ssconfig.sh#L1256) 为“配置 MD5 + 核心字节数”。当前核心更新/安装只清理版本显示缓存；预检缓存通常保留到卸载或临时目录被清理。

原函数的临时控制流实验：首次预检调用 1 次；换成同大小、不同哈希且会失败的可执行替身后仍复用旧结果，调用数仍为 1；再改变替身大小，调用数变 2，并按预期拒绝。

这是替身实验，不是两份真实发布二进制的碰撞案例。条件同时包括自定义 JSON、配置未变、核心同大小替换、旧缓存仍存在。实际启动和监听检查仍执行，所以不应称为“坏核心必然被当作运行成功”。

建议缓存使用真实核心哈希或可信构建身份；更新成功、回滚、安装均明确失效。仅改版本显示缓存不足以处理该缓存。

## 10. 本轮已有测试与新增隔离实验

### 10.1 已有回归

| 测试 | 本轮结果 | 覆盖边界 |
|---|---|---|
| test_ui.cjs | 通过 | 页面脚本、SSH、HY2/UDP 联动等既有断言 |
| test_ui_save.cjs | 78 项通过 | 保存队列、草稿、状态及已有 Vision 提示 |
| test_package_builder.py | 12 项通过 | 临时包结构/来源契约，不操作实际安装包 |
| test_repack_retired.py | 1 项通过 | 退役脚本过滤 |
| test_nat_failures.py | 7 项通过 | NAT 失败清理、DNS 重载失败、UDP 降级 |
| test_protocol_support.py | 12 项通过 | 现有配置生成、主/测速支持组合、ARM 核心相关回归 |
| test_udp_probe_drift + UDPPathIntegrityTests | 16 项通过 | mock 规则漂移、ACL、基线；没有真实网络 namespace 操作 |
| bootstrap 与 reboot-job 指定用例 | 3 项通过 | 有界解析、失败保留记录、DNS-only 策略的锁内行为 |

Python 合计 51 项，另有 78 项页面保存回归及基础页面脚本检查。这里没有声称跑完仓库所有测试；已有测试通过并不覆盖本章新增反例。

### 10.2 新增隔离实验与持久记录

测试脚本和 mock 配置只放在本机 TEMP，未添加到程序或正式测试目录。以下临时路径便于本次追溯，本章已保留关键输入与输出，长期归档不依赖 TEMP。

| 临时目录/文件（相对 Windows 用户 TEMP） | 内容 |
|---|---|
| merlin541-dns-lifecycle-review/reproduce.py、results.json | 5 项 DNS/生命周期案例；逐例 JSON、DNS 配置、ipset、轨迹 |
| merlin541-dns-lifecycle-review/reproduce_job.py、job-results.json | 2 项节点 IP 检查案例 |
| merlin541-contract-bxkoh8we/results.json | 自定义配置 HTTP 对照、手动组合、运行期 flow 拒绝、缓存控制流 |
| merlin541_contract_review.py | 上述核心/配置实验脚本 |
| merlin541-ui-combination-review.cjs、merlin541-ui-combination-results.json | 完整页面保存的组合与隐藏 flow 反例 |
| merlin-udp-probe-audit-fd9fd87001a9/REPORT.md | UDP 调用者、锁、隔离方式和修补约束 |
| merlin-udp-probe-audit-fd9fd87001a9/run-1796268566521655027/results.json | 5 组 UDP 最终输出 |
| merlin541-verified-review/repack-resources/result.json | 原资源复制语句的缺失项检查 |

UDP harness 首次执行的测试器并发日志曾发生拼接问题；给测试日志加锁后重跑全部五组，本文引用最终成功一轮，不把测试器问题算作程序缺陷。

## 11. 建议实施顺序与验收

1. **节点地址与 DNS 契约。** 验收主 DNS 失败、备用成功、域名多地址/轮换、固定 IP、Reality serverName 保留与绕行集合一致。
2. **协议组合校验和前置候选检查。** 覆盖 UI 编辑、遗留配置、后台生成、隐藏 flow、配置级通过但连接级失败的组合；保护旧运行实例。
3. **UDP 观测准确性。** 分开无效计数与零，保留成功样本基线，设计不死锁的代际发布；验证停止、重启和页面触发交叠。
4. **自定义 JSON 契约。** 使用自定义 JSON 时提前至第一批；保证同输入在主运行与 Webtest 使用同一有效语义。
5. **小范围维护修补。** 重打包资源完整性、预检缓存核心身份可以单独处理。

普通 Vision 的 UDP443 既定拒绝不在必修清单中。是否优化应用回退延迟，应以真实应用与路由器测量为依据。新增 XHTTP、TLS pin、Reality 高级字段另作功能扩展，不与本章缺陷混排。
