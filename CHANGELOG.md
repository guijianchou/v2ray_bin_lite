# 变更记录

## 27.1.2 — 2027-01-02

本版起采用日历版本号（`YY.M.D`，兼容既有三段版本比较与在线更新检测：`27.1.2 > 5.5.1`），基于 koolshare Merlin 380 ARMv7 **X7.2–7.9.1** 固件基线，新增浏览器端单条协议链接解析导入（首版支持 `vless://` 与 `hy2://` / `hysteria2://`），补齐 VLESS `vnext` / `flat` 自定义 JSON 全链路双格式支持，并加固 X7.2 版本比较兜底。包内二进制保持不变（Xray 26.6.1、Hysteria2 2.14.1）。

### 27.1.2 主要更新

- **新增单条协议链接本地解析导入（首版 `vless://` 与 `hy2://` / `hysteria2://`）。** 在“添加节点”弹窗顶部增加单条链接导入入口（编辑存量节点时隐藏，不恢复在线订阅或任何已退役 `ss_online_*` 入口），全量以 ES5 实现 UTF-8 / Emoji 安全解码、码点安全 64 字符截断与不 trim 密码约束；放宽节点及主面板服务器（253）、端口（128）与密码（256）输入长度上限，避免长域名、端口跳跃段或 HY2 auth 被截断。
- **`vless://` 自动探测路由 Xray 版本生成 `flat` / `vnext` 自定义 JSON。** 点击解析 `vless://` 时优先读取 `ss_basic_xray_version` / 运行快照（零额外内存开销，避免 R7000 UPX 峰值内存抖动）；全新安装尚无缓存时通过 `ss_proc_status.sh` 轻量探针快路径（`ss_xray_probe_req`）实时探测 `/koolshare/bin/xray -version` 而不触碰诊断日志；探测到 `>= 25.9.11`（含包内 `26.6.1` 及移除 `vnext` 的 `26.12.22+`）自动输出新版 `flat` 结构，`< 25.9.11` 或探测失败兜底输出传统 `vnext` 结构。支持 `tcp`/`raw`（含 HTTP 伪装）、`ws`（含 `?ed=...`）、`grpc`、`xhttp`/`splithttp`（含 `extra` JSON）、`httpupgrade`、非 `none` VLESS Encryption（后量子加密）、REALITY `spx`/`pqv` 与 TLS `alpn`/`pcs`，并拒收已移除的 `h2`/`kcp`/`quic` 及 IPv6 / 非法组合。
- **全链路 9 处自定义 JSON 消费点统一双支持 `vnext` 与 `flat`。** 同步升级 `Main_Ss_Content.asp`（`readXrayForm`）、`ss_xray_config.sh`（入站前校验、普通 Vision 判定、QUIC 自动探测资格判定、Mux 剥离与 `agentout-udp` 派生，且保持 `packetEncoding: "xudp"` 仅注入旧版 `vnext` 不污染 `flat`）、`ssconfig.sh`（IPv4 引导解析与 `mangle` 会话流量端口统计）、`ss_reboot_job.sh`（DDNS 节点地址读取）及 `ss_proc_status.sh`（脱敏出站摘要补充 `schema=[flat|vnext]`）；`ss_webtest.sh` 复写自定义配置自动继承 `flat` 测速支持。
- **`hy2://` / `hysteria2://` 解析回填节点级独立表单。** 支持 `auth`（保留 `user:pass` 与首尾空格）、`mport` 端口跳跃、域名 SNI 回退、`insecure=1` 风险提示、`obfs=salamander`/`gecko` 与 4 字节混淆密码校验；明确拒收暂未支持的 `pinSHA256` 防止证书校验降级，默认 Brutal 100/200 Mbps、`fastOpen=开`、`lazy=开` 并提示本固件禁用 HY2 透明 UDP。
- **X7.2 固件基线 `ss_versioncmp()` 加固。** 在 `ss_compat.sh` 新增 `ss_versioncmp()`（优先调用固件 `versioncmp`，缺失时回退 POSIX `awk` 数值逐段比较），替换 `install.sh`、`ssconfig.sh`、`ss_webtest.sh` 与 `ss_v2ray_xray.sh` 四处调用。

### 验证与适用边界

