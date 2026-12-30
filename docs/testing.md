# 离线测试说明

本文说明如何在普通 Linux / CI 环境运行本仓库测试，不连接路由器、不改主机防火墙。当前插件版本 **5.4.7**。本轮新增用例把最深覆盖放在 **Xray VLESS + Reality（xtls-rprx-vision）** 与 **UDP/QUIC 透明代理**；规则名单内容、gfwlist 转换和名单更新不在本轮范围。

测试代码、夹具和入口脚本都保存在仓库内，路径见下文。它们不修改插件运行行为。

## 1. 环境准备

需要：

- Linux（或 WSL）
- Python 3.11+
- Node.js（UI 回归）
- `busybox`（`ash -n` 与 `dnsmasq.postconf`）
- 可选：`qemu-user-static`（用包内 ARM Xray / jq 做 `xray run -test`）
- 可选：`shellcheck`

Debian / Ubuntu 示例：

```sh
sudo apt-get update
sudo apt-get install -y python3 busybox shellcheck nodejs
sudo apt-get install -y qemu-user-static || sudo apt-get install -y qemu-user
```

若系统只有 `qemu-arm-static`，`tests/run_all.sh` 会把它临时映射为 `qemu-arm`，以便沿用既有 ARM 用例的探测方式。

本套件**不需要**路由器、真实 iptables 写权限、koolshare dbus，也不需要访问 GitHub 规则源。

## 2. 如何运行

在仓库根目录：

```sh
# 全量：静态检查 + 全部 Python 回归 + UI
tests/run_all.sh

# 只跑本轮 Xray / UDP 重点模块（含静态检查）
tests/run_all.sh --quick
```

等价的手工命令：

```sh
export PYTHONDONTWRITEBYTECODE=1
export PYTHONPATH=tests
python3 -m unittest discover -s tests -v
node tests/test_ui.cjs
node tests/test_ui_save.cjs
node tests/test_ui_socks5.cjs
```

请**串行**运行。大量用例会反复拉起 shell 生成规则，并行容易因子进程超时误报。

CI 工作流：`.github/workflows/offline-tests.yml`。推送或拉取请求时安装 busybox / shellcheck / qemu-user-static 后执行 `tests/run_all.sh`。

预期结果：除标记为 expected failure 的发现项外，套件应通过。`unittest` 对 expected failure 计为通过；若某条 xfail 突然变成通过，会报 unexpected success，需要同步更新发现列表。

## 3. 测试分组与覆盖

### 3.1 本轮新增（Xray / UDP 优先）

| 文件 | 覆盖 |
|---|---|
| `tests/test_xray_vless_reality_udp.py` | 手动 VLESS+Reality+Vision 出站；QUIC 自动探测时的 `agentout-udp`（`xtls-rprx-vision-udp443`）；`in-redir` / `in-tproxy` / 探针入站；UDP 档关闭时不生成 TPROXY 入站；`v2ray_dns` 的 `in-dns`；包内 Xray `run -test` |
| `tests/test_udp_chn_apply_teardown.py` | 用 2026-12-29 现场 dump 核对大陆白名单 NAT/mangle/filter 形态；QUIC 放行后与 dump 的 TPROXY 链一致；重复 apply 不静默叠加挂钩；flush + 再 apply + `disable_ss` 后插件链拆除；table 310 / fwmark 0x7 装卸幂等；Hysteria2 强制关闭透明 UDP |
| `tests/test_quic_policy_and_stalls.py` | 自动探测启动时先 `prefer_tcp`（UDP/443 RETURN + 守卫拒绝）；去掉门控后 QUIC 走 TPROXY；回退时重插门控且保留 Game/黑名单 UDP；FORWARD 对 ESTABLISHED TCP 先 RETURN；普通 Vision 不把 UDP/443 送进 TPROXY；UDP/53 不进 TPROXY；三条 xfail 发现 |
| `tests/test_dns_xray_path.py` | 大陆白名单下 `dnsmasq.postconf` 写出单一 `server=127.0.0.1#7913`；dns2socks 启动命令只有一个 SOCKS 上游；少量国内优先对照 |
| `tests/test_static_shell_busybox.py` | 全部插件 `*.sh` 的 `sh -n` 与 `busybox ash -n`；禁止 `command -v` |
| `tests/xray_udp_support.py` | 上述模块共用的生成、apply、dump 解析辅助函数 |
| `tests/fixtures/status_xray_chn_quic_20261229.txt` | 现场 Xray + 大陆白名单 + QUIC + dns2socks 状态 |
| `tests/fixtures/status_hy2_chn_20261229.txt` | 现场 Hysteria2 + 大陆白名单、UDP 关闭状态 |
| `tests/run_all.sh` | 单一入口 |

