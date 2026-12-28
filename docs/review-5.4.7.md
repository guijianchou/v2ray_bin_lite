# 5.4.7 修复与验收：HOLD 释放、QUIC 守卫、DNS 快照与在线更新

审查日期：**2026-12-28**。修复前参照：标签 `5.4.6`（`c7d10f588e2adfbc7cc90a2900f13dfe6b50fe93`）。当前 `main`：`fe482d96141020469cc7d4c8737282d724b90129`。本文覆盖该基线之后进入 5.4.7 的全部改动，重点核对 [PR #3](https://github.com/guijianchou/v2ray_bin_lite/pull/3)、[PR #4](https://github.com/guijianchou/v2ray_bin_lite/pull/4)、[PR #5](https://github.com/guijianchou/v2ray_bin_lite/pull/5)。结论以当前源码、隔离回归和本机命令结果为准，不复述 PR 描述中的通过数字。

本文未操作路由器，未做真机升级、故障注入或 WAN 抓包。5.4.6 的正常链路、HOLD 设计和实机边界仍以 [5.4.6 报告](review-5.4.6.md) 为准；[5.4.5 审计](review-5.4.5.md)保留更早的反例与历史日志。本地回归通过不等于 Merlin 380 真机已经验收。

## 1. 本轮结论

5.4.7 没有更换协议，也没有升级 Xray 或其他分发二进制。本轮把 5.4.6 留下的失败 apply / HOLD 残留、守卫检查过严、DNS 镜像写失败误报，以及 apply 日志管道被后台进程拖住这几条路径补上，并恢复本项目自己的整包在线更新。

代码审查确认：失败 apply 与退役节点中止现在会在 `flush_nat` 之后释放 `SS_HOLD*`；`SS_PRESERVE_FIREWALL_ON_ERROR=1` 仍保留 HOLD。部分 HOLD 建立失败会丢弃已复制的 `ss_hold_*`。DNS 权威快照提交成功后不再因旧镜像字段写失败而返回发布失败。在线更新只从 `guijianchou/v2ray_bin_lite` 取包，SHA-256 不一致时不解压、不运行 `install.sh`。

同时确认一项需要单独看待的行为变化：普通 Vision 在 QUIC 守卫安装失败时，5.4.7 不再调用 `ss_quic_keep_tproxy`。大陆白名单模式仍可由 `SHADOWSOCKS_FWD` 拒绝应代理的 UDP/443；gfwlist / 全局 / 回国模式在隔离规则模型里会落到 FORWARD 放行。日志和状态文案仍按“FORWARD 拒绝 / 保留 UDP/443 接管”书写。该项记为 **F547-R01**，本轮只记录，不改防火墙策略。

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

本轮用同一套生产 `apply_nat_rules` 和规则模型，注入 `FAIL_RULE='-I FORWARD 1 -i br+ -p udp --dport 443 -j SHADOWSOCKS_QUIC_GUARD'`，得到：

| 模式 | 自动探测 | mangle UDP/443 | filter FORWARD UDP/443 |
|---|---|---|---|
| 2 大陆白名单 | 关 | RETURN | REJECT |
| 2 大陆白名单 | 开 | TPROXY | REJECT |
| 1 / 5 / 6 | 关 | RETURN | RETURN |
| 5 全局 | 开 | TPROXY | RETURN |

健康静态 Vision、大陆白名单下，FORWARD 为 REJECT。守卫挂钩插入失败后，`apply_quic_guard` 会 `clear_quic_guard`，跨模式 QUIC 拒绝链不在。模式 2 仍能 REJECT，是因为 `apply_forward_guard` 只在主模式为 2 时安装 `SHADOWSOCKS_FWD`。gfwlist、全局、回国没有这道兜底；`ssconfig.sh` 第 118–120 行已经写明，这些模式下境外 QUIC 在缺少守卫时会按系统转发离开。

因此：

- 5.4.7 避免把普通 Vision 的 UDP/443 送进会拒绝该流量的核心，这一点与本轮日志一致。
- “FORWARD 拒绝”只在模式 2，或 QUIC 守卫实际安装成功时成立。守卫安装失败且主模式不是 2 时，隔离模型中的 UDP/443 是 RETURN，不是 REJECT。
- `write_udp_runtime_state` 在 `guard_failed` 且 `mangle=1` 时仍追加“已停用自动回退并保留UDP/443接管，普通Vision可能等待客户端超时回退”。静态 Vision 本轮已经不再接管 UDP/443，这句状态与 mangle 结论不一致。

5.4.6 在同样失败时对静态 Vision 也调用 `ss_quic_keep_tproxy`，用 TPROXY 把 443 交给会拒绝它的核心，避免直接放回系统转发。5.4.7 改成保持跳过，模式 2 仍有 FORWARD 兜底，其他模式则回到 5.4.6 注释里写过的“不能把系统转发暴露出去”的反面。这是明确的行为变化，不是测试笔误。是否在非模式 2 的守卫失败时恢复 keep TPROXY、改为中止 apply，或只修正文案，需要产品确认。本轮不改这条策略。

上述结果来自规则解释模型，不是 Merlin 380 抓包。它证明当前脚本在该注入下会生成这些规则，不证明真机上一定已经出现明文 QUIC 外发。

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

环境：Linux x86_64，Python 3.12.3，Node v22.24.0，BusyBox 1.36.1，`qemu-arm` 8.2.2。回归按仓库说明串行执行。

| 验证项 | 本次结果 | 证明范围 |
|---|---|---|
| `python3 -m unittest discover -s tests -v` | **Ran 392，OK (skipped=3)**，0 失败，用时 1808.766 秒 | 隔离 helper、规则模型和假系统命令；不是路由器转发 |
| 跳过项 | AnyTLS 隔离网络转发 2 项（`isolated netns forwarding test`）；真实 RPDB 1 项（`kernel dummy device type unavailable`） | 这 3 项本次未跑 |
| `node tests/test_ui.cjs` | 通过 | 页面脚本静态与行为断言 |
| `node tests/test_ui_save.cjs` | 通过，保存逻辑 **82** 项 | 含在线更新按钮与 `ss_update.sh` 提交 |
| `node tests/test_ui_socks5.cjs` | 通过 | SOCKS5 页 |
| Shell | 33 个脚本 `sh -n` 与 `busybox ash -n` 通过；LF、无 BOM | 语法与换行，不是固件 ash 1.17 实测 |
| 包内二进制 vs 清单 | 26/26 大小与 SHA-256 一致 | 文件身份，不是 ARM 加载运行 |
| `tools/build_package.py verify` | 失败：`Stale packaged binary: .../hysteria` | 上游 hysteria latest 已到 2.14.1 |
| 5.4.7 真机 | 未执行 | 无升级、无故障注入、无在线更新实机、无抓包 |

PR #3 / #4 描述中的 `skipped=3`、PR #5 与当前 CHANGELOG 草稿中的 `Ran 382，skipped=14`，都是当时环境的记录。本报告只采用上表这次实测。本次环境具备 `qemu-arm`，因此 ARM jq / Xray 相关用例没有按“缺少 qemu-arm”跳过。

主要回归文件：[test_546_udp_guard.py](../tests/test_546_udp_guard.py)、[test_546_status.py](../tests/test_546_status.py)、[test_546_audit_fixes.py](../tests/test_546_audit_fixes.py)、[test_lifecycle_and_snapshot.py](../tests/test_lifecycle_and_snapshot.py)、[test_plugin_update.py](../tests/test_plugin_update.py)、[test_ui_save.cjs](../tests/test_ui_save.cjs)。

## 8. 仍待实机验收

1. **5.4.6 → 5.4.7 离线升级**：软件中心安装、强制刷新、节点 / 模式 / UDP / DNS 设置仍在，详细状态与运行节点一致。
2. **失败 apply 与停止**：人为制造 apply 失败后，确认 HOLD 释放、代理关闭；再测 `SS_PRESERVE_FIREWALL_ON_ERROR` 保留现场后，显式停止能拆掉 HOLD。
3. **重建窗口**：连续 LAN 流量下观察 HOLD 首位、清规则、新规则和 HOLD 解除；覆盖模式 2 与非模式 2。
4. **QUIC 守卫失败**：分别在自动开启和普通 Vision 静态策略下，注入守卫安装失败，核对 UDP/443 是 TPROXY、RETURN 还是 FORWARD 拒绝，并对照状态文案。F547-R01 必须在真机上按模式复核。
5. **DNS 快照**：查询期间切节点或停止，确认取消不显示成功；快照在、镜像字段缺失时，页面仍以快照为准。
6. **apply 日志**：保存应用后，即使有后台探测进程，页面也能结束实时日志并给出退出码。
7. **在线更新**：仅在已安装 5.4.7 且存在更高版本 Release 后验证。覆盖直连与 SOCKS、摘要失败不安装、空间不足、安装中断后的恢复，以及成功后的版本号和节点保留。5.4.6 不能直接点在线更新升到 5.4.7。
8. **资源与长期运行**：CPU / 内存、conntrack、drops 与业务现象仍按 5.4.6 §8 观察。本轮没有新的实机负载数据。

在上述项目完成前，5.4.7 的结论限于：源码行为已按本文核对，本地回归按第 7 节通过，F547-R01 与在线更新端到端仍待确认。
