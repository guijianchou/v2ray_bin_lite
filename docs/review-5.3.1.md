# 5.3.1 实机截图复核、逐项修复与退役组件清理

范围：主目录 `shadowsocks/`；Source 只作为上游对照。目标为 R7000、Merlin 380、Linux 2.6.36.4。
按要求复核原需求和退役组件，再根据补充的实机截图修正布局并继续审计。没有提交 Git，也没有操作路由器。

## 实机截图后的五项布局修正

1. Hysteria2 原嵌套块拆成 SNI 后的 9 个普通 `tr/th/td` 行；混淆密码、gecko、BBR、Brutal 上下行按选择显隐。字段 ID、共享配置和 HY2 保存 UDP=0 的约定保留。
2. SSH 跳过使用 `[说明]` 弹出帮助，移除常驻黄色段落。
3. ACL 新增、默认、动态规则的目标端口输入/下拉统一宽度、边距和 border-box，不再依赖 100px/140px 两套行内尺寸；删除已退役 HAProxy 的旧提示。
4. fastlookup 在切入附加功能页和调整窗口时按“查看日志”的实际右边界计算宽度，并限制在单元格内。
5. 外国 DNS 的选择器与地址输入框组成 330px 控件组，对齐其它 DNS 下拉；地址框获得剩余 123px。

本地完整 ASP、jQuery 和页面脚本在 Edge 中运行，使用模拟固件接口及示例节点。1200/820/560px 窗口和连续缩放中，DNS/fastlookup 对应右边界差为 0px；ACL 四种端口控件均约 153.859×29px，HY2 标签/控制列与 SNI 一致，页面 JS 异常为 0。560px 下仍存在原页面约 772px 的固定外层宽度，隐藏 HY2 后也一样，本轮没有重写固件移动布局。

## 本轮继续审计并复现的问题

- **UDP ACL 端口落空**：关闭同步 UDP、某非游戏 ACL 只匹配端口 80、默认为游戏模式时，原 mangle RETURN 忽略端口，导致 7777 错误直连。修复后 RETURN 保留端口，落空继续下一规则；生产规则及包匹配模型回归覆盖该场景。
- **SS/SSR 启动失败仍继续**：核心启动命令返回 1 时，原逻辑仍报成功并调用 DNS/防火墙加载。现在检查 TCP-only 和 TCP+UDP 两种启动命令状态，失败执行统一清理并中止。
- **dnsmasq 校验结果失真**：`dnsmasq --test | sed` 后的 `$?` 实际是 sed 状态。现在先保存 dnsmasq 输出和原始状态；回归覆盖退出码 0/1/2/127。
- **核心版本缓存未失效**：离线升级后状态页继续显示旧 Hysteria2 等核心版本，甚至不调用新程序。安装替换后清理四个版本键；在线更新从实际安装路径探测版本，失败不保留旧缓存。使用临时可执行程序和实际版本显示函数验证。
- **核心在线更新失败遗留规则**：原更新器杀掉核心后使用私有启动函数，失败只关闭 DBus 开关且返回成功，旧代理/DNS 规则继续存在。更新统一走主脚本停止/重启流程，错误向调用者传播；下载/校验完成后才停止服务。
- **链接导入依赖缺库的 koolbox**：原 `base64 -d` 经安装器软链接进入 koolbox；实际包的 ELF 依赖 `libptcsrv.so`。改用主配置读取已使用的独立 `base64_decode`，该 ELF 不依赖此库；规范化 URL-safe 字符、空白及缺失补位。隔离导入回归覆盖 koolbox 无法执行的 VMess 解析。WSL 缺固件 uClibc，未执行实际 ARM 解码器，仍需实机确认。
- **DNS 键盘切换不更新地址框**：外国 DNS 原来只绑定 onclick；ArrowDown 从 dns2socks 切到 ss-tunnel 后仍显示旧地址框。联动下拉改用 onchange，键盘和鼠标均按实际值更新；完整页面复验显示 `ss_sstunnel_user`。

## 已重新验证并修复的 6 项问题

### R1 · P1 · 已修复：旧 Xray 聚合节点升级后静默丢弃流量

- 位置：`ss/ssconfig.sh` 的 `create_v2ray_json()`，普通自定义出站写入处。
- 触发：当前节点仍是旧聚合页面生成的 JSON，其首个出站为 `tag=xagg_meta`、`protocol=blackhole`。
- 修前现象：生成器保留全部出站，但不再生成原聚合 routing/balancer；首个 blackhole 成为默认出口，安装器仍会重启原启用节点。
- 再验证：实际 ARM Xray 26.6.1 在 QEMU 中校验返回 `Configuration OK`，但本机 HTTP 经 SOCKS 请求返回 curl 56，日志明确为 `[in-socks >> xagg_meta]`；普通 freedom 出站对照返回 curl 0 和预期内容。
- 修复：共用识别函数仅识别旧生成器保留的 `xagg_meta` / `xagg_数字` 标签。`apply_ss()` 在生成配置、启动核心和下发规则前拒绝旧聚合节点，并恢复插件规则及 DNS；WAN/nat-start 跳过配置生成时也检查。测速同样拒绝，不启动核心、不复用上一次临时配置。保留用户保存的数据，普通 blackhole 和其它自定义标签不误判。
- 兼容性：包内旧 jq 未编译正则支持；识别使用字符串和字符码判断，不依赖 `test()`。除主机 jq 回归外，还用包内实际 ARM jq 验证。

