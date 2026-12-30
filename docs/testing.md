# 离线测试说明

本文说明如何在普通 Linux / CI 环境运行本仓库测试，不连接路由器、不改主机防火墙。当前插件版本 **5.4.7**。测试重点是 **Xray VLESS + Reality（xtls-rprx-vision）** 与 **UDP/QUIC 透明代理** 的稳定性。规则名单内容、gfwlist 转换和名单更新不在范围内。

测试代码、夹具和入口脚本都保存在仓库内。它们不修改 `shadowsocks/` 下的运行脚本；发现的问题记为 finding / expectedFailure。

## 1. 环境准备

需要：

- Linux（或 WSL）
- Python 3.11+
- Node.js（UI 回归）
- `busybox`（`ash -n`、ash 运行时用例、`dnsmasq.postconf`）
- 可选：`qemu-user-static` 或 `qemu-user`（包内 ARM Xray / jq）
- 可选：`shellcheck`

Debian / Ubuntu 示例：

```sh
sudo apt-get update
sudo apt-get install -y python3 busybox shellcheck nodejs
sudo apt-get install -y qemu-user-static || sudo apt-get install -y qemu-user
```

若系统只有 `qemu-arm-static`，`tests/run_all.sh` 会把它临时映射为 `qemu-arm`。

本套件**不需要**路由器、真实 iptables 写权限、koolshare dbus，也不需要访问 GitHub 规则源。

## 2. 如何运行

在仓库根目录：

```sh
# 全量：静态检查 + 全部 Python 回归 + UI
tests/run_all.sh

# 只跑 Xray / UDP 重点模块（含静态检查）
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

CI 工作流：`.github/workflows/offline-tests.yml`。

预期结果：除 skip 与 expected failure 外，套件应通过。若某条 xfail 突然变成通过，会报 unexpected success，需要同步更新发现列表。

本轮全量结果：`Ran 459 tests`，`OK (skipped=3, expected failures=9)`。相对 PR #7 合并后的 422 项，新增 37 项。

当前已知 skip：

- AnyTLS 隔离网络转发 2 项
- 真实 RPDB 命名空间 1 项（环境不支持 `unshare` 时）

## 3. 覆盖缺口对照

对照所有者本轮要求，合并 PR #7 之后的缺口与本次补齐情况如下。

| 方向 | PR #7 之后的缺口 | 本次补齐 |
|---|---|---|
| Xray 字段组合 | 只有一条快乐路径；未覆盖 fingerprint/SNI/shortId/端口边界、mux、grpc、节点切换 | `test_xray_reality_fields.py`，合法组合跑 `xray run -test` |
| UDP 装卸与档位 | 只覆盖大陆白名单 QUIC 档的一次 apply/stop | `test_udp_restart_matrix.py`：关/全量/QUIC+Game、OUTPUT/FORWARD 顺序、三次 flush/apply/stop、UDP 挂钩失败回滚 |
| 故障注入 / 回环 | 无本地 Xray 进程、无 DNS 超时、无 UDP 丢包恢复 | `test_xray_local_runtime.py`、`test_dns_timeout_and_udp_faults.py` |
| ash / 缺省值 / 锁 | 只有 `ash -n` | `test_ash_apply_robustness.py`：ash 下校验、特殊字符 SNI、生命周期锁、空 nvram |
| dump 回放 | 只核对链目标顺序 | `test_dump_replay_detail.py`：计数、DNS 挂钩、ESTABLISHED 顺序、HY2 无 mangle |
| 名单内容 | 明确不做 | 仍不做 |

包内 Xray 是 `merlin_client` 构建，**VLESS 入站被禁用**，因此不能在本机拉起 Reality 服务端做完整握手。回环测试改为：生成配置启动客户端进程、freedom 改写出站后的 SOCKS TCP/UDP，以及独立的 DNS/UDP 故障注入。

## 4. 测试分组

### 4.1 Xray / UDP 重点模块

| 文件 | 覆盖 |
|---|---|
| `tests/test_xray_vless_reality_udp.py` | 双出站、TPROXY/探针入站、UDP 档关闭、`v2ray_dns`、包内 Xray `-test` |
| `tests/test_xray_reality_fields.py` | shortId/端口/fingerprint/flow/grpc/mux/节点切换/重复生成；非法字段拒绝；字段类 finding |
| `tests/test_udp_chn_apply_teardown.py` | 大陆白名单 dump 对照、QUIC 放行后 TPROXY、重复 apply、flush/stop、table 310、HY2 UDP 关闭 |
| `tests/test_udp_restart_matrix.py` | UDP 档 0/1/3、FORWARD 上 QUIC 守卫先于 FWD、三次启停、UDP 挂钩失败后的回滚与 stop 清理 |
| `tests/test_quic_policy_and_stalls.py` | prefer_tcp / quic_allowed 切换、ESTABLISHED、普通 Vision、UDP/53；F-DNS/CTF/IDLE |
| `tests/test_dns_xray_path.py` | 大陆白名单单一 `127.0.0.1#7913` 上游 |
| `tests/test_dns_timeout_and_udp_faults.py` | 静默 DNS 上游超时、UDP 丢两包后重试恢复 |
| `tests/test_xray_local_runtime.py` | 包内 Xray 启动与监听、freedom SOCKS TCP/UDP 回环、客户端构建拒绝 VLESS 入站、崩溃后无自动拉起 |
| `tests/test_ash_apply_robustness.py` | busybox ash 下 Reality 校验、特殊字符 SNI、ash 锁、空 nvram |
| `tests/test_dump_replay_detail.py` | 两份现场 dump 的计数、链序和运行时字段 |
| `tests/test_static_shell_busybox.py` | 全部插件脚本 `sh -n` / `busybox ash -n` |
| `tests/xray_udp_support.py` | 共用生成、apply、dump 解析 |
| `tests/fixtures/status_xray_chn_quic_20261229.txt` | Xray + 大陆白名单 + QUIC + dns2socks 现场 dump |
| `tests/fixtures/status_hy2_chn_20261229.txt` | Hysteria2 + 大陆白名单、UDP 关闭现场 dump |
| `tests/run_all.sh` | 单一入口 |

