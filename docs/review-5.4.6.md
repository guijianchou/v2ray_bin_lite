# 5.4.6 修复与验收：VLESS + Reality + Vision、UDP 与运行状态

客户端日期：**2026-12-03，America/Los_Angeles**。修复前参照提交：`dd94145f485221ddbc32be9f652a069bc37775d7`（5.4.5）。本文描述该基线之后的 5.4.6 工作区实现；最终本地回归与打包结果见 §7。

本文重点覆盖普通 `xtls-rprx-vision` 用户的 TCP/UDP 同步、QUIC 自动策略、DNS、出口与生命周期。未操作路由器，未升级或修改 Source 内核二进制。[5.4.5 审计](review-5.4.5.md)保留修复前反例与历史日志，不把过去的实机结果改写为 5.4.6 已验收。

**再次 review 结论（§9–§11 审计发现已全部修复并补充回归，见 §12）：** 原 §9 的 5 项 P2（`F546-R01`–`F546-R05`）与 §10–§11 的 4 项（`F546-R06` P1、`F546-R07`/`R08` P2、`F546-R09` P3）均已逐项核对代码并补全修复，新增 [test_546_audit_fixes.py](../tests/test_546_audit_fixes.py)（9/9 通过），离线包 `dist/shadowsocks-5.4.6.tar.gz` 已重新构建与校验；下文 §9–§11 保留修复前审计证据与复现记录，最终补全清单、验证边界与新包哈希记于 §12。真机仍未升级或执行故障注入验收。

## 1. 本轮结论与修复对应

本轮的主要变化是把“探针想切到什么策略”和“当前规则实际能保障什么”分开验证，并消除若干状态读者之间的解释分歧。正常链路沿用单 Xray、双出站和既有 TPROXY；本轮没有更换协议或升级内核。

| 编号或主题 | 修复前触发条件 | 5.4.6 实现 | 证据边界 |
|---|---|---|---|
| F545-01 / P1 | guard 丢失、查询失败或挂钩落在提前 ACCEPT 之后，仍添加/保留 UDP443 RETURN | 检查首条唯一挂钩与完整子链；按已保存策略修复；无法确认时优先撤销自身精确 RETURN、保留接管，按最终回读发布状态 | 已有故障注入回归；并非证明所有外部写规则或底层故障都无法绕过 |
| F545-02 / P2 | 普通 Vision、仅 QUIC 或 Game 无效时，静态回退关闭所有 mangle | 只排除 UDP443，保留受模式、ACL 和黑白名单约束的非 443 UDP | 规则模型可验证；仍需真机验证游戏连续性 |
| F545-03 / P2 | 空 `outbounds` 数组与有效旧 `outbound` 并存，检测和生成理解不同 | 三类检测/生成统一调用有效出站提取函数 | 输入边界和实际生成配置可验证 |
| F545-04 / P2 | 现场 DNS 查询中途切代，结果被丢弃但显示“解析正常” | 取消、失败、成功、限频和发布错误使用不同返回码/文案 | helper、实际诊断调用点和前端消费均有覆盖 |
| 规则基线异常 | 安全撤销 gate 后写基线失败，或缺校验器仍切换 | 缺验证条件拒绝常规切换；只允许修复精确 gate 差异，不吸收其他规则漂移 | 锁、读取、保存、恢复场景需结合最终集成结果 |
| 同代出口一致性 | 独立 report/meta 之间可读到旧 IP 加新原因 | 一个权威 snapshot 包含地址和证据；新读者不拼接两次写入 | 单键发布一致性成立；不等于多个 DBus key 的事务 |
| 可观测性 | DNS 无原因，QUIC 年龄混用成功时间，drops 只有累计值 | DNS 目标/原因、独立 `sample_up`、身份绑定的 drops 增量/间隔 | 能定位观测范围，不能直接证明远端业务丢包根因 |
| 重建窗口 | 停核心、清规则、重建之间缺少旧策略保护 | HOLD 克隆旧 LAN 选择规则与集合，建立新规则后解除 | 受控本地模型覆盖；冷启动、CTF、已有连接和多故障仍需实机验收 |

相关入口：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[guard/HOLD helper](../shadowsocks/scripts/ss_quic_guard.sh)、[QUIC worker](../shadowsocks/scripts/ss_quic_probe.sh)、[Xray 生成器](../shadowsocks/scripts/ss_xray_config.sh)。

## 2. 实际数据链路与协议边界

### 2.1 配置到运行

1. 页面保存节点、普通 Vision flow、UDP 同步档位及独立 QUIC 自动开关；保存成功不等于节点已实际运行。
2. 后台读取快照、核验协议组合。自动探测只接受 VLESS、TCP 非 HTTP header、TLS/Reality、普通 Vision 或客户端 `-udp443`，且档位为仅 QUIC / QUIC+Game。
3. 自定义 JSON 只提取有效 outbounds，由插件重建入站与必要路由。自动模式要求实际索引 0 是符合资格的单服务器、单用户 VLESS，不能占用保留 tag `agentout-udp`。
4. 候选配置先预检。重建已有运行实例时先建立 HOLD，再停止旧核心、重置代次和重建 DNS/规则；新配置需通过生成与核心检查、监听归属检查。
5. 一个 Xray 运行原 TCP 出站和派生 UDP 出站。UDP 副本使用客户端 `xtls-rprx-vision-udp443`、移除副本 Mux、保留原服务器、Reality 参数及辅助出站依赖；TCP 主出站保留原配置。
6. 建立透明规则、策略路由与 guard，完成后发布新的运行身份，启动后台探测，并由周期任务继续采样。每次策略提交都重新确认代次和所有权。

探针端口在 23461–23470 范围挑选两个可用端口；端口耗尽时停自动并恢复普通 Vision 的静态策略。既有 `ss_xray_config.sh` 和 `ssconfig.sh` 的候选预检不替代实际监听与防火墙检查。

### 2.2 TCP 业务

```text
LAN TCP
  → nat/PREROUTING：SSH 跳过、名单、ACL、模式
  → REDIRECT :3333
  → Xray in-redir
  → 原默认出站：VLESS + xtls-rprx-vision + Reality（外层 TCP）
  → 服务器 → 目标 TCP
```

QUIC 自动策略正常切换不重写此原出站。自定义 TCP 主出站若本来启用了 Mux，仍由其配置决定；本轮只保证派生 UDP 副本去掉 Mux，不能把这一点写成“所有 Mux 都被关闭”。

### 2.3 LAN UDP 业务

```text
LAN UDP
  → mangle/PREROUTING 的 br+ 接入口
  → UDP53 例外、UDP443 gate、白名单、ACL、模式/黑名单/Game 范围
  → TPROXY :3333，mark 0x07
  → ip rule / table 310 的 local 路由
  → INPUT → Xray in-tproxy
  → agentout-udp（自动模式）
  → XUDP 经 VLESS + Vision + Reality 的 TCP 连接
  → 服务器发 UDP → 目标；响应按会话返回
```

**TProxy 接管与出站许可是两层条件。** UDP443 到达 `in-tproxy`，并不代表普通 Vision 出站会接受它。自动模式用派生 `-udp443` 出站放开客户端这一限制；服务器继续普通 Vision。关闭自动时仍走静态策略，见 §4。

TPROXY 已选中的包走本机 INPUT；filter/FORWARD guard 用于拒绝未被接管但策略要求代理的 UDP443。mangle 中的 RETURN 只结束当前链处理，本身既不拒绝流量，也不把 QUIC 改为 TCP。应用收到拒绝或超时后是否重试 TCP，由应用决定；使用 UDP443 的游戏不保证支持 TCP 回退。

### 2.4 主动 HTTP/3 探针

```text
ss-curl --http3-only
  → --connect-to 127.0.0.1:回环 UDP 桥端口
  → Xray 探针入站 → agentout-udp
  → VLESS/Reality 外层 TCP → 服务器 UDP → Cloudflare / Google
```

`--connect-to` 改连接目的地，HTTPS 原主机名仍参与证书校验。这条路径绕过 LAN 的 ACL、PREROUTING 和 TPROXY，证明的是指定目标经 UDP 出站可用；不能凭它单独宣布 LAN 透明接管已验收。curl 的 `-4` 约束本地连接，也不能单独证明代理服务器远端选用了 IPv4。

VLESS/Reality 外层依然 TCP，丢包时仍有外层 TCP 重传和队头阻塞特征。不能把 H3 成功解释为“游戏 UDP 已获得原生 UDP 隧道性能”，也不以此承诺比 TCP 更快。

## 3. guard、gate、基线与重建提交

### 3.1 guard 验证和修复

`ss_quic_guard_capture/check/ensure` 不再仅搜索 jump 字符串：

- `FORWARD` 的第一条规则必须是作用于 `br+`、UDP443 的预期挂钩，且指向该根链的挂钩唯一。
- 根链与 GFW/CHN/GAM/GLO/HOM 子链必须与启动构造成功后保存的策略完全一致。
- 查询失败、空结果、快照缺失或子链不符都不能判为成功。
- 修复时先构造完整的 `SS_QR_*` 替代链并挂接，再重建规范链；规范链验证成功后清理替代链。

旧 libiptc 会按链名字典序展示自定义链，改名可改变根链与子链的相对展示位置。替代链比对只规范化链间展示顺序，保留每条链内的规则顺序，兼容 iptables 自动补充 `-m udp` 的挂钩表示；不能通过对全部规则直接排序来忽略顺序错误。

