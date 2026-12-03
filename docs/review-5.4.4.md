# 5.4.4 审计：VLESS / Reality / Vision 的 QUIC 探测与 TCP 回退

> 审计日期：2026-12-03，America/Los_Angeles。基线：`311799e1b79e23cc70fef002eeba81fbf04166c4`，对比 5.4.3 `7015fc2` 与本地 `Source/v2ray_bin-main`。本次只审计、运行隔离验证和编写本文；没有修改程序、测试、配置、二进制或路由器，也没有构建、提交或部署。行号对应本次基线。

## 1. 结论

**5.4.4 已经把“主动验证代理 QUIC，然后动态放行或优先 TCP”做成了实际功能，正常分支的核心设计成立。不能认定异常分支已经全部闭环：守卫失败、规则基线写失败和探针端口耗尽，会破坏它承诺的回退；错误分类及状态发布也有可复现缺口。**

对最常用的“手动 VLESS＋TCP＋Reality＋普通 `xtls-rprx-vision`＋QUIC/QUIC+Game”，新功能没有要求更换服务端 flow，也没有要求更换 Xray 或 Merlin 内核。建议保留单核心、双出站、回环 UDP 探针、仅控制 UDP443 的架构，优先修补控制面错误处理，再做 380 实机验收。

审计收尾收到设备时间 21:23:28 的 5.4.4 运行快照：本次请求开启自动探测，但自定义 JSON 被明确排除，未运行 H3 探针，详见第 9 节。审计期间工作区又出现外部追加修改；本文主体和全套回归对应上述提交，第 10 节单独记录后到改动，不能混为一次完整验收。

### 1.1 当前实际行为，不再混淆静态分支和主动探测

| 配置 | 5.4.4 实际行为 |
|---|---|
| 普通 Vision，自动选项关闭，QUIC 档 | 仍静态跳过 UDP443；跨模式 guard 拒绝应代理的 443，促应用改用 TCP；不主动验证远端 H3 |
| 普通 Vision，自动选项关闭，QUIC+有效 Game | 443 静态跳过并拒绝；有效非 443 Game 与黑名单 UDP 按模式/ACL 代理 |
| `-udp443`，自动选项关闭 | 保留固定 UDP443 代理能力；没有主动失败降级闭环 |
| 任一 Vision flow，自动选项开启，QUIC/QUIC+Game，符合手动节点条件 | TCP 保留原 flow；UDP 派生 `agentout-udp`；启动先优先 TCP，H3 成功才放行 443，失败触发动态降级 |
| 全量 UDP、自定义 JSON、非 VLESS/Vision、非 TCP 或不符合 TLS/Reality 条件 | 自动探测不适用，保留既有固定策略；不会因勾选开关就自动获得此功能 |

“两种 flow 都能参与”是用户显式开启新选项后的扩展行为；不能把它当成旧静态策略失效。自动选项默认关闭。

依据：[运行归一化](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:242)、[资格检查](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:56)、[界面说明](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:5612)。

## 2. 完整链路拆分

### 2.1 保存与启动

1. UI 保存 `ss_basic_quic_auto`，同步 UDP 档位仍单独保存。
2. 后台按节点快照归一化：仅手动 VLESS、TCP 非 HTTP header、TLS/Reality、两种 Vision flow，且档位 2/3，才设 `SS_QUIC_AUTO_ACTIVE=1`。
3. 自动模式把 `SS_VISION_NO_UDP443` 清零，允许构建 443 接管路径；固定普通 Vision 则维持提前排除 443。
4. 启动前候选预检继续保留。实际生成时从 23461–23470 选择两个空闲 UDP 端口。
5. 生成单个 Xray 配置，启动核心并检查 PID、启动时间、监听归属。探针端口也绑定 `127.0.0.1`。
6. 安装模式链、ACL、名单、TPROXY、策略路由；自动模式先加入 UDP443 `RETURN`，同时安装跨模式 filter guard。
7. 发布 generation、revision 与核心身份，启动后台探针，设置每五分钟 cron。启停/重建删除旧 owner 和状态；worker 提交前再次检查身份。

相关入口：[选择端口](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1360)、[发布 owner](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1992)、[cron](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2132)、[启动 worker](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3939)。

### 2.2 TCP 业务

```text
LAN IPv4 TCP
 → nat/PREROUTING
 → SSH / white_list 豁免、源主机与端口 ACL、目标模式判断
 → REDIRECT TCP3333 → in-redir
 → 默认 agentout（节点原 flow）
 → VLESS + Vision + Reality，外层 TCP
 → 服务端连接目标 TCP → 原路返回
```

新 routing 只按 UDP 入站标签选择 `agentout-udp`，没有改变 `in-redir` 和 `in-socks` 的默认出站。复制出站还沿用同一服务器、UUID、Reality 密钥及传输参数。

### 2.3 QUIC 已放行时的 LAN UDP