### 4.2 仓库原有回归

`tests/` 里原有模块继续由全量入口执行，包括路由装卸、QUIC 状态机、Xray 有效出站、DNS 事务、更新与生命周期、UI 等。

### 4.3 明确不做

- gfwlist / 白名单 / 黑名单 / `cdn.txt` / `chnroute` 的名单内容与转换保真
- 规则更新脚本与上游名单版本对比

大陆白名单测试仍使用 ipset **集合名** 作为分流条件，这是链路基建，不是名单内容测试。

## 5. 模拟方式

1. 从 `shadowsocks/ss/ssconfig.sh` 抽出生产函数。
2. 用 bash 函数替换 `iptables` / `ipset` / `ip` / `dbus` / `nvram`。
3. 有状态防火墙记在临时目录，由 `tests/router_firewall_model.py` 维护。
4. `Rules` 解释器按生成日志回放 TPROXY / REDIRECT / REJECT / RETURN。
5. `dnsmasq.postconf` 在临时目录用 `busybox ash` 运行。
6. Xray 配置由生产 `ss_xray_write_manual` 生成；有 qemu 时跑 `xray run -test` 或短暂拉起客户端进程。
7. DNS 超时与 UDP 丢包用本机 Python UDP 套接字模拟，不经过真实代理节点。

这些模拟不能代替 R7000 上的 CTF、conntrack、真实 Reality 握手或 WAN 抓包。

## 6. 如何新增用例

1. 新模块命名为 `tests/test_<主题>.py`，可复用 `tests/xray_udp_support.py`。
2. 只通过 mock 或本机回环调用生产函数/包内二进制，不要写主机 iptables。
3. 现场对照夹具放到 `tests/fixtures/`。
4. 已知缺陷使用 `@unittest.expectedFailure`，文档字符串写发现编号。
5. 更新本文第 3、4、7 节；若属于快速集，同时改 `tests/run_all.sh --quick`。
6. 运行 `tests/run_all.sh --quick` 或全量入口。

不要为了让测试通过而改插件行为。

## 7. xfail 与发现编号

