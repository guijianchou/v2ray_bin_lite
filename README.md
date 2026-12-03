# Shadowsocks for koolshare Merlin 380 ARM

面向 **网件 R7000 / koolshare 梅林 380 / ARMv7 / Linux 2.6.36.4** 的代理插件，重点维护 Xray、UDP 分流、DNS 和旧固件兼容性。

当前版本：**5.4.5** · 当前支持范围：**IPv4**

[5.4.5 变更记录](CHANGELOG.md) · [5.4.5 审计报告](docs/review-5.4.5.md) · [二进制来源清单](tools/binary-manifest.json)

## 功能与适配

- 节点手动添加、编辑、分组、测速和备份恢复。
- 按模式、黑白名单、客户端和目标端口分流，支持访问控制（ACL）。
- 同步 UDP 与 TCP 四档策略，以及符合条件的 VLESS 节点 QUIC 优先探测。
- 默认 LAN UDP/53 劫持、国内外 DNS 分流及可选 dnsmasq-fastlookup。
- 国内外出口 IPv4、连通性、UDP 接管计数和详细运行诊断。
- Xray HTTP/TLS 域名嗅探、SSH 目的端口跳过、规则和核心更新。

| 协议或核心 | 当前范围 |
|---|---|
| SS / SS2022 | 保留；传统 SS 使用 ss-libev，SS2022 使用 Xray |
| VMess / VLESS | 使用 Xray；VLESS 支持符合条件的 Vision、TLS、Reality 组合 |
| Trojan / Trojan-Go | 保留相应核心选项；当前定制 Xray 也承载 Trojan / Trojan-Go WS |
| Hysteria2 | 保留 TCP 透明代理及按节点保存的高级设置；本固件禁用其透明 UDP |
| AnyTLS | 保留，使用带证书验证补丁的构建 |
| SSR / NaiveProxy | 保留存量节点运行与编辑，没有独立新增标签 |

新增节点入口为 SS、V2Ray、Trojan；Hysteria2、AnyTLS 等通过 Trojan 类别下的核心选项配置。协议、传输和安全层须符合界面与后台校验，不能任意组合。

当前包内主要组件：Xray **26.6.1**、Hysteria2 **2.14.0**、shadowsocks-libev **3.3.6**、Trojan-Go **0.10.10**、AnyTLS **0.0.13-merlin.1**、ss-curl **8.10.1**。完整 **26 个二进制**的来源、版本和 SHA-256 见清单；这里列的是包内版本。

