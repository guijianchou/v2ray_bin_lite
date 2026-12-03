# 06 Xray 26.6.1 二进制核验记录

> 为 [05 功能取舍](05-source-xray-capability-review.md) 提供可复核证据。仅使用临时配置、本机环回和包内二进制；未修改程序源码、运行配置或路由器。返回[总览](../architecture-5.4.1.md)。

## 1. 实验对象与环境

| 项目 | 值 |
|---|---|
| 文档对应版本 | 5.4.1 / `044ef42191e06298f0afb6458aa7f14e1adcd7ed` |
| 实验日期 | 2026-12-02 America/Los_Angeles；执行环境 UTC 日期已到 2026-12-03，均晚于 2026-06-01 |
| 核心 | 当前仓库 `shadowsocks/bin/xray` |
| 版本输出 | `Xray 26.6.1 ... 7680237-dirty (go1.26.4 linux/arm)` |
| 文件大小 | 4,663,192 字节 |
| SHA-256 | `7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15` |
| MD5 | `ee610d539255b48913a65f5c8de829f8` |
| 执行方式 | Windows 主机上的 WSL Ubuntu，`/usr/bin/qemu-arm` 用户态仿真 |
| 配置探针命令 | `qemu-arm <包内xray> run -test -c <临时JSON>` |
| 局部运行命令 | `qemu-arm <包内xray> run -c <临时JSON>` |
| 网络边界 | 只连接 `127.0.0.1` 的测试服务；载荷中的 `192.0.2.1` 为文档地址，由模拟节点接收封装，未向其建立真实业务 |
| 未验证 | R7000 的 2.6.36.4 内核、真实 Reality 节点、远端 UDP 响应、生产吞吐与稳定性 |

临时官方源码与实验材料位于主机临时目录 `merlin541-xray-audit`；本文记录关键输入与输出，不依赖临时目录长期保留。没有将临时自签私钥写入仓库。

## 2. 如何理解探针结果

- 退出码 `0`、`Configuration OK.`：这份核心接受该最小配置，并完成 `run -test` 涉及的构建检查。
- 退出码 `23`：配置被拒绝，需读具体原因；其中包括有意传入的错误 pin/Reality 校验字段。
- 配置接受不能自动证明字段生效；未知字段可能被忽略，有些约束在真实连接才执行。
- 本轮用正反证书实验验证 pin 实际生效，用错误值验证 mldsa 字段被识别，用局部发包确认部分传输不是只剩解析器。
- 不把有意拒绝项计为程序回归失败，也不把配置成功计为远端协议成功。

配置探针总计 **49**：接受 **28**，拒绝 **21**。其中第一批 34 项、补充批 11 项、sniffing 4 项。TLS 对照、传输拨号与 flow 实验另计。

## 3. 配置探针的共同最小输入

普通 VLESS/TLS 基线如下。用户 UUID 为固定虚构值，服务端指向本机；配置检查不要求该端口存在服务。

```json
{
  "log": {"loglevel": "warning"},
  "outbounds": [{
    "tag": "proxy",
    "protocol": "vless",
    "settings": {"vnext": [{
      "address": "127.0.0.1",
      "port": 443,
      "users": [{
        "id": "11111111-1111-4111-8111-111111111111",
        "encryption": "none"
      }]
    }]},
    "streamSettings": {
      "network": "tcp",
      "security": "tls",
      "tlsSettings": {"serverName": "audit.invalid"}
    }
  }]
}
```

Reality 用例把 security 改为 `reality`，删除 TLS 对象，加入以下对象：

```json
{
  "serverName": "audit.invalid",
  "fingerprint": "chrome",
  "publicKey": "AAECAwQFBgcICQoLDA0ODxAREhMUFRYXGBkaGxwdHh8",
  "shortId": "abcd"
}
```

这是 32 字节固定序列的 Base64URL 编码，仅用于格式检查和发起到模拟端的握手，不是有效生产节点。除专门 flow 用例外，`users[0].flow` 省略。

## 4. TLS、Reality 与传输探针