| 编号 | 用例 | 含义 |
|---|---|---|
| F-DNS-01 | `test_finding_f_dns_01_chn_mode_dnsmasq_has_no_foreign_fallback` | 大陆白名单 dnsmasq 只有 `127.0.0.1#7913`，无备用上游 |
| F-CTF-01 | `test_finding_f_ctf_01_apply_does_not_disable_or_warn_broadcom_ctf` | apply 不处理 Broadcom CTF |
| F-IDLE-01 | `test_finding_f_idle_01_xray_connidle_exceeds_router_udp_conntrack_timeout` | conntrack UDP 30s，Xray connIdle 180s |
| F-FP-01 | `test_finding_f_fp_01_reality_fingerprint_none_fails_xray_test` | Reality 写入 `fingerprint=none` 后核心拒绝加载 |
| F-SNI-01 | `test_finding_f_sni_01_empty_reality_servername_is_accepted` | 空 Reality serverName 仍生成且 `-test` 通过 |
| F-UUID-01 | `test_finding_f_uuid_01_invalid_uuid_is_accepted` | 非法 UUID 未被拒绝 |
| F-IPV6-01 | `test_finding_f_ipv6_01_ipv6_server_is_accepted_on_ipv4_only_plugin` | IPv4-only 插件接受 IPv6 节点地址 |
| F-PKT-01 | `test_finding_f_pkt_01_generated_user_has_no_packet_encoding` | 生成用户无 packetEncoding/xudp |
| F-WD-01 | `test_finding_f_wd_01_plugin_has_no_xray_crash_watchdog` | Xray 崩溃后无进程守护拉起 |

## 8. 发现列表（按优先级）

以下结论来自源码、现场 dump 和离线用例。没有在路由器上复现 10 秒卡顿。本轮不修改运行脚本。

### P1 — F-DNS-01 大陆白名单 DNS 单上游，无回退

- 位置：`dnsmasq.postconf` 的 `use_for_plan`；`ssconfig.sh` 的 dns2socks 分支。
- 复现：`test_chn_mode_foreign_first_writes_single_dns2socks_upstream`、`test_silent_dns_upstream_times_out_without_answer`；xfail `F-DNS-01`。
- 影响：dns2socks 卡住时，查询会一直等到超时。静默上游在 0.6 秒内没有任何应答。
- 方向：增加备用上游，或在 dns2socks 失败时降级。

### P1 — F-CTF-01 TPROXY 路径不处理 Broadcom CTF

- 位置：`ssconfig.sh` 不读取 `ctf_disable`。
- 现场：`ctf_disable=[0]`。
- 复现：xfail `F-CTF-01`。
- 方向：TPROXY 生效期间关闭或明确提示 CTF。

### P1 — F-FP-01 Reality fingerprint=none 导致核心拒绝配置

- 位置：`ss_xray_config.sh` 约 254 行。TLS 分支会在 fingerprint 为 `none` 时省略该字段，Reality 分支却原样写入。
- 复现：xfail `F-FP-01`。包内 Xray 报 `unknown "fingerprint": none`。
- 影响：界面若保存 `none`，apply 会在 `xray run -test` 失败。
- 方向：Reality 与 TLS 一样，在 `none`/空值时省略 fingerprint。

### P2 — F-IDLE-01 Xray connIdle 与现场 UDP conntrack 不一致

- 位置：生成配置 `connIdle:180`，同时 `uplinkOnly:1`、`downlinkOnly:2`。
- 现场：`UDP timeout=30s, stream=180s`。
- 复现：`test_policy_timeouts_are_emitted`；xfail `F-IDLE-01`。
- 方向：评估 UDP idle 与 conntrack 对齐。

### P2 — F-SNI-01 / F-UUID-01 空 SNI 与非法 UUID 仍能通过生成和 `-test`

- 位置：`ss_xray_outbounds` 不校验 UUID 格式，也不要求 Reality serverName 非空。
- 复现：对应 xfail。
- 影响：错误节点要到真正握手时才失败，状态页仍可能显示核心已启动。
- 方向：生成阶段拒绝空 SNI 和非法 UUID。

### P2 — F-FWD-01 大陆白名单 FORWARD 对未接管 TCP 直接 reset

- 现场：`SHADOWSOCKS_FWD_CHN` TCP reset 133 次；ESTABLISHED 已先 RETURN。
- 复现：`test_xray_dump_forward_established_precedes_mode_reject`。

### P3 — F-IPV6-01 / F-PKT-01 / F-WD-01

- IPv6 节点地址能生成并通过 `-test`，与插件 IPv4-only 声明不一致。
- 生成用户没有 `packetEncoding`，UDP 行为依赖核心默认值。
- 插件没有 Xray 崩溃守护；本地杀掉进程后监听消失且不会自动拉起。定时重启脚本不能替代即时 watchdog。

### P3 — QUIC 启动窗口与 HY2 UDP 关闭

- 自动探测启动时先拒绝 UDP/443。
- HY2 dump 无 mangle TPROXY，UDP/443 在 FORWARD 被拒绝。与文档一致。

### 已核对、未当成缺陷的行为