现场 dump 只用来核对**当前大陆白名单路径的链形态和运行时字段**，不把名单内容当作测试对象。

### 3.2 仓库原有回归（保持不动）

`tests/` 里原有模块继续由全量入口执行，主要包括：

- 规则装卸与失败回滚：`test_routing.py`、`test_rule_cleanup.py`、`test_nat_failures.py`、`test_guard_packets.py`
- QUIC 自动探测、守卫、提交事务：`test_544_quic_auto.py`、`test_546_quic_commit.py`、`test_546_udp_guard.py`、`test_udp_path_integrity.py`、`test_udp_probe_drift.py`
- Xray 有效出站与退役聚合：`test_546_xray.py`、`test_xray_retired.py`、`test_protocol_support.py`
- DNS 事务、预热、状态：`test_dns_*.py`
- 核心/插件更新、生命周期、HY2 节点：`test_core_update.py`、`test_plugin_update.py`、`test_lifecycle_and_snapshot.py`、`test_hy2_nodes.py`
- 其它加固与 UI：`test_542_hardening.py` 等、`test_ui*.cjs`

原有套件已经覆盖大量启停、HOLD、QUIC 状态机和 Xray JSON 契约。本轮补的是：现场 dump 对照、VLESS+Reality 配置与包内核心校验、大陆白名单 UDP 装卸幂等、以及和偶发卡顿相关的 DNS/CTF/connIdle 不变量。

### 3.3 明确不在本轮范围

按所有者要求，本轮不写、不扩展以下内容：

- gfwlist / 白名单 / 黑名单 / `cdn.txt` / `chnroute` 的名单内容与转换保真
- 规则更新脚本与上游名单版本对比
- binance.org、bilivideo.cn 等名单线索

大陆白名单测试仍会使用 ipset **集合名**（`chnroute`、`white_list` 等）作为分流条件，这是链路基建，不是名单内容测试。

## 4. 模拟方式

用例不调用真实防火墙。做法与原有回归相同：

1. 从 `shadowsocks/ss/ssconfig.sh` 抽出生产函数。
2. 用 bash 函数替换 `iptables` / `ipset` / `ip` / `dbus` / `nvram`。
3. 有状态防火墙记在临时目录，由 `tests/router_firewall_model.py` 维护链和集合。
4. `tests/test_guard_packets.py` 的 `Rules` 解释器按生成日志回放匹配结果（TPROXY / REDIRECT / REJECT / RETURN）。
5. DNS 的 `dnsmasq.postconf` 在临时目录运行：替换 `/etc/dnsmasq.conf`、规则路径，并把 `dbus` / `nvram` / `helper.sh` 放到 `PATH` 前面。必须用 `busybox ash`，因为脚本使用了 ash 支持的 `==`。
6. Xray 配置由生产 `ss_xray_write_manual` 生成；若存在 qemu 与包内 ARM 二进制，再执行 `xray run -test`。

这些模拟能证明脚本写出的规则和配置，不能代替 R7000 上的 CTF、conntrack、真实 DNS 超时或 WAN 抓包。

## 5. 如何新增用例

