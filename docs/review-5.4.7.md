# 5.4.7 修复与验收：HOLD 释放、QUIC 守卫、DNS 快照与在线更新

审查日期：**2026-12-28**。修复前参照：标签 `5.4.6`（`c7d10f588e2adfbc7cc90a2900f13dfe6b50fe93`）。当前 `main`：`fe482d96141020469cc7d4c8737282d724b90129`。本文覆盖该基线之后进入 5.4.7 的全部改动，重点核对 [PR #3](https://github.com/guijianchou/v2ray_bin_lite/pull/3)、[PR #4](https://github.com/guijianchou/v2ray_bin_lite/pull/4)、[PR #5](https://github.com/guijianchou/v2ray_bin_lite/pull/5)。结论以当前源码、隔离回归和本机命令结果为准，不复述 PR 描述中的通过数字。

同日按用户补充要求，又把核心验收收窄到 **Xray + UDP**：重跑全部相关测试文件，并用“该模式实际会代理的 UDP/443 目标”重新核对 F547-R01。AnyTLS 等其他协议本轮不作为核心验收对象。

本文未操作路由器，未做真机升级、故障注入或 WAN 抓包。5.4.6 的正常链路、HOLD 设计和实机边界仍以 [5.4.6 报告](review-5.4.6.md) 为准；[5.4.5 审计](review-5.4.5.md)保留更早的反例与历史日志。本地回归通过不等于 Merlin 380 真机已经验收。

## 1. 本轮结论

5.4.7 没有更换协议，也没有升级 Xray 或其他分发二进制。本轮把 5.4.6 留下的失败 apply / HOLD 残留、守卫检查过严、DNS 镜像写失败误报，以及 apply 日志管道被后台进程拖住这几条路径补上，并恢复本项目自己的整包在线更新。

代码审查确认：失败 apply 与退役节点中止现在会在 `flush_nat` 之后释放 `SS_HOLD*`；`SS_PRESERVE_FIREWALL_ON_ERROR=1` 仍保留 HOLD。部分 HOLD 建立失败会丢弃已复制的 `ss_hold_*`。DNS 权威快照提交成功后不再因旧镜像字段写失败而返回发布失败。在线更新只从 `guijianchou/v2ray_bin_lite` 取包，SHA-256 不一致时不解压、不运行 `install.sh`。

同时确认一项需要单独看待的行为变化：普通 Vision 在 QUIC 守卫安装失败时，5.4.7 不再调用 `ss_quic_keep_tproxy`。对**该模式实际会代理的 UDP/443** 复测后：健康静态 Vision 在模式 1/2/5/6 均为 mangle `RETURN`、FORWARD `REJECT`；守卫挂钩插入失败后，模式 2 仍可由 `SHADOWSOCKS_FWD` 拒绝，模式 1/5/6 的 FORWARD 变为 `RETURN`。日志仍写“FORWARD 拒绝”，状态文案仍写“保留 UDP/443 接管”。该项记为 **F547-R01**，本轮只记录实测证据和可选修复方案，不改防火墙策略。

| 编号或主题 | 触发条件 | 5.4.7 当前行为 | 证据边界 |
|---|---|---|---|
| 失败 apply 释放 HOLD | `close_in_five` 且未设置保留标志 | 先清 `SS_APPLY_IN_PROGRESS`，再 `disable_ss`；`flush_nat` 成功后 `hold_end` | 隔离规则模型覆盖 `disable_ss` 释放；`close_in_five` 本身只核对了源码中的标志清除 |
| 退役节点中止 | 选中 koolgame / HAProxy / 本地聚合后 apply | `flush_nat` 后若 HOLD 仍在则 `hold_end`，失败返回 1 | 生产 `apply_ss` 退役分支有回归；不是真机切节点 |
| 保留失败现场 | `SS_PRESERVE_FIREWALL_ON_ERROR=1` | 提升 HOLD 到 FORWARD 首位后退出，不释放 | 与 5.4.6 保留分支一致 |
| 部分 HOLD 建立失败 | 复制 ipset 或回放 HOLD 链中途失败 | `ss_firewall_hold_discard_partial` 清链和 `ss_hold_*` | 注入失败后集合与链消失；清理自身再失败时仍可能留残留 |
| QUIC 守卫检查 | 重建期间 HOLD 占 FORWARD 首位，或旧 libiptc 链序变化 | 检查时跳过首位 HOLD；比较前规范化链序；重建成功后回写期望 dump | 规则模型覆盖；不是真机 iptables 输出 |
| 静态 Vision 守卫失败 | 普通 Vision、自动关闭、守卫写入失败 | 保持 UDP/443 `RETURN`，不把 443 送进会拒绝它的核心 | 见 F547-R01；模式 2 与其他模式结果不同 |
| DNS 快照权威 | 快照写入成功，旧 `ss_runtime_dns_query_*` 写失败 | 返回 0；页面、诊断和周期复测读快照 | helper 与读者回归通过；旧镜像读者仍可能看到过期字段 |
| apply 日志捕获 | restart 留下继承 stdout 的后台子孙进程 | restart 输出写入文件再按行回放，捕获管道不再等那些进程 | 既有 overlap 回归通过；未在 BusyBox 1.17 真机复测 |
| 在线更新 | 5.4.7 页面检查到更高 Release，用户确认后执行 `ss_update.sh` | 下载本仓库包和 `.sha256`，校验通过才解压并运行包内 `install.sh` | 离线假 curl / 假 install 回归通过；没有路由器端到端下载安装 |

相关入口：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[ss_quic_guard.sh](../shadowsocks/scripts/ss_quic_guard.sh)、[ss_dns.sh](../shadowsocks/scripts/ss_dns.sh)、[ss_config.sh](../shadowsocks/scripts/ss_config.sh)、[ss_update.sh](../shadowsocks/scripts/ss_update.sh)、[页面更新入口](../shadowsocks/webs/Main_Ss_Content.asp)。

5.4.6 标签之后、5.4.7 功能提交之前，仓库还合并了 Source 预检 / 测试守卫，以及许可证与 README 文档。它们不改变本轮运行时防火墙或更新协议，但解释了 `5.4.6..main` 里多出来的 `tools/`、测试守卫和许可证文件。

## 2. HOLD 释放与部分建立失败

### 2.1 失败 apply 为何会留下 HOLD

5.4.6 的 `disable_ss` 只在 `SS_APPLY_IN_PROGRESS != 1` 时调用 `ss_firewall_hold_end`。重建过程中这个标志保持为 1，避免中途 `disable_ss` 拆掉仍在保护旧策略的 HOLD。问题出在失败收尾：`close_in_five` 随后调用 `disable_ss`，标志仍为 1，HOLD 链和 `ss_hold_*` 会留在路由器上。下一次普通应用或停止都要先面对这组残留。

5.4.7 在非保留分支里先把 `SS_APPLY_IN_PROGRESS` 置 0，再 `disable_ss`。`disable_ss` 仍先 `flush_nat`；NAT 清理失败时保留 HOLD 并返回失败。只有清理成功后才释放 HOLD。显式停止走同一条 `hold_end`。

`SS_PRESERVE_FIREWALL_ON_ERROR=1` 时，`close_in_five` 不进入上述关闭路径。它尝试把仍活动的 `SS_HOLD` 提升为 FORWARD 第 1 条，然后保留当前核心、接管规则和过渡保护。提升失败只记日志，不改成强制拆除。

退役节点中止不走 `close_in_five`。`apply_ss` 在 `flush_nat` 之后若 HOLD 文件仍在，就调用 `hold_end`；失败则返回 1，并保持启动中止状态。成功后才把 `SS_APPLY_IN_PROGRESS` 清 0，恢复 dnsmasq。

对应回归：`test_close_in_five_releases_hold_after_failed_apply`、`test_retired_abort_releases_hold_without_leaving_reject`、`test_failed_apply_stop_preserves_hold_then_explicit_stop_releases`。其中 `close_in_five` 用例核对了源码含 `SS_APPLY_IN_PROGRESS=0`，再以该标志调用生产 `disable_ss`；它没有完整跑完带 5 秒倒计时的 `close_in_five`。

### 2.2 部分 `ss_firewall_hold_begin` 失败

5.4.6 在复制 `ss_hold_*` 或回放 HOLD 链失败时，多数分支只删工作目录并返回，已经创建的 `ss_hold_*` 可能留下。后续规则若仍按这些集合名匹配，保护范围会和当前活动名单脱节。

5.4.7 增加 `ss_firewall_hold_discard_partial`：清 `SS_HOLD*` 命名空间，再尝试 flush / destroy 四个 `ss_hold_*`。全部成功才删除 HOLD 状态文件和 phase 文件。任一步失败则返回 1，不假装半成品已经消失。`hold_begin` 在读名单、建集合、回放、写快照、挂 FORWARD 失败时都改走这条丢弃路径。

`test_hold_begin_failure_discards_partial_ipsets` 覆盖了建链失败和读 `gfwlist` 失败。它证明注入点之后集合不再存在，不证明 `ipset -X` 在真机引用计数非零时也能删掉集合。

### 2.3 重建期间 HOLD 保持首位

`apply_nat_rules` 在 `apply_forward_guard` 之后、以及 QUIC 守卫处理之后，都会在 HOLD 仍活动时把它提升回 FORWARD 首位。提升失败则进入保留分支并返回 1。`ss_guard_hook_first` 在检查 QUIC 守卫时，若 FORWARD 第一条是 `-i br+ -j SS_HOLD`，会跳过这一条，再要求下一条是预期的 UDP/443 守卫挂钩。这样重建窗口里 HOLD 可以继续挡在最前，同时不把“守卫不在第 1 条”误判成守卫丢失。

`test_hold_stays_first_after_forward_guard_rebuild` 与 `test_hold_rebuild_then_release_keeps_new_policy` 覆盖了提升和释放后的新策略。HOLD 仍只保护旧策略已经选中的 LAN 转发范围，不是整张防火墙的原子替换。冷启动、CTF、已有 conntrack 和多故障组合仍待实机验收。

## 3. QUIC 守卫恢复与静态 Vision

### 3.1 检查、回写与残留 `SS_QR_*`

`ss_quic_guard_check` 现在对当前 dump 和期望 dump 都做 `ss_guard_normalize` 后再比较。规范化只调整链与链之间的展示顺序，不重排同一条链内部的规则。这与 5.4.6 已记录的旧 libiptc 字典序一致。

`ss_quic_guard_ensure` 在规范链重建失败时调用 `ss_quic_guard_ensure_cleanup`：若规范守卫已经完整，就提升它并清掉 `SS_QR_*`；否则保留一条已验证完整的替代链，并返回失败。规范链检查通过后，`ss_quic_guard_rewrite_expected` 用当前内核 dump 回写期望文件；回写失败被忽略，不把已经验证通过的守卫改判为失败。

`test_guard_check_accepts_normalized_chain_order` 把期望文件的链序反过来后，检查和 ensure 仍能通过，且 FORWARD 上不再留 `SS_QR_*` 挂钩。

### 3.2 守卫失败后的分流

`apply_quic_guard` 失败后，5.4.7 先记下失败前的 `SS_QUIC_AUTO_ACTIVE`，再清自动标志：

- `mangle != 1`：UDP 已降级，TCP 规则继续，apply 不因此中止。
- 失败前自动探测开启：仍调用 `ss_quic_keep_tproxy`，去掉 UDP/443 `RETURN` 并保留 443 TPROXY；keep 失败则保留现场并中止。
- 失败前是普通 Vision 静态策略：不再 keep TPROXY，日志写“保持 UDP/443 跳过与 FORWARD 拒绝”。

`test_udp_degraded_guard_failure_does_not_abort_tcp` 覆盖了 `mangle != 1` 时 TCP REDIRECT 仍在。`test_guard_failure_preserves_udp443_game_blacklist_tproxy` 覆盖了自动模式 443 仍为 TPROXY、静态模式 443 为 RETURN，以及黑名单非 443 仍 TPROXY。该用例默认模式是全局（`mode=5`），注释写了 FORWARD 拒绝，但断言只检查了 mangle 结论。

### 3.3 F547-R01：静态 Vision 守卫失败后的 FORWARD 与文案

本轮再次用生产 `apply_nat_rules` 和规则模型复测。FORWARD 结论必须按**该模式会代理的目标**判断，不能拿默认空集合的 UDP/443 代替：

| 模式 | 代理目标集合 | 健康静态 Vision 的 FORWARD |
|---|---|---|
| 1 gfwlist | `gfwlist` | REJECT |
| 2 大陆白名单 | 非 `chnroute` | REJECT |
| 5 全局 | 默认目标 | REJECT |
| 6 回国 | `chnroute` | REJECT |

若误用默认空集合，模式 1 的非 gfw 目标、模式 6 的非 chnroute 目标本来就会 RETURN，不能据此判断守卫是否生效。上一稿表格里“1 / 5 / 6 关 → RETURN”没有区分健康路径和失败路径，也没有固定代理目标，现予更正。

守卫失败注入仍为 `FAIL_RULE='-I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD'`。`apply_quic_guard` 写入失败后会 `clear_quic_guard`，跨模式 QUIC 拒绝链被撤掉。复测使用上表同一组代理目标：

| 模式 | 自动探测 | mangle UDP/443 | FORWARD UDP/443 | FORWARD 挂钩 |
|---|---|---|---|---|
| 1 | 关 | RETURN | RETURN | 无 |
| 1 | 开 | TPROXY | RETURN | 无 |
| 2 | 关 | RETURN | REJECT | 仅 `SHADOWSOCKS_FWD` |
| 2 | 开 | TPROXY | REJECT | 仅 `SHADOWSOCKS_FWD` |
| 5 | 关 | RETURN | RETURN | 无 |
| 5 | 开 | TPROXY | RETURN | 无 |
| 6 | 关 | RETURN | RETURN | 无 |
| 6 | 开 | TPROXY | RETURN | 无 |

模式 2 在守卫失败后仍 REJECT，是因为 `apply_forward_guard` 只在主模式为 2 时安装 `SHADOWSOCKS_FWD`。模式 1/5/6 没有这道兜底。自动探测开启时，失败分支仍 `keep_tproxy`，应代理的 UDP/443 继续 TPROXY；这些包走 INPUT，不再依赖 FORWARD 拒绝。静态 Vision 失败时 443 保持 RETURN，模式 1/5/6 上到达 FORWARD 的应代理 QUIC 不再被拒绝。

生产日志与状态也不一致：

- 四种模式、静态 Vision、守卫失败时，都先出现“跨模式 UDP/443 守卫写入失败，已撤销本次守卫”，随后仍写“QUIC守卫不可用：普通 Vision 保持 UDP/443 跳过与 FORWARD 拒绝，不把 UDP/443 送入会拒绝该流量的核心。”模式 2 的 FORWARD 拒绝成立；模式 1/5/6 不成立。
- 自动探测开启、全局模式失败时，日志为“保留UDP/443 TPROXY与Game/黑名单接管”，与 mangle TPROXY 一致。
- `write_udp_runtime_state` 在 `guard_failed` 且 `mangle=1` 时一律追加“已停用自动回退并保留UDP/443接管，普通Vision可能等待客户端超时回退”。静态 Vision 本轮已经不再接管 UDP/443，这句与 mangle `RETURN` 不符。健康静态 Vision 的状态仍是“普通 Vision：UDP/443 由守卫拒绝促回退 TCP……”，失败后这句前缀也还在。

5.4.6 在同样失败时对静态 Vision 也调用 `ss_quic_keep_tproxy`。5.4.7 改成保持跳过，模式 2 仍有 FORWARD 兜底。这是明确的行为变化。本轮不改策略，可选方案供确认：

1. 非模式 2 的静态 Vision 守卫失败时恢复 `ss_quic_keep_tproxy`，回到 5.4.6 的“交给会拒绝 443 的核心”。
2. 守卫无法确认时进入保留/中止分支，不带着“FORWARD 拒绝”文案继续 apply。
3. 守卫失败后为模式 1/5/6 补一条仅覆盖应代理 UDP/443 的 FORWARD 拒绝。
4. 只修正日志和状态文案，使模式 1/5/6 明确写出“守卫缺失，应代理 QUIC 可能按系统转发离开”。

上述结果来自规则解释模型和生产 `echo_date` 输出，不是 Merlin 380 抓包。它证明当前脚本在该注入下会生成这些规则和文案，不证明真机上一定已经出现明文 QUIC 外发。

## 4. DNS 快照与 apply 日志

### 4.1 快照提交成功即成功

`ss_dns_publish_runtime_state` 仍先写 `ss_runtime_dns_snapshot`。快照失败时，继续作废快照、把旧状态打成 `unknown`，并返回 4。快照成功后，旧的 source / reason / time / state 改为尽力写入，失败不再把返回码改成 4，函数返回 0。

页面 `update_dns_indicator`、`ss_proc_status.sh` 和 `udp.sh` 在快照存在时只读快照；快照无效或跨代时标为 unknown，不回退拼接旧键。因此“快照成功、镜像失败”不再让复测调用方以为发布失败。仍直接读旧键、且现场没有快照的读者，才会看到镜像字段。

`test_546_status` 与 `test_546_audit_fixes` 已按这个契约改断言：旧 reason 写失败时期望发布成功，只有快照写失败才期望 `publish_failed`。

### 4.2 apply 日志改为文件回放

原先 `ss_config.sh` 在捕获块里直接跑 `ssconfig.sh restart`，整块 stdout 接到 awk 管道。restart 若留下继承该管道的后台子孙进程，awk 要等到那些进程退出才结束，页面会一直看不到 `SS_APPLY_END`。

现在 restart 的输出追加到 `$work/live`，捕获进程按行把新内容送进原来的管道；restart 退出后再补一次尾部，然后写 `SS_CAPTURE_DONE`。后台子孙进程继承的是文件重定向，不再握住捕获管道。本机用 bash、dash 和 BusyBox 1.36.1 ash 核对：后台任务退出后，`kill -0` 轮询能结束，随后 `wait` 仍返回原来的退出码 7。

`test_apply_log_preserves_exit_and_latest_owner_under_overlap` 继续覆盖：restart 返回后留下 `sleep 8` 子孙进程时，捕获仍在超时内结束，并保留退出码 7。该回归跑在本次 Linux 环境，不是路由器上的 BusyBox 1.17。`run_without_archive` 仍直接执行 restart，只在日志目录不可用时走这条退路。

## 5. 在线更新

### 5.1 入口与升级前提

5.4.6 的 `ss_update.sh` 只打印拒绝信息并 `exit 1`。要从 5.4.6 升到带在线更新的 5.4.7，仍需先用离线包或软件中心安装 5.4.7。在线更新是 5.4.7 安装之后、面向后续版本的能力。

5.4.7 页面保留“检查更新”和“下载离线包”。只有仓库版本和最新非草稿 Release 都高于本机、且 Release 里有已上传的 `shadowsocks-<ver>.tar.gz` 或 `shadowsocks.tar.gz` 时，才显示“在线更新”。确认后通过 `SystemCmd: ss_update.sh` 执行。`install.sh` 会把 `scripts/*` 复制到 `/koolshare/scripts/`，因此安装 5.4.7 后该命令指向新脚本。

### 5.2 下载、校验与失败关闭

`ss_update.sh` 的当前顺序是：

1. 用目录锁避免并发更新。
2. 优先 `/koolshare/bin/ss-curl`，否则系统 `curl`；`ss_basic_update_proxy=1` 且本机 23456 在听时走 SOCKS。
3. 读本机版本，再读仓库 `shadowsocks/ss/version` 和 GitHub `releases/latest`。两者不一致时，以可下载的 Release 为准。
4. 远端版本不高于本机则退出，不降级。
5. `/tmp` 剩余空间低于默认 81920 KB 则中止。`df` 解析失败时跳过这项检查。
6. 先下 `.sha256`，再下安装包。版本化校验文件失败时，才改试 `shadowsocks.tar.gz` 及其 `.sha256`。
7. 用 `sha256sum` 或 `openssl` 计算摘要；没有工具、格式无效或摘要不一致，都在解压前退出。
8. 若有 `od`，再确认 gzip 魔数 `1f8b`。
9. 解压后要求存在 `install.sh`；包内版本若能解析，必须等于目标版本。
10. 运行包内 `install.sh`。该脚本在插件启用或仍有 HOLD 残留时，先用新包的 stop 清理；失败则中止安装。安装成功且原先启用时，再 restart。

下载 URL 写死为本仓库。测试里的假 curl 若看到 `cary-sas` 会直接失败。SHA-256 与安装包来自同一 GitHub Release，能发现传输损坏或包与 sidecar 不一致，不能单独证明 Release 本身未被替换。系统 `curl` 回退没有 `-f` / `--max-time`；错误页面会被存成文件，随后因摘要不符而中止，但等待时间可能更长。

`tests/test_plugin_update.py` 10 项全部通过，覆盖：同版本跳过、`5.4.10 > 5.4.9`、成功路径先校验再 install、摘要不匹配、缺少 sidecar、下载失败、空间不足、无版本文件名回退，以及脚本避开 `command -v` / `mktemp` 等旧环境不稳命令。这些用例使用临时目录里的假 curl 和假 `install.sh`，没有访问 GitHub，也没有在路由器上执行真实 `install.sh`。

页面回归确认：发现可升级包后同时给出在线更新和离线下载；取消确认框不会提交；提交的 `SystemCmd` 为 `ss_update.sh`。

### 5.3 已发布的 5.4.7 附件

GitHub Release `5.4.7` 已发布，附件包括：

- `shadowsocks-5.4.7.tar.gz`，25,996,409 字节，SHA-256 `24eb828a7271caa2d8b54c2f61d6f75295a85347aa89e0a293f071f346b08632`
- `shadowsocks-5.4.7.tar.gz.sha256`，内容与上一行一致
- `shadowsocks-5.4.7.tar.gz.binaries.json`

本轮下载了 sidecar 文本，与 Release 记录一致。没有把该 tar 重新下载到本机再解包，也没有用它做路由器安装。PR #5 记录的构建哈希与当前 Release 一致；本轮审查以仓库源码和本地回归为主，没有重新执行 `build_package.py build`。

## 6. Source、二进制与版本

包内 26 个二进制的大小和 SHA-256 与 [tools/binary-manifest.json](../tools/binary-manifest.json) 全部一致。Xray 仍为 26.6.1，SHA-256：

```text
7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15
```

该值与本次拉到的 `Source/v2ray_bin-main/380_armv5/xray/v26.6.1/xray` 相同。Hysteria2 包内文件与清单、以及 Source `v2.14.0` 一致，SHA-256 `906ffde7eccb209d8b1dd16e78fc42b8d80f2db8d3bef9715a96c6628eeec206`。

`python3 tools/build_package.py verify` 在本次环境返回 1，原因是上游 `380_armv5/hysteria/latest.txt` 已指向 `v2.14.1`，而清单和包内文件仍是 `v2.14.0`。这是 Source 浮动 latest 与已发布清单不一致，不是 5.4.7 改过 hysteria。干净克隆若只按 README 的 5.4.7 示例去拉 `v2.14.0`，在 latest 已前移后，verify 仍会按 latest 去找 `v2.14.1`。本轮没有执行 `sync`，也没有把包内 hysteria 升到 2.14.1。

版本文件、README 徽章和构建示例均为 5.4.7。PR #4 只做了版本与说明同步，没有改运行脚本。

## 7. 本地验证记录

环境：Linux x86_64，Python 3.12.3，Node v22.24.0，BusyBox 1.36.1，`qemu-arm` 8.2.2。包内 Xray 经 `qemu-arm` 报告 `Xray 26.6.1 ... linux/arm`，包内 jq 报告 `jq-1.5rc2-245-g7b81a83-dirty`。回归按仓库说明串行执行。

### 7.1 首次全量回归

| 验证项 | 本次结果 | 证明范围 |
|---|---|---|
| `python3 -m unittest discover -s tests -v` | **Ran 392，OK (skipped=3)**，0 失败，用时 1808.766 秒 | 隔离 helper、规则模型和假系统命令；不是路由器转发 |
| 跳过项 | AnyTLS 隔离网络转发 2 项（`isolated netns forwarding test`）；真实 RPDB 1 项（`kernel dummy device type unavailable`） | AnyTLS 2 项不属于本轮 Xray+UDP 核心；RPDB 1 项属于 UDP 路径，但受当前云端 VM 内核不提供 dummy 设备限制 |
| `node tests/test_ui.cjs` | 通过 | 页面脚本静态与行为断言 |
| `node tests/test_ui_save.cjs` | 通过，保存逻辑 **82** 项 | 含在线更新按钮与 `ss_update.sh` 提交 |
| `node tests/test_ui_socks5.cjs` | 通过 | SOCKS5 页 |
| Shell | 33 个脚本 `sh -n` 与 `busybox ash -n` 通过；LF、无 BOM | 语法与换行，不是固件 ash 1.17 实测 |
| 包内二进制 vs 清单 | 26/26 大小与 SHA-256 一致 | 文件身份；ARM 加载见 §7.2 |
| `tools/build_package.py verify` | 失败：`Stale packaged binary: .../hysteria` | 上游 hysteria latest 已到 2.14.1 |
| 5.4.7 真机 | 未执行 | 无升级、无故障注入、无在线更新实机、无抓包 |

PR #3 / #4 描述中的 `skipped=3`、PR #5 当时 CHANGELOG 中的 `Ran 382，skipped=14`，都是当时环境的记录。当前 CHANGELOG 已改为与本报告一致的 392 / skipped=3。本次环境具备 `qemu-arm`，ARM jq / Xray 相关用例没有按“缺少 qemu-arm”跳过。

### 7.2 Xray + UDP 核心复测

同日在同一环境重跑 Xray + UDP 相关模块。命令为在 `tests/` 下对每个模块执行 `python3 -m unittest <module> -v`，串行。AnyTLS 转发/TLS、Hysteria2 节点、在线更新和打包工具不列入本表。

| 测试文件 | 覆盖重点 | 本次结果 |
|---|---|---|
| `test_542_hardening.py` | Xray 预检缓存、诊断、DNS 恢复、UDP 状态 | 14/14 通过 |
| `test_543_hardening.py` | 普通 Vision 跳过 UDP/443、REALITY、ARM jq 诊断 | 8/8 通过 |
| `test_544_quic_auto.py` | 双出站、QUIC 守卫、状态机、ARM Xray `-test` | 7/7 通过 |
| `test_546_audit_fixes.py` | F546-R01–R09，含 HOLD/DNS/QUIC/RPDB 读失败 | 9/9 通过 |
| `test_546_quic_commit.py` | QUIC gate 提交、回滚与漂移拒绝 | 16/16 通过 |
| `test_546_socket_drops.py` | UDP/3333 归属与 drops 样本 | 5/5 通过 |
| `test_546_status.py` | DNS 快照发布、取消、限频与页面消费 | 8/8 通过 |
| `test_546_udp_guard.py` | HOLD 释放/重建、守卫修复、静态 Vision、UDP 降级 | 18/18 通过 |
| `test_546_xray.py` | 有效出站归一化；其中 5 项用包内 ARM jq/Xray | 10/10 通过 |
| `test_core_readiness.py` | 监听归属；含 qemu-arm 启动真实 Xray 的 TCP/UDP 监听 | 16/16 通过 |
| `test_dns_core_compat.py` | Xray 内置 DNS 与回退 | 7/7 通过 |
| `test_dns_hijack_transaction.py` | DNS 劫持事务 | 7/7 通过 |
| `test_dns_status.py` | DNS 状态展示 | 4/4 通过 |
| `test_dns_warmup.py` | 启动预热与自定义 Xray JSON 主机校验 | 18/18 通过 |
| `test_exit_ip.py` | 出口快照，供详细状态对照 | 10/10 通过 |
| `test_guard_packets.py` | FORWARD/QUIC 守卫按模式的包结论 | 16/16 通过 |
| `test_lifecycle_and_snapshot.py` | apply 日志捕获、ARM jq 快照、Xray 启停链 | 16/16 通过 |
| `test_nat_failures.py` | NAT/UDP 写失败与 TCP 保留 | 7/7 通过 |
| `test_protocol_support.py` | Xray 生成；含 ARM jq 与 `xray run -test` | 12/12 通过 |
| `test_routing.py` | TCP/UDP 分流与 ACL | 31/31 通过 |
| `test_rule_cleanup.py` | NAT/mangle 清理顺序 | 3/3 通过 |
| `test_runtime_helpers.py` | 自定义出站与运行时契约 | 5/5 通过 |
| `test_startup_diagnostics.py` | 启动失败诊断与 Xray 报告 | 8/8 通过 |
| `test_udp_listener_owner.py` | UDP 监听 PID/inode 归属 | 5/5 通过 |
| `test_udp_path_integrity.py` | UDP 路径完整性 | 15 项中 14 通过、1 跳过 |
| `test_udp_probe_drift.py` | TPROXY mark/端口与外部策略漂移 | 7/7 通过 |
| `test_xray_retired.py` | 退役聚合签名；其中 5 项用包内 ARM jq | 11/11 通过 |

合计 **293 项，292 通过、1 跳过、0 失败**。唯一跳过是 `test_udp_path_integrity.UDPPolicyNamespaceTests.test_real_rpdb_pref_and_dynamic_source_conflict`，原因 `kernel dummy device type unavailable`。这是 UDP 路径用例，不是 AnyTLS；当前 VM 内核不提供 dummy 网卡，所以真实 `unshare` RPDB 没有跑成。同文件其余 14 项规则模型用例通过。

本次 `qemu-arm` 实际跑到的 Xray / ARM 验证：

| 用例 | qemu-arm 实际做了什么 | 结果 |
|---|---|---|
| `test_544_quic_auto.test_xray_manual_dual_outbound_and_real_arm_validate` | 用包内 ARM jq 生成手动 VLESS 双出站，再对生成配置做校验 | 通过 |
| `test_546_xray.PackagedArmEffectiveOutbounds` 5 项 | 用包内 ARM jq/Xray 核对空 `outbounds` 与旧 `outbound` 的有效出站契约 | 通过 |
| `test_core_readiness.test_packaged_arm_xray_owns_real_tcp_and_udp_listeners` | `qemu-arm xray run` 拉起真实进程，核对其 TCP/UDP 监听归属 | 通过 |
| `test_protocol_support.test_firmware_jq_serializes_protocol_and_uri` | 包内 ARM jq 序列化协议与 URI | 通过 |
| `test_protocol_support.test_packaged_arm_core_accepts_supported_configs_and_fragment` | 包内 Xray `run -test` 接受 VMess/VLESS/Trojan 等生成配置 | 通过 |
| `test_protocol_support.test_xray_low_memory_policy_loopback_socks_sniffing_and_vision_mux_guard` | 生成 VLESS Vision 配置后，若有 qemu-arm 再执行 `xray run -test` | 通过 |
| `test_542_hardening.test_xray_rejects_ws_reality_bad_fields_strips_ghost_vision_and_binds_dns_loopback` | 生成配置后 `qemu-arm xray run -test` | 通过 |
| `test_543_hardening.test_diagnostics_jq15_empty_security_non_xray_hiding_and_active_node_mismatch` | 用 qemu-arm 包装包内 jq 1.5 跑诊断 | 通过 |
| `test_546_audit_fixes` 中 F546-R08 的 ARM jq 分支 | 包内 jq 拒绝简式 VLESS，接受 `tag=fragment` 的合法出站 | 通过 |
| `test_lifecycle_and_snapshot` 的 `test_firmware_arm_jq_*` | 包内 ARM jq 做快照往返和 SS/SSR JSON 编码 | 通过 |
| `test_xray_retired.PackagedJqRetiredAggregateSignature` 5 项 | 包内 ARM jq 识别退役聚合配置 | 通过 |

这些 qemu 用例证明包内 ARM Xray/jq 能在本机模拟器上接受当前生成配置、建立测试监听并完成 jq 解析。它们不是 Merlin 380 内核上的 TPROXY/FORWARD 转发验收。

## 8. 仍待实机验收

1. **5.4.6 → 5.4.7 离线升级**：软件中心安装、强制刷新、节点 / 模式 / UDP / DNS 设置仍在，详细状态与运行节点一致。
2. **失败 apply 与停止**：人为制造 apply 失败后，确认 HOLD 释放、代理关闭；再测 `SS_PRESERVE_FIREWALL_ON_ERROR` 保留现场后，显式停止能拆掉 HOLD。
3. **重建窗口**：连续 LAN 流量下观察 HOLD 首位、清规则、新规则和 HOLD 解除；覆盖模式 2 与非模式 2。
4. **QUIC 守卫失败**：分别在自动开启和普通 Vision 静态策略下，注入守卫安装失败，按模式 1/2/5/6 核对应代理 UDP/443 是 TPROXY、RETURN 还是 FORWARD 拒绝，并对照日志和状态文案。F547-R01 必须在真机上按代理目标复核，不能只用默认空集合。
5. **DNS 快照**：查询期间切节点或停止，确认取消不显示成功；快照在、镜像字段缺失时，页面仍以快照为准。
6. **apply 日志**：保存应用后，即使有后台探测进程，页面也能结束实时日志并给出退出码。
7. **在线更新**：仅在已安装 5.4.7 且存在更高版本 Release 后验证。覆盖直连与 SOCKS、摘要失败不安装、空间不足、安装中断后的恢复，以及成功后的版本号和节点保留。5.4.6 不能直接点在线更新升到 5.4.7。
8. **资源与长期运行**：CPU / 内存、conntrack、drops 与业务现象仍按 5.4.6 §8 观察。本轮没有新的实机负载数据。

在上述项目完成前，5.4.7 的结论限于：源码行为已按本文核对，全量回归与 Xray + UDP 复测按第 7 节通过，F547-R01 与在线更新端到端仍待确认。
