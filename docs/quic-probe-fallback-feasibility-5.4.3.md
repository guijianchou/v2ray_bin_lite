# 5.4.3：QUIC 优先探测、失败回退的可行性报告

> 日期：2026-12-03，America/Los_Angeles。范围：当前项目、Source原项目、实际ARM Xray二进制、Source提供的ARM curl、官方固定版本源码，以及TEMP隔离验证。只审计和编写报告；没有修改程序、配置、测试、二进制或路由器。文中的新架构均为方案，尚未实现。

> 需求澄清：已提交的5.4.3原本就具备Flow能力分支：普通Vision跳过UDP443，`-udp443`才在这两种Vision配置中进入443代理路径；QUIC+Game可继续代理非443。用户指出的这条链路已经存在，不应描述为缺少整个QUIC分流功能。原版缺少的是远端QUIC往返探测及依据检测结果切换策略。如果保持用户现有Flow选择，增量范围可以仅为`-udp443`补健康检测/失败降级；本文“普通Vision也派生UDP能力出站”属于额外增强选项，不是必要前置。

> 工作区变化说明：后续澄清时发现外部正在写入未提交改动，新增`ss_quic_probe.sh`、HTTP3 curl及`ss_basic_quic_auto`等接线。本报告的“尚未实现”和130文件未变化结论对应出报告时的HEAD基线，不适用于这批后到改动。初步只读核对显示新自动开关默认关闭；开启后可让普通Vision和`-udp443`均使用派生UDP出站。该批实现尚未经本报告完整验收，不能据源码存在推定已部署或实机可用。本轮助手仍未修改程序。

## 1. 结论与需求解释

**有条件可行，推荐做成“同节点 UDP443 专用能力＋主动 HTTP/3 探测＋仅控制 UDP443 的防火墙开关”。当前核心已有实现它所需的主要协议能力，不必先换内核或修改 Xray。它属于跨配置生成、探测、规则、生命周期和UI的完整功能，不能只加一个检测命令。**

本文把用户的 `xtls-rprx-vision-` 按常用的普通 `xtls-rprx-vision` 理解；优先探测指通过所选代理节点进行探测，不额外尝试公网直连。范围先限定IPv4、手动配置的VLESS＋TCP＋Reality节点、“仅QUIC”或“QUIC+Game”。这里TCP对应核心RAW传输语义，不表示当前表单支持直接填写raw。

需要明确的四个边界：

1. 普通Vision原出站明确拒绝UDP443。保持它完全不变并反复探测，不可能探测成支持UDP443。若要两种用户flow都参与QUIC优先，需要明确引入同节点的UDP能力出站，客户端flow用 `xtls-rprx-vision-udp443`；TCP原flow保留。
2. **`-udp443`是客户端允许UDP443的选项。服务端账号仍用普通 `xtls-rprx-vision`。** 这纠正此前“服务端也应填写后缀”的表述；当前项目UI及日志中的相关文案也需要纠正。
3. Xray不将QUIC请求翻译成HTTP/2或TCP请求。可实现的“回退”是停止接管相应UDP443并快速拒绝后续包，让支持回退的应用自行发起新的TCP连接；这些TCP连接始终走原来的Xray TCP路径。
4. 一个或两个探测站成功，只能证明该节点当时到这些目标的QUIC能力。现有裁剪核心无法据此逐个判定所有客户端、所有站点、所有游戏的业务成功，也不能保证某个失败QUIC会话无缝迁移。

| 用户期望 | 可行性 | 条件 |
|---|---|---|
| `-udp443`节点先测代理QUIC，成功放行，失败优先TCP | 可行，待完整端到端和实机验收 | 增加HTTP/3探针、规则开关及状态机 |
| 普通Vision节点也先使用同节点代理QUIC | 有条件可行 | UDP内部使用允许443的客户端出站，产品需明示此行为 |
| 普通Vision原出站不变，先测UDP443再等它成功 | 不可行 | 核心本地固定拒绝，与服务器临时网络状况无关 |
| QUIC失败后“重新交给原 `-udp443`出站”就能恢复 | 不能作为独立传输兜底 | 新连接可能在瞬时故障恢复后成功，但同节点同协议并未提供另一种UDP能力或TCP业务回退 |
| QUIC包或游戏UDP包自动转换成TCP业务 | 不可行 | 应用层协议不同，需要应用提供备用实现 |
| 每个网站失败后独立自动回退、其他站点完全不受影响 | 当前轻量方案不能保证 | 需要更细的目标/会话观测和缓存，复杂度与负载显著增加 |

## 2. 基线和证据强度

