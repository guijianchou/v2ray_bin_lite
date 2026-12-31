# 5.4.9 修复与验收：更新链路与 UI/UX、Xray/UDP/QUIC 及切换前置预检

审查日期：**2026-12-31**。修复前参照：已发布的 5.4.8（`f071f07`）。本文覆盖进入 5.4.9 的改动；结论以当前源码和本机回归为准。

本文未操作路由器，未做真机升级、故障注入或 WAN 抓包。5.4.8 的节点基础校验与规则同步边界见 [5.4.8 报告](review-5.4.8.md)，5.4.7 的 HOLD、QUIC 守卫、DNS 快照与在线更新边界仍以 [5.4.7 报告](review-5.4.7.md) 为准。本地回归通过不等于 Merlin 380 真机已经验收。

## 1. 本轮结论

5.4.9 不更换包内二进制（Xray 仍为 26.6.1，Hysteria2 仍为 2.14.1）。本轮针对 5.4.8 审计中发现的更新 UI/UX 与脚本可靠性缺陷、Xray + UDP/QUIC/TPROXY 细节问题以及 AnyTLS / Hysteria2 节点切换前预检缺口进行了集中修复。Reality 指纹归一化已按所有者决定撤回，跟随上游原样写入；F-FP-01 不在本轮修改。代理监听但传输失败时的直连重试，以及核心退出时恢复 `UDP/443 RETURN`，均为所有者批准保留。

| 编号或主题 | 触发条件 | 5.4.9 当前行为 | 证据边界 |
|---|---|---|---|
| 更新代理开关重置 | 已保存 `ss_basic_update_proxy=0`，随后切节点或应用节点 | `update_ss_ui(obj, nodeOnly)` 区分节点切换与全局加载，不再把复选框改回勾选 | UI 回归（`test_ui_save.cjs`） |
| 更新代理即时传参 | 在更新页勾选/取消更新代理后直接点击插件/规则/核心更新 | 三处入口即时提交当前复选框值，无需先回账号页保存重启 | UI 回归（`test_ui_save.cjs`） |
| 工具脚本失败回显 | `ss_update.sh` / `ss_v2ray_xray.sh` / `ss_rule_update.sh` 非零退出 | 退出前输出 `SS_TOOL_END <rc>`（兼容 `XU6J03M6`），前端识别非零码后显示失败并停止 3 秒自动刷新 | UI 回归 + 脚本回归（`test_549_review_fixes.py`） |
| 下载封装与 TLS 校验 | 在线更新、核心更新、规则更新下载 | 统一复用 `ss_compat.sh` 的 `ss_select_curl` / `ss_download_file`，全路径强制 `-f -L --max-time` 与证书校验（`ss-curl` 或 `ca-bundle.crt`），移除核心/规则更新中的 `curl -k` | 假 curl 回归 + 静态扫描（`test_549_review_fixes.py`、`test_core_update.py`、`test_plugin_update.py`） |
| 失效代理自动直连 | `127.0.0.1:23456` 处于监听但节点不可用（curl 传输/代理错误） | 三条更新路径自动提示并改用直连重试一次；HTTP 4xx/5xx（rc=22）不误回退。所有者已批准保留 | 假 curl 回归（`test_549_review_fixes.py`） |
| 在线更新并发互斥 | 执行 `ss_update.sh` 进入 `install.sh` 阶段 | 先获取可重入的 `ss_lifecycle_lock` 并在退出钩子释放；前端在线更新/核心更新期间暂停状态轮询并禁用更新按钮防连点 | 脚本回归 + UI 回归 |
| 检查更新交互与文案 | 仓库版本高于最新 Release、缺 `.sha256` 资产，或浏览器请求 GitHub 失败/限流 | 同时展示仓库版本与已发布 Release 版本及 `.sha256` 校验提示；浏览器检查失败时仍保留“在线更新”入口；修正 SNI / `publicKey` / `openssHint` 的“没有请留空”误导文案 | UI 回归（`test_ui_save.cjs`） |
| Reality 指纹与自定义 JSON | 手填/自定义 JSON 的 REALITY 指纹为空、“关闭”、`none` 或空白；自定义 JSON 的 VLESS Vision 混带 `mux.enabled: true`；自定义 JSON TLS+WS 仅填 `wsSettings.host`/`headers.Host` | 指纹按上游原样写入，与 5.4.8 相同，不再归一为 `chrome`；`tlsSettings` 仍对空值/`none` 省略 `fingerprint`。F-FP-01 不改。剥离 Vision 冲突 `mux` 并补齐主出站与派生 `agentout-udp` 的 `packetEncoding: "xudp"`；TLS+WS 允许回退 `wsSettings.host`/`headers.Host` 并去除空白 SNI；`vmess://` 导入与自定义 JSON 前端同步拦截 IPv6/空 SNI | ARM `jq` + UI 回归 |
| 普通 Vision 守卫失败文案 | 普通 Vision（`auto=0`）启动时 `apply_quic_guard` 失败 | 按是否走 `SS_QUIC_GUARD_FALLBACK_TPROXY` 与 `FORWARD_GUARD_ACTIVE` 分支输出准确日志与状态文案，不再自相矛盾 | 脚本回归（`test_549_review_fixes.py`、`test_546_udp_guard.py`） |
| 核心崩溃时 QUIC 兜底与状态 | 自动 QUIC 放行期间 Xray 核心异常退出 | `ss_quic_probe.sh` 在锁与基线核验下恢复 `UDP/443 RETURN` 并发布 `core_down`；前端在 `udp_probe=fail` 时不再残留绿标“QUIC 已放行”。所有者已批准保留 | 脚本回归 + UI 回归 |
| 5 分钟 cron 错峰与状态展示 | 启用插件后写入周期任务；查看 Xray 详细状态 | `ssudpstat`（`*/5`）、`ss_exit_ip`（`1-56/5`）、`ss_quic_probe`（`2-57/5`）错开分钟偏移；`ss_proc_status.sh` 输出 VLESS `packetEncoding` | 脚本回归 |
| AnyTLS / Hysteria2 切换预检 | 节点弹窗新增/编辑或 `apply_ss` 切换至空 SNI / IPv6 节点 | 弹窗和 `ss_precheck_candidate_config()` 在停旧核心前即拦截（Hysteria2 按已选保存节点快照/dbus 读取真实 `server`/`trojan_sni`），保留当前在线代理不中断 | 脚本回归（`test_549_review_fixes.py`、`test_hy2_nodes.py`）+ UI 回归 |

