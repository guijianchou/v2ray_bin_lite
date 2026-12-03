# 07 源文件责任索引与函数导航

基线为 `044ef42` / 5.4.1。本章提供当前文件的入口、输入输出与责任定位，不重复各章的行为推导。
源码链接与函数行号均以该提交为准；函数存在不表示当前入口一定调用它，兼容帮助函数和调试函数也保留在索引中。
索引覆盖受管源文件与随包资源，不列 Python `__pycache__` 等本地解释器缓存。

| 章号 | 导航 |
| --- | --- |
| 总览 | [全链路总览](../architecture-5.4.1.md) |
| 01 | [UI、控制与生命周期](01-ui-control-lifecycle.md) |
| 02 | [协议与核心](02-protocols-and-cores.md) |
| 03 | [DNS、防火墙与 UDP](03-dns-firewall-udp.md) |
| 04 | [运维、分发与验证](04-operations-and-verification.md) |
| 05 | [Source 对照与 Xray 能力决策](05-source-xray-capability-review.md) |
| 06 | [Xray 二进制证据](06-xray-binary-evidence.md) |

## 1. 顶层安装与主运行文件

| 文件 | 入口 / 输入 | 责任与输出 | 章 |
| --- | --- | --- | --- |
| [install.sh](../../shadowsocks/install.sh#L1) | 软件中心离线安装；`/tmp/shadowsocks`、旧 DBus、平台信息 | 包预检、停止旧服务、迁移、部署、注册、按旧启用意图重启 | 04 |
| [uninstall.sh](../../shadowsocks/uninstall.sh#L1) | 软件中心卸载；已安装清单与配置 | 停主服务、清配置、删除受管文件/链接/Hook/状态 | 04 |
| [ssconfig.sh](../../shadowsocks/ss/ssconfig.sh#L1) | start/stop/restart/flush_nat 或 NAT Hook；冻结配置、NVRAM、运行环境 | 核心/DNS/规则/任务完整编排；状态发布与返回码 | 01、02、03 |
| [ss/version](../../shadowsocks/ss/version) | 安装、UI、构建器读取 | 当前插件版本 `5.4.1` | 总览、04 |
| [ss/binaries.list](../../shadowsocks/ss/binaries.list) | 安装、卸载、重打包、本地 builder 读取 | 25 个受管分发二进制的名称清单 | 04、05 |

部署时 `scripts/*` 位于 `/koolshare/scripts/`，`ss/*` 位于 `/koolshare/ss/`。
下文均链接仓库源文件；`/tmp`、`/var/run`、`/jffs` 是路由器运行路径，不是本地工作区产物。

## 2. `shadowsocks/scripts/` 的全部 26 个文件

### 2.1 配置控制、共享帮助函数与迁移

| 文件 | 入口 / 主要输入 | 责任 / 主要输出 | 章 |
| --- | --- | --- | --- |
| [ss_config.sh](../../shadowsocks/scripts/ss_config.sh#L1) | 主页面 SystemCmd、WAN Hook；应用记录/ID/长度 | 识别本次请求和截断，包装启停日志，调用 `ssconfig.sh restart`，发布 `koolss_log_data` | 01 |
| [ss_config_snapshot.sh](../../shadowsocks/scripts/ss_config_snapshot.sh#L1) | 被主流程或测试脚本 source；原子记录或实时 DBus | 字段过滤、稳定捕获、revision、只读 get/list、无 eval 的键值导入 | 01、02 |
| [ss_lifecycle.sh](../../shadowsocks/scripts/ss_lifecycle.sh#L1) | 被启停/恢复/核心更新 source；fd 8 与 owner PID | `/var/lock/koolss.lock` 获取、继承核验、owner 解锁 | 01、04 |
| [ss_compat.sh](../../shadowsocks/scripts/ss_compat.sh#L1) | 安装及运行脚本 source；文本、临时目录前缀 | `echo_date`、私有目录、校验 MD5 输出等旧固件兼容工具 | 01、04 |
| [ss_socket.sh](../../shadowsocks/scripts/ss_socket.sh#L1) | PID/pidfile、TCP/UDP 端口、procfs | 监听归属、进程 starttime、稳定就绪、透明 UDP owner 记录 | 02、03、04 |
| [ss_migrate.sh](../../shadowsocks/scripts/ss_migrate.sh#L1) | 安装/卸载/恢复；旧 DBus、链接和任务 | 受管链接识别、退役字段/任务清理、更新代理偏好迁移 | 04、05 |
| [ss_hy2.sh](../../shadowsocks/scripts/ss_hy2.sh#L1) | 节点 ID、旧共享/新后缀 HY2 参数、迁移日志 | 节点参数初始化、profile 冻结、可恢复迁移；写节点专有字段 | 01、02、04 |

### 2.2 DNS、核心配置与出口探测

| 文件 | 入口 / 主要输入 | 责任 / 主要输出 | 章 |
| --- | --- | --- | --- |
| [ss_dns.sh](../../shadowsocks/scripts/ss_dns.sh#L1) | 主运行、Web 测试、IP 变化检查、出口脚本；域名、resolver、预算 | IPv4 校验/解析、bootstrap 回退、域名规范化、名单预热、异步 DNS 实测 | 03 |
| [ss_xray_config.sh](../../shadowsocks/scripts/ss_xray_config.sh#L1) | 主运行与 Web 测试 source；已加载节点字段 | 聚合节点识别、Xray 出站/手动配置、Naive 和 SS/SSR JSON 编码 | 02、05、06 |
| [ss_exit_ip.sh](../../shadowsocks/scripts/ss_exit_ip.sh#L1) | 启动收尾或 cron；运行 generation、owner 记录 | 并行直连/代理 HTTPS 探测，锁内发布 `generation domestic foreign` 报告 | 01、04 |
| [ss_egress_socks.sh](../../shadowsocks/scripts/ss_egress_socks.sh#L1) | 出口探针 source；owner 文件、活动 SS JSON | 借用本代际所属 SOCKS，或创建/回收临时 SS/SSR SOCKS 子进程 | 02、04 |

### 2.3 UDP 规则与策略路由解释器

| 文件 | 入口 / 主要输入 | 责任 / 主要输出 | 章 |
| --- | --- | --- | --- |
| [ss_udp_policy.awk](../../shadowsocks/scripts/ss_udp_policy.awk#L1) | 主规则安装/清理及 UDP 探针；IPv4 `ip rule` 文本和调用参数 | 按完整 selector 识别插件 RPDB 规则及冲突，避免只凭优先级删除 | 03 |
| [ss_udp_rules.awk](../../shadowsocks/scripts/ss_udp_rules.awk#L1) | 主规则保存及 UDP 探针；iptables 规则文本 | 沿实际可达 UDP 路径选择入口、ACL、模式链，考虑前置终止规则 | 03 |

这两个 AWK 文件是被调用的解析器，不是独立守护进程。
`ss_udp_policy.awk` 面向策略路由；`ss_udp_rules.awk` 面向 iptables 链，不能按相近命名混用。

### 2.4 维护、更新与独立服务

| 文件 | 入口 / 主要输入 | 责任 / 主要输出 | 章 |
| --- | --- | --- | --- |
| [ss_conf_restore.sh](../../shadowsocks/scripts/ss_conf_restore.sh#L1) | 页面恢复；`/tmp/ss_conf_backup.txt` | 全文件预检、锁内旧配置备份、停服导入、迁移、失败还原，成功保持关闭 | 01、04 |
| [ss_conf_remove.sh](../../shadowsocks/scripts/ss_conf_remove.sh#L1) | 清空按钮/卸载；DBus `ss` 前缀 | 按排除项删除配置，重置 enable/version，调用主 stop；无恢复器式回滚 | 04 |
| [ss_v2ray_xray.sh](../../shadowsocks/scripts/ss_v2ray_xray.sh#L1) | 核心更新按钮；`ss_binary_update`、远端版本/MD5 | Xray/Naive/Hysteria 候选验证，锁内替换、重启及回滚 | 04、05 |
| [ss_rule_update.sh](../../shadowsocks/scripts/ss_rule_update.sh#L1) | 更新按钮或 cron；规则开关/计划、远端 version1 | 下载校验三类规则，逐项替换版本行，更新统计并请求重启 | 03、04 |
| [ss_reboot_job.sh](../../shadowsocks/scripts/ss_reboot_job.sh#L1) | 页面 action 或 `check_ip` cron | 更新定时重启；锁外查节点 DNS，锁内复核身份并刷新 host/触发重启 | 04 |
| [ss_socks5.sh](../../shadowsocks/scripts/ss_socks5.sh#L1) | 独立页或 init.d start；`ss_local_*`、pidfile | 独立 SS SOCKS 服务、进程身份检查、TCP 监听验收、typed 页面日志 | 01、02、04 |
| [ss_pack.sh](../../shadowsocks/scripts/ss_pack.sh#L1) | 路由器上人工调用；已安装文件与 binaries.list | 从运行系统复制并生成 `/tmp/shadowsocks.tar.gz`；与本地 builder 不同 | 04 |
| [ss_update.sh](../../shadowsocks/scripts/ss_update.sh#L1) | 保留给旧固件/收藏入口的整包在线更新命令 | 明确拒绝上游整包覆盖，提示离线更新并退出 1 | 04、05 |

### 2.5 测试结果与诊断

| 文件 | 入口 / 主要输入 | 责任 / 主要输出 | 章 |
| --- | --- | --- | --- |
| [ss_ping.sh](../../shadowsocks/scripts/ss_ping.sh#L1) | 保留 Ping 命令；节点选择、方法、服务器地址 | ICMP 采样并写 `ssconf_basic_ping_*`；不验证代理认证 | 04 |
| [ss_ping_remove.sh](../../shadowsocks/scripts/ss_ping_remove.sh#L1) | 保留 Ping 成绩清除命令 | 删除 Ping 结果键；无 Web 测试 token/锁协议 | 04 |
| [ss_webtest.sh](../../shadowsocks/scripts/ss_webtest.sh#L1) | 节点测试；请求 ID、选择、测试域名、冻结节点 | 临时配置与核心、SOCKS HTTP 测试，核对节点未改变后发布成绩/profile | 01、02、04 |
| [ss_webtest_remove.sh](../../shadowsocks/scripts/ss_webtest_remove.sh#L1) | 清空测试；请求 ID | 与 Web 测试共享锁，删除成绩及 profile，发布 busy/error/done | 01、04 |
| [ss_proc_status.sh](../../shadowsocks/scripts/ss_proc_status.sh#L1) | 详细诊断按钮/命令行；诊断 token、实时系统状态 | 采样进程/DNS/规则/路由/资源，输出 typed 报告并保存最近缓存 | 01、03、04 |

## 3. `ss/cru/` 与用户扩展脚本

| 文件 | 入口 / 输入 | 输出 / 边界 | 章 |
| --- | --- | --- | --- |
| [cru/china.sh](../../shadowsocks/ss/cru/china.sh#L1) | 固件连通性读取链；当前 DNS/OUTPUT 网络路径 | HTTPing 百度，写 NVRAM `ss_china_state`；附带节流调用 UDP 探针 | 01、04 |
| [cru/foreign.sh](../../shadowsocks/ss/cru/foreign.sh#L1) | 固件连通性读取链；当前 DNS/OUTPUT 网络路径 | HTTPing Google Taiwan，写 `ss_foreign_state` | 01、04 |
| [cru/udp.sh](../../shadowsocks/ss/cru/udp.sh#L1) | 主应用、5 分钟 cron、页面链节流调用；规则、owner、procfs、计数 | 验证本机透明 UDP 结构与流量计数，发布状态/文字/时间/包数 | 03 |
| [postscripts/change_my_name.sh](../../shadowsocks/ss/postscripts/change_my_name.sh#L1) | 用户脚本模板；`start` / `stop` | 演示扩展函数和日志；当前文件名不匹配自动运行的 `P*` 选择器 | 01、04 |

`change_my_name.sh` 需按示例改为 `P...` 名称才进入主流程选择范围；源码中的示例日志不表示它实际启动了另一个 V2Ray 核心。
当前自动调用位置是 `ss_post_start()` / `ss_pre_stop()`，见第 8 节函数索引。

## 4. `ss/rules/` 的全部数据与模板

| 文件 | 读取方 / 输入身份 | 输出用途 | 章 |
| --- | --- | --- | --- |
| [cdn.txt](../../shadowsocks/ss/rules/cdn.txt) | DNS 配置生成与缓存帮助函数 | 国内域名解析选择；可由规则更新器替换 | 03、04 |
| [cdns.json](../../shadowsocks/ss/rules/cdns.json) | `start_dns()` 的 cdns 分支 | 模板生成 `/tmp/ss-cdns.json`，按受控前台模式启动 cdns | 03 |
| [chn.acl](../../shadowsocks/ss/rules/chn.acl) | 独立 `ss_socks5.sh` ACL=2 | SS 客户端 ACL 数据；不等同于实时 chnroute ipset | 02、03、04 |
| [chnroute.txt](../../shadowsocks/ss/rules/chnroute.txt) | ipset/DNS 生成、相关分类与统计 | 大陆 IPv4 CIDR；规则更新器维护 | 03、04 |
| [dnsmasq.postconf](../../shadowsocks/ss/rules/dnsmasq.postconf#L1) | 固件 dnsmasq 重载 Hook；配置路径参数、冻结 plan 优先 | 修改固件生成的 dnsmasq 配置；plan 不在时兼容读取实时 DBus | 01、03 |
| [gfwlist.acl](../../shadowsocks/ss/rules/gfwlist.acl) | 独立 `ss_socks5.sh` ACL=1 | SS 客户端目标规则；与 dnsmasq 的 gfwlist.conf 格式不同 | 02、03、04 |
| [gfwlist.conf](../../shadowsocks/ss/rules/gfwlist.conf) | dnsmasq 配置及规则统计 | 域名 DNS 转发/ipset 规则；规则更新器维护 | 03、04 |
| [smartdns_template.conf](../../shadowsocks/ss/rules/smartdns_template.conf) | `start_dns()` 的 SmartDNS 分支 | 去注释并加运行设置，生成 `/tmp/smartdns.conf` | 03 |
| [rules/version](../../shadowsocks/ss/rules/version) | 规则更新器、状态统计 | 多行规则日期/校验/统计元数据；不是插件版本 | 03、04 |

## 5. Web 页面与资源

### 5.1 两个页面与项目样式/脚本

| 文件 | 输入 | 责任 / 输出 | 章 |
| --- | --- | --- | --- |
| [Main_Ss_Content.asp](../../shadowsocks/webs/Main_Ss_Content.asp#L1) | 固件 ASP、`db_ss`、用户草稿、各状态接口 | 主 UI、八页签、队列/快照、节点/ACL/工具、状态和日志 | 01 |
| [Main_SsLocal_Content.asp](../../shadowsocks/webs/Main_SsLocal_Content.asp#L1) | `ss_local_*`、用户输入、独立 typed 日志 | 独立 SOCKS5 页面、校验和结果反馈；不在主导航暴露 | 01、04 |
| [ss-menu.js](../../shadowsocks/res/ss-menu.js#L1) | 固件菜单对象、页面控件、动作编号 | 主菜单接入、日志框键盘/焦点、帮助说明、客户端下拉、JSON 格式辅助 | 01 |
| [shadowsocks.css](../../shadowsocks/res/shadowsocks.css#L1) | 页面类名和固件容器 | 项目整体主题、布局、状态和对话框样式 | 01 |
| [ss-tables.css](../../shadowsocks/res/ss-tables.css#L1) | 节点、编辑器、ACL 表格类名 | 表格/输入/操作样式；路由器重打包遗漏见 04 | 01、04 |
| [ss_proc_status.htm](../../shadowsocks/res/ss_proc_status.htm#L1) | 固件 `nvram_dump` 模板接口 | 兼容输出诊断缓存；当前主页面诊断另走带 token 的命令流 | 01、04 |

### 5.2 项目图片

| 文件 | 用途 / 输入输出 | 章 |
| --- | --- | --- |
| [icon-shadowsocks.png](../../shadowsocks/res/icon-shadowsocks.png) | 插件图标资源；安装/分发内容，不参与策略判定 | 01、04 |
| [all.png](../../shadowsocks/res/all.png) | 保留的模式图片资源；由安装/重打包分发 | 01、04 |
| [chn.png](../../shadowsocks/res/chn.png) | 保留的模式图片资源；由安装/重打包分发 | 01、04 |
| [game.png](../../shadowsocks/res/game.png) | 保留的模式图片资源；由安装/重打包分发 | 01、04 |
| [gfw.png](../../shadowsocks/res/gfw.png) | 保留的模式图片资源；由安装/重打包分发 | 01、04 |

这些资源的存在不证明每个当前面板都引用它们，更不证明旧模式/旧页面仍启用。

### 5.3 随包 Layer 第三方组件

以下属于随包组件文件，列入完整分发索引；不将其内部实现视为本项目代理控制逻辑。

| 文件 | 责任 | 章 |
| --- | --- | --- |
| [layer/layer.js](../../shadowsocks/res/layer/layer.js) | 桌面 Layer v3.1.0 弹层组件；主页面按需加载 | 01 |
| [layer/mobile/layer.js](../../shadowsocks/res/layer/mobile/layer.js) | 随包移动版 Layer v2.0.0 组件 | 01、04 |
| [layer/mobile/need/layer.css](../../shadowsocks/res/layer/mobile/need/layer.css) | 移动版 Layer 样式 | 01、04 |
| [layer/theme/default/layer.css](../../shadowsocks/res/layer/theme/default/layer.css) | 桌面默认主题 | 01 |
| [layer/theme/default/icon-ext.png](../../shadowsocks/res/layer/theme/default/icon-ext.png) | 扩展图标纹理 | 01、04 |
| [layer/theme/default/icon.png](../../shadowsocks/res/layer/theme/default/icon.png) | 默认图标纹理 | 01、04 |
| [layer/theme/default/loading-0.gif](../../shadowsocks/res/layer/theme/default/loading-0.gif) | loading 动画资源 | 01、04 |
| [layer/theme/default/loading-1.gif](../../shadowsocks/res/layer/theme/default/loading-1.gif) | loading 动画资源 | 01、04 |
| [layer/theme/default/loading-2.gif](../../shadowsocks/res/layer/theme/default/loading-2.gif) | loading 动画资源 | 01、04 |

## 6. 本地构建、overlay 与来源清单

| 文件 | 输入 | 输出 / 责任 | 章 |
| --- | --- | --- | --- |
| [tools/build_package.py](../../tools/build_package.py#L1) | Source 版本目录、binaries.list、AnyTLS 锁、包树；sync/verify/build | 二进制一致性与 ELF 校验，按动作同步/写 manifest/生成可核对归档 | 04、05 |
| [tools/binary-manifest.json](../../tools/binary-manifest.json) | 本地 builder 产生的记录 | 分发二进制来源、版本、大小、哈希及验证边界 | 04、05、06 |
| [tools/build_anytls.py](../../tools/build_anytls.py#L1) | 固定上游源码/工具链、项目 `.go` overlay | 交叉编译 AnyTLS，写包内二进制和 build-lock；Source 保持只读 | 02、04 |
| [tools/anytls/build-lock.json](../../tools/anytls/build-lock.json) | AnyTLS 重建产物记录 | 源 commit、工具链和 overlay 哈希、目标与二进制 SHA-256 | 02、04 |
| [tools/anytls/main.go](../../tools/anytls/main.go#L23) | AnyTLS 客户端参数、TLS/SNI/验证选项、监听参数 | 项目客户端入口，配置连接和 SOCKS/透明 TCP 服务 | 02、04 |
| [tools/anytls/redirect_linux.go](../../tools/anytls/redirect_linux.go#L18) | Linux TCP 原目的地址、listener、AnyTLS client | 取 SO_ORIGINAL_DST，接收透明 TCP 并转发 | 02、04 |

`tools/anytls/LICENSE` 是重建脚本在找到上游许可证时会复制的目标；当前目录枚举没有该文件，因此不制造一个无效源码链接。
原始 `Source/v2ray_bin-main/` 是对照/二进制来源快照，不是当前插件运行目录；对照范围和包内 Xray 实验分别见 05、06。

## 7. 分发二进制与测试入口的定位规则

二进制不在本章假造函数索引。按 [binaries.list](../../shadowsocks/ss/binaries.list) 找名称，按 [binary-manifest.json](../../tools/binary-manifest.json) 找真实来源和哈希：

| 类别 | 清单中的名称 | 章 |
| --- | --- | --- |
| 代理核心/客户端 | `xray`、`ss-redir`、`ss-local`、`ss-tunnel`、`rss-redir`、`rss-local`、`naive`、`hysteria`、`anytls`、`trojan-go` | 02、04、05、06 |
| 传输插件 | `obfs-local` | 02 |
| DNS 组件 | `cdns`、`chinadns`、`chinadns-ng`、`chinadns1`、`dns2socks`、`dnsmasq`、`https_dns_proxy`、`smartdns` | 03 |
| 其他工具 | `base64_encode`、`haveged`、`httping`、`jq`、`koolbox`、`resolveip` | 01、03、04 |

“在清单内”只代表分发；例如当前 Trojan-Go 节点调用修改版 Xray，不能由 `trojan-go` 文件名直接推出主链调用独立程序。
恢复、更新、UI、路由、DNS、UDP、协议、包构建的测试文件对应关系集中在 [04 测试地图](04-operations-and-verification.md#13-测试地图与每种证据的范围)。
真实核心实验环境、命令、样本与结论以 [06](06-xray-binary-evidence.md) 为准。

## 8. `ssconfig.sh` 全部 119 个函数定义

下表按定义顺序排列，链接直接落到函数首行。它是定义索引，不是调用顺序；真正生命周期从 `apply_ss()` 和末尾 ACTION 分派追踪。

### 8.1 初始化、快照、清理与 DNS

| 函数 / 定义位置 | 定位用途 | 章 |
| --- | --- | --- |
| [initialize_runtime](../../shadowsocks/ss/ssconfig.sh#L31) | 快照导入后的派生值与协议能力归一化 | 01、02 |
| [validate_ssh_port](../../shadowsocks/ss/ssconfig.sh#L232) | SSH 目的端口格式 | 03 |
| [normalize_ssh_bypass](../../shadowsocks/ss/ssconfig.sh#L238) | SSH 绕行开关/端口归一化 | 03 |
| [get_lan_cidr](../../shadowsocks/ss/ssconfig.sh#L247) | LAN 网段计算 | 03 |
| [get_wan0_cidr](../../shadowsocks/ss/ssconfig.sh#L257) | WAN 网段计算 | 03 |
| [get_server_resolver](../../shadowsocks/ss/ssconfig.sh#L271) | 节点 bootstrap DNS 选择 | 03 |
| [ss_clear_consumed_apply_record](../../shadowsocks/ss/ssconfig.sh#L296) | 仅清理属于本次请求的应用记录 | 01 |
| [set_lock](../../shadowsocks/ss/ssconfig.sh#L309) | 锁、过期请求检查、迁移、冻结输入 | 01 |
| [unset_lock](../../shadowsocks/ss/ssconfig.sh#L360) | 生命周期解锁包装 | 01 |
| [close_in_five](../../shadowsocks/ss/ssconfig.sh#L364) | 失败倒计时与关闭退出 | 01 |
| [restore_conf](../../shadowsocks/ss/ssconfig.sh#L390) | 清除插件 DNS 配置和临时计划 | 01、03 |
| [kill_process](../../shadowsocks/ss/ssconfig.sh#L405) | 核心/辅助进程清理和 owner 复位 | 01、02 |
| [is_retired_haproxy_node](../../shadowsocks/ss/ssconfig.sh#L513) | 退役 HAProxy 节点识别 | 02、05 |
| [is_retired_xray_aggregate_node](../../shadowsocks/ss/ssconfig.sh#L527) | 退役 Xray 聚合节点识别 | 02、05 |
| [resolv_server_ip](../../shadowsocks/ss/ssconfig.sh#L533) | 普通节点地址 bootstrap 与记录 | 03 |
| [ss_arg](../../shadowsocks/ss/ssconfig.sh#L554) | 保留的 SS 插件参数辅助定义 | 02 |
| [create_ss_json](../../shadowsocks/ss/ssconfig.sh#L565) | SS/SSR 配置生成包装 | 02 |
| [get_type_name](../../shadowsocks/ss/ssconfig.sh#L573) | 节点类型显示名 | 01、02 |
| [get_dns_name](../../shadowsocks/ss/ssconfig.sh#L596) | DNS 类型显示名 | 03 |
| [start_sslocal](../../shadowsocks/ss/ssconfig.sh#L635) | 主链 DNS 所用 SS/SSR SOCKS | 02、03 |
| [ss_dns_normalize_mode](../../shadowsocks/ss/ssconfig.sh#L661) | 按协议能力归一 DNS 模式 | 03 |
| [ss_dns_launch](../../shadowsocks/ss/ssconfig.sh#L680) | DNS 进程启动与所属监听检查 | 03 |
| [start_dns](../../shadowsocks/ss/ssconfig.sh#L693) | 国外 DNS 分支启动 | 03 |
| [detect_domain](../../shadowsocks/ss/ssconfig.sh#L749) | 域名格式辅助 | 03 |
| [create_dnsmasq_conf](../../shadowsocks/ss/ssconfig.sh#L753) | 模式、名单、节点与冻结 plan 生成 | 03 |
| [start_haveged](../../shadowsocks/ss/ssconfig.sh#L996) | 熵服务启动辅助 | 02 |
| [auto_start](../../shadowsocks/ss/ssconfig.sh#L1001) | NAT/WAN Hook 维护 | 01、04 |
| [start_ss_redir](../../shadowsocks/ss/ssconfig.sh#L1038) | SS/SSR 透明入口启动 | 02 |

### 8.2 Xray、Naive、HY2 配置与各核心启动

| 函数 / 定义位置 | 定位用途 | 章 |
| --- | --- | --- |
| [get_function_switch](../../shadowsocks/ss/ssconfig.sh#L1086) | 字符串开关转 JSON 布尔值辅助 | 02 |
| [resolve_node_ip4json](../../shadowsocks/ss/ssconfig.sh#L1097) | 自定义 JSON 首出站节点解析/绕行 | 02、03 |
| [xray_in_redir](../../shadowsocks/ss/ssconfig.sh#L1123) | TCP dokodemo-door/REDIRECT 入站 | 02、03 |
| [xray_in_tproxy](../../shadowsocks/ss/ssconfig.sh#L1129) | UDP dokodemo-door/TPROXY 入站 | 02、03 |
| [ss_xray_memlimit](../../shadowsocks/ss/ssconfig.sh#L1133) | 按物理内存选择 GOMEMLIMIT | 02、05 |
| [create_v2ray_json](../../shadowsocks/ss/ssconfig.sh#L1146) | 手动/自定义 Xray 主配置 | 02、05、06 |
| [create_trojan_json](../../shadowsocks/ss/ssconfig.sh#L1283) | Trojan 配置入口 | 02 |
| [create_trojango_json](../../shadowsocks/ss/ssconfig.sh#L1293) | 修改版 Xray Trojan-Go 配置入口 | 02、05 |
| [create_naive_json](../../shadowsocks/ss/ssconfig.sh#L1302) | Naive 运行配置入口 | 02 |
| [create_ss2022_json](../../shadowsocks/ss/ssconfig.sh#L1313) | Xray SS2022 配置入口 | 02 |
| [hy2_validate_switch](../../shadowsocks/ss/ssconfig.sh#L1323) | HY2 布尔开关 | 02 |
| [hy2_validate_ipv4](../../shadowsocks/ss/ssconfig.sh#L1330) | HY2 IPv4 输入 | 02 |
| [hy2_validate_server_host](../../shadowsocks/ss/ssconfig.sh#L1339) | HY2 域名/IP/端点 | 02 |
| [hy2_validate_port_spec](../../shadowsocks/ss/ssconfig.sh#L1410) | HY2 端口及范围表达式 | 02 |
| [hy2_core_version](../../shadowsocks/ss/ssconfig.sh#L1437) | 包内 HY2 版本读取 | 02 |
| [hy2_validate_global_json](../../shadowsocks/ss/ssconfig.sh#L1441) | HY2 扩展 JSON 可接受结构 | 02 |
| [hy2_normalize_cc_json](../../shadowsocks/ss/ssconfig.sh#L1504) | 拥塞控制 JSON 归一化 | 02 |
| [hy2_validate_cc_mode_json](../../shadowsocks/ss/ssconfig.sh#L1540) | 拥塞模式与 JSON 一致性 | 02 |
| [hy2_validate_final_json](../../shadowsocks/ss/ssconfig.sh#L1564) | 最终 HY2 JSON 校验 | 02 |
| [hy2_prepare_current_profile](../../shadowsocks/ss/ssconfig.sh#L1593) | 本次 HY2 节点 profile | 01、02 |
| [create_hy2_json](../../shadowsocks/ss/ssconfig.sh#L1610) | HY2 最终配置生成 | 02 |
| [start_xray_core](../../shadowsocks/ss/ssconfig.sh#L1734) | 普通 Xray/Trojan/SS2022 启动分派 | 02 |
| [xray_wait_ready](../../shadowsocks/ss/ssconfig.sh#L1744) | 按 DNS/UDP 模式决定所属监听门槛 | 01、02 |
| [ss_start_optional_socks](../../shadowsocks/ss/ssconfig.sh#L1758) | 在同核心配置中附加可选探针 SOCKS | 02、04 |
| [ss_publish_exit_owner](../../shadowsocks/ss/ssconfig.sh#L1797) | 发布本代际出口探针 owner | 04 |
| [start_xray](../../shadowsocks/ss/ssconfig.sh#L1809) | 普通/自定义 Xray 启动 | 02 |
| [start_trojan](../../shadowsocks/ss/ssconfig.sh#L1829) | Xray Trojan 启动 | 02 |
| [start_trojango](../../shadowsocks/ss/ssconfig.sh#L1845) | 修改版 Xray Trojan-Go 启动 | 02、05 |
| [start_naiveproxy](../../shadowsocks/ss/ssconfig.sh#L1862) | Naive 启动及可选 SOCKS | 02 |
| [hy2_spawn](../../shadowsocks/ss/ssconfig.sh#L1876) | HY2 启动参数/环境包装 | 02 |
| [start_hy2](../../shadowsocks/ss/ssconfig.sh#L1886) | HY2 进程与就绪确认 | 02 |
| [start_anytls](../../shadowsocks/ss/ssconfig.sh#L1896) | AnyTLS overlay 启动 | 02 |
| [start_ss2022](../../shadowsocks/ss/ssconfig.sh#L1910) | Xray SS2022 启动 | 02 |

### 8.3 cron、透明 UDP、ACL 与 DNS 劫持

| 函数 / 定义位置 | 定位用途 | 章 |
| --- | --- | --- |
| [write_cron_job](../../shadowsocks/ss/ssconfig.sh#L1926) | 规则更新、UDP、出口 IP 定时任务 | 04 |
| [kill_cron_job](../../shadowsocks/ss/ssconfig.sh#L1943) | 上述定时任务清理 | 04 |
| [load_tproxy](../../shadowsocks/ss/ssconfig.sh#L1955) | 模块尝试与实际 TPROXY target 探测 | 03 |
| [udp_route_rule](../../shadowsocks/ss/ssconfig.sh#L1984) | RPDB 规则分类包装 | 03 |
| [delete_udp_route_rules](../../shadowsocks/ss/ssconfig.sh#L1988) | 删除可归属插件的策略规则 | 03 |
| [clear_udp_route](../../shadowsocks/ss/ssconfig.sh#L2008) | 清理插件 UDP 策略路由 | 03 |
| [udp_conflicting_rules](../../shadowsocks/ss/ssconfig.sh#L2016) | 查找与 UDP 策略冲突的规则 | 03 |
| [setup_udp_route](../../shadowsocks/ss/ssconfig.sh#L2022) | mark 7 / table 310 建立与核验 | 03 |
| [save_udp_rules](../../shadowsocks/ss/ssconfig.sh#L2060) | 保存预期 UDP 规则视图 | 03 |
| [udp_iptables](../../shadowsocks/ss/ssconfig.sh#L2072) | mangle 命令失败跟踪 | 03 |
| [clear_udp_rules](../../shadowsocks/ss/ssconfig.sh#L2078) | 清透明 UDP 链与入口 | 03 |
| [flush_nat](../../shadowsocks/ss/ssconfig.sh#L2093) | 主规则清理，可保留 chnroute | 01、03 |
| [apply_ipv6_leak_guard](../../shadowsocks/ss/ssconfig.sh#L2178) | 有限 IPv6 防泄漏规则 | 03 |
| [validate_game_ports](../../shadowsocks/ss/ssconfig.sh#L2209) | Game 端口表达式校验 | 03 |
| [count_game_ports](../../shadowsocks/ss/ssconfig.sh#L2243) | multiport 槽位计数 | 03 |
| [clear_forward_guard](../../shadowsocks/ss/ssconfig.sh#L2258) | FORWARD 守卫清理 | 03 |
| [forward_guard_rule](../../shadowsocks/ss/ssconfig.sh#L2270) | 守卫规则调用包装 | 03 |
| [forward_guard_reject](../../shadowsocks/ss/ssconfig.sh#L2275) | 按协议形成 REJECT | 03 |
| [forward_guard_dispatch](../../shadowsocks/ss/ssconfig.sh#L2283) | 按模式分派守卫链 | 03 |
| [apply_forward_guard](../../shadowsocks/ss/ssconfig.sh#L2298) | 按 ACL/模式安装守卫 | 03 |
| [clean_legacy_dns_force](../../shadowsocks/ss/ssconfig.sh#L2369) | 旧 DNS 强制规则兼容清理 | 03、04 |
| [create_ipset](../../shadowsocks/ss/ssconfig.sh#L2385) | 基础集合和 chnroute 内容 | 03 |
| [add_white_black_ip](../../shadowsocks/ss/ssconfig.sh#L2407) | 手工 IP/域名名单及预热 | 03 |
| [get_action_chain](../../shadowsocks/ss/ssconfig.sh#L2456) | 模式到动作链映射 | 03 |
| [get_mode_name](../../shadowsocks/ss/ssconfig.sh#L2479) | 模式显示名称 | 01、03 |
| [factor](../../shadowsocks/ss/ssconfig.sh#L2502) | 条件参数拼装辅助 | 03 |
| [get_jump_mode](../../shadowsocks/ss/ssconfig.sh#L2510) | ACL 跳转目标选择 | 03 |
| [nat_iptables](../../shadowsocks/ss/ssconfig.sh#L2521) | NAT 命令失败跟踪 | 03 |
| [lan_acess_control](../../shadowsocks/ss/ssconfig.sh#L2527) | LAN ACL 规则生成，名称保留源码拼写 | 03 |
| [write_udp_runtime_state](../../shadowsocks/ss/ssconfig.sh#L2616) | 发布 UDP 档位/降级并启动检查 | 01、03 |
| [apply_nat_rules](../../shadowsocks/ss/ssconfig.sh#L2674) | 主 TCP/UDP 透明规则下发 | 03 |
| [clear_dns_hijack](../../shadowsocks/ss/ssconfig.sh#L2895) | 清理插件 DNS 接管对象 | 03 |
| [dns_hijack_control](../../shadowsocks/ss/ssconfig.sh#L2911) | DNS 劫持命令/失败状态包装 | 03 |
| [dns_hijack_verify](../../shadowsocks/ss/ssconfig.sh#L2927) | 读回验收 DNS 链和挂接 | 03 |
| [dns_hijack_default](../../shadowsocks/ss/ssconfig.sh#L2948) | 默认 UDP/53 接管链 | 03 |
| [write_dns_runtime_state](../../shadowsocks/ss/ssconfig.sh#L2959) | DNS 接管与 fastlookup 状态发布 | 01、03 |
| [chromecast](../../shadowsocks/ss/ssconfig.sh#L2983) | 历史命名的 DNS 劫持事务入口 | 03 |

### 8.4 运行编排、扩展与调试

| 函数 / 定义位置 | 定位用途 | 章 |
| --- | --- | --- |
| [restart_dnsmasq](../../shadowsocks/ss/ssconfig.sh#L3015) | 固件服务重载调用 | 01、03 |
| [load_module](../../shadowsocks/ss/ssconfig.sh#L3021) | xt_set 模块准备 | 03 |
| [write_numbers](../../shadowsocks/ss/ssconfig.sh#L3031) | 规则数量和版本 NVRAM 统计缓存 | 04 |
| [set_ulimit](../../shadowsocks/ss/ssconfig.sh#L3054) | 启动前资源上限 | 01、02 |
| [remove_ss_reboot_job](../../shadowsocks/ss/ssconfig.sh#L3059) | 定时重启任务清理 | 04 |
| [set_ss_reboot_job](../../shadowsocks/ss/ssconfig.sh#L3067) | 当前配置的定时重启任务 | 04 |
| [remove_ss_trigger_job](../../shadowsocks/ss/ssconfig.sh#L3099) | 节点 IP 变化任务清理 | 04 |
| [set_ss_trigger_job](../../shadowsocks/ss/ssconfig.sh#L3107) | 节点 IP 变化检查计划 | 04 |
| [load_nat](../../shadowsocks/ss/ssconfig.sh#L3121) | 固件 NAT 就绪后预热/装规则/DNS 劫持 | 01、03 |
| [ss_post_start](../../shadowsocks/ss/ssconfig.sh#L3143) | 顺序执行用户 P* start | 01 |
| [ss_pre_stop](../../shadowsocks/ss/ssconfig.sh#L3157) | 逆序执行用户 P* stop | 01 |
| [detect](../../shadowsocks/ss/ssconfig.sh#L3171) | JFFS/固件环境及 DHCP DNS 处理 | 01、03 |
| [mount_dnsmasq](../../shadowsocks/ss/ssconfig.sh#L3193) | fastlookup 配置预检与 bind mount | 03 |
| [umount_dnsmasq](../../shadowsocks/ss/ssconfig.sh#L3203) | fastlookup 挂载撤销 | 03 |
| [mount_dnsmasq_now](../../shadowsocks/ss/ssconfig.sh#L3214) | 按开关协调 dnsmasq 挂载状态 | 01、03 |
| [umount_dnsmasq_now](../../shadowsocks/ss/ssconfig.sh#L3250) | 停止/恢复时协调卸载 | 01、03 |
| [ss_stage_begin](../../shadowsocks/ss/ssconfig.sh#L3270) | 初始化单调阶段计时 | 01 |
| [ss_stage_elapsed](../../shadowsocks/ss/ssconfig.sh#L3277) | 阶段/累计耗时日志 | 01 |
| [disable_ss](../../shadowsocks/ss/ssconfig.sh#L3285) | 主服务完整停止顺序 | 01 |
| [apply_ss](../../shadowsocks/ss/ssconfig.sh#L3321) | 主服务完整应用顺序 | 01、02、03 |
| [get_status](../../shadowsocks/ss/ssconfig.sh#L3452) | 保留的调试状态输出函数 | 01、04 |

末尾的 [ACTION 分派](../../shadowsocks/ss/ssconfig.sh#L3484) 不是函数定义，负责把 start/stop/restart/flush_nat 和默认 Hook 入口送入上述链路。

## 9. 主 UI 核心函数目录

`Main_Ss_Content.asp` 当前有 158 个顶层 `function` 定义。下表选择控制链核心入口及其相邻帮助函数分组，避免把字段格式辅助全部再列一遍。
表内链接均指向实际函数定义；完整字段/并发说明见 01，协议能力见 02、05、06。

| 任务 | 入口与关键帮助函数 | 输入 → 输出 / 去向 |
| --- | --- | --- |
| 初始化 | [mount_node_dialog](../../shadowsocks/webs/Main_Ss_Content.asp#L107)、[init](../../shadowsocks/webs/Main_Ss_Content.asp#L115)、[detect](../../shadowsocks/webs/Main_Ss_Content.asp#L141) | 固件环境、初始 DBus → 主页面与轮询 |
| 电源开关 | [serviceSwitchChanged](../../shadowsocks/webs/Main_Ss_Content.asp#L174) | 开关草稿 → 立即停用或字段检查 |
| 无节点引导 | [pop_node_add](../../shadowsocks/webs/Main_Ss_Content.asp#L196) | 节点是否为空 → 添加/恢复提示 |
| 提交差异/快照 | [configurationDelta](../../shadowsocks/webs/Main_Ss_Content.asp#L253)、[configurationApplyRecord](../../shadowsocks/webs/Main_Ss_Content.asp#L264) | 已确认缓存 + 意图 → 增量与完整应用记录 |
| 写队列 | [drainSsWrites](../../shadowsocks/webs/Main_Ss_Content.asp#L290)、[queueSsWrite](../../shadowsocks/webs/Main_Ss_Content.asp#L300)、[ssWriteAjax](../../shadowsocks/webs/Main_Ss_Content.asp#L306) | 待写项 → 串行 AJAX、epoch 和回调释放 |
| 草稿合并 | [captureMainNodeForm](../../shadowsocks/webs/Main_Ss_Content.asp#L326)、[mergeSavedMainNode](../../shadowsocks/webs/Main_Ss_Content.asp#L337)、[cacheSavedNodeSettings](../../shadowsocks/webs/Main_Ss_Content.asp#L391) | 当前草稿/基线/确认写入 → 保留脏字段的新表单 |
| HY2 节点字段 | [hy2NodeSettings](../../shadowsocks/webs/Main_Ss_Content.asp#L357)、[writeHy2NodeSettings](../../shadowsocks/webs/Main_Ss_Content.asp#L375)、[clearHy2NodeSettings](../../shadowsocks/webs/Main_Ss_Content.asp#L384) | 节点 ID 与专有值 → 后缀配置键 |
| HY2 校验/载入 | [isValidHy2GlobalObject](../../shadowsocks/webs/Main_Ss_Content.asp#L425)、[validateHy2Endpoint](../../shadowsocks/webs/Main_Ss_Content.asp#L577)、[validateHy2GlobalJson](../../shadowsocks/webs/Main_Ss_Content.asp#L612)、[loadHy2NodeForm](../../shadowsocks/webs/Main_Ss_Content.asp#L745) | 字段/JSON → 校验结果与节点表单 |
| Xray 能力 | [xrayCapabilityError](../../shadowsocks/webs/Main_Ss_Content.asp#L819)、[updateXrayCapabilities](../../shadowsocks/webs/Main_Ss_Content.asp#L825) | 协议/传输/安全/Fragment → 现有前端约束 |
| Xray 读写 | [readXrayForm](../../shadowsocks/webs/Main_Ss_Content.asp#L844)、[writeXrayForm](../../shadowsocks/webs/Main_Ss_Content.asp#L896) | 主表单或节点弹窗 → 统一协议字段 |
| 主保存 | [resolveApplyTitle](../../shadowsocks/webs/Main_Ss_Content.asp#L903)、[save](../../shadowsocks/webs/Main_Ss_Content.asp#L933) | 当前节点、全局、名单、ACL → 校验后本次完整意图 |
| 提交与确认 | [submit_ss_configuration](../../shadowsocks/webs/Main_Ss_Content.asp#L1099)、[push_data](../../shadowsocks/webs/Main_Ss_Content.asp#L1111) | 意图 → 暂停轮询、typed 日志、POST、确认合并 |
| 表单同步 | [decode_show](../../shadowsocks/webs/Main_Ss_Content.asp#L1171)、[update_ss_ui](../../shadowsocks/webs/Main_Ss_Content.asp#L1183) | 保存值 → 解码和页面字段 |
| 运行态读取 | [refresh_udp_runtime](../../shadowsocks/webs/Main_Ss_Content.asp#L1220) | `/dbconf?p=ss_runtime` → UDP/DNS/IP 显示 |
| 出口 IP | [resetExitAddresses](../../shadowsocks/webs/Main_Ss_Content.asp#L1242)、[showExitAddresses](../../shadowsocks/webs/Main_Ss_Content.asp#L1251) | generation/report → 隐藏、等待、地址或不可用 |
| 徽标与计数 | [statusChip](../../shadowsocks/webs/Main_Ss_Content.asp#L1283)、[statusMetric](../../shadowsocks/webs/Main_Ss_Content.asp#L1287)、[runtimePacketCount](../../shadowsocks/webs/Main_Ss_Content.asp#L1294) | 状态/数字 → 转义后的显示片段 |
| UDP/DNS 状态 | [update_udp_indicator](../../shadowsocks/webs/Main_Ss_Content.asp#L1311)、[update_dns_indicator](../../shadowsocks/webs/Main_Ss_Content.asp#L1348) | 实际档位/降级/查询结果 → 组合徽标 |
| 退役与编辑类型 | [is_retired_koolgame_node](../../shadowsocks/webs/Main_Ss_Content.asp#L1367)、[block_retired_koolgame_node](../../shadowsocks/webs/Main_Ss_Content.asp#L1374)、[valid_node_editor_type](../../shadowsocks/webs/Main_Ss_Content.asp#L1380) | 节点身份/入口类型 → 拒绝或允许 |
| Game/SSH 校验 | [game_port_syntax_ok](../../shadowsocks/webs/Main_Ss_Content.asp#L1407)、[check_game_port_input](../../shadowsocks/webs/Main_Ss_Content.asp#L1421)、[check_ssh_port_input](../../shadowsocks/webs/Main_Ss_Content.asp#L1434) | 端口表达式 → 可提交性和字段提示 |
| 协议可见性 | [apply_game_mode_limit](../../shadowsocks/webs/Main_Ss_Content.asp#L1473)、[apply_hy2_udp_limit](../../shadowsocks/webs/Main_Ss_Content.asp#L1507)、[verifyFields](../../shadowsocks/webs/Main_Ss_Content.asp#L1551) | 选中协议/模式 → 控件可用性与提示 |
| 密码显示 | [setSecretVisibility](../../shadowsocks/webs/Main_Ss_Content.asp#L1537)、[maskAccountSecrets](../../shadowsocks/webs/Main_Ss_Content.asp#L1544)、[maskEditorSecrets](../../shadowsocks/webs/Main_Ss_Content.asp#L2258) | 显示按钮/切换事件 → 掩码或显式显示 |
| 附加设置布局 | [align_fastlookup_control](../../shadowsocks/webs/Main_Ss_Content.asp#L1880)、[update_visibility](../../shadowsocks/webs/Main_Ss_Content.asp#L1895) | 选择/页面状态 → 可见行与布局 |
| 节点选中/加载 | [ssconf_node2obj](../../shadowsocks/webs/Main_Ss_Content.asp#L1936)、[ss_node_sel](../../shadowsocks/webs/Main_Ss_Content.asp#L2052)、[getAllConfigs](../../shadowsocks/webs/Main_Ss_Content.asp#L2081)、[loadBasicOptions](../../shadowsocks/webs/Main_Ss_Content.asp#L2158) | 后缀配置 → 节点集合/当前表单 |
| 节点编辑会话 | [beginNodeEditor](../../shadowsocks/webs/Main_Ss_Content.asp#L2264)、[setNodeEditorState](../../shadowsocks/webs/Main_Ss_Content.asp#L2270)、[nodeSaveError](../../shadowsocks/webs/Main_Ss_Content.asp#L2277) | 会话 ID、请求状态 → 忙碌/错误/旧回调隔离 |
| 新增节点 | [Add_profile](../../shadowsocks/webs/Main_Ss_Content.asp#L2281)、[add_ss_node_conf](../../shadowsocks/webs/Main_Ss_Content.asp#L2618) | 新建窗口草稿 → 节点写入 |
| 取消/协议切页 | [cancel_add_rule](../../shadowsocks/webs/Main_Ss_Content.asp#L2337)、[tabclickhandler](../../shadowsocks/webs/Main_Ss_Content.asp#L2347) | 编辑器状态/协议 → 关闭或对应字段集 |
| 列表刷新/转义 | [refresh_table](../../shadowsocks/webs/Main_Ss_Content.asp#L2711)、[tableText](../../shadowsocks/webs/Main_Ss_Content.asp#L2726)、[refresh_html](../../shadowsocks/webs/Main_Ss_Content.asp#L2746) | 有效 epoch 的配置读取 → 转义节点表 |
| 应用/删除/编辑 | [apply_this_ss_node](../../shadowsocks/webs/Main_Ss_Content.asp#L2782)、[remove_conf_table](../../shadowsocks/webs/Main_Ss_Content.asp#L2853)、[edit_conf_table](../../shadowsocks/webs/Main_Ss_Content.asp#L2882)、[edit_ss_node_conf](../../shadowsocks/webs/Main_Ss_Content.asp#L2972) | 目标节点 → 主应用、删键或确认保存 |
| 工具验证 | [validRestartHours](../../shadowsocks/webs/Main_Ss_Content.asp#L3051)、[validToolSettings](../../shadowsocks/webs/Main_Ss_Content.asp#L3060) | 重启等输入 → 可提交性 |
| 工具请求 | [submitToolAction](../../shadowsocks/webs/Main_Ss_Content.asp#L3098) | 操作组、按钮、动作、字段 → 队列提交与专用标题 |
| 备份恢复/清空 | [download_SS_node](../../shadowsocks/webs/Main_Ss_Content.asp#L3087)、[upload_ss_backup](../../shadowsocks/webs/Main_Ss_Content.asp#L3120)、[upload_ok](../../shadowsocks/webs/Main_Ss_Content.asp#L3142)、[restore_ss_conf](../../shadowsocks/webs/Main_Ss_Content.asp#L3152)、[remove_SS_node](../../shadowsocks/webs/Main_Ss_Content.asp#L3160) | 文件/确认 → 固件下载上传或维护脚本 |
| 节点测试 | [nodeTestState](../../shadowsocks/webs/Main_Ss_Content.asp#L3170)、[pollNodeTest](../../shadowsocks/webs/Main_Ss_Content.asp#L3176)、[submitNodeTest](../../shadowsocks/webs/Main_Ss_Content.asp#L3207) | 节点与 token → 本轮测试/清除反馈 |
| 规则/整包版本 | [updatelist](../../shadowsocks/webs/Main_Ss_Content.asp#L3233)、[ssPackageVersion](../../shadowsocks/webs/Main_Ss_Content.asp#L3255)、[ssComparePackageVersion](../../shadowsocks/webs/Main_Ss_Content.asp#L3259)、[checkSsPackageUpdate](../../shadowsocks/webs/Main_Ss_Content.asp#L3264) | 更新选项、仓库版本、Release → 规则动作或离线包链接 |
| 连接状态 | [setStatusPower](../../shadowsocks/webs/Main_Ss_Content.asp#L3318)、[connectionReading](../../shadowsocks/webs/Main_Ss_Content.asp#L3332)、[get_ss_status_data](../../shadowsocks/webs/Main_Ss_Content.asp#L3349) | enable、固件检测文本 → 延迟/时间/失败及下一轮 |
| 主页签 | [markSettingsTab](../../shadowsocks/webs/Main_Ss_Content.asp#L3386)、[selectSettingsTab](../../shadowsocks/webs/Main_Ss_Content.asp#L3396)、[toggle_func](../../shadowsocks/webs/Main_Ss_Content.asp#L3438) | 点击/键盘 → 当前面板、焦点、读者取消 |
| 日志读者 | [cancelLogRead](../../shadowsocks/webs/Main_Ss_Content.asp#L3468)、[updateLogText](../../shadowsocks/webs/Main_Ss_Content.asp#L3477)、[parseApplyStream](../../shadowsocks/webs/Main_Ss_Content.asp#L3490)、[startApplyLog](../../shadowsocks/webs/Main_Ss_Content.asp#L3509) | typed/legacy 输出 → 本请求日志、退出码、滚动/重试 |
| ACL 读取与新增 | [getACLConfigs](../../shadowsocks/webs/Main_Ss_Content.asp#L3640)、[addTr](../../shadowsocks/webs/Main_Ss_Content.asp#L3676) | 稀疏规则/新增 IP → 行集合或增量写入 |
| ACL 删除/草稿 | [delTr](../../shadowsocks/webs/Main_Ss_Content.asp#L3721)、[refresh_acl_table](../../shadowsocks/webs/Main_Ss_Content.asp#L3746)、[refresh_acl_html](../../shadowsocks/webs/Main_Ss_Content.asp#L3813) | 目标行/刷新结果 → 删键或保留脏字段重绘 |
| ACL 端口/客户端 | [updateAclPort](../../shadowsocks/webs/Main_Ss_Content.asp#L3787)、[set_default_port](../../shadowsocks/webs/Main_Ss_Content.asp#L3802)、[setClientIP](../../shadowsocks/webs/Main_Ss_Content.asp#L3912) | 模式/客户端选择 → 端口状态和新规则输入 |
| 诊断窗口 | [close_proc_status](../../shadowsocks/webs/Main_Ss_Content.asp#L3940)、[get_proc_status](../../shadowsocks/webs/Main_Ss_Content.asp#L3948) | token/开关窗口 → 本次报告与取消旧响应 |
| 核心更新 | [ss_binary_update](../../shadowsocks/webs/Main_Ss_Content.asp#L4010) | 核心编号与确认 → 专用更新动作 |
| 重启计划 | [status_onchange](../../shadowsocks/webs/Main_Ss_Content.asp#L4026)、[inter_pre_onchange](../../shadowsocks/webs/Main_Ss_Content.asp#L4103)、[set_cron](../../shadowsocks/webs/Main_Ss_Content.asp#L4130) | 计划类别/时间 → 字段可见性和维护动作 |

## 10. 常见问题的最短定位路径

| 现象 / 任务 | 先看 | 再看 |
| --- | --- | --- |
| 保存后表单回退或节点弹窗被错误关闭 | UI `ssWriteAjax`、`mergeSavedMainNode`、编辑会话 | 01 的请求/草稿边界 |
| 日志串台、上次操作结果混入 | `ss_config.sh`、UI `startApplyLog` | 01 的 ID/长度/归档路径 |
| 开启后立刻关闭 | `apply_ss`、对应 `create_*` / `start_*`、`close_in_five` | 02 的协议输入和就绪门槛 |
| Reality 能解析但连不上 | `ss_xray_config.sh`、Xray 主配置 | 05 的组合约束、06 的真实二进制实验 |
| TCP 能用、UDP/443 不能用 | `xray_in_tproxy`、`apply_nat_rules`、`cru/udp.sh` | 02 的 Vision、03 的候选/守卫、06 的核心证据 |
| 国内外目标走错出口 | `create_dnsmasq_conf`、名单、`lan_acess_control`、`apply_nat_rules` | 03 的完整优先级 |
| 页面出口 IP 不更新 | `ss_publish_exit_owner`、`ss_exit_ip.sh`、`ss_egress_socks.sh` | UI `showExitAddresses` 与 04 代际发布 |
| 更新后只剩某一部分异常 | 对应核心/规则/整包更新入口 | 04 各自事务边界与 05 能力差异 |
| 独立 SOCKS 与主代理状态不一致 | `Main_SsLocal_Content.asp`、`ss_socks5.sh` | 04 的独立进程/端口/锁边界 |
| 重新打包后界面缺样式 | `ss_pack.sh` 资源名单 | `Main_Ss_Content.asp` 的 CSS 依赖、04 的打包差异 |

本章目录只记录源码责任与定位结果；不增加代码路径、不触发维护命令，也不把文件枚举或函数索引视作运行验证。