规范链连续重建失败时会跨 worker PID 复用已验证完整的替代链，把其挂钩置首后再精确清理其他插件替代分支；保留链及五条子链按确切名称识别。未挂接半成品清理失败则停止创建新分支，避免低内存旧平台周期重试时不断累积链/挂钩。该路径也只依赖已验证规则，不能复用未知或不完整策略。

启动 guard 失败时，后台停自动，尝试移除 UDP443 RETURN 并保留 UDP443 TPROXY/策略路由；若关键操作仍失败则进入错误处理，不再用“清空 UDP 规则”冒充完成保护。对于普通 Vision 的静态出站，继续接管可能在核心处被拒绝，表现为等待超时；这是避免已知系统转发开放路径的措施，不是经验证的快速 TCP 回退。

### 3.2 QUIC worker 提交顺序

`commit_result` 的关键约束如下：

1. worker 必须取得排他锁；提交再按生命周期锁、状态锁的顺序加锁，并检查 owner、generation、revision。
2. 单独读取 iptables 命令退出码，再执行 AWK，避免管道末端成功掩盖规则查询失败。校验器、基线、读取结果或实际 gate 不可确认时，禁止正常切换。
3. 尝试确认/恢复 guard。guard 不可确认时，目标改为移除插件自身精确 UDP443 RETURN；即使基线缺失也允许这个有限的安全撤销，不因此重建或接受整张未知规则表。
4. 正常切换后回读规则，要求前后除该精确 gate 外完全一致，再写新基线。保存或回读失败时回滚正常切换；安全撤销不恢复已经判为不安全的 RETURN。
5. 若上次安全撤销成功但基线写失败，下次只有在 guard 已恢复、实际规则与旧基线仅差精确 gate、其余规则完全相同时才能补齐基线并继续。其他漂移仍拒绝提交。
6. 最终 policy 依据实际 gate 回读：有 gate 且 guard 有效才是 `prefer_tcp`；没有 gate 表示 `quic_allowed`；有 gate 但 guard 不可确认或 gate 查询失败则是 `unavailable`。`probe_error + quic_allowed` 表示实际仍接管，不能只看 policy 推导远端成功。

这减少已复现的误切换和锁死，但不会阻止不遵守本插件锁的其他 iptables 写者。policy/state/meta 仍是多个 DBus key；本轮出口 snapshot 的单键一致性不能扩展成“全部运行状态事务化”。

### 3.3 HOLD 的作用与限制

`ss_firewall_hold_begin` 在停止旧核心前读取旧 NAT、mangle、相关 filter 链，复制 `white_list/black_list/gfwlist/chnroute` 到独立集合，并把旧 REDIRECT/TPROXY 选择转为临时 filter 拒绝。名单副本使正常重建期间清空、重填活动集合不改变旧直连/白名单例外。

新规则安装成功后由 `ss_firewall_hold_end` 解除保护。再次应用时若已有 HOLD，会先验证其规则并把挂钩提升到首位；仅剩 UDP/guard 的失败实例也参与识别，不能只凭旧 NAT 已不存在就当成冷启动。

HOLD 创建失败发生在停旧核心之前，apply 中止并保留旧实例。apply 中途失败进入保留当前核心/规则的错误分支；明确停止则尝试解除。新增 HOLD/QR 清理检查可将失败传给停止入口并保留恢复文件，但不能概括为全部防火墙清理失败都会返回非零：旧 NAT 清理仍存在漏报，见 F546-R02。HOLD 解除部分完成后也可能留下与恢复文件不符的残留，普通重新应用会被拒绝，见 F546-R01。安装发现已有脚本且启用或有非空 HOLD 标记时，先用新包停止脚本清理；停止返回失败才禁止覆盖。卸载同样依赖该返回码，因此也受旧清理错误未传播的影响。

它保护的是旧策略已选择的 LAN 转发范围。以下仍须单独验收：

- 无旧规则的冷启动、新旧 ACL/模式变化与真正生效时间；
- CTF/硬件加速、已有 conntrack 映射，以及走 INPUT/OUTPUT 的流量；
- filter/ipset 读写失败、外部程序改规则、保护链自身被删除；
- 失败后重试、主动停止和卸载的保护释放及直连例外；
- 批量规则操作之间的实际时间窗口。

因此不能称作整个防火墙原子替换或全局 fail-closed；本地模型的最终包路径判断也不等于真机逐阶段 WAN 抓包。

## 4. 静态 Vision 与自定义 JSON

### 4.1 普通 Vision 静态范围

| 配置 | UDP443 | 黑名单非 443 UDP | Game 非 443 |
|---|---|---|---|
| 普通 Vision，自动关闭，仅 QUIC | 静态排除；正常 guard 促应用回退 | 保留，仍受模式/ACL/白名单影响 | 未额外指定 |
| 普通 Vision，自动关闭，QUIC+Game，Game 无效 | 同上 | 保留 | 无有效新增端口 |
| 普通 Vision，自动关闭，QUIC+Game，Game 有效 | 同上 | 保留 | 合法范围按策略接管 |
| 普通 Vision，自动开启且资格满足 | 探测与 guard/gate 控制，实际 UDP 出站为客户端 `-udp443` | 按既有规则接管 | 按既有规则接管 |
| 客户端 `-udp443`，自动关闭 | 固定 UDP 策略 | 按既有规则接管 | 按既有规则接管 |

全量 UDP 不进入主动 QUIC 状态机；普通 Vision 的 UDP443 限制仍须按静态处理理解。“同步 UDP 与 TCP”表示采用关联分流规则，不代表 TCP 与 UDP 有完全相同的内核路径或健康证据。

### 4.2 有效出站唯一契约

`ss_xray_extract_outbounds` 规则为：非空 `outbounds` 数组优先；否则若旧 `outbound` 是对象则组成单元素数组；其他结构拒绝。普通 Vision 检测、自动资格与运行/测速生成都复用此结果。

这修复 `{"outbounds":[],"outbound":{...}}` 的边界，但不扩大任意 JSON 支持。用户顶层 routing、dns、policy 等仍不直接运行；第 0 个出站仍是实际默认出站。首个 freedom/fragment 不符合自动资格时会退出自动，不越过它搜寻后面的 VLESS 节点。

## 5. DNS、出口快照与 drops

### 5.1 DNS 路径和触发源

默认代理 DNS 路径为：

```text
LAN UDP/53 → dnsmasq
  → 规则决定直连 DNS，或 127.0.0.1:7913 dns2socks
  → 本机 SOCKS :23456 → 原 TCP 出站
  → 代理服务器 → 所选上游 DNS
```

节点域名解析、启动白名单预热、dnsmasq 分流与运行健康查询是不同步骤。默认只劫持 LAN UDP/53，不拦 TCP/53、DoH、DoT。`nslookup` 得到结果只证明此次解析有响应，结合具体规则和出口才可定位其上游路径。

运行查询依次使用 `github.com`、`www.wikipedia.org`；现场复测每次预算 5 秒，中间 1 秒，首次成功即结束。约 11 秒是两次查询与等待的预算，另外还有锁、进程启动等开销，不是详细状态页的硬上限。启动后台检查还包含本机 53 就绪等待和自身重试间隔。

触发源包括启动后台检查、详细状态现场复测，以及 UDP 周期任务在 DNS 已降级时的受控重试。正常 ready 状态下不会每五分钟固定重新查 DNS；常规周期还执行本地 UDP、出口与 H3 检测。

### 5.2 返回码和原因

| 现场复测返回码 | 含义 | 能否显示本次解析正常 |
|---|---|---|
| 0 | 查询成功且状态成功发布 | 可以 |
| 1 | 查询失败，degraded 成功发布 | 不可以 |
| 2 | 未启用、重建、缺运行身份或查询中途切代，样本取消 | 不可以 |
| 3 | 最小复测间隔尚未到达 | 不可以 |
| 4 | 锁/状态发布错误 | 不可以，只能显示未确认 |

后台 startup 取消仍返回 0 以维持“附加检查不阻止主启动”的契约，不能把该语义混用到交互复测。发布者持生命周期锁，写原因、来源、时间后才写最终状态；元数据写失败会向调用方返回 4，但独立 DBus 字段未回滚，页面仍可能把旧 `ready` 与新时间拼成最新成功。上述表格描述返回码契约，不能当作所有读者已实现这一契约的证明，详见 F546-R03。

原因记录目标与 `timeout/no_ipv4/query_failed`，并包含本地临时文件失败、非法域名等异常。超时由实际 deadline 标记判断；不再仅凭查询无结果认定超时，也不把 BusyBox PTR 猜测写成已经证实的唯一根因。详细原始查询输出没有写入长期状态。

### 5.3 出口权威快照

新字段结构：

```text
ss_runtime_exit_snapshot=
  v=1 cn_ip=... fg_ip=... gen=... time=... tool=... cn=... fg=... fg_fail=...
```

地址、运行代次、工具、原因和连续失败次数来自同一个 DBus 值。worker 的前次缓存与失败计数只读该快照，前端和诊断也优先读取它。兼容旧版本只在快照不存在时读取旧 report，且不拼接独立 meta；已有但格式无效的快照不借旧 report 掩盖异常。

同代外国出口短暂失败仍最多保留两次已有地址；第三次或 SOCKS 所有权错误、明确 IP/地区矛盾等硬失败清理。跨代不继承。旧 meta 写失败时保留既有 R5 清缓存约定；新快照写失败时清旧权威字段并清旧外国 IP，避免失败次数无法记账却无限显示旧成功。