```text
LAN IPv4 UDP443
 → mangle/PREROUTING 的 br+ 入口
 → DNS53 豁免 / white_list / 源主机与端口 ACL / 模式目标判断
 → TPROXY UDP3333 + mark7
 → pref100 / table310 local route → 本机 INPUT
 → in-tproxy → inboundTag 路由 → agentout-udp
 → XUDP 封装于 VLESS + Vision + Reality 的 TCP 连接
 → 服务端发出 UDP → 网站/游戏 → 返回
```

这里只用裁剪核心已支持的 `inboundTag` 路由，没有依赖完整版的目标 IP/域名/端口分流、QUIC sniffing 或 Stats API。这适合现有 Source 二进制的能力边界。

### 2.4 QUIC 待测/降级时

```text
LAN IPv4 UDP443
 → 本插件 mangle 主链提前 RETURN，未接管
 → 正常转发路径的 filter/FORWARD 链首
 → SHADOWSOCKS_QUIC_GUARD
 → white_list / ACL / GFW、CHN、GLO、HOM 等目标范围
 → 仅拒绝应代理的 UDP443
 → 支持回退的应用重新发起 TCP → 原 TCP 代理链
```

新 guard 位于常见 ESTABLISHED 放行规则之前。稳态规则模型覆盖 NEW/ESTABLISHED，应代理流量均可拒绝，白名单仍放行；5.4.3 在非 CHN 模式跳过 443 后缺乏拒绝兜底的问题，在守卫成功安装的稳态路径已修。

TPROXY 已接管的包走 INPUT，后续核心拒绝或远端失败不会把原包退回 FORWARD。降级影响之后经过软件规则路径的包；`RETURN` 也不阻止其他插件后续再接管。REJECT 不可用时退为 DROP，仍阻断，但不能承诺浏览器立即切 TCP。

### 2.5 Game 与黑名单 UDP

QUIC+Game 的有效 Game 端口、黑名单的非 443 UDP 继续经过原模式和 ACL。动态修改只添加/删除 UDP443 `RETURN`，不会重启 Xray，也不会主动撤掉这些非 443 接管规则。

两个限制需要保留：Game 配置中若包含 443，仍受 QUIC gate 控制；UDP53 留给 DNS。UDP 游戏是否能在拒绝后改用 TCP，由游戏自身协议决定。`-udp443` 只放开 UDP443，对普通非 443 游戏端口通常不增加新的能力。

### 2.6 探针路径

```text
私有 ss-curl --http3-only
 → --connect-to 网站:443:127.0.0.1:探针端口（保留原 HTTPS 主机名/SNI）
 → in-quic-probe-1/2，UDP dokodemo-door
 → inboundTag 路由 → agentout-udp
 → 同一代理服务器 → Cloudflare trace / Google generate_204
 → H3 应答返回 curl
```

Cloudflare 成功要求 curl 返回 0、HTTP 200、HTTP version 3/3.0，且 body 有 `ip=`；失败才测 Google，要求 HTTP 204、H3。两个都失败后用当前 generation 所属 SOCKS 通道访问 Google HTTPS，作为 TCP 对照。TCP 对照通过原业务出站，不是公网直连测试。

这避开了 Source curl 的真实限制：`--http3-only` 不能直接叠加 SOCKS 代理。新方案的 UDP bridge 是必要接线，不是多余的一层。

依据：[配置与标签路由](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:215)、[H3 探测](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:110)、[TCP 对照](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:162)。

### 2.7 状态机、时效与开销

| 情况 | 当前策略 |
|---|---|
| 冷启动 | `pending/prefer_tcp`；首次 H3 成功即可放行 |
| 已放行，首次路径失败 | 默认等待 3 秒，再完整复核一轮 |
| 两轮失败 | 加回 443 RETURN，发布 `path_failed` 或 `node_down`，优先 TCP |
| 降级后第一次成功 | `recovering/prefer_tcp` |
| 降级后第二次连续成功 | `passed/quic_allowed` |
| 首轮为受识别的工具/证书错误 | 旧成功样本 600 秒内保留放行，过期则降级 |
| 旧 generation/revision、进程身份变化、重建中 | 停止工作/拒绝提交 |

默认每五分钟运行一次；降级后两次成功可能要约 5–10 分钟才恢复。路径故障若刚好发生在一轮成功后，可能到下一轮才发现，随后再用约 3 秒加第二轮检测时间确认。不是按每个客户端 QUIC 请求即时判断。

每个 H3 请求最多 5 秒，TCP 对照最多 5 秒，双轮最慢约 33 秒，另有进程检查和锁等待。成功时第一个 H3 目标就短路结束。600 秒 TTL 只在 worker 执行到相应分支时判断；cron 停止、worker 不再运行时，没有独立定时器自动撤销旧放行。

### 2.8 出口 IPv4 状态