| 对象 | 本次核对结果 |
|---|---|
| 当前项目 | 5.4.3，HEAD `7015fc2a04d9a61d949ab227bf6bad36bd4c2483` |
| Source原插件 | 本地 `Source/v2ray_bin-main/shadowsocks`，4.38.3；不代表上游最新状态 |
| 实际核心 | `Xray 26.6.1 / 7680237-dirty / go1.26.4 linux/arm` |
| 三份核心 | 当前包、Source插件包、Source v26.6.1归档，SHA-256均为 `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| Source核心源码 | 找到ARM二进制及裁剪说明，未找到对应dirty构建完整Go源码/补丁 |
| 官方机制对照 | Xray v26.6.1，固定commit `94ffd50060f1cfd5d7482ec90a23a92bdefdff68` |
| 目标设备 | 用户实际Merlin 380／Linux 2.6.36.4／R7000环境 |
| 本轮执行环境 | Windows＋WSL＋qemu-arm用户态，本机环回模拟服务 |
| 未完成的验证 | 真实Reality服务器、HTTP/3双向成功、路由器内核TPROXY、性能、客户端回退时间 |

[Source裁剪说明:10](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/readme.md:10)明确从v26.5.9开始修改、裁剪Xray。官方源码用于解释机制，实际包用于验证已有能力，不能把官方源码冒充本包完整源码。

前一轮详细审计：[review-5.4.3.md](/C:/Users/Zen/Repos/Codings/Merlin/docs/review-5.4.3.md)。本报告不撤销其中已验证的F01/F02/F03等问题，新设计必须同时避开这些边界。

## 3. 协议层：普通Vision、后缀和TCP回退

### 3.1 `-udp443`在哪里生效

官方 [outbound.go:250](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L250) 对客户端后缀执行两件事：允许UDP443；把发送的Flow还原成普通 `xtls-rprx-vision`。普通Vision遇到UDP443则在 [260行](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L260) 返回拒绝。

服务端 [全局flow解析](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/vless.go#L50)、[用户flow解析](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/vless.go#L72)仅接受空值或普通Vision；[客户端解析](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/vless.go#L326)接受两种。服务端还必须实际允许UDP出站及UDP443，账号限额、远端防火墙和出口策略也会影响成功。

因此，候选配置关系是：

```text
客户端TCP出站：用户原flow（普通Vision或-udp443）
客户端UDP出站：xtls-rprx-vision-udp443
服务端账号：xtls-rprx-vision
服务器/UUID/Reality公钥/shortId/serverName/fingerprint：沿用同一节点
```

### 3.2 实际包的局部正反结果

使用本机TLS1.3模拟接收端，抓取解密后的VLESS请求头；没有向文档目标地址建立真实远端业务：

| 客户端请求 | 观察结果 |
|---|---|
| 普通Vision → UDP443 | 已完成TLS连接，但没有VLESS请求载荷；明确日志 `XTLS rejected UDP/443 traffic` |
| 普通Vision → UDP7777 | 发送普通Vision flow，command=3 |
| `-udp443` → UDP443 | 发送的flow仍为普通Vision，command=3 |
| 双出站，UDP入站标签→UDP出站 | 实际命中指定UDP出站，command=3 |
| 双出站，TCP原入口 | 仍走原默认出站，command=1 |

这也说明“退回普通Vision让核心拒绝”不是低成本的最优回退：其拒绝位置在连接服务器之后、发送VLESS请求头之前，可能已经消耗一次TCP/TLS或Reality握手。原包不会被退回iptables重走一次。

### 3.3 三种UDP/TCP不能混淆

```text
客户端应用：QUIC／HTTP3，UDP
路由器至代理服务器：VLESS＋Vision＋Reality，外层TCP
代理服务器至网站：还原后的QUIC，UDP
```

QUIC可以被代理，但外层仍是TCP，存在TCP丢包重传带来的队头阻塞。握手可用不意味着必然比HTTP/2快，更不意味着所有游戏延迟改善。

允许的Vision UDP通常使用XUDP封装，内部command=3。该行为在本轮 `mux.enabled=false` 时仍存在；它与UI的Mux开关不同。不要为做QUIC探测顺带开启Mux、`xudpConcurrency`、`xudpProxyUDP443`，否则引入另一组复用和拒绝策略。依据：[UDP封装:315](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L315)、[复用管理:122](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/app/proxyman/outbound/handler.go#L122)。

## 4. 当前项目和Source的现状差别

| 环节 | Source原项目 | 当前5.4.3 | 新功能需补 |
|---|---|---|---|
| UDP档位 | 原同步开关及游戏模式 | 仅QUIC、QUIC+Game、全量等归一化 | 自动策略和用户请求档位分开 |
| Vision443 | 没有当前精细的前置规避 | 普通Vision提前跳过；仅QUIC时关闭整个mangle | 保留UDP入口，独立决定443开关 |
| 模式规则 | 只建主模式UDP链、主要按非chnroute接管 | 五种模式链、源/端口ACL、名单优先级 | 动态规则与所有模式的拒绝边界一致 |
| 路由/监听 | 直接写mark/table，检查较弱 | pref100、mark7、table310冲突检查、PID/socket归属 | 新探针入口归属、状态切换后完整性检查 |
| 透明入站 | 合并或较旧的入站组织 | 独立TCP redirect与UDP tproxy | 按inboundTag选择UDP能力出站 |
| UDP状态 | speederv1/v2、udp2raw进程状态为主 | 本地规则、路由、监听和TPROXY增量 | 真正远端QUIC响应与样本时效 |
| 失败回退 | 没有主动QUIC往返→动态回退闭环 | 普通Vision按配置预先跳过；CHN guard拒绝 | 跨模式早期443 guard＋状态机 |

Source依据：[同步入口:34](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:34)、[旧UDP规则:2679](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh:2679)、[旧状态脚本:10](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/shadowsocks/scripts/ss_udp_status.sh:10)。Source没有可直接搬回的“QUIC失败再回退”实现。

当前依据：[归一化:249](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:249)、[透明入站:215](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:215)、[规则入口:3040](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3040)、[运行探针:156](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:156)。

## 5. 当前每条数据链到底经过哪里

### 5.1 TCP业务主链

LAN TCP → nat/PREROUTING → SSH及white_list豁免 → 源主机/端口ACL → GFW/CHN/GLO/HOM目标判断 → REDIRECT TCP3333 → `in-redir` → 原业务出站 → VLESS/TCP/Reality服务器 → 目标TCP服务 → 返回应用。

自动QUIC策略不需要修改这一链的flow、监听或DNS设置。用户切换整节点仍按既有生命周期重新应用；单次QUIC健康变化不应重启Xray或dnsmasq。

### 5.2 UDP接管主链

LAN IPv4 UDP → `br+`的mangle/PREROUTING档位入口 → UDP53留给DNS → white_list → 源地址/端口ACL → 所选模式目标集合 → TPROXY UDP3333、mark0x07 → pref100/table310的local route → 本地INPUT → 当前Xray透明UDP socket → UDP出站 → 服务端还原UDP → 网站/游戏 → 反向封装 → Xray按原目的向LAN返回。

**TPROXY成功后包走本地INPUT，不再经过FORWARD。** 随后Xray拒绝、远端超时、服务端丢包，都不会让该包自动返回FORWARD。因此FORWARD guard的覆盖范围必须与mangle策略一致：关闭本插件接管后，后续经软件路径且仍按正常路由转发的包进入FORWARD，其中应代理的UDP443才由guard拒绝。RETURN不阻止后续外部mangle规则重新接管，也不能撤回已进Xray的包。

### 5.3 当前普通Vision特例

“仅QUIC”：初始化直接把有效UDP同步归零，清空mangle意图，因而没有透明UDP监听/规则。CHN下匹配的UDP443由filter拒绝；非CHN主模式缺少同等guard，是前文F01。

“QUIC+Game”：有效Game端口存在时保留非443 UDP接管，但在mangle主链先RETURN UDP443；无有效Game端口时又可能关闭整体UDP，连黑名单非443也一并丢失，是F03。

新方案不能继续以“关整个mangle”代表“QUIC暂不可用”，否则Game、黑名单UDP、恢复能力和诊断都会一起受影响。

### 5.4 DNS、出口IP、QUIC探针的职责

DNS查询成功只证明被查询名称的DNS结果；Cloudflare出口trace是HTTPS/TCP；本地TPROXY计数只证明接管命中。三者都不证明QUIC业务成功。

QUIC探针应单独保存状态，不以 `ss_runtime_dns_query_state=ready`、出口IP有效、`udp_probe=flow`等字段代替。DNS和设备时钟/CA是探针的依赖，失败要保留原始类别。

## 6. 推荐架构：一个核心，两个业务出站，两个轻量探测入口

```mermaid
flowchart TD
  A[LAN IPv4] --> B{协议与目的端口}
  B -->|TCP| C[现有TCP分流与REDIRECT]
  C --> D[原TCP出站]
  B -->|已选择的非443 UDP| E[现有ACL与模式分流]
  B -->|UDP443| F{QUIC接管开关}
  F -->|已验证可用| E
  E --> G[TPROXY UDP3333]
  G --> H[同节点UDP出站：允许443]
  F -->|未确认或暂时降级| I[结束本插件UDP接管]
  I --> J{FORWARD中按ACL和模式判断}
  J -->|应代理的UDP443| K[REJECT]
  J -->|明确直连| L[原路由]
  K -. 应用自行重建TCP .-> C
  P[HTTP3-only探针] --> Q[127.0.0.1固定目标UDP入口]
  Q --> H
  P --> R[带代际的健康结果]
  R --> F