这依赖单次 DBus set 的可见性。若 DBus 写入和删除同时全面失效，只能报告失败，无法保证任何状态清理一定成功；没有宣称处理了存储系统完全不可写时的一致性。实现见 [ss_exit_ip.sh](../shadowsocks/scripts/ss_exit_ip.sh)、[详细状态](../shadowsocks/scripts/ss_proc_status.sh)与[页面消费](../shadowsocks/webs/Main_Ss_Content.asp)。

### 5.4 socket drops 与 QUIC 年龄

UDP 样本包含 PID、starttime、socket inode、累计 drops、单调时刻、增量和间隔。只有同一进程身份、同一 socket 且时间/计数没有倒退时才计算增量；重启、替换、无效样本均表示未知或重新建立基线，不写虚假的零丢弃。详细状态再次核对当前 owner 并显示采样年龄。

Linux `/proc/net/udp` 对应记录的 drops 是该 socket 生命周期内累计接收丢弃记账。即使确认增加，也不能单凭这个数认定服务器、运营商、QUIC 或 Go GC 的根因；它不是端到端业务丢包率。新增代码没有改变 sysctl、UDP 缓冲或 GOGC/GOMEMLIMIT。

QUIC meta 的 `sample_up` 表示本轮结果发布时间，`ok_up` 只表示最近成功样本。两者分开后可看到“新失败样本 + 旧成功时间”。TTL 仍在 worker 运行时检查，没有独立秒级看门狗；探测任务被延迟时不能保证过期瞬间就切换策略。

相关实现：[socket 归属与 drops](../shadowsocks/scripts/ss_socket.sh)、[UDP 采样](../shadowsocks/ss/cru/udp.sh)、[诊断显示](../shadowsocks/scripts/ss_proc_status.sh)。新字段的安装、卸载、启停清理也纳入验证。

## 6. Source 对照与梅林 380 边界

对照的是本地 `Source/v2ray_bin-main`，其插件版本文件为 **4.38.3**；这不等于已在线拉取远端最新仓库。原项目的 `ssconfig.sh` 已具备 `start_dns`、dns2socks、Xray、黑名单/非国内地址的 UDP TPROXY。关键对照位置为 `start_dns` 约 516 行、dns2socks 约 575 行、`start_xray` 约 2204 行、黑名单 UDP 规则约 2689 行。

| 主题 | 本地 Source | 当前维护分支 |
|---|---|---|
| 黑名单 UDP | 全端口黑名单 TPROXY | 增加同步档位、ACL/模式和普通 Vision 443 处理；5.4.6 恢复保留非 443 部分 |
| Xray 配置 | 原有核心生成与启动 | 统一预检/生成、双出站、实际默认出站资格与代次归属 |
| DNS | dnsmasq + dns2socks 路径 | 增加可取消健康查询、原因、实际状态与一致性消费 |
| UDP/QUIC 控制 | 原有透明规则 | 主动 H3、guard/gate/基线、HOLD 与状态观察 |
| 核心二进制 | 定制 Xray 26.6.1 | 本轮原样沿用，没有重新编译或替换 |

已比对 `shadowsocks/bin/xray` 和 `Source/v2ray_bin-main/shadowsocks/bin/xray`，SHA-256 均为：

```text
7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15
```

Source 定制内核对 TLS `allowInsecure` 的兼容属于沿用能力。Reality 的公钥/shortId/serverName 身份关系、TLS 自签证书固定校验，以及 ss-curl 的 HTTPS CA 校验分别在不同层处理；不能用“内核仍允许不安全”来解释或关闭其他层验证。本轮没有新增绕过证书验证的配置。

目标仍是 **ARMv7 / Linux 2.6.36.4 / 旧 BusyBox ash / 包内 jq 1.5 系列**。此前 BusyBox 1.17 是保守兼容基线，现有用户状态附件没有其精确版本输出；不能把它写成已读取该机的版本。公开 Merlin 380.70 源树中的 BusyBox 为 1.25.1，不能据此反推 R7000 定制固件完全相同。脚本与内核能力按旧平台核对，不假设 nftables、eBPF 或现代 TUN 行为。Hysteria2 透明 UDP 仍因旧内核接管限制维持禁用，不能照搬现代 Linux 的 established UDP socket/TProxy 方案。Xray 的 UDP 用户态会话分发路径继续保留。

本版仍无完整 IPv6 透明代理；`network: raw` 等别名扩展、更多传输组合、端到端游戏性能应另行验证，不能因核心接受某个 JSON 字段就直接扩大插件自动资格。

## 7. 验证记录

离线包已生成并逐文件核对：`dist/shadowsocks-5.4.6.tar.gz`，**25,984,609 字节、107 个归档条目**。顶层为 `shadowsocks/`，版本文件为 `5.4.6`，新增 `ss_quic_guard.sh` 已包含且权限为 `0755`；同目录附 `.sha256` 与 `.binaries.json`。

```text
SHA256 8527e65ddf5d47620b2676b2a2b8fe0f7f663d7dad8fb6ff3eaf607cb8d1d82e
```

**最终回归：366 项，364 通过、2 跳过、0 失败。** 从同一 `unittest discover` 清单分为 NAT 故障 7 项、防火墙 74 项、其余 285 项执行；合并测试 ID 后确认没有重复或遗漏，三组代码/测试哈希相同，运行前后及最终复核均未变化。两项跳过分别为 AnyTLS ARM SOCKS 与同源原生 redirect 的隔离网络转发测试，原因均为 `isolated netns forwarding test`。

| 验证项 | 当前记录 | 证明范围 |
|---|---|---|
| DNS/出口/状态 | 新增状态回归 8/8，通过；既有 DNS/出口回归也纳入最终全套并通过 | helper、发布/取消、缓存与 UI/诊断读者 |
| 新增 drops | 5/5 通过 | 身份、计数重置、时间、诊断显示；不证明真实业务丢包率 |
| guard/HOLD | 最终 12/12 通过 | 规则顺序/完整性、旧 libiptc 展示、静态黑名单、冻结名单与 ACL、partial repair、实际 apply/stop、安装/卸载门禁及修复链有界重试 |
| QUIC 提交、Xray 归一化 | 分别 16/16、10/10 通过 | 组合故障、精确 gate 撤销/恢复、native 与包内 ARM jq/Xray 配置验证 |
| Python 全套 | 7 + 74 + 285 = 366 项；364 通过、2 跳过 | 三组分别耗时 485.944、1133.993、462.901 秒；并行执行，不相加作为墙钟耗时 |
| UI 三组 | 全部通过，保存逻辑 81 项 | 页面脚本、保存、状态和 SOCKS5 行为；不是路由器浏览器端到端验收 |
| Shell 与分发 | 33 个脚本语法、LF/无 BOM；26 个二进制来源；107 个归档条目逐文件校验通过 | 本地构建、哈希与权限，不等同固件加载运行 |
| 5.4.6 路由器验收 | 未执行 | 没有升级路由器、故障注入或 WAN 抓包 |

主要新增回归：[状态与 DNS](../tests/test_546_status.py)、[socket drops](../tests/test_546_socket_drops.py)、[QUIC 提交](../tests/test_546_quic_commit.py)、[guard/HOLD](../tests/test_546_udp_guard.py)、[Xray 归一化](../tests/test_546_xray.py)。

部分 Python 测试需要调用 Node；WSL 未安装 Node 时可通过 `NODE_BIN` 指向可执行的 Windows Node。缺运行依赖导致的失败必须补齐环境后重跑，不能写作首次即通过。正常测试不发出真实路由器命令。

早期整合运行曾暴露旧 fixture 未加载新 helper、旧静态 Vision 预期、iptables 输出格式断言和单例超时。完成适配后才执行上述最终全套；并未把早期失败运行算作通过。防火墙模型已模拟旧 libiptc 的链字典序、协议模块规范化、链引用和实际规则变更；NAT 写失败检查最终无残留规则，保留各核心就绪/提前退出断言。独立复核还比较了 448 个混合 ACL/名单/端口包路径，且确认重复修复失败后链数量有界、故障解除后可清理。

5.4.5 的 R7000 日志可支持该版本普通 VLESS + Reality + Vision 正常链路约 13 小时后仍可用；它不覆盖 5.4.6 的 guard 故障、HOLD 重建、快照故障发布与新 drops 采样。

## 8. 真机验收顺序与后续优化

1. **常用配置基线**：普通 Vision + Reality，分别测试自动关闭、自动开启的仅 QUIC/QUIC+Game。核对实际生成配置、原 TCP flow、派生 UDP flow、实际 owner、TPROXY 命中、H3 与 LAN 业务；验证黑名单非 443 仍可代理。
2. **远端 UDP 故障与恢复**：受控阻断远端 UDP，观察首次失败、确认、回退、恢复阈值和样本年龄，同时保留 TCP 对照；游戏 UDP443 与非 443 分别测试，不以浏览器成功替代游戏。
3. **guard/gate 异常**：在可回退环境验证 guard 删除/改序、规则读取失败、gate 写失败、基线保存失败后恢复。以最终规则和流量方向判定结果，不能仅看 `AUTO=0` 或状态文案。
4. **切节点与重建**：连续 LAN 流量下观察旧规则冻结、清规则、核心启动、新规则、HOLD 解除；同时核对白名单、直连 ACL、UDP53、SSH 例外和 WAN 抓包。再测失败后重试、明确停止与卸载。
5. **DNS/出口一致性**：查询期间切节点或停止，确认旧样本取消；检查快照缺失迁移、错误快照、发布失败后的展示，确保没有跨代旧 IP 或取消成功误报。
6. **资源与丢弃观察**：在同 owner/inode 下采样 drops 增量、间隔、业务现象、CPU/RSS/Go 限制、conntrack 和错误日志。只有出现可重复关联后才讨论缓冲、GC 或探测频率调整。