- 目标仍为 koolshare Merlin 380 X7.2–7.9.1 / ARMv7 / Linux 2.6.36.4 / BusyBox 1.17，支持范围仍为 IPv4。本地自动化回归通过不等于 Merlin 380 真机已经验收。

## 5.5.1 — 2026-12-31

本文件仅保留当前及近期版本的合并记录。5.5.1 围绕主界面体验与可观测性完成两项重构：一是将“检查更新”迁移至路由器端并统一三条更新路径的代理优先策略（默认经本机代理、传输错误重试 3 次后回退直连、GitHub API/HTTP 错误不回退直连），移除主界面代理下载复选框并采用风格 1 圆点反馈；二是采用 P2-A 三段式桌面平铺运行状态总览，新增代理核心状态/运行时间/内存占用（`xx.xM / xxM 空闲`）、本次节点期间累计隧道流量统计（基于内核 `iptables -t mangle` 零依赖计数）以及 DNS 启用模式展示。包内二进制保持不变（Xray 26.6.1、Hysteria2 2.14.1）。

### 5.5.1 主要更新

- **检查更新迁移至路由器端并统一更新代理回退策略。** 移除页面“更新时通过本机代理下载”复选框；`ss_compat.sh` 新增 `ss_fetch_proxy_first()`，点击“检查更新”（`ss_update_check.sh`）以及插件在线更新（`ss_update.sh`）、规则更新（`ss_rule_update.sh`）、核心更新（`ss_v2ray_xray.sh`）统一默认走本机 SOCKS `127.0.0.1:23456`，仅在 curl 传输/连接错误时代理重试 3 次后回退直连，遇到 GitHub API 限流/接口异常或 HTTP 错误时明确区分报错且不回退直连；主界面更新反馈改为语义圆点状态与紧凑操作按钮（`在线更新`、`离线包 ↗`）。
- **重构主界面运行状态为 P2-A 三段拓扑总览。** 保持 Merlin 380 原生 750px 固定桌面宽度平铺，支持关闭态单行折叠与异常优先置顶横幅（核心退出、国外不可达、核心内存/错误日志告警、DNS 异常、出口探测中）；左栏展示代理核心（仅内核名 Xray / HY2 / SS 等 + 版本 + 运行时间）、中部展示本次节点累计上传/下载隧道流量、底部以圆点文本展示内存占用（`used / free 空闲`）；中栏加粗显示当前节点与模式，并竖排展示带圆点的 DNS 状态与当前启用的 DNS 模式（如 `dns2socks`、`ChinaDNS-NG`、`SmartDNS`、`cdns` 等）；右栏展示国外代理与国内直连出口 IPv4（点击复制）、延迟与时间戳，以及 TCP / UDP / Game 转发标签。
- **零第三方依赖核心遥测与会话流量统计。** `ssconfig.sh` 在启停时发布内核身份元数据（`/tmp/ss_core_meta.owner`）、当前 DNS 模式（`ss_runtime_dns_mode`），并在 `mangle` 表 `OUTPUT`/`INPUT` 建立 `SHADOWSOCKS_STAT_OUT` / `SHADOWSOCKS_STAT_IN` 统计链（节点切换或重启时自动清零，含 Hysteria2 端口跳跃段及自定义 Xray JSON 端口）；`udp.sh` 复用现有周期采样进程存活、TCP/3333 监听、`VmRSS` 与路由器空闲内存、运行时间、错误日志、TCP REDIRECT 计数及会话累计字节数，以原子快照写入 `ss_runtime_core_snapshot`。

### 验证与适用边界

- 目标仍为 ARMv7 / Linux 2.6.36.4 / BusyBox 1.17；本版支持范围仍为 IPv4。本地自动化回归通过不等于 Merlin 380 真机已经验收。

## 5.4.9 — 2026-12-31

本文件仅保留当前版本的合并记录。5.4.9 基于 5.4.8 代码与 UI/UX 审计，集中修复更新代理开关重置与传参、工具脚本失败回显、三条更新路径的 TLS 校验与锁互斥、Xray Reality 指纹与自定义 JSON Vision/Mux/xudp 一致性、普通 Vision 守卫失败状态文案、核心异常退出时的 QUIC 回退、cron 错峰以及 Hysteria2 / AnyTLS 切换前预检。包内二进制保持不变（Xray 26.6.1、Hysteria2 2.14.1）。

### 5.4.9 本轮修补