```

### 6.1 出站组织

第一版建议只支持生成器明确控制的手动VLESS/TCP/Reality节点。核心接受RAW别名，但当前手动生成器只接受tcp/ws/grpc，不能把核心别名等同于现有表单能力：

- `agentout`保留用户原flow，继续作为TCP及既有SOCKS/DNS默认出站。
- 从同一份已规范化节点对象派生 `agentout-udp`，只改变tag和客户端flow为 `-udp443`；服务器、端口、UUID、Reality字段、sockopt/dialerProxy引用等保持一致。
- `in-tproxy`用inboundTag路由明确指向 `agentout-udp`。
- 探针入口也明确指向该UDP出站，不能靠数组排序碰巧选中。
- 两个outbound配置对象不等于两个Xray进程，也不等于每包发两份；但会增加相应连接和状态，实际资源要测。

本包仅支持 `inboundTag → outboundTag/balancerTag` 路由，**不支持通用network/port/domain/IP路由**；本轮实际 `network:"udp"` 配置被拒。不得直接抄完整官方示例按端口路由。

`in-redir` TCP3333与`in-tproxy` UDP3333可以共用数字端口，因为socket协议不同；两个独立UDP入站不能同时绑定同地址同端口。

### 6.2 Game使用哪一个出站

最小实现让所有已选择的透明UDP共用 `agentout-udp`，非443目标仍保留相同节点/认证/封装语义；健康开关只对443生效，Game流量不随QUIC失败关闭。

若要求Game严格保持原outbound对象，需另设UDP443透明入口（例如3334，仅示意），非443保留3333，再以两个inboundTag分别选路。这会扩大socket owner、就绪检查、TPROXY端口、状态计数及规则校验的改动面。当前 [ss_socket.sh:134](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_socket.sh:134) 和规则检查多处固定3333，不能只改一条TPROXY端口。

两种架构都不能用QUIC健康决定所有游戏健康。Game包含的UDP443也会受443策略影响；游戏若只支持UDP443，REJECT后未必能改用TCP。第一版应明确该限制，用户可选择整体固定UDP代理策略。若以后增加特定游戏例外，必须在mangle开关和早期FORWARD guard两侧按相同源/目标/端口身份实现，并保持ACL直连优先，不能只新增一个UI开关。

### 6.3 任意自定义JSON暂不自动改写

当前 [custom生成器:224](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_xray_config.sh:224)只取outbounds、丢弃顶层routing，前文已验证fragment-first可选错默认出口。若未确定唯一活动业务出站，不能扫描到任意一个Vision对象就复制为UDP出站。

第一版遇到多出站、链式代理、负载均衡、歧义默认出口、自定义Mux策略时应说明“不支持自动QUIC策略”，保留用户原配置语义。后续扩展必须定义主出站、引用图、唯一tag、节点解析、测试与运行共用同一解析结果。

## 7. 主动QUIC探测怎样实现

### 7.1 已验证的工具能力

| 工具/能力 | 实际结果 | 用途限制 |
|---|---|---|
| 当前UDP探针 | 监听/owner/规则/RPDB/计数 | 没有远端应答判据 |
| 当前httping | TCP/HTTP相关探测 | 不能测HTTP3 |
| 当前运行curl | 插件包未自带，依赖固件PATH | 必须在设备上核对实际版本和Features |
| Source ARM curl8.10.1 | 有HTTP3、ngtcp2、nghttp3、quictls | 可作为候选；旧内核运行未验收 |
| curl HTTP3＋SOCKS | 实测退出码3：HTTP/3 is not supported over a SOCKS proxy | 不能用一条 `--http3-only --socks5`解决 |
| curl HTTP3＋connect-to回环 | 本地收到1200字节Initial形态包 | 连接映射发包可行，尚未证明握手成功 |
| Xray Stats/API、QUIC sniff | 实测明确被merlin_client裁剪 | 不能依赖它们逐业务自动识别失败 |
| Hysteria ping | 帮助明确为TCP ping | 不能作为这个VLESS/QUIC探针 |

Source curl路径：[curl8.10.1](/C:/Users/Zen/Repos/Codings/Merlin/Source/v2ray_bin-main/380_armv5/curl/v8.10.1/curl)，SHA-256 `f83d78b2ae2b49470c0bd30d87407ca200cfb32dc915ef2d4fbae3a434d509a1`，文件约2.08MB。它的归档存在不等于路由器正在使用它；也不意味着现在就应覆盖全局curl。实施时优先探测现有工具，若需要新增，应考虑独立探针工具路径及可回滚的依赖管理。

### 7.2 首选候选：HTTP3-only curl＋固定目标回环UDP桥

在主Xray预置1–2个只监听 `127.0.0.1` 的UDP dokodemo入口，各自映射固定探针目标的UDP443，inboundTag指向 `agentout-udp`。curl保持URL为真实目标域名，通过connect-to将连接端点改成本机高端口。

```text
URL仍为 https://探针域名/预期路径
curl --http3-only --connect-to 域名:443:127.0.0.1:本地端口
  → 回环UDP dokodemo
  → 同节点UDP能力出站
  → VLESS/TCP/Reality
  → 服务端向固定目标UDP443发包
  → 真实HTTP3响应沿原路返回
