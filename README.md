# Shadowsocks for koolshare Merlin 380 ARM

面向网件 **R7000 / koolshare 梅林 380 / ARMv7（Linux 2.6.36.4）** 的代理插件，重点维护 Xray、UDP 分流、DNS 与旧固件兼容性。本仓库是 v2ray_bin_lite 的稳定版分支，插件以 koolshare 软件中心的 `shadowsocks` 包名发布。

[![版本](https://img.shields.io/badge/version-27.1.2-blue)](CHANGELOG.md)
![平台](https://img.shields.io/badge/platform-R7000%20%2F%20Merlin%20380%20ARMv7-green)
![内核](https://img.shields.io/badge/kernel-Linux%202.6.36.4-lightgrey)
![支持范围](https://img.shields.io/badge/network-IPv4-orange)

**当前版本 27.1.2**（日历版本 `YY.M.D`） · 仅 IPv4 · [变更记录](CHANGELOG.md) · [二进制来源清单](tools/binary-manifest.json)

> [!WARNING]
> 升级前先看 [6. 停止维护和删减功能](#6-停止维护和删减功能)：在线订阅、本地聚合、HAProxy 等已删减（“添加节点”弹窗支持单条 `vless://` 与 `hy2://` 本地链接解析导入）；整包升级只使用本项目发布包，不要用上游整包覆盖。

**目录：** [实机界面](#实机界面) · [1. 功能与适配](#1-功能与适配) · [2. 安装与升级](#2-安装与升级) · [3. UDP 分流策略](#3-udp-分流策略vless--reality) · [4. DNS、SSH 与状态解读](#4-dnsssh-与状态解读) · [5. 进阶：自定义 JSON 与 QUIC 探测原理](#5-进阶自定义-json-与-quic-探测原理) · [6. 停止维护和删减功能](#6-停止维护和删减功能) · [7. 开发与打包](#7-开发与打包)

## 实机界面

![服务状态：代理开关、代理核心与累计流量、分流与 DNS、国内外出口](docs/images/ui-status.jpg)

上图为 R7000 上的实机主界面（出口 IP 已替换为示例地址，其余为真实运行数据）：顶栏是代理开关、版本与路由器端「检查更新」反馈；下方三段总览从左到右依次是代理核心（Xray 运行时间、本次节点累计上传/下载流量、内存占用与空闲内存）、当前节点与分流模式及 DNS 状态（UDP/53 劫持、fastlookup、ChinaDNS-NG）、国内外出口 IPv4 与连通性延迟，以及 TCP / UDP QUIC 转发计数。各项指标怎么读、什么不算故障，见 [4. DNS、SSH 与状态解读](#4-dnsssh-与状态解读)。

## 1. 功能与适配

- 节点手动添加、编辑、测速、备份恢复，以及**单条协议链接本地解析导入**（首版支持 `vless://` 探测路由 Xray 版本自动生成 `flat`/`vnext` 自定义 JSON，及 `hy2://` / `hysteria2://` 回填节点表单）；存量 SSR 节点的分组名前缀保留显示。注意：「清空配置」会删除全部节点和插件设置并关闭代理，恢复配置会停插件并替换全部设置，操作前先备份。
- 五种使用模式（gfwlist、大陆白名单、游戏、全局代理、回国）按模式、黑白名单、客户端和目标端口分流，支持访问控制（ACL）。
- 同步 UDP 与 TCP 四档策略，以及符合条件的 VLESS 节点 QUIC 优先探测。
- 默认 LAN UDP/53 劫持、国内外 DNS 分流及可选 dnsmasq-fastlookup。
- 主界面 P2-A 三段运行状态总览：展示代理核心状态/运行时间/内存占用与本次节点期间累计隧道流量、当前节点/模式与 DNS 状态及启用模式、国内外出口 IPv4/连通性、TCP/UDP/Game 转发计数及详细运行诊断。
- Xray HTTP/TLS 域名嗅探、SSH 目的端口跳过、规则更新（可定时或立即更新），以及 Xray / NaiveProxy / Hysteria2 核心更新（更新时代理会短暂中断）。
- 附加功能含定时/触发重启（实验）；另有独立账号的 SOCKS5 服务页，不在主导航暴露，需直达 `Main_SsLocal_Content.asp` 打开。

| 协议或核心 | 当前范围 |
|---|---|
| SS / SS2022 | 保留；传统 SS 使用 ss-libev，SS2022 与 method=none 使用 Xray |
| VMess / VLESS | 使用 Xray；VLESS 支持单条 `vless://` 解析为自定义 JSON（自动适配 `flat`/`vnext`）、支持符合条件的 Vision、TLS、Reality、XHTTP、HTTPUpgrade 组合 |
| Trojan / Trojan-Go | 保留 Trojan / Trojan-Go 核心选项（Trojan-Go 可选 WS）；两者均由当前定制 Xray 承载，包内 trojan-go 二进制不作为节点运行时 |
| Hysteria2 | 保留 TCP 透明代理、单条 `hy2://`/`hysteria2://` 解析导入及按节点保存的高级设置；本固件禁用其透明 UDP |
| AnyTLS | 保留，使用带证书验证补丁的构建 |
| SSR / NaiveProxy | 保留存量节点运行与编辑，没有独立新增标签 |

新增节点对话框的标签为 Shadowsocks、Xray、Trojan / HY2 / AnyTLS 三个；Hysteria2、AnyTLS 等通过 Trojan 类别下的核心选项配置。协议、传输和安全层须符合界面与后台校验，不能任意组合。

当前包内主要组件：Xray **26.6.1**、Hysteria2 **2.14.1**、shadowsocks-libev **3.3.6**、Trojan-Go **0.10.10**、AnyTLS **0.0.13-merlin.1**、ss-curl **8.10.1**。完整 **26 个二进制**的来源、版本和 SHA-256 见清单；这里列的是包内版本。

本项目基于 [cary-sas/v2ray_bin](https://github.com/cary-sas/v2ray_bin)，其上游衍生自 [fancyss_arm380](https://github.com/hq450/fancyss_history_package/tree/master/legacy/fancyss_arm380)。离线包仅适用于 koolshare 梅林 380 改版固件（X7.2-7.9.1）、Linux 内核 2.6.36.4、ARMv7 的机型。参考上游支持机型如下：

| 系列 | 机型 |
|---|---|
| 华硕 | RT-AC56U、RT-AC68U、RT-AC66U-B1、RT-AC1900P、RT-AC87U、RT-AC88U、RT-AC3100、RT-AC3200、RT-AC5300 |
| 网件 | R6300V2、R6400、R6900、R7000、R8000、R8500 |
| Linksys EA | EA6200、EA6400、EA6500v2、EA6700、EA6900 |
| 华为 | WS880 |

其中 **R7000 是本项目的主要验证设备**，其余机型为上游平台支持范围，未逐台实测；同为 380 平台不代表其他机型、固件版本都已验证，安装前请先备份并保留可回退的安装包。

## 2. 安装与升级

1. 备份节点和插件配置，保留可回退的安装包。
2. 从 [Releases](https://github.com/guijianchou/v2ray_bin_lite/releases) 获取本项目离线包，或按下方方法构建；在 koolshare 软件中心选择对应版本安装包（本版名称为 `shadowsocks-27.1.2.tar.gz`）。安装前用 Release 附带的 `.sha256` 文件核对离线包的 SHA-256，校验不一致时不要安装，重新下载后再核对。
3. 升级后强制刷新浏览器页面，检查节点、模式及 UDP/DNS 设置，再保存应用。
4. 打开“详细状态”，核对实际运行节点、核心进程、DNS 与 UDP 生效状态。

“检查更新”由路由器端 `ss_update_check.sh` 执行，查询本项目版本和 Release 安装包；发现新版本后在顶栏直接给出“在线更新”和“离线包 ↗”入口。在线更新下载 `guijianchou/v2ray_bin_lite` 的 `shadowsocks-<ver>.tar.gz`，用同名 `.sha256` 校验，通过后在生命周期锁保护下解压并运行 `install.sh`。不要用上游 `cary-sas/v2ray_bin` 整包覆盖；规则更新与 Xray / NaiveProxy / Hysteria2 核心更新仍保留各自来源，且全部更新路径统一复用带 TLS 证书校验的下载封装。

检查更新、插件在线更新、规则更新与核心更新均默认优先经本机 SOCKS `127.0.0.1:23456` 下载：仅在连接/传输错误时经代理自动重试 3 次，3 次均失败后自动回退直连（若本机代理未监听则直接直连）；若遇到 GitHub API 限流/接口报错或 GitHub HTTP 错误，将明确提示错误原因且不回退直连。工具脚本失败退出时日志弹窗会保留错误状态且不再自动倒计时刷新。

安装包顶层目录必须是 `shadowsocks/`。源码构建方法见下方“开发与打包”。

## 3. UDP 分流策略（VLESS + Reality）

### 3.1 同步 UDP 与 TCP：四档怎么选

下表描述可代理的目标范围，最终还受节点能力、模式、ACL、黑白名单及运行环境约束。

| 档位 | UDP 范围 | 使用建议 |
|---|---|---|
| 关闭 | 关闭常规 UDP 同步 | 不需要 UDP 透明代理时使用 |
| 仅代理 QUIC | UDP/443 与黑名单目标 UDP | 浏览器 HTTP/3 等需求 |
| 仅代理 QUIC+Game | 上述范围，加指定 Game 端口 | 使用 UDP 的游戏，填写实际所需端口 |
| 全量 UDP | 当前模式与 ACL 范围内的 UDP | 处理量通常更大，应结合设备负载选择 |

UDP/53 留给 DNS 链路。“游戏模式”是另一个仅面向 SS-libev 的模式，可能形成独立 UDP 需求；VLESS 游戏使用“QUIC+Game”档，不需要切换该游戏模式。普通 Vision 的静态策略仅排除 UDP443，黑名单非 443 UDP 仍遵守模式和 ACL；无效 Game 端口不会取消这条独立路径。

透明 UDP 需要核心与传输共同支持：SS 配合 simple-obfs 时无法按该组合转发 UDP；Naive、AnyTLS 当前没有接入本插件的透明 UDP 入站；Hysteria2 的 `udpTProxy` 与本固件旧内核存在限制，维持禁用。不能仅凭某协议本身支持 UDP，就认为插件已实现透明接管。

## 4. DNS、SSH 与状态解读

主界面三段总览（见顶部[实机界面](#实机界面)）的各项指标按下表解读；DNS 与 SSH 的实际行为如下。

**DNS 劫持**只改道 LAN 的 UDP/53 到本机 dnsmasq，不专门拦截 DoH/DoT；TCP/53 不被劫持到本机 dnsmasq，但仍可能按普通 TCP 代理规则被代理。dnsmasq-fastlookup 必须通过配置检查并成功挂载才算生效，详细状态会展示实际结果；已挂载状态下重新应用不会重复预检。全局设定中另有中国 DNS 选择、节点域名解析方式（dns2socks / ss-tunnel / cdns / chinadns1 / chinadns2 / https_dns_proxy / v2ray_dns / 直连 / SmartDNS / ChinaDNS-NG）与自定义 dnsmasq 配置。

DNS 现场复测先查询 `github.com`，失败后查询 `www.wikipedia.org`，每次最多 5 秒，中间等待 1 秒（启动后台检查的间隔为 2 秒）。目标和预算调整用于减少短时失败影响；不代表已经证明每一次旧版失败都由同一个原因引起。

复测现在区分超时、查询失败、无有效 IPv4、运行代次变化取消及状态发布失败。启动、详细页复测和降级后的受控重试是不同触发源；DNS 正常时不会固定每五分钟重新查询。出口地址与其元数据改从单一运行快照读取，旧字段只用于兼容输出。

**SSH 端口跳过**默认关闭，默认目的 TCP 端口为 22，可设为 1–65535 的单一端口。启用后优先于本插件的代理规则，按端口匹配，不识别 SSH 协议，也不覆盖其他插件的策略。保存后需断开旧连接再重连，已有连接可能保留 conntrack 映射。

| 状态 | 能说明什么 |
|---|---|
| 国内/国外连接耗时 | httping 的连通性样本，不等于游戏 RTT 或 H3 延迟 |
| 出口 IPv4 | 独立 HTTPS 出口探测结果，绑定本次运行代次；国外出口同代次内连续 1–2 次瞬时失败时沿用上次确认值并标记 cached，第 3 次才清除，显示值可滞后 |
| UDP“链路就绪” | 本地监听、规则及策略路由检查通过 |
| UDP“有流量” | 自上次基线采样以来本插件 TPROXY 计数有增加（基线至少 60 秒才滚动，窗口见详细状态文案） |
| QUIC `passed` | 指定目标 H3 样本通过 |
| QUIC `quic_allowed` | UDP443 策略当前放行；复核中或探测异常时也可能保持放行，需结合样本状态看 |
| DNS `ready` | 本机 DNS 查询样本成功，需结合来源与时间查看 |
| UDP socket drops | 同一 PID/starttime/inode 下的累计接收丢弃及采样增量，不等于业务端到端丢包率 |

TPROXY 累计计数不证明每个远端 UDP 请求都有应答；H3 探针成功也不能单独证明 LAN 接管正常。应结合详细状态中的核心归属、规则计数和样本时间判断。

### 出问题时先看什么

1. 先打开“详细状态”对照上表看，并到“查看日志”标签页看最近的启停与错误记录：实际运行节点是不是你选的那个、核心进程是否在跑、DNS 是否 `ready`、UDP 是“链路就绪”还是已有流量。状态文案是样本结论，先结合核心归属、规则计数和样本时间判断，不要只看一行字。
2. 升级后异常，先强制刷新浏览器页面，再检查节点、模式及 UDP/DNS 设置并重新保存应用；改过 SSH 端口跳过等规则后，断开旧连接再重连。
3. 只有 UDP/QUIC 不通时，回看 [3. UDP 分流策略](#3-udp-分流策略vless--reality)：确认档位、模式与 ACL 覆盖了目标流量，并注意部分协议/组合本身不支持透明 UDP（如 SS+simple-obfs、Naive、AnyTLS、Hysteria2 的固件限制）。
4. 仍解决不了，到 [Issues](https://github.com/guijianchou/v2ray_bin_lite/issues) 反馈：写清固件与插件版本、节点协议与模式、复现步骤，并附详细状态截图——**截图前隐去出口 IP、服务器地址和 UUID 等节点凭据**。

## 5. 进阶：自定义 JSON 与 QUIC 探测原理

> [!NOTE]
> 本节是原理与资格条件，日常使用只需看 [3. UDP 分流策略](#3-udp-分流策略vless--reality)。只有开启 QUIC 优先探测、或使用自定义 JSON 节点时才需要读。

### 5.1 自定义 JSON

主运行和节点测速共用出站提取规则：读取 `outbounds`，或兼容旧 `outbound`，由插件重建入站及必要配置。任意顶层 `routing`、`dns`、`policy` 等不会原样执行。

资格检测、普通 Vision 检测和实际生成共用同一出站提取函数：非空 `outbounds` 数组优先；否则尝试有效的旧 `outbound` 对象。空数组与旧字段并存时，三处按同一规则取舍，不会出现检测通过、生成却用另一出站的不一致。

自动 QUIC 要求第一个实际出站符合资格，不跳过开头的 freedom/fragment 去寻找代理。派生 UDP 出站去掉 Mux（手动节点则在生成时关闭 Mux），保留主出站的服务器、Reality 参数及辅助出站依赖；TCP 主出站保持用户配置。

<details>
<summary><strong>5.2 QUIC 优先探测：适用条件、工作方式与异常处置</strong>（点击展开）</summary>

在“仅代理 QUIC”或“QUIC+Game”下，可显式开启 **QUIC 优先探测**，默认关闭。适用于：

- Xray 的 VLESS + TCP（非 HTTP header）+ TLS/Reality。
- Flow 为 `xtls-rprx-vision` 或 `xtls-rprx-vision-udp443`。
- 自定义 JSON 的实际默认出站符合上述条件，只有一个服务器和一个用户，且没有与派生出站保留 tag（`agentout-udp`）冲突。

启用后由单个 Xray 承载 TCP 与 UDP 两条主出站（自定义 JSON 含辅助出站时另有依赖出站）：

```text
TCP 业务 → 原默认出站，保留节点原 flow
UDP 业务与 H3 探针 → 派生 agentout-udp，使用客户端 -udp443
```

启动初期先由有效的 UDP443 守卫促应用使用 TCP；后台通过回环 UDP 桥实测 Cloudflare/Google 的 HTTP/3，成功后放行应代理的 QUIC。后续按周期探测、失败确认和恢复阈值切换，正常切换仅控制 UDP443。

**服务器保持普通 `xtls-rprx-vision` 即可。** `-udp443` 是客户端放开 UDP443 的后缀，普通非 443 UDP 游戏通常不需要它。游戏若使用 UDP443，也受 QUIC 开关控制，并不保证支持 TCP 回退。

这套逻辑有轮询和恢复等待；Xray 不会把 QUIC 请求自动转换为 TCP 请求，是否重试 TCP 由应用决定。VLESS+Reality 的外层仍为 TCP，不能据此承诺游戏低延迟或 HTTP/3 一定更快。guard 异常与重建期间的限制见下文。

运行时会核对 guard 的挂接顺序及完整子链，并尝试用已保存策略修复。无法确认 guard 时优先保留 UDP443 接管；普通 Vision 的静态核心可能拒绝该流量，此时只能等待应用超时重试，不能宣称快速 TCP 回退成功。规则查询、锁或校验器不可用也不会被当作正常策略切换。

关闭自动探测时，普通 Vision 走静态跳过 UDP443 的策略；`-udp443` 则按固定 UDP 配置运行。全量 UDP 不参与这套主动 QUIC 状态机。

</details>

## 6. 停止维护和删减功能

先说明验收情况：R7000 上自定义 VLESS + Reality + 普通 Vision 正常链路曾有连续使用约 13 小时的历史日志，但历史日志不能替代当前异常处理路径的实机验收；下述边界以当前行为为准，逐版修复过程与证据见验收报告。

- 状态一致性与异常处理路径已加入定向回归，整体验证记录见验收报告；历史审计保留原缺陷证据。
- 重建增加基于旧 LAN 策略的临时保护链及集合副本，覆盖原已选择流量；它不是整个防火墙的原子替换，也不承诺所有外部规则、CTF 或多故障组合下都无法绕过。
- 明确停止会尝试解除过渡保护；清理失败返回错误并保留恢复文件。卸载时无条件先停止、失败即中止；安装时仅当旧插件启用中或存在过渡保护残留才尝试停止，停止失败同样中止，排除冲突后再重试。
- H3 探测有调度间隔；TTL 由 worker 执行时检查。守卫无法恢复、规则无法读写或核心不可用时可能保留保护并要求重新应用，不能把异常文案等同实际快速回退。
- 强制 UDP 故障后的恢复、UDP443 游戏、非 443 Game 连续性、重建时 WAN 流量与长期 CPU/内存负载仍需实机验收。
- 新增 drops 观察本身不新增 sysctl、GC 或缓冲调整（Xray 启动时的 GOGC/GOMEMLIMIT 设置为既有行为）；先关联同 socket 增量与业务现象。本版仍无完整 IPv6 透明代理支持。

修复触发条件、当前行为和验收边界见 [5.4.9 报告](docs/review-5.4.9.md)。5.4.8 的节点校验与默认代理更新见 [5.4.8 报告](docs/review-5.4.8.md)，5.4.7 的 HOLD、QUIC 守卫与在线更新见 [5.4.7 报告](docs/review-5.4.7.md)，5.4.6 的设计见 [5.4.6 报告](docs/review-5.4.6.md)。

### 6.1 已删减功能

本分支已删减在线订阅、本地聚合、HAProxy 负载均衡及旧 UDP 加速组件（含 koolgame 节点，存量节点只能删除）；新增节点弹窗支持单条 `vless://`（探测路由 Xray 版本生成 `flat`/`vnext` 自定义 JSON）与 `hy2://` / `hysteria2://` 链接本地解析导入，保留节点管理、备份恢复、规则和核心更新。不要用旧版说明恢复已删减的入口。

## 7. 开发与打包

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
tests/run_all.sh
# 或分步：
python3 -m unittest discover -s tests -v
node tests/test_ui.cjs
node tests/test_ui_save.cjs
node tests/test_ui_socks5.cjs
node tests/test_ui_uri_import.cjs
```

测试环境、分组、模拟方式和已知 xfail 见 [docs/testing.md](docs/testing.md)。

回归请串行运行：用例大量反复生成规则，慢机器上并行跑多个模块会因子进程超时误报。`verify`/`sync`/`build` 都依赖本地 Source 输入（见下），干净克隆里没有 `Source/` 时 `verify` 会直接报错，这不是包内二进制损坏。

打包前先准备与 [来源清单](tools/binary-manifest.json) 对应的本地 Source 输入。拉取上游 [cary-sas/v2ray_bin](https://github.com/cary-sas/v2ray_bin) 时只拉清单中每个 binary 所在的文件夹，不必全量克隆：`380_armv5/` 下对应组件的版本目录（含 `latest.txt` 与 `md5sum.txt`），以及 `shadowsocks/bin/` 中清单列出的 16 个文件（base64_encode、cdns、chinadns、chinadns-ng、chinadns1、dns2socks、dnsmasq、haveged、httping、https_dns_proxy、jq、koolbox、resolveip、rss-local、rss-redir、smartdns）。版本以清单 `source` 字段为准，下例为 27.1.2 对应版本：

```sh
git clone --depth 1 --filter=blob:none --sparse \
  https://github.com/cary-sas/v2ray_bin.git Source/v2ray_bin-main
cd Source/v2ray_bin-main
git sparse-checkout set --no-cone \
  '/380_armv5/curl/v8.10.1/*' \
  '/380_armv5/hysteria/latest.txt' '/380_armv5/hysteria/v2.14.1/*' \
  '/380_armv5/naive/latest.txt' '/380_armv5/naive/v127.0.6533.64-1/*' \
  '/380_armv5/shadowsocks-libev/v3.3.6/ss-local' \
  '/380_armv5/shadowsocks-libev/v3.3.6/ss-redir' \
  '/380_armv5/shadowsocks-libev/v3.3.6/ss-tunnel' \
  '/380_armv5/simple-obfs/obfs-local' \
  '/380_armv5/trojan-go/v0.10.10/*' \
  '/380_armv5/xray/latest.txt' '/380_armv5/xray/v26.6.1/*' \
  '/shadowsocks/bin/base64_encode' '/shadowsocks/bin/cdns' \
  '/shadowsocks/bin/chinadns' '/shadowsocks/bin/chinadns-ng' \
  '/shadowsocks/bin/chinadns1' '/shadowsocks/bin/dns2socks' \
  '/shadowsocks/bin/dnsmasq' '/shadowsocks/bin/haveged' \
  '/shadowsocks/bin/httping' '/shadowsocks/bin/https_dns_proxy' \
  '/shadowsocks/bin/jq' '/shadowsocks/bin/koolbox' \
  '/shadowsocks/bin/resolveip' '/shadowsocks/bin/rss-local' \
  '/shadowsocks/bin/rss-redir' '/shadowsocks/bin/smartdns'
cd ../..
```

上游更新后 `verify` 会报对应二进制 stale，确认升级后再跑 `sync`。打包前先跑 `verify`：工具会先检查 Source 的 binary 是否拉齐，缺失时一次列全并中止，不会打到一半才失败。再准备好固定 AnyTLS 构建产物后打包：

```sh
python3 tools/build_package.py verify
python3 tools/build_package.py build --output dist/shadowsocks-27.1.2.tar.gz
```

`verify` 只做二进制来源、ARM ELF、哈希核验，并拒绝 `bin/` 中未列入分发清单的组件；`build` 会按 `binaries.list` 把 Source 二进制同步进 `shadowsocks/bin/` 并更新 manifest，再生成离线包及 `.sha256`、`.binaries.json`，脚本 LF/无 BOM、退役文件、归档权限与逐文件校验在 build 时执行。工具不下载或改写 Source。

各版的回归覆盖、通过/跳过计数与证据边界记录在对应的修复与验收报告中（当前版见 [5.4.9 报告](docs/review-5.4.9.md)），README 不再复制会随版本过期的数字。WSL 未安装 Node 时，可通过 `NODE_BIN` 指定可执行文件供状态 UI 消费测试使用；本地/QEMU 检查不替代路由器实机验证。

路由器上另有 `shadowsocks/scripts/ss_pack.sh`，可把当前安装重打包为 `shadowsocks.tar.gz`，供自救或迁移时使用。

## 8. 许可证

本仓库自有代码（插件脚本的本仓库改动、`tests/`、`tools/`、`docs/` 及文档）以 GPLNC-1.0（PerryLink edition, revised 2026-12-21；`LicenseRef-PerryLink-GPLNC-1.0`）发布，见 [LICENSE](LICENSE) 与 [NOTICE](NOTICE)。GPLNC-1.0 是 GPLv3 衍生的 source-available 协议，NC 指 No Claude（非 NonCommercial）：不向 Anthropic, PBC 及协议定义的 Excluded Party 授予任何权利，被许可人也不得使用 Claude / Anthropic 工具处理本作品；非排除方的商业使用不受此限制。它不是 OSI/FSF 批准的开源协议。

上游脚本（fancyss / v2ray_bin，未附 LICENSE）与打包的 26 个第三方 binary 不在 GPLNC-1.0 覆盖范围内，各按其原协议分发，逐项声明见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
