# 5.3.6 协议、UDP 路由与 DNS 修复

日期：2026-12-01。针对 [5.3.5 支持审计](review-5.3.5-support-audit.md) 的 F01–F18 修复。范围限于 IPv4；不新增 IPv6 支持。Source 保持只读，退役功能不恢复，HY2 继续按节点保存并在保存时关闭「同步 UDP 与 TCP」。

## 问题处理

| 审计项 | 本版处理 |
|---|---|
| F01 AnyTLS 证书 | 固定 anytls-go v0.0.13 源码，构建 `v0.0.13-merlin.1`。默认验证证书和主机名，只有节点明确允许不安全时才跳过；正式启动和测速一致。|
| F02 旧 h2 / mKCP | 保留旧节点数据，UI 和后端明确拒绝不兼容的旧模板。没有自动转换为可能与服务端不兼容的 XHTTP/finalmask；可使用服务器支持的 TCP/WS/gRPC 或自行配置兼容 JSON。|
| F03 VMess REALITY | UI 禁选、后端拒绝；VLESS REALITY 保留。|
| F04 Fragment | VMess/VLESS/Trojan 的 TLS 出站通过 `sockopt.dialerProxy` 接入 fragment；不兼容组合明确拒绝。|
| F05 Naive 凭据 | jq 生成 JSON，并对 URL 用户名/密码分别做 URI 编码。|
| F06 独立 Socks5 | 使用本页的插件字段和独立 argv，保留 simple-obfs；拒绝包内没有的 v2ray-plugin。|
| F07 测速状态污染 | 每个节点在独立上下文中加载，防止 SS2022 标志、解析地址及插件参数跨节点继承。|
| F08 测速配置差异 | 正式配置和测速共用出站生成器，SSR 补齐 protocol_param，WS Host/SNI 采用同一首 Host。|
| F09–F12 保存数据 | 取消编辑清理 JSON 草稿；按 JSON 开关读取；主页面与节点记录同步；保留 TCP HTTP Host；只有实际节点保存推进保存基线。|
| F13 策略优先级 | mark 7 → table 310 使用明确的优先级 100。启动与探针共用 IPv4 冲突判据，识别可能抢走流量的较早/同级源地址、入口和通用策略。精确清理插件规则，保留第三方规则。|
| F14 规则链完整性 | 应用时保存真实入口、ACL、当前使用模式链的规则快照；探针按这些路径核验，不能再由未使用模式链掩盖当前链缺失。|
| F15 预解析耗时 | 域名规范化、两份名单去重，最多 3 个并发；单批最多 2 秒，整轮查询默认预算 8 秒。父进程批量写入 ipset；未查到的域名由后续正常 DNS 请求填充。|
| F16 DNS 方向 | 预解析交给已加载名单规则的本机 dnsmasq，沿用实际国内/国外上游及端口，不再直接查询固定公共 DNS。|
| F17 SmartDNS 白名单 | 白名单生成使用实际国内 DNS 端口，例如 5335；回国模式默认值在生成规则前初始化。|
| F18 解析失败重启 | 失败/超时保留原地址，不触发重启；多地址结果仍包含旧地址时不因顺序变化重启。|

交叉复核另修复定时查询与节点切换竞态：查询完成后，在应用锁保护下核验节点身份、启用状态及原地址记录，过期结果不覆盖新节点。整包上游更新入口改为提示使用本项目离线包，避免还原已退役功能或撤销 AnyTLS 修复；规则及核心更新保留。

## AnyTLS 来源与边界