下一步应先补齐 §9 已复现的恢复和状态缺口，再结合实机验证重建窗口与资源关联。扩大网络别名/传输组合前先补资格与生成测试；统一更多运行状态可继续降低读者分歧，但不应把已有单键快照推广描述成整个 DBus 的原子事务。旧内核平台不宜仅为功能数量启用尚未验证的透明 UDP 核心。

## 9. 再次 review：已确认的剩余问题

本节基于同一 5.4.6 工作区与已构建离线包，使用生产函数/入口、隔离 DBus 和防火墙替身验证异常分支。所有故障均为本地注入；没有证据表明用户的路由器已经触发这些异常，也没有对路由器执行任何操作。本轮仅更新本报告，未修改程序、测试、Source 或分发包。

| 编号 | 等级 | 触发条件 | 已验证影响 | 来源归属 |
|---|---|---|---|---|
| F546-R01 | P2 | HOLD 解除中途失败，随后故障消失 | 普通重新应用仍中止；新核心/规则与运行身份可能未完成同步 | 5.4.6 新 HOLD 路径 |
| F546-R02 | P2 | 旧 NAT 入口删除失败 | stop 仍返回成功并留下规则；安装/卸载门禁无法捕获 | Source 旧清理逻辑沿用 |
| F546-R03 | P2 | DNS 查询失败且 reason/state 写入之一失败 | 页面把旧成功与新复测时间拼接；周期降级复测不触发 | 维护分支多字段状态发布 |
| F546-R04 | P2 | QUIC gate 插入成功，基线保存与回滚删除同时失败 | 故障解除后正常探测仍不能恢复 QUIC 放行 | 维护分支 QUIC 状态机 |
| F546-R05 | P2，较低优先级 | QUIC owner 文件发布失败 | 页面停在 pending，后续 worker 无 owner 而退出 | 5.4.5 已有，5.4.6 沿用 |

### 9.1 F546-R01：HOLD 部分解除后缺少可重试恢复