- **修复更新代理开关重置与即时生效。** `update_ss_ui` 区分节点级同步与全局加载，避免打开页面、切节点或应用节点时把已保存的 `ss_basic_update_proxy=0` 覆盖回勾选；点击“在线更新”、“立即更新全部规则”或“更新核心”时即时携带当前勾选状态，无需先回账号页保存并重启代理。
- **修复更新失败误报完成并 3 秒强刷。** `ss_update.sh`、`ss_v2ray_xray.sh`、`ss_rule_update.sh` 在退出前输出结构化退出码标记 `SS_TOOL_END <rc>`（兼容 `XU6J03M6`），前端识别非零退出码时显示失败状态并停止自动倒计时刷新，保留日志供排查。
- **加固三条更新路径的安全与可靠性。** 在 `ss_compat.sh` 抽离共享的 `ss_select_curl` / `ss_download_file`，全路径统一启用证书校验（`ss-curl` 或 `ca-bundle.crt`）及 `-f -L --max-time`，移除 `ss_v2ray_xray.sh` 与 `ss_rule_update.sh` 中的 `curl -k`；当本机 `127.0.0.1:23456` 处于监听但节点不可用（curl 传输/代理错误）时自动改用直连重试一次；`ss_update.sh` 在执行 `install.sh` 前获取 `ss_lifecycle_lock` 防止与定时任务/启停冲突，前端在线更新与核心更新期间暂停状态轮询并加按钮防连点。
- **完善版本检查与页面文案。** `checkSsPackageUpdate()` 区分仓库版本与最新已发布 Release 版本、核对 `.sha256` 资产提示，并在浏览器侧请求 GitHub 失败/限流时保留“在线更新”入口由路由器直接检查；修正 SNI 与 Reality `publicKey` 输入框及 `openssHint(110)` 中遗留的“没有请留空”提示。
- **修复 Xray Reality 指纹与自定义 JSON 一致性。** 手填与自定义 JSON 的 REALITY 在 `fingerprint` 为空或 `none` 时统一归一化为 `chrome`（前端切换为 REALITY 时自动选中 `chrome`）；自定义 JSON 的 VLESS Vision 若混带 `mux.enabled: true` 自动剥离 `mux` 并补齐主出站与派生 `agentout-udp` 的 `packetEncoding: "xudp"`；自定义 JSON TLS+WS 校验允许回退 `wsSettings.host`/`headers.Host` 并去除空白 SNI，前端 `vmess://` 导入与自定义 JSON 同步做 IPv6 / 空 SNI 预检。
- **修复普通 Vision 守卫失败文案、核心崩溃 QUIC 黑洞与定时任务错峰。** 普通 Vision 在 `apply_quic_guard` 失败时不再拼出“保留 UDP/443 接管”的自相矛盾状态文案，模式 1/5/6 日志不再误称由 FORWARD 拒绝；`ss_quic_probe.sh` 检测到同代活跃会话的核心进程已退出时，在锁与基线核验下自动恢复 `UDP/443 RETURN` 并发布 `core_down`，前端在 `udp_probe=fail` 时不再残留绿标“QUIC 已放行”；错开 `ssudpstat`、`ss_exit_ip`、`ss_quic_probe` 三个 5 分钟 cron 的分钟偏移；“详细状态”的 Xray 出站摘要补齐 `packetEncoding` 显示。
- **补齐 Hysteria2 / AnyTLS 跑通预检。** 节点新增/编辑弹窗与后台 `ss_precheck_candidate_config()` 补齐 Trojan / Hysteria2 / AnyTLS 空 SNI 及全协议 IPv6 预检，避免切到无效节点时先停旧核心再触发 `close_in_five` 停机。

### 验证与适用边界

- 5.4.9 的触发条件、当前行为、审查结论和本地验证见 [5.4.9 修复与验收报告](docs/review-5.4.9.md)。本地回归通过不等于 Merlin 380 真机已经验收。
- 目标仍为 ARMv7 / Linux 2.6.36.4 / BusyBox 1.17；本版支持范围仍为 IPv4。未执行 5.4.9 真机升级、故障注入或在线更新端到端实机验证。

## 5.4.8 — 2026-12-30