本项目基于 [cary-sas/v2ray_bin](https://github.com/cary-sas/v2ray_bin)，其上游衍生自 [fancyss_arm380](https://github.com/hq450/fancyss_history_package/tree/master/legacy/fancyss_arm380)。R7000 是主要验证设备；同为 380 平台不代表其他机型、固件版本都已实测。

## 安装与升级

1. 备份节点和插件配置，保留可回退的安装包。
2. 从 [Releases](https://github.com/guijianchou/v2ray_bin_lite/releases) 获取本项目离线包，或按下方方法构建；在 koolshare 软件中心选择 `shadowsocks-5.4.5.tar.gz` 安装。
3. 升级后强制刷新浏览器页面，检查节点、模式及 UDP/DNS 设置，再保存应用。
4. 打开“详细状态”，核对实际运行节点、核心进程、DNS 与 UDP 生效状态。

“检查更新”用于查询版本和获取下载入口。整包升级使用本项目离线包，阻止用上游整包直接覆盖本地修改；规则与核心更新仍保留。

安装包顶层目录必须是 `shadowsocks/`。源码构建方法见下方“开发与打包”。

## VLESS + Reality 的 UDP 使用方式

### 同步 UDP 与 TCP

下表描述可代理的目标范围，最终还受节点能力、模式、ACL、黑白名单及运行环境约束。

| 档位 | UDP 范围 | 使用建议 |
|---|---|---|
| 关闭 | 关闭常规 UDP 同步 | 不需要 UDP 透明代理时使用 |
| 仅代理 QUIC | UDP/443 与黑名单目标 UDP | 浏览器 HTTP/3 等需求 |
| 仅代理 QUIC+Game | 上述范围，加指定 Game 端口 | 使用 UDP 的游戏，填写实际所需端口 |
| 全量 UDP | 当前模式与 ACL 范围内的 UDP | 处理量通常更大，应结合设备负载选择 |

UDP/53 留给 DNS 链路。“游戏模式”是另一个仅面向 SS-libev 的模式，可能形成独立 UDP 需求；VLESS 游戏使用“QUIC+Game”档，不需要切换该游戏模式。普通 Vision 静态回退下的黑名单非 443 UDP 例外见“已知边界”。

透明 UDP 需要核心与传输共同支持：SS 配合 simple-obfs 时无法按该组合转发 UDP；Naive、AnyTLS 当前没有接入本插件的透明 UDP 入站；Hysteria2 的 `udpTProxy` 与本固件旧内核存在限制，维持禁用。不能仅凭某协议本身支持 UDP，就认为插件已实现透明接管。

### QUIC 优先探测

在“仅代理 QUIC”或“QUIC+Game”下，可显式开启 **QUIC 优先探测**，默认关闭。适用于：

- Xray 的 VLESS + TCP（非 HTTP header）+ TLS/Reality。
- Flow 为 `xtls-rprx-vision` 或 `xtls-rprx-vision-udp443`。
- 自定义 JSON 的实际默认出站符合上述条件，只有一个服务器和一个用户，且没有保留 tag 冲突。

启用后由单个 Xray 承载两条出站：

```text
TCP 业务 → 原默认出站，保留节点原 flow
UDP 业务与 H3 探针 → 派生 agentout-udp，使用客户端 -udp443
```

启动初期先由有效的 UDP443 守卫促应用使用 TCP；后台通过回环 UDP 桥实测 Cloudflare/Google 的 HTTP/3，成功后放行应代理的 QUIC。后续按周期探测、失败确认和恢复阈值切换，正常切换仅控制 UDP443。

**服务器保持普通 `xtls-rprx-vision` 即可。** `-udp443` 是客户端放开 UDP443 的后缀，普通非 443 UDP 游戏通常不需要它。游戏若使用 UDP443，也受 QUIC 开关控制，并不保证支持 TCP 回退。

这套逻辑有轮询和恢复等待；Xray 不会把 QUIC 请求自动转换为 TCP 请求，是否重试 TCP 由应用决定。VLESS+Reality 的外层仍为 TCP，不能据此承诺游戏低延迟或 HTTP/3 一定更快。guard 异常与重建期间的限制见下文。

关闭自动探测时，普通 Vision 走静态跳过 UDP443 的策略；`-udp443` 则按固定 UDP 配置运行。全量 UDP 不参与这套主动 QUIC 状态机。

### 自定义 JSON

主运行和节点测速共用出站提取规则：读取 `outbounds`，或兼容旧 `outbound`，由插件重建入站及必要配置。任意顶层 `routing`、`dns`、`policy` 等不会原样执行。

自动 QUIC 要求第一个实际出站符合资格，不跳过开头的 freedom/fragment 去寻找代理。派生 UDP 出站去掉 Mux，保留主出站的服务器、Reality 参数及辅助出站依赖；TCP 主出站保持用户配置。

## DNS、SSH 与状态解读

**DNS 劫持**只把 LAN 的 UDP/53 导向本机 dnsmasq，不拦截 DoH/DoT，也不接管 TCP/53。dnsmasq-fastlookup 必须通过配置检查并成功挂载才算生效，详细状态会展示实际结果。

DNS 现场复测先查询 `github.com`，失败后查询 `www.wikipedia.org`，每次最多 5 秒，中间等待 1 秒。目标和预算调整用于减少短时失败影响；不代表已经证明每一次旧版失败都由同一个原因引起。

**SSH 端口跳过**默认关闭，默认目的 TCP 端口为 22，可设为 1–65535 的单一端口。启用后优先于本插件的代理规则，按端口匹配，不识别 SSH 协议，也不覆盖其他插件的策略。保存后需断开旧连接再重连，已有连接可能保留 conntrack 映射。

| 状态 | 能说明什么 |
|---|---|
| 国内/国外连接耗时 | httping 的连通性样本，不等于游戏 RTT 或 H3 延迟 |
| 出口 IPv4 | 独立 HTTPS 出口探测结果，绑定本次运行代次 |
| UDP“链路就绪” | 本地监听、规则及策略路由检查通过 |
| UDP“有流量” | 两次采样之间本插件 TPROXY 计数增加 |
| QUIC `passed / quic_allowed` | 指定目标 H3 样本通过，UDP443 策略已放行 |
| DNS `ready` | 本机 DNS 查询样本成功，需结合来源与时间查看 |

TPROXY 累计计数不证明每个远端 UDP 请求都有应答；H3 探针成功也不能单独证明 LAN 接管正常。应结合详细状态中的核心归属、规则计数和样本时间判断。

## 已知边界

5.4.5 已在 R7000 的自定义 VLESS + Reality + 普通 Vision 配置下验证 H3 成功、LAN UDP443 接管、DNS 现场查询及出口检测。故障降级、恢复、游戏和长期负载仍需分别验收。

代码审计确认以下问题尚未全部修补：

- QUIC guard 安装失败、运行中丢失或校验异常时，部分分支仍可能让 UDP443 返回系统转发，不能保证促应用回退 TCP。
- 普通 Vision 静态回退的部分档位会同时停止黑名单非 443 UDP 代理。
- `outbounds: []` 与旧 `outbound` 同时存在时，资格检测和实际生成的归一化不一致。
- DNS 过期样本被丢弃时，诊断可能误写“解析正常”；同代出口 report/meta 也存在短暂不一致窗口。
- 重建期间尚无全过程阻止绕过的保证；本版没有完整 IPv6 代理及防绕过支持。

触发条件、代码位置、验证方法和修补优先级见 [5.4.5 审计报告](docs/review-5.4.5.md)。这些是条件性边界，不代表正常运行必然触发。

本分支已退役订阅与链接导入、本地聚合、HAProxy 负载均衡及旧 UDP 加速组件；保留节点管理、备份恢复、规则和核心更新。不要用旧版说明恢复已退役入口。

## 开发与打包

```text
shadowsocks/               插件本体与离线包内容
  ss/ssconfig.sh           启停、DNS、核心与防火墙主流程
  scripts/                 配置生成、探测、诊断及更新脚本
  ss/cru/udp.sh            本地 UDP 链路与计数采样
  webs/、res/              网页与静态资源
Source/v2ray_bin-main/     本地上游参照与二进制输入，不随本仓库分发
tools/                    打包工具、二进制清单及 AnyTLS 构建锁
tests/                    Shell/Python/JavaScript 回归
docs/                     按版本记录的架构与审计证据
```

需要 **Python 3.11+**、Node.js；Shell 回归在 WSL/Linux 下运行，部分核心验证还需对应 ARM/QEMU 环境。从仓库根目录执行：

```sh
python3 -m unittest discover -s tests -v
node tests/test_ui.cjs
node tests/test_ui_save.cjs
node tests/test_ui_socks5.cjs
python3 tools/build_package.py verify
```

打包前准备好与 [来源清单](tools/binary-manifest.json) 对应的本地 Source 输入及固定 AnyTLS 构建产物，再执行：

```sh
python3 tools/build_package.py build --output dist/shadowsocks-5.4.5.tar.gz
```

`verify` 只校验；`build` 会同步 `binaries.list` 允许分发的二进制并更新 manifest，再生成离线包及 `.sha256`、`.binaries.json`。工具核验来源、ARM ELF、脚本 LF/无 BOM、归档权限与逐文件内容，拒绝 `bin/` 中未列入分发清单的组件，不下载或改写 Source。

本轮主体回归记录为 **312 通过、1 失败、2 跳过**；失败是旧生成器字符串断言未同步。后续 DNS 增量定向验证 **21/21 通过**。具体快照与限制见审计报告，不能将这些结果理解为所有设备和协议均已通过实机验证。