- 合法 Reality 字段组合可通过包内 Xray `-test`。
- mux 与 Vision 同时开启时，生成器会关掉 mux。
- grpc+Reality 会去掉 Vision flow。
- 未 flush 就再次 apply 不会静默叠加挂钩。
- UDP PREROUTING 挂钩失败时，apply 降级为 TCP 并撤回已写的 mangle 规则，随后 stop 能清干净。
- freedom 改写出站后，生成的 SOCKS 入站可在本机完成 TCP 与 UDP 回环。
- UDP 代理丢两包后，重试可以恢复。

## 9. ChinaDNS-NG 与 dns2socks 的 ARM 来宾对照

大陆白名单、国外 DNS 为 dns2socks 时，dnsmasq 默认上游是 `127.0.0.1#7913`。不在 `cdn.txt` 的国内域名（例如 `www.bilibili.com`）会走代理 DNS。节点挂掉时这些域名会卡住。选项 10 的 ChinaDNS-NG 用国内上游和可信上游分流，用来验证能否避开这段卡顿。

完整矩阵是手动项，不进默认 CI：

```sh
sudo apt-get install -y qemu-system-arm cpio busybox
tests/emu/run.sh
```

`tests/emu/setup.sh` 会下载 Bootlin ARMv7 uClibc 运行库、Debian armmp 内核和 Alpine armv7 rootfs 到 `tests/emu/.cache/`（不入库）。来宾里跑的是包内 ARM 版 `chinadns-ng`、`dns2socks`、`dnsmasq`，启动参数从 `ssconfig.sh` 原文核对。

默认 CI 只跑 `tests/test_emu_dns_harness.py`，核对启动参数和脚本还在。

本轮来宾实测（每格 5 次，查询超时 6 秒；P50/P95 单位毫秒）：

| 场景 | dns2socks | ChinaDNS-NG |
| --- | --- | --- |
| 代理正常，`bilibili.com` / `www.bilibili.com` / `bilibili.cn` / 无名单国内名 | 正确，P50 约 4–7 | 正确，P50 约 5–6 |
| 代理黑洞或拒绝，`bilibili.com`、`www.bilibili.com`、`bilibili.cn` | 仍正确，约 4–7 ms | 仍正确，约 5–9 ms |
| 代理黑洞或拒绝，不在 cdn 后缀、但 A 记录在 chnroute 的国内名 | 5/5 超时，P50 约 6.1–6.2 s | 5/5 正确，P50 约 6–9 ms |
| 代理黑洞或拒绝，gfw / 普通国外 / 污染名 | 超时 | 超时 |
| 代理正常，污染名（国内上游返回非大陆假 IP） | 走代理，得到国外正确答案 | 得到国外正确答案，未采用假 IP |

`chnroute` 在来宾里加载了 3908 条。ChinaDNS-NG 常驻大约 6.9 MB RSS。把 `chnroute` 清空后，同样的无名单国内名在代理黑洞下改为超时，说明它确实用了这张 ipset。

结论：切到 ChinaDNS-NG 能解决“代理挂掉时，不在 cdn 名单、但解析到大陆 IP 的国内域名卡住”。它解决不了国外域名和 gfw 域名在节点挂掉时的解析。

另外两条和现场判断有关：

- `cdn.txt` 含 `bilibili.com`，dnsmasq 的 `server=/.bilibili.com/` 会覆盖 `www.bilibili.com`。所以这个子域在当前 dns2socks 模式下，代理挂掉时并没有走 7913。
- `cdn.txt` 含顶级 `cn`，`bilibili.cn` 同样走国内 DNS。

局限：

- 来宾内核是 Debian armmp 6.1，不是 R7000 的 2.6.36.4。ipset/netlink 用来宾内核，但旧内核的 ipset 协议和模块行为仍要以实机为准。
- 本实验室宿主机内核没有 `ip_set`，所以没有用 qemu-user 做 ipset 结论。
- 假 DNS / SOCKS 替代真实运营商 DNS 和代理节点。
- 无 KVM，矩阵在软件模拟下跑。
- 未改 `shadowsocks/` 运行脚本。

## 10. 证据边界

- 离线规则模型不是 2.6.36.4 内核，也不能模拟 CTF。
- 包内 Xray 不能做 VLESS/Reality 入站，因此没有完整 Reality 握手回环。
- `xray run -test` 只验证配置能被核心接受。
- dump 是某一时刻的计数快照。
- 全量回归耗时较长，属正常现象。