本文件仅保留当前版本的合并记录。5.4.8 收紧节点配置校验，同步规则名单，并把在线更新、规则更新和核心更新的默认下载改为经本机代理。本轮把包内 Hysteria2 从 2.14.0 更新到 2.14.1，以匹配上游 `latest.txt`；Xray 仍为 26.6.1。

### 5.4.8 本轮修补

- **VLESS 在 Mux 关闭时写入 `packetEncoding: "xudp"`。** QUIC 派生的 `agentout-udp` 同步带上。Mux 开启时不写。VMess 和 Trojan 不加。自定义 JSON 若已有 `packetEncoding` 则保留用户值。
- **Reality 或 TLS 需要 SNI 时拒绝空值。** 界面保存和后台生成都拒绝。UUID 仍只拒绝空值。
- **继续不支持 IPv6 节点地址。** Xray、Trojan、Hysteria2（含方括号写法）、AnyTLS 等，界面和后台都拒绝 IPv6。域名和 IPv4 不受影响。
- **TPROXY 生效且 `ctf_disable=0` 时只记日志。** 不修改 `ctf_disable`。
- **同步规则更新脚本使用的名单。** `gfwlist.conf`、`chnroute.txt`、`cdn.txt` 及 `version` 中对应的日期和 md5，来源与 `ss_rule_update.sh` 相同。
- **更新默认经本机 SOCKS `127.0.0.1:23456` 下载。** 插件在线更新、规则更新和核心更新在开关未设置或为空时走代理。只有显式 `0` 才直连。23456 不在听时记录“代理不可用，改用直连”后直连。`install.sh` 不会把该开关写成 `0`。页面“检查更新”在仓库版本文件失败时改查 `releases/latest`。
- **包内 Hysteria2 更新到 2.14.1。** 版本与离线包名称同步至 5.4.8。

### 验证与适用边界

- 5.4.8 的触发条件、当前行为、审查结论和本地验证见 [5.4.8 修复与验收报告](docs/review-5.4.8.md)。本地回归通过不等于 Merlin 380 真机已经验收。
- 目标仍为 ARMv7 / Linux 2.6.36.4 / BusyBox 1.17；本版支持范围仍为 IPv4。未执行 5.4.8 真机升级、故障注入或在线更新端到端实机验证。
- 5.4.7 的 HOLD、QUIC 守卫、DNS 快照与在线更新设计仍见 [5.4.7 报告](docs/review-5.4.7.md)。

## 5.4.7 — 2026-12-26

本文件仅保留当前版本的合并记录。先列出 5.4.7 本轮修补，再保留 5.4.6 的历史记录，避免把已有功能误算作本轮新增。本轮加固 Merlin 380 / R7000 上失败 apply、HOLD、QUIC guard、DNS 快照与 apply 日志捕获路径，并补全本项目插件整包在线更新；没有升级 Xray 或其他分发二进制。

### 5.4.7 本轮修补

- **失败 apply 与退役节点中止后释放 HOLD。** `close_in_five` 与退役节点中止在 `flush_nat` 之后释放 `SS_HOLD*` 链和 `ss_hold_*` ipset；`SS_PRESERVE_FIREWALL_ON_ERROR=1` 仍保留 HOLD，并把 `SS_HOLD` 提升为 `FORWARD` 第 1 条挂钩。
- **部分 `ss_firewall_hold_begin` 失败会丢弃半成品。** 复制中途失败时删除已复制的 `ss_hold_*` ipset 与 HOLD 状态文件，避免残留集合继续参与后续匹配。
- **FORWARD 重建保持 `SS_HOLD` 首位。** `ss_quic_keep_tproxy` 仅在 `SS_QUIC_AUTO_ACTIVE=1` 时生效；静态普通 Vision 保持 UDP/443 `RETURN`；`mangle != 1` 时 UDP 降级，不中止 TCP。
- **`ss_quic_guard_check` 先规范化链序再比较。** 重建后回写期望 dump，并清理残留的 `SS_QR_*` 挂钩。
- **`ss_dns_publish_runtime_state` 以 `ss_runtime_dns_snapshot` 为权威。** 快照提交成功即 `return 0`；旧镜像字段改为尽力写入。
- **`ss_config.sh` 改为经文件流式输出 restart 日志。** 不再把 restart 直接接到管道，避免后台子孙进程拖住 apply 完成；并补充 BusyBox 安全的回归测试。
- **补全本项目整包在线更新。** `ss_update.sh` 改为从 `guijianchou/v2ray_bin_lite` 读取版本和 Release，下载 `shadowsocks-<ver>.tar.gz`（必要时回退 `shadowsocks.tar.gz`），用 `.sha256` 校验；校验失败立即中止，不解压、不运行 `install.sh`。页面保留离线包下载入口，并在发现新版本后提供“在线更新”。下载优先使用自带 `ss-curl`，日志写入 `/tmp/upload/ss_log.txt` 并沿用现有实时日志结束标记。
- 版本与离线包名称同步至 5.4.7。本轮没有升级 Xray 或其他分发二进制。