私有 `ss-curl` 优先，系统 curl 作为回退；正常使用其内嵌 CA，指定覆盖或系统工具路径才使用外部 CA。仍做严格 TLS 验证，没有加入 `-k`。命名端点本地 DNS/connect/timeout 失败可改走 `--socks5-hostname`，保留双端点 IPv4 和地区一致性验证。

同 generation 内暂时失败可以沿用两次旧结果，第三次清空；身份不一致、两个端点 IP/地区不一致则立即失效。冷启动重试已实测。该改进能减少“代理正常但探测显示未确认”，不能据此倒推出此前所有报错都由 CA 过旧造成。

## 3. 已复现问题与修补优先级

### R1 / P1：QUIC guard 安装失败仍继续启用跳过策略

位置：[ssconfig.sh:2653](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2653)、[调用点:3288](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3288)。

触发：自动 QUIC 或普通 Vision 静态跳过已生效，guard 的任一关键规则/入口写入失败。函数清掉半套 guard，打印警告，却 `return 0`，主流程继续发布运行态；mangle 的 UDP443 RETURN 仍保留。

本轮实际运行当前 `initialize_runtime + apply_nat_rules`，只对 guard 规则注入 iptables 失败，再解释生成的包路径：GFW/全局/回国应代理的 UDP443 为 `mangle RETURN + filter RETURN`；CHN 下已有会话也可落入正常转发。这里证明插件没有阻断，并未进行 WAN 泄漏抓包。

建议：把“443 不接管”和“相应拒绝 guard 已验证就绪”作为同一策略事务。guard 失败必须影响最终策略/启动结果，不能只打印日志。worker 放行/降级时也要核对所依赖的 guard 和本地接管条件，不能仅验证 socket 与 mangle gate。

另一个同类分支是 chnroute 缺失时直接跳过 guard，不能据自动开关为 1 就声称回退防护可用。

### R2 / P2：规则基线保存失败会锁死后续 QUIC 降级

位置：[ss_quic_probe.sh:225](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:225)、[基线保存:243](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:243)。

完整原 worker、真实 PID/starttime/UDP socket 归属、模拟 curl/DBus/iptables 下的反例：

1. H3 成功，删除 443 RETURN。
2. 只让基线文件的原子替换失败；worker 仍发布 `passed/quic_allowed`，磁盘基线仍包含旧 RETURN。
3. 恢复文件替换能力，再令 H3 连续失败。
4. worker 把自身上次未落盘的变更误认为外部漂移，发布 `rule_drift_abort`，保持 `path_failed + quic_allowed`，不能加回 RETURN。

因此发现路径故障也无法执行预期的 TCP 优先，通常要重新 apply 才能恢复一致性。界面还会因 policy 为 allowed 显示“QUIC 已放行”，实际失败原因只在详情中。

建议：规则变更、基线保存和状态提交必须是一笔可回滚事务；任何一步失败恢复此前 gate，明确报告本地控制失败。缺失/空基线不能视为许可。当前另复现：基线缺失仍能放行；无需改变 gate 时跳过基线检查，即使实际 LAN 入口已被前置 RETURN 遮挡，也可继续报告 H3 passed。

### R3 / P2：探针端口耗尽后没有恢复普通 Vision 的静态保护

位置：[ss_choose_quic_probe_ports:1378](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1378)、[调用:1391](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:1391)。

触发：普通 Vision、自动 QUIC 开启，但 23461–23470 中不足两个空闲 UDP 端口。此前归一化为自动模式时已经清除 `SS_VISION_NO_UDP443`；失败分支只把 AUTO 改为 0，没有重新归一化 flow 能力和 mangle 档位。

当前原函数反例得到 `AUTO=0 / VISION=0 / mangle=1 / guard=0`：生成器不再派生 UDP 出站，443 却仍 TPROXY 到原普通 Vision，最终由核心拒绝，重新形成等待超时的路径。日志称“回退为固定 UDP 策略”并不准确。

建议：失败后统一重算静态策略，或明确终止候选并保留旧实例；不能只翻转 AUTO 标志。`-udp443` 原节点可维持其固定策略，这个反例主要影响普通 Vision。

### R4 / P2：错误分类与确认轮处理不一致，造成误降级

位置：[错误分类:151](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:151)、[轮次归类:179](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:179)、[确认轮:311](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_quic_probe.sh:311)。

两组独立验证一致：

- 距上次 H3 成功只有 10 秒、TTL 为 600 秒。首轮路径超时且 TCP 正常；确认轮两个目标均报 curl 60。当前完整 worker 仍计为 `fail=2`，加 RETURN，发布 `probe_error/prefer_tcp`。而同一证书错误若发生在首轮，600 秒内会保留 `quic_allowed`。
- HTTP 403（curl 22）直接归 `path_failed`；HTTP 302 虽先标成 `site_error`，随后也被轮次函数覆盖成 `path_failed`；curl 77 本地 CA 文件问题同样被当路径失败。