### R2 · P2 · 已修复：端口受限 ACL 放过应回退 TCP 的 QUIC

- 位置：`ss/ssconfig.sh` 的 `apply_forward_guard()`。
- 触发：Hysteria2 + 大陆白名单；某 ACL 主机代理端口为 `22,80,443`，或默认代理端口受限。
- 修前现象：指定主机得到整机 RETURN，默认端口受限则整个 guard 被跳过。TCP/443 可以走代理，但没有透明 UDP 支持的 Hysteria2 下，UDP/443 仍可直连。
- 再验证：执行生产函数生成规则，使用包匹配模型复现 QUIC 未被拒绝，以及默认直连和多条 ACL 的端口落空场景。
- 修复：在大陆白名单主模式下，guard 按 NAT 相同的 ACL 顺序、源地址和端口范围分发，再按各模式的白名单、黑名单和地区集合判断。匹配范围外和明确直连的流量保留直连；范围内未接管的 QUIC 拒绝以促使客户端回退 TCP。关键规则失败撤销整套 guard，不留下缺少豁免的半套规则；停止时精确清理新增子链。

### R3 · P2 · 已修复：主游戏模式扩大非游戏 ACL 的 UDP 范围

- 位置：`ss/ssconfig.sh` 的 `apply_nat_rules()`，各 mangle action 链的端口过滤条件。
- 触发：SS 节点、主模式 `3`、同步 UDP 档位 `2`；某主机 ACL 为全局模式 `5/all`。
- 修前现象：主游戏模式生成全量 UDP 入口，同时 `ss_basic_mode != 3` 条件跳过非 GAM 链的端口过滤，该主机 UDP/7777 等也进入代理。
- 再验证：生产函数生成 `PREROUTING 全量 UDP → SHADOWSOCKS → SHADOWSOCKS_GLO → 无条件 TPROXY`，包模型验证了错误接管。
- 修复：仅 GAM 链保留全量 UDP；所有非 GAM 链始终按关闭、QUIC、QUIC+Game、全量档位过滤，与主模式无关。覆盖各代理模式的 ACL 主机和默认剩余主机，保留白名单优先及黑名单目标的既有语义。

### R4 · P2 · 已修复：隐藏的 Hysteria2 参数阻止其它协议保存

- 位置：`webs/Main_Ss_Content.asp` 的 `save()`，无条件 `validateHy2GlobalJson()`。
- 触发：在 Hysteria2 选择 salamander、混淆密码留空，再切换 VLESS 并保存。
- 修前现象：Hysteria2 参数已隐藏，但仍弹出混淆密码错误且不发送保存请求；损坏的旧全局 JSON 也会阻断其它协议保存。
- 再验证：完整 ASP、实际 jQuery、真实保存函数复现，固件及网络接口使用桩。
- 修复：只在当前编辑 Hysteria2 时验证和提交 HY2 共享字段；保存其它协议既不被隐藏参数阻断，也不覆盖旧 JSON/开关。当前 Hysteria2 的无效输入仍拒绝保存。

### R5 · P2 · 已修复：编辑协议时 Hysteria2/UDP 互斥读取旧值

- 位置：`webs/Main_Ss_Content.asp` 的 `is_hy2_node()`。
- 触发：直接将 Trojan 改为 Hysteria2，或者反向修改。
- 修前现象：Hysteria2 设置按当前下拉框显示，但 UDP 限制按 `db_ss` 中旧协议判断；正向仍能选 QUIC，反向仍锁定关闭。
- 后端仍将 Hysteria2 的 UDP 保存为 `0`，因此此项是界面状态不一致，不是已证实放开了透明 UDP。
- 修复及验证：互斥读取当前协议值，并排除其它协议族的隐藏下拉框残值。完整页面验证正反切换、实际节点切换；即使没有触发 onchange，保存也强制 Hysteria2 UDP=0。用户明确要求的保存强制关闭行为保留。

### R6 · P3 · 已修复：SSH 端口校验失败后状态刷新暂停

- 位置：`webs/Main_Ss_Content.asp` 的 `save()`，校验前写入 `checkss=10001`。
- 触发：开启 SSH 跳过，填写 `022` 并保存。
- 修前现象：端口校验拒绝提交，但状态已变成 Waiting，轮询不再更新。
- 修复及验证：将暂停轮询和 Waiting 移到全部校验通过、即将提交的位置。非法 SSH、非法 HY2、较晚发生的 Xray JSON 校验失败均保持原状态和轮询；成功保存仍正常暂停并进入应用流程。

## 原需求逐条结论