### 验证与适用边界

- 5.4.7 修复触发条件、当前行为、审查结论和本地验证见 [5.4.7 修复与验收报告](docs/review-5.4.7.md)。全量回归为 `python3 -m unittest discover -s tests -v`：**Ran 392，OK (skipped=3)**，0 失败。跳过项为 AnyTLS 隔离网络转发 2 项，以及内核 dummy 设备不可用导致的真实 RPDB 1 项。随后按 Xray + UDP 核心范围重跑 27 个相关测试文件：**293 项，292 通过、1 跳过、0 失败**；跳过的仍是上述 RPDB dummy 限制。`qemu-arm` 实跑了包内 Xray 26.6.1 与 jq 1.5 的配置校验、监听归属和诊断用例。三组 UI 检查（保存逻辑 82 项）、33 个 Shell 脚本 `busybox ash -n` / `sh -n` 通过；包内 26 个二进制与清单哈希一致。`tools/build_package.py verify` 因上游 hysteria `latest.txt` 已指向 2.14.1、清单仍为 2.14.0 而未通过，详见报告。
- 普通 Vision 在 QUIC 守卫安装失败时不再把 UDP/443 送进会拒绝该流量的核心。按模式代理目标复测后，模式 2 仍可由 `SHADOWSOCKS_FWD` 拒绝应代理 QUIC；模式 1/5/6 在守卫被撤销后 FORWARD 为 RETURN。日志和状态文案仍写 FORWARD 拒绝 / 保留 UDP/443 接管，见报告 F547-R01，待确认后再改策略。
- 目标仍为 ARMv7 / Linux 2.6.36.4 / BusyBox 1.17；本版支持范围仍为 IPv4。未执行 5.4.7 真机升级、故障注入、重建抓包或在线更新端到端实机验证，本地回归通过不等于所有路由器、协议组合与异常均已验收。从 5.4.6 升到 5.4.7 仍需离线包或软件中心安装。
- 5.4.6 的修复依据、验证层级和实机验收要求仍见 [5.4.6 修复与验收报告](docs/review-5.4.6.md)；[5.4.5 历史审计](docs/review-5.4.5.md)保留修复前的反例。

## 5.4.6 — 2026-12-04

本文件仅保留当前版本的合并记录。先列出 5.4.6 本轮修补，再列出从此前版本继承的能力，避免把已有功能误算作本轮新增。修复依据、验证层级和实机验收要求见 [5.4.6 修复与验收报告](docs/review-5.4.6.md)；[5.4.5 历史审计](docs/review-5.4.5.md)保留修复前的反例。

### 5.4.6 本轮修补