站点返回 HTTP 错误不等于 QUIC 传输不可用。两站同时受策略限制或响应变化，就会误触发全局 443 降级。

建议：首轮与确认轮使用同一个分类/状态转换函数；区分传输失败、已完成 H3 但站点业务响应不符、本地工具/证书问题、节点 TCP 同时失效。只有满足定义的路径失败才增加路径失败计数。

### R5 / P2：出口报告与 meta 分开发布，写失败会破坏失败次数上限

位置：[读取计数:224](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:224)、[忽略写失败:260](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_exit_ip.sh:260)、[UI 同代判定:1351](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/webs/Main_Ss_Content.asp:1351)。

完整原 worker 先成功，再只让 meta 的 DBus 写失败：连续五次证书错误后，report 仍是旧 IP，meta 仍为 `dual:ok / fg_fail=0`，每次退出码为 0。“第三次清空”因计数无法前进而失效。

即使没有写失败，report 写完、meta 尚未写入时，无锁 UI 读取也可看到“新 IP＋旧错误原因”；只比较 generation 无法识别同代不同次采样。已用暂停发布的双进程实验复现。

建议：地址、原因、失败计数和样本序号合并发布，或加入可校验提交标记；失败写不能当成功。QUIC 的 policy/state/meta 也分三次写，采用统一样本结构可同时减少展示撕裂，但本轮没有把它扩大成未验证的路由故障。

### R6 / P2，旧问题：DNS 旧 worker 仍能覆盖停止状态

位置：[ss_dns.sh:237](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_dns.sh:237)。该文件相对 5.4.3 未变。

本轮重跑当前原 `disable_ss` 和两个独立进程：旧 verifier 通过最后身份检查后暂停；stop 清 generation、写 off；旧 verifier 恢复，又写 ready 或 degraded。两条分支都复现。影响诊断状态，未观察到它重启核心或恢复规则。

建议查询在锁外，最终发布短锁内重新验证身份；stop/rebuild 用同一发布协议。诊断页仍吞掉 recheck 失败后读取旧 DBus 状态，应显示本次复测究竟执行、跳过还是失败。

## 4. 仍需保留的边界与旧问题

### 4.1 重启/切节点并不具备全过程无直连窗口保证

当前 start 仍先 [kill_process:3808](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3808)，再 [flush_nat:3847](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3847)；flush 会 [删除新 guard:2350](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2350) 及相关名单，后续重新安装规则时才加回 guard。

因此新 guard 解决稳态跳过 443 的兜底，不等于重建全过程都受保护。核心已停但旧 TPROXY 尚存时可丢包；旧规则和 guard 清完、新规则未挂好时，插件没有持续阻断。DBus rebuilding token 保护状态写入，不是包过滤规则。

本轮额外用实际 `flush_nat keep_chnroute` 与重新 apply 的隔离规则模型确认：全局自动模式稳态是 `mangle RETURN / filter REJECT`；flush 后、重建前变为两者 RETURN；重建后恢复 REJECT。没有测量窗口时长或进行 WAN 抓包。

如果产品要求启用状态下切节点也不出现直连窗口，应明确设计独立的过渡期 guard 和名单生命周期。用户主动关闭插件后恢复正常直连则是另一种预期，不能混为一谈。

### 4.2 `curl -4` 不等于服务端必定走 IPv4

新 bridge 的固定目标是 `www.cloudflare.com` / `www.google.com` 域名。[配置:250](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:250) 没有固定远端 IPv4。

本轮实际 ARM ss-curl `-4 --http3-only` → 实际 Xray → 本机 TLS recorder 捕获到 XUDP 目的仍是域名；`-4` 只约束 curl 到 127.0.0.1 的本地连接，服务器可能选择 AAAA。与此同时，LAN IPv4 透明 UDP 通常把原目标 IP 交给服务端。

所以样本证明的是“这个节点到这两个域名的 H3 能力”，不能严格代表 IPv4 的目标路径。若要把它标为 IPv4 QUIC 健康，应控制 bridge 的 IPv4 目标、保留原 HTTPS SNI，并处理地址刷新；否则文案明确样本范围即可。即便固定 IPv4，两个样本也不等于全部网站健康。

### 4.3 旧 5.4.3 问题的状态

| 旧问题 | 5.4.4 复核 |
|---|---|
| 普通 Vision 非 CHN 模式跳过 443 后无 guard | 稳态正常安装已修；R1 与过渡期仍需处理 |
| 普通 Vision QUIC-only / 无效 Game 整体关闭 mangle，丢黑名单非 443 UDP | 自动模式开启时保留；关闭自动模式仍存在。当前原规则复现黑名单 UDP27015 在全局模式被放回正常转发 |
| 自定义 JSON fragment/freedom 在前，识别后续 VLESS 却默认直连 | custom 序列化和识别相关函数未修；本轮静态复核仍保留数组顺序并丢弃顶层 routing。前轮真实核心反例见 5.4.3 报告，本轮未重跑该网络实验；手动节点不触发 |
| active_node 只用节点 ID，识别不了同 ID 的新配置应用失败 | UI 当前仍只比较 ID。属于旧状态表达缺口，本轮没有重跑旧 UI 反例 |
| DNS 最终 guard→发布竞态 | 本轮重新复现，见 R6 |

