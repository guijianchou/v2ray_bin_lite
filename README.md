# Shadowsocks for koolshare Merlin 380 ARM（v2ray_bin_lite 稳定版分支）

面向 **网件 R7000 / koolshare 梅林 380 / ARMv7 / Linux 2.6.36.4** 的代理插件，重点维护 Xray、UDP 分流、DNS 和旧固件兼容性。本仓库是 v2ray_bin_lite 的**稳定版分支**：插件本体沿用 koolshare 软件中心的 `shadowsocks` 包名，上游来源见下方“功能与适配”末尾。

[![版本](https://img.shields.io/badge/version-5.4.6-blue)](CHANGELOG.md)
![平台](https://img.shields.io/badge/platform-R7000%20%2F%20Merlin%20380%20ARMv7-green)
![内核](https://img.shields.io/badge/kernel-Linux%202.6.36.4-lightgrey)
![支持范围](https://img.shields.io/badge/network-IPv4-orange)

| 项目 | 当前状态 |
|---|---|
| 当前版本 | **5.4.6**（[变更记录](CHANGELOG.md) · [修复与验收报告](docs/review-5.4.6.md)） |
| 主要验证设备 | 网件 R7000（同为 380 平台的其他机型、固件版本不代表已实测） |
| 支持范围 | IPv4；本版仍无完整 IPv6 透明代理支持 |
| 包内核心 | Xray 26.6.1、Hysteria2 2.14.0、shadowsocks-libev 3.3.6、Trojan-Go 0.10.10、AnyTLS 0.0.13-merlin.1、ss-curl 8.10.1（共 26 个二进制，[来源与 SHA-256 清单](tools/binary-manifest.json)） |
| 本版要点 | 修复 QUIC 守卫异常处置、自定义 JSON 出站归一化、DNS/出口单键权威快照与 UDP/DNS 并发锁序等问题；代理核心二进制沿用既有来源，本轮没有升级 Xray。细节见变更记录与验收报告，不在此复述 |

**目录：** [功能与适配](#功能与适配) · [安装与升级](#安装与升级) · [VLESS + Reality 的 UDP 使用方式](#vless--reality-的-udp-使用方式) · [DNS、SSH 与状态解读](#dnsssh-与状态解读) · [已知边界](#已知边界) · [已退役功能](#已退役功能) · [开发与打包](#开发与打包)

> ⚠️ 升级前先看[已退役功能](#已退役功能)：订阅与链接导入、本地聚合、HAProxy 负载均衡等已退役；整包升级请使用本项目离线包，不要用上游整包直接覆盖。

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
2. 从 [Releases](https://github.com/guijianchou/v2ray_bin_lite/releases) 获取本项目离线包，或按下方方法构建；在 koolshare 软件中心选择对应版本安装包（本版名称为 `shadowsocks-5.4.6.tar.gz`）。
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

UDP/53 留给 DNS 链路。“游戏模式”是另一个仅面向 SS-libev 的模式，可能形成独立 UDP 需求；VLESS 游戏使用“QUIC+Game”档，不需要切换该游戏模式。普通 Vision 的静态策略仅排除 UDP443，黑名单非 443 UDP 仍遵守模式和 ACL；无效 Game 端口不会取消这条独立路径。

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

5.4.6 核对 guard 的挂接顺序及完整子链，并尝试用已保存策略修复。无法确认 guard 时优先保留 UDP443 接管；普通 Vision 的静态核心可能拒绝该流量，此时只能等待应用超时重试，不能宣称快速 TCP 回退成功。规则查询、锁或校验器不可用也不会被当作正常策略切换。

关闭自动探测时，普通 Vision 走静态跳过 UDP443 的策略；`-udp443` 则按固定 UDP 配置运行。全量 UDP 不参与这套主动 QUIC 状态机。

### 自定义 JSON

主运行和节点测速共用出站提取规则：读取 `outbounds`，或兼容旧 `outbound`，由插件重建入站及必要配置。任意顶层 `routing`、`dns`、`policy` 等不会原样执行。

5.4.6 的资格检测、普通 Vision 检测和实际生成共用同一提取函数：非空 `outbounds` 数组优先；否则尝试有效的旧 `outbound` 对象。空数组与旧字段并存不再产生检测与运行配置不一致。

自动 QUIC 要求第一个实际出站符合资格，不跳过开头的 freedom/fragment 去寻找代理。派生 UDP 出站去掉 Mux，保留主出站的服务器、Reality 参数及辅助出站依赖；TCP 主出站保持用户配置。

## DNS、SSH 与状态解读

**DNS 劫持**只把 LAN 的 UDP/53 导向本机 dnsmasq，不拦截 DoH/DoT，也不接管 TCP/53。dnsmasq-fastlookup 必须通过配置检查并成功挂载才算生效，详细状态会展示实际结果。

DNS 现场复测先查询 `github.com`，失败后查询 `www.wikipedia.org`，每次最多 5 秒，中间等待 1 秒。目标和预算调整用于减少短时失败影响；不代表已经证明每一次旧版失败都由同一个原因引起。

复测现在区分超时、查询失败、无有效 IPv4、运行代次变化取消及状态发布失败。启动、详细页复测和降级后的受控重试是不同触发源；DNS 正常时不会固定每五分钟重新查询。出口地址与其元数据改从单一运行快照读取，旧字段只用于兼容输出。

**SSH 端口跳过**默认关闭，默认目的 TCP 端口为 22，可设为 1–65535 的单一端口。启用后优先于本插件的代理规则，按端口匹配，不识别 SSH 协议，也不覆盖其他插件的策略。保存后需断开旧连接再重连，已有连接可能保留 conntrack 映射。

| 状态 | 能说明什么 |
|---|---|
| 国内/国外连接耗时 | httping 的连通性样本，不等于游戏 RTT 或 H3 延迟 |
| 出口 IPv4 | 独立 HTTPS 出口探测结果，绑定本次运行代次 |
| UDP“链路就绪” | 本地监听、规则及策略路由检查通过 |
| UDP“有流量” | 两次采样之间本插件 TPROXY 计数增加 |
| QUIC `passed / quic_allowed` | 指定目标 H3 样本通过，UDP443 策略已放行 |
| DNS `ready` | 本机 DNS 查询样本成功，需结合来源与时间查看 |
| UDP socket drops | 同一 PID/starttime/inode 下的累计接收丢弃及采样增量，不等于业务端到端丢包率 |

TPROXY 累计计数不证明每个远端 UDP 请求都有应答；H3 探针成功也不能单独证明 LAN 接管正常。应结合详细状态中的核心归属、规则计数和样本时间判断。

## 已知边界

5.4.5 的 R7000 历史日志支持自定义 VLESS + Reality + 普通 Vision 正常链路连续使用约 13 小时后仍可用；这些日志不能作为 5.4.6 新增异常处理的实机验收。

- 5.4.6 修补的 F545-01 至 F545-04 及状态一致性路径已加入定向回归，最终整体验证记录见新报告；历史审计保留原缺陷证据。
- 重建增加基于旧 LAN 策略的临时保护链及集合副本，覆盖原已选择流量；它不是整个防火墙的原子替换，也不承诺所有外部规则、CTF 或多故障组合下都无法绕过。
- 明确停止会尝试解除过渡保护；清理失败返回错误并保留恢复文件。安装/卸载遇到停止失败会中止，排除冲突后再重试。
- H3 探测有调度间隔；TTL 由 worker 执行时检查。守卫无法恢复、规则无法读写或核心不可用时可能保留保护并要求重新应用，不能把异常文案等同实际快速回退。
- 强制 UDP 故障后的恢复、UDP443 游戏、非 443 Game 连续性、重建时 WAN 流量与长期 CPU/内存负载仍需实机验收。
- 新增 drops 观察不调整 sysctl、Go GC 或缓冲参数；先关联同 socket 增量与业务现象。本版仍无完整 IPv6 透明代理支持。

修复触发条件、当前行为和验收边界见 [5.4.6 报告](docs/review-5.4.6.md)。


## 已退役功能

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
python3 tools/build_package.py build --output dist/shadowsocks-5.4.6.tar.gz
```

`verify` 只校验；`build` 会同步 `binaries.list` 允许分发的二进制并更新 manifest，再生成离线包及 `.sha256`、`.binaries.json`。工具核验来源、ARM ELF、脚本 LF/无 BOM、归档权限与逐文件内容，拒绝 `bin/` 中未列入分发清单的组件，不下载或改写 Source。

5.4.6 最终回归覆盖 **375 项：373 通过、2 跳过、0 失败**；跳过的是 AnyTLS 隔离网络转发测试。三组 UI 检查、33 个 Shell 脚本语法与 LF/无 BOM、26 个二进制来源及离线包逐文件校验通过。分组与证据边界见 [修复与验收报告](docs/review-5.4.6.md)。WSL 未安装 Node 时，可通过 `NODE_BIN` 指定可执行文件供状态 UI 消费测试使用；本地/QEMU 检查不替代路由器实机验证。
