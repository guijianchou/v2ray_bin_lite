# 09 实机诊断补充：当前状态、证据边界与修补排序

> 文档对应 5.4.1 / `044ef42`，整理日期 2026-12-02。用户附件为 `Pasted text.txt`，路由器日志标记为 **2026-12-03 11:44:52**，UDP 探针时间 **11:45:10**；保留原设备时间，不推断设备时区。附件 SHA-256：`c89df8bb22d5d41d670c7d5232bc7c79568d37152983e8384a16db08c494717b`。本轮读取附件并核对当前源码，未连接路由器或改动程序。返回[总览](../architecture-5.4.1.md)；此前隔离复现见 [08](08-verified-findings.md)。

## 1. 本次快照改变了什么结论

这份快照支持：**Xray 进程存在，TCP 代理规则和 UDP TPROXY 规则已有命中，UDP 本机结构探针通过。后续用户手工 DNS 查询成功，且从实际进程环境确认 GOGC=50、GOMEMLIMIT=80MiB；旧 degraded 只能作为之前启动查询失败的记录。** 后续补充没有同时记录运行代际和查询耗时，不据此认定与初始快照属于同一次启动，也不判定首次失败原因。

它不支持“TPROXY 没接管”“28 包已经成功经 Reality 到达远端”“DNS 现在必然仍故障”“当前出现内存泄漏”等结论。前一章在隔离环境复现的六项问题仍成立，但不能据此说它们已经全部在这台路由器上发生。

## 2. 可直接读取的实机事实

| 项目 | 附件结果 | 能说明的范围 |
|---|---|---|
| 工作模式 | 大陆白名单 | 当前主链按 CHN 规则分流 |
| 核心 | Xray 进程存在，报告版本 26.6.1 | 版本可能来自缓存，未提供二进制哈希 |
| TCP 接管 | CHN 黑名单 REDIRECT 3，非 chnroute REDIRECT 551 | TCP 重定向规则发生命中，不是 554 次成功业务 |
| UDP 档位 | quic | UDP/443 与黑名单目标 UDP 进入候选，其他 UDP 不全量接管 |
| UDP443 入口 | 37 包 / 45,318 字节 | 入口规则命中 |
| UDP TPROXY | 黑名单 12 + 非 chnroute 16 = 28 | 与本次 probe 的累计 28 一致 |
| 策略路由 | priority 100、mark 7、table 310、本地 default dev lo | 符合当前 UDP 接管设计 |
| UDP 监听 | owner 对应当前 Xray PID，`:::3333` | 本机监听记录存在；探针还检查进程身份与 socket 归属 |
| DNS 劫持 | default；br0 UDP/53 规则已有计数 | UDP53 接管规则存在，不证明查询响应成功 |
| DNS 后端 | 默认 `127.0.0.1#7913`，dns2socks 进程存在 | 符合方案 3 的配置形态 |
| fastlookup | 已挂载、syntax check OK | 配置语法/加载检查通过，不等同于远端 DNS 可达 |
| DNS 查询状态 | degraded | 启动后有限次数查询未成功，未给查询采样时间 |
| 资源 | RSS 25,844 kB，9 threads；conntrack 847/300000 | 瞬时资源读数，不是性能基准 |
| 后续手工 DNS 查询 | 127.0.0.1 返回 1 条 IPv6、8 条 IPv4 | 该次查询有有效答案，未测耗时及是否命中缓存 |
| 后续读取进程环境 | GOGC=50、GOMEMLIMIT=80MiB | 参数确实传入 Xray；80MiB 不是整个进程物理内存硬上限 |

## 3. UDP：37 个入口命中与 28 个 TPROXY 命中并不矛盾

该档位仍受名单与大陆白名单模式约束，并非所有 UDP443 候选都必须代理。附件中的典型分支是：

```text
LAN UDP/443 → SHADOWSOCKS（37 次入口命中）
  → 白名单优先放行
  → SHADOWSOCKS_CHN
      → black_list：12 次 TPROXY 命中
      → 不在 chnroute：16 次 TPROXY 命中
      → 其余目标返回上层，继续普通路由
```

差额为 `37 - 12 - 16 = 9` 包；字节差额为 `45318 - 15336 - 19648 = 10334`。

FORWARD 中 CHN 收到的 UDP 是 13 包 / 10610 字节，其中尾部普通 UDP RETURN 为 4 包 / 276 字节，差额也正好是 9 包 / 10334 字节。这个对应关系**强烈符合剩余大陆目标按规则直连放行的解释**，不应直接称为丢包或泄漏。