- 上游 commit：`9666872946857b50a74fdb692896d77b53773cb2`，源码压缩包和 Go 工具链 SHA256 固定。
- 使用 Go 1.23.12、`GOOS=linux GOARCH=arm GOARM=5 CGO_ENABLED=0` 构建，保留上游会话/协议实现，增加默认证书验证和 IPv4 TCP REDIRECT 入口。
- 重建入口：`python3 tools/build_anytls.py`（Linux/WSL）；覆盖源码和锁位于 `tools/anytls/`。打包时验证补丁源码及二进制 hash，不会被 Source 的原版 AnyTLS 覆盖。其余二进制仍按 Source 同步。
- 信任根取自系统 CA；缺失或证书不匹配会拒绝连接，不自动放宽验证。私有 CA 可通过核心的 `-ca` 参数提供，UI 未新增私有 CA 上传入口。
- 证书验证覆盖受信 CA、自签证书默认拒绝、明确不安全放行、主机名不匹配拒绝。ARM 包的 SOCKS 已通过真实 AnyTLS 数据往返；REDIRECT 的真实原目的恢复和数据往返使用相同源码的 native 构建，在隔离网络命名空间中验证。QEMU user 不支持该 ARM getsockopt 转发，因此后者不冒充 ARM 设备结果。

## UDP 与 DNS 边界

QUIC 档仍按 UDP/443 选择流量；Game 档按配置端口扩展，均服从 ACL、模式、目标黑白名单和地区分流。透明 UDP 只覆盖 LAN IPv4，路由器本机 UDP 不在本轮接管范围。探针验证本地监听、规则和路由，不证明节点远端 UDP 应答。HY2 的透明 UDP 互斥保持。

预解析预算只控制查询阶段，不是整个启动流程的硬性 8 秒上限。没有引入持久 DNS 缓存或异步写入 ipset 的后台任务；复用 dnsmasq 自身缓存，避免过期地址或上轮任务污染新一次启动。

## 最终验证与安装包

- 当前源码 Python 全量发现 215 项：213 项通过，2 项需要隔离网络的转发测试在常规运行中跳过；这 2 项随后在独立 user/network namespace 中另行执行，全部通过。全量运行 191.438 秒，无失败。
- JavaScript 主页面检查、47 组保存回归和 6 项独立 Socks5 检查通过。页面实跑包括节点保存、HY2 编号 0 和独立设置，未发现 JavaScript 错误。
- 26 个 Shell 脚本通过 `bash -n`、LF/无 BOM 检查；DNS、HY2、迁移及 Xray helper 通过 `dash -n`；`git diff --check` 通过。
- 真实 ARM 核心校验证据包括 Xray 生成配置及 Fragment、固件 jq 编码、AnyTLS 四类证书行为。另补查 VLESS REALITY、SS2022、Trojan-Go WS/Mux、VMess TCP HTTP，配置校验通过且保留正式运行的 LAN SOCKS/UDP 入站语义。
- 25 个二进制完成来源/校验和/ARM ELF 核验；AnyTLS 使用锁定的补丁版本，其余按 Source 选择，Hysteria2 为 v2.14.0。
- 包内 83 个文件和 14 个目录与最终发布源码逐一比对一致，Linux 权限、版本、AnyTLS 构建锁和 SHA256 侧文件检查通过。

安装包：[shadowsocks-5.3.6.tar.gz](../dist/shadowsocks-5.3.6.tar.gz)，23,957,415 字节。

SHA256：`e429b72885d5ac3d2aa6821c2afd758feb7f140620db52235f57fc8880a98851`

复跑常规回归：

```sh
python3 -m unittest discover -s tests -v
node tests/test_ui.cjs
node tests/test_ui_save.cjs
node tests/test_ui_socks5.cjs
python3 tools/build_package.py verify
```

转发测试 `tests/test_anytls_forwarding.py` 明确要求隔离网络、同固定上游构建的服务端、同源码 native 客户端和 iptables；缺少这些条件时跳过。此次独立复跑证据为 `本地临时目录/merlin-anytls-forwarding-final.txt`，常规完整输出为 `本地临时目录/merlin-5.3.6-regression.log`。

本地测试不能代替 R7000 / Merlin 380 的内核、CA 信任根、动态库和远端节点验证。实机重点测试 AnyTLS 默认验证及 TCP REDIRECT、两个 HY2 节点独立参数、QUIC/Game 的 ACL 分流与应答、名单预解析耗时，以及切换节点时定时检查不会回写旧地址。