自动选项关闭、手动 `-udp443`、本地 TPROXY 模块/能力失败时，GFW/全局/回国仍可能放回系统路由，CHN 依赖旧 guard。四个当前原函数场景复现这一既有降级边界；它不表示正常运行时一次远端 UDP 超时会自动直连。

### 4.4 CA 与界面的小问题

实际 `ss-curl --dump-ca-embed` 导出 147 张根证书，头部日期 2024-07-02；外部 fallback 文件含 23 张。可以称内嵌可信根，不能称截至本次日期最新 CA。

当前把所有 curl 60 解释为“CA 根证书缺失或过旧”过于具体。真实本地 TLS 正反实验中，已信任证书但主机名不匹配也返回 60。建议改为“证书验证失败”，必要时保留脱敏后的细因。该问题不影响严格校验本身。

缓存地址仍显示 ready，复测失败只在 tooltip 说明；缺少最后成功时间和独立过期策略。README 构建示例还留有 5.4.2 产物路径。均可后续整理，不应排在回退事务之前。

## 5. Source 对照与 Merlin 380 适配判断

本地 Source 插件版本为 4.38.3，不能称上游最新版本。它提供原同步 UDP、TPROXY 和组件来源，没有当前这套主动 H3→双出站→gate 状态机可直接搬用。

| 环节 | Source 原项目 | 当前 5.4.4 |
|---|---|---|
| UDP 规则 | 旧同步/游戏模式，主要使用当前模式和非 chnroute 分流 | 多模式链、ACL、档位、黑白名单、路由冲突与监听归属检查 |
| 主动 QUIC | 无本次动态控制链 | H3 两目标、TCP 对照、迟滞、规则基线、动态 443 gate |
| flow | 使用节点原配置 | 默认保留；显式开启自动后增加 UDP 专用客户端 flow |
| HTTP 工具 | curl 8.10.1 ARM 归档 | 同一文件以私有 `ss-curl` 打包，不替换固件 curl |
| 核心 | 定制裁剪版 Xray 26.6.1 | 与本地 Source 对应二进制相同，没有本次换核 |

来源依据：[Source 旧 UDP](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2679)、[裁剪说明](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/readme.md:10)、[本次 binary manifest](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/binaries.list:21)。

Xray SHA-256：`7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`。ss-curl SHA-256：`f83d78b2ae2b49470c0bd30d87407ca200cfb32dc915ef2d4fbae3a434d509a1`。构建工具 verify 对 26 个组件通过来源/manifest 校验。

关于协议与核心的四点结论：

1. `xtls-rprx-vision-udp443` 是客户端许可后缀。官方固定版本客户端逻辑允许 443 后会把 flow 还原为普通 Vision 发给服务端；本轮实际 XUDP 捕获也仍为普通 flow、command3。服务端账号保持普通 Vision。
2. 允许不安全的 Source 定制与 Reality/QUIC gate 是不同问题。新私有 curl 的 HTTPS 证书验证也不由 Xray 的 allowInsecure 控制，不应通过全局关验证来修探针。
3. 当前包能承载回环 UDP dokodemo 和按 inboundTag 分出站，不需要新版 nftables/eBPF，也没有启动第二个常驻 Xray。
4. 保留现有 TPROXY socket owner、RPDB 冲突检查和状态诊断；不能因 H3 探针成功就省略这些本地链路检查。回环探针绕过了 LAN TPROXY/mark/table310，因此远端可用与 LAN 接管健康必须分开验证。

普通 Vision 的非 443 UDP 本来就可用；QUIC 被承载在外层 TCP 内，丢包时仍受 TCP 重传和队头阻塞影响。不能从 H3 握手成功推出游戏更低延迟或比 HTTP/2 更快。

本地 Source 没有提供与 dirty 二进制一一对应的完整 Go 源码和补丁；官方 v26.6.1 只能用来解释机制，不能冒充本包完整源码。固定上游参考：[outbound.go:250](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L250)。

## 6. 本轮验证和证据强度

### 6.1 现有回归

