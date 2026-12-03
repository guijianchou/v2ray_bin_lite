# 10 5.4.1 最终推荐优化方向

> 整理日期：2026-12-02。当前基线：`044ef42191e06298f0afb6458aa7f14e1adcd7ed`，插件 `5.4.1`；对照本地 `Source/v2ray_bin-main` 的插件 `4.38.3`。用户主要使用 **VLESS + TCP/RAW + Reality + 普通 xtls-rprx-vision**，暂不考虑 udp443 flow 变体。本章只确定后续方向，没有实施修复。返回[总览](../architecture-5.4.1.md)。

## 1. 最终判断与优先条件

当前最值得投入的是配置、连接、状态与维护流程之间的一致性。现有证据不支持先更换 Xray、重写 TPROXY，或凭单次资源快照调 GC/缓冲区。

以下六项是最终推荐范围；“先做”同时考虑故障影响与当前使用方式，不能把每一项都解释为已经在实机触发。

| 顺序 | 推荐方向 | 影响与条件 | Source 对照结论 |
|---|---|---|---|
| 1 | 节点 DNS 与实际连接地址一致 | 域名节点优先；备用解析成功仍可能回到失败主 DNS | 原版地址契约被继承，当前新增有界回退尚未贯通 |
| 2 | 协议组合校验、统一核心预检、候选应用保护 | 编辑/切换配置时避免保存成功但无法运行，并减少失败造成的停机 | 当前生成器更可靠，但手动分支缺少旧版生成末尾的核心预检；先停后验结构来自原版 |
| 3 | DNS 与诊断状态准确 | 本次补充查询成功后最直接的改进；旧 degraded 不等于现在失败 | DNS 查询状态是当前新增观测；硬编码旧组件清单则来自原版 |
| 4 | UDP 探针错误处理与过期发布 | 防止假零、假增量、错误提示和停止后的旧状态写回 | 原版没有同等探针；应补强当前新增观测 |
| 5 | 自定义 JSON 主运行与测速一致 | 使用依赖 routing 等顶层字段的自定义节点时，提前到第一批；只用手动表单可后置 | 普通自定义分支的语义差异已存在于原版 |
| 6 | 重打包资源、核心身份与预检缓存 | 范围小或触发条件有限，可独立安排 | CSS 新依赖未加入沿用的静态名单；核心缓存是当前实现的补强项 |

若节点全部使用固定 IPv4，第一项可下调；若一直保持正确的 TCP/Reality/Vision 且不编辑传输，第二项是防错能力，不代表当前节点配置错误。DNS 状态与 UDP 观测可作为第一批较小改动，候选切换与回滚应单独设计，避免把观测修补和生命周期重构绑成一次大改。

## 2. 方向一：贯通节点 DNS、连接地址和绕行集合