| 用例 | 相对基线的变化 | 退出码 | 结果 |
|---|---|---:|---|
| tls-allowInsecure | TLS `allowInsecure:true` | 0 | 截止日期之后仍可构建 |
| tls-pin-valid | TLS pin 为 32 字节 `0x11` 的十六进制 | 0 | 合法格式接受；不是证明该 pin 匹配某证书 |
| tls-pin-invalid | TLS pin 为 `oops` | 23 | `encoding/hex: invalid byte: U+006F 'o'` |
| tls-verifyPeerCertByName | 值为 `audit.invalid` | 0 | 名称验证字段可解析 |
| reality-tcp-vision | TCP/Reality，flow=普通 Vision | 0 | 基本配置接受 |
| reality-tcp-vision-udp443 | flow=Vision udp443 变体 | 0 | 变体配置接受 |
| reality-tcp-no-flow | Reality，flow 省略 | 0 | 无 flow 配置接受 |
| reality-raw-vision | network=`raw` | 0 | RAW 别名接受 |
| reality-ws | network=`ws` | 23 | `REALITY only supports RAW, XHTTP and gRPC for now.` |
| reality-grpc | network=`grpc`，serviceName=`audit` | 0 | 配置接受 |
| reality-grpc-vision | 上一项加普通 Vision | 0 | 仅配置级；运行时 flow 条件另判 |
| reality-xhttp | network=`xhttp`，path=`/audit`，mode=`auto` | 0 | 配置接受 |
| tls-xhttp | XHTTP，security=`tls` | 0 | 配置接受 |
| tls-httpupgrade | network=`httpupgrade`，path=`/audit` | 0 | 配置接受 |
| tls-ws | network=`ws`，path=`/audit` | 0 | 配置接受 |
| tls-grpc | network=`grpc`，serviceName=`audit` | 0 | 配置接受 |
| legacy-h2 | network=`h2` | 23 | 旧 HTTP transport 被移除，提示 XHTTP stream-one H2/H3 |
| legacy-quic | network=`quic`，security=`none` | 23 | 旧 QUIC transport 被移除，提示 XHTTP stream-one H3 |
| legacy-kcp | network=`kcp`，security=`none` | 0 | 当前核心仍接受 mKCP |
| reality-password-alias | `publicKey` 改为 `password`，值相同 | 0 | 新旧字段别名接受 |
| reality-mldsa-valid-length | `mldsa65Verify` 为 1952 个零字节的 Base64URL | 0 | 长度/编码通过，未验证真实签名 |
| reality-mldsa-invalid | 值为 `invalid` | 23 | `invalid "mldsa65Verify": invalid` |
| vless-encryption-mlkem | encryption=`mlkem768x25519plus.native.1rtt.` 加上述32字节公钥编码 | 0 | 格式和组件构建通过，未做新加密互通 |

安全层为 `security:none` 的用例仍使用同一配置骨架，`network` 仍是对应的 kcp/quic 等传输；未被选用的 `tlsSettings` 不代表为明文连接提供 TLS。

## 5. 模块、路由与入站/出站探针

| 用例 | 输入重点 | 退出码 | 关键结果 |
|---|---|---:|---|
| builtin-dns | 顶层 `dns.servers:["1.1.1.1"]` | 23 | 此构建不接受该字符串形式；先在反序列化失败 |
| dns-object | 顶层 `dns.servers:[{"address":"1.1.1.1"}]` | 23 | `Xray DNS app is disabled in merlin_client build` |
| stats-api | `stats:{}` 与 `api.services:["StatsService"]` | 23 | `api/commander is disabled in merlin_client builds` |
| stats-only | 只加 `stats:{}` | 23 | `stats app is disabled in merlin_client build` |
| observatory | selector=`proxy`，probeURL 为本机 HTTP | 0 | 构建通过；未启动自动探测评估 |
| fakedns | pool=`198.18.0.0/16`，poolSize=256 | 23 | `Xray FakeDNS is disabled in merlin_client build` |
| routing-balancer | selector=`proxy`；rule `network:tcp,udp`→balancer | 23 | 只支持 inboundTag 加 outboundTag/balancerTag |
| routing-inbound-balancer | rule `inboundTag:[in-socks]`→balancer | 0 | 标签到 balancer 可构建 |
| routing-inbound-tag | rule `inboundTag:[in-socks]`→proxy | 0 | 标签到出站可构建 |
| routing-domain | domain=`example.com`→proxy | 23 | 通用域名条件不支持 |
| routing-ip | ip=`1.1.1.1`→proxy | 23 | 通用 IP 条件不支持 |
| reverse | 旧 reverse bridges 配置 | 23 | legacy reverse 已移除，提示 VLESS Reverse Proxy |
| outbound-trojan-go | servers 指向本机，password=`audit` | 0 | 第三方 Trojan-Go 入口存在 |
| outbound-wireguard | 合法长度 secret/publicKey、IPv4、endpoint | 23 | `wireguard is disabled in merlin_client builds` |
| outbound-dns | protocol=`dns`，settings={} | 23 | `dns outbound is disabled in merlin_client builds` |
| outbound-loopback | protocol=`loopback`，inboundTag=`test` | 23 | `loopback outbound is disabled in merlin_client build` |
| outbound-socks | servers=`127.0.0.1:1080` | 0 | SOCKS 出站构建通过 |
| outbound-http | servers=`127.0.0.1:8080` | 23 | `http outbound is disabled in merlin_client builds` |
| inbound-vless | localhost:29999，decryption=none，虚构UUID | 23 | `VLESS inbound is disabled in merlin_client build` |
| inbound-http | localhost:29999，settings={} | 23 | `http inbound is disabled in merlin_client builds` |
| inbound-socks | localhost:29999，noauth，udp=true | 0 | SOCKS 入站构建通过 |
| inbound-dokodemo-door | localhost:29999，转发127.0.0.1:80，tcp,udp | 0 | dokodemo 入站构建通过 |