- Python 全套：312 项，309 通过、2 跳过、1 报错。报错为 AnyTLS TLS 测试在本机 NAT listener 连接时 `ConnectionRefusedError`，发生在 TLS 断言前。
- 随后原 AnyTLS TLS 文件单独复跑：4/4 通过。该测试只等待 SOCKS listener，随后立即连 NAT listener，存在启动时序敏感性；本轮没有修改测试，也没有把首次全套报错改写成全绿。
- 两个跳过项均为隔离 network namespace 的 AnyTLS forwarding 实验，不能算通过。
- 三套 Node UI 检查通过；完整保存/UI 用例 81 项，其中包括 5.4.4 toggle、服务端 flow 文案和 generation 过滤。
- `tools/build_package.py verify`：26 个二进制来源/manifest 验证通过；没有执行 build 或 sync。
- 本次变更 shell 文件 `bash -n` 通过。一次跨 PowerShell/WSL 引号传递错误未执行有效检查，改用不含变量展开的命令后成功；语法检查不替代 BusyBox/380 实机兼容性验收。

### 6.2 独立复核，覆盖现有测试未断言的错误分支

- 33 个当前原规则场景：正常模式/档位矩阵、NEW/ESTABLISHED、名单，以及 guard 失败、端口不足等。
- 当前完整 QUIC worker：规则基线写失败、缺失基线、同 policy 不检查漂移、持锁等待期间 generation 改变。
- 当前完整 QUIC worker：首轮 path_failed＋确认轮 CA 错误，TTL 内被降级；另外抽取原函数做第二份独立交叉检查。
- 当前完整出口 worker：meta 写失败导致五次失败仍缓存、report/meta 撕裂窗口、冷启动重试。
- 当前 DNS verifier＋原 disable_ss：ready/degraded 两种晚写覆盖停止状态。
- 实际 ARM 工具/QEMU：生成的自动双出站配置通过核心校验；UDP bridge 经本地 echo 双向往返，回包源为正确 bridge 地址；真实 ss-curl H3 Initial 经 Xray/XUDP 到 TLS recorder，目的类型仍是域名。
- 实际 ARM ss-curl＋实际 ARM Xray UDP bridge/freedom＋本地 HTTP/3 服务：得到完整 `200 3` 和 `204 3`，body、authority/path 正确，服务端 ALPN 为 h3。仅增加本地测试 CA 参数；证明桥接和 H3 协议的完整双向能力，未把本地 freedom 当成真实 Reality 服务端验证。
- 实际 ARM ss-curl＋本机 TLS：未信任证书拒绝、显式信任通过、受信任但主机名错误仍拒绝；内嵌 CA 内容实际导出核对。

这些反例使用 TEMP、模拟 DBus/iptables/curl，或真实 localhost 服务。防火墙包路径由规则解释器验证，没有改 WSL/Windows/路由器防火墙。QEMU 用户态使用宿主内核，不证明 Linux 2.6.36.4 TPROXY 行为、路由器资源消耗或实际 Reality 服务端往返。

### 6.3 实机验收仍缺少的证据

需要当前 5.4.4 的配置/owner/状态/规则快照，以及普通 Vision 自动开关关闭/开启、后缀 flow 自动开启的对照。至少应确认：H3 实际成功后 gate 消失、阻断服务端 UDP443 后 gate 恢复、TCP 继续、非 443 Game 继续、停止/快速切节点无旧提交、外部规则变化不被基线“洗白”。

另测长期 RSS/CPU、探针高延迟与弱网行为、REJECT 不可用时 DROP、端口占用和 tmp/DBus 写失败。此处是后续验收项，本轮没有宣称已完成。

## 7. 建议修补顺序

1. **先闭合回退事务**：guard 安装/校验、443 gate、基线文件、最终状态一起成功或回滚；失败时明确降级/保留旧实例。
2. **统一策略归一化与错误分类**：端口不足回到正确固定 flow；确认轮与首轮使用同一状态转换；区分站点错误、CA/工具错误和路径失败。
3. **补齐状态与生命周期一致性**：DNS 最终发布锁、出口原子样本、QUIC 同代序号/真实控制失败状态，明确重建时的包过滤策略。
4. **再优化探针质量与负载**：明确域名样本与 IPv4 的区别、成功时间/TTL、按需缩短恢复间隔；不要先加更多高频探测、复杂域名规则或另一个核心。

对常用普通 Vision 的建议仍是：静态跳过与主动探测都可以保留为明确选项。5.4.4 的新增结构值得保留；完成上述异常处理与 380 实机验证后，再把自动模式视为长期稳定方案。

## 8. 可复查证据

本轮 TEMP 根目录：[merlin544-review](/C:/Users/Zen/AppData/Local/Temp/merlin544-review)。

