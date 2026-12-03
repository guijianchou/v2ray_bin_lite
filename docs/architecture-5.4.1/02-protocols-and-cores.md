# 02｜协议字段、配置生成与实际核心

本章对应插件 **5.4.1**、代码基线 **`044ef42`**，以 2026-12-02 本地检出的源码为准。
它解释节点从表单字段变成核心配置、进程和网络连接的过程。
本轮只写文档，没有修改脚本、页面、二进制或用户配置。

这里的“支持”分成四层：页面可保存、生成器能生成、打包核心能解析、真实网络能通信。
前一层成立不能代替后一层验证；监听就绪也不能代替端到端验证。
当前打包 Xray 是裁剪和修改过的 v26.6.1，不能直接套用完整版 Xray 的全部功能清单。
Source 对照、`allowInsecure`、裁剪模块和二进制实验见 [05｜Source 与核心能力](05-source-xray-capability-review.md)及 [06｜Xray 二进制证据](06-xray-binary-evidence.md)。

## 1. 先看协议到进程的总表

| 用户看到的协议 | 保存类型及附加条件 | 正式运行核心 | TCP 透明入口 | 本插件的透明 UDP |
|---|---|---|---|---|
| SS 传统加密 | `type=0`，非 2022/none 方法 | `ss-redir` | `0.0.0.0:3333` | 可按 UDP 档位开启 |
| SS + simple-obfs | `type=0`、插件 `2` 且参数有效 | `ss-redir` + `obfs-local` | `0.0.0.0:3333` | 明确禁用 |
| SSR | `type=1` | `rss-redir` | `0.0.0.0:3333` | 脚本允许，混淆兼容性另计 |
| SS2022 / SS `none` | 保存为 SS，运行时提升为 `type=3` | `xray` | TCP dokodemo `3333` | UDP dokodemo `3333`，按档位 |
| VMess | `type=3`、`v2ray_protocol=vmess` | `xray` | TCP dokodemo `3333` | 按档位和核心出站能力 |
| VLESS | `type=3`、`v2ray_protocol=vless` | `xray` | TCP dokodemo `3333` | 按档位；Vision 对 443 有额外限制 |
| Xray 自定义 JSON | `type=3`、`v2ray_use_json=1` | `xray` | 插件重建 TCP dokodemo `3333` | 插件按档位重建 UDP 入站 |
| Trojan | `type=4`、`trojan_binary=Trojan` | **`xray`** | TCP dokodemo `3333` | 按档位 |
| Trojan-Go | `type=4`、`trojan_binary=Trojan-Go` | **`xray`** | TCP dokodemo `3333` | 按档位及对端能力 |
| Hysteria2 | `type=4`、`trojan_binary=Hysteria2` | `hysteria` | `tcpRedirect` 的 `3333` | 禁用，不因外层 QUIC 而开启 |
| AnyTLS | `type=4`、`trojan_binary=AnyTLS` | 本地 overlay 构建的 `anytls` | `-nat 0.0.0.0:3333` | 禁用 |
| Naive | `type=5` | `naive` | `redir://0.0.0.0:3333` | 禁用 |
| Koolgame / 旧聚合 | 历史类型、标记或聚合 JSON | 退役路径 | 不应再作为普通节点启动 | 不适用 |
| 独立 SOCKS5 | 另一个 `ss_local_*` 配置空间 | `ss-local` | 无透明 TCP 入口 | 自身可带 `-u`，不是主透明代理 |