1. 新模块命名为 `tests/test_<主题>.py`，可复用 `tests/xray_udp_support.py` 或 `tests/test_routing.py` 的 `run_shell`。
2. 只通过 mock 调用生产函数，不要写主机 iptables。
3. 需要现场对照时，把 dump 放到 `tests/fixtures/`，不要只留在上传目录。
4. 若用例用来钉住已知缺陷，使用 `@unittest.expectedFailure`，并在文档字符串里写发现编号（如 `F-DNS-01`）。
5. 把新模块补进本文第 3 节；若属于 Xray/UDP 快速集，同时改 `tests/run_all.sh --quick`。
6. 运行 `tests/run_all.sh --quick` 或全量入口，确认没有意外失败。

不要为了让测试通过而改插件行为。本轮任务只增加测试与文档。

## 6. xfail 与发现编号

| 编号 | 用例 | 含义 |
|---|---|---|
| F-DNS-01 | `test_finding_f_dns_01_chn_mode_dnsmasq_has_no_foreign_fallback` | 大陆白名单下 dnsmasq 只有 `127.0.0.1#7913`，dns2socks 卡住时没有备用上游 |
| F-CTF-01 | `test_finding_f_ctf_01_apply_does_not_disable_or_warn_broadcom_ctf` | `ssconfig.sh` 在安装 TPROXY 时不读取、不关闭、不警告 Broadcom CTF |
| F-IDLE-01 | `test_finding_f_idle_01_xray_connidle_exceeds_router_udp_conntrack_timeout` | 现场 UDP conntrack 超时 30s，Xray `connIdle` 为 180s，插件未对齐 |

这三条当前按设计会失败，因此标成 expected failure。它们记录的是风险，不是测试基础设施损坏。

## 7. 本轮发现（按优先级）

以下结论来自源码、现场 dump 和本轮离线用例。没有在路由器上复现 10 秒卡顿。

### P1 — F-DNS-01 大陆白名单 DNS 单上游，无回退

- 位置：`shadowsocks/ss/rules/dnsmasq.postconf` 的 `use_for_plan`（约 145–149 行）；`shadowsocks/ss/ssconfig.sh` 的 `start_dns` dns2socks 分支（约 875 行）。
- 现场：两份 dump 的 `/etc/dnsmasq.conf` 上游都是 `server=127.0.0.1#7913`。
- 复现：`tests/test_dns_xray_path.py::test_chn_mode_foreign_first_writes_single_dns2socks_upstream`；xfail `F-DNS-01`。
- 影响：大陆白名单是国外优先。不在 CDN 加速名单里的域名都走 dns2socks。代理或 dns2socks 卡住时，页面会一直等到超时；刷新后若解析恢复就能打开。这与“偶发卡顿 10 秒以上、刷新后恢复”相符。现场 QUIC 探测已通过，因此 DNS 单点比 QUIC 本身更可疑。
- 方向（不在本轮修改）：为 dnsmasq 增加受控备用上游，或在 dns2socks 失败时降级到国内 DNS，并避免把国内域名绑死在代理 DNS 上。

### P1 — F-CTF-01 TPROXY 路径不处理 Broadcom CTF

- 位置：`shadowsocks/ss/ssconfig.sh` 全文不读取 `ctf_disable`；状态页只在 `ss_proc_status.sh` 展示。
- 现场：`ctf_disable=[0]`，CTF/FA 模块已加载。
- 复现：xfail `F-CTF-01`。
- 影响：CTF 可能让已加速流绕过 iptables。NAT REDIRECT 或 mangle TPROXY 一旦被绕过，FORWARD 兜底会把漏网 TCP 判成应代理却未接管，从而 `tcp-reset`。现场 `SHADOWSOCKS_FWD_CHN` 上 133 次 TCP reset 与此相容，也可能来自重启窗口里的新连接。离线测试无法证明 CTF 一定绕过了规则。
- 方向：apply 时在 TPROXY/REDIRECT 生效期间关闭或明确提示 CTF，并在状态页把 `ctf_disable=0` 标成风险。

### P2 — F-IDLE-01 Xray connIdle 与现场 UDP conntrack 不一致

