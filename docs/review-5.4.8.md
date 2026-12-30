# 5.4.8 修复与验收：节点校验、规则同步、更新默认走代理

审查日期：**2026-12-30**。修复前参照：已发布的 5.4.7。本文覆盖进入 5.4.8 的改动，对应 [PR #10](https://github.com/guijianchou/v2ray_bin_lite/pull/10)、[PR #11](https://github.com/guijianchou/v2ray_bin_lite/pull/11)、[PR #12](https://github.com/guijianchou/v2ray_bin_lite/pull/12)、[PR #13](https://github.com/guijianchou/v2ray_bin_lite/pull/13)。结论以当前源码和本机回归为准。

本文未操作路由器，未做真机升级、故障注入或 WAN 抓包。5.4.7 的 HOLD、QUIC 守卫、DNS 快照与在线更新边界仍以 [5.4.7 报告](review-5.4.7.md) 为准。本地回归通过不等于 Merlin 380 真机已经验收。

## 1. 本轮结论

5.4.8 没有更换协议。包内 Hysteria2 从 2.14.0 更新到 2.14.1，以匹配上游 `latest.txt`；Xray 仍为 26.6.1。本轮补上 VLESS 的 `packetEncoding`，拒绝空 SNI 和 IPv6 节点地址，同步规则名单，并把更新下载的默认路径改为本机 SOCKS。

| 编号或主题 | 触发条件 | 5.4.8 当前行为 | 证据边界 |
|---|---|---|---|
| VLESS xudp | 手动或自定义 JSON 的 VLESS，且 Mux 关闭 | 用户对象写入 `packetEncoding: "xudp"`；QUIC 派生出站同步带上 | 生成配置经 qemu-arm `xray run -test` 通过；不是真机握手 |
| Mux | VLESS 且 Mux 开启 | 不写 `packetEncoding` | 生成结果回归 |
| 空 SNI | Reality 或 TLS 需要 SNI | 界面保存和后台生成都拒绝 | 页面与脚本回归 |
| IPv6 节点 | 服务器地址是 IPv6，含 `[2001:db8::1]` | 界面和后台拒绝 | 域名和 IPv4 仍接受 |
| CTF 提示 | TPROXY 生效且 `ctf_disable=0` | 只写日志，不改 `ctf_disable` | 源码与回归 |
| 规则名单 | 发布包内的 gfwlist、chnroute、cdn | 与规则更新脚本同一上游同步，未手工改条目 | 格式检查与全量回归 |
| 更新代理 | `ss_basic_update_proxy` 未设置、为空或为 1 | 在线更新、规则更新、核心更新经 `127.0.0.1:23456` 下载 | 假 curl 回归；不是路由器下载 |
| 显式关闭 | 该开关为 `0` | 直连下载 | 回归确认不带 SOCKS 参数 |
| 代理不可用 | 需要走代理但 23456 不在听 | 日志写“代理不可用，改用直连”，然后直连 | 回归 |
| 检查更新 | 浏览器读仓库版本文件失败 | 改查 `releases/latest` | 页面回归；检查仍由浏览器发起 |
| Hysteria2 | 打包校验 | 包内二进制与 Source `v2.14.1` 一致 | qemu-arm `hysteria version` 报告 v2.14.1 |

`install.sh` 不写入 `ss_basic_update_proxy`。从 5.4.7 升级且 dbus 里没有这个键或键值为空时，更新按默认走代理。已经显式设为 `0` 的用户保持直连。旧订阅开关迁移若写入过 `0`，该值视为用户已关闭，不会被改回开启。

## 2. 更新路径

原先三条更新路径都只在 `ss_basic_update_proxy=1` 且 23456 在听时走 SOCKS，未设置时直连。5.4.8 改为：只有显式 `0` 直连；其余情况先看 23456。页面增加“更新时通过本机代理下载”，未设置时默认勾选，保存后写入 `1` 或 `0`。

“检查更新”仍由浏览器请求 GitHub。仓库版本文件失败时改查最新 Release，与 `ss_update.sh` 在版本文件失败后继续查 Release 的做法对齐。没有把这次检查改成路由器后端请求。

## 3. 规则名单

来源：`https://raw.githubusercontent.com/qxzg/Actions/master/fancyss_rules`。

| 文件 | 版本行 |
|---|---|
| `gfwlist.conf` | `2026-12-26` / `ae86df780817e587efd024c6e3020d3f` |
| `chnroute.txt` | `2026-12-30` / `925aaa5dfc19a3ed15b2aa48d5e59af3` |
| `cdn.txt` | `2026-12-24` / `b4d91ee91fa7ad8e10c15e5124834b52` |

`ss_rule_update.sh` 不下载 `version` 里的其余名单，那些行保持原样。

## 4. 本地验证

版本号改为 5.4.8 之后，`tests/run_all.sh` 结果为 **Ran 435，OK (skipped=3, expected failures=2)**。UI 保存回归 83 项通过。`python3 tools/build_package.py verify` 通过，26 个二进制与 Source 及 AnyTLS 锁定来源一致。qemu-arm 下包内 Xray 报告 26.6.1，Hysteria 报告 v2.14.1。

跳过项仍是 AnyTLS 隔离网络转发，以及当前环境缺少内核 dummy 设备的 RPDB 用例。这些结果不是路由器转发或真机升级。

## 5. 仍待实机

- 现用 VLESS 节点保存后启动，以及网页和 QUIC。
- 空 SNI、IPv6 地址保存被拒绝。
- 未设置更新代理时，在线更新、规则更新和核心更新是否经 23456。
- 23456 不在听时日志是否写明改用直连。
- 从 5.4.7 在线更新到 5.4.8 后的版本号和节点保留。