**已确认的问题。** 当前 bootstrap 可在主解析失败后通过 `223.5.5.5` 成功，但 `ss_server.conf` 仍指定原主解析器；成功 IP 写入 `/tmp/ss_host.conf` 却未被 dnsmasq 加载，Xray 最终又保留节点域名。隔离环境已复现配置不一致，具体失败仍取决于核心是否经过该 DNS、缓存及主 DNS 是否持续失败，详见 [F01](08-verified-findings.md#2-f01节点-dns-回退未贯通)。用户实机快照未证明这项已触发。

| 代码位置 | 可复核行为 |
|---|---|
| 当前 [ss_dns.sh:106](../../shadowsocks/scripts/ss_dns.sh#L106) | 有界主查询、备用 DNS、系统解析回退 |
| 当前 [ssconfig.sh:533](../../shadowsocks/ss/ssconfig.sh#L533)、[手动配置:1150](../../shadowsocks/ss/ssconfig.sh#L1150) | 记录成功 IP，但专用 DNS 与最终域名没有采用同一成功结果 |
| 当前 [自定义配置:1097](../../shadowsocks/ss/ssconfig.sh#L1097)、[节点 IP 检查:123](../../shadowsocks/scripts/ss_reboot_job.sh#L123) | 自定义域名同类契约；后续检查只查询原解析器 |
| Source [ssconfig.sh:330](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L330)、[347](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L347)、[1636](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1636) | 同样指定原 resolver、只记录 hosts、VLESS 从 DBus 恢复原域名 |

**建议范围。** 明确一次启动与后续地址轮换使用的实际连接地址、有效解析器、绕行 IP 集合及刷新机制；手动和自定义节点采用一致规则。连接 IP 与 Reality `serverName` 分开处理，保留正确握手参数。

**不能直接采用的简化修法。** Source 在 hosts 链接旁已注明地址变化和对子域的影响。不能只恢复旧链接并永久固定 IP，也不能替换连接地址时误改 Reality SNI。

**验收。** 主 DNS 失败/备用成功、全部失败、固定 IPv4、域名多地址与轮换、节点 IP 定时检查；验证最终连接地址、Reality 名称和绕行集合对应一致。无需用当前成功的 Google 查询推断这个节点域名链已正常。

## 3. 方向二：协议校验与应用保护分两步完成

### 3.1 先补齐可确定的组合检查和手动核心预检

当前已复现两种正常页面可触达的反例：WS+Reality 保存后核心拒绝；从 Vision 切到 WS+TLS 或 TCP+none 后隐藏 flow 残留，配置测试可通过，但本机连接阶段被拒绝。保持正确 TCP+Reality+Vision 不触发这些例子。证据见 [F02](08-verified-findings.md#3-f02组合校验缺口可以从-ui-触发)。

建议 UI、后台生成、遗留配置读取使用同一能力规则；切换协议/传输时处理不适用字段；所有 Xray 生成路径采用实际二进制的退出码进行预检。组合校验与 `run -test` 必须同时保留，后者不能覆盖所有运行期 flow 限制。

这次 Source 对照进一步确认了预检覆盖差异：

| 路径 | Source 4.38.3 | 当前 5.4.1 |
|---|---|---|
| 手动 VLESS/VMess 生成 | manual/custom 分支汇合后执行 [xray -test:1841](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1841)，按输出匹配结果 | [手动分支:1149](../../shadowsocks/ss/ssconfig.sh#L1149) 只调用共享生成器，没有后续核心预检 |
| 自定义生成 | 同上 | [1267](../../shadowsocks/ss/ssconfig.sh#L1267) 以退出码判断 `run -test`，可复用缓存 |
| WAN 重建 | [3038](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L3038) 可跳过生成、复用旧 JSON，因此不能说原版每次启动都预检 | [3397](../../shadowsocks/ss/ssconfig.sh#L3397) 从同一快照重新生成，避免节点/UDP/DNS 模式不同步 |

应补回手动预检覆盖，并保留当前 jq 编码、快照和退出码判断；不复制旧的输出 grep 或整套旧生成器。

### 3.2 再前置候选验证，设计受控失败恢复

Source [3020](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L3020) 和当前 [3334](../../shadowsocks/ss/ssconfig.sh#L3334) 都在节点解析、配置生成前停旧服务。当前 [349](../../shadowsocks/ss/ssconfig.sh#L349) 已有快照结构与一致性检查，失败可保留旧实例；不能描述为完全没有预检。

下一步先把能够独立完成的候选生成、组合校验、核心构建检查前置，再规划切换失败后如何恢复最后可用配置、进程、DNS、规则与 DBus 运行状态。当前失败清理是有的，缺的是恢复旧代理的完整流程。DNS/联网验证可能受旧服务影响，不能承诺把所有网络检查直接搬到停机前就能解决。

**验收。** 无效组合不影响旧实例；正确组合不被误拒；候选测试不抢现有监听；切换失败明确区分“清理完成”和“旧代理已恢复”；WAN 重建继续使用一致快照。保存记录、页面终态、正在运行的配置应能够对应同一次操作。

## 4. 方向三：状态带上时间、来源和复测结果

用户后续 `nslookup www.google.com 127.0.0.1` 返回有效 A/AAAA；原 IPv4 回答解析函数对这份样本成功提取八个 IPv4。当前 [DNS 验证](../../shadowsocks/scripts/ss_dns.sh#L134) 只在 [启动收尾](../../shadowsocks/ss/ssconfig.sh#L3444) 异步执行，诊断 [357](../../shadowsocks/scripts/ss_proc_status.sh#L357) 只是读取旧结果。手工查询不会更新 ready/degraded。

**建议范围。** 展示“启动检测/本次复测”、采样时间、最后成功及可区分的失败原因；提供限时、有限频率的复测，并延续现有配置代际保护。先解决按需复测，不据此默认加高频后台任务。页面 tooltip 已提到启动失败，应补完整时间语义，而不是把现有 UI 描述为毫无提示。

Source 没有当前 `ss_runtime_dns_query_state` 链，原 china/foreign HTTPing 是另一类连通性检查；这不是应当回退到旧实现的理由。

诊断清单一并整理：

- 当前 [echo_version:139](../../shadowsocks/scripts/ss_proc_status.sh#L139) 继承 Source [142](../../Source/v2ray_bin-main/shadowsocks/scripts/ss_proc_status.sh#L142) 的固定组件行，`v2ray-plugin`/`ssrr-tunnel` 文本不能证明文件已安装或进程残留。按实际文件与运行实例输出。
- 展示当前实际配置的 protocol/network/security/flow 及核心身份，不导出 UUID、密码、密钥或整份凭据配置。
- 当前 [日志判断:495](../../shadowsocks/scripts/ss_proc_status.sh#L495) 应区分文件不存在、为空和有内容，并注明日志级别。默认 error 会过滤普通 Vision 的 Info 级 UDP443 拒绝；无需长期打开详细日志。
- 规则计数与进程数据是连续采样，注明采样时间和边界；计数不能命名为成功连接数或远端成功包数。

**验收。** 启动失败后复测成功可以更新当前状态；旧代际复测不能写到新实例；查询失败不误停整个代理；报告能区分历史值、当前结构和实际网络查询。不能把这次查询成功扩大为无缓存上游往返或首次 degraded 原因已查明。

## 5. 方向四：修 UDP 观测，不改写已经成立的接管路径

本次实机 37 包进入 UDP443 候选入口，其中 12+16=28 次命中 TPROXY；其余 9 包按大陆目标直连的解释与包数、字节数相互吻合，但不是原子逐包追踪。`probe=ok/28` 符合当前本地探针语义，没有证明远端 UDP 成功，也没有在这次快照里显示下列缺陷。

确定的隔离反例与修补范围：

| 问题 | 当前位置 | 建议与验收 |
|---|---|---|
| iptables 读取失败变成零、污染增量基线 | [udp.sh:141](../../shadowsocks/ss/cru/udp.sh#L141)、[Game:178](../../shadowsocks/ss/cru/udp.sh#L178) | 无效样本独立表示，保留最后有效基线，不产生假增量或 Game 告警；恢复采样后正确计算 |
| 前端缺数时也可能补零/解析旧文本 | [runtimePacketCount:1294](../../shadowsocks/webs/Main_Ss_Content.asp#L1294) | 前后端一起区分零、未知和旧值，不能只改后端字段 |
| 旧探针跨停止/重建晚写 | [udp.sh:35](../../shadowsocks/ss/cru/udp.sh#L35)、[write_out:42](../../shadowsocks/ss/cru/udp.sh#L42) | 定义 UDP 生命周期标识与发布协议；覆盖停止、重启、页面查询和 cron 交叠 |

影响需保持准确：停机 UI 已抑制绿色徽标，确认的是 DBus/详情污染；正常重启的新同步探针会等待并纠正旧结果，不能声称旧结果永久覆盖一次完整成功启动。父 apply 持生命周期锁并同步等待探针，不能让子探针简单再取同一把锁；还需防止检查标识后到写回之间的竞态，详见 [F04/F05](08-verified-findings.md#5-f04udp-计数采集失败造成假数据和假告警)。

Source 没有 `ss/cru/udp.sh` 和当前运行状态链；其旧 UDP 页面主要看加速器进程，诊断主要打印规则。应保留当前 owner/PID/starttime、RPDB、规则和 ACL 核查能力，在这套实现上补齐错误及并发处理。

普通 Vision 的 UDP443 拒绝是出站行为。TPROXY 接管后仍保留原目标端口，不会绕开它；也不会在核心拒绝后自动退回 FORWARD。提前 REJECT 能否改善客户端回退速度，需要单独的实机应用对照，不列入本轮必修范围。

## 6. 方向五：统一自定义 JSON 的有效配置

当前 [主运行:1224](../../shadowsocks/ss/ssconfig.sh#L1224) 抽取 outbounds 再套模板，[测速:250](../../shadowsocks/scripts/ss_webtest.sh#L250) 保留原顶层字段并替换 inbounds。隔离 HTTP 对照已经证明同一合法输入可以测速成功、主运行失败，并非只有文本差异。

Source [主运行:1827](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1827) 与 [测速:326](../../Source/v2ray_bin-main/shadowsocks/scripts/ss_webtest.sh#L326) 已有普通分支的顶层差异。旧测速是追加原 inbounds，当前改为替换，是值得保留的改进；不应回退为复用用户所有监听。

建议先明确产品契约：只支持出站片段，就在输入、主运行和测速一致限制并说明；支持部分顶层字段，就显式允许并共用编译逻辑。测速只参数化受控测试入口、临时日志和必要 tag 映射，不能静默变成另一套出站选择。先处理现有能力，不借此恢复退役聚合或导入裁剪核心不具备的 DNS/API 模块。

**验收。** 同一输入在两条路径选到同一有效出站；路由/tag 引用不悬空；不支持字段明确拒绝或提示；保持回环绑定、私有临时目录、进程归属清理和过期测速结果保护。只使用手动节点时本项后置。

## 7. 方向六：小范围维护与核心来源

1. **路由器重打包补齐资源。** 页面 [18](../../shadowsocks/webs/Main_Ss_Content.asp#L18) 引用 `ss-tables.css`，当前 [ss_pack:44](../../shadowsocks/scripts/ss_pack.sh#L44) 未复制。Source [34](../../Source/v2ray_bin-main/shadowsocks/scripts/ss_pack.sh#L34) 是旧静态名单，不能覆盖本分支新增依赖。验收首次安装包的页面资源完整性，不能依赖旧文件或缓存；本地 Python 打包器是另一条路径。
2. **预检缓存绑定核心内容身份。** 当前 [1256](../../shadowsocks/ss/ssconfig.sh#L1256) 只用配置 MD5+核心大小。改用核心内容哈希/可信构建身份，并在更新、回滚、安装明确失效。同大小替身反例已复现，但未证明真实发布核心曾碰撞，实际启动监听检查仍在。
3. **固定核心来源与能力记录。** 本次重新计算，当前包、Source 插件包、Source v26.6.1 归档的 Xray SHA-256 都是 `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`。插件差异不能归因于这三份核心不同；实机只有版本输出，未取得实机二进制哈希。若后续更新核心，记录来源、内容身份、能力与关键用例结果。Source 的说明和二进制不是完整 Go 补丁/可复现构建，详见 [05](05-source-xray-capability-review.md#2-先建立四份基线避免把-source-当成核心源码)。

## 8. 本次不建议列入第一批的事项

| 事项 | 当前决定与理由 |
|---|---|
| 更换普通 Vision flow | 保持用户当前选择；本地 UDP 接管与普通 Vision 对 UDP443 的限制可以同时成立 |
| 为 Reality 补 TLS allowInsecure/pin | Reality 认证与普通 TLS 开关不同；当前用法不因 TLS 截止策略而需要迁移证书方案 |
| 关闭 UDP 同步或重写 TPROXY | 本机规则结构与计数有实机支持；没有证据要求整体回退 |
| 调 GOGC/GOMEMLIMIT/缓冲区/超时 | 进程环境已确认 `GOGC=50`、`GOMEMLIMIT=80MiB`；RSS 约 25.24 MiB，虚拟地址空间不能当作实际内存。软限制也不是 RSS 硬上限，仍缺性能时间序列 |
| 默认关闭 CTF 或 sniffing | 模块存在不证明加速旁路；嗅探开关不证明故障。需针对具体请求取证 |
| 清理三个 dns2socks PID | 仅 pidof 不能区分重复实例与旧线程模型；不能据此清理 |
| 恢复旧原版的全部功能 | 当前裁剪核心不等于完整官方 Xray；不恢复退役聚合/加速器/订阅作为修补前提，不补当前旧内核无法可靠承接的 HY2 透明 UDP |
| 扩展 XHTTP、TLS pin、Reality 高级字段 | 属于另立范围的功能开发；按实际需求与本包能力安排，优先级低于已有链路一致性 |

## 9. 验证边界与交付状态

这次最终确认重新对照了当前与 Source 代码，核对三份核心哈希，并结合用户提供的诊断和后续查询/环境输出；没有重复运行上一轮的实验，也没有连接路由器。

此前同一源码基线已记录基础页面检查、78 项保存回归、51 项定向 Python 测试，以及配置/运行、DNS、UDP 和资源复制隔离反例，详见 [08](08-verified-findings.md#10-本轮已有测试与新增隔离实验)。这些检查不等于完整仓库测试、真实 R7000 全链路测试或远端 Reality 互通验收。

只更新 `docs/` 审计文档。程序代码、配置、二进制、版本、构建产物和 Git 暂存区未修改，未提交或推送。修补建议已经收敛，后续实施时可按本章逐项选定范围与验收条件。