仍需保留两点边界：

1. 报告逐条执行 iptables，并非原子快照。附件 NAT 入口为 1540，而稍后主链的 `824+717=1541`，已经可见采样期间计数变化。因此不能把跨表算术当成同一批数据包的逐包追踪。
2. TPROXY 计数证明规则匹配，不证明用户态读取、协议转发或远端回包成功。RETURN 表示离开本插件链，也不替后续完整 FORWARD 路径和远端可达性作保证。

`probe=ok`、累计 28、没有新增流量，符合 [udp.sh](../../shadowsocks/ss/cru/udp.sh#L168) 的语义。它不是“累计非零就必须显示 flow”，也没有显示此前注入测试中的假归零现象。

### 3.1 IPv6 形式的监听不是 IPv6-only 的充分证据

`/proc/net/udp6` 和 `:::3333` 可以出现在双栈监听上，不能因此认定 IPv4 TPROXY 无接收者。[socket 检查](../../shadowsocks/scripts/ss_socket.sh#L27) 接受 IPv4/IPv6 wildcard 并验证 inode 归属，但这份输出没有独立显示 `IPV6_V6ONLY` 属性，也没有实测远端回包。

### 3.2 FORWARD 的 6 个 TCP REJECT 值得保留为排查样本

CHN 守卫出现 6 包 TCP reset，说明兜底拒绝实际被触发。它不等于 6 个用户连接一定失败，更不能直接归因 CTF、NAT 顺序或某个具体节点，因为没有源/目的地址、端口、时间和连接状态明细。

UDP443 的 FORWARD 拒绝为零，与需要代理的流量先被 TPROXY 本地接管相容；不要求核心拒绝后再回来增加 FORWARD 的计数。

此外还有 4 包普通 UDP 在 CHN 尾部 RETURN。这与“QUIC 档不接管全部 UDP”的设计一致，不能宣称所有 UDP 已跟随 TCP 代理。

## 4. 普通 Vision 与“无错误输出”的关系

用户常用普通 `xtls-rprx-vision`，但附件没有输出实际运行 JSON 的 protocol、network、security、flow。准确表述是：**如果这次实例确实使用该组合，匹配到它的 UDP443 请求仍受普通 Vision 限制。** 附件无法逐包证明当前拒绝情况。

即使发生拒绝，日志为空也不矛盾：

- [生成器](../../shadowsocks/scripts/ss_xray_config.sh#L106) 默认 `loglevel=error`，access 日志指向 `/dev/null`。
- 此前对当前仓库二进制的真实实验捕获到 `XTLS rejected UDP/443 traffic`，其级别为 **Info**；在 error 门槛下不会输出。
- [诊断脚本](../../shadowsocks/scripts/ss_proc_status.sh#L495) 只通过 `-s` 判断日志是否非空，“无错误输出”也未区分文件为空与文件不存在。

因此不需要为了让计数“看起来成功”更换 flow，也不能因没有错误日志就宣称 QUIC 已成功。

## 5. DNS degraded 的时间语义与后续成功查询

### 5.1 当前报告混合了不同时间与不同含义的检查

| 输出 | 生产方式 | 是否在打开诊断页时重新验证 |
|---|---|---|
| dnsmasq PID、UDP53、挂载 | 读取进程、proc、mount | 是，读取当前结构；端口行本身未核对 owner |
| syntax check OK | 执行 dnsmasq --test | 是，但只检查配置 |
| ss_runtime_dns_query_state | 读取 DBus 中启动查询结果 | **否** |
| ss_runtime_udp_probe | 同步执行 UDP 探针再读取 | 是，本地结构与计数采样 |

依据：[诊断读取 DNS 状态](../../shadowsocks/scripts/ss_proc_status.sh#L357)、[配置检查](../../shadowsocks/scripts/ss_proc_status.sh#L368)、[现场 UDP 检查](../../shadowsocks/scripts/ss_proc_status.sh#L389)。

[启动后 DNS 验证](../../shadowsocks/scripts/ss_dns.sh#L134) 查询 `www.google.com@127.0.0.1`，最多两次、每次约 5 秒，中间约 2 秒。没有取得可解析的 IPv4 就写 degraded；当前仅在 [启动收尾](../../shadowsocks/ss/ssconfig.sh#L3444) 调用，没有周期性重测或查询采样时间字段。

因此它可能表示启动时短暂失败后尚未更新，也可能当前仍失败。错误、超时、没有 IPv4 或解析输出异常都可能产生相同状态，不能直接缩小到某个 DNS 服务器故障。

### 5.2 不应直接归因于前一章 F01

F01 是“代理节点自身域名的 bootstrap 回退没有贯通”。本次 degraded 来自“经本机 DNS 查询测试域名”。两者可能有因果关系，但附件缺少以下连接证据：

- 节点地址是域名还是固定 IP。
- 该次启动的 bootstrap 主/备用解析结果。
- 最终 Xray 连接地址与节点专用 ss_server.conf。
- 最初快照没有当前再次查询结果；后续手工查询已成功，但未证明它经过同一配置代际或绕过缓存。

普通 dns2socks 方案的预期链为 `dnsmasq:53 → dns2socks:7913 → Xray SOCKS:23456 → 所配置 DNS 上游`，见 [start_dns](../../shadowsocks/ss/ssconfig.sh#L709)。默认上游为 `8.8.8.8:53`，但用户可以修改；附件没有给出实际参数。普通 Vision 的 UDP443 限制不能自动解释这个 DNS 故障状态。

### 5.3 三个 dns2socks PID 尚不能归类为残留

诊断仅输出 [pidof dns2socks](../../shadowsocks/scripts/ss_proc_status.sh#L190)，没有进程关系与监听归属。当前启动分支只调用一次 dns2socks；包内 ELF 也使用 pthread，旧 uClibc 线程模型是多 PID 的可能解释。

不能仅凭三个数字判定三个独立重复实例，也不能据此清理进程。区分它们需要对应 `/proc/PID/status`、cmdline、exe 与 7913 socket 的 owner 证据。

### 5.4 用户后续查询成功：重点转为状态新鲜度

用户随后运行 `nslookup www.google.com 127.0.0.1`，回答区包含 `2001:4860:482c:7700::` 和八个 `142.251.*.119` IPv4 地址。这证明**后续这次本机 DNS 查询能返回有效答案**，不能继续把原 degraded 描述为当前仍持续断网。

本轮还将贴文回答区的行布局交给原 [ss_dns_answer_ipv4](../../shadowsocks/scripts/ss_dns.sh#L39) 执行，返回码 0、准确提取 8 个 IPv4，未误取解析器的 `127.0.0.1`，也未被前面的 IPv6 回答干扰。这排除了“该样本因为先返回 AAAA 就无法被解析”的解释；不能替没有保留的启动时输出作保证。

手工查询不调用 `ss_dns_verify_runtime`，不会自动更新 ready/degraded。程序也没有后续 DNS 查询成功后刷新该启动状态的路径。因此具体修补点是**给启动检测明确标签与时间，并增加受控复测/恢复更新**，而非凭旧状态更换 DNS 方案。

本次输出没有查询耗时、命令返回码、同时采集的 revision/generation，也不能区分 dnsmasq/dns2socks 缓存回答与实际远端上游访问。它未证明启动时为何失败、是否超出每次 5 秒预算，亦未证明前一章 F01 在实机触发。

## 6. 嗅探、资源和版本表应如何解释

### 6.1 sniffing=1 的范围

附件显示的是 DBus 开关。若当前生成器已按此应用，HTTP/TLS 嗅探只加在 TCP 透明入站，`routeOnly=false` 可把已接管连接的目标 IP 覆盖为识别域名。

它不会重新运行 iptables 的 chnroute 分流、不会把原本直连的流量拉回代理，不改变节点 Reality 的 serverName，也不为 UDP443 提供 QUIC 嗅探。源码见 [TCP 入站生成](../../shadowsocks/scripts/ss_xray_config.sh#L104)。不能仅凭开关为 1 认定有故障或要求关闭。

### 6.2 没有出现条目数耗尽或巨大驻留内存的证据

- `VmRSS=25844 kB` 约 25.24 MiB，是此时的驻留页。
- `VmSize=586020 kB` 约 572.29 MiB，是虚拟地址空间，不是实际占用 586 MB 物理内存，也不能证明泄漏。
- `Threads=9` 是 OS 线程数，不是连接数或 CPU 利用率。
- `conntrack=847/300000` 约 0.282%，此时条目数远未满；300000 是上限，不代表预先存在这么多活动连接。
- `30/180 秒` 是内核 UDP conntrack 超时，不能直接等同 Xray connIdle。
- CTF/FA 的 yes 只表示发现 ctf 或 fa 模块；两个 NVRAM 值未设，不能证明某条流量正在加速或绕过规则。

初始附件没有打印 GOMEMLIMIT/GOGC；用户后续通过 `/proc/$(pidof xray)/environ` 确认进程环境为 `GOGC=50`、`GOMEMLIMIT=80MiB`，符合 [低内存档位](../../shadowsocks/ss/ssconfig.sh#L1133)。GOGC=50 使常规堆增长目标较默认 100 更保守，通常以更多 GC 工作换取较低堆占用；GOMEMLIMIT 是 Go 运行时管理内存的软限制，不是 RSS 或虚拟地址空间硬上限。不能拿 VmSize 约 572 MiB 判断 80 MiB 参数失效。

仍没有 CPU、吞吐、延迟、内存时间序列或 GC 压力证据。当前不据此调 GC、缓冲区、超时或关闭 CTF。源码见 [资源读数](../../shadowsocks/scripts/ss_proc_status.sh#L467)。

### 6.3 版本清单确有观测准确性缺口

[echo_version](../../shadowsocks/scripts/ss_proc_status.sh#L139) 对多种旧组件直接打印固定字符串，包括 `v2ray-plugin` 与 `ssrr-tunnel`，没有检查文件是否存在。当前仓库分发清单也不包含这两个文件。附件显示它们不代表实机残留旧核心。

Xray 等四种核心与这些硬编码行不同：优先使用 DBus 版本缓存，为空才调用版本命令。因此版本 26.6.1 也不能替代实机执行文件与哈希确认。

“正在使用 V2Ray”“v2ray 未运行、xray 工作中”是旧类型标签与分开的进程检查；使用 Xray 时不需要同时启动 v2ray。

## 7. 结合实机后的优先级

本节保留实机支持程度；结合当前代码与 Source 逐项对照的最终推荐见 [10 最终建议](10-final-recommendations.md)。

| 项目 | 本次实机支持程度 | 下一步重点 |
|---|---|---|
| DNS 查询状态 | 启动记录 degraded，后续手工查询已成功；该样本可被原解析器正确读取 | 优先补采样时间、来源与复测恢复；不将旧状态当作当前 DNS 中断 |
| 节点 DNS 一致性 F01 | 隔离缺陷已证实，本次未证明触发 | 域名节点优先修；保留 Reality serverName 和绕行一致性 |
| 协议组合校验 F02、启动保护 H01 | 本次核心已运行，未展示无效组合 | 作为编辑/切换时的保护，不称当前节点坏配置 |
| UDP 计数 F04、过期发布 F05 | 本次 28 与规则匹配，没有显示这两个故障 | 保留修补，正确处理失败和并发状态；不重写正常 TPROXY |
| 自定义 JSON F03 | 附件未说明是否使用 | 使用依赖顶层字段的 JSON 时提高优先级 |
| 打包遗漏 F06、缓存 H02 | 附件无新证据 | 独立维护项，不作为当前联网异常原因 |
| 诊断清单与日志语义 | 硬编码旧组件、日志空/不存在混用已核实 | 按实际安装与运行实例展示，注明日志级别与样本时间 |
| 性能/CTF/全量 UDP | GOGC=50 / GOMEMLIMIT=80MiB 已确认，仍缺性能或逐流证据 | 保留当前参数，测量后再决定优化 |

## 8. 进一步缩小原因所需的最小证据

本轮没有执行以下路由器操作；它们是后续排查的范围说明：

1. 用户已补充一次成功查询。只有问题再次发生或需要对齐启动探针预算时，再记录查询时间、耗时、返回码与配置代际；当前不要求反复查询或清缓存。
2. 若再次失败，核对 DNS7913 和 SOCKS23456 的监听 owner、dns2socks 实际上游参数与对应进程关系，逐段区分本地监听和上游响应。
3. 只读取当前核心配置中的协议、network、security、flow、sniffing 和必要的节点地址/专用 DNS 规则，不导出 UUID、密码、密钥或整份凭据配置。
4. 若需查 FORWARD 的 6 个 TCP REJECT，对明确一次操作读取前后增量，并记录目标和连接状态；无证据前不指定 CTF 为原因。

这些证据用于定位实机现象，不影响前一章已经复现的代码问题。当前仅更新文档，程序、配置、二进制和路由器状态均未改动。
