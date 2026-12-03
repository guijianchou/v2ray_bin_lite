# 04 运维、分发、诊断与验证链路

> 版本 5.4.1；源码基线 `044ef42191e06298f0afb6458aa7f14e1adcd7ed`。返回[总览](../architecture-5.4.1.md)。本章说明实际调用与失败边界，不执行安装、恢复、更新或打包。

## 1. 运维操作各自的事务边界

| 操作 | 下载/验证阶段 | 服务中断边界 | 失败处理 | 不应误解为 |
|---|---|---|---|---|
| 普通保存应用 | 稳定快照后进入启动编排 | 清旧进程后再生成/验证新配置 | 撤销插件状态并报错 | 新旧核心无缝切换 |
| 核心在线更新 | 下载、MD5、候选版本在停服前完成 | 锁内备份、停服、同文件系统替换 | 恢复旧二进制/缓存，按最新 enable 决定恢复 | 完整配置事务或签名供应链 |
| 规则更新 | 各规则单独下载与 MD5 校验 | 规则已经替换后请求重启 | 下载/校验失败保留该项旧文件；替换及重启错误未统一验收 | 三份规则一次性原子切换 |
| 配置恢复 | 全文件校验在停服前完成 | 锁内记录原配置、停服、清理与导入 | 清除部分导入并恢复原快照 | 固件所有 CGI 与 DBus 写入全局隔离 |
| 离线包安装 | 平台、版本门槛、二进制清单检查 | 用新包停止旧服务后替换文件 | 若停服失败先中止；替换阶段无整包回滚 | A/B 分区安装 |
| 卸载 | 读取清单后停止 | 删除规则、进程、文件与注册 | 没有自动恢复包 | 可撤销的禁用 |
| 路由器重打包 | 检查二进制存在 | 不等同于重启主服务 | 脚本本身生成归档 | 可复现、全面校验的发布构建 |

## 2. 离线安装：包进入系统的路径