- **F545-01：QUIC guard 与 gate 一起检查。** 核验 FORWARD 首条、唯一且范围正确的挂钩，以及保存的完整子链；缺失或顺序错误时尝试重建。启动时无法确认 guard 则停止自动模式并优先保留 UDP443 TPROXY；运行中修复失败时撤销插件自身的精确 UDP443 RETURN，最终状态按规则回读发布。普通 Vision 静态核心仍可能拒绝 UDP443，不能把继续接管等同快速 TCP 回退。
- **规则提交异常加固。** worker、生命周期和状态锁获取失败不继续常规切换；缺校验器、缺基线、规则查询失败或不相关漂移均拒绝常规提交。guard 丢失时即使基线异常，也尝试撤销自身精确 RETURN；安全撤销后基线写失败，后续仅允许在 guard 恢复且其余规则完全相同的条件下补齐基线，不能吸收外部漂移。
- guard 反复重建失败时复用已经验证完整的替代链，保留其首位挂钩后清理旧分支；未挂接半成品清理失败则停止新增，避免周期重试不断累积链和挂钩。
- **F545-02：保留黑名单非 443 UDP。** 普通 Vision、自动关闭或自动退出后，仅 QUIC 或无效 Game 端口不再清空整个 mangle/UDP 同步；仅排除 UDP443，保留仍符合模式、ACL 和名单的非 443 UDP。
- **F545-03：统一自定义 JSON 有效出站。** 资格检测、普通 Vision 检测、运行和测速共用非空 `outbounds` 优先、否则旧 `outbound` 对象的归一化契约，修复空数组与旧字段并存时的分歧。实际默认出站始终是索引 0，不跳过 freedom/fragment。
- **F545-04：DNS 取消不再显示成功。** 现场复测区分已发布成功、已发布失败、运行代次变化取消、限频跳过及锁/发布错误；启动后台检查仍保持取消不阻止主流程的约定。诊断展示查询目标及 timeout、no_ipv4、query_failed 等原因，保留两次各 5 秒、现场复测中间 1 秒的策略。
- **出口状态使用单一快照。** `ss_runtime_exit_snapshot` 同时承载 IP、代次、原因、工具、时间及失败次数，新读者以它为准；旧 report/meta 仅保留兼容输出。快照发布失败时使旧权威值失效并清理旧外国 IP；兼容回退不拼接独立 meta，保留同代有限次数缓存与硬失败清理约定。
- **观察 UDP socket drops 与样本年龄。** 按 PID/starttime/inode 绑定累计值、增量和间隔，重启、socket 更换、计数倒退或时间异常时不伪造零增量。QUIC 新增 `sample_up` 表示本轮发布时间，`ok_up` 继续只表示最近成功样本；没有新增独立 TTL 定时看门狗。
- **重建加入临时 HOLD。** 停旧核心前复制当前 LAN 代理规则与名单集合，重建期间保护旧策略已选择的流量，新规则建立后解除。此机制不是整个防火墙的原子替换，不宣称覆盖全部 CTF、外部规则或多故障组合；新实现仍需真机逐阶段抓包验收。
- **停止与安装/卸载不再隐藏清理失败。** 正常停止尝试释放 HOLD，失败返回非零并保留恢复文件；失败的 apply 保留过渡保护。升级检测启用状态或残留 HOLD，先用新包的停止脚本清理；停止失败则阻止覆盖/卸载。guard 替代链核对兼容旧 libiptc 的链间字典序及自动补充匹配模块，保持链内规则顺序验证。
- **F546-R01 至 F546-R09 专项补全。** 解除 `udp.sh` 持有 `fd9` 触发 DNS 复测等待 `fd8` 与 `apply_ss` 形成的 P1 锁循环；为 HOLD 引入 `active`/`releasing` 阶段校验以支持部分清理后的普通重试并同步运行身份；补齐 `flush_nat` 对 NAT/mangle/filter 残留与删除失败的回读传播；DNS 状态改用单键权威快照 `ss_runtime_dns_snapshot` 消除部分发布拼接；QUIC 门控变更持久化 owner 绑定事务以支持基线+回滚双失败后的受控恢复；校验 `ss_publish_quic_owner` 返回码避免永久停在 `pending`；`setup_udp_route` 检查 `ip rule`/`ip route` 退出码（兼容未建表时的 `FIB table does not exist`）并做最终回读核验；前置预检与 Web 表单提前拒绝简式 `settings.address` JSON 并统一 `freedom+fragment` 主出站过滤；`ss-curl` rc27 显式归类为 `resource_pressure`。
- 新增和扩充上述路径的回归（含 [test_546_audit_fixes.py](tests/test_546_audit_fixes.py)），统一安装、卸载、启停对运行快照/原因/socket 样本/事务与阶段文件的清理，版本与离线包名称同步至 5.4.6。本轮没有升级 Xray 或其他分发二进制。

以下各节为此前版本已具备、5.4.6 继续保留的能力；涉及本轮异常路径的最终行为以上述修补及新报告为准。

### Xray、Reality 与 QUIC