## 2. 更新链路与 UI/UX

- **配置持久化与即时生效：** `update_ss_ui(obj, nodeOnly)` 在节点选择、弹窗合并和应用节点时传入 `nodeOnly=true`，不再因为节点对象不含 `ss_basic_update_proxy` 而把显式关闭的 `0` 刷回勾选。插件更新、规则更新和核心更新提交请求时一并携带当前页面勾选值 `ss_basic_update_proxy`。
- **结构化退出码：** `ss_compat.sh` 新增 `ss_tool_emit_exit`，在 `ss_update.sh`、`ss_v2ray_xray.sh`、`ss_rule_update.sh` 输出 `XU6J03M6` 之前打印 `SS_TOOL_END <rc>`。前端 `startApplyLog()` 剥离该行并把退出码传给 `done(rc)`；非零退出时停留在日志弹窗显示错误状态，不再 3 秒自动刷新页面。无 `SS_TOOL_END` 的旧工具脚本仍沿用原有完成提示，向后兼容。
- **共享下载与安全加固：** 三条更新路径统一经 `ss_select_curl` + `ss_download_file` 执行，默认优先包内 `ss-curl`，回退系统 `curl` 时携带随包 `ca-bundle.crt` 并同样启用 `-f -L --max-time`。移除 `ss_v2ray_xray.sh` 和 `ss_rule_update.sh` 中的 `-k`。若本机代理监听但传输层握手/连接失败（curl 退出码 `5/6/7/28/35/52/56/97`），自动回退直连重试一次。所有者已批准保留该直连重试。

## 3. Xray / UDP / QUIC 细节修正

