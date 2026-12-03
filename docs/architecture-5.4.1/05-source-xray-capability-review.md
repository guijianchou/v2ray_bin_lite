# 05 Source 原始项目对照与 Xray 内核能力取舍

> 对照对象：当前插件 **5.4.1 / 044ef42**、本地 `Source/v2ray_bin-main` 插件 **4.38.3**、包内 Xray **26.6.1 / 7680237-dirty**，以及官方 `v26.6.1` 标签源码。日期：2026-12-02。返回[总览](../architecture-5.4.1.md)；实验记录见 [06 二进制证据](06-xray-binary-evidence.md)。

## 1. 针对 VLESS + Reality + Vision 的结论

当前值得优先完善的是已有主链的一致性：**DNS/bootstrap 一致性、TCP/RAW + Reality + Vision 的参数校验、测试和实际运行配置一致、UDP 计数错误处理与过期状态过滤**。这些主要是插件控制层工作，不要求先换核心。后续 [08 复核章](08-verified-findings.md) 已按用户保留普通 Vision 的前提补充隔离复现，[10 最终建议](10-final-recommendations.md) 结合实机补充确定推荐方向；普通 Vision 对 UDP443 的拒绝不是已确认的插件转发缺陷。

`allowInsecure` 的截止时间限制确实存在于官方同版本源码；本包绕过该截止限制，继续保留 `allowInsecure` 跳过普通证书校验的兼容行为，而且支持证书指纹校验。**这个 TLS 兼容补丁不决定 Reality 能否工作**：本项目 Reality 出站生成的是 `realitySettings`，不使用 `tlsSettings.allowInsecure`。

这份核心不是“完整官方 Xray 仅改一个日期条件”。它是 `merlin_client` 裁剪构建，还增加了原官方没有同名协议入口的 Trojan-Go 支持。DNS、FakeDNS、统计/API、部分协议与通用路由条件被明确禁用。扩展功能之前必须知道缺的是页面字段、插件接线、编译模块还是 Linux 能力。

## 2. 先建立四份基线，避免把 Source 当成核心源码

| 基线 | 当前可确认内容 | 不能由此确认 |
|---|---|---|
| 当前 `shadowsocks/` | 5.4.1 插件脚本、页面、资源与二进制 | 用户路由器此刻已安装相同内容 |
| 本地 `Source/v2ray_bin-main/shadowsocks/` | 原始插件快照，版本 4.38.3 | 它就是上游最新 HEAD，或每个行为都比本分支正确 |
| `Source/.../380_armv5/xray/v26.6.1/xray` | 本地保存的第三方 ARM 二进制与 MD5 | 可重现的核心源码、补丁集、构建脚本 |
| 官方 Xray `v26.6.1` | 官方标签源码，commit `94ffd50060f1cfd5d7482ec90a23a92bdefdff68` | 它与 `7680237-dirty` 完全一致，或其所有模块都被编进当前包 |