DNS 对照特意先纠正输入形式，再观察明确的 disabled 错误，避免把一次 JSON 类型错误误认成完整能力证明。

## 6. 嗅探探针

给 SOCKS 入站添加 `sniffing.enabled=true`，逐一测试 `destOverride`：

| 值 | 退出码 | 结论 |
|---|---:|---|
| `quic` | 23 | `sniffing destOverride quic is disabled in merlin_client build` |
| `fakedns` | 0 | 只说明该字符串被接受；FakeDNS app 已被证实禁用 |
| `http` | 0 | 配置接受 |
| `tls` | 0 | 配置接受 |

这正是不能把所有 `Configuration OK` 都当成功能有效的例子。当前插件只在 TCP 透明入站启用 HTTP/TLS，默认关闭，UDP 入站没有启用 QUIC 嗅探。

## 7. 自签 TLS 正反实验

### 7.1 拓扑

```text
Python SOCKS 客户端
  -> 127.0.0.1:临时端口（真实包内 Xray SOCKS 入站）
  -> Xray VLESS + TLS 出站
  -> 127.0.0.1:临时端口（Python TLS 服务端，临时自签证书）
```

临时证书由 OpenSSL 创建，CN=`audit.invalid`，一天有效期。正确 pin 由证书 DER 字节计算 SHA-256。服务端只记录 TLS 是否成功及解密后的首段载荷长度；不实现完整 VLESS 服务端。

客户端发出 SOCKS CONNECT 到文档地址，再写入简单 HTTP 请求，用于触发 TLS 与 VLESS 出站。每个场景使用独立端口与进程，结束后只终止本次子进程。

### 7.2 最终结果

| TLS设置 | 服务端TLS成功 | 收到载荷 | 观测 |
|---|---|---:|---|
| `serverName:audit.invalid` | 否 | 0 | bad certificate alert |
| 加 `allowInsecure:true` | 是 | 44 字节 | 自签证书被接受 |
| 严格默认 + 正确 pin | 是 | 44 字节 | 正确指纹通过 |
| 严格默认 + 错误 pin | 否 | 0 | bad certificate alert |

它证明当前核心的兼容开关与证书 pin 在实际 TLS 中有效。它没有证明任意 SNI/名称/pin 多值组合，也没有验证 Reality 或真实代理服务端。

### 7.3 手工复核 pin 的示意

```sh
openssl x509 -in audit-cert.pem -outform DER | openssl dgst -sha256
```

将输出中的 64 个十六进制字符用于 `pinnedPeerCertSha256`。这里的 `audit-cert.pem` 必须是测试时受控生成的证书；本例不建议从未经确认的网络响应直接采集生产 pin。

## 8. 传输拨号/发包实验

在已通过配置检查的出站上增加临时 SOCKS 入站，并把代理端点改为本机模拟 listener。客户端发送 CONNECT 与少量载荷。

| 组合 | 实际连接/收包 | 首次收取字节 | 能证明 |
|---|---|---:|---|
| XHTTP + Reality，flow为空 | TCP 模拟端收到数据 | 1787 | 该传输路径至少能构建并发起 Reality 握手 |
| gRPC + Reality，flow为空 | TCP 模拟端收到数据 | 1787 | 该路径至少发起握手 |
| HTTPUpgrade + TLS | TCP 模拟端收到数据 | 1720 | TLS 握手路径启动 |
| mKCP，无安全层 | UDP 模拟端收到数据报 | 62 | 运行时确实存在 mKCP 发包路径 |