代码锚点：[ss_quic_guard.sh](../shadowsocks/scripts/ss_quic_guard.sh) 第 56–62、200–207 行；[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 3987–4011 行。

`ss_guard_clear_namespace` 先移除所有入口挂钩，再依次清空和删除链。任意一步失败就返回，既有 HOLD 标记仍保存完整旧快照。下一次 `ss_firewall_hold_begin` 发现标记后，要求当前链与保存快照完全相等；它不能识别“本插件上次解除到一半”这一中间状态。

复现使用实际 `apply_ss`、生产 `close_in_five`，并调用真实规则生成与检查函数；核心启动和系统边界使用隔离替身：

1. 旧实例建立 HOLD；新核心启动、新规则就绪。
2. 对 `iptables -t filter -F SS_HOLD_Q` 注入失败。此时入口已拆、HOLD 根链已清空，解除返回失败。
3. 第一次 apply 返回 1，保留新核心和新规则；执行尚未到达新 revision、active node 及出口/QUIC generation 发布。
4. 撤销故障后再次调用实际 `apply_ss`，仍在 HOLD begin 的快照比较处返回 1，尚未执行下一轮停止/启动。
5. 单独验证故障撤销后的 `disable_ss`：返回 0、移除标记，随后规则重建成功。

因此这是**普通重试不可恢复、需显式停止清理的缺口**，不能写成永久不可恢复，也不能把“进入保留分支”理解为旧 HOLD 必然仍完整挂接。复现只证明这一中间状态和提交顺序，不证明真机断网或流量泄漏。

建议为 HOLD 增加受所有权约束的阶段记录和幂等清理/恢复；既要区分未完成解除与外部规则漂移，也要保证运行身份在失败分支中能真实描述当前新核心。不能简单删掉快照比较，也不能把半份当前规则直接作为完整保护依据。对应回归应覆盖每个解除阶段失败、故障撤销后的实际 apply 重试及明确 stop。

### 9.2 F546-R02：旧 NAT 删除失败仍被报告为停止成功

代码锚点：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 2314–2327、2394 行；Source 对照：[原 ssconfig.sh](../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh) 第 2404–2426 行。

`flush_nat` 没有收集旧 NAT 入口删除和链清理的失败状态，最终仍可 `return 0`。5.4.6 新增的 stop/安装/卸载错误门禁依赖返回码，覆盖不到这些未传播的错误。

已执行生产 `ACTION=stop` 分发并只注入 NAT PREROUTING 删除失败：日志打印“成功关闭”，退出码为 0；最终仍有 `-p tcp -j SHADOWSOCKS` 入口和空的 SHADOWSOCKS 链。这一反例证明清理及成功提示不一致，**不证明该空链会继续代理或中断业务**。

撤销故障后再调用健康 `flush_nat`，返回 0，入口和根链均消失。因此不把直接 `apply_nat_rules` 遇到残留根链的失败扩大为完整 apply 无法恢复；实际 apply 会先执行清理。Source 原程序也忽略相同删除错误，本项是旧逻辑仍未纳入新停止失败契约，并非 5.4.6 新引入。

建议对已确认存在的插件入口/链收集操作失败，并回读最终残留；“本来不存在”与“存在但删不掉”要分开。失败应传递给 stop、安装和卸载，同时保留恢复材料。实现仍使用旧 iptables/ipset 可用命令，不依赖 nftables 或新版本检查选项。

### 9.3 F546-R03：DNS 部分发布把旧成功显示为最新成功

代码锚点：[ss_dns.sh](../shadowsocks/scripts/ss_dns.sh) 第 248–251 行；[页面](../shadowsocks/webs/Main_Ss_Content.asp) 第 1519–1522 行；[UDP 周期任务](../shadowsocks/ss/cru/udp.sh) 第 108–115 行。

生产发布函数先逐项写 source、reason、time，最后才写 state。写入失败虽正确返回 `4 / publish_failed`，但已成功更新的字段和旧 state 没有形成统一快照。页面轮询不读取这个函数的返回码，仍独立读取各 DBus 字段。

初始状态为 `ready`，然后两个查询目标都返回 `no_ipv4`。分别注入 reason 或 state 写失败，使用生产查询/发布函数和生产页面渲染函数，在 dash/bash 下共 4 组复现：

| 失败字段 | 发布后的状态 | 页面实际结果 |
|---|---|---|
| state | 旧 ready + 新时间 + 新 no_ipv4 原因 | “实际 DNS 解析正常（复测 12:34:56）”，下方却列两个 no_ipv4 |
| reason | 旧 ready + 新时间 + 旧 ipv4_ok 原因 | 显示新时间的成功和旧成功原因，隐藏本次失败 |

周期任务只对 `degraded` 执行受控 DNS 重试，残留 `ready` 也使这条恢复路径不触发；手动复测或后续启动仍可能重新发布。问题属于健康信息一致性，不改变 dnsmasq/dns2socks 的实际转发配置。Source 没有这套维护分支的 DNS 状态发布协议。

建议参照出口状态采用包含 state/reason/source/time/代次的单键权威快照，或在发布失败时明确使本次状态失效并安排有限重试。回归必须断言实际页面消费和周期任务条件，不能只断言 helper 返回 4；也不能声称能保证 DBus 全面不可写时仍完成清理。

### 9.4 F546-R04：QUIC 基线保存与回滚双失败后缺少反向恢复

代码锚点：[ss_quic_probe.sh](../shadowsocks/scripts/ss_quic_probe.sh) 第 259–267、319–322 行。

本版恢复分支处理的是“保存基线有 gate、实际没有 gate”，用于继续完成此前的安全撤销。但在另一个方向，同样可能由插件自己的未完成事务造成精确 gate 差异：

1. 起点是 `quic_allowed`，实际和基线均无 UDP443 RETURN。
2. 探测失败要回退 TCP，插入 gate 成功。
3. 保存新规则基线的 `mv` 失败；随后回滚删除 gate 也失败。
4. 实际有 gate、旧基线无 gate。撤销全部故障后，连续两次提交成功探测结果，仍被 `rule_drift_abort` 拒绝。

生产提交函数和生产规则归一化 AWK 已复现：状态保持 `probe_error / prefer_tcp`。guard 仍有效，TCP 路径未被该复现破坏；这是自动恢复可用性问题，触发条件是两项操作失败，不能写成常规探测失败必然卡住。所谓成功探测在此是注入的 H3 成功结果，不是实际联网 HTTP/3 请求。

建议持久记录插件自身未完成的 gate 事务，在 owner/代次、guard 和其余规则均核对后完成有限恢复。不应只放宽比较、无条件接纳任意方向的 gate 差异，否则外部规则变化会被误当作插件合法提交。Source 原项目没有主动 H3/双出站控制器，本项无法通过直接照搬其旧规则代码解决。

### 9.5 F546-R05：owner 发布失败却继续报告等待探测

代码锚点：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 2013–2019、4011–4016 行；[ss_quic_probe.sh](../shadowsocks/scripts/ss_quic_probe.sh) 第 46–48 行。

启动先调用 `ss_publish_quic_owner`，但没有检查其返回值，随后发布 `pending / prefer_tcp`。worker 在 owner 不存在时直接正常退出；它无法自行重建可信 owner。

对生产 owner 发布函数的 `mv` 注入一次失败，得到 `owner_publish_rc=1`、owner 不存在；撤销故障后运行实际 worker，退出码仍为 0、owner 仍不存在。因此仅等下一次 cron 无法恢复，需重新完成启动发布。此处不是持续 DNS/H3 请求缓慢，而是探测根本没有进入采样阶段；未证明主 TCP 业务失败。

5.4.5 基线已有相同的忽略返回码及 pending 发布顺序，本版沿用。建议启动检查 owner 发布结果、显示明确的探测不可用原因，并在生命周期锁和当前核心身份校验下提供有限重试；不能让 worker 随意猜测身份或借用旧 owner。

### 9.6 本轮复核记录与交付边界

| 项目 | 本轮结果 | 边界 |
|---|---|---|
| QUIC 提交既有回归 | 16/16 通过 | 不覆盖上文反向 gate 双失败反例 |
| Xray 既有回归 | 10/10 通过 | 包含包内 ARM jq/Xray 配置验证，不是旧内核转发验收 |
| 状态、出口与 drops 既有回归 | 23/23 通过 | 未覆盖上文 DNS 新时间与旧 ready 的完整页面反例 |
| 新增反例 | 5 项均有生产代码路径复现 | 使用临时脚本和隔离系统边界；未加入或修改仓库测试 |
| 程序/测试快照 | 与 §7 最终全套记录相同 | 本轮未重新执行全部 366 项，不重复计数为新测试 |
| 分发包与内核 | 包内文件匹配当前源文件；包和 Xray 哈希与 §6/§7 相同 | 未重新打包，Source 未修改 |
| 真机 | 未操作 | 5.4.5 长时间日志不能代替 5.4.6 验收 |

既有定向测试合计 **49/49 通过**，与本轮发现反例并不矛盾：原测试覆盖的故障组合未包含这些剩余状态。正常路径复核未发现手动配置的 UDP 副本误复制 Mux、自定义有效出站检测/生成不一致、出口权威快照或 socket drops 身份绑定的新增确定问题。

本机补证目录保存在 `%LOCALAPPDATA%/Temp/` 下，不随离线包发布：

- `merlin546-rereview-hold`：`actual_apply.py`、`actual_apply_partial_hold_cleanup.out/.log`、`actual_stop_dispatch.out/.log`、`healthy_flush_recovery.out/.log`、`hold_explicit_stop_recovery.out/.log`。
- `merlin546-rereview-status`：`repro_dns_partial.py`、`dns-partial-publication.json`、独立复跑 `root-recheck.json`。
- `merlin546-rereview-quic`：`repro_gate_rollback.py`、`repro_owner_failure.py`。

对 Merlin 380，当前应优先完善上述有限重试、命令返回码、快照一致性及失败后的恢复契约。这些改进可在现有 shell/iptables/DBus 架构内完成；暂无证据要求更换 Xray 26.6.1、取消普通 Vision 主 TCP 出站、扩大透明 UDP 核心范围或调整 Go GC。实际 TPROXY、CTF、conntrack、重建窗口和游戏体验仍按 §8 做真机验收。

## 10. Xray + 同步 TCP/UDP 专项复核

本轮仍只审计，仅补充本报告。对照当前 5.4.6、HEAD 的 5.4.5 基线和本地 Source 4.38.3；没有更新内核、修改程序或测试、重新打包、提交/推送或操作路由器。以下先列新增确认问题，再说明正常链路的验证结果。

### 10.1 F546-R06 / P1：DNS 复测和重新应用可形成永久锁等待

代码锚点：[udp.sh](../shadowsocks/ss/cru/udp.sh) 第 19–25、108–115 行；[ss_dns.sh](../shadowsocks/scripts/ss_dns.sh) 第 239–245 行；[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 391、3124、3365、3987 行。

这不是需要两个系统命令同时失败的路径：已有 DNS 状态为 `degraded`，周期 UDP 检查开始 DNS 复测，再与正常重新应用重叠，即可能出现下列循环：

```text
旧 UDP worker
  持有 koolss_udp_probe.lock（fd9）
  → write_out 已释放短状态锁，但未释放 fd9
  → DNS 查询返回成功
  → ss_dns_publish_runtime_state 等待生命周期锁（fd8）

重新应用进程
  持有 koolss.lock（fd8）
  → 建立 HOLD、停止旧核心、重建配置与规则
  → apply_nat_rules → write_udp_runtime_state
  → 同步启动新 udp.sh（关闭继承的 fd8）
  → 新 worker 等待旧 worker 的 fd9
  → 父 apply 等待新 worker 结束，无法释放 fd8
```

DNS 发布先等生命周期锁、拿到后才校验 generation/token；新 UDP worker 也是先等探针锁，再读取 rebuilding token。所以切代取消不能打断已经形成的循环。`kill_process` 不终止旧 UDP worker，删除 cron 也不会终止已运行的任务。

已在 bash、dash 两组中使用真实 Linux `flock`、生产 `udp.sh`、生产 DNS 查询发布控制流、生产生命周期锁及 `write_udp_runtime_state` 复现。只替换 DBus、DNS 查询和设备边界，并用文件屏障安排查询与应用顺序；没有模拟锁成功/失败。两组均观察到旧 worker 的子进程阻塞在 `flock -x 8`，新 worker 阻塞在 `flock -x 9`，apply 未完成。仅终止本次审计创建的旧 worker 后，apply 立即继续并返回 0。

当前生产调用顺序中，阻塞点早于 `ss_firewall_hold_end` 和运行身份发布。有旧策略 HOLD 的应用可能继续拒绝本应代理的流量；即使新核心已运行，也不能据此认为切换完成。后续 stop/reapply 还会等待相同生命周期锁。这里只验证了真实锁循环及代码顺序，未在路由器上制造中断。

建议优先解除这条锁顺序反转：UDP 本地状态发布完成后，先释放探针排他锁再执行 DNS 网络复测；或将 DNS 重试交给独立、受代次约束的后台步骤。同时明确应用内同步状态检查的等待上限。仅在等锁前追加一次 token 判断仍存在竞态，不能替代一致的锁顺序。补回归应同时覆盖查询成功/失败、重建/停止并发和最终 HOLD 释放。

5.4.5 已有这组交叉等待关系，5.4.6 新 HOLD 使卡住时的业务影响更加直接；Source 没有维护分支的 UDP/DNS 健康发布锁链。

### 10.2 F546-R07 / P2：策略路由读取失败被当作没有冲突

代码锚点：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 2243–2275 行；运行诊断：[udp.sh](../shadowsocks/ss/cru/udp.sh) 第 146–183 行。

`setup_udp_route` 首次 `rules=$(ip rule show ...)` 不检查命令返回码。若单次读取失败，空字符串会通过冲突检查；后面再次读取虽已恢复，却只判断插件已有规则和旧优先级迁移，不重新核对外部冲突。

已用生产 `apply_nat_rules` 复现：普通 Vision、QUIC+Game、自动探测关闭，现存规则为 `50: from 192.168.1.0/24 lookup 100`，仅首次 `ip rule show` 返回失败。结果为 `APPLY_NAT_RC=0`、`STATE=quic_game`、`MANGLE=1`，继续添加优先级 100 的 mark7/table310。UDP7777 在规则模型中命中 TPROXY，后续 FORWARD guard 对该包 RETURN。

另在独立 `unshare -Urn` 网络空间中验证实际 RPDB 选择：同一源地址和 mark7 在冲突规则存在时走 `auditwan/table100`；移除冲突后走 `local ... lo/table310`。因此 **TPROXY 命中并不保证包已交给 Xray**。在外部表有有效转发路由、系统允许转发时，该游戏 UDP 可能走外部策略路径；本轮没有声称已在 Merlin 380 抓到真实外发包。

后续健康 `setup_udp_route` 会正确拒绝冲突，生产 UDP 诊断也报告失败，但诊断只发布状态，不撤销规则或重建路径。QUIC H3 探针走环回桥，不经过该策略路由，单独成功不能弥补此异常。

建议分别检查 `ip rule show` 和 `ip route show table 310` 的返回码，再解析输出；不能把读取错误当作空表。在挂接 TPROXY 前完成最终规则与本地路由回读，对失效情况给出明确降级。尚未将所有路由读取错误都逐一注入，本项已证实的是首次 RPDB 读取失败。Source 第 2680–2681 行仅直接添加 fwmark/table310，无本分支的冲突保护；当前缺口属于增强保护未完整处理读取错误。5.4.5 基线也存在该遗漏。

### 10.3 F546-R08 / P2：合法简式 VLESS JSON 停旧核心后才被插件拒绝

代码锚点：[ssconfig.sh](../shadowsocks/ss/ssconfig.sh) 第 1251–1254、1454、3832–3834、3894、3964 行；[ss_xray_config.sh](../shadowsocks/scripts/ss_xray_config.sh) 第 43–48、79–87 行。

Xray 26.6.1 接受以下简式出站设置：

```json
"settings": {
  "address": "198.51.100.10",
  "port": 443,
  "id": "11111111-1111-4111-8111-111111111111",
  "encryption": "none",
  "flow": "xtls-rprx-vision"
}
```

插件只从旧 `settings.vnext[0].address/users[0].flow` 提取节点和流控。这让简式输入的普通 Vision 检测与自动资格不通过，而前置候选配置仍能通过包内 ARM Xray 的 `run -test`。实际 apply 随后停止旧核心，直到生成正式配置后的 `resolve_node_ip4json` 才读到空地址并返回失败。

已使用独立临时目录连续复跑两次：生产 `apply_ss`、生成器、前置核心测试、节点提取、生产 DNS bootstrap 保持原样；停止核心和设备操作使用记录型替身。两次顺序均为“Xray 配置测试通过 → 旧核心停止调用 → 正式配置写入 → 节点解析失败 → 应用中止”。测试地址直接使用文档 IPv4，无真实 DNS 或服务端依赖，排除了域名暂时不可达造成失败的解释。

影响限于该自定义输入，不影响页面手动节点和旧 `vnext/users` 结构。问题重点是**插件不支持的结构未在停止旧实例前拒绝**；修复不一定要扩展格式，可先明确预检拒绝，保留旧运行实例。若要支持，则应把有效节点/flow 归一化用于检测、生成、bootstrap 和运行预检，避免只修一处。Source 也是旧结构解析思路，核心接受的新格式不能直接视为插件已支持。

另有一个已核对但尚未证明业务故障的边界：自定义 VLESS 主出站仅把 tag 命名为 `fragment` 时，bootstrap 按 tag 排除它，而资格检测按索引 0 判断；自动开关可能影响是否借派生副本解析到节点。已观察到自动关闭时跳过 bootstrap 并遗留旧 `ss_basic_server_ip`，未证明回环、泄漏或真实断连。应统一有效主出站契约，不把这一观察冒充已复现的网络故障。

### 10.4 F546-R09 / P3：探针自身内存错误被归为 UDP 路径失败

代码锚点：[ss_quic_probe.sh](../shadowsocks/scripts/ss_quic_probe.sh) 第 149–158、399–429 行。

包内 `ss-curl` 8.10.1 的自身 manual 明确：curl 退出码 27 表示本机内存分配失败。当前分类的默认分支把它归为 `path_failed`，进而参与两轮失败降级，而非使用单独的资源错误分类。

使用生产目标探测、双目标轮次、完整状态机尾段、提交函数及规则 AWK，注入 H3 curl 返回 27、TCP 对照返回 204。初始最近 H3 成功只有 10 秒、TTL 为 600 秒；两轮确认后仍插入 UDP443 RETURN，发布 `path_failed / prefer_tcp / fail=2 / degraded=1`。独立复跑结果相同。复现替换的是 curl 返回值，没有人为耗尽本机或路由器内存。

这不会证明主 TCP 不可用，也不是泄漏反例；确定的问题是把本机探针资源故障归因成远端路径故障。资源压力下暂时关闭 QUIC 可能是合理的保守策略，因此本项降为 P3，不能称作已证实的链路稳定性回归。建议显式分类 `resource_pressure`，保留它与证书错误、站点错误及路径超时的区别。低内存 Merlin 380 上值得改善诊断，但没有用户实机发生 rc27、当时可用内存或 OOM 记录的证据，不据此修改 GOGC/GOMEMLIMIT。`GOMEMLIMIT=80MiB` 只传给 Xray 的 Go runtime，是软限额，不是全机内存上限，也不限制独立 C 程序 `ss-curl`。此默认分类在 5.4.5 已存在，Source 没有这套主动 H3 控制器。

### 10.5 正常 TCP/UDP 链路逐层复核

| 层 | 当前行为与已核对事实 | 证据边界或优化方向 |
|---|---|---|
| 配置入口 | 手动节点、JSON、备份恢复经快照进入同一次 apply；订阅功能已退役 | 自定义核心格式与插件格式需统一，见 R08 |
| 手动 Vision 生成 | 原 TCP 出站保留普通 Vision；手动 Vision 的 Mux 已关闭 | 自定义主出站可保留原 Mux，不能概括成所有 Mux 均关闭 |
| 自动 UDP 生成 | 仅档位 2/3、符合资格时派生 `agentout-udp`；UDP 副本不用 Mux | 不切换到另一节点；同一 Xray 进程中两个出站配置 |
| TCP 入站 | NAT REDIRECT 到 TCP/3333，`in-redir` 带 `tproxy:redirect`，默认走原出站 | 与透明 UDP 的内核路径不同 |
| UDP 入站 | mangle TPROXY 到 UDP/3333，mark7，经优先级100/table310本地路由送 `in-tproxy` | 必须同时满足监听归属、规则、策略路由、INPUT 和内核能力 |
| 策略选择 | 白名单、黑名单、ACL 和模式决定目标；档位再限定 UDP 目的端口范围 | UDP53 为明确例外；“仅 QUIC”也保留黑名单非443 UDP |
| 自动路由 | `in-tproxy` 与两个 H3 探针入站统一走 `agentout-udp` | 非443游戏也走这个副本，但不受UDP443 gate开关控制 |
| H3 采样 | curl 环回桥经 UDP 副本访问 Cloudflare/Google；一站通过即可成功 | 不经过 LAN PREROUTING、TPROXY 原目的地址和 RPDB；也不证明每款游戏/目标可达 |
| 回退 | 插件插入精确 UDP443 RETURN，filter guard 拒绝应代理的 UDP443 | 不是把 UDP 转换为 TCP；应用决定是否重新连接 TCP，游戏未必支持 |
| 周期检查 | UDP 检查本地路径；H3 检查远端目标；两者每5分钟运行 | 检测结果职责不同；锁顺序必须修正，状态失败不等于已自动修复 |
| 启停/换节点 | 预检 → HOLD → 停旧实例 → 新监听/规则 → HOLD解除 → 发布身份 | R06 可阻塞此顺序，R01 可使部分清理后的普通重试失败 |

| 流控和开关 | UDP443 策略 | Game/黑名单非443 UDP |
|---|---|---|
| 普通 Vision，自动关闭 | 静态跳过 UDP443 TPROXY，guard 按分流范围促 TCP 回退 | 在启用档位、有效端口及 ACL/模式范围内继续代理 |
| 普通 Vision，自动开启，档位2/3 | 启动先回退；探测通过后以客户端派生 `-udp443` 出站接管 | 与透明 UDP 一起走派生出站；UDP443回退不关闭这些端口 |
| 客户端 `-udp443`，自动开启，档位2/3 | 同样接受探测、gate、guard 控制 | 同上 |
| 客户端 `-udp443`，自动关闭 | 固定 UDP 策略，无主动 H3 回退 | 按档位和分流处理 |
| 全量 UDP，普通 Vision | 不进入自动状态机，UDP443仍按静态限制处理 | 其余 UDP 按模式/ACL代理，负载范围最大 |

默认时序：首次成功允许 QUIC；已允许时遇路径失败，等待 3 秒再确认；降级后连续两轮成功恢复，默认 cron 间隔为 5 分钟。600 秒 TTL 只在 worker 执行时判断，不能保证过期瞬间切换。完全缺失 HTTP3 工具直接回退是现有明确分支。正常证书/站点错误已经进入区别于路径故障的处理；R09 是漏列的本机错误。

Xray 的 UDP 是用户态会话分发，现有实现不依赖 Hysteria2 所需的旧内核缺失的 established UDP socket 接管机制。但 VLESS + Vision + Reality 外层仍是 TCP，游戏 UDP 仍承受其重传与队头阻塞；不以 HTTP/3 成功推导原生 UDP 隧道性能。本轮没有新证据支持扩大 Hysteria2 透明 UDP、完整 IPv6、Xray 内置通用路由/DNS或现代内核功能。继续沿用 Source 定制 26.6.1 对当前工作更合适。

### 10.6 专项验证记录

| 验证 | 本轮结果 | 未覆盖 |
|---|---|---|
| 既有 UDP 路径/策略漂移单元测试 | `test_udp_probe_drift` + `test_udp_path_integrity`：22/22，通过，含独立 namespace RPDB 测试 | 真机 CTF、内核收发与 WAN 抓包 |
| 既有完整 QUIC worker/初始化测试 | 2/2 通过 | 不能替代新增 rc27、锁循环和 RPDB 读取错误反例 |
| 正常规则矩阵 | 8组配置，4,608个包组合，0差异 | 规则解释模型，不是4,608个真机发包；自动放行后只模拟精确gate删除 |
| 生成配置与包内 ARM 核心 | 8组手动（4档×自动开关）+6组自定义，14次 `run -test` 均接受 | 包含简式格式反例，不意味着14组插件实际启动均成功 |
| 锁循环 | bash/dash 各1组真实flock，另用 BusyBox 1.17.4 ash/flock 配置复现，均阻塞；解除审计旧worker后均完成 | BusyBox 为同版本源码/配置仿真，不是路由器已加载二进制；设备操作与查询未在路由器触发 |
| RPDB读失败 | 单次失败仍错误启用；健康重查拒绝；独立namespace验证冲突路由及恢复 | 不宣称已抓到老内核外发包 |
| 简式JSON | 独立目录两次生产apply控制流与真实ARM配置预检复现 | 核心启停和设备操作是记录型替身 |
| 本机curl错误 | 生产状态机与提交实测两次均归为 `path_failed`；按 Merlin 380 影响降为 P3 | 注入退出码，没有制造真实内存耗尽；保守回退是否应保留需产品策略决定 |

本轮既有测试共 **24/24 通过**；不与 §7 全套、§9 上轮49项重复计作新的全套运行。正常矩阵覆盖普通 Vision、`-udp443`、三种开启档位、自动放行前后；包括混合 ACL 的直连/GFW/大陆白名单/游戏模式降级/全局/回国/剩余主机、四名单的16种成员组合，以及 UDP53、443、Game边界和其他端口。结果符合“同端口 TCP 目标决策 + UDP档位 + UDP53/静态443例外”。

补证保存在本机 `%LOCALAPPDATA%/Temp/`：

- `merlin546-chain-audit`：`repro_dns_udp_lock.py`、`lock-results.json`、`repro_simplified_apply.py`、`simplified-apply-results.json`。
- `merlin546-rereview-hold`：`rpdb_failure.py`、`single_rpdb_read_failure.out/.json/.log`、`rpdb_namespace.sh/.out`、`normal_packet_matrix.py/.json`。
- `merlin546-rereview-quic`：`repro_curl_memory_state.py`。
- `merlin546-xray-rereview`：`review_xray.py`、`results.json`及仅含虚构节点参数的生成配置。

独立复跑 namespace 脚本曾因临时文件 CRLF 使第二条查询失败；规范化换行后，冲突与解除两条真实路由查询均通过。简式配置的独立最终复跑使用生产 bootstrap 与纯 IPv4 输入，替代先前共享临时脚本运行时的中间输出，不能把早期不完整输出算作同等证明。

本轮结论是：正常手动 Xray 双出站及 TCP/UDP 分流规则有明确验证支持，最需要优先补齐的是应用并发锁和路由建立的失败检查。随后解决自定义格式预检、探针错误分类及 §9 的恢复缺口；当前没有理由用换核心或改流控掩盖这些脚本层问题。

## 11. Merlin 380 条件下的再次确认与结论修正

客户端日期：2026-12-04。本轮专门尝试用旧工具及旧内核语义反证 §10 的四项问题；未将现代 Linux namespace 的行为直接等同真机。结论为 **R06 维持 P1，R07/R08 维持 P2，R09 从 P2 降为 P3**。§9 旧五项未修复，但本节没有重新执行那五项全部反例。

### 11.1 R06：旧 ash/flock 不会自动化解循环等待

从 BusyBox 官方下载 1.17.4 源码，仅在临时目录构建 ash/flock 等最小 applet，开启 shell 算术支持，使用 `-fcommon` 和现代宿主所需头文件兼容编译。程序源码未改；产物为 x86_64 宿主测试工具，**不是路由器 ARM 固件工具的复制品**。前面的构建缺头文件、最小配置未启用算术支持、Windows挂载目录编译超时均不计作测试通过；最终补齐配置后才完成以下验证。

用此 ash 执行生产 UDP/DNS/生命周期函数，并确保两个 worker 的 `sh` 和 `flock` 都解析到此 BusyBox：旧 worker 实际阻塞在 `flock -x 8`，应用的新 worker 实际阻塞在 `flock -x 9`，父应用不完成；只终止本次隔离测试的旧 worker 后，应用返回 0。没有 bash/dash 的 `==` 方言警告，也没有把锁替换成成功桩。

旧内核源码 [Linux v2.6.36.4 fs/locks.c](https://github.com/gregkh/linux/blob/v2.6.36.4/fs/locks.c#L1530) 的 `flock_lock_file_wait` 在冲突时进入可中断等待，没有本路径的跨文件循环检测或自动超时。文件头“FL_FLOCK locks never deadlock”的历史注释讨论的是同一文件锁升级先释放旧锁，不能据此推翻两个不同文件上的应用层锁顺序反转。公开 [Merlin 380.70 flock.c](https://github.com/RMerl/asuswrt-merlin/blob/380.70/release/src/router/busybox/util-linux/flock.c#L73) 的 `-x` 同样调用阻塞 `flock(fd, LOCK_EX)`。

因此 P1 有旧用户态执行和旧内核源码支持。发生前提仍是降级 DNS 的周期复测与重新应用在相应窗口重叠；用户 5.4.5 长时间正常日志不证明已触发。真实 R7000/X7.2 的 BusyBox build 与定制补丁尚未采集，最终实机影响仍保留此边界。

### 11.2 R07：旧 TPROXY 仍依赖后续策略路由，外发结论有条件

使用固定 **Asuswrt-Merlin 380.70 tag** 的 ARM Broadcom `release/src-rt-6.x.4708/linux/linux-2.6.36` 源树，逐文件与 Linux v2.6.36.4 比较：`xt_TPROXY.c`、`nf_tproxy_core.c`、`ip_forward.c`、IPv4/core 两份 `fib_rules.c` 哈希相同；`ip_input.c`、`route.c` 的厂商差异未改变相关顺序。

- `xt_TPROXY.c:39–55` 成功查找透明 socket 后赋 socket 和 mark，返回 `NF_ACCEPT`；没有直接入 Xray 队列，也未强制设置本地目的路由。找不到透明 socket 则返回 `NF_DROP`。
- `ip_input.c:453` 的 PRE_ROUTING 后进入 `ip_rcv_finish`，第330行进行路由查找、第368行调用 `dst_input`。
- `net/core/fib_rules.c:365–368` 按优先级排序，第207–230行由首个匹配且动作不要求继续查找的规则结束查询。
- `route.c:2103/2143/2155–2172` 使用 skb mark 查 FIB，并区分本地、单播及转发条件；`ip_forward.c:54–116` 没有因 skb 已有 socket 就强制本地投递。

所以读失败漏检确实适用于这代软件栈，但**读失败不等于必然泄漏**。须另有早于 pref100、匹配该源/接口且查到非本地单播路由的策略，并满足 forwarding、源地址校验及后续防火墙放行，才可能走外部接口。表内无可用路由时可继续到插件规则，blackhole/reject、RPF、filter 等条件也可使其丢包。未验证用户定制 CTF 快路径，没有 R7000 真实外发抓包。

旧 [iprule.c](https://github.com/RMerl/asuswrt-merlin/blob/380.70/release/src/router/iproute2/ip/iprule.c#L176) 在部分 dump 失败时确实返回非零；但旧 libnetlink 对 `recvmsg` 错误有打印 `OVERRUN` 后继续读取的分支，不能笼统写成一次 ENOBUFS 必触发。已确认的是命令实际返回失败后，[当前调用方](../shadowsocks/ss/ssconfig.sh) 第2243行仍忽略退出码。

用户13小时日志只显示 `fwmark/table310` 相关行，因为 [状态脚本](../shadowsocks/scripts/ss_proc_status.sh) 第535行过滤为 `grep -E "310|fwmark"`；普通 `pref50 from ... lookup100` 不会显示。因此这些日志支持“未见 R07 触发证据”，不能支持“已排除所有更早源地址策略”。

### 11.3 R08：实际 ARM 工具、页面及配置入口均未提前拒绝

本轮原样重跑两个独立目录的生产 apply 控制流，包内 ARM jq 版本为 `1.5rc2-245-g7b81a83-dirty`，Xray 为 `26.6.1 / 7680237-dirty`。仍是合法字面 IPv4 简式配置通过核心预检，然后调用停旧核心边界，最后由生产 bootstrap 因字段提取为空而拒绝；不依赖现代内核或真实 DNS。

又执行生产页面 `readXrayForm`：主页面及节点弹窗均接受且原样保存简式 JSON；生产配置快照 capture/import 经包内 ARM jq 同样透传。备份验证保留内容，恢复本身保持关闭，所以问题发生于后续应用而不是恢复操作本身。Source 旧逻辑同样只读 `vnext`，但其解析失败仅告警继续；维护分支增加的失败退出与预检保护未统一。

维持 P2“插件不支持结构的拒绝时机过晚”。可以只在前置预检拒绝该格式、保留旧实例，不需要为老固件扩展全部新核心格式；手动节点和旧结构不受本项影响。

### 11.4 R09：降级为诊断改进，不用老机器假定发生概率

直接运行包内 ARM `ss-curl --version/--manual`，确认其为 8.10.1，HTTP3 存在，manual 对退出码27定义为内存分配请求失败。该文件与 `Source/v2ray_bin-main/380_armv5/curl/v8.10.1/curl` 的 SHA256 同为 `f83d78b2ae2b49470c0bd30d87407ca200cfb32dc915ef2d4fbae3a434d509a1`。生产状态机注入反例仍成立。

但内存压力下主动回退 QUIC 本身可以合理，实际压力也可能同时影响 Xray。因此撤回“不必要地关闭 QUIC”的确定性表述，将其降为 P3：应明确记录本机资源问题，不应归因为远端 UDP 故障。是否沿用成功样本 TTL、还是明确按资源压力主动回退，是需要选择并测试的策略；不是此次审计已经证明只有一种正确答案。用户日志没有 rc27 与同期可用内存证据，不能据 Merlin 380 老旧推断频率，更不能把 Xray 的80MiB Go软限额当成路由器或 ss-curl 的内存上限。

本次临时证据：`merlin546-platform-recheck/lock-results.json`（最终 BusyBox 实验）、`busybox-config-final.txt`、`native-build-arith.log`、旧 kernel/BusyBox源码；`merlin546-kernel-r07/380.70-manifest.json` 与 `merlin-vs-upstream.diff`；`merlin546-xray-rereview/ipv4-ui-results.json`、`ipv4-entry-path-results.json`，以及 §10 的独立 apply 与 curl 复现。所有测试都未连接或修改路由器；本轮未重跑完整回归或普通包路径矩阵。

## 12. F546-R01 至 F546-R09 复核确认、修复补全与重打包验收

客户端日期：**2026-12-04**。针对 §9–§11 留存的 9 项确认问题，已逐项核对工作区源码，全部补全修复并新增定向回归 [test_546_audit_fixes.py](../tests/test_546_audit_fixes.py)；未修改 Source 或升级代理核心二进制，未对路由器执行操作。

### 12.1 逐项修复对照

| 编号 | 原等级 | 源码复核结果 | 5.4.6 补全实现 | 修改锚点 |
|---|---|---|---|---|
| F546-R06 | P1 | 已确认：`udp.sh` 持 `fd9` 进入 `ss_dns_publish_runtime_state` 等 `fd8`，与 `apply_ss` 持 `fd8` 同步调用 `udp.sh` 等 `fd9` 形成锁循环 | `udp.sh` `write_out()` 在释放 `fd6` 后立即释放并关闭 `fd9`，再执行受控 DNS 复测，严格保持 `fd7 -> fd8 -> fd9 -> fd6` 单向锁序；`write_udp_runtime_state` 与 `ss_proc_status.sh` 传 `SS_UDP_SKIP_DNS_RECHECK=1` 避免重复阻塞 | [udp.sh](../shadowsocks/ss/cru/udp.sh)、[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[ss_proc_status.sh](../shadowsocks/scripts/ss_proc_status.sh) |
| F546-R01 | P2 | 已确认：`ss_firewall_hold_end` 中途失败保留完整旧快照，导致下次普通 `apply_ss` 在 `hold_begin` 严格比对失败，且运行身份未同步 | 新增伴随阶段文件 `${SS_FIREWALL_HOLD_FILE}.phase`（`active` / `releasing`）。`hold_end` 拆链前落盘 `releasing` 并检查 `ss_hold_*` ipset 清理；下次 `hold_begin` 在 `releasing` 阶段校验残余 `SS_HOLD*` 严格为已存快照子集（仍拒外部篡改），完成幂等清理后重建新 HOLD。`apply_ss` 在 `load_nat` 成功后若 `hold_end` 失败，同步 `ss_runtime_config_revision` 与 `ss_runtime_active_node` 再进入保留错误分支 | [ss_quic_guard.sh](../shadowsocks/scripts/ss_quic_guard.sh)、[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[uninstall.sh](../shadowsocks/uninstall.sh) |
| F546-R02 | P2 | 已确认：`flush_nat` 忽略 NAT/mangle `PREROUTING` 列出与删除失败并恒返回 0，stop/安装/卸载门禁漏捕 | `flush_nat` 收集 `PREROUTING` 列出/删除失败、跳过仍挂接链的强行清空，并在清理后对 `nat`、`mangle`、`filter` 执行 `-S` 残留回读核验（区分“链本不存在”与“存在但删不掉”），汇总 `clear_udp_route` 返回码并向上传播至 `disable_ss` / `stop` / `install.sh` / `uninstall.sh` | [ssconfig.sh](../shadowsocks/ss/ssconfig.sh) |
| F546-R03 | P2 | 已确认：DNS 多键顺序写入在 `state`/`reason` 失败时导致页面拼接旧 `ready` + 新时间，且阻止周期降级复测 | 新增单键权威快照 `ss_runtime_dns_snapshot`（`v=1 state=... source=... time=... reason=... rev=... gen=...`）。发布先写权威快照，快照写入失败则主动失效快照、清除旧元数据并置状态 `unknown`；页面 `update_dns_indicator`、诊断脚本与 `udp.sh` 统一以快照为准（无效/跨代快照绝不回退旧键），`udp.sh` 对 `degraded` 和 `unknown` 均触发受控复测 | [ss_dns.sh](../shadowsocks/scripts/ss_dns.sh)、[Main_Ss_Content.asp](../shadowsocks/webs/Main_Ss_Content.asp)、[ss_proc_status.sh](../shadowsocks/scripts/ss_proc_status.sh)、[udp.sh](../shadowsocks/ss/cru/udp.sh)、[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[uninstall.sh](../shadowsocks/uninstall.sh) |
| F546-R04 | P2 | 已确认：`quic_allowed -> prefer_tcp` 写入 gate 后若 `mv` 基线与回滚 `-D` 双失败，后续恢复被 `rule_drift_abort` 永久阻断 | 变更 gate 前记录绑定 `gen/rev/core_pid/core_time/want` 的事务日志 `${RULES_FILE}.txn`；基线落盘或验证回滚恢复原状态后删除。仅在事务身份匹配、guard 正常且其余规则完全一致时允许有限补齐基线并恢复；无有效事务的外部 gate 插入继续 `rule_drift_abort` | [ss_quic_probe.sh](../shadowsocks/scripts/ss_quic_probe.sh)、[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[uninstall.sh](../shadowsocks/uninstall.sh) |
| F546-R05 | P2 | 已确认：`ss_publish_quic_owner` 缺 PID/time 时误返 0、写失败未清临时文件且 `apply_ss` 未检查返回值 | 修正 `ss_publish_quic_owner` 缺核心身份或 `mv` 失败返回 1 并清理 `.$$`；`apply_ss` 校验返回码（含 1 次有界重试），仍失败时诚实发布 `state=probe_error / policy=prefer_tcp / reason=owner_publish_failed` 并跳过启动无效后台探针 | [ssconfig.sh](../shadowsocks/ss/ssconfig.sh) |
| F546-R07 | P2 | 已确认：`setup_udp_route`、`delete_udp_route_rules` 与 `clear_udp_route` 未检查 `ip rule/route show` 退出码 | 逐项检查 `ip rule show` 与 `ip route show table 310` 返回码（兼容真实内核未建表时的 `FIB table does not exist` 空表提示，拒绝其余全部读取失败）；`setup_udp_route` 完成添加后追加最终规则/冲突/table310 回读核验，异常时精确回滚并降级；`udp.sh` 同样显式报告读取失败 | [ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[udp.sh](../shadowsocks/ss/cru/udp.sh) |
| F546-R08 | P2 | 已确认：Xray 26.6.1 简式 `settings.address` 在停旧核心后才于 `resolve_node_ip4json` 报错；`tag=="fragment"` 的 VLESS 出站被 bootstrap 误跳过 | 在 `ss_xray_config.sh` 增加 `ss_xray_validate_custom_outbounds`，由前置预检 `ss_precheck_candidate_config`、`ss_xray_assemble_custom` 与 `ss_xray_write_custom` 统一调用，停旧核心前即拒绝无标准 `vnext`/`servers` 的简式配置；前端 `readXrayForm` 同步拦截。主出站过滤统一为仅跳过 `{protocol:"freedom", tag:"fragment"}`（同步 `ss_xray_config.sh`、`resolve_node_ip4json`、`ss_reboot_job.sh`、`readXrayForm`） | [ss_xray_config.sh](../shadowsocks/scripts/ss_xray_config.sh)、[ssconfig.sh](../shadowsocks/ss/ssconfig.sh)、[ss_reboot_job.sh](../shadowsocks/scripts/ss_reboot_job.sh)、[Main_Ss_Content.asp](../shadowsocks/webs/Main_Ss_Content.asp) |
| F546-R09 | P3 | 已确认：`ss-curl` 退出码 27（本机内存分配失败）落入默认 `path_failed` | 将 curl rc27 显式归类为 `resource_pressure`（`curl_27_oom`），走受 `SAMPLE_TTL` 约束的非路径错误处理（内存压力下不再追加 TCP 对照或确认轮 curl，未过期保留已确认 QUIC 并标示本机内存不足，超时或未放行时保守维持/回退 `prefer_tcp`）；UI 补齐对应状态标签 | [ss_quic_probe.sh](../shadowsocks/scripts/ss_quic_probe.sh)、[Main_Ss_Content.asp](../shadowsocks/webs/Main_Ss_Content.asp) |

### 12.2 补全后验证与重打包结果

- **离线包重建与校验**：`dist/shadowsocks-5.4.6.tar.gz`，**25,990,535 字节、107 个归档条目**，26 个二进制来源与 ARM ELF 核验通过（Xray 26.6.1 SHA-256 保持不变），全部 33 个 Shell 脚本 `bash -n` 与 LF/无 BOM 通过：
  ```text
  SHA256 48399c93c2ee815aa227bb5a0be326b42c702833350c3ca5b022534cab1f2f28
  ```
- **回归测试结果**（新增 `test_546_audit_fixes.py` 9 项，全部 38 个 Python 测试文件 + 3 组 Node UI 测试，**0 失败**）：
  - 新增 9 项审计补全回归（`test_546_audit_fixes.py`）：**9/9 通过**（含 `bash`/`dash` 真实 `flock` 并发防死锁、HOLD 部分清理重试与篡改拒绝、NAT/mangle 删除失败传播、DNS 单键快照 UI/状态/udp.sh 联测、QUIC 反向门控事务恢复与外部漂移拒绝、owner 发布失败状态、RPDB 读取/回读失败、简式 JSON 前置拒绝与 ARM jq 验证、curl rc27 资源压力分类）。
  - 既有 Python 套件全量覆盖：`test_546_*` + `test_rule_cleanup` + `test_routing`（85/85 通过）、`test_542`–`test_544` + `test_dns_warmup` + `test_exit_ip` + `test_udp_path_integrity` + `test_udp_probe_drift`（79/79 通过，含真实 `unshare -Urn` RPDB 命名空间在空 `table 310` 复测通过）、`test_nat_failures`（7/7 通过）、DNS/生命周期/核心/打包等 14 模块（118/118 通过）、其余 7 模块（75/75 通过）、`test_anytls_forwarding`（2 跳过，`isolated netns forwarding test`）。
  - Node UI 三组测试（`test_ui.cjs`、`test_ui_save.cjs` 81 项、`test_ui_socks5.cjs`）：**全部通过**。
- **用户最新 5.4.5 R7000 实机日志对照（2026-12-04 23:44）**：5.4.5 正常运行约 25 小时后状态全部健康（TPROXY 累计 12,233 QUIC UDP 包、`flow` 活跃、DNS `recheck` 为 `ready`、`VmRSS = 28.3 MB`、`conntrack = 723 / 300000`、`v2ray_log.log` 为空）；需注意其中一次 Cloudflare H3 探测耗时 `ms=3500`（接近 5s 上限），升级 5.4.6 后仍需按 §8 进行真机验证。