给定 [cary-sas 发布提交](https://github.com/cary-sas/v2ray_bin/commit/c1217a2015a9d6becbe30c081ff859fb866f781f) 改了三个路径：`latest.txt`、v26.6.1 的 `md5sum.txt`、`xray` 二进制。该提交本身没有公布恢复 allowInsecure 的 Go 源码差异。

本地 [Source 说明](../../Source/v2ray_bin-main/380_armv5/readme.md#L10) 明确写了从 v26.5.9 起修改/重新编译、删除模块、增加 Trojan-Go WS。当前本地树没有对应 Xray Go 工程或补丁。检查远端完整树时遇到 GitHub API 限流，因此本文只对已取得的文件、给定提交、官方标签源码及实测二进制负责，不声称已穷尽作者其他仓库。

### 2.1 三份二进制完全一致

| 文件 | SHA-256 |
|---|---|
| 当前 `shadowsocks/bin/xray` | `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| `Source/v2ray_bin-main/shadowsocks/bin/xray` | 同上 |
| `Source/v2ray_bin-main/380_armv5/xray/v26.6.1/xray` | 同上 |

文件大小 `4,663,192` 字节；MD5 `ee610d539255b48913a65f5c8de829f8`，与给定发布提交中的记录一致。运行版本输出为：

```text
Xray 26.6.1 (Xray, Penetrates Everything.) 7680237-dirty (go1.26.4 linux/arm)
```

因此本地 Source 对照中，透明 UDP、保存、状态等差异主要来自插件层，不是当前包换了另一份 Xray。`dirty` 表示该构建包含工作树修改；版本号和短 commit 无法重建这些改动。

## 3. 原始插件到 5.4.1：链路逐项对照

源文件大小和改动数量只能帮助定位，不能直接作为功能优劣依据。下面比较的是入口、输出和失败处理。

| 链路 | Source 原始项目 | 当前 5.4.1 | 对常用 Reality 路径的意义 |
|---|---|---|---|
| 网页写配置 | 主页面与简单 `ss_config.sh` 包装 | 页面写队列、草稿基线、请求 ID、完整应用记录 | 降低切节点/多次保存使用混合配置的概率 |
| 配置读取 | 大量 DBus 实时读取混在生成过程 | 锁内冻结配置、请求过期判断 | 同一轮节点字段更一致 |
| 手动 Xray JSON | 长 heredoc 拼接字符串 | 公共 `ss_xray_outbounds()` 用 jq 参数编码 | 密码、路径、Host 等特殊字符更可靠 |
| Xray 配置预检 | 调用生成函数时手动/自定义均在末尾测试；WAN 可跳过生成 | 自定义按核心退出码测试并缓存，手动仅生成 | 应补回手动预检覆盖，同时补独立组合校验；原版预检也在停旧服务后 |
| Xray TCP/UDP 入站 | 一条 `network:tcp,udp` dokodemo 入站，缺少当前分离的 sockopt | TCP redirect 与 UDP tproxy 入站独立 | 透明 UDP 的核心接管语义明确 |
| Xray 启动成功条件 | 主要等待 `pidof xray` 非空 | 检查本次 PID/starttime 与所需端口归属 | 不能借旧进程或其他实例的监听报成功 |
| Vision + Mux | 原始模板可同时输出 | 非空 flow 时关闭 Mux，并向 stderr 提示 | 避免相互冲突，保证 stdout 是 JSON |
| 普通 Vision 的 QUIC | 没有当前明确提示 | 启用 UDP 接管时打印拒绝 UDP443 的提示 | 已提示，但尚未做到策略自动联动 |
| 传输选项 | 包含旧 h2、kcp 模板 | 表单生成器拒绝旧 h2/kcp，保留 TCP/WS/gRPC | h2 被核心移除；kcp 则是插件能力政策，不能混为一谈 |
| Xray 内存/超时 | 默认核心参数为主 | 按内存设置 GOMEMLIMIT、GOGC；level 0/1 策略 | 控制旧设备资源，仍需真机量化 |
| 节点解析 | 解析与地址替换路径较分散 | 共享 DNS 帮助函数、IPv4 校验、bootstrap 回退 | 改善失败处理，但核心再次解析的一致性仍有缺口 |
| UDP 规则 | 较简单 mangle 接管 | 候选端口、按 ACL 模式分发、RPDB 核验、失败降级 | 能区分配置期望与本机实际链路 |
| UDP 观测 | 旧加速状态页 | 新 `ss/cru/udp.sh`、owner/规则/计数/时间 | 观察透明路径，不再复活退役加速器 |
| 出口 IP | 无当前 generation 报告链 | 受控 SOCKS、双端点、代际发布 | 减少显示旧节点出口 |
| 日志 | 固件共享命令输出 | 主启停 ID、退出码、有限归档、动作标题 | 可定位哪次操作失败 |
| 核心更新 | 下载 MD5 后 kill/move 等流程 | 候选执行校验、锁内替换、恢复旧核心 | 更新失败恢复更完整，仍无签名能力清单 |
| 配置恢复 | 较简单导入 | 全文件预检、受管键、原快照与回滚 | 避免边读边损坏当前配置 |
| HY2 | 参数与旧全局字段耦合 | 独立节点 profile、校验、迁移；透明 UDP 禁用 | 不把 HY2 外层 QUIC 当作客户端 UDP 支持 |
| AnyTLS | Source 原二进制和启动链 | 本地 pinned overlay、TLS 校验、TCP redirect 适配 | 与 Xray 的修改独立维护 |
| 订阅/聚合/加速器 | 订阅、链接导入、Xray 聚合、HAProxy、旧 UDP 加速 | 相关入口与执行分支已退役 | 当前简化范围，不是所有功能都因核心而删 |
| 整包更新 | 上游在线包覆盖 | 本分支离线包；规则/核心仍单独更新 | 避免回到原始插件行为 |

关键证据：原 [Xray 生成](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1384)、原 [启动](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L2194)、原 [聚合生成](../../Source/v2ray_bin-main/shadowsocks/ss/ssconfig.sh#L1768)、当前 [共享生成器](../../shadowsocks/scripts/ss_xray_config.sh#L25)、当前 [入站/内存/配置](../../shadowsocks/ss/ssconfig.sh#L1119)、[生命周期章](01-ui-control-lifecycle.md)、[UDP 章](03-dns-firewall-udp.md)。

### 3.1 哪些原始功能不应因“原版有”就直接搬回

- 订阅/链接导入不受本次发现的 Xray 裁剪开关直接限制，但恢复它会重新引入解析、迁移、更新、去重与覆盖节点的完整控制链。
- 原始 Xray 本地聚合依赖特定 tags、routing 与 observatory；当前显式拒绝旧聚合标记。核心部分支持 balancer 不代表旧页面可直接恢复。
- 原版 h2 模板与当前核心不匹配，搬回页面不能修复已移除的传输。
- 原来的单条 TCP/UDP 入站不应覆盖当前分离的 redirect/tproxy 接管实现。
- 原版按进程名判断启动成功不能代替当前 owner/监听验收。
- 原版关于协议“最快/最稳定”的说明是使用评价，不是当前 R7000、当前节点的基准结果。

### 3.2 当前 README 中仍需按版本解释的旧说明

当前 README 同时保留了多次版本说明和旧架构解释，不能把整篇当作单一时间点的规范。以下内容在后续整理文档时应同步修订，本轮只在新文档说明：

| 旧说明位置 | 当前应采用的解释 |
|---|---|
| [“仅代理 QUIC”推荐](../../README.md#L313) | 对普通 Vision，UDP443 会在核心中被拒绝，需按 flow 选择适当策略，不能普遍推荐该档 |
| [“配置里没有 sniffing”](../../README.md#L386) | 5.4.1 有可选 HTTP/TLS 嗅探，默认关闭；实际是否生成取决于设置 |
| [“QUIC/443 按设计排除在实测之外”](../../README.md#L449) | 当前 UDP 探针也核验 QUIC 档的本地路径；这里的“探测”仍不是远端 QUIC 往返 |
| [“VLESS/VMess UDP 路径是通的”](../../README.md#L382) | 必须进一步区分 flow、传输、规则档位与远端回包，不能涵盖普通 Vision 的 UDP443 |

新文档没有改动 README 或历史审计。后续读者应优先采用本版逐项源代码解释。

## 4. allowInsecure：官方限制、修改版行为与 Reality 的关系

### 4.1 官方限制在哪里生效

官方 [TLSConfig.Build](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L701) 对 `allowInsecure=true` 判断当前 UTC 时间是否晚于 `2026-06-01 00:00:00`，超过后在**配置构建阶段**返回 removed-feature 错误，建议 `pinnedPeerCertSha256`。

这不是服务端在某一天统一断开所有旧客户端，也不是普通 TLS 完全停用。`allowInsecure=false` 的正常证书校验路径仍然存在。改用受信任证书、正确的验证名称或明确的 pin，是不同配置选择。

### 4.2 当前包保留了什么

本轮用当前 ARM 二进制在 QEMU 下执行，系统日期已晚于截止日期：

| 自签 TLS 测试条件 | 观测 |
|---|---|
| 常规验证，不设 pin，不允许不安全 | 握手被拒绝，服务端未收到 VLESS 载荷 |
| `allowInsecure=true` | TLS 成功，收到 44 字节解密后载荷 |
| `allowInsecure=false`，正确 `pinnedPeerCertSha256` | TLS 成功，收到 44 字节载荷 |
| `allowInsecure=false`，错误 pin | 握手被拒绝，无载荷 |

这组正反对照确认兼容开关仍有实际作用，并确认 pin 不是被 JSON 解析器忽略的装饰字段。实验只在本机环回，未发送实际用户流量，未完成远端 VLESS 业务。

### 4.3 对 Reality 的影响

当前生成器在 `security=tls` 时输出 `tlsSettings`，在 `security=reality` 时输出 `realitySettings`。Reality 分支只包含 serverName、fingerprint、publicKey、shortId、spiderX，**不会写 allowInsecure**。

Reality 的认证涉及服务端公钥/客户端 password 别名、shortId、时间与握手伪装等机制。其证书处理见官方 [Reality UClient](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/transport/internet/reality/reality.go#L117)。认证失败后可能进入目标站点相关路径，不能以“看到了一个正常网站证书”证明代理认证成功。

因此：

- 你继续使用正确配对的 VLESS + Reality + Vision，不需要为了 TLS 的时间门槛给 Reality 节点补一个普通 TLS pin。
- Reality 连接失败先检查 UUID、服务端地址/端口、serverName、publicKey/password、shortId、fingerprint、时钟、传输和 flow。
- 勾选 allowInsecure 不会纠正 Reality 公钥或 shortId 错误。
- 同一份核心中的普通 VLESS+TLS/Trojan/Trojan-Go 才直接涉及保留 allowInsecure 的行为。

### 4.4 可以补齐的 TLS 界面能力

当前普通表单生成的 TLS 对象没有 `pinnedPeerCertSha256` 与 `verifyPeerCertByName`。前者已经通过本包的正反握手验证，属于可补齐的插件字段；后者目前确认配置可接受，独立名称组合与运行语义仍需专项验证。

可设计为：

| 配置项 | 含义 | 需要贯通的路径 |
|---|---|---|
| `serverName` | 握手 SNI/默认验证名称，具体受核心策略影响 | 当前已有 |
| `pinnedPeerCertSha256` | 固定认可的证书 SHA-256 | 主表单、节点编辑、节点存储、生成器、测试、备份恢复 |
| `verifyPeerCertByName` | 显式证书名称验证选择 | 同上，并避免与 SNI 混为一个字段 |
| `allowInsecure` | 修改版保留的跳过普通验证兼容开关 | 已有；应清楚标识所属 TLS 分支 |

该版本 pin 使用 **证书 DER 的 SHA-256 十六进制字符串**；官方解析器接受冒号分隔的 OpenSSL 形式、逗号分隔多个值。它不是公钥 SPKI 的任意 Base64 值，也不是 Reality publicKey。轮换证书会影响 pin，需要按实际服务端生命周期维护。

官方 [TLS 验证实现](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/transport/internet/tls/config.go#L293) 区分 leaf pin 与 CA pin：叶证书命中可直接成功，CA pin 命中则替换信任根并继续相关验证。不能把 pin 与名称验证设计成两个总是简单叠加的独立开关。本包已经实测叶证书 pin 的正反路径，CA pin/名称组合尚未独立实测。

仅当用户确实控制/信任该证书来源时才能把它作为预期 pin；本文的实验 pin 来自自己生成的临时测试证书，不提供任何生产配置值。

## 5. 普通 Vision 与 UDP443：协议行为与可选策略

用户当前明确保留普通 Vision，暂不考虑 udp443 变体。本节保留能力对照，但不把更换 flow、提前 REJECT 或取消 TPROXY 接管列为必须修补项。当前已有 UI 提示，本地探针也明确只报告本机结构；具体复核见 [08](08-verified-findings.md)。

### 5.1 三层能力必须同时满足

```text
插件策略允许该 UDP 进入
  AND Linux TPROXY/RPDB/监听正常
  AND VLESS flow/传输/服务端允许该 UDP 请求
  => 才有可能完成代理 UDP 往返
```

“仅 QUIC”只处理第一层；UDP 绿色状态主要处理第二层。普通 Vision 的 UDP443 拒绝属于第三层。

### 5.2 官方源码与本包行为一致的局部证据

官方 [VLESS outbound](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L250)：

1. `xtls-rprx-vision-udp443` 设置允许 UDP443，并去掉 `-udp443` 后缀再进入 Vision 处理。
2. 普通 Vision 的 UDP 请求若目的端口为 443，返回 `XTLS rejected UDP/443 traffic`。
3. 检查发生在连接代理节点之后；不是一开始就避免所有外层连接成本。
4. TCP 请求还要求适合的底层连接类型；flow 配置解析成功不能替代该运行时条件。

本包再次进行的环回测试观察到：普通 Vision/443 已连上模拟节点 TCP，但没有写入 VLESS 请求并记录拒绝；普通 Vision/7777 与 udp443 变体/443 写出了 VLESS 载荷。测试故意隔离 flow 行为，不进行 Reality 握手，故不能宣称远端 Reality UDP 已实测通过。

### 5.3 两条合理产品路径

| 使用目标 | 协议策略 | 插件需要补什么 | 边界 |
|---|---|---|---|
| 保留普通 Vision，以 TCP 网页访问为主 | 对不允许的 QUIC 给明确失败/回落策略 | UI 联动、入口不送入必拒绝 flow、按模式/ACL 正确处理回落 | 不能只排除 TPROXY 而让海外 QUIC 意外直连 |
| 确实需要经代理访问 QUIC | 显式选择 `xtls-rprx-vision-udp443` | 能力说明、服务端与实机 QUIC 验收、清楚的状态证据 | 外层仍通常是 TCP，不保证 QUIC 更快 |

“关闭 UDP 等浏览器回落”也有条件：当前守卫覆盖特定主模式，存在 `ESTABLISHED` 先 RETURN、不同 ACL 与 IPv6 路径等边界。不能把它宣传为所有模式下统一防泄漏方案。

不建议默默把用户的普通 Vision 改成 udp443 变体。也不建议为了消除错误日志，直接取消核心保护而不改变插件语义。

### 5.4 非 443 UDP 与游戏

普通 Vision 不等于完全不支持游戏 UDP。若游戏目标端口非 443、插件档位/ACL允许、服务端支持、真实回包正常，就可以保留该路径。QUIC+Game 档的 QUIC 部分和 Game 部分可能有不同结果，不能用一枚统一“正常”徽标代表两者。

超时要分清客户端 UDP socket、Xray UDP 会话、外层 TCP、服务端 NAT、游戏自身保活与路由器 conntrack。当前 `connIdle:180` 不是所有这些层统一的 180 秒寿命。不要在没有长空闲回包测试时单纯调低它追求少占内存。

## 6. 内核能力实测矩阵

本轮共执行 49 个配置探针，其中 28 个被接受、21 个被拒绝；拒绝包含故意的错误输入及裁剪功能，**不是 21 个程序缺陷**。详细输入类别、错误与复现方式见 [06](06-xray-binary-evidence.md)。

| 功能 | 包内二进制证据 | 当前插件接入 | 决策 |
|---|---|---|---|
| TCP/RAW + Reality + Vision | 配置通过；flow 局部行为核验 | 表单已有 TCP 路径 | 主力保留、优先加固 |
| Vision udp443 变体 | 配置通过；本机能写 VLESS UDP443 请求 | 下拉已有 | 需要 QUIC 时显式选用并验收 |
| TLS allowInsecure | 配置和自签 TLS 运行实验通过 | 已有 | 兼容保留，无需套用到 Reality |
| TLS 证书 pin | 正/反 pin 运行实验有效 | 表单缺字段，自定义出站可带入 | 值得补齐 |
| TLS verifyPeerCertByName | 配置通过，未做独立名称组合互通 | 表单缺字段 | 可补，需验证交互规则 |
| Reality publicKey 与 password 别名 | 两种配置均通过 | 使用 publicKey | 无须紧急改名；可补别名导入/说明 |
| Reality `mldsa65Verify` | 1952 字节编码输入通过，错误编码被拒绝 | 表单缺字段 | 可作高级项，需真实密钥/服务端互通 |
| VLESS 新加密格式 | `mlkem768x25519plus.native.1rtt...` 配置通过 | 表单固定 `encryption:none` | 高级可选研究；不要求现有 Reality 用户迁移 |
| XHTTP + Reality / TLS | 配置通过；Reality 组合实际拨出 TCP 并发握手载荷 | 无普通模板；自定义出站可承载字段 | 可补，先用 flow 为空的独立配置试验 |
| HTTPUpgrade + TLS | 配置通过且实际 TCP/握手发出 | 无普通模板 | 次优先，按服务端需求 |
| gRPC + Reality | 配置通过且实际拨号 | 表单可生成 | 保留兼容，勿默认叠加 Vision |
| gRPC + Reality + Vision | 配置通过，未证明运行时 Vision 连接类型满足 | 当前组合约束不足 | 加校验/明确限制；不能称已通 |
| WS + TLS | 配置通过 | 已有 | 保留兼容 |
| WS + Reality | 明确拒绝 | 表单/后端组合约束不完整 | 阻止保存/应用该组合 |
| 旧 h2/http 传输 | 明确 removed-feature | 已拒绝旧模板 | 放弃恢复，迁移到适用 XHTTP |
| 旧 `network:quic` 传输 | 明确 removed-feature | 无正常模板 | 放弃；不等于禁止转发应用 QUIC |
| mKCP | 配置通过且向本机 UDP socket 发包 | 表单生成器主动拒绝 | 非内核硬缺失；不作为 Reality 主线恢复 |
| HTTP/TLS sniff | 配置通过 | 可选 TCP 入站嗅探 | 保留，注明会改变目标处理 |
| QUIC sniff | 明确 disabled | 当前只开 HTTP/TLS | 当前包放弃开放 |
| FakeDNS app | 明确 disabled | 无完整链 | 当前包放弃；不能只加 UI |
| Xray DNS app | 明确 disabled | DNS7 用 dokodemo 转发 | 继续外部 DNS 链 |
| `dns` outbound | 明确 disabled | 正常主链不使用 | 不往自定义 JSON 推荐该出站 |
| domain/IP/network 路由规则 | 明确拒绝，只支持标签路由 | 插件主要靠内核规则分流 | 保持 dnsmasq/ipset/iptables 方案 |
| inboundTag→outboundTag | 配置通过 | 主运行会丢自定义顶层 routing | 如补必须明确顶层保留策略 |
| inboundTag→balancerTag | 配置通过 | 原聚合已退役 | 不因解析通过就恢复旧聚合 |
| Observatory | 简单配置通过，未测自动选择效果 | 原聚合链删除 | 暂缓，先明确多出口完整需求 |
| Stats / API commander | 明确 disabled | 无实际核心 API 统计接入 | 不做依赖该 API 的流量面板 |
| WireGuard outbound | 明确 disabled | 无模板 | 当前包放弃；需换构建与平台评估 |
| HTTP outbound / loopback outbound | 明确 disabled | 不属正常主链 | 自定义 JSON 应提前提示 |
| VLESS/HTTP inbound 服务端 | 明确 disabled | 本插件是客户端网关 | 放弃路由器作为该协议服务端的目标 |
| SOCKS / dokodemo inbound | 配置通过 | 透明代理和测试基础 | 重点保留 |
| 修改版 Trojan-Go outbound | 配置通过 | 当前 Trojan-Go 分支使用 | 更新核心时必须保留专项回归 |

### 6.1 为什么 `run -test` 不够

核心 JSON 解析器可能接受未知/未生效字段；有些约束只有首次真实连接才触发。例子：`sniffing.destOverride:["fakedns"]` 可以解析，但 FakeDNS app 被裁掉，不能据此宣布 FakeDNS 可用。

本轮因此为证书 pin 做了正确/错误运行对照，为 XHTTP/gRPC/HTTPUpgrade/mKCP 做了本机拨号或发包观察。即便如此，也只到相应层，未证明完整远端互通、ALPN、服务端路由、长期稳定性或性能。

## 7. XHTTP 值得补，但不是把下拉加一项

相较恢复已移除的旧 h2，XHTTP 是当前核心实际存在、可继续评估的扩展方向。建议最小边界：

1. 新增独立 `network=xhttp` 数据表示，保留 `tcp`/`raw` 兼容含义。
2. 按服务端需求配置 path、host、mode，不沿用 WS Host/path 的默认推断而不验证。
3. TLS 与 Reality 配置分别处理；不要把 HTTP/3 与 Reality 外层强行等同。
4. 普通配置先要求 flow 为空；Vision 的运行条件另做专项确认。
5. 共享主运行与 Web 测试生成器。
6. 保持本地 TCP/UDP 入站、ACL 与 DNS 由插件明确管理。
7. 对额外 `downloadSettings`/不同下载端点逐项扩展，而不是默认接受任意多地址后只绕过第一个节点。
8. 做服务端配对、UDP 封装、断网重连、内存和 CPU 的真机验收。

当前只有首个可识别出站地址自动 bootstrap/绕行。多服务器、多出口或 XHTTP 上下行不同地址可能需要更多端点加入正确的直连集合。它们不是“复制一份官方客户端 JSON”就自然满足的插件前提。

## 8. 现有自定义 JSON 能补到哪里

主要证据：[主运行](../../shadowsocks/ss/ssconfig.sh#L1165)、[Web 测试](../../shadowsocks/scripts/ss_webtest.sh#L236)。

主运行只提取非空 `outbounds`，或旧 `outbound` 转为数组，再套入插件生成的 log、policy、inbounds。用户 JSON 顶层 `dns`、`routing`、`observatory`、`stats`、`api`、`policy` 不会原样进入主运行。

因此两类扩展结果不同：

| 扩展位置 | 当前通常能否保留 | 额外限制 |
|---|---|---|
| 单个 outbound 内的 TLS pin、Reality 字段、传输字段 | 可以 | 必须是核心识别的字段和合法组合 |
| outbound 内的 dialerProxy/标签引用 | 对象会保留 | 引用的其他 outbound 与 endpoint 绕行需正确 |
| 顶层 routing/DNS/observatory/policy | 主运行重建顶层，不保留用户值 | 不能依靠原 JSON 中的规则控制主链 |
| 多个 outbounds | 数组会保留 | 没有对应 routing 不等于自动负载均衡 |
| 任意入站/API服务 | 原入站被插件模板替换 | 核心本身也裁掉多个服务端组件 |

Web 测试当前保留原 JSON 顶层，仅替换 `.inbounds`。可能出现两种反向差异：

- 测试成功，但依赖的顶层 routing 在主运行消失。
- 测试失败，因为原 JSON 带了裁剪核心拒绝的 DNS/stats；主运行丢掉那些顶层后反而能启动。

建议先统一“自定义 JSON 是仅自定义出站，还是受控保留完整配置”的产品契约，并让 UI 明示。没有这一步，不宜继续堆更多高级核心功能。

另一个缓存边界：当前自定义配置复用校验签名为配置 MD5 + **二进制尺寸**。同尺寸但内容不同的新核心仍可能复用旧验证结果；未来应使用实际核心哈希或可靠 build identity，不能把字节数当二进制身份。

## 9. Linux 2.6.36.4 的限制与 Xray 裁剪限制不要混在一起

| 事项 | 限制所属层 | 该怎么理解 |
|---|---|---|
| Hysteria2 透明 UDP | 当前旧 Linux TPROXY 适配与 HY2 实现 | 本项目保留禁用；不影响 HY2 用外层 QUIC 承载 TCP |
| Xray 用户态 UDP 转发 | Xray 入站实现 + 现有内核 TPROXY/RPDB | 与 HY2 所需 socket 接管细节不同，不能一概全部禁用 |
| FakeDNS/DNS/API/WireGuard disabled | 当前 `merlin_client` 编译/配置裁剪 | 升级插件页面或改 sysctl 不能恢复 |
| BBR 等现代 TCP 拥塞算法 | Linux 内核实现 | 不能仅靠更换 Go/Xray ELF 在 2.6.36.4 上获得 |
| IPv6 透明分流 | 本项目尚无完整配置/规则/状态闭环 | 核心支持 IPv6 不等于插件支持 |
| 大量连接和高吞吐 | CPU/RAM、Go运行时、包处理与网络共同决定 | 配置可运行不等于资源足够 |
| UDP443 普通 Vision 拒绝 | VLESS flow 语义 | 更换 iptables 参数不能消除该协议决定 |

第三方核心能在目标旧系统运行依赖它的具体构建适配；仅有 `linux/arm`、`GOARM=5` 或官方版本号不能保证兼容该旧内核。当前 `Source` 没有完整 Xray 构建锁，未来换包应保留旧二进制并逐步验收。

## 10. 建议的补齐顺序

### 10.1 第一优先：把常用路径的含义对齐

| 项目 | 修改层 | 验收标准 |
|---|---|---|
| 协议组合能力表 | UI + 共享生成器 + 测试 | WS+Reality、Vision+不适用传输不能一路显示可用 |
| 普通 Vision UDP443 说明 | UI + 文档，策略变更属可选优化 | 保持“接管后核心拒绝”的准确含义；提前拒绝是否改善回退需实测，不默认改 flow |
| 主运行/Webtest统一 | 配置编译层 | 同一节点使用同一出站与受控顶层语义 |
| bootstrap 结果一致 | DNS + 节点地址 + core配置 | 回退解析成功后，核心不因回到已失败解析器再次卡住 |
| UDP探针发布与有效计数 | 生命周期 + 探针 + UI | 停机/切换期间丢弃过期结果，采集失败不归零；设计时避免父apply等待子probe造成锁死 |
| 核心完整身份 | 校验缓存 + 更新 + 清单 | 相同尺寸但不同哈希不复用旧能力结论 |

### 10.2 第二优先：现核心可承载的可选功能

- 普通 TLS 的 pin 和验证名称。
- Reality password 别名兼容、必要时暴露 mldsa65Verify 高级字段。
- XHTTP 单出口基本模板，先解决真实服务端互通与资源开销。
- HTTPUpgrade 仅在有明确节点需求时增加。
- 以本机字节/包计数和明确的端到端探针改善可观测性，不依赖已裁掉的 Stats API。

### 10.3 当前建议放弃或暂缓

| 项目 | 建议 | 原因 |
|---|---|---|
| WS + Reality | 放弃该组合 | 核心明确拒绝 |
| 旧 h2/http、旧 QUIC transport | 放弃恢复旧模板 | 已移除，可研究 XHTTP 替代 |
| Vision + Mux 常规同时开启 | 不作为支持组合 | 当前已关闭冲突 Mux，保持语义明确 |
| 把普通 Vision 宣称支持代理 UDP443 | 放弃该承诺 | 实际 flow 会拒绝 |
| QUIC sniff / FakeDNS / 内置DNS / Stats API / WireGuard | 当前二进制下放弃 UI 接入 | 明确裁剪；需重编译核心才有研究前提 |
| 路由器同时充当 VLESS 服务端 | 当前包放弃 | VLESS inbound 被裁掉，也超出客户端网关主要目标 |
| HY2 透明 UDP | 维持禁用 | 当前旧内核适配未解决 |
| 仅靠换 Xray 启用现代内核拥塞算法 | 放弃此路线 | 内核本身缺实现 |
| 恢复所有订阅/聚合/加速器 | 暂缓 | 不是 Reality 必需，重新带入大量维护链 |
| mKCP 普通模板 | 暂缓 | 核心存在但非 Reality 主线，需重新设计字段和长期兼容测试 |
| VLESS 新加密/Reality PQ 扩展默认化 | 暂缓默认开启 | 服务端配套、资源与互通证据不足 |

## 11. 如果未来要自己维护 Xray 核心

第一步是取得当前 `7680237-dirty` 的真实来源与补丁，而不是依据版本号猜测。建议形成与 AnyTLS 类似的锁定记录：

1. 明确上游 commit、补丁文件及其 SHA-256。
2. 明确恢复 allowInsecure 的具体位置和保留范围。
3. 明确 `merlin_client` 构建标签和被裁剪的模块。
4. 记录 Trojan-Go 扩展、旧 Linux 适配、Go 工具链、GOARM/CGO、链接参数。
5. 记录 UPX 版本、压缩命令、未压缩与压缩后哈希。
6. 对每个候选核心运行支持/拒绝的能力矩阵，而不只执行 `version`。
7. 做 TLS 正确/错误证书对照、Reality 真实配对、Vision UDP443/非443、TCP/UDP 透明入站与停启恢复。
8. 在 R7000 上验收系统调用、证书库、内存、线程、长连接和 NAT 加速共存。

有了以上材料，才能可靠决定“只保留 allowInsecure 兼容补丁”还是“恢复某个裁剪模块”。目前证据足够指导插件层补齐与明确禁止项，尚不足以重现第三方核心全部修改。

## 12. 本轮验证边界

- 已比对本地 Source 与当前插件的控制/协议/运维差异。
- 已校验三份 Xray 哈希和给定发布 MD5。
- 已阅读官方固定标签源码的 TLS、Reality、VLESS、传输定义。
- 已执行 49 个配置探针、4 组自签 TLS 正反实验、4 组局部拨号/发包、3 组 UDP flow 实验；输入、结果和限制见 [06](06-xray-binary-evidence.md)。
- 未取得第三方完整核心补丁；未执行真实 Reality 远端握手；未验证真实服务端 UDP 回包；未连接 R7000；未修改代码、服务配置或二进制。

因此本文把“可解析”“会拨号”“TLS策略有效”“端到端成功”“适合长期部署”分别表述，后续实施应逐级补证据。