| 内容 | 文件 |
|---|---|
| 开始时 158 个 tracked 文件 SHA-256 | [baseline.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/baseline.json) |
| 完整 Python 回归 | [regression.log](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/regression.log) |
| AnyTLS 原文件单独复跑 | [anytls-rerun.log](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/anytls-rerun.log) |
| 规则与故障场景 | [rules-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/udp/rules-results.json) |
| gate/基线事务反例 | [worker-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/udp/worker-results.json) |
| 确认轮完整 worker 反例 | [confirmation-error-result.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/confirmation-error-result.json) |
| 错误分类独立交叉检查 | [classification-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/xray/classification-results.json) |
| 实际 ARM bridge / XUDP | [bridge-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/xray/bridge-results.json) |
| 实际 ARM 完整 H3 往返 | [h3-roundtrip-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/xray/h3-roundtrip-results.json) |
| 生命周期规则阶段 | [lifecycle-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/udp/lifecycle-results.json) |
| 固定后缀 flow 的内核失败边界 | [fixed-udp443-kernel-failure.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/udp/fixed-udp443-kernel-failure.json) |
| 出口计数写失败 | [meta-write-failure.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/exit-dns/meta-write-failure.json) |
| 出口发布与重试 | [publication-and-retry.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/exit-dns/publication-and-retry.json) |
| DNS 晚写 | [results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/exit-dns/results.json) |
| 实际 ARM 证书校验 | [CA results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/exit-dns/ca/results.json) |

本文不包含节点密钥、服务器凭据或用户真实出口地址。

## 9. 增补：21:23:28 实机日志如何解释

来源：[用户补充日志](</C:/Users/Zen/.codex/attachments/439832f3-f575-4c12-8d72-951db34b053a/Pasted text.txt>)。时间按设备原文记录，不换算为审计机器时区。

**这次是“请求开启，但自定义 JSON 不适用”，不是“H3 失败后自动回退”。**

| 实机证据 | 含义 |
|---|---|
| 21:22:43：自定义 Xray JSON 暂不自动改写双出站 | 命中正式 5.4.4 的能力排除条件 |
| `policy=unavailable / state=unsupported / reason=custom_json` | 自动控制器未启用，尚未进入网络探测阶段 |
| `ss_runtime_udp_state=degraded_node` | 普通 Vision＋仅 QUIC 被静态降级 |
| 没有 `/tmp/ss_quic_probe.owner` | 没有本次探针桥归属 |
| UDP3333 没监听、无 `ss_udp_core.owner`、无 mangle 插件链 | 与仅 QUIC 静态关闭 UDP 接管一致，不是已接管后断流 |
| 普通 Vision、Reality、Mux off，Xray PID 12615 | 当前运行 TCP 节点的配置摘要与日志一致 |
| 新 QUIC guard 已安装并分派至 CHN | 静态跳过 443 后已有拒绝兜底；快照主链计数为 0，不等于已实测浏览器回退 |

实机此刻的路径为：应代理 UDP443 不进 Xray → filter guard 拒绝 → 由支持回退的应用另发 TCP → Xray Reality。不是先试 QUIC、失败再回退，也没有证据显示服务器拒绝 QUIC。

### 9.1 R7 / P2：诊断把实际请求开启的开关打印成 0

正式 HEAD 的 `diagnostic_report` 配置导入列表漏了 `ss_basic_quic_auto`，但 [原显示位置](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_proc_status.sh:505) 使用 `${ss_basic_quic_auto:-0}`。新诊断 shell 没继承变量时，会用默认值 0。

最小执行原 `diagnostic_report`＋原显示片段：DBus=1，输出仍为 0。相反，正式后端只有开关=1 才进入 `custom_json` 原因分支，和用户的“已经开启”一致。不能据诊断中的 0 要求用户反复勾选。

收尾时外部工作区已经改为直接 `dbus get ss_basic_quic_auto`；同一反例显示 1。该显示问题在这份未提交修改中有针对性修补，但不能推定路由器已安装它。证据：[diag-quic-switch-results.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/exit-dns/diag-quic-switch-results.json)。

### 9.2 ss-curl“已安装”与实际使用 curl 可以同时成立

本次出口 meta 为 `tool=curl / cn=bilibili:ok / fg=dual:ok / fg_fail=0`。这证明本次记录的出口探测成功，并且工具选择记录是 curl；不能把它算成私有 ss-curl 在实机上的成功验收。

诊断“ss-curl 已安装”只检查文件可执行；正式 `select_curl` 还要求 `command -v ss-curl` 得到路径以及 `--version` 执行成功。查找失败、环境差异或工具启动失败都可能使它退回 curl。附件没有对应 stderr，尚不能确定唯一原因。

外部正在将 `command -v` 替换为兼容 PATH 遍历，方向针对老 ash 的能力探测；文件注释所称 BusyBox 限制仍需以设备实际 shell 命令结果确认，不能仅根据注释定案。

### 9.3 当前稳定性观察

TCP REDIRECT 有命中，DNS 状态 ready，两个出口探测均成功；Xray RSS 25020 kB，约 24.4 MiB，conntrack 928/300000，单份快照看不出内存或连接表压力。启动日志记录 `GOMEMLIMIT=80MiB / GOGC=50`；前者是 Go 的软内存目标，不是进程 RSS 上限。

Xray error 日志为空不能证明 QUIC 成功：本次没有 UDP 接管，普通 Vision 的拒绝日志本来也不在 error 级。CTF 模块加载也不能证明此会话绕过规则。