类型归一入口见 [initialize_runtime](../../shadowsocks/ss/ssconfig.sh#L31)，协议分派见 [apply_ss](../../shadowsocks/ss/ssconfig.sh#L3399)。
UDP 支持白名单见 [UDP 能力检测](../../shadowsocks/ss/ssconfig.sh#L150)。
不要凭二进制文件存在推断实际调用关系：包内有 `trojan-go`，当前 Trojan-Go 节点仍调用 Xray。

## 2. 配置数据怎样进入运行时

### 2.1 节点字段与当前节点字段

节点列表使用 `ssconf_basic_<字段>_<编号>`。
当前运行选项使用 `ss_basic_<字段>`，当前节点编号是 `ssconf_basic_node`。
页面切换协议时会复制当前字段并移除不属于新协议的旧字段。
这是为什么“表单里隐藏了字段”和“旧字段是否仍留在 DBus”需要分开核查。

通用字段包括服务器、端口、密码、协议类型、代理模式、节点名称。
密码和自定义 JSON 通常以 Base64 保存在 DBus；Base64 是编码，不是保密存储。
Xray 专属字段包括 UUID、VMess alterId/security、transport、TLS/Reality、SNI、flow、Mux 和 fingerprint。
Trojan 家族借用 `trojan_binary` 进一步区分 Trojan、Trojan-Go、HY2、AnyTLS。

字段保存集合见 [页面参数集合](../../shadowsocks/webs/Main_Ss_Content.asp#L981)。
协议切换与类型赋值见 [页面协议保存分支](../../shadowsocks/webs/Main_Ss_Content.asp#L1034)。
不要把旧字段名 `v2ray_*` 理解成当前启动的是 `v2ray` 二进制。

### 2.2 本次启动使用配置快照

[ss_config_snapshot.sh](../../shadowsocks/scripts/ss_config_snapshot.sh#L20) 优先读取页面提交的原子配置记录。
否则读取 DBus 两次，排序比较，必要时重试，避免把前一个节点的地址和后一个节点的密码拼在一起。
导入通过验证后的键值，不把值当 Shell 代码执行。
运行时版本、ping、webtest 等变化项被排除，避免普通状态刷新破坏配置一致性。

原始服务器名另存为 `SS_CONFIG_SERVER_ORIGINAL`。
这个变量用于在 bootstrap 获得 IP 后保留原始域名语义。
它尤其影响 Xray、Trojan/Naive 和 AnyTLS 的 SNI、证书检查及后续解析。

### 2.3 类型归一会改变运行能力

保存为 SS 的以下方法会在运行时转到 Xray：

- `2022-blake3-aes-128-gcm`；
- `2022-blake3-aes-256-gcm`；
- `2022-blake3-chacha20-poly1305`；
- `none`。

因此 `none` 也走名为 SS2022 的启动分支，但这不意味着 `none` 提供 2022 加密。
判断依据是 [方法分支](../../shadowsocks/ss/ssconfig.sh#L50)，不能只看页面“SS”标签。

非传统 SS 的主游戏模式会降为大陆白名单。
非 SS 的逐主机游戏模式需求按大陆白名单 TCP 加当前 UDP 同步档位执行。
SS2022 已提升成 `type=3`，也受这个限制。
代码中的旧注释仍提到“三档”，而实际判断已经包含值 `3`；判断应以分支为准。
证据见 [游戏模式归一](../../shadowsocks/ss/ssconfig.sh#L75)。

## 3. 地址、bootstrap、SNI 各负责什么

### 3.1 三个地址不能混为一谈

| 值 | 用途 | 示例性质 |
|---|---|---|
| 节点服务器名/IP | 路由器连接代理服务器的目的地址 | 节点 endpoint |
| TLS/Reality SNI | 对端 TLS/Reality 认证与名称选择 | 可与 endpoint 域名不同 |
| 被代理网站的域名/IP | 客户端真正要访问的目标 | 由原始目的地址或 sniffing 得到 |

Reality 的 `serverName` 不会把 TCP 实际连接目的地址改成那个 SNI 域名。
Xray 仍先连接节点的 endpoint 和端口，再按 Reality 参数与对端交互。
同理，网站的 SNI 与代理节点的 SNI 是不同层次。

### 3.2 主节点先做 IPv4 bootstrap

[resolv_server_ip](../../shadowsocks/ss/ssconfig.sh#L533) 为普通节点解析可用 IPv4。
解析成功后保存 `server_ip`，并在局部运行状态中把 `ss_basic_server` 换成该 IPv4。
如果原来是域名，还生成对应的 dnsmasq server/address 规则。
解析失败会进入关闭流程，而不是继续用一个未知地址部署规则。

选用的 bootstrap DNS 来自 [get_server_resolver](../../shadowsocks/ss/ssconfig.sh#L271)。
它可以是 ISP DNS、若干内置 DNS 地址或用户指定地址。
这一步用于保证节点端点可连接和可绕过代理循环，不等于所有用户 DNS 查询都使用同一上游。

### 3.3 原域名继续进入部分核心配置

普通 Xray 生成时局部恢复 `SS_CONFIG_SERVER_ORIGINAL`，见 [create_v2ray_json](../../shadowsocks/ss/ssconfig.sh#L1150)。
因此不能说所有核心最终都只会拿到 bootstrap 的数字 IP。
对于域名节点，需要同时考虑 bootstrap pin、系统解析和核心实际 endpoint。
AnyTLS 的启动参数也明确优先使用原始服务器名，见 [start_anytls](../../shadowsocks/ss/ssconfig.sh#L1898)。

### 3.4 自定义 JSON 只识别第一条出站的第一个端点

[resolve_node_ip4json](../../shadowsocks/ss/ssconfig.sh#L1097) 检查第一条 outbound。
对 VMess/VLESS 从 `vnext[0]` 提取地址；对相应服务器列表出站读取 `servers[0]`。
它不会遍历多出站里的所有节点，也不会自动理解任意自定义代理链。
不在其识别范围的出站会提示需要手工白名单。

这意味着自定义多出站即使核心能解析，也不等于所有节点端点都获得了防循环处理。
要扩展多出站能力，必须同时补齐端点枚举、bootstrap 和防火墙绕过，不能仅放开 JSON 字段。

## 4. Xray 的公共生成器

### 4.1 手动节点和普通测速共享出站生成

[ss_xray_config.sh](../../shadowsocks/scripts/ss_xray_config.sh#L23) 是手动 Xray、Trojan、Trojan-Go、SS2022 的共同出站生成器。
[ss_xray_write_manual](../../shadowsocks/scripts/ss_xray_config.sh#L100) 在这些出站外再加日志、policy 和本次需要的 inbounds。
普通 webtest 也调用它，只把 SOCKS 端口改成 `23458`，不加透明 TCP/UDP 入站。

JSON 主要通过 `jq --arg` / `--argjson` 组装。
密码、路径、Host、SNI 中的引号不应通过直接字符串拼接破坏 JSON。
输出先写临时文件，再移动到目标文件。
这解决的是配置序列化和完整写入，不会验证远端密码、UUID 或 Reality 公钥一定正确。

### 4.2 公共配置轮廓

```text
log
  access -> /dev/null
  error  -> /tmp/v2ray_log.log
  level  -> error
policy
  levels 0 / 1 -> handshake / connIdle / half-close / buffer
outbounds
  agentout -> 所选代理协议
  fragment -> 仅符合条件时追加
inbounds
  in-socks -> 127.0.0.1:23456，DNS7 基础配置除外
  in-redir -> 0.0.0.0:3333 TCP
  in-tproxy -> 0.0.0.0:3333 UDP，按 mangle 开启
  in-dns -> :7913 UDP，仅 DNS7
```

这些 inbounds 不是每次全部同时生成。
对应源码见 [公共模板](../../shadowsocks/scripts/ss_xray_config.sh#L104)。

### 4.3 没有内置中国/国外第二次分流

普通生成配置没有 `routing`、GeoIP 或 GeoSite 规则。
地域分流已在 dnsmasq/ipset/iptables 层完成，进入 Xray 的流量默认交给代理出站。
`fragment` 是出站传输辅助，不是“国内直连”的第二条地域出站。
当前裁剪核心的 routing 能力也有独立限制，详见 05/06。

因此查看 `v2ray.json` 时找不到 `geoip:cn` 是现有架构设计的结果。
“Xray 支持 routing”也不能反推出本插件的手动节点会用 Xray 做中国 IP 判定。

## 5. VLESS + TCP + Reality 的完整路径

### 5.1 主要字段如何映射

| 页面/DBus 字段 | 生成字段 | 含义 |
|---|---|---|
| `server`、`port` | `settings.vnext[0].address/port` | 节点实际连接地址 |
| `v2ray_uuid` | `users[0].id` | VLESS 用户标识 |
| `v2ray_protocol=vless` | `protocol=vless` | 出站协议 |
| `v2ray_network=tcp` | `streamSettings.network=tcp` | 外层 TCP transport |
| `v2ray_network_security=reality` | `streamSettings.security=reality` | Reality 安全层 |
| `v2ray_network_tlshost` | `realitySettings.serverName` | Reality SNI |
| `fingerprint` | `realitySettings.fingerprint` | TLS 客户端指纹选择 |
| `xray_publicKey` | `realitySettings.publicKey` | 对端 Reality 公钥参数 |
| `xray_shortId` | `realitySettings.shortId` | Reality short ID |
| `v2ray_network_flow` | `users[0].flow`，非空时 | Vision / udp443 / 无 flow |

生成器固定 VLESS `encryption=none`、`level=1`，Reality `spiderX=""`。
这些是当前手动 UI 的输出，并不代表核心仅能识别这些字段。
例如新增 Reality 字段或 VLESS 加密能力需按 05/06 的证据分层评估。
映射源码见 [Reality 与 VLESS 对象](../../shadowsocks/scripts/ss_xray_config.sh#L80)。

### 5.2 TCP 流量经过哪些层

```mermaid
flowchart LR
    A[LAN 客户端 TCP] --> B[iptables NAT 按规则 REDIRECT]
    B --> C[Xray TCP 3333]
    C --> D[恢复原始目标 / 可选 HTTP TLS sniffing]
    D --> E[VLESS 用户与 flow]
    E --> F[连接节点 endpoint TCP]
    F --> G[Reality 认证与加密传输]
    G --> H[服务端访问真正目标]
```

这条链上，国内 IP、白名单和 ACL 的决策在进入 Xray 前就可能终止代理路径。
Xray 不会把已经直连的 TCP 再拉回来。
在路由器仅看到 `3333` 监听，不能证明 Reality 握手、服务端出口或目标网站正常。

### 5.3 透明 UDP 的入口不同，节点外层仍可为 TCP

```mermaid
flowchart LR
    A[LAN 客户端 UDP] --> B[按 UDP 档位和 ACL 选择]
    B --> C[mangle TPROXY 与策略路由]
    C --> D[Xray UDP 3333]
    D --> E[VLESS UDP 转发语义]
    E --> F[TCP + Reality 到代理服务器]
    F --> G[服务端 UDP 发往目标]
```

客户端原包是 UDP，不等于路由器与节点之间也发送 UDP。
VLESS TCP Reality 的外层 TCP 会受到丢包重传与队头阻塞影响。
“同步 UDP 与 TCP”表示让选定 UDP 遵循相应代理规则，不是把 UDP 变成无损低延迟传输。
它也不表示每一个 UDP 包都有一个新建 TCP 连接；会话复用与生命周期由核心实现决定。

### 5.4 三种 flow 的区别

| flow | 当前生成行为 | UDP/443 | 其他 UDP |
|---|---|---|---|
| `xtls-rprx-vision` | 原样写入；有 Mux 则关闭 Mux | 核心主动拒绝 | 可进入 VLESS UDP 路径，仍需服务端支持 |
| `xtls-rprx-vision-udp443` | 原样写入；有 Mux 则关闭 Mux | 允许进入该转发路径 | 同样受节点、服务端及网络制约 |
| `none` / 空 | 不写 `flow` | 不受上述 Vision 专属拒绝条件 | 不能据此保证所有 UDP 端到端可用 |

代码警告见 [普通 Vision 提示](../../shadowsocks/ss/ssconfig.sh#L1152)。
UI 也按普通 Vision 与 UDP 同步组合显示提示，见 [Vision/UDP 联动](../../shadowsocks/webs/Main_Ss_Content.asp#L1532)。
生成器目前没有自动把普通 Vision 改成 udp443，也没有为该 flow 自动细分防火墙策略。

### 5.5 当前实验能证明什么

同一打包 Xray 的本机回环实验已复现普通 Vision 对 UDP/443 的拒绝日志。
`vision-udp443` 的 443 和普通 Vision 的非 443 UDP 可以继续产生 VLESS 载荷。
实验把模拟代理节点监听放在本机，UDP 目的地址使用文档地址以隔离 flow 行为；它不是一次真实 Reality 服务端认证测试。
它也不覆盖真实路由器的 TPROXY、游戏 NAT、MTU 和公网丢包。
详细命令、核心指纹和证据范围统一记录在 06，避免把配置通过写成端到端成功。

### 5.6 普通 Vision 的可优化点

对只需浏览器 QUIC 的场景，普通 Vision 加“仅代理 QUIC”会把流量送入已知拒绝路径。
可考虑在明确能力表上提供用户可见的限制说明和精确的回退策略。
如果采用本地快速拒绝，应只作用于本来会被代理且 flow 不支持的 UDP/443。
仍需保留国内、白名单、全局 ACL、回国模式等既有语义。
不能用一个全局 UDP/443 封禁替代完整规则判断，也不应悄悄改变用户选择的 flow。

游戏场景还要区分 UDP/443 与游戏实际端口。
为了浏览器回退而关闭整档 UDP，可能同时破坏用户需要的其他 UDP。
优先应补“能力与规则一致性”，再做性能调参。

## 6. Xray transport、安全层、Mux 与 sniffing

### 6.1 表单生成器的 transport 范围

VMess/VLESS 生成器目前只接收 `tcp`、`ws`、`grpc`。
`h2`、`kcp` 在这个入口会直接被拒绝。
这是插件生成器的边界；不能据此断言打包核心没有 KCP。
05/06 已对核心的 KCP、XHTTP、HTTPUpgrade 等做更细的配置/拨号验证。

| transport | 手动生成字段 | 需要留意的语义 |
|---|---|---|
| TCP/raw | `network=tcp` | 可选 HTTP header 伪装 |
| WS | `wsSettings.path/host` | Host 和 SNI 分别生成 |
| gRPC | `serviceName`、`multiMode=true`、`idle_timeout=13` | 配置通过与服务端兼容分开验证 |

源代码见 [transport 校验](../../shadowsocks/scripts/ss_xray_config.sh#L33)与 [transport 对象](../../shadowsocks/scripts/ss_xray_config.sh#L81)。
TCP HTTP header 的 Host 从逗号分隔列表展开，路径固定 `/`。
WS 缺少 SNI 时采用 Host 第一项的回退规则；空 Host 不能凭空补出可验证名称。

### 6.2 WS + Reality 是当前前端/生成器能力缺口

现有生成器仅限制 Reality 必须搭配 VLESS，未进一步阻止 WS + Reality。
UI 的 `xrayCapabilityError` 也没有覆盖这一组合。
但打包核心的配置测试明确拒绝 WS + Reality。
因此“页面可保存、JSON 可生成”在这里不能代表节点可启动。

最直接的优化是让表单、导入、生成器和内核预检共享同一兼容性约束。
可按当前二进制能力补充校验，不应仅根据上游最新版文档写一份泛用矩阵。
相关源位置见 [UI 能力校验](../../shadowsocks/webs/Main_Ss_Content.asp#L819)。

### 6.3 TLS 与 allowInsecure

TLS 配置生成 `allowInsecure`、`serverName`，有设置时加入 fingerprint。
Reality 走单独的 `realitySettings`，不是把 TLS 的 `allowInsecure` 开关套进去。
当前 Xray v26.6.1 对 `allowInsecure` 的行为应按本包实测，不能照搬某一版官方限制。
05/06 已记录当前二进制接受 `allowInsecure:true` 的证据及其边界。

正常 TLS 校验需要正确 SNI、可信 CA 与系统时间。
`allowInsecure` 的存在属于显式兼容性选项；它不能修复不匹配的协议或错误的 Reality 参数。
若后续接入证书 pin 或新安全字段，还要同时补 UI、导入、持久化、生成和测试链。

### 6.4 Mux 的现状

VMess/VLESS 普通 Mux 写 `enabled` 与 `concurrency`。
任何非空 flow 配合 Mux 开启时，生成器会把本次 Mux 改为关闭并打印日志。
它是运行时归一，不等于把用户 DBus 选项永久改写。
因此查看 UI 勾选状态不能独立证明当前 JSON 的 Mux 真正开启。

Trojan-Go 使用单独的 `trojanGoMux`，并把标准 Xray Mux 设为关闭。
这两个配置对象不是同一种复用协议。
相关源码见 [flow/Mux 互斥](../../shadowsocks/scripts/ss_xray_config.sh#L58)与 [Mux 对象](../../shadowsocks/scripts/ss_xray_config.sh#L92)。

### 6.5 Fragment 的现状

仅 VMess、VLESS、Trojan 且 security 为 TLS 的组合可开启 Fragment。
Reality、Trojan-Go、SS 不在此生成路径支持范围。
代理出站通过 `sockopt.dialerProxy=fragment` 指向附加的 freedom 出站。
附加出站设置 TLShello、长度 `50-100`、间隔 `10-20`、mark `255`。

这些固定参数不构成对任意网络环境的优化证明。
Fragment 会改变传输行为和资源消耗，不能作为 Reality UDP/443 的修复手段。
见 [Fragment 约束及生成](../../shadowsocks/scripts/ss_xray_config.sh#L55)。

### 6.6 Sniffing 的实际作用

开启时只给透明 TCP 入站添加 `http`、`tls` 的目标嗅探。
配置明确 `routeOnly:false`，因此不仅用于分类，也允许把探测到的域名用于目的地覆盖。
UDP 入站没有相同 sniffing 对象，当前也没有 QUIC sniffing 路径。
核心是否含 QUIC sniffer 的事实另见 06。

嗅探网站 SNI 不会改变节点 Reality SNI。
它可能改变服务端拿到的是域名还是原 IP，因此会影响解析位置和目的地址选择。
这项功能应按访问兼容性验证，不应仅因名称含“嗅探”就认为一定更快。
配置源见 [sniffing 生成](../../shadowsocks/scripts/ss_xray_config.sh#L104)。

## 7. Xray 自定义 JSON：保留与丢弃

### 7.1 主运行不是原样运行整份 JSON

[create_v2ray_json](../../shadowsocks/ss/ssconfig.sh#L1164) 解码用户 JSON 后，只取：

1. 非空数组 `.outbounds`；
2. 若没有上述数组，则兼容旧式对象 `.outbound` 并包成数组。

最终配置是插件模板加上述出站数组。
用户 JSON 的其他顶层字段不参与主运行配置。

| 原 JSON 部分 | 正式运行结果 |
|---|---|
| `outbounds` | 保留数组内容；仍须通过本包核心校验 |
| 老式 `outbound` | 转为单元素 `outbounds` |
| 出站内部 streamSettings/settings 等 | 随 outbound 保留 |
| `inbounds` | 丢弃，按本插件端口重建 |
| `log` | 丢弃，使用插件日志设置 |
| `policy` | 丢弃，使用插件统一 policy |
| `routing`、balancer | 顶层丢弃，不按原路由执行 |
| `dns` | 顶层丢弃 |
| `api`、`stats`、`observatory` 等 | 顶层丢弃；核心还可能没有相应模块 |

具体抽取与合并见 [outbounds 处理](../../shadowsocks/ss/ssconfig.sh#L1224)。
多条出站不是自动负载均衡：没有对应 routing 时，不能按原设计选择后续出站。
仅添加一个 freedom 或 blackhole 出站，也不意味着会自动获得直连/阻断规则。

### 7.2 自定义 JSON 会做核心预检

正式运行对组装后的配置执行 `xray run -test -config=...`。
成功结果使用“配置内容 MD5 + 核心文件字节数”缓存。
相同签名会复用成功结果，减少启动开销。
见 [预检缓存](../../shadowsocks/ss/ssconfig.sh#L1256)。

字节数不是二进制身份；同大小替换核心可能错误复用旧预检。
若优化这部分，可用版本加构建指纹或文件 hash 标识核心。
不能把内容 MD5 的使用直接等同于安全校验，它目前主要承担变化检测。

### 7.3 手动配置与自定义配置预检不对称

手动生成路径主要依赖生成器检查及实际进程启动后的监听检查。
自定义 JSON 另有显式 `-test`。
因此 WS + Reality 之类“语法能生成、核心组合不支持”的错误，手动路径会更晚暴露。
可以考虑共享核心预检及稳定的错误输出，但要控制弱 CPU 设备上的重复启动开销。

### 7.4 webtest 对自定义 JSON 的处理不同

测速脚本保留原 JSON 的顶层结构，只用一个 `webtest-socks` 入站替换全部 inbounds。
该入站监听 `127.0.0.1:23458`，`udp=false`。
原 routing、DNS、policy 等在测速配置中仍在，而在正式运行中会被丢弃。
见 [webtest 自定义 JSON](../../shadowsocks/scripts/ss_webtest.sh#L250)。

所以自定义节点 webtest 成功不能证明正式运行采用相同出站路由和 DNS。
反过来，原 JSON 中包含本包禁用模块时，测速可能失败，而主配置因丢弃顶层字段成功。
这是一项可复现的配置契约差异，适合优先统一或显式标注。

### 7.5 退役聚合节点

保留的历史聚合识别会检查 `xagg_meta` 及特定 `xagg_` 数字标签。
主运行和 webtest 都在相关入口阻止旧聚合节点被当作普通节点启动。
不要把所有包含 blackhole 的 JSON 都叫旧聚合，也不要把所有含 `xagg` 的任意文本都泛化拒绝。
精确识别规则见 [ss_xray_is_retired_aggregate](../../shadowsocks/scripts/ss_xray_config.sh#L7)。

Koolgame 的历史 `type=2` 在正式应用入口直接熔断。
旧 HAProxy 节点的识别要求相应 SS/SSR/SS2022 类型、回环端点及保存的旧负载均衡端口相符。
它不是把所有用户自行部署的本机代理都判成旧聚合。
这三类退役路径在生成 DNS 配置和代理规则前停止，并发布未启动原因。
见 [HAProxy 识别](../../shadowsocks/ss/ssconfig.sh#L513)及 [统一退役熔断](../../shadowsocks/ss/ssconfig.sh#L3338)。

## 8. DNS7：借用 Xray UDP 转发，不是 Xray 内置 DNS 应用

DNS 模式 `7` 只允许普通/自定义 `type=3` Xray，排除 SS2022。
其他协议选择它会归一为 DNS 模式 `3`。
回国模式先强制切到 DNS `8`。
见 [DNS 模式归一](../../shadowsocks/ss/ssconfig.sh#L661)。

DNS7 生成一个 dokodemo-door UDP 入站：

- 本地端口 `7913`；
- 固定上游目标 `8.8.8.8:53`；
- `network=udp`；
- `followRedirect=false`；
- 模板没有显式 `listen` 字段。

这条路径是把 DNS UDP 数据报经普通代理出站转发。
它没有建立顶层 Xray `dns` 应用，也没有使用 `protocol=dns` 出站。
因此当前裁剪核心禁用那些模块，并不能直接推导出 DNS7 不可用。
见 [DNS7 模板](../../shadowsocks/ss/ssconfig.sh#L1172)与 [公共 DNS 入站](../../shadowsocks/scripts/ss_xray_config.sh#L116)。

DNS7 基础配置不带常规 `23456` SOCKS。
为出口 IP 探测，启动器尝试给同一核心追加临时 `in-exit-probe` SOCKS 入站。
先试 `23456`；占用时选择一个 `40000 + PID % 16000` 的端口并检查。
临时组合启动失败则清理该进程，回到原始 DNS7 配置。
见 [ss_start_optional_socks](../../shadowsocks/ss/ssconfig.sh#L1758)。

透明 UDP 关闭时，DNS7 的 `7913` 仍是独立需要的 UDP 监听。
不能只检查 `3333/UDP` 来判定 DNS7 是否正常。
同样，DNS7 的目标端口为 53，不直接触发普通 Vision 的 UDP/443 专属限制。

## 9. VMess

VMess 手动字段与 VLESS 共用 transport、安全层和 Mux 表单。
用户对象写 `id`、`alterId`、`security`。
其中 `security` 是 VMess 内容加密选择，和外层 `streamSettings.security` 不是同一个字段。
后者决定 TLS/none 等 transport 安全层。

生成器拒绝 VMess + Reality。
可选 transport 仍限于手动生成器的 TCP、WS、gRPC。
TLS 的 SNI、fingerprint、allowInsecure 由公共逻辑写入。
透传 UDP 入站是否生成由 `mangle` 决定。

主运行与 webtest 都由 Xray 执行，区别主要是入站和运行环境。
webtest 只发 HTTPS 请求，不测试 VMess UDP 数据报。
对象生成见 [VMess 用户及 vnext](../../shadowsocks/scripts/ss_xray_config.sh#L86)。

## 10. Trojan 与 Trojan-Go

### 10.1 Trojan

保存为 `type=4`、`trojan_binary=Trojan`。
字段主要是 server、port、password、trojan_sni、allowinsecure、fingerprint。
生成器强制外层 TLS，默认 TCP。
出站是 Xray 的 `trojan`，服务器列表使用 address/port/password。

主运行调用 `xray run -config=/koolshare/ss/v2ray.json`。
启动环境使用与 VLESS 相同的 Go 内存设置。
TCP `3333`、SOCKS `23456` 和按需 UDP `3333` 使用公共入站。
见 [create_trojan_json](../../shadowsocks/ss/ssconfig.sh#L1283)和 [start_trojan](../../shadowsocks/ss/ssconfig.sh#L1829)。

### 10.2 Trojan-Go

保存为 `type=4`、`trojan_binary=Trojan-Go`，但**不启动包内 `trojan-go`**。
生成器输出本包 Xray 扩展的 `protocol="trojan-go"` 出站，按标志选择 TCP 或 WS。
它与普通 `protocol="trojan"` 是不同入口，不能假设官方完整 Xray 有相同扩展。
WS path 非空且没有前导 `/` 时会补 `/`。
TLS ALPN 固定 `http/1.1`。

Mux 使用 `trojanGoMux`，包括 enabled、concurrency、`idle_timeout=60`。
标准 Xray Mux 明确关闭，避免把两种复用混用。
是否能与用户的具体 Trojan-Go 服务端版本互通还需要真实握手验证。
见 [Trojan-Go 生成](../../shadowsocks/scripts/ss_xray_config.sh#L43)和 [启动函数](../../shadowsocks/ss/ssconfig.sh#L1845)。

### 10.3 UDP 与测试边界

这两种类型均在插件透明 UDP 支持名单中。
加入支持名单只说明会生成入站、检查监听并允许安装规则。
服务端是否启用 UDP、网络是否限制以及实际目标是否回应仍需另外验证。
webtest 走 TCP HTTPS，不能作为 Trojan UDP 可用性证据。

## 11. SS、SSR、simple-obfs、SS2022

### 11.1 SS-libev 与 SSR 配置

[ss_libev_write_config](../../shadowsocks/scripts/ss_xray_config.sh#L133) 输出 server、server_port、local_address、local_port、password、timeout、method。
server_port 必须是 `1–65535` 的整数。
默认 timeout 是 `600`。
SSR 额外写 protocol、protocol_param、obfs、obfs_param。

主配置保存到 `/koolshare/ss/ss.json`。
TCP/UDP 主入口为 `0.0.0.0:3333`。
SS 调用 `ss-redir`，SSR 调用 `rss-redir`，需要透明 UDP 时附加 `-u`。
pidfile 是 `/var/run/shadowsocks.pid`。
见 [start_ss_redir](../../shadowsocks/ss/ssconfig.sh#L1038)。

### 11.2 主 SOCKS 是另一进程

当 DNS 或探测需要 SOCKS 时，SS/SSR 可额外启动 `ss-local` / `rss-local`。
使用同一节点配置，监听 `23456`，pidfile 为 `/var/run/sslocal1.pid`。
它与 `ss-redir` 是不同进程，不应仅凭一个正常就判断另一个正常。
见 [start_sslocal](../../shadowsocks/ss/ssconfig.sh#L635)。

### 11.3 simple-obfs

插件选择 `2` 且参数非空时加 `--plugin obfs-local --plugin-opts ...`。
这条 SIP003 混淆路径用于 TCP。
主透明 UDP 能力检查会关闭该组合的 UDP 接管。
不能把原始 SS 支持 UDP 直接推广到带 simple-obfs 的整个链。

历史 v2ray-plugin 选择 `1` 在当前启动路径被拒绝。
这是插件支持矩阵的退役/收缩，不是 simple-obfs 的别名。
见 [libev 插件启动分支](../../shadowsocks/ss/ssconfig.sh#L1038)。

### 11.4 SSR 的混淆与 UDP

SSR 类型仍被允许参与透明 UDP。
对非 plain obfs 的组合，脚本给出兼容性警告。
警告没有等价于一次远端 UDP 验证，也不保证所有 protocol/obfs 组合都能转发。
审核 SSR 节点应记录具体 protocol、obfs、服务端版本，不能只给“SSR 支持”结论。
相关检查见 [SSR UDP 提示](../../shadowsocks/ss/ssconfig.sh#L223)。

### 11.5 SS2022 与 none

SS2022 交给 Xray `shadowsocks` outbound。
配置写 method、password、address、port；不额外使用 TLS/Reality。
网络字段虽为 TCP，Shadowsocks 协议仍有其 TCP/UDP 出站语义，不能据此把所有 SS UDP 叫 UDP-over-TCP。
本插件通过 UDP dokodemo 和所选 SS 方法的核心实现完成转发。

`none` 方法也走这一启动器，它的安全性质应按 none 本身解释。
独立 SOCKS5 页面使用的仍是 ss-local，不会自动复用主节点的 SS2022 Xray 提升逻辑。
见 [create_ss2022_json](../../shadowsocks/ss/ssconfig.sh#L1313)和 [start_ss2022](../../shadowsocks/ss/ssconfig.sh#L1910)。

## 12. Naive

Naive 保存为 `type=5`，字段为 server、port、naive_protocol、naive_user、password。
生成器仅接受 `https` 或 `quic`。
用户名和密码先用 URI 编码，再进入代理 URL。
见 [ss_naive_write_config](../../shadowsocks/scripts/ss_xray_config.sh#L122)。

主配置使用 `redir://0.0.0.0:3333`。
另有 SOCKS 配置用于 `127.0.0.1:23456`。
启动器优先尝试同一 Naive 进程同时带透明 TCP 和用于探测的 SOCKS 监听。
组合失败时回到原有透明 TCP 配置，DNS 如需 SOCKS 再走相应处理。
见 [create_naive_json](../../shadowsocks/ss/ssconfig.sh#L1302)和 [start_naiveproxy](../../shadowsocks/ss/ssconfig.sh#L1862)。

`https` 外层为 TLS/TCP，`quic` 外层使用 UDP/QUIC。
外层选择 QUIC 不意味着插件接管 LAN 客户端的任意 UDP。
当前支持矩阵不给 Naive 透明 UDP `3333`，启动就绪也只检查 TCP。
webtest 采用 `socks://127.0.0.1:23458`，测试代理承载的 HTTPS 请求。

## 13. Hysteria2

### 13.1 类型与节点独立参数

HY2 借用 `type=4`，通过 `trojan_binary=Hysteria2` 区分。
通用字段包含 endpoint、port、password、trojan_sni、allowinsecure。
高级参数保存在每节点的 `hy2_json`、`hy2_cc_mode`、`hy2_fast_open`、`hy2_lazy`。
它们不应再被解释为所有 HY2 节点共享的一份高级配置。

[ss_hy2.sh](../../shadowsocks/scripts/ss_hy2.sh#L1) 负责初始化、加载及旧共享字段迁移。
迁移先写 pending 记录，再写节点字段，成功后才移除共享来源。
恢复过程检查已有字段，避免用旧迁移内容覆盖后来编辑过的独立值。

### 13.2 基础配置

```text
server: 节点地址与端口
auth: 节点密码
tls:
  sni: 节点指定名称
  insecure: 显式开关
fastOpen / lazy: 节点开关
socks5.listen: 127.0.0.1:23456
tcpRedirect.listen: 0.0.0.0:3333
```

主生成器对服务器、端口、非空密码和布尔开关进行验证。
地址验证允许相应格式的域名、IPv4 和方括号 IPv6；这不等于整个 IPv4 透明链路已有完整 IPv6 支持。
高级 JSON 先验证后合并，最终配置再次验证并移动到正式文件。
见 [create_hy2_json](../../shadowsocks/ss/ssconfig.sh#L1610)。

### 13.3 高级 JSON 的允许范围

仅接受 `obfs`、`congestion`、`bandwidth` 这几类高级项。
不是让任意 Hysteria 客户端配置覆盖监听地址或追加透明 UDP。
带宽字符串要求正整数加 `mbps`。
congestion 需要可识别的 v2.8.1+ 核心；gecko 需要 v2.9.2+。
当前清单中的核心为 v2.14.0，但校验仍保留版本门槛。
见 [高级 JSON 校验](../../shadowsocks/ss/ssconfig.sh#L1441)。

| 选择模式 | 归一行为 |
|---|---|
| brutal | 没有 bandwidth 时补 `100 mbps` 上行、`200 mbps` 下行 |
| bbr | 删除 bandwidth；仅保留符合规则的 BBR profile |
| reno | 删除 bandwidth，设置 congestion type 为 reno |

这些是配置默认值，不是根据用户真实宽带测速得出的速率。
选 Brutal 时应按链路容量和设备资源验证，不能把默认 100/200 当作万能最优参数。
见 [拥塞控制归一](../../shadowsocks/ss/ssconfig.sh#L1504)。

### 13.4 明确禁止 udpTProxy

最终配置白名单不含 `udpTProxy`，并显式要求该键不存在。
主 UDP 支持检查还会把 HY2 的 UDP 同步归零。
这与此设备平台的透明 UDP 接入方案有关，不能由“HY2 天生走 UDP”推翻。
见 [最终校验](../../shadowsocks/ss/ssconfig.sh#L1564)。

HY2 的外层 QUIC/UDP 承载的是当前配置接入的流量。
本插件这里主要接入透明 TCP 与 SOCKS；并没有因此接管 LAN 游戏 UDP。
若将来尝试开放透明 UDP，必须先验证目标内核、socket 接管和回程能力，不能只加一个配置键。

### 13.5 实际启动

设置 `QUIC_GO_DISABLE_ECN=true`。
调用 `hysteria -c /koolshare/ss/hysteria.json -l error --disable-update-check`。
就绪要求该进程拥有 TCP `3333` 和 `23456`，没有 UDP `3333` 要求。
见 [hy2_spawn](../../shadowsocks/ss/ssconfig.sh#L1876)。

webtest 也使用 Hysteria 核心，但只配置独立 SOCKS 测试入口。
它具有自己的配置校验代码，后续协议字段改动要避免正式运行和测试两套校验漂移。
共用节点读取不等于所有生成与校验逻辑已经完全共用。

## 14. AnyTLS：本仓可核对的 Go overlay

### 14.1 构建与实现范围

AnyTLS 二进制版本为 `v0.0.13-merlin.1`。
构建锁记录上游提交、Go 版本、目标架构、overlay hash 和最终二进制 hash。
目标为 `linux/arm GOARM=5 CGO_ENABLED=0`。
见 [build-lock.json](../../tools/anytls/build-lock.json#L1)。

本仓 overlay 修改客户端入口和 Linux TCP REDIRECT 接入。
协议与会话实现来自锁定的上游版本，不能说本仓两份 Go 文件包含完整 AnyTLS 协议实现。
源文件为 [main.go](../../tools/anytls/main.go#L23)和 [redirect_linux.go](../../tools/anytls/redirect_linux.go#L18)。

### 14.2 实际参数

```text
anytls
  -socks 127.0.0.1:23456
  -nat 0.0.0.0:3333
  -s 原始节点地址:端口
  -p 节点密码
  [-sni 指定名称]
  [-insecure]
```

这是参数形状，不是建议把真实密码打印进日志或复制到公开报告。
正式运行日志追加到 `/tmp/anytls.log`。
就绪检查要求本次进程同时拥有两个 TCP 监听。
见 [start_anytls](../../shadowsocks/ss/ssconfig.sh#L1896)。

### 14.3 TLS 行为

使用 `tcp4` 连接服务器，IPv6 字面地址被显式拒绝。
SNI 默认服务器 hostname，可以由 `-sni` 覆盖。
使用系统 CA 池，可通过程序级 `-ca` 追加 PEM；当前插件启动参数没有暴露这个 CA 选项。
默认验证证书，只有显式 `-insecure` 才关闭验证。
TLS 最低版本为 1.2，握手设置 10 秒 deadline，成功后清除 deadline。
见 [AnyTLS TLS 配置与拨号](../../tools/anytls/main.go#L62)。

缺少 CA 时程序会告警，而不是自动转为 insecure。
因此“本地两个端口起来了”仍可能随后遇到证书/握手失败。
节点密码先做 SHA-256 后交给会话层；这不是对所有网络认证细节的完整证明。

### 14.4 TCP 原目的地址恢复

REDIRECT overlay 通过 `SO_ORIGINAL_DST` 读取 IPv4 原目的地址。
验证地址族、结构长度和非零端口。
若目的地址与本地监听地址相同则拒绝，避免把错误接入默认为监听端点导致循环。
随后创建代理连接并双向复制。
见 [originalDestination](../../tools/anytls/redirect_linux.go#L18)。

该 overlay 没有 UDP TPROXY 监听或 UDP 原目标恢复实现。
因此 AnyTLS 上游协议可能具有的其他能力，不能自动算作此插件的透明 UDP 能力。
webtest 使用同一二进制的 SOCKS 入口，不带 `-nat`。

## 15. 独立 SOCKS5 服务

独立功能位于 [ss_socks5.sh](../../shadowsocks/scripts/ss_socks5.sh#L24)，使用 `ss_local_*` 字段。
它不借用当前主代理 Xray 的 SOCKS，也不与主节点类型自动同步。
实际调用 `ss-local`，监听地址为 `0.0.0.0`，端口由用户配置。

timeout 默认 `600`，校验为合法正整数。
无插件时附加 `-u`；simple-obfs 时要求参数并且不附加 `-u`。
其他插件类型会被拒绝。
启动就绪主要检查配置的 TCP 端口。

| ACL 值 | 传入配置 | 含义 |
|---|---|---|
| `1` | `gfwlist.acl` | 独立 SOCKS 的域名/IP ACL |
| `2` | `chn.acl` | 默认代理，列表内地址绕过 |
| 其他 | 无该 ACL 参数 | 按自身基础配置运行 |

`chn.acl` 与主透明分流的 `chnroute.txt` 是不同文件，当前不是同一个实时集合。
独立 SOCKS 国内绕过结果因此可能与主透明代理不同。
这是独立服务的架构边界；详细国内 IP 规则见分流章节。

独立服务使用 `/var/run/ss_local.pid`。
停止时核对 PID、进程名和命令行中的该 pidfile 后再终止。
这比主生命周期的全局同名进程清理更有明确所有权。
见 [kill_socks5](../../shadowsocks/scripts/ss_socks5.sh#L11)。

## 16. 公共端口、就绪与退出

### 16.1 端口归属表

| 端口 | 用途 | 典型进程 | 重要边界 |
|---|---|---|---|
| TCP `3333` | 透明 TCP | redir / Xray / Naive / HY2 / AnyTLS | 非远端握手验证 |
| UDP `3333` | 透明 UDP | redir / Xray | 仅能力允许且档位需要时 |
| TCP `23456` | 主 DNS/探测 SOCKS | 主核心或 SS local 进程 | DNS7 基础配置没有它 |
| UDP `7913` | 国外 DNS 本地入口 | 对应 DNS 程序或 DNS7 Xray | 不等于透明 UDP `3333` |
| TCP `23458` | webtest 专用 SOCKS | 当前测速核心 | 单任务锁保护 |
| `40000 + PID % 16000` | 可选探测 SOCKS | DNS7 Xray / Naive | 仅在默认端口占用且适用时 |
| 用户指定端口 | 独立 SOCKS5 | 独立 ss-local | 另有配置、pidfile、ACL |

### 16.2 就绪检查已检查进程所有权

[ss_socket.sh](../../shadowsocks/scripts/ss_socket.sh#L19) 获取 PID starttime，排除退出或僵尸进程。
通过 `/proc/<pid>/fd` 的 socket inode 与 `/proc/net/tcp`、`udp` 匹配端口。
它不是只运行一次 `netstat | grep 3333`，也不会把其他进程占用同端口当作本次成功。
透明 UDP 还要求通配地址监听，避免回环监听被误当作可接收 LAN 流量。

等待最多采样 10 次，间隔约 1 秒，要求连续两次完整满足目标监听。
成功后记录进程身份供后续状态和探测使用。
见 [ss_wait_core_ready](../../shadowsocks/scripts/ss_socket.sh#L98)。

这是可靠的本地启动检查，但仍只证明本机进程和 socket。
它不证明节点密码、Reality 认证、服务器 UDP 转发或目标回复。
UDP runtime 状态中的监听/规则证据应按这个界限理解。

### 16.3 主流程与失败清理

正常应用顺序是先生成配置并启动核心，再启动 DNS、重启 dnsmasq、加载防火墙。
核心缺少必要监听会打印错误并进入 `close_in_five`。
Xray 失败时会读 `/tmp/v2ray_log.log` 尾部辅助定位。
AnyTLS 提示查看自己的日志；HY2/Naive 的日志与失败可见性不完全相同。

[kill_process](../../shadowsocks/ss/ssconfig.sh#L405) 对若干主核心仍按可执行文件名全局清理。
Xray、Naive、Hysteria、AnyTLS 等同名进程可能一并受到影响。
这是与当前 webtest 按 PID/starttime 定向清理不同的生命周期策略。
若以后支持同设备并行多实例，必须先解决进程所有权，不能只改监听端口。

## 17. 内存、超时与性能解释

### 17.1 Xray policy

| 项 | 当前值 | 解释边界 |
|---|---|---|
| handshake | 4 | 核心 policy 的握手限时设置，不代表整条公网连接总耗时上限 |
| connIdle | 180 | 空闲会话策略；可影响 UDP 会话承载的生命周期 |
| uplinkOnly | 1 | 半关闭阶段相关参数 |
| downlinkOnly | 2 | 半关闭阶段相关参数 |
| bufferSize | 4 | policy 缓冲参数，单位按核心语义为 KiB |
| levels | 0、1 | 手动 VLESS 使用 level 1，其他默认级别也覆盖 |

主手动配置和主自定义配置都采用这组值。
自定义 JSON 原 policy 不会覆盖它。
配置源见 [公共 policy](../../shadowsocks/scripts/ss_xray_config.sh#L108)。

先前同核心回环实验用短 connIdle 比较：同一 UDP 源/目的、间隔 4 秒时，2 秒空闲策略导致新外层连接，10 秒策略保留原连接。
该结果说明 policy 与 UDP 承载会话有关，不能扩大成精确的 180 秒实机回收结论。
实际还受业务包频率、核心实现、异常和服务端行为影响。

### 17.2 Go 运行时设置

[ss_xray_memlimit](../../shadowsocks/ss/ssconfig.sh#L1133) 根据 `/proc/meminfo` 的 MemTotal 选择：

| MemTotal 阈值 | GOMEMLIMIT |
|---|---|
| 大于 600000 kB | `256MiB` |
| 大于 300000 kB | `160MiB` |
| 其余 | `80MiB` |

Xray 主运行和自定义预检设置 `GOGC=50`。
GOMEMLIMIT 是 Go 运行时软内存目标，不是进程 RSS 的硬上限。
低内存目标和更频繁 GC 可能减少堆保留，也可能增加 CPU 与尾延迟。
`bufferSize=4` 也可能改变吞吐与内存取舍，不能单凭值小称为性能优化完成。

webtest 直接启动 Xray，没有显式施加同一组 GOMEMLIMIT/GOGC。
它又只发少量 HTTPS 请求，所以不能代替主运行高并发和 UDP 负载测试。
系统层还有文件描述符与内存设置，见 [系统运行参数](../../shadowsocks/ss/ssconfig.sh#L3054)。

### 17.3 适合真实设备观察的指标

Reality/UDP 性能评估至少应同时观察 CPU、RSS、GC/错误日志、并发连接、conntrack 和吞吐。
对游戏或实时音视频，还需要延迟分位数、抖动、丢包与恢复时间。
对浏览器应分开记录 HTTP/2 TCP 和 HTTP/3 QUIC，避免自动回退掩盖实际路径。
只看一次网页最低耗时不足以选择 buffer、Mux、connIdle 或 UDP 档位。

## 18. Ping、webtest 与正式运行不是同一种测试

### 18.1 Ping

[ss_ping.sh](../../shadowsocks/scripts/ss_ping.sh#L18) 对节点服务器地址运行 IPv4 ICMP ping。
按选项发送 10、20、50 个包，解析平均时延和丢包。
它没有建立 VLESS、Reality、Trojan 或其他代理握手。
服务器禁 ICMP 可以 ping 失败但代理正常；能 ping 通也不证明节点认证正常。

### 18.2 webtest 的请求

使用独立核心的 SOCKS `127.0.0.1:23458`。
curl 使用 `--socks5-hostname`，让代理处理目标域名。
请求为 HTTPS HEAD，目标是 Google/gstatic 的 generate_204 路径。
单次连接和总超时都是 5 秒。
curl `-k` 跳过的是测试目标 HTTPS 证书验证，不会自动关闭代理节点 TLS/Reality 校验。
见 [curl_probe](../../shadowsocks/scripts/ss_webtest.sh#L68)。

返回码只接受 200、204、301、302 且 curl exit code 为 0。
先做一次预热，再做三次计分请求。
最终优先取后两次最优值，无可用值才回退第一计分结果。
这是趋向稳定最佳状态的响应耗时，不是完整统计平均值、p95 或纯网络 RTT。
见 [计分流程](../../shadowsocks/scripts/ss_webtest.sh#L152)。

### 18.3 并发、身份与停止

webtest 用 `flock` 保证只有一个任务占用固定测试端口。
使用私有临时目录，文件权限收紧。
启动的子进程关闭继承锁 FD，防止父任务结束后锁被核心继续占有。
见 [webtest 锁与快照](../../shadowsocks/scripts/ss_webtest.sh#L14)。

发布结果前重新比较节点记录；节点在测速期间变动则丢弃旧结果。
结果附带 profile，使页面能在后续编辑后使旧分数失效。
见 [ss_webtest_publish](../../shadowsocks/scripts/ss_webtest.sh#L655)。

停止时保存 PID 与 starttime，先正常终止，再做有界强制清理。
对 SIP003 插件子进程也记录身份，避免按名字误杀其他服务。
见 [ss_webtest_stop_core](../../shadowsocks/scripts/ss_webtest.sh#L667)。

### 18.4 仍然存在的测试差异

| 项目 | 正式透明代理 | webtest |
|---|---|---|
| 入口 | REDIRECT / TPROXY / DNS | 独立 SOCKS |
| iptables/ipset/ACL | 决定是否进入核心 | 没有覆盖相同 LAN 转发路径 |
| UDP | 按档位与协议 | HTTPS 测试不覆盖 |
| 自定义 JSON 顶层 | 丢弃、重建模板 | 除 inbounds 外大多保留 |
| 节点 bootstrap | 主配置选择的 resolver/pin | SS/SSR 测速显式使用 114.114.114.114；其他按各生成路径 |
| Xray Go 参数 | 主运行显式设置 | 未显式设置同一组参数 |
| 负载 | 真实多客户端 | 少量顺序请求 |

测速可以帮助排除明显不可用节点，但不能作为“TCP 与 UDP 同步链路全部通过”的结论。
要验证完整路径，应从 LAN 设备发起可控 TCP/UDP，并同时观察规则命中、核心日志、服务端和目标回复。

## 19. 二进制与平台矩阵

[binary-manifest.json](../../tools/binary-manifest.json#L1) 是当前打包版本和来源清单。
目标平台为 Netgear R7000 / Merlin 380 家族 / ARMv7 / Linux 2.6.36.4。
ELF、文件大小和 hash 检查能确定包中是什么文件，不能代替设备运行验证。

| 二进制 | 清单版本 | 本插件主要用途 |
|---|---|---|
| xray | v26.6.1 | VMess/VLESS/Trojan/Trojan-Go/SS2022 与自定义出站 |
| hysteria | v2.14.0 | HY2 |
| naive | v127.0.6533.64-1 | Naive |
| ss-local / ss-redir / ss-tunnel | v3.3.6 | SS、DNS 辅助、独立 SOCKS |
| rss-local / rss-redir | source-package | SSR；不要从模糊 banner 推造版本 |
| obfs-local | source-package | simple-obfs |
| anytls | v0.0.13-merlin.1 | 本地 overlay 的 AnyTLS 客户端 |
| trojan-go | v0.10.10 | 包中存在，当前节点启动不用它 |

SS-libev 构建针对 arm-uclibc-linux-2.6.36，需要固件对应 uClibc 环境。
UPX 压缩后的 ELF 表头本身不能充分证明所有运行依赖。
一些辅助工具还有固件库依赖；因此代码使用 `/proc` 验证 socket 的做法比依赖某个 netstat 输出更稳定。

Xray 文件 SHA-256：`7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`。
AnyTLS 文件 SHA-256：`90c278d5412c7de5eb22ef229eef61bf4ac310beecec8317345f5398089abbe1`。
若二进制变更，即使版本文本没变，也应重新评估能力与实验结论。

## 20. 当前优化点与已修复历史

### 20.1 当前仍值得优先处理

| 优先方向 | 当前事实 | 合理的优化边界 |
|---|---|---|
| Vision 与 UDP/443 一致性 | 警告存在，仍会把命中流量送向拒绝路径 | 能力感知提示/精确回退；不悄悄改 flow |
| transport/security 兼容性 | WS + Reality 可生成但核心拒绝 | UI、导入、生成器、预检共用矩阵 |
| 自定义 JSON 运行/测速契约 | 两者顶层保留规则不同 | 统一生成或明确限制与结果语义 |
| 自定义多 endpoint | 只 bootstrap 第一出站第一节点 | 扩展前先补端点枚举与防循环 |
| 预检缓存身份 | 配置 MD5 + 核心字节数 | 采用可靠构建/内容身份 |
| 主核心进程所有权 | 主停止仍大量按名字清理 | 逐步与 PID/starttime 所有权统一 |
| 性能验证 | 固定小缓冲、内存与空闲参数 | 根据实机负载测量后再调 |
| HY2 校验共享 | 正式运行与 webtest 各有校验实现 | 共用能力表和公共验证，减少漂移 |

新增 XHTTP、HTTPUpgrade、KCP、Reality 扩展字段等不能只在页面追加一个选项。
需要从节点导入、字段保存、当前节点快照、JSON 生成、核心能力、webtest、状态文案贯通验证。
哪些模块可补齐、哪些已被裁剪或不值得在目标设备恢复，由 05 的 Source 对照结论进一步划界。

### 20.2 5.4.1 已修复，不能再列为当前故障

旧版手动 Xray 生成函数在 sniffing 关闭时可能以最后一个条件命令的失败状态返回。
调用方会把“配置已写出但函数返回 1”解释为生成失败，从而关闭插件。
5.4.1 已改成明确 `if` 日志分支，函数末尾增加 `return 0`。
证据见 [日志分支](../../shadowsocks/ss/ssconfig.sh#L1161)和 [成功返回](../../shadowsocks/ss/ssconfig.sh#L1280)。

这个修复与 Vision UDP/443、WS + Reality、测速配置差异是不同问题。
不能因为一个已修复就推导其他链路全部验证通过，也不能继续用旧失败复现给 5.4.1 定罪。

### 20.3 本章验证范围

本章重新核对了 5.4.1 当前源代码、生成器、启动参数、socket 检查与二进制清单。
引用的核心行为实验有独立证据章，并保留“配置测试”“本机拨号”“端到端”的区分。
本轮没有在真实 R7000 上重启插件或调整任何 UDP/ACL/DNS 选项。
没有把静态源码分析写成公网 Reality、游戏 UDP 或长期负载稳定性的已完成验证。