- 增加默认关闭的“QUIC 优先探测”：面向 VLESS + TCP + TLS/Reality + Vision，在“仅 QUIC / QUIC+Game”档位使用单 Xray 双出站。TCP 保留原 flow，UDP 和探针使用客户端派生 `xtls-rprx-vision-udp443`；服务端继续使用普通 Vision。
- 通过两个回环 UDP 桥实测 Cloudflare/Google HTTP/3，结合 TCP 对照、失败确认、成功样本时效与恢复阈值控制 UDP443。正常策略切换保留非 443 Game 和黑名单 UDP 接管。
- 自定义 JSON 接入同一自动探测流程：要求实际默认出站为符合条件的单服务器、单用户 VLESS，拒绝保留 tag 冲突，不跳过首个 freedom/fragment 出站；派生 UDP 出站移除 Mux。
- 主运行与测速共用出站提取和生成器，采用 `outbounds`/旧 `outbound` 契约；统一端口、Reality 参数、flow 与传输组合校验，拒绝不适用的 WS+Reality、TCP(HTTP)+Reality 及退役模板。
- 手动 Xray、Trojan、SS2022 与自定义配置在停止旧服务前执行候选预检；配置与核心身份参与缓存失效判断。修复关闭嗅探时的错误返回码、生成日志污染 JSON、隐藏 Mux 参数误校验等问题。
- 保留可选 HTTP/TLS 嗅探、按机身内存设置的 GOMEMLIMIT、GOGC=50 及低内存 policy；回环 SOCKS、探针端口和相关入站按用途限制监听范围。

### UDP、ACL 与生命周期

- 提供关闭、仅 QUIC、QUIC+Game、全量 UDP 四档，结合模式、客户端/目标端口 ACL、黑白名单和协议能力生成透明代理规则。
- 跨模式 UDP443 filter guard 在早期转发路径拒绝未接管且应代理的 QUIC；本轮补充其完整性、顺序和失效处理，不能仅凭链名存在就判定保护有效。
- QUIC gate 切换时核验规则基线；基线保存失败后回滚 gate，恢复写入后可继续探测；缺失基线及同策略下的规则漂移也会被检查。
- 探针端口耗尽时恢复普通 Vision 的静态 UDP443 策略；首轮和确认轮统一区分路径、站点、证书及工具错误，避免在样本有效期内误判降级。
- 加强监听进程 PID/starttime/socket inode 归属、fwmark 冲突、table310 路由、TPROXY 端口及 mark 一致性检查。
- UDP 状态绑定运行 token，以采样增量区分“有流量”和“链路就绪”；计数读取失败显示未知并保留基线，停止或重建后不沿用旧计数。
- 修复 ACL 扩大其他主机 UDP 范围、默认端口范围遗漏和规则清理排序；TCP 关键规则失败中止启动，UDP 路由或规则失败按实际能力降级。
- 精确隔离主核心与测速进程，避免启停误杀并发测速；预检或监听就绪失败不再继续下发代理规则。

### DNS、出口检测与固件兼容

- 统一使用适配 BusyBox 1.17 的命令与可执行文件查找，修复 ss-curl、flock、usleep、环境诊断和 DNS 复测被跳过的路径。
- 分发私有 ss-curl 8.10.1，带内置 CA 与 HTTP/3 能力，不替换固件 curl；HTTPS 探测保持证书校验，并提供回退 CA 包。
- 出口 IPv4 采用 HTTPS 双目标核对、SOCKS 归属检查、DNS 回退和冷握手重试；同代短暂失败可保留已确认 IP，达到阈值或硬失败时清理，跨代不继承缓存。
- 出口 meta 写入失败时清除依赖失败计数的缓存 IP，避免失败缓冲无限延续；显示探测工具、来源、失败原因和采样时间。
- DNS 最终状态发布纳入生命周期锁并校验 revision/generation，阻止旧 worker 覆盖停止状态；诊断与 UDP 状态采样支持受控复测。
- DNS 运行检查改为先查 github.com，失败后查 www.wikipedia.org；现场复测采用两次各 5 秒预算、间隔 1 秒，首次成功即结束，减少单目标和短预算造成的误报。
- 统一节点域名解析器、回退查询、全部有效 IPv4 白名单及重启任务的更新逻辑，保留节点原域名与独立 Reality serverName。
- 保留默认 LAN UDP/53 劫持与可选 fastlookup，展示实际挂载及 dnsmasq 配置检查结果；移除旧“全部 DNS 劫持”及 DoH/DoT 拦截实现。

### 节点、界面与操作反馈