日志显示 21:22:47 清规则，21:23:00 开始写 NAT，21:23:03 报新 guard 就绪。这佐证重建不是原子完成；没有逐命令抓包，不能把两个时间戳差值直接当成精确泄漏时长。

### 9.4 对用户使用方式的实际建议

正式 5.4.4 若继续使用这份自定义 JSON，勾选自动探测不会启用新链路。需要符合现有资格的手动 VLESS/Reality/Vision 配置，或等待自定义配置支持完成并验证。不能简单去掉 JSON 开关而不迁移原节点参数、出站依赖及特殊设置。

若保留 custom 并仅把客户端 flow 改为 `-udp443`，可进入原固定 UDP443 路径，但正式版本仍不会因此获得自动 H3 探测和失败回退。这两件事应分开选择。

## 10. 审计期间的外部修改与验收范围

审计开始时 HEAD `311799e`、工作区干净，并记录了 158 个 tracked 文件哈希。收尾时另一个写入方开始追加 shell 命令发现兼容、自定义 JSON 自动 QUIC 支持及诊断/UI 修改；本审计没有产生或覆盖这些程序修改。

因此本文不能声称“收尾整个工作区 158 文件均未变”。完整回归和 R1–R6 的主要反例对应审计基线；后到修改仅对明确指出的分支做补充检查。版本文件仍叫 5.4.4，版本号相同不代表代码快照相同。

其中直接读取 DBus 的开关显示修补已有最小正反验证；新自定义双出站、调用接线和兼容 helper 需要按最终完整快照验收，不能拿先前手动配置的通过结果覆盖。主报告列出的 guard 失败、规则基线事务、错误分类及 DNS 发布问题，也不能因加入 custom 支持就推定自动消失。

文件哈希比较记录：[final-file-comparison.json](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/final-file-comparison.json)。比较时已有 13 个 tracked 文件由外部改变；本文是本审计唯一新增的仓库文件，其余实验和记录在 TEMP。

### 10.1 后到 custom 支持的冻结快照检查

对追加的 `ss_xray_config.sh` 固定快照进行独立验证，SHA-256 为 `D8A4AD10DA43DE8B6331B8209AFC024D11EE7504E37E837CCCA9104F3EF5A0C1`，收尾复查当前文件仍与此相同。此时后台已有 custom 资格判断和生成器调用接线；它不同于第 9 节实机日志所运行的代码。

9 个 TEMP 用例使用包内真实 ARM jq 1.5 和 Xray：单主出站及旧 `outbound` 单对象格式正常；已有 `agentout-udp` tag 冲突和普通 freedom-first 被拒绝；新增 jq `all(.[]; …)` 语法兼容。多主出站只派生第一个，不代表自动选择或均衡；多 users/vnext 被资格函数接受，但实际核心预检会拒绝，未认定为运行中随机切换。

**W1 / P1，自定义配置限定：fragment-first 仍被接受，TCP 默认出站与 H3 探针不一致。**

[新资格判断:75](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:75) 和 [生成器:293](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:293) 跳过 `fragment` 选后面的 VLESS；[303 行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:303) 仍保留原数组顺序。反例 `freedom(tag=fragment), vless(tag=proxy)` 通过核心预检；实际 TCP 本地 echo 成功，日志明确 `[in-redir >> fragment]`，UDP/H3 则显式路由到 `agentout-udp`。

这是旧默认出站问题被新自动功能纳入支持范围。应要求实际默认出站本身合格，或建立明确、一致的默认路由契约。不能通过跳过 tag 名称证明 TCP/UDP 都在同一代理节点。该反例不证明用户本次自定义 JSON 恰好有此排序；附件没有提供完整 outbounds。

**W2 / P2，自定义配置限定：复制开启的 Mux，可让派生 UDP443 被本机拒绝。**

新 custom 资格判断未限制 Mux，[303 行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:303) 把原 `mux.enabled=true` 原样复制到 UDP 出站。默认 Mux UDP443 策略下，生成配置通过 `-test`，但给本机探测入站发送 UDP443，实际 ARM 核心打印 `XUDP rejected UDP/443 traffic`。

应明确派生出站的 Mux 契约，或在不兼容时拒绝自动功能，不能把本地配置拒绝最终显示为远端 QUIC 不通。用户这次快照为 Mux off，不触发该反例；也不能扩大为所有显式配置过 Mux UDP443 策略的 JSON 都必然失败。

证据：[冻结生成器](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/custom/ss_xray_config.snapshot.sh)、[9 项配置检查](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/custom/custom-results.json)、[实际核心运行结果](/C:/Users/Zen/AppData/Local/Temp/merlin544-review/custom/custom-runtime-results.json)。实际运行只使用 localhost，未访问用户节点。此增补不是对持续修改中的整个工作区的全套验收。