握手载荷大小受 fingerprint、随机数和运行环境影响，不是协议常量。前三项模拟端没有返回合法服务端握手，因此未走完 XHTTP/gRPC/HTTPUpgrade 应用层。mKCP 模拟端也不实现协议响应。

这组实验确认运行已进入对应的拨号/安全握手或 mKCP 发包路径。前三项仅看到 ClientHello，尚不能证明 XHTTP/gRPC/HTTPUpgrade 应用层完成初始化和交换，更不能证明已适合直接部署。

## 9. Vision UDP443 局部实验

### 9.1 为什么不把这组实验叫 Reality 联通测试

为了独立观察 VLESS flow 分支，出站使用 TCP + `security:none` 到本机模拟节点，保留不同 Vision flow。SOCKS UDP ASSOCIATE 触发一条发往文档地址的 UDP 请求。

这种实验没有 Reality 服务端，不能作为生产配置建议；它只验证包内 VLESS flow 对 UDP 目的端口的处理。TCP Vision 的运行时连接类型检查与 UDP 分支不同，不能由这个实验推出明文 TCP+Vision可用。

### 9.2 最终观测

| flow | UDP目的端口 | 连到模拟节点TCP | VLESS载荷 | 拒绝日志 |
|---|---:|---|---|---|
| `xtls-rprx-vision` | 443 | 是 | 0 | `XTLS rejected UDP/443 traffic` |
| `xtls-rprx-vision` | 7777 | 是 | 非零 | 无该拒绝 |
| `xtls-rprx-vision-udp443` | 443 | 是 | 非零 | 无该拒绝 |

首次采样在模拟 socket 关闭后立即停止核心，日志收集窗口过短，没有捕获到第一项最终错误。保留短暂日志排空窗口后重新执行三项，得到上表最终结果。不能把初次未捕获日志写成“核心没拒绝”。

载荷长度含协议与随机填充，不用于推断有效吞吐。模拟端没有转发 UDP，也没有返回响应。因此只确认拒绝/编码分支，不声称 UDP 端到端成功。

## 10. 官方源码对照与证据强度

| 主题 | 固定源码链接 | 与本包的关系 |
|---|---|---|
| allowInsecure 截止日期 | [transport_internet.go:701](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L701) | 官方拒绝；本包实测保留 |
| pin 编码和长度 | [transport_internet.go:709](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L709) | 配置及实际正反握手符合 |
| Reality 字段与别名 | [transport_internet.go:773](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L773) | 本包校验接受对应字段 |
| Reality 传输限制 | [transport_internet.go:2053](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L2053) | WS+Reality 同样拒绝 |
| 旧传输移除 | [transport_internet.go:990](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/infra/conf/transport_internet.go#L990) | h2/quic 与实测错误一致 |
| Vision UDP443 | [outbound.go:250](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/proxy/vless/outbound/outbound.go#L250) | 本包局部分支行为一致 |
| 官方默认模块 | [main/distro/all/all.go](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/main/distro/all/all.go) | 本包多个模块明确被裁剪 |
| Reality 认证处理 | [reality.go:76](https://github.com/XTLS/Xray-core/blob/94ffd50060f1cfd5d7482ec90a23a92bdefdff68/transport/internet/reality/reality.go#L76) | 解释机制；本轮无真实配对实验 |

官方源码仅解释机制与给出测试方向。本包明确不同于官方提交；没有补丁时，不据此断言所有内部函数完全一致。

## 11. 下一阶段还需要补的实验证据

1. 用户实际 Reality 服务端完成 TCP 认证和真实目标访问。
2. 普通 Vision 非443 UDP 与 udp443变体的远端回显/QUIC响应。
3. XHTTP + Reality/TLS 的服务端配对、mode/Host/path、上下行分离和重连。
4. 证书名称与 pin 多值/轮换组合。
5. 真实 mldsa65Verify、VLESS新加密与服务端匹配，不用全零格式占位值。
6. R7000 上 UDP 接管、旧连接、ACL、DNS、MTU、CTF/FA与资源占用。
7. 若更换核心，重做本章的接受和拒绝矩阵，尤其 Trojan-Go、allowInsecure、pin与裁剪路由条件。

以上是实施与验收输入，本轮没有启动这些生产环境操作。