| 需求 | 当前结论 |
| --- | --- |
| 1. 移除 Xray 本地聚合 | 页面、导航和生成代码已移除；旧节点启动及测速保护已补齐，见 R1。 |
| 2. Hysteria2 设置移至协议下方 | 按最新截图要求拆为 SNI 后的独立行，位置、条件显隐、保存校验和即时互斥已验证；保存时 UDP=0 按用户要求保留。 |
| 3. SSH 跳过 | 默认关闭，默认 TCP/22，可改单端口；LAN/OUTPUT 及 IPv4/IPv6 guard 优先级检查通过，非法输入不再影响状态刷新。仅凭源码和断连文字不能断定节点本身故障，仍需路由器计数及服务器日志。 |
| 4. UI 对齐 | 完整页面模拟中账号、全局、黑白名单、更新、附加功能列起点一致；16 节点滚动和固定表头、ACL 默认行、日志流程通过。未替代固件浏览器真机检查。 |
| 6. 同步 UDP/TCP、QUIC | 端口范围、规则失败回滚、策略路由冲突、计数增量已有实现；R2/R3 的 ACL/档位边界已修复并通过包匹配模型回归。 |
| 7. 最新 binary | 已按 Source 的适配构建同步，Hysteria2 v2.14.0、SS-libev v3.3.6、Trojan-Go v0.10.10；Xray v26.6.1 已是 Source 最新。ELF/哈希或 QEMU 版本命令不证明旧固件运行兼容。 |
| 8. 删除根目录 swap | 根目录 swap 插件源码和包无残留；没有把普通 swap 术语、域名或系统内存逻辑误删。 |
| 新增：清理不支持组件 | 7 个 binary 已移出分发树，HAProxy 整套入口退役；安装、同步、重打包共用 25 项清单。保留仍使用的 SSR、Naive、DNS、simple-obfs、koolbox 和 QUIC/TPROXY。 |

## 本轮清理及安全修正

退役分发：`haproxy`、`udp2raw`、`speederv1`、`speederv2`、`client_linux_arm5`、`koolgame`、`pdu`，共 4,890,912 字节。
删除旧 HAProxy 页面及脚本、旧 UDP 加速状态脚本及页面；它们与 `ss/cru/udp.sh` 的现有 QUIC/TPROXY 诊断不同。

`ss/binaries.list` 是唯一分发清单。本地 builder 不再枚举 Source/bin 的所有文件；安装复制及路由器打包只处理清单内的 25 项。包内出现清单以外的 binary 时明确报错。升级清理表保留退役名称是为了删除路由器残留，不代表继续支持。

HAProxy 升级时关闭旧开关；只有 `/proc/PID/exe` 指向 `/koolshare/bin/` 内对应退役程序时才发送停止信号。旧负载均衡端口和节点数据保留，SS/SSR（含经 Xray 运行的 SS2022）匹配 `127.0.0.1:ss_lb_port` 时拒绝生成代理/DNS 规则。其它本地端口及普通 Xray/Trojan 自定义本地节点不受此识别影响。koolgame 类型识别与拒绝启动保留，避免旧节点误落入 SS 分支。

清理前发现停止/重启使用文本倒序删除防火墙行号，跨越第 9/10 行时可能误删第三方规则。本轮将 4 处改为数值倒序。有状态规则模型证明修正后第三方规则保留；仅在内存还原旧排序时，3 个回归用例全部失败。

直接永久删除 7 个 binary 的命令被自动审批以 `blocked by policy` 拒绝；随后采用可恢复移出方式，备份位于 `C:/Users/Zen/AppData/Local/Temp/Merlin-retired-binaries-20261130/`。它们不在分发树或新安装包中，Source 原文件不变。

## 验证边界

修复后最终回归：**99 项 Python 测试通过，无跳过**（包含包内 ARM jq 的 5 项标签识别测试）；JavaScript 编译/布局契约及 14 项 SSH 输入用例通过，另有 **10 组完整保存流程回归**通过；25 个 Shell 脚本语法检查及差异检查通过。完整 ASP 在本地 Edge 模拟固件环境中复验，未出现页面 JS 错误。

最终安装包：`dist/shadowsocks-5.3.1.tar.gz`，**23,290,082 字节**，95 个条目（81 个文件）。SHA256：`2aabeddba39fc4d9a47bb88f5e7c7c38cef02e637fc0a183e31dd194a3e45493`。所有归档成员内容均与当前源码校验一致；新 helper 的执行权限为 755，退役二进制与页面残留为 0。

退役测试覆盖旧 HAProxy/koolgame/Xray 聚合的启动短路、普通节点不误判，以及只停止插件实际目录下的进程（包含 `/koolshare/bin` 为软链接的情况）。打包仍只分发 25 个 binary；新增的 Xray 识别 helper 是 Shell 脚本。

本地 shell 回归执行生产函数但模拟路由器命令；包匹配模型检查生成规则的 ACL、端口和 goto/RETURN 语义，不证明旧内核接受每条规则。完整 UI 复核使用真实页面脚本、模拟节点和固件接口。实际 ARM Xray/jq 在 QEMU 中用于本机行为及工具兼容性验证。没有连接 R7000，没有运行真实 iptables，也没有证明远端 SSH 或 QUIC 已联通。