主要证据：[install.sh](../../shadowsocks/install.sh#L1)。

### 2.1 预检

1. 从 DBus 读取原状态，加载包内兼容/迁移帮助函数。
2. 要求架构 `armv7l`。
3. 读取 `/tmp/shadowsocks/ss/binaries.list`，逐个确认包内二进制存在。
4. 固件版本必须达到脚本接受的 X7.2 门槛。
5. 在执行停止前完成清单完整性检查，避免明显缺件包先破坏正在工作的旧版本。

这不是对每个 ELF 动态库依赖与真实 CPU 指令集的完整检测。发布前的 Python 构建器提供另一层检查，路由器实机仍是最终兼容性依据。

### 2.2 停止与保留

1. 若安装开始时插件启用，用**新包中的** `ssconfig.sh stop` 停止，允许新清理逻辑处理旧状态。
2. 停止失败就退出，不继续替换主文件。
3. 旧 DNS 强劫持迁移只在满足旧插件状态与钩子证据时拆除可识别的规则。
4. 对已经退役的进程，核对 `/proc/<pid>/exe` 是否位于插件目录，再处理；不按名字任意杀死别处同名程序。
5. 保存 `P*.sh` 后置脚本到临时备份位置。
6. 卸载 fastlookup 的 dnsmasq bind mount 并恢复固件解析器。

安装仍包含替换目录、复制脚本、注册版本等多步写入。断电、磁盘空间不足或复制失败并没有完整旧包自动恢复协议。

### 2.3 文件部署

| 包内来源 | 运行位置/作用 |
|---|---|
| `bin/*` 中列入清单的程序 | `/koolshare/bin/` |
| `ss/` | `/koolshare/ss/`，主编排、规则、版本、定时脚本 |
| `scripts/ss_*` | `/koolshare/scripts/` |
| `install.sh` | 保存为 `ss_install.sh`，供路由器重打包 |
| `uninstall.sh` | 保存为 `uninstall_shadowsocks.sh` |
| `webs/` | `/koolshare/webs/` |
| `res/` | `/koolshare/res/` |
| 保留的 `P*.sh` | 恢复到 postscripts 目录 |

安装会清除 Xray/Naive/Hysteria/AnyTLS 的版本缓存，避免沿用被替换前的显示值。

### 2.4 默认值与迁移

- 未设国内 DNS 时默认 `11`。
- 未设 SS 插件时默认 `0`。
- DNS 劫持保留合法 `0/1`，旧值归一为当前支持的行为。
- UDP 同步未设时默认 `0`；sniffing 未设时默认 `0`。
- SSH 绕行默认关闭，端口默认 `22`。
- 清除旧 UDP 采样基线，避免新规则继承旧计数。
- 删除已退役的 HY2 UDP/日志设置；HY2 独立字段迁移在相关二进制和 base64 工具就位后执行。
- 迁移失败会报告，不能据此声称任意旧 HY2 节点都已经可用。
- 默认 ACL 模式与端口范围按脚本设置；旧 `ws_hd` 归一为 `ws`。
- 写入软件中心标题、版本、首页注册；若安装开始时启用，再请求启动。

## 3. 迁移与所有权：为什么不能按名称全删

主要证据：[ss_migrate.sh](../../shadowsocks/scripts/ss_migrate.sh)。

迁移帮助函数区分“属于插件的旧对象”和“恰巧同名的外部对象”。软链接检查会解析父目录及目标，对悬空链接也做归属判断。已有非插件文件发生名称冲突时保留，而不是覆盖。

| 兼容链接 | 目标 |
|---|---|
| `rss-tunnel` | `rss-local` |
| `base64`、`shuf`、`netstat` | `koolbox` |
| `base64_decode` | `base64_encode` |
| `init.d/S99socks5.sh` | `scripts/ss_socks5.sh` |

需要区分：建立兼容链接不代表在所有固件上运行该工具都没有库依赖。`koolbox` 的 `libptcsrv.so` 问题由调用路径选择和兼容帮助函数规避，不能仅看链接存在。

退役清理按明确字段后缀处理，保留节点身份、分组、需要用于拒绝旧节点的 `ss_lb_port`，以及仍有识别意义的旧传输字段。订阅任务只清理指定 `ssnodeupdate`，不删除路由器全部 cron。

历史在线下载代理偏好迁移到 `ss_basic_update_proxy` 时，先写入并读回确认，再删除旧字段。迁移目标是保留仍有意义的用户意图，同时避免退役入口被旧数据重新激活。

## 4. 卸载链路

主要证据：[uninstall.sh](../../shadowsocks/uninstall.sh#L1)。

1. 读取分发二进制清单。
2. 停止主插件，删除相关定时任务，调用配置清理脚本。
3. 恢复 fastlookup bind mount 前的 dnsmasq。
4. 对退役可执行文件按路径归属处理进程。
5. 清除插件拥有的兼容链接。
6. 删除插件 `ss`、脚本、页面、二进制与资源。
7. 删除 `/jffs/scripts/wan-start`、`nat-start` 等挂接中的插件条目。
8. 删除运行时状态键，包括 UDP 总计数、Game 计数、状态与采样信息。
9. 清除插件日志、缓存、listener owner、采样基线等临时文件。
10. 删除软件中心注册、enable 和版本信息。

这条链不是普通停用。它会清配置和文件，且不会自动生成一个可恢复安装包。本次只读审计，没有执行它。

## 5. 备份、上传、恢复与清空

主要证据：[页面入口](../../shadowsocks/webs/Main_Ss_Content.asp#L3087)、[恢复脚本](../../shadowsocks/scripts/ss_conf_restore.sh#L1)、[清空脚本](../../shadowsocks/scripts/ss_conf_remove.sh#L1)。

### 5.1 备份下载

`download_SS_node()` 跳转 `ss_conf_backup.txt`。仓库未包含生成该响应的固件 CGI，因此这里只能确认下载入口，不能推断文件生成是否原子、服务端过滤是否与恢复器一致。

### 5.2 上传

页面使用 multipart 表单向 `/ssupload.cgi?a=/tmp/ss_conf_backup.txt` 上传，目标为隐藏 iframe。上传回调后才调用恢复脚本。浏览器上传完成不代表配置已导入，更不代表主代理启动成功。

### 5.3 恢复预检

恢复器先在私有临时目录处理文件：

1. 去掉每行末尾的 CR，逐行要求 `key=value` 格式。
2. 检查允许的键名模式，不执行输入文本。
3. 拒绝重复键及代码列出的控制字符范围；并非拒绝所有控制字符，例如制表符不在该拒绝范围内。
4. 跳过无关、派生、版本、测试、Ping、state、runtime、apply、enable 等不应恢复的字段。
5. 至少要有一行可恢复配置。
6. 整个文件通过后才开始停服阶段。

`dbus set "$line"` 使用被引用的单参数，不把备份内容拼成 `eval` 脚本。白名单与值校验仍是行为边界，不能把“备份文本”视作任意 Shell 文件执行。

### 5.4 锁、快照与导入

1. 取得生命周期锁。
2. 最多尝试五次，寻找两次排序后完全一致的 DBus 配置快照。
3. 停止当前代理。
4. 清理受管配置键。
5. 逐项导入。
6. 强制 `enable=0`，执行退役迁移、DNS 劫持归一、SSH 默认值与 HY2 迁移。
7. 写回当前安装版本。
8. 成功后保持关闭，供用户检查再启用。

恢复失败会清除部分导入、还原原快照；必要时按原有状态尝试恢复运行。稳定双读降低并发写入风险，但未让不取该锁的固件 CGI 变成同一个数据库事务。

### 5.5 清空配置

`ss_conf_remove.sh` 是另一条更简单的重置路径：列出 `ss` 前缀配置，按排除规则过滤并删除，重设 enable/version，再停止。删库阶段没有先获取生命周期锁，只有最后调用的 `ssconfig.sh stop` 使用该锁；逐键删除也没有与恢复器相同的失败回滚。UI 确认对话框只确认用户意图，不改变脚本的事务能力。

## 6. 核心在线更新

主要证据：[ss_v2ray_xray.sh](../../shadowsocks/scripts/ss_v2ray_xray.sh#L1)。

### 6.1 支持的对象

| `ss_binary_update` | 更新对象 |
|---|---|
| `2` | Xray |
| `3` | Naive |
| `4` | Hysteria |

AnyTLS 的本项目 overlay 不在这条在线更新链里；不能用上游原版二进制随意替代，否则会丢失本分支 TLS 校验与透明 TCP 适配。

### 6.2 下载与候选验收

下载源为 `cary-sas/v2ray_bin/main/380_armv5/<core>`。使用 `latest.txt`、版本比较、MD5 文件与实际候选二进制版本输出核验。仅当下载前读到的当前版本低于远端版本时进入下载/替换路径；取得安装锁后没有再次比较本地版本，不能把这一步解释为对重叠更新请求的完整版本仲裁。

仅在 `ss_basic_update_proxy=1` 且 `23456` 监听存在时使用 SOCKS 下载；否则走普通 curl 路径。下载参数有连接超时，也使用 `-k`。因此当前机制能检测损坏/不匹配，不能宣称具备签名清单或严格 HTTPS 身份验证的供应链保障。

### 6.3 替换事务

1. 下载到私有临时目录，候选文件完成校验。
2. 取得生命周期锁。
3. 备份当前核心。
4. 重新读取 enable 与当前运行状态；不使用开始下载时的旧状态决定是否重启。
5. 必要时停止主代理。
6. 将候选复制到目标目录同文件系统的 `.new` 临时文件，chmod 后 rename。
7. 刷新版本缓存。
8. 若最新 enable 仍为 1，以 preserve-enable 方式重新启动。

### 6.4 失败与并发

失败 trap 清理部分状态、恢复旧二进制及版本缓存，并依据当前状态决定是否恢复服务。请求键只在仍等于本次请求时移除，避免删掉后来提交的动作。最终日志使用固定结束标记。

这种事务改善了替换失败的恢复，但没有验证每种节点组合在新核心下都兼容。例如官方 allowInsecure 时间门槛、裁剪模块差异、旧字段移除，可能导致“版本可执行，实际配置不可运行”。能力决策见 [05](05-source-xray-capability-review.md)。

## 7. 规则更新

主要证据：[ss_rule_update.sh](../../shadowsocks/scripts/ss_rule_update.sh#L1)。

| 远端版本条目 | 本地数据 | 用途 |
|---|---|---|
| 第 1 项 | `gfwlist.conf` | 域名代理 DNS 与 gfwlist 集 |
| 第 2 项 | `chnroute.txt` | 大陆 IPv4 CIDR |
| 第 4 项 | `cdn.txt` | 国内域名解析选择 |

源为 `qxzg/Actions/master/fancyss_rules`。先读取 `version1`，按本地/远端版本与空 MD5 条件决定下载。每项下载临时文件、比对 MD5，通过后才尝试替换文件及相应版本记录；下载或校验失败保留该项旧文件。

手动 action 2 会请求更新三个规则，自动任务遵循各更新开关。任一项改变后调用 `ssconfig.sh` 重启，使新规则进入运行层。定时任务为选定小时的第 15 分钟。

规则文件替换发生在后续启动锁之前。三个文件并非一个带统一版本号的原子数据集，下载还使用固定 `/tmp` 文件名，没有更新器级别的全程互斥。`mv`、版本行 `sed` 以及随后重启的返回码未统一作为成功门槛，最终动作清理也可能覆盖先前失败状态；因此“更新进程运行完毕”或脚本最终退出 0 不足以证明所有选中项都已正确替换并运行。

`chn.acl` 与 `chnroute.txt` 是不同文件，当前更新器不随这条链更新 `chn.acl`；它们不能被认为永远一致。

当前快照中 `chnroute.txt` 有 3908 条 IPv4 网段，版本记录 `2026-06-03`；`chn.acl` 的 3802 条记录属于另一份数据。国内外判定的完整优先级见 [03](03-dns-firewall-udp.md)。

## 8. 软件包检查更新与在线安装的区别

主要证据：[页面检查更新](../../shadowsocks/webs/Main_Ss_Content.asp#L3265)、[ss_update.sh](../../shadowsocks/scripts/ss_update.sh)。

1. 浏览器请求本分支 `shadowsocks/ss/version`，超时 8 秒。
2. 解析并与本机版本比较。
3. 若仓库版本较新，再请求本分支 GitHub 最新 Release。
4. 要求非 draft、非 prerelease，标签版本高于本地。
5. 检查 asset 已上传、大小大于 0，名称为版本化安装包或 `shadowsocks.tar.gz`。
6. 构造本分支 `guijianchou/v2ray_bin_lite` 的固定仓库下载链接，提示去软件中心离线安装。

这里会显示仓库源码版本与 Release 可下载版本，两者不必同时出现。下载链接不是后台自动执行安装。

`ss_update.sh` 明确拒绝上游整包在线覆盖并返回失败；本分支维护的功能不能被原始整包更新覆盖。规则更新与核心更新仍各自可用。

## 9. 定时任务与节点域名变化

主要证据：[ss_reboot_job.sh](../../shadowsocks/scripts/ss_reboot_job.sh#L20)、[主 cron 编排](../../shadowsocks/ss/ssconfig.sh#L1926)。

### 9.1 定时重启

支持每日、每周、每月、按分钟/小时/天间隔、自定义小时列表。action 1 更新该任务；设为关闭时移除对应 `ss_reboot`。这些 cron 表达式是调度规则，不等于持续健康检查或出现失败才切换节点。

### 9.2 节点 IP 变化触发

action 2 配置 `ss_tri_check`：

1. 检查 live enable 与触发间隔。
2. 读取当前 `/tmp/ss_host.conf` 和节点身份快照。
3. 确认该文件的 host 属于当前节点；自定义 JSON 使用首个支持识别的出站地址。
4. 在生命周期锁外查询 DNS，避免慢解析阻塞 stop/apply。
5. 解析失败保留旧地址，不重启。
6. 当前旧 IP 仍在新答案集合中时不重启，避免轮换顺序造成无谓重启。
7. 非阻塞取得生命周期锁，重新检查锁 inode、配置快照、enable 与原记录。
8. 原子替换地址记录。
9. 策略 1 释放锁后再复核，然后调用仅在启用时应用的 start；另一策略重启 dnsmasq。

脚本中“主脚本解锁会删除锁路径”的历史注释不能覆盖当前 `ss_lifecycle.sh` 的实现；当前共享锁文件的实际行为应以生命周期帮助函数为准。

### 9.3 周期采样

- UDP 状态和出口 IP 各有每 5 分钟任务。
- 页面拉取国内连通性时会以最小 15 秒间隔触发 UDP 状态刷新。
- 核心状态不是由单一高频守护线程连续维护。
- 打开页面时的探测负载与仅后台 cron 时不同，性能比较必须说明页面是否持续打开。

## 10. 国内/国外出口 IP 的完整证据链

主要证据：[ss_exit_ip.sh](../../shadowsocks/scripts/ss_exit_ip.sh#L15)、[ss_egress_socks.sh](../../shadowsocks/scripts/ss_egress_socks.sh#L6)。

### 10.1 公共限制

curl 强制 IPv4、HTTPS，连接超时 3 秒、单次总时限 6 秒、响应最大 16 KiB，要求 HTTP 200。结果再经结构解析和 IPv4 校验。失败写占位 `-`，不继续显示本次未能验证的新地址。

### 10.2 国内栏

优先请求 Bilibili zone 接口 `.data.addr`，失败回退 pconline `.ip`。使用 `--noproxy '*'`，不借用代理环境变量。这个路径展示普通直连请求的出口地址，不调用 IP 地理分类库。

### 10.3 国外栏

1. 读取本次应用生成的 SOCKS ownership 记录。
2. 验证 generation、主核心 PID/starttime、SOCKS PID/starttime、监听所属进程。
3. 通过 `127.0.0.1:<port>` 强制 SOCKS 请求 `https://1.1.1.1/cdn-cgi/trace`。
4. 再请求 `https://www.cloudflare.com/cdn-cgi/trace`。
5. 两次 IPv4 必须一致；两边都有有效 loc 时也须一致。
6. 再次检查 SOCKS 所有者仍存活。

`--noproxy ''` 防止 `NO_PROXY=*` 绕过 SOCKS。使用 `--socks5` 与本地 IPv4 解析，不能写成由 SOCKS 服务器统一解析所有探测域名。代码没有要求国家码必须非 CN。

### 10.4 SS/SSR 临时 SOCKS

普通 SS/SSR 的透明核心不一定已经启动一个可借用的 SOCKS 客户端。此时探针从当前运行 JSON 复制远端协议/凭据到私有工作目录，选择 `40000 + PID % 16000` 起的候选端口，检查最多四个候选，启动自己的 `ss-local` 或 `rss-local`。

simple-obfs 参数由 ownership 文件传入。临时进程关闭时核对 PID/starttime，只终止自己的子进程。它不更改活动节点，也不借用任意同名进程的监听。

### 10.5 并发与过期结果

fd 7 独占探针锁阻止多个 worker 重复采集。国内查询与国外路径并行，采样期间不占生命周期锁。发布时才取 fd 8 生命周期锁并重新读 generation，将两栏连同代际写入一个 `ss_runtime_exit_report`。

旧代际结果不发布。若 worker 期间发生新一代应用，当前 worker 可转去服务新代际，避免新启动因探针锁忙而丢掉刷新。与此相比，UDP 探针目前存在发布代际保护不足的改进空间，详见 [03](03-dns-firewall-udp.md)。

## 11. Ping、HTTPing、Web 测试、诊断与独立 SOCKS

### 11.1 页面连通性

[china.sh](../../shadowsocks/ss/cru/china.sh) 请求百度，[foreign.sh](../../shadowsocks/ss/cru/foreign.sh) 请求 `www.google.com.tw`，通过 HTTPing 返回的 `200 OK` 与耗时形成 NVRAM 状态文本。其路径受路由器当前 DNS/OUTPUT 规则影响，不是每个节点都独立启动一次测试核心。

### 11.2 节点 Ping

[ss_ping.sh](../../shadowsocks/scripts/ss_ping.sh) 对节点服务器地址做 ICMP IPv4 测试，支持单节点与列表、10/20/50 次等分支。结果写到节点 ping 字段。它能说明节点地址的 ICMP 可达性和往返时间，无法证明 UUID、Reality、TLS、VLESS 或 UDP 转发正确。

### 11.3 节点 Web 测试

[ss_webtest.sh](../../shadowsocks/scripts/ss_webtest.sh) 用单独的临时配置、测试核心和 SOCKS 端口检查代理 HTTP 访问，再写回节点测试结果并清理。它不重建 LAN iptables，不经过主透明 TCP/UDP 全链。

尤其自定义 Xray JSON：主运行提取出站后重建插件顶层，而 Web 测试保留原 JSON 顶层并替换入站。因此原 JSON 的 routing/dns/policy 可能影响测试，却没有进入主运行配置。这个差异属于一致性审计项，不能用“节点 Web 测试成功”关闭整个透明链故障调查。

### 11.4 详细诊断

[ss_proc_status.sh](../../shadowsocks/scripts/ss_proc_status.sh#L505) 使用 `SS_DIAG <token>`、`SS_DIAG_END <token>` 或 `SS_DIAG_ERROR <token>` 区分请求。固件通过 `/cmdRet_check.htm` 流式返回；脚本另将报告保存为 `/tmp/ss_proc_status.log`，缓存版末尾带终止标记。

报告覆盖：

- enable、核心、模式、UDP/DNS/SSH/fastlookup 等实际设置。
- 核心和 DNS 进程及版本缓存/实际版本。
- DNS 配置与查询状态。
- NAT/mangle/filter、ipset、ACL、策略规则、本地路由。
- UDP 运行状态、采样与计数。
- conntrack 数量、容量、相关超时。
- Broadcom CTF/FA 的 NVRAM 与模块只读信息。
- Xray VmRSS/VmSize、线程数、GOMEMLIMIT/GOGC。
- `/tmp/v2ray_log.log` 最近 20 行错误。

它是一份采样时的本机快照；不是抓包，不会证明远端已经回复。对外分享报告前应检查是否含节点地址、域名或其他用户配置；本文没有复制实际用户凭据。

### 11.5 清除测试结果是独立操作

[`ss_webtest_remove.sh`](../../shadowsocks/scripts/ss_webtest_remove.sh#L7) 读取本次测试请求 ID，以 fd 7 非阻塞取得 `/tmp/ss-webtest.lock`，与节点 Web 测试互斥。锁忙则写本请求的 `ss_runtime_test_busy` 并退出；获得锁后枚举并删除 `ssconf_basic_webtest_*`，成功写 `ss_runtime_test_done`，删除失败写 `ss_runtime_test_error`。这一前缀同时覆盖成绩及其 profile 基线，不修改节点端点或主代理设置。

[`ss_ping_remove.sh`](../../shadowsocks/scripts/ss_ping_remove.sh#L9) 是另一条保留脚本，按 `ssconf_basic_ping` 前缀枚举后删除 Ping 结果。它没有 Web 测试的同一把锁和请求 token；不能因清除 Web 测试的并发保护存在，就推导所有测试维护脚本都有相同保障。

### 11.6 独立 SOCKS5 后端和主透明代理的边界

[`ss_socks5.sh`](../../shadowsocks/scripts/ss_socks5.sh#L6) 从 `ss_local_*` 配置构造 `ss-local` 命令，启动入口分两类：页面的 `SystemCmd` 进入默认分支；`init.d/S99socks5.sh start` 在 `ss_local_enable=1` 时启动，并把启动日志追加系统日志。前端校验、独立请求 ID 和日志读取见 [01 的独立 SOCKS5 页面](01-ui-control-lifecycle.md#14-独立-socks5-页面)。

主要执行顺序是：

1. 根据 `/var/run/ss_local.pid` 定位旧进程。
2. 核对 PID 为正整数、`/proc/<pid>/comm` 为 `ss-local`，且命令行包含该 pidfile 路径，才发送终止信号。
3. 开启时校验超时和插件选项，然后构造服务器、密码、加密及本地端口参数。
4. 关闭插件时带 `-u`；simple-obfs 分支带插件参数而不加 `-u`；其他插件值拒绝启动。
5. ACL=1 使用 `gfwlist.acl`，ACL=2 使用 `chn.acl`。
6. 以 `/var/run/ss_local.pid` 启动，使用 `ss_wait_core_ready` 验证所属 TCP 监听；失败尝试清理。
7. 页面分支输出本 `submitId` 的 `SS_LOCAL ... OK/ERROR` 和固件结束标记。

监听地址明确为 `0.0.0.0`，不是主链出口探针的 `127.0.0.1` 私有 SOCKS。页面的“密码”用于远端 Shadowsocks，生成命令没有配置额外的本地 SOCKS 认证参数。未指定传输插件时虽然启用了 `-u`，就绪检查只要求 TCP 端口，不验证独立 SOCKS UDP 的端到端能力。

这条脚本仍用 `dbus export` 后 `eval` 导入设置，没有接入主应用的冻结快照或生命周期锁。页面忙碌标志只能约束该页面，不能保证与开机调用、其他页面或主链操作互斥。主 `kill_process()` 只按其 23456 用途筛选 `ss-local`，卸载和清空流程也没有显式调用独立页的 `kill_socks5()`；所以不能从“主代理已停止”推导任意自定义端口的独立 SOCKS 一定已经退出。现场验收应检查其 pidfile 和实际监听。

## 12. 发行包与路由器重打包

主要证据：[build_package.py](../../tools/build_package.py)、[binary-manifest.json](../../tools/binary-manifest.json)、[ss_pack.sh](../../shadowsocks/scripts/ss_pack.sh)。

### 12.1 维护用构建器

`tools/build_package.py` 的三个动作必须区分：

| 动作 | 行为 |
|---|---|
| `verify` | 检查分发二进制与 Source/AnyTLS 锁文件的一致性，不写 manifest、不生成或校验既有 tar 包 |
| `sync` | 按 Source/锁文件同步二进制并更新清单 |
| `build` | 同步、生成 manifest、创建归档与旁车校验文件 |

构建器检查分发名称安全且不重复、来源与目标是普通文件、无未声明额外 bin、ARM ELF32 小端 machine 40、可获得的源 MD5。选版本时先检查 `latest.txt`，再按规则选择版本目录。

`verify` 不执行 `build()` 中对页面、资源、退役文件和 Shell 换行/BOM 的检查，也不比较已存在的 `binary-manifest.json` 内容；这些范围不能由“Verified 25 binaries”这类输出推导。现有归档的成员与内容校验发生在本次 `build` 创建归档之后。

AnyTLS 是特殊项：按 `tools/anytls/build-lock.json` 锁定源码 commit、工具链、overlay 哈希与最终二进制，不被 Source 原版覆盖。

打包阶段拒绝退役路径、软链接、非普通文件、Shell CRLF/BOM，以及位于包目录或 Source 内的输出路径。归档统一 uid/gid、文件权限、USTAR、gzip mtime；生成后重新打开逐成员对比名称/数量/内容 SHA-256。

输出安装 `.tar.gz`、`.sha256`、`.binaries.json`。这些检查提高来源和包结构的可追踪性，但清单明确不声称完成路由器运行验证。

### 12.2 当前分发组件

共 25 个：`anytls`、`base64_encode`、`cdns`、`chinadns`、`chinadns-ng`、`chinadns1`、`dns2socks`、`dnsmasq`、`haveged`、`httping`、`https_dns_proxy`、`hysteria`、`jq`、`koolbox`、`naive`、`obfs-local`、`resolveip`、`rss-local`、`rss-redir`、`smartdns`、`ss-local`、`ss-redir`、`ss-tunnel`、`trojan-go`、`xray`。

清单包含某个二进制不代表主链一定选用它。例如当前 Trojan-Go 节点由修改版 Xray 承担，遗留独立文件的分发、引用与可删性要单独核对，不能按名称就下结论。

### 12.3 路由器 `ss_pack.sh`

它检查已安装清单，复制运行系统内的脚本/二进制/页面/资源及 `ss` 目录，删除生成 JSON，再调用 tar。来源是已安装状态，可能混入已在线更新的核心或规则，与工作区可复现构建来源不同。

当前已确认的遗漏：主页面第 18 行依赖 `/res/ss-tables.css`，重打包资源复制列表只有 `shadowsocks.css` 等，未包含该 CSS。本地构建器打包整个受管资源目录；两个打包入口的文件完整性并不一致。建议后续把资源依赖与打包清单一起验收。本次未修正。

脚本另含 `/tmp/shadowsocks*` 清理，不能把它当只读命令在生产环境随意运行。

### 12.4 AnyTLS 的独立重建链

[`tools/build_anytls.py`](../../tools/build_anytls.py#L38) 是生成包内 AnyTLS overlay 的另一条构建入口，不能与 `build_package.py sync` 混为一谈：

1. 下载固定 commit 的上游源码归档，先验证硬编码 SHA-256，再以 `filter="data"` 解包到临时目录。
2. 默认下载带 SHA-256 的 Go 1.23.12 Linux amd64 工具链；若传 `--go`，使用该工具并检查 `go version`，不对外部工具可执行文件重新做同等哈希核验。
3. 将临时源码的 Go 版本声明从 1.24.0 调为 1.23.0，覆盖 `tools/anytls/*.go` 并记录 overlay 哈希。
4. 用 `CGO_ENABLED=0 GOOS=linux GOARCH=arm GOARM=5 GOTOOLCHAIN=local` 编译，带 `-mod=readonly`、`-trimpath`、关闭 VCS 元数据及 build ID 等参数。
5. 把结果写入 `shadowsocks/bin/anytls`，复制上游许可证，并重写 `tools/anytls/build-lock.json` 的来源、工具链、overlay 和成品哈希。

源码目录 `Source/` 不被修改，但这条命令确实会写工作区二进制、锁文件和许可证，不能作为只读验证运行。依赖构建仍由 Go 模块机制处理，`-mod=readonly` 不等于绝对不联网；该脚本也不会自动执行 AnyTLS TLS/透明转发回归或更新总分发 manifest，后续仍需对应测试和打包验收。

## 13. 测试地图与每种证据的范围

| 分类 | 现有测试入口 | 主要保护对象 |
|---|---|---|
| UI/交互 | `test_ui.cjs`、`test_ui_save.cjs`、`test_ui_socks5.cjs` | 页面契约、保存队列、草稿、独立 SOCKS |
| 生命周期 | `test_lifecycle_and_snapshot.py` | 锁、请求、快照和并发边界 |
| 核心启动 | `test_protocol_support.py`、`test_core_readiness.py`、`test_startup_diagnostics.py` | 生成器、退出码、监听归属、失败日志 |
| 路由/守卫 | `test_routing.py`、`test_guard_packets.py`、`test_nat_failures.py`、`test_rule_cleanup.py` | 规则顺序、失败回滚、清理所有权 |
| UDP | `test_udp_path_integrity.py`、`test_udp_probe_drift.py`、`test_udp_listener_owner.py` | 路径核验、漂移、端口所属进程 |
| DNS | `test_dns_warmup.py`、`test_dns_core_compat.py`、`test_dns_status.py`、`test_dns_hijack_transaction.py` | 解析预算、协议兼容、查询状态、劫持回滚 |
| 出口 | `test_exit_ip.py` | generation、受控 SOCKS、响应解析与失败 |
| 独立协议 | `test_hy2_nodes.py`、`test_anytls_tls.py`、`test_anytls_forwarding.py` | HY2 参数隔离、AnyTLS TLS/转发 |
| 更新/迁移 | `test_core_update.py`、`test_install_versions.py`、`test_migration.py` | 候选验证、替换、版本与精确迁移 |
| 分发/退役 | `test_package_builder.py`、`test_repack_retired.py`、`test_retired_features.py`、`test_subscription_removed.py`、`test_xray_retired.py` | 构建结构、禁止退役入口回流 |
| 平台帮助函数 | `test_runtime_helpers.py`、`test_merlin380_helpers.py` | 旧工具兼容与通用运行时契约 |

本次是文档任务，没有把此前审计中的测试计数当成当前源码全量回归结果。测试文件的存在表示保护意图；是否执行、执行环境与结果必须另记。

### 13.1 可复现检查命令示例

下列是后续开发验收参考，不表示本轮已经全部运行。在 Linux/WSL 工作区根目录使用合适的 Python、Node 依赖：

```sh
PYTHONDONTWRITEBYTECODE=1 python3 -B -m unittest discover -s tests -v
node tests/test_ui.cjs
node tests/test_ui_save.cjs
node tests/test_ui_socks5.cjs
python3 -B tools/build_package.py verify
```

部分测试需要 Linux 命令、命名空间或特定依赖。必须记录 skip/error，不能仅看进程退出码或选定几项通过，就推断所有行为通过。

### 13.2 五层验收阶梯

1. **静态源码/契约**：检查字段、函数、分支、顺序；可以发现遗漏，但不能替代执行。
2. **Mock Shell/JS**：模拟 DBus、iptables、页面 DOM；验证控制流，不验证真实内核语义。
3. **现代 Linux 路由/网络命名空间**：验证某些实际数据包路径；与 2.6.36.4 的实现仍不同。
4. **QEMU 执行包内 ARM 核心**：验证这份 ELF 的配置与局部环回行为；系统调用由宿主内核承接，不等于 R7000。
5. **真机 + 真实服务端 + 抓包/回包**：验证 Reality/TLS、UDP NAT、MTU、旧连接、CTF/FA、断网恢复与长期资源。

## 14. 面向用户常用 Reality 节点的实机验收顺序

本轮另对包内 ARM Xray 运行了配置探针与局部环回实验，结果完整记录在 [06 二进制核验](06-xray-binary-evidence.md)。这些是针对本轮新增“内核能力”问题的核验，不等于重跑本章测试目录，也不等于已经完成下述真机验收。

1. 固定节点、服务端配置、核心 SHA-256 与当前路由器设置。
2. 验证 TCP/Reality/Vision 认证、网页访问与代理出口。
3. 分别测 UDP/443 和非 443 UDP 回显；不要只读计数。
4. 普通 Vision 下记录 UDP443 被拒绝和应用回落行为。
5. 若计划启用 udp443 变体，单独验证服务端接受、真实 QUIC 响应及性能变化。
6. 加入直连 ACL、端口受限 ACL、游戏 ACL 与黑白名单，逐一检查目标路径。
7. 测试停用、切节点、WAN 变化、DNS 失败、规则/核心更新后的状态代际。
8. 保持旧连接与新连接分别测试，观察 conntrack 是否造成策略切换的延迟。
9. 最后测 CPU、RSS、线程、conntrack 占用、页面开启时探针开销与长时间空闲后的恢复。

优化数据必须来自同一台设备、同一服务端、同一测试条件；本机 QEMU 或 WSL 的时间数字不可直接转写为路由器性能收益。