- **REALITY 指纹按所有者决定撤回归一化：** 手填路径恢复 5.4.8 行为，`realitySettings.fingerprint` 原样写入 `$ss_basic_fingerprint`；自定义 JSON 不再把空/`none` 改成 `chrome`。前端切换 REALITY 或保存时也不再自动选中 `chrome`。下拉选项保持不变。`tlsSettings` 继续在指纹为空或 `none` 时省略该字段。F-FP-01（`fingerprint=none` 原样写入后包内 Xray 可能拒绝加载）不在本轮修改。
- **Vision+Mux+xudp 一致性：** 自定义 JSON 下对 VLESS Vision 出站剥离冲突 `mux` 后注入 `packetEncoding: "xudp"`（派生 `agentout-udp` 同步补齐）。自定义 JSON 校验使用兼容包内 ARM `jq 1.5`（无正则库）的 `explode`/`implode` 去空白逻辑，并支持 TLS+WS 的 `wsSettings.host`/`headers.Host` 回退。
- **核心异常退出回退：** `ss_quic_probe.sh` 将原 `identity_ok` 拆分为会话身份检查与核心存活检查。当检测到活跃会话的核心进程已退出时，在锁与规则基线/守卫校验通过后补回 `UDP/443 RETURN` 并发布 `ss_runtime_quic_policy=prefer_tcp`、`ss_runtime_quic_state=core_down`，防止残留 TPROXY 规则造成 QUIC 流量持续黑洞。所有者已批准保留该回退。
- **可观测性：** `ss_proc_status.sh` 的 Xray 出站摘要补齐 VLESS `packetEncoding` 字段；三个 5 分钟周期 cron 按 0/1/2 分钟偏移错峰执行，减轻低配 ARMv7 路由器整点瞬时抖动。

## 4. 本地验证

版本号升至 **5.4.9** 后，在配备 `busybox`（1.36.1）与 `qemu-arm`（8.2.2，运行包内 ARM `xray` 26.6.1、`jq` 1.5、`hysteria` v2.14.1）的 Linux 离线环境中执行全量回归：

- **Python 全量测试：** `python3 -m unittest discover -s tests -v` 合计 **Ran 445，OK（skipped=3，expected failures=2，failures=0，errors=0）**。跳过项为 `test_anytls_forwarding` 隔离网络命名空间 2 项，以及内核缺少 `unshare`/`iproute2` 的 RPDB 1 项。expected failure 仍为既有基线 `F-DNS-01`、`F-IDLE-01`。`tests/test_549_review_fixes.py` 现为 10 项，其中 Reality 指纹用例改为断言空值/`none`/空白原样写入，TLS 空值/`none` 仍省略 `fingerprint`。
- **UI 自动化回归：** `node tests/test_ui.cjs`、`node tests/test_ui_save.cjs`（**86** 项全部通过，含 5.4.9 的 3 组 UI 回归；指纹用例改为断言切换 REALITY 与保存时保持原值）、`node tests/test_ui_socks5.cjs` 全部通过。
- **脚本与编码检查：** `tests/run_all.sh` 的静态 shell 检查 3 项通过；`busybox ash -n` 与 BusyBox 1.17 禁用命令检查通过。
- **二进制核验：** 已准备本地 `Source/v2ray_bin-main` 后运行 `python3 tools/build_package.py verify`，**Verified 26 binaries**。本轮未修改 `shadowsocks/bin/`。未在实体路由器上验证。

## 5. 仍待实机

- 取消勾选“更新时通过本机代理下载”后切换节点再触发插件/规则/核心更新，核对实际直连路径与日志。
- 模拟代理监听但远端节点断开时，核对三条更新路径是否自动回退直连重试，以及失败时日志弹窗是否保持错误状态且不自动刷新。
- 启用 VLESS + Reality + Vision（含手填与自定义 JSON）后核对 `fingerprint` 仍按节点原值写入、`packetEncoding: "xudp"`、QUIC 自动探测、核心异常退出后的 `UDP/443 RETURN` 恢复及前端状态指示灯。
- 从 5.4.8 在线更新或离线包升级至 5.4.9，核对版本号、节点配置保留及 `ss_lifecycle_lock` 正常释放。