```

保留URL域名作为SNI、证书名称及HTTP authority，不加 `-k`；禁止任意重定向到其他目标，限制请求/响应大小和总时限。不同目标使用独立入口映射，不能把所有URL随意导向同一个固定服务器。域名如何解析、是否缓存、地址切换时如何失效，必须绑定探针目标身份并在真实H3环境验证。

本轮已分别验证“curl向回环发送Initial”和“curl→实际Xray UDP dokodemo→标签指定出站→本地sink转发Initial”。**尚未验证目标证书、HTTP3响应及反向传输闭环。** 新功能进入实施前应先完成这一实验关卡。

探针入口只绑定回环且固定目标，不做LAN/WAN开放的通用UDP relay。端口分配需冲突检测及当前核心FD/inode归属验证；不能仅凭 `/proc/net/udp` 出现端口就认定是本次核心。

### 7.3 备用候选与成本

| 候选 | 优点 | 代价/不足 |
|---|---|---|
| 回环固定UDP桥 | 复用主核心，不另起代理进程；已取得局部发包证据 | 配置生成器新增入口，需H3往返验证 |
| 小型SOCKS5 UDP relay helper | 动态目标方便，可把curl回环UDP转换成SOCKS UDP ASSOCIATE | 新增ARM程序、TCP association/UDP framing/回包/超时/认证维护 |
| 临时第二个Xray | 易隔离测试配置 | 占内存、重复握手，测的是另一实例；不宜老路由器常态使用 |
| 本机直接curl HTTP3 | 简单 | 未经LAN PREROUTING，不等价代理；可能只是直连成功 |
| LAN客户端实际HTTP3 | 覆盖完整链路 | 最终验收必需，但不是路由器单机脚本可自动等价替代 |

第一版优先研究固定目标桥；若真实H3回包或旧固件工具兼容不成立，再决定是否承担helper开发成本，不提前把未验证路径写成已支持。

### 7.4 成功判据与失败分类

真正的成功应同时满足：当前代际/核心归属一致、明确走候选UDP出站、使用 `--http3-only`、证书验证成功、返回 `http_version=3`、HTTP状态和小响应内容符合预期、在总时限内结束。

不合格判据包括：UDP send成功、TPROXY计数增长、SOCKS CONNECT成功、STUN3478成功、任意UDP回包、只收到QUIC Retry/Version Negotiation、curl自动降到HTTP2后成功。UDP443也不全是QUIC，端口策略必须诚实标注。

推荐原因分层：

| 类别 | 示例 | 是否足以宣布“节点QUIC不通” |
|---|---|---|
| 本地能力 | 工具无HTTP3、核心无监听、owner不匹配、规则/RPDB失败 | 不足；应标本地功能不可用 |
| 探针基础条件 | DNS失败、CA缺失、设备时间错误、证书不匹配 | 不足；标探针不可判定 |
| 单站问题 | HTTP状态改变、限流、服务关闭H3、响应内容不符 | 不足；尝试独立备用站 |
| 路径疑似失败 | 多目标连续超时，且同节点TCP对照可用 | 支持降级决策，仍是抽样判断 |
| 整体节点失败 | TCP和QUIC均失败 | 不应宣传TCP回退可以修复节点 |
| 结果失效 | 代际变化、配置切换、进程重启、样本过期 | 丢弃，不算某节点新的失败 |

QUIC健康不应沿用出口IP查询的“双端点IP必须一致”：不同QUIC目标无需看到相同出口IP。主目标成功可作为该轮健康样本；失败时尝试不同服务提供方的备用目标，以减少单站误判。两个站都失败仍不等于所有业务都失败。

## 8. 防火墙：只切443，不能造成直连窗口

### 8.1 常驻结构

在自动策略启用期间保留UDP监听、mark/table310、443入口、Game/黑名单入口和模式链。mangle主链设一个受控的UDP443 RETURN开关：关闭时所有重叠入口最终都跳过本插件的443接管，开启时删除/解除该限制；非443处理不变。

另建独立的FORWARD UDP443 guard：`-i br+ -p udp --dport 443` → white_list → 源/端口ACL → 模式目标范围 → 仅对本应代理的目标REJECT。它常驻于快速ESTABLISHED放行之前，且不局限于CHN主模式。成功TPROXY包走INPUT，不会被该guard误拒。

现有 [apply_forward_guard:2421](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2421)仅在CHN主模式启用，[2435行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2435)还先放行ESTABLISHED，不能原封不动承担自动回退。

### 8.2 选择范围必须与TCP意图一致

以下前提为LAN IPv4 UDP443、未命中最高优先级white_list、已匹配源/端口ACL：

| 有效模式 | 应代理／失败时拒绝 | 保持正常路由 |
|---|---|---|
| 直连0 | 无 | 全部 |
| GFW1 | black_list或gfwlist | 其余 |
| CHN2 | black_list或非chnroute | 非黑名单的chnroute |
| 游戏3用于Xray | 按现有归一化转CHN | 同CHN |
| 全局5 | 所有非豁免目标 | white_list及明确直连ACL |
| 回国6 | black_list或chnroute | 非黑名单的境外目标 |

white_list与black_list重叠时仍以白名单优先；明确直连ACL不能被后续默认模式重新拒绝。ACL端口未命中才继续后续ACL/默认项；已命中ACL但目标判定直连，应保留当前goto语义结束该分支。不能笼统“国内IP全部放行”，否则回国模式失效。

DNS53不进入443 guard。指定Game端口和黑名单非443不受该guard扩张影响。WAN入口、路由器本机OUTPUT、IPv6也不能被这个IPv4 LAN设计冒称覆盖。

### 8.3 切换顺序和失败处理

1. 预检配置和规则能力；保持当前有效服务，预检不通过不替换。
2. 应用新代际时，在停止旧核心前实际挂接过渡443 guard，保留其依赖的有效ACL/白名单/地区集合；再准备新监听/路由/TPROXY，初始443开关关闭。候选规则和集合准备完成并验证后再切换到新代际。
3. 验证本地完整性和远端探针成功后，短锁内复核身份，打开443。
4. 达到降级条件时只关闭443；guard始终存在，后续经软件转发路径的应代理UDP443在FORWARD被拒绝，外部接管/加速路径另行验收。
5. 停止插件时先使worker身份失效并取消任务，再停止TPROXY接管入口，撤自身策略路由并停止相关监听；最后按用户关闭语义撤guard，不留下永久阻断。

当前启动 [ssconfig.sh:3608](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3608)及停止 [3511行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:3511)先终止核心，随后才清规则；`flush_nat`还会撤guard、清空名单。新功能不能直接套用这一顺序后声称无中断。仅给过渡guard换链名也不够，若它引用的white_list/chnroute已被清空，仍会误伤或漏拦。需要定义候选链/集合的准备、保留、提交和回滚，不假设旧ipset支持现代原子swap。准备失败应在停旧前退出；提交阶段失败则保留可确认的有效策略，或按明确的停止语义清理半成品。

旧iptables没有可假定的跨表原子事务。静态guard加单表开关可以减少跨表同时翻转带来的直连窗口，但必须核验真实写入结果；规则写失败要保留已知有效状态并报告，不能无条件写“已回退”。

REJECT不支持而退化成DROP，只能阻止转发，不能保证快速反馈。TPROXY目标选不到socket可能直接DROP，包也不一定到FORWARD；核心突然崩溃后，直到控制器关闭443接管前仍可能有等待窗口。报告和UI不能承诺任何故障都毫秒回退。

### 8.4 既有会话与conntrack

开关影响后续包，不撤回已进入Xray的包、在途回包或内部UDP会话。UDP的conntrack ESTABLISHED不代表HTTP3业务成功，也不是Linux2.6.37新增的UDP established-socket TPROXY接管能力。

当前规则未见把mark7保存/恢复为CONNMARK的路径；软件路径仍需每包经过mangle。但CTF/FA、外部规则、路由缓存可能改变实际行为，必须实机检查。仅看到CTF模块已加载不能证明特定流量绕过，也不能保证新guard能追上已卸载的流。

恢复代理后，旧QUIC连接ID、五元组及服务端看到的源地址/端口可能与之前不同；是否连接迁移、重试或继续TCP由应用决定。不全量清conntrack、不为QUIC切换重启Xray；任何精确流清理需求都应先证明必要性及老平台工具支持。

## 9. 状态机：能力、样本、策略分开

建议至少分别记录：

```text
requested_tier   用户请求：QUIC / QUIC+Game
configured_flow  用户原flow
udp_flow         自动功能实际使用的客户端UDP flow
local_state      owner / listener / route / rules是否就绪
sample_state     pending / passed / path_failed / probe_error / stale
policy_state     quic_allowed / prefer_tcp / unavailable
identity         generation + config_revision + core_pid/starttime + target_set_version
sample_meta      target / result / time / age / deadline / success&failure_streak
```

| 状态/事件 | 443策略 | 非443 Game | 转移依据 |
|---|---|---|---|
| 用户未启用自动功能 | 既有固定策略 | 既有档位 | 不偷偷启动候选探测 |
| 新代际、等待首次检测 | 应代理范围暂拒443，TCP照常 | 保持新配置选定的Game | 完整本地检查后探针 |
| 首次真实H3成功 | 可开放443 | 保持 | 当前代际、当前候选出站 |
| 已开放后一次失败 | suspect，短期保留 | 保持 | 进行有界复核，避免单次抖动 |
| 多目标连续失败且TCP对照可用 | prefer_tcp，关闭443接管 | 保持 | 达到失败阈值 |
| 工具/证书/目标等无法判定 | 显示probe_error；旧样本只在有效期内可参考 | 保持 | 过期后保守转prefer_tcp，不能标“已证实QUIC不通” |
| 冷却后连续成功 | 重新开放443 | 保持 | 恢复阈值高于单次偶然成功 |
| 核心/规则本地故障 | 关闭可控的443入口并明确故障 | 按其自身故障处理 | 不是单纯QUIC能力问题 |
| 停止/重建/配置变化 | 旧样本失效 | 按主生命周期 | 禁止旧worker改新规则 |

“先探测再放流”意味着等待检测期间已经使用TCP优先策略，并非让所有客户端悬挂等待。这样业务可用性较好，但浏览器可能已对某站记住QUIC失败，恢复后也不会立即尝试H3；控制器不能强行清理客户端缓存。

“先让每个业务试QUIC，失败后再转TCP”会让用户承担首次超时；现有Stats/QUIC sniff裁剪、计数无法识别应答完成，不能作为第一版准确自动判断方案。

### 9.1 建议参数仅作为实机试验起点

优先资源保守配置：一个worker，最多两个串行目标，每目标总超时约5秒；必要TCP对照再给约5秒，控制器整轮硬上限约20秒，涵盖解析/启动/收尾。HTTP3-only、无无限重试、限制小响应。

正常网络探测可先保持5分钟周期；首次失败后30–60秒内最多追加一轮确认；连续两轮失败才关闭已开放的443。恢复可要求两次成功，失败冷却逐渐延长至数分钟；这些阈值均待实机验收，不是最优值或已实现行为。

选择5分钟周期意味着故障可能在接近一个周期后才被发现，再加确认轮和超时；**不能同时承诺低频低负载和每次故障即时回退**。若用户要求更快，可研究30–60秒活动期探测，但要测CPU、并发连接、服务器负载和耗电。

成功缓存建议有明确TTL，例如10分钟试验起点；换节点/重启立即失效。可由每分钟一次的轻量状态检查决定“是否到探测时间/是否过期”，不是每分钟都发HTTPS。若所有调度器都停止，TTL不会自动改iptables，需要独立健康检查或下次调度纠正，必须纳入故障验收。

## 10. 生命周期、并发和规则完整性

当前 [udp.sh:35](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:35)及[65行](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:65)已使用短状态锁取样/发布，并核对token；[ss_lifecycle.sh](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/scripts/ss_lifecycle.sh:4)提供主生命周期锁。主动改规则比现有只读探针要求更高：

1. 单实例worker锁防止网页、cron、启动和恢复同时探测；不得为每次页面轮询启动一个网络请求。
2. 取样记录完整身份：节点ID不够，需revision、同配置重启也变化的generation、PID/starttime、UDP规则代际、探针目标集版本及实际出站tag。
3. 网络请求在生命周期锁外执行；不让慢H3阻塞stop/apply。
4. 最终取短生命周期锁，再取状态锁，统一锁顺序；重验enable、非rebuilding、身份、socket owner和规则期望。身份不符即丢弃。
5. 规则写入成功并读回确认后，发布对应policy状态；失败不得伪报成功。状态使用单一原子快照或明确版本，避免多个DBus字段混代。
6. 当前 [save_udp_rules:2181](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/ssconfig.sh:2181)保存精确规则，[udp.sh:164](/C:/Users/Zen/Repos/Codings/Merlin/shadowsocks/ss/cru/udp.sh:164)核对漂移。需纳入合法443开关结构、基线与token更新；不能用“忽略所有动态链”放弃校验。更新基线前先确认只改了授权开关，不能把外部破坏顺手认可为新基线。
7. Game计数与QUIC开关代际分开，避免每次切443就清掉所有Game活动基线。
8. stop先使旧身份失效、取消本功能worker，再依次停止TPROXY入口、撤自身route/停止监听、按用户关闭语义撤guard；只清理本次PID/starttime匹配的子进程，不使用killall curl/xray。
9. 配置预检和新依赖预检失败保持原运行实例；恢复操作不通过反复apply整个插件实现。
10. 使用单调时间或boot身份＋uptime计算TTL/间隔，日期仅显示；NTP校时不能令旧样本永不过期或立即误判。

这里还应避免DNS审计中已验证的“最后一次guard后、多字段发布前被stop插入”的竞态，不能照搬其未加发布锁的部分。

## 11. Merlin 380具体限制与取舍

| 限制 | 对此方案的影响 | 取舍 |
|---|---|---|
| Linux2.6.36.4旧UDP TPROXY | 不能假定支持依赖较新内核connected UDP socket交接的实现 | 保留当前Xray用户态UDP分流路径，不换成HY2式透明方案 |
| 老iptables/ipset | 不能假定nftables/eBPF、现代集合timeout/counters/atomic swap等 | 第一版用现有集合＋单443开关，避免每目标动态集合 |
| 老BusyBox/工具差异 | timeout、date毫秒、ip/conntrack命令、锁选项不一定齐全 | 启动能力检查；使用已验证的shell/proc/flock路径及有界watchdog |
| CTF/FA及第三方QoS | 软件规则不一定看到全部已加速流，mark/table可能冲突 | 保留冲突检测；实测开关前后真实流，不按模块名推断 |
| ARM CPU与小内存 | TLS/QUIC握手、JSON生成、额外核心会增加负载 | 一个Xray、串行探针、小响应、低频退避；不常驻第二核心 |
| GOMEMLIMIT=80MiB | Go软内存目标，不是RSS硬上限，也不限制curl | 分别测Xray、curl和系统内存；现26MiB RSS不证明峰值预算 |
| 用户态QUIC库系统调用 | Source curl在QEMU可执行不等于Linux2.6.36.4可用 | 实机检查缺失syscall、socket特性、ECN/GSO回退、CA和时钟 |
| MTU/分片/路径差异 | 1200字节Initial与小STUN包表现可能不同 | 测真实H3、多包响应和路径MTU；不能靠小echo验收 |
| 多客户端/端点限制 | 单探针不代表所有目标，节点可按目的限UDP | 初版公开说明为节点级抽样；逐目标能力留后续评估 |
| IPv6 | 现主链与本报告均为IPv4 | 状态明确IPv4；不声称覆盖IPv6 QUIC，结合现IPv6策略单独审计 |
| 外层VLESS/TCP | QUIC也受TCP重传/队头阻塞影响 | 以实际业务指标评价；“能用”与“更快”分别验收 |

Source curl和新helper即使完全用户态实现QUIC，也依赖操作系统socket和加密库运行环境；不能以“QUIC在用户态”一句话豁免旧内核兼容验证。

## 12. UI、日志和诊断应该表达什么

页面至少分三层：用户请求档位、当前生效策略、本次证据。建议示例：

```text
UDP策略：QUIC+Game
QUIC：代理已开放／检测中，暂优先TCP／检测失败，暂优先TCP
Game：所选非443端口继续代理
证据：本机接管就绪；代理HTTP3目标A成功；最近检测时间/年龄
```

普通Vision用户启用自动功能时明确提示“TCP保留普通Vision；UDP候选允许443”。不把生成的派生flow悄悄写回节点原始flow，也不把它描述为服务端协议已更换。

记录有界原因码、目标标识、curl退出码、HTTP版本/状态、耗时、连续失败次数、当前规则策略和代际。不要记录UUID、Reality私密配置或完整节点JSON。日志限量，不持续debug打印每个业务包。

应避免：把本地TPROXY命中写成“QUIC往返正常”；把QUIC失败写成“游戏UDP不支持”；把探针站证书错误写成“节点不支持UDP”；把DROP写成“毫秒回退”；把旧成功写成当前成功；把预期未启用的链报成内核故障。

## 13. 实施前必须修正的现有边界及改动面

| 位置 | 后续实施需要承担的职责 |
|---|---|
| `ss_xray_config.sh` | 规范化节点后派生UDP出站；受控inboundTag路由；回环探针入口；唯一tag及引用检查 |
| `ssconfig.sh`初始化 | 请求档位、协议能力、自动策略分开；不因普通Vision/QUIC失败清空整个UDP |
| `ssconfig.sh`规则 | 跨模式UDP443 guard；可控443入口；保留Game/黑名单非443；正确更新基线 |
| `ss_socket.sh`及启动就绪 | 检查新回环入口所属核心；若新增透明端口则扩展固定3333假设 |
| 新健康worker | H3-only、固定目标、超时、原因分类、状态机、单实例和代际保护 |
| `udp.sh`/`ss_udp_rules.awk` | 分开本地完整性和远端样本；支持合法动态开关，不隐藏外部漂移 |
| `ss_proc_status.sh` | 输出实际候选出站、探针工具能力、代际、最近检测、443开关及失败原因 |
| Web页面 | 自动策略显式选择、实际flow说明、时间和范围；纠正服务端后缀文案 |
| stop/uninstall/升级 | 本功能进程、规则、入口、状态、cron清理及回滚；不伤及其他插件 |
| 测试/验收 | 协议分支、规则语义、切换竞态、工具兼容及真实业务验证 |

F01跨模式无guard、F03整体关闭UDP是此功能的直接前置问题。F02自定义主出站歧义必须先限制范围或解决，否则“探测成功”可能来自错误直连出站。active_node仅ID和旧DNS状态的显示缺口不能继续用作新健康结果的身份凭证。

## 14. 分阶段实施门槛与验收矩阵

建议顺序：协议/工具原型 → 真实Reality/H3闭环 → 手动节点最小实现 → 380实机小范围启用 → 进一步扩展自定义/逐目标能力。每阶段有明确停止条件，不把前阶段通过当后阶段通过。

| 层级 | 必测情形 | 通过要求 |
|---|---|---|
| 配置 | 两种用户flow、相同服务器账号、Mux关闭、Fragment引用、端口占用 | TCP保持原出站；UDP命中候选；不新增直连默认出口 |
| H3桥接 | 真正H3站点、证书正反、超时、非H3服务、重定向、错误响应 | 只把H3＋有效TLS＋预期响应算成功，反向回包完整 |
| 远端节点 | 普通服务端Vision账号、UDP443允许/禁止、非443允许、TCP可用/不可用 | 分类准确；服务端无需填写后缀；Game状态独立 |
| LAN透明路径 | 客户端→ACL→TPROXY→候选→目标双向 | 本机主动探针成功后，还须真实LAN验证 |
| 模式/ACL | GFW/CHN/GLO/HOM、ACL端口、默认直连、白黑名单重叠 | 与TCP代理意图一致，不误拒直连设备和目标 |
| 动态切换 | NEW/ESTABLISHED、在途包、连接空闲30/180秒、重新尝试QUIC | 不宣称无缝；测实际回退延迟，Game不中断 |
| 故障恢复 | 两端点超时、单站错误、DNS/CA/时钟故障、核心退出、worker退出 | 原因可诊断，策略不抖动，旧成功到期处理明确 |
| 并发 | stop/apply/节点切换/同配置重启与探针晚到 | 旧代际无权改规则或覆盖新状态，无锁死 |
| 规则失败 | guard失败、开关失败、基线漂移、mark/table冲突、外部规则抢先 | 不扩大直连/代理范围，不破坏第三方规则 |
| 老内核 | 真实curl运行、TPROXY双向、REJECT、CTF/QoS、工具缺项 | 明确支持范围；缺能力时可诊断降级 |
| 资源 | 多客户端、游戏持续包、QUIC下载、连续故障与恢复 | 测CPU/RSS/握手率/conntrack/延迟，不以单次RSS代替 |
| 产品回退 | 禁用自动功能、卸载、升级失败 | 恢复已定义固定策略，清除本功能任务及残留规则 |

是否值得默认开启，应由“HTTP3成功率/业务收益”与“探针和外层TCP成本”的实机结果决定。对普通Vision用户，保留固定TCP优先选项仍有价值；自动QUIC适合作为明确选择的增强功能。

## 15. 本轮实际验证清单

本轮均使用TEMP配置/模拟目标，未连接用户路由器或生产节点：

- 实际ARM核心4项配置探针：Reality双出站＋inboundTag接受；network路由拒绝；两种VLESS服务端入站均因裁剪拒绝。拒绝项是能力负向验证，不是测试失败。
- 5项本机TLS1.3请求捕获：普通Vision UDP443拒绝、普通Vision非443发送、后缀允许443、双出站UDP选路、TCP保持原出站。
- 额外3项核心能力：SOCKS UDP接受，Stats/API及QUIC sniff明确禁用。
- Source ARM curl版本核对、HTTP3＋SOCKS明确拒绝、HTTP3 connect-to本地UDP发包、经实际Xray固定UDP桥发包。无响应sink使curl按预期超时；这不是H3业务成功。
- 基于生产函数生成ACL/模式规则构造拟议早期UDP443 guard，84组模型记录通过；另检查非443/TCP/WAN入口不被新guard扩大影响。模型未安装到操作系统防火墙，更未在2.6.36.4验收。

证据：[核心结果](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/results.json)、[核心复现脚本](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/verify_core.py)、[工具能力](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/xray-capability-results.json)、[curl版本](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/curl-source.txt)、[SOCKS限制](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/curl-http3-socks.txt)、[connect-to结果](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/curl-connect-to-result.json)、[实际Xray UDP桥](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/dokodemo-connect-to-result.json)、[84组规则模型](/C:/Users/Zen/AppData/Local/Temp/merlin543-review/quic-feasibility/early-guard-model.json)。TEMP中的证书为本次环回实验生成的临时材料，不属于用户节点。

**最终可行性等级：配置和本地协议分支已获得实际二进制证据；规则选择架构已获得隔离模型证据；完整Reality＋HTTP3往返和Merlin380动态切换仍是实施门槛。推荐进入受控原型验证，不宜把它描述为现有5.4.3已经具备或只需改一个开关即可上线。**

收尾复核：原基线130个程序/测试/工具/README文件的SHA-256均未变化，程序diff为空；本轮只新增本可行性报告和TEMP实验材料。此前审计文档保留，本轮没有改写历史实验结论。