- 统一账号、节点、全局、黑白名单、访问控制、更新与日志页的控件宽度、间距、暗色滚动条及提示样式，修正下拉项截断和标签异常折行。
- 状态栏分别展示连接耗时、出口 IPv4、UDP/QUIC 生效结果、UDP/Game 包数和 DNS 状态，区分未确认、读取失败、本地就绪与远端探测成功。
- 详细状态实时读取 QUIC 开关，展示 DNS 现场复测、有效 Xray 出站摘要、核心资源、conntrack 与错误日志级别；区分已保存节点与实际运行节点。
- 操作日志标题随启停、保存、节点切换、规则/核心更新变化，改进实时日志读取、归档和阶段计时。
- 新增默认关闭的 SSH 目的 TCP 端口跳过，覆盖本插件的 LAN 与路由器本机规则；已有连接需重连才能使用新映射。
- Hysteria2 高级参数按节点保存、迁移和测速；完善同节点编辑与草稿同步，避免跨节点配置混用。保留 AnyTLS 证书验证补丁及对应核心选项。
- 保留手动节点管理、分组、测速、备份恢复与规则/核心更新，修复输入保存及协议切换的隐藏字段干扰。

### 组件、精简与打包

- 当前主要组件为 Xray 26.6.1、Hysteria2 2.14.0、shadowsocks-libev 3.3.6、Trojan-Go 0.10.10、AnyTLS 0.0.13-merlin.1、ss-curl 8.10.1；26 个二进制由分发清单和来源校验统一管理。
- Hysteria2 透明 UDP 因 Merlin 380 旧内核限制维持禁用，保留 TCP 透明代理；Naive/AnyTLS 不宣称已有本插件透明 UDP 支持。
- 退役订阅、链接导入、本地聚合、HAProxy 负载均衡及旧 UDP 加速组件，清理对应入口、遗留配置和定时任务；保留必要的旧节点识别与迁移提示。
- 整包升级统一使用本项目离线包，阻止上游整包覆盖本地修改；规则与核心仍可独立更新。
- 本地构建核验 ARM ELF、来源哈希、脚本 LF/无 BOM、归档权限和逐文件内容，生成安装包、SHA-256 与二进制来源附件；路由器重打包同步维护资源与分发清单。
- README 保持当前使用指南，版本、链路说明和验收边界同步到 5.4.6；本 changelog 仅保留合并后的当前版本记录。

### 验证与适用边界

- 5.4.6 最终回归覆盖 375 项（含新增 9 项 `F546-R01`–`F546-R09` 回归）：**373 通过、2 跳过、0 失败**；跳过的是 AnyTLS 隔离网络转发测试。三组 UI 检查（保存逻辑 81 项）、33 个 Shell 脚本语法及 LF/无 BOM、26 个二进制来源校验通过。
- 已生成并逐文件校验 `shadowsocks-5.4.6.tar.gz`（25,990,535 字节、107 个条目，SHA-256 `48399c93c2ee815aa227bb5a0be326b42c702833350c3ca5b022534cab1f2f28`），附 SHA-256 与二进制来源清单。详细分组、哈希和适用边界见修复报告。
- 包内 Xray 26.6.1 与本地 Source 二进制 SHA-256 一致：`7e99a41281af1e856047f83228996fa2b8f135cf6af96a08a73757ca3765ca15`。沿用 Source 对 TLS `allowInsecure` 的兼容，不把它与 Reality 身份校验或 HTTPS 探测的 CA 校验混为一谈。
- R7000 的 5.4.5 历史日志支持普通 VLESS + Reality + Vision 正常链路可用；未执行 5.4.6 真机升级、故障注入或重建抓包，不能以历史日志替代新异常路径的验收。
- 目标仍为 ARMv7 / Linux 2.6.36.4 / BusyBox 1.17；本版支持范围仍为 IPv4。Hysteria2 透明 UDP 禁用、VLESS/Reality 外层 TCP、应用自行选择 TCP 回退等边界未改变。
- 强制 UDP 故障后的回退与恢复、guard/iptables 读写故障、HOLD 重建与停止、Game 连续性及长期 CPU/内存负载仍需实机验收。没有据 drops 单项数据调整 GC、sysctl 或内核缓冲。

具体触发条件、修复范围和证据边界以 [5.4.6 报告](docs/review-5.4.6.md) 为准；本地回归通过不等于所有路由器、协议组合与异常均已验收。