- 位置：`shadowsocks/scripts/ss_xray_config.sh` 中 `connIdle:180`（手动与自定义生成器）。
- 现场：`UDP timeout=30s, stream=180s`。
- 复现：xfail `F-IDLE-01`。
- 影响：UDP/QUIC 会话在路由器 conntrack 里 30 秒无包就可能消失，Xray 侧仍按 180 秒保留。后续包会被当成新流，表现为间歇失败或重试。Xray dokodemo 在用户态按 `(src,dst)` 分流，不一定立刻黑洞，但和 30 秒超时叠在一起值得在真机上对一下。
- 方向：评估把 UDP 策略的 idle 收到接近 conntrack，或在文档中写明路由器 UDP 超时。

### P2 — F-FWD-01 大陆白名单 FORWARD 对未接管 TCP 直接 reset

- 位置：`apply_forward_guard`（`ssconfig.sh` 约 2655–2690 行）。
- 现场：Xray dump 中 `SHADOWSOCKS_FWD_CHN` 对 TCP `reject-with tcp-reset` 计 133 包；ESTABLISHED 已先 RETURN。
- 复现：`test_established_tcp_is_returned_before_forward_reject`、`test_generated_chn_nat_mangle_filter_match_xray_dump_shape`。
- 影响：这是兜底设计，不是链缺失。它会把“NAT 没接到的新 TCP”立刻重置，用户侧像偶发失败。重启、CTF 绕过、或规则切换窗口都会增加这类计数。
- 方向：先在真机区分重启窗口与稳态计数；若稳态仍增长，再查 CTF 与 NAT 挂钩顺序。

### P3 — QUIC 自动探测启动窗口会主动拒绝 UDP/443

- 位置：`apply_nat_rules` 在 `SS_QUIC_AUTO_ACTIVE=1` 时插入 UDP/443 RETURN；`ss_quic_probe.sh` 通过后才删门控。
- 现场 dump 采样时策略已是 `quic_allowed` / `passed`，mangle 主链没有 UDP/443 RETURN，与放行后形态一致。
- 复现：`test_auto_quic_starts_prefer_tcp_then_allows_quic_after_gate_removal`。
- 影响：启动或回退后的一小段时间 QUIC 被拒绝，浏览器应回退 TCP。若回退慢，也会表现为先卡一下再打开。所有者称 QUIC 本身测过可用，因此这更像切换窗口问题，不是稳态 QUIC 不通。
- 方向：测量从 apply 到 `quic_allowed` 的时间；必要时缩短首轮探测。

### P3 — Hysteria2 透明 UDP 在脚本与 dump 中保持关闭

- 位置：`initialize_runtime` 对 Hysteria2 强制 `ss_basic_udp_sync=0`；状态页说明 2.6.36 内核限制。
- 现场：HY2 dump 的 `ss_runtime_udp_state=[off]`，没有 mangle TPROXY 段。
- 复现：`test_hy2_dump_and_runtime_keep_transparent_udp_off`。
- 结论：与文档一致，本轮未发现脚本重新打开 HY2 UDP。

### 已核对、未当成缺陷的行为

- 生成的 VLESS+Reality 双出站、TPROXY 入站和探针入站可通过包内 Xray 26.6.1 的 `run -test`。
- 大陆白名单 NAT/filter 链目标顺序与 Xray dump 一致。
- 未 flush 就再次 `apply_nat_rules` 会失败，不会悄悄叠加第二条 PREROUTING 挂钩。
- `flush_nat` + `disable_ss` 后，模拟防火墙中不再留下插件链。
- table 310 与 fwmark 0x7 的建立和拆除可重复执行。

## 8. 证据边界

- 离线规则模型不是 2.6.36.4 内核，也不能模拟 CTF。
- qemu 下的 `xray run -test` 只验证配置能被核心接受，不验证 Reality 握手或 UDP 会话。
- dump 是某一时刻的计数快照，不能单独证明卡顿根因。
- 全量回归耗时较长，属正常现象。
