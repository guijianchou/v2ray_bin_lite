# 5.4.1：UI、配置控制与服务生命周期

本章以 `044ef42` 的 5.4.1 源码为依据，说明从页面操作到路由器服务切换的控制链。
这是当前实现的说明，不表示所有目标固件、浏览器和网络组合均已实机验证。
本次编写只修改文档；已有测试的覆盖范围与本次验证范围在文末分开列出。

- [返回总览](../architecture-5.4.1.md)
- [协议与核心](02-protocols-and-cores.md)
- [DNS、防火墙与透明 UDP](03-dns-firewall-udp.md)
- [运维与验证](04-operations-and-verification.md)

## 1. 控制链总览

主控制链是：页面形成用户意图，串行发送 DBus 写入和启动命令，后端在生命周期锁内冻结配置，依次重建核心、DNS 与规则，最后发布本轮运行标识并启动异步探针。

```mermaid
flowchart TD
    UI[主表单 / 节点管理 / ACL / 工具] --> Validate[字段校验与协议能力约束]
    Validate --> Queue[页面写入队列]
    Queue --> Record[最新确认缓存 + 本次意图\n生成 delta 与完整应用记录]
    Record --> CGI[固件 applydb.cgi]
    CGI --> DBus[DBus 设置与请求标识]
    CGI --> Wrapper[ss_config.sh\n日志包装与请求身份检查]
    Wrapper --> Lock[ssconfig.sh\n生命周期锁]
    Lock --> Snapshot[配置捕获 / 校验 / 冻结 / 导入]
    Snapshot --> Stop[停旧进程 / 撤旧配置]
    Stop --> Compile[解析节点 / 生成 DNS 和核心配置]
    Compile --> Core[启动核心并核对所属监听]
    Core --> DNS[启动 DNS / 重载 dnsmasq]
    DNS --> Rules[名单预解析 / TCP 与 UDP 规则]
    Rules --> Publish[发布 revision 和 generation]
    Publish --> Probe[异步出口 IP / DNS 验证]
    Wrapper --> Logs[带请求 ID 的实时日志与有限归档]
    Probe --> Runtime[运行状态 DBus]
    Runtime --> UI
    Logs --> UI
```

这里有四种不同的“完成”：

| 层次 | 当前证据 | 能说明什么 |
| --- | --- | --- |
| 表单通过校验 | `save()` 完成输入检查 | 浏览器认为本次输入可提交 |
| POST 成功回调 | `/applydb.cgi` 返回 | 页面收到写入请求的响应，可推进确认缓存 |
| 启停退出码为 0 | 对应 `SS_APPLY_END` 或归档记录 | 该后端启停流程正常结束 |
| 运行探针取得结果 | UDP/DNS/出口字段及其版本标识 | 对应局部运行检查已有结果 |

POST 回调本身不等价于核心启动成功；“启动完毕”也不等价于任意远端 UDP 业务已经可用。
UDP 本机结构检查、DNS 实际查询、HTTP 连接状态和出口 IPv4 是不同证据来源。
具体数据包路径见 [DNS、防火墙与透明 UDP](03-dns-firewall-udp.md)。

主要入口：[页面 `save()`](../../shadowsocks/webs/Main_Ss_Content.asp#L933)、[页面 `push_data()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1111)、[后端 `apply_ss()`](../../shadowsocks/ss/ssconfig.sh#L3321)。

## 2. 页面组成与导航

### 2.1 固件导航和两个 ASP 页面

固件菜单只暴露 `Main_Ss_Content.asp` 主设置入口。
独立的 `Main_SsLocal_Content.asp` SOCKS5 页面仍保留直接访问，但不在主菜单中显示。
HAProxy 负载均衡页已退出当前导航。
菜单接入点是 [`menu_hook()`](../../shadowsocks/res/ss-menu.js#L97)。

主页面使用固件的菜单、表单和 CGI 机制，加载插件 CSS 与脚本。
初始配置来自 `/dbconf?p=ss` 输出的脚本变量 `db_ss`。
这不是单独的 JSON REST 服务：运行状态和部分配置读取也依赖固件返回可执行脚本。
因此浏览器端和固件端编码、接口行为都属于运行前提。
源码入口：[初始 DBus 载入](../../shadowsocks/webs/Main_Ss_Content.asp#L97)。

### 2.2 主页面初始化顺序

[`init()`](../../shadowsocks/webs/Main_Ss_Content.asp#L115) 按以下顺序执行：

1. 把节点编辑对话框挂到主表单内部。
2. 建立固件菜单。
3. 用 `db_ss` 填充主设置与开关状态。
4. 载入节点列表和当前节点配置。
5. 解码需要显示的 Base64 字段。
6. 更新 SSH 绕过配置，注册页签与事件。
7. 检查固件环境，初始化版本信息。
8. 读取 UDP/DNS/出口运行状态。
9. 500 ms 后开始连接状态轮询。

[`detect()`](../../shadowsocks/webs/Main_Ss_Content.asp#L141) 对 JFFS 自定义脚本关闭、非路由模式、DNSFilter 开启和不满足页面要求的固件环境给出限制。
这些前端限制帮助用户发现环境问题；不能代替后端校验。

### 2.3 主页面的八个页签

页签定义见 [页面导航 HTML](../../shadowsocks/webs/Main_Ss_Content.asp#L4268)。

| 页签 | 控件 / 面板 | 主要职责 | 保存语义 |
| --- | --- | --- | --- |
| 账号设置 | `show_btn1` / `tablet_1` | 当前节点、协议、传输、安全、HY2 节点参数、核心更新入口 | 主“保存并应用”形成完整应用意图 |
| 节点管理 | `show_btn1_1` / `ss_node_list_table_td` | 增删改节点、选择应用、节点测试 | 节点保存与运行应用分别触发 |
| 全局设定 | `show_btn2` / `tablet_2` | DNS、透明 UDP 档位、Game 端口等 | 主“保存并应用” |
| 黑白名单 | `show_btn3` / `tablet_3` | IP、域名名单与相关自定义输入 | 主“保存并应用” |
| 更新管理 | `show_btn4` / `tablet_4` | 规则更新、更新计划、版本检查 | 专用操作按钮 |
| 访问控制 | `show_btn5` / `tablet_5` | 客户端 ACL、端口、默认策略 | 增删先写库，保存并应用后进规则 |
| 附加功能 | `show_btn6` / `tablet_6` | 备份恢复、定时/触发重启及附加设置 | 主应用或各自专用操作 |
| 查看日志 | `show_btn7` / `tablet_7` | 最近启停记录和固件命令输出 | 只读显示 |

[`selectSettingsTab()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3396) 会隐藏其他面板。
节点管理、更新管理、日志页不显示主应用按钮。
切入节点管理会刷新节点表；切入 ACL 会刷新客户端下拉和 ACL 表；离开日志页会取消该日志读者。
黑白名单页在全局模式下隐藏黑名单输入区，但切页本身不删除已保存字段。

[`markSettingsTab()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3386) 同时维护样式、`aria-selected` 与 `tabIndex`。
[`toggle_func()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3438) 支持左右方向键以及 Home/End 切换页签。
节点对话框、诊断框和命令日志框均有单独的关闭/焦点处理，不能把隐藏面板视作后台请求已取消。

## 3. 配置、草稿、运行态与操作身份

### 3.1 四层状态

| 状态层 | 代表对象 | 作用 | 何时更新 |
| --- | --- | --- | --- |
| 浏览器草稿 | 表单控件、`hy2FormStates` | 当前正在编辑但未确认保存的值 | 输入、节点切换、显式加载 |
| 浏览器确认缓存 | `db_ss`、`mainNodeBaseline` | 作为增量比较和草稿合并基线 | 已确认写入，或有效配置读取 |
| 持久配置 | DBus 的 `ss_basic_*`、`ssconf_basic_*`、ACL 等 | 后端读取的设置 | 固件 CGI 和后端配置操作 |
| 运行态 | `ss_runtime_*`、进程、监听、规则、临时文件 | 描述当前运行结果 | 生命周期和各探针 |

`mainNodeBaseline` 表示页面已接受的节点基线；它不是运行核心的配置对象。
运行核心使用后端冻结的快照，其摘要是 `SS_CONFIG_REVISION`。
后端成功应用后才写 `ss_runtime_config_revision`。

[`captureMainNodeForm()`](../../shadowsocks/webs/Main_Ss_Content.asp#L326) 捕获普通字段、复选框与 HY2 解析状态。
[`mergeSavedMainNode()`](../../shadowsocks/webs/Main_Ss_Content.asp#L337) 仅处理仍在当前选中节点上的确认结果。
它先加载已确认的新节点值，再把与旧基线不同的用户草稿覆盖回来。
这样，编辑弹窗保存某节点时，不会顺手抹去主表单中尚未提交的输入。

### 3.2 请求标识不是同一个编号

| 标识 | 作用范围 | 防止的问题 |
| --- | --- | --- |
| `ssWriteEpoch` | 当前页面配置读写 | 旧读请求覆盖后来已确认的写入 |
| `nodeEditorSession` | 节点编辑窗口 | A 节点迟到回调关闭 B 节点的新窗口 |
| `ss_runtime_apply_id` | 一次主启停请求 | 把其他启停日志或过期操作当成当前结果 |
| `ss_runtime_apply_len` | 单条应用记录 | DBus 截断记录后无法辨认本次请求 |
| `SS_CONFIG_REVISION` | 冻结配置内容 | 标识生成配置所用的内容版本 |
| `ss_runtime_exit_generation` | 本次运行实例 | 同配置重启时，旧探针回写新运行态 |
| `ssconf_basic_test_request` | 节点测试 | 旧测速分数、其他测试结果误判完成 |
| `ss_runtime_diag_request` | 诊断报告 | 固件共享命令输出串台 |

其中配置 revision 可在两次相同配置的启动之间相同，运行 generation 仍会变化。
因此异步探针只比较 revision 不足以区分“同配置的上一次启动”。
源代码：[主应用 ID 生成](../../shadowsocks/webs/Main_Ss_Content.asp#L1155)、[运行 generation 发布](../../shadowsocks/ss/ssconfig.sh#L3438)。

## 4. 页面写队列与主保存事务

### 4.1 队列怎样工作

[`ssWriteAjax()`](../../shadowsocks/webs/Main_Ss_Content.asp#L306) 将写请求包装后交给 `queueSsWrite()`。
`drainSsWrites()` 同时只放行队首一项；开始发送时递增 `ssWriteEpoch`。
成功与失败回调都通过 `finally` 释放队列，使后续请求可以继续。
前置构造或 AJAX 调用抛出异常时，也走失败处理。

主保存、节点增删改、ACL 增删以及部分工具写入共用该队列。
节点测试和诊断请求有各自的请求 ID 与忙碌控制，不经过这个统一队列。
因此“页面有写队列”不能解释为所有 CGI 请求都被全局串行化。
不同浏览器标签页、其他客户端和固件 Hook 也不共享此 JavaScript 队列。

`queueSsWrite()` 只合并相邻、`applyKey` 完全相同的应用请求。
如果中间夹了别的命令，后面的相同应用不会被当作重复项吞掉。
失败请求已离队，可再次提交。
源码：[队列实现](../../shadowsocks/webs/Main_Ss_Content.asp#L290)。

### 4.2 增量在真正发送时计算

[`configurationDelta()`](../../shadowsocks/webs/Main_Ss_Content.asp#L253) 比较本次意图和最新已确认的 `db_ss`。
计算时机是在请求出队、准备实际发送时，而不是用户最初点击时。
这允许“先提交 A，再改回旧值 B”的后续请求仍写出必要差异。

以下一次性动作不因与缓存相等而被过滤：

- `ss_binary_update`
- `ss_basic_update_action`
- `ss_basic_reboot_action`

空字符串通常表示删除 DBus 键。
HY2 迁移日志字段还有显式删除例外，不能仅因浏览器缓存中不存在就省略。
只有成功回调推进已确认缓存；失败不会把未确认设置当成已保存。

### 4.3 完整应用记录与增量分工

[`configurationApplyRecord()`](../../shadowsocks/webs/Main_Ss_Content.asp#L264) 先复制已有非空确认配置，再叠加本次意图。
本次空值从记录中移除。
它保留合法配置前缀，过滤运行态、状态、测速、版本和一次性动作。
节点后缀配置只保留本次活动节点，另保留 `ssconf_basic_node`。

记录最终是 Base64 编码的 JSON 对象，随普通增量一同提交：

```text
ss_config_apply        = Base64(JSON(本次完整配置视图))
ss_runtime_apply_id    = 时间戳-随机数
ss_runtime_apply_len   = 上述 Base64 字符串长度
SystemCmd             = ss_config.sh
action_mode           = " Refresh "
current_page          = Main_Ss_Content.asp
```

普通增量负责落入 DBus；完整记录负责让后端一次应用消费一致的输入。
完整记录不是另一个长期配置数据库，后端会按本次身份清理已消费记录。
多行名单、自定义 JSON 等先在字段层编码，所以快照的每个字符串值不需要包含原始换行。

### 4.4 `save()` 的检查和字段整理

主入口 [`save()`](../../shadowsocks/webs/Main_Ss_Content.asp#L933) 在暂停轮询或改变连接显示之前校验。
它检查选中节点；普通节点要求有效正整数编号，遗留 HY2 当前配置有受限的索引 0 兼容路径。
已退役节点不能启用；关闭动作可以绕过无关、损坏的旧表单。

需要关注的校验包括：

- 选中协议的 Xray 字段与自定义 JSON。
- HY2 端点、密码和高级 JSON；HY2 提交时强制透明 UDP 关闭。
- SSH 端口范围与格式。
- QUIC+Game 档的端口表达式，以及 iptables multiport 槽位限制。
- IP/域名名单中首个无效输入的位置。
- 定时重启输入等附加字段。

名单和 dnsmasq 文本区域按原始内容编码，保留注释、空白及指令。
主保存同时构造当前 `ss_basic_*` 与活动节点的 `ssconf_basic_*_<id>`。
Xray 字段由统一序列化函数覆盖；非当前协议的遗留身份字段按协议分支清理。
这样切换协议后，旧 `trojan_binary`、SSR 或 Naive 标志不会继续决定节点类型。
源码：[字段收集与清理](../../shadowsocks/webs/Main_Ss_Content.asp#L981)。

### 4.5 主开关与动作标题

[`serviceSwitchChanged()`](../../shadowsocks/webs/Main_Ss_Content.asp#L174) 对“已保存为启用，现在关闭”的操作立即提交关闭意图。
关闭只需要 `ss_basic_enable=0`，不要求修复当前页面尚未保存的错误草稿。
失败时恢复开关到确认缓存值，允许用户重试。
打开开关或编辑其他设置仍遵循主保存校验过程。

[`resolveApplyTitle()`](../../shadowsocks/webs/Main_Ss_Content.asp#L903) 按真实动作选标题：

- 关闭代理。
- 从关闭状态启动，并带模式名称。
- 切换运行模式。
- 切换到具体节点名称。
- 应用账号、全局、黑白名单、ACL 或附加设置。

标题描述本次意图，不从后台旧日志标题推断动作。
这是 5.4.1 用户可直接看到的行为之一。

### 4.6 发送、确认与失败恢复

[`submit_ss_configuration()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1099) 校验后暂停连接轮询、清空旧出口展示并显示应用状态。
[`push_data()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1111) 保存提交瞬间的主表单基线。
请求真正出队时打开命令日志框，并建立对应 ID 的日志读者，再提交 POST。

成功回调仅把本次已提交值写入确认缓存。
如果用户在 POST 等待期间继续输入，确认合并会保留这些后续草稿。
页面不会把提交期间新增的输入混入“本次已确认保存”的基线。

失败时恢复轮询和开关可操作性，并显示保存失败。
与此同时，带 ID 的日志读取还会检查路由器记录：HTTP 连接失败不证明后端命令没有执行。
因此可能出现“请求未确认，但后端日志显示已执行”的情况；这两项信息属于不同层次。

## 5. 节点管理：存储操作与运行切换

### 5.1 节点载入和协议身份

[`ssconf_node2obj()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1936) 将节点后缀字段映射成主表单字段。
[`getAllConfigs()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2081) 收集节点列表。
[`loadBasicOptions()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2158) 重建选择项和主设置，同时可保留主表单草稿。
列表标签兼容历史 `V2Ray` 命名；实际执行核心和协议能力应以当前后端分支为准。

节点类型分为 SS、SSR、Xray、Trojan 家族和 Naive 等。
Trojan 家族中的 `trojan_binary` 进一步区分 Trojan、Trojan-Go、Hysteria2、AnyTLS。
详情见 [协议与核心](02-protocols-and-cores.md)。

### 5.2 新增节点

[`Add_profile()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2281) 打开新增窗口并初始化对应草稿。
[`add_ss_node_conf()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2618) 校验当前协议字段，组装节点后缀键。
保存通过 `/applydb.cgi?p=ssconf_basic` 写入节点配置。
新增节点成功后刷新列表；它本身不等价于把该节点应用到运行服务。

编辑器保存期间记录会话并禁用重复保存。
失败保留输入，成功确认后只处理仍属于该会话的编辑器。
新增时若勾选连续添加，会清空服务器输入并保留窗口；否则关闭窗口。
HY2 新节点使用独立参数默认值，不借用主表单或其他节点的草稿。

### 5.3 编辑节点与主表单合并

[`edit_conf_table()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2882) 加载目标节点。
[`edit_ss_node_conf()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2972) 保存时固定目标节点 ID 和编辑会话 ID。
Xray 主表单、新增、编辑共享输入读取和序列化逻辑，避免三个入口的协议字段含义分叉。

成功后先更新确认缓存，再尝试合并当前主表单。
若当前主表单选择的是其他节点，不触碰该表单。
若仍为同一节点，只更新用户未修改的字段；脏字段继续保留。
若窗口已换成另一个编辑会话，旧成功回调不关闭新窗口。

主表单和节点弹窗的 HY2 解析状态分别存放。
不活动协议的损坏 HY2 草稿不会阻止正常 VLESS 节点保存。
协议切换时仅为显示而隐藏的传输字段可保留为草稿；真正提交的协议字段由序列化规则决定。

### 5.4 应用节点

[`apply_this_ss_node()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2782) 不是只写一个当前节点 ID。
它先拒绝退役节点，切回账号页，载入该节点及 HY2 独立配置，更新主表单基线，然后调用 `save()`。
因此节点列表中的“应用”经过与主表单相同的完整校验、快照和生命周期路径。
日志标题携带目标节点名称。

列表中的运行中节点有独立显示和操作保护。
表格显示通过 [`tableText()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2726) 转义保存的文本。
节点名称等存储字符串不能直接当作 HTML 注入行内容。

### 5.5 删除节点

[`remove_conf_table()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2853) 收集目标节点的协议、密码、测速、遗留负载均衡和 HY2 字段。
用 `use_rm=1` 请求删除这些键，成功后刷新确认缓存和列表。
删除操作不会自动启动另一个节点，也不是一次完整重启事务。
UI 对当前活动行的限制和后端当前服务状态是两个层次。

### 5.6 列表刷新与迟到读取

[`refresh_table()`](../../shadowsocks/webs/Main_Ss_Content.asp#L2711) 在读取前记录 `ssWriteEpoch`。
如果期间发生写入，或回调到达时写队列仍忙，就放弃该旧读取结果。
这样不会用写入前抓到的 `db_ss` 覆盖较新的确认缓存。
该保护只处理本页面已知写入，不能建立跨浏览器的全局配置事务。

## 6. ACL、名单和附加操作

### 6.1 ACL 的保存边界

[`getACLConfigs()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3640) 按实际存在的正整数后缀收集规则，允许编号稀疏。
一行至少需要 IP、端口和模式；缺少显示名时使用 IP。

[`addTr()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3676) 校验 IPv4，选择当前最大编号加一，并写 IP、名称、端口、模式。
[`delTr()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3721) 用删除接口移除指定行。
这两类操作进入页面写队列，失败保留操作界面的可重试状态。
成功提示明确写“保存并应用后生效”：只写 DBus 还没有重建内核规则。

主 `save()` 会同时收集现有 ACL 行中尚未提交的端口、模式编辑。
所以“新增行已保存”和“该行的当前表格草稿已应用”不能混为一个状态。
ACL 的命中顺序及 TCP/UDP 分流细节见 [DNS、防火墙与透明 UDP](03-dns-firewall-udp.md)。

### 6.2 ACL 刷新不会无条件覆盖草稿

[`refresh_acl_table()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3746) 同样检查写入 epoch。
重建表格前比较已渲染基线与当前控件值，保存脏字段；刷新后重新覆盖这些草稿。
新增行输入也保留。

[`updateAclPort()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3787) 随模式更新默认端口。
关闭和游戏模式将端口固定为 `all`；其他模式可进入不同默认值和可编辑状态。
默认 ACL 模式仅在符合全局设置的组合下接受，否则回到当前全局模式。

### 6.3 黑白名单和自定义 DNS 文本

名单文本和 dnsmasq 自定义输入走主保存，而不是独立 AJAX 自动保存。
页面校验输入行，但保留合法注释、空白和 dnsmasq 指令。
保存时编码，后端冻结后再消费，避免把多行原始内容拼入快照行格式。
引用：[主保存文本字段](../../shadowsocks/webs/Main_Ss_Content.asp#L983)。

### 6.4 工具按钮与一次性动作

[`submitToolAction()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3098) 为每个操作组设置忙碌标志、禁用按钮并显示提交状态。
工具写入进队列，成功后打开对应动作标题的日志框。
“请求已提交”要求用户继续看运行日志，不提前声称规则更新、恢复或重启计划成功。
HTTP 失败显示“请求未获确认”，释放该组按钮。

| 操作 | 页面入口 | 后端入口 / 特征 |
| --- | --- | --- |
| 规则更新和计划 | `updatelist()` | `ss_rule_update.sh`；保留一次性 update action |
| 配置恢复 | `upload_ss_backup()` → `upload_ok()` → `restore_ss_conf()` | `ss_conf_restore.sh` |
| 清空节点与设置 | `remove_SS_node()` | `ss_conf_remove.sh` |
| 核心更新 | `ss_binary_update()` | `ss_v2ray_xray.sh`；目前按钮对应 Xray、NaiveProxy、Hysteria2 |
| 节点测试/清空成绩 | `submitNodeTest()` | `ss_webtest.sh` / `ss_webtest_remove.sh` |
| 诊断报告 | `get_proc_status()` | `ss_proc_status.sh` |

恢复要求先选择非空文件并确认替换行为。
上传等待限时 60 秒；只有仍处于等待状态的上传回调才能触发恢复，迟到回调不会再执行破坏性动作。
清空配置也要求确认，并与恢复共用备份操作组互斥。
引用：[上传与恢复](../../shadowsocks/webs/Main_Ss_Content.asp#L3120)、[清空](../../shadowsocks/webs/Main_Ss_Content.asp#L3160)。

核心更新通过专用确认框提示运行代理会短暂中断，随后显示具体核心名。
具体安装、回滚、恢复校验和脚本锁行为见 [运维与验证](04-operations-and-verification.md)。

## 7. 固件 CGI 与 DBus 信任边界

`applydb.cgi`、`/dbconf`、`/cmdRet_check.htm` 和 `/ss_status` 是固件接口。
CGI 的完整实现不在插件主控制代码内，不能从浏览器的单次 POST 推导其每个 DBus 字段写入天然原子。
当前插件通过完整应用记录、标识、长度检测和后端冻结，减少对字段写入顺序的依赖。

浏览器输入仍必须视作待校验数据。
节点密码和文本字段使用 Base64 是编码，不是加密；这些值最终仍存在于配置存储与内存中。
显示侧用文本赋值或转义，快照侧限制键和值，核心配置侧通过各生成器处理。
这些约束各自解决不同边界，不能互相替代。

后端快照导入不执行 `eval $(dbus export ...)`。
[`ss_config_import()`](../../shadowsocks/scripts/ss_config_snapshot.sh#L78) 按第一个等号拆分键值，并以 `export "$key=$value"` 导入。
Base64 尾部的 `=` 会保留；值中的 shell 符号不会变成待执行脚本。
前端 `/dbconf` 的脚本响应机制仍依赖固件安全编码，不能由后端这一改进推导整个 Web 接口已消除所有注入风险。

## 8. `ss_config.sh`：请求身份与日志包装

[`ss_config.sh`](../../shadowsocks/scripts/ss_config.sh#L6) 先引入基础环境，保证非交互 CGI 路径可找到 `jq`、Base64 工具等。
当检测到 WAN 启动上下文时，忽略旧网页应用记录，交给生命周期锁内读取实时 DBus。
普通网页调用则读取 `ss_config_apply`，标记 `SS_CONFIG_FROM_UI=1`。

### 8.1 识别记录和截断

包装器尝试解码完整记录中的请求 ID，同时读取独立的 ID 与长度字段。
ID 必须符合长度受限的数字段加连字符格式。
有有效独立 ID、但记录无法提供对应 ID，或符合实现中的新旧/长度判据时，标记记录被截断。
引用：[ID 与截断判断](../../shadowsocks/scripts/ss_config.sh#L15)。

截断时放弃该单条记录，明确提示改用实时 DBus 双次一致性读取。
这提供兼容旧 DBus 长度上限的降级，不保留原浏览器意图的原子性保证。
没有可用 typed ID 的旧页面或固件调用直接执行 `ssconfig.sh restart`，保持普通 stdout 与退出码。

### 8.2 短日志发布锁

日志归档使用 `/var/lock/koolss_log.lock`，文件描述符 7。
它只保护“谁是最近一轮记录的发布者”，不会在整个启停期间占住这个短锁。
生命周期锁是另一把锁，见下一节。

包装器先核对 DBus 中记录仍属于本请求。
已被较新请求取代时输出本次开始/结束帧并返回 `75`。
同 ID 已有归档记录时直接去重。
获得归档所有权后写入 `koolss_log_data="<id> running"`，释放短锁，再执行实际生命周期。
引用：[归档所有权](../../shadowsocks/scripts/ss_config.sh#L89)。

### 8.3 实时输出与有限归档

实时输出使用：

```text
SS_APPLY <id>
本次执行日志……
SS_APPLY_END <id> <rc>
```

包装器执行子脚本时关闭描述符 7。
用 `awk` 即时 `fflush()` 转发输出，同时只保留有限尾部；内部 `SS_CAPTURE_DONE` 不作为业务日志展示。
实际返回码写入私有临时目录，避免管道最后一个进程的状态冒充生命周期返回码。
引用：[执行和转发](../../shadowsocks/scripts/ss_config.sh#L116)。

归档尝试 12288、3072、1400、768 字节尾部预算。
每次 Base64 编码后写 DBus 并读回核对，过长时缩短；记录含截断标志和编码长度。
只有仍拥有 `id running` 的请求可以发布结束归档，旧请求不会盖掉新请求的记录。
最终仍无法存储时写 `missing`，实时输出仍保留本次返回码。
引用：[归档长度回退](../../shadowsocks/scripts/ss_config.sh#L132)。

## 9. 生命周期锁与冻结快照

### 9.1 稳定 inode 的锁

[`ss_lifecycle_lock()`](../../shadowsocks/scripts/ss_lifecycle.sh#L4) 使用 `/var/lock/koolss.lock` 和文件描述符 8。
锁文件持续保留，解锁不删除文件，避免等待者还锁着旧 inode、后来调用又锁住新 inode 的并发漏洞。
加锁由 `flock -x 8` 完成，owner PID 通过 `SS_LIFECYCLE_LOCK_HELD` 传递。

子脚本只有在当前进程和声明的 owner 确实持有该锁文件的 fd 8 时，才接受继承锁状态。
解锁函数只允许 owner 为当前 `$$` 的进程释放，避免子进程解开父进程的共享锁。
常驻核心、异步探针和用户后置脚本的启动点关闭 fd 8，避免父流程结束后锁仍被长期继承。

### 9.2 `set_lock()` 的顺序

[`set_lock()`](../../shadowsocks/ss/ssconfig.sh#L309) 执行：

1. 开始记录阶段耗时。
2. 获取生命周期锁。
3. 对显式 stop/flush 仅读取清理必要的少量值。
4. 对网页应用再次核对请求是否仍为当前配置；过期返回 `75`。
5. 在没有完整网页记录时，于锁内处理遗留 HY2 迁移。
6. 捕获并导入冻结快照。
7. 初始化派生运行变量和协议能力。
8. 记录锁等待与快照耗时。

日志包装器检查之后，到真正拿到生命周期锁之前，仍可能有后续请求写入。
所以锁内的第二次身份检查有实际意义。

### 9.3 快照输入格式与失败处理

[`ss_config_capture()`](../../shadowsocks/scripts/ss_config_snapshot.sh#L20) 的完整记录路径要求：

- JSON 顶层为对象。
- `ss_basic_enable` 为字符串 `0` 或 `1`。
- 键以 `ss_` 或 `ssconf_` 开头，且仅包含 ASCII 字母、数字和下划线。
- 值为字符串，不含 NUL、CR、LF。
- 空值剔除，按键排序，再经过配置字段过滤。

没有完整记录时，连续读取两次 `dbus list ss`，中间等待 1 秒。
两份过滤并排序后的结果必须相同；最多尝试三轮。
一直变化或格式不合法会在停旧服务之前中止，日志明确说明现有服务保持运行。

冻结后计算内容 MD5 作为 revision，并将 `SS_CONFIG_FROZEN=1`。
[`ss_config_get()`](../../shadowsocks/scripts/ss_config_snapshot.sh#L62) 和 `ss_config_list()` 在冻结状态下读取内存快照。
快照保证本次受控生成链使用一致输入，不意味着 DBus 从此不可再被其他网页写入。

## 10. 启动、重启和停止的具体顺序

### 10.1 命令分派

入口分派见 [`case $ACTION`](../../shadowsocks/ss/ssconfig.sh#L3484)。

| 动作 | 行为 |
| --- | --- |
| `start` | 加锁并捕获配置；仅 enable=1 时启动；启动日志追加系统日志目标 |
| `restart` | 加锁并捕获配置；enable=1 重建，enable=0 清理；清理本次已消费应用记录 |
| `stop` | 加锁后显式清理，不依赖完整节点表单校验 |
| `flush_nat` | 加锁后执行规则清理 |
| 无显式动作 | NAT Hook 等进入的默认分支；启用时执行完整 `apply_ss()` |

默认 Hook 分支不是只重建防火墙：它也会重新编译配置并重启主链。
当前设计选择所有重启入口使用同一快照重新生成配置，避免复用带着旧节点、DNS 模式或 UDP 监听的 JSON。

### 10.2 `apply_ss()` 的阶段表

| 顺序 | 动作 | 主要状态与失败语义 |
| --- | --- | --- |
| 1 | 清除旧出口 generation/report | 页面不能继续使用上一轮出口 |
| 2 | 执行 pre-stop 用户脚本 | 自定义脚本按逆序运行 |
| 3 | 清旧进程、重启任务、旧 DNS 配置 | 从此旧代理已停止 |
| 4 | 拒绝退役节点 | 撤规则、恢复 DNS、发布未启动状态并返回失败 |
| 5 | 必要时恢复 stock dnsmasq | 旧配置被移除或 dnsmasq 不在运行时重载 |
| 6 | 清规则和 cron | 可保留 chnroute 以减少重复开销 |
| 7 | 环境检测、节点配置和解析 | HY2 使用其节点快照端点 |
| 8 | 模块、ipset、DNS 配置生成 | 任一必要阶段失败进入关闭清理 |
| 9 | 核心 JSON 生成与核心启动 | 按协议分派，等待所属监听就绪 |
| 10 | 启动 DNS、fastlookup 挂载、dnsmasq 重载 | 主 DNS 进程失败会终止启动 |
| 11 | 名单预解析和防火墙 | 核心 TCP 规则失败终止；DNS 劫持另有降级策略 |
| 12 | 发布配置 revision，安装 Hook/任务 | 删除上一轮 DNS 查询结果 |
| 13 | 执行 post-start 用户脚本 | 自定义脚本按顺序运行 |
| 14 | 发布本轮 generation 并启动异步探针 | 出口 IP 和 DNS 实测不阻塞前台启停 |

源码分段：[清理旧服务](../../shadowsocks/ss/ssconfig.sh#L3321)、[配置与核心](../../shadowsocks/ss/ssconfig.sh#L3379)、[DNS 和规则](../../shadowsocks/ss/ssconfig.sh#L3418)、[发布状态](../../shadowsocks/ss/ssconfig.sh#L3428)。

### 10.3 协议对控制顺序的影响

不同协议共享大部分生命周期，但配置生成器、进程和所需监听不同。

| 类型 | 主生成 / 启动分支 | 控制层特别处理 |
| --- | --- | --- |
| SS / SSR | `create_ss_json()` / `start_ss_redir()` | JSON 编码、插件可用性和对应监听 |
| Xray 普通/自定义 | `create_v2ray_json()` / `start_xray_core()` | DNS 模式和透明 UDP 决定就绪端口 |
| SS2022 | Xray 的 SS2022 生成/启动分支 | 从 SS 配置规范化到 Xray 承载 |
| Trojan | `create_trojan_json()` / Xray 分支 | 使用 Xray 的核心就绪检查 |
| Trojan-Go | 专用 JSON / `start_trojango()` | 启动修改版 Xray 的 Trojan-Go 协议分支，不调用包内独立 `trojan-go` 文件 |
| Hysteria2 | 节点 profile / `create_hy2_json()` / `start_hy2()` | 透明 UDP 强制关闭，节点高级设置独立 |
| AnyTLS | `start_anytls()` 相关分支 | 具体配置在协议专用启动链内处理 |
| Naive | `create_naive_json()` / `start_naiveproxy()` | DNS/出口检查可能需要附加本地 SOCKS |

[`xray_wait_ready()`](../../shadowsocks/ss/ssconfig.sh#L1744) 普通情形要求本次进程的 TCP 3333、23456。
透明 UDP 开启时再要求 UDP 3333。
Xray DNS 模式 7 使用 dokodemo-door UDP/53 转发入站，本地要求 TCP 3333 与 UDP 7913，并按透明 UDP 状态决定 UDP 3333；这不等于启用 Xray DNS app。
就绪标准不仅是 `pidof xray` 非空，而要关联启动进程与监听。
具体实现及协议参数见 [协议与核心](02-protocols-and-cores.md)。

### 10.4 DNS 与防火墙控制顺序

`load_nat()` 先等待固件 NAT PREROUTING 有基础规则，再执行名单准备和插件代理规则。
等待计数从 120 开始，最坏路径约有 119 次 1 秒等待，另加命令本身耗时。
失败会进入关闭清理，不会继续宣称启动成功。
引用：[`load_nat()`](../../shadowsocks/ss/ssconfig.sh#L3121)。

DNS 劫持安装被作为独立事务处理。
`chromecast()` 失败会保留 DNS 异常状态并输出警告，同时保留已建立的代理规则。
因此“主服务启动成功且 DNS 劫持状态异常”是明确存在的降级组合。
DNS 仲裁、预解析、fastlookup 和具体规则细节在第三章展开。

### 10.5 正常停止

[`disable_ss()`](../../shadowsocks/ss/ssconfig.sh#L3285) 的顺序是：

1. 清除出口 generation/report 和节点解析缓存相关字段。
2. 把模式状态复位，关闭核心/辅助进程并移除重启任务。
3. 删除插件 DNS 配置。
4. 先撤销流量接管规则。
5. 卸载 fastlookup，重启 dnsmasq。
6. 移除 cron，发布 UDP/DNS/fastlookup 关闭态并移除包计数。

先撤规则再重启 dnsmasq，是为了避免旧 DNS 劫持规则继续把全网请求导向正在切换的服务。
但该顺序本身不证明停止全过程零丢包或所有清理命令均有强制验收。

### 10.6 失败退出和回滚边界

快照校验失败发生在停旧服务之前，能保留当前服务。
进入 `apply_ss()` 后则先停旧服务，再做节点解析、生成与启动。
所以配置语义错误、核心启动失败、DNS 或必要规则失败时，当前实现会关闭清理，而不是恢复上一份仍可运行的核心配置。
这是“配置输入冻结”与“服务切换事务回滚”的区别。

[`close_in_five()`](../../shadowsocks/ss/ssconfig.sh#L364) 输出倒计时后执行 `disable_ss()`、解锁并退出 1。
普通路径会将 enable 置 0；带 `SS_LIFECYCLE_PRESERVE_ENABLE=1` 的调用保留配置开关值。
该函数文案写 5 秒，但源码有六次 `sleep 1`，实际清理前等待不能按文案精确计时。

[`kill_process()`](../../shadowsocks/ss/ssconfig.sh#L405) 中主核心有按进程名终止的实现。
这与探针的严格进程身份归属检查不是同一强度：同机额外运行同名核心时需单独检查共存影响。
[`restore_conf()`](../../shadowsocks/ss/ssconfig.sh#L390) 删除一组固定 DNS 配置路径；共享这些路径的第三方修改也属于现场共存边界。

## 11. Hook、自定义脚本和阶段耗时

[`auto_start()`](../../shadowsocks/ss/ssconfig.sh#L1001) 在成功启动后维护：

- `/jffs/scripts/nat-start` 调用 `ssconfig.sh` 默认分支。
- `/jffs/scripts/wan-start` 调用 `scripts/ss_config.sh`。
- 原有固件 `onnatstart.sh` / `onwanstart.sh` 入口继续作为 Hook 文件内容的一部分。

WAN 包装调用避免误用上次网页记录，真正应用仍在生命周期锁内捕获实时配置。
两个 Hook 先后或重叠到达时由生命周期锁排队；锁不会把两个请求自动合并成一次服务重建。

[`ss_post_start()`](../../shadowsocks/ss/ssconfig.sh#L3143) 在 `postscripts` 下查找 `P*` 脚本，排序后传 `start` 执行。
[`ss_pre_stop()`](../../shadowsocks/ss/ssconfig.sh#L3157) 逆序传 `stop`。
脚本调用关闭 fd 8，但父生命周期流程同步等待它返回。
这些调用没有展示统一的执行超时，也没有把每个自定义脚本的非零退出码直接作为主流程失败门槛。
慢脚本仍会延长本轮生命周期占锁时间。

[`ss_stage_begin()` / `ss_stage_elapsed()`](../../shadowsocks/ss/ssconfig.sh#L3270) 从 `/proc/uptime` 获取单调时钟，截取整数秒。
日志记录各阶段耗时和累计耗时，包含首次锁等待。
用途是定位延迟属于锁/快照、清理、节点解析、配置生成、核心、DNS、规则还是后置脚本。
它不是毫秒级性能剖析，也不包含已经被移到后台的出口 IP/DNS 实测总耗时。

## 12. 主页面状态、出口 IP 与 UDP/DNS 徽标

### 12.1 连接状态轮询

[`get_ss_status_data()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3349) 先读取 `/dbconf?p=ss_basic_enable`。
关闭时显示“代理已关闭”，不继续读取连接检测结果。
开启时再请求 `/ss_status`，解析国内、国外两个已有探测字符串。
每轮结束后在 4–8 秒随机间隔发起下一轮，单请求超时 6 秒。

[`connectionReading()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3332) 兼容固件旧 `<font>` 输出和较新徽标输出。
它抽取延迟、成功/失败标记及时间戳，按状态徽标和检测时间显示。
这些字段是后台探针写出的结果；页面刷新间隔并不等于后台发包检测间隔。
读取失败显示“读取失败，稍后重试”，不应解释为代理服务器本身失败。

### 12.2 运行态读取与出口 IPv4

[`refresh_udp_runtime()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1220) 实际读取整组 `ss_runtime`，用于 UDP、DNS 和出口显示。
同一时刻只允许一个有效运行态读取，`runtimeRead` 让旧响应失效。
正常连接轮询的奇数 tick 刷新运行态；出口仍在等待时会更频繁跟随轮询刷新。

开始应用或电源状态变化时，`resetExitAddresses()` 保存旧 generation、使在途读取失效并清空展示。
[`showExitAddresses()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1251) 要求报告满足：

- generation 符合数字-数字格式。
- generation 不等于刚重置时保留的旧值。
- 报告为三个字段：generation、国内 IPv4、国外 IPv4。
- 报告 generation 与当前运行 generation 一致。
- 对应地址通过 IPv4 校验。

新一轮最多先显示约 30 秒“检测中…”，未取得有效值则显示“不可用”。
关闭代理时隐藏两个出口字段。
国内/国外字段按报告位置分别映射，5.4.1 还分别使用颜色和独立 IPv4 标签，地址位于延迟之前。
这些是出口地址探测结果，不能拿来代替 chnroute 对任意目标地址的分流判定。

### 12.3 UDP 运行徽标

[`update_udp_indicator()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1311) 同时显示配置落地档位和本机检查状态。
档位包括关闭、未启用、QUIC、QUIC+Game、全量 UDP、游戏模式。
降级状态区分节点不支持、传输插件不支持和透明代理规则异常。

本机探针状态对应“等待检测”“本机链路就绪”“有流量”“请核对游戏端口”“本机链路异常”。
UDP 包数优先取独立数字字段，兼容从旧文本报告提取。
`quic_game` 才单独显示 Game 入口累计包数；0、未知和已有流量使用不同样式。
包数是规则累计命中数，不是吞吐、往返成功次数或远端 UDP 回包数。

详细状态保留在标题提示中，包括配置说明、探针说明及最近检测时间。
因此一个绿色“本机链路就绪”徽标不能推出 Reality 服务端一定接受 UDP/443；Vision 的协议限制另见第二、三章。

### 12.4 DNS 运行徽标

[`update_dns_indicator()`](../../shadowsocks/webs/Main_Ss_Content.asp#L1348) 将规则状态、fastlookup 与实际查询结果组合显示。
规则状态是关闭、接管 UDP/53 或规则异常。
请求 fastlookup 但实际未挂载时显示明显异常。
异步启动查询失败时追加“DNS 查询超时或失败”，不会用规则已安装状态掩盖实际查询降级。

DNS 实测当前在启动后异步运行。
它与出口 generation/revision 关联，避免明显的旧启动报告覆盖新启动。
持续运行期间的恢复追踪、原子状态发布强度及 DNS 路径细节见第三章。

## 13. 实时日志、诊断与测试反馈

### 13.1 两个日志读者

[`ssLogReads`](../../shadowsocks/webs/Main_Ss_Content.asp#L3467) 区分 `panel` 和 `command`。
每个读者有独立递增序号、计时器和 XHR。
切换日志来源、离开页签或关闭命令框时递增序号并取消请求，迟到响应不会恢复已关闭内容。

[`updateLogText()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3477) 对未变化文本不重绘。
追加文本时保留选择区域与滚动位置，仅当用户本来接近底部时自动跟随。
这避免 200 ms 实时刷新不断抢走正在查看旧内容的滚动位置。

### 13.2 带 ID 的主启停日志

[`parseApplyStream()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3490) 只认对应 ID 的开始和结束帧。
[`startApplyLog()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3509) 同时处理实时流与归档读取，单轮最多约 5 分钟。
实时接口超时 4 秒，正常续读间隔 200 ms；读失败有有限重试。
POST 仍未返回时继续等，不把几次暂时读不到共享日志解释为本次命令失败。

归档从 `/dbconf?p=koolss_log` 读取，校验所属 ID、返回码和 Base64 长度。
`75` 解释为请求被后续配置取代；截断和归档不可用都有独立提示。
主应用成功可自动倒数关闭，用户查看/操作日志可暂停倒数。

没有 typed ID 的旧路径仍兼容固件 `XU6J03M6` 结束标记。
该标记只能说明共享输出结束，不提供与 typed 主启停相同的退出码归属保证。
工具命令会避开残留的旧 `SS_APPLY` 帧，但共享固件输出本身仍是兼容边界。

命令框的键盘和关闭逻辑见 [`showSSLoadingBar()`](../../shadowsocks/res/ss-menu.js#L219)。
Esc 关闭，Tab 在框内循环，关闭后恢复焦点并刷新页面。
关闭日志框只是停止该浏览器读者，不会终止路由器上已经开始的命令。

### 13.3 诊断报告

[`get_proc_status()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3948) 生成独立 token，调用 `ss_proc_status.sh`。
它从共享输出中只提取本 token 的 `SS_DIAG` 到 `SS_DIAG_END` 或 `SS_DIAG_ERROR`。
轮询间隔约 850 ms，单次读取超时 3.5 秒，总等待窗口约 55 秒。
关闭诊断框使序号失效、清计时器并把焦点还给打开按钮。
因此旧报告不会在用户关闭后重新显示，但后端诊断任务不会因关闭 UI 自动取消。

### 13.4 节点测试

[`submitNodeTest()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3207) 为每轮生成请求 ID，并在当前页面禁止重叠测试。
清空成绩有确认；不可用/退役节点不进入可测试计数。
普通测试等待窗口为 60 秒加每节点 45 秒，清空为 60 秒。

[`pollNodeTest()`](../../shadowsocks/webs/Main_Ss_Content.asp#L3176) 每 3 秒读取状态，检查当前任务 ID、错误、忙碌和完成标记。
读取同时遵守写 epoch，避免测速刷新覆盖节点配置写入。
旧分数的存在不能当成本轮已经完成，必须匹配本轮完成 token。
测试到底测了哪一种连接和延迟见第四章；不能当作透明 UDP 端到端证明。

## 14. 独立 SOCKS5 页面

独立页是另一条用户操作路径，不使用主页面的完整应用记录和主节点表单。
入口：[独立页 `init()`](../../shadowsocks/webs/Main_SsLocal_Content.asp#L35)。

字段包括服务器、端口、密码、加密、超时、本地端口、传输插件、插件参数和 ACL 选择。
ACL 选项提供不使用、仅代理 GFWList、绕过大陆地址。
v2ray-plugin 在当前包的页面中禁用；simple-obfs 保留。

[`validateLocal()`](../../shadowsocks/webs/Main_SsLocal_Content.asp#L56) 开启时校验端口、超时、密码和插件参数。
关闭时允许跳过无关错误输入。
错误指向对应字段，设置 `aria-invalid` 并将焦点定位过去。

[`save()`](../../shadowsocks/webs/Main_SsLocal_Content.asp#L84) 提交 `ss_local_*`、独立 `ss_local_submit_id` 和 `ss_socks5.sh`。
本页面用 `localBusy` 防止重复提交，没有跨主页面的共同 JavaScript 队列。
请求成功后开始读取日志；请求失败保留“重试读取日志”的路径，避免误认为后端一定没执行。

日志只接受：

```text
SS_LOCAL <submitId> BEGIN
本次 SOCKS5 日志……
SS_LOCAL <submitId> OK
或 SS_LOCAL <submitId> ERROR
```

[`get_realtime_log()`](../../shadowsocks/webs/Main_SsLocal_Content.asp#L167) 每秒续读，单次 5 秒超时，总等待 120 秒或连续三次失败后停止。
独立序号过滤旧回调；失败自动展开日志，成功显示设置已应用。
密码可显式显示/隐藏，默认掩码。
具体 SOCKS5 后端进程、端口冲突与清理见第四章。

## 15. 5.3.6 到 5.4.1 的实质变化

对照基线为 `e8938de` 的 5.3.6；旧架构审计中的缺陷不能直接当成 5.4.1 的现状。
本表只列与本章有关的变化，其余见各兄弟章节。

| 主题 | 5.3.6 审计所指问题 / 较早行为 | 5.4.1 当前实现 |
| --- | --- | --- |
| 生命周期互斥 | 解锁删除锁文件存在多 inode 并发风险 | 长期保留锁文件，校验继承 fd，owner 才解锁 |
| 配置一致性 | 锁前派生值与生成中读取实时 DBus 混用 | 锁内冻结完整记录或双读快照，生成器消费冻结输入 |
| 主页面写入 | 增量在并发提交中可能丢掉回改 | 页面队列，真正发送时计算 delta |
| 编辑窗口 | 旧 ACK 可能清掉新节点窗口 | 编辑会话 ID 与草稿基线合并 |
| 主表单与节点编辑 | 确认刷新容易覆盖未保存输入 | 按基线识别脏字段并保留 |
| 主启停日志 | 共享结束标记不能可靠归属一次命令 | typed ID、真实退出码、有限归档和长度回退 |
| 核心启动 | 进程存在不足以证明监听就绪 | 将进程身份与所需监听关联，失败不继续下发主链规则 |
| 启动耗时 | 很难区分等待发生在哪个阶段 | 单调时间阶段日志；部分网络实测移至后台 |
| 连接显示 | 旧固件 HTML 字符串和状态混杂 | 兼容解析，保留延迟与检测时间，明确读取失败 |
| 出口展示 | 缺少独立、按运行实例归属的 IP 字段 | 国内/国外出口 IPv4 与 generation 匹配，应用时丢弃旧值 |
| UDP 展示 | 状态说明不易区分档位和流量 | 档位、就绪/异常、UDP/Game 包数独立徽标 |
| 动作说明 | 日志窗口标题容易泛化或复用旧动作 | 按启动、关闭、切模式、切节点和工具生成标题 |
| 普通 Xray 生成返回值 | 曾因尾部条件表达式导致无嗅探配置被视为失败 | 5.4.1 明确正常生成成功返回 |
| Vision+Mux 日志 | 警告曾污染捕获的 JSON stdout | 5.4.1 将警告送 stderr，保持配置输出有效 |

最后两项是 5.4.1 已修正的问题，不应再作为当前未修复发现重复报告。
当前生成入口见 [`create_v2ray_json()`](../../shadowsocks/ss/ssconfig.sh#L1146)。
历史架构背景见 [5.3.6 全链路审计](../architecture-5.3.6.md)。

## 16. 已有测试与尚未验证的边界

### 16.1 仓库已有的针对性覆盖

这里描述测试代码的覆盖意图，不把文件存在当作本轮已执行通过。

| 测试文件 | 与本章相关的覆盖 |
| --- | --- |
| [`test_ui_save.cjs`](../../tests/test_ui_save.cjs#L103) | 相邻重复应用、失败后重试、队列、回改、迟到编辑 ACK、草稿基线、协议校验、ACL、工具、日志、状态与出口 |
| [`test_ui_socks5.cjs`](../../tests/test_ui_socks5.cjs#L1) | 独立 SOCKS5 表单、错误提示、请求/日志身份与界面反馈 |
| [`test_lifecycle_and_snapshot.py`](../../tests/test_lifecycle_and_snapshot.py#L29) | 日志归属、截断回退、稳定 flock、继承锁、快照安全、Base64 尾部、WAN 旧记录、配置冻结 |
| [`test_startup_diagnostics.py`](../../tests/test_startup_diagnostics.py#L51) | 核心失败不能报成功、启动入口返回码、退役节点、诊断输出与固件工具兼容 |
| [`test_core_readiness.py`](../../tests/test_core_readiness.py#L174) | 稳定监听采样、进程退出/身份变更、缺 UDP、陈旧 pidfile、各核心启动门槛 |
| [`test_dns_warmup.py`](../../tests/test_dns_warmup.py#L1) | 与启动次序、DNS 就绪/预解析和异步验证相关的行为 |

较早审计曾执行生命周期/快照、DNS warmup、DNS/core compatibility、DNS 状态等定向测试；该结果属于当时版本的历史验证。
本章编写没有重跑这些测试，不能将历史通过数直接升级为 `044ef42` 的全量验证结论。
当前整体验证记录以 [运维与验证](04-operations-and-verification.md) 的版本、命令和结果为准。

### 16.2 需要按证据层次看待的边界

1. **固件 CGI 原子性。** 页面单 POST 不证明每个 DBus 字段原子落库；截断降级后的双读只能证明两次观察一致。
2. **跨客户端并发。** 页面队列只管当前页面；后端锁和请求身份承担更外层控制，但不能阻止其他页面持续写设置。
3. **服务切换回滚。** 快照失败能保旧服务；停旧之后失败则清理关闭，目前没有完整的旧运行配置恢复事务。
4. **停止结果验收。** 正常停止的若干清理操作没有逐项强制失败传播，命令成功不代表每个现场共存资源都验收过。
5. **同名核心共存。** 主清理存在按进程名终止，与其他独立核心实例共存时需实机核对。
6. **DNS 重载。** `restart_dnsmasq()` 的服务命令返回与 dnsmasq 实际端口所有权、真实查询成功是不同证据。
7. **用户脚本。** 前/后置脚本同步执行且缺少统一超时，能拖长生命周期，非零返回也不是统一失败条件。
8. **异步状态发布。** revision/generation 过滤降低旧探针污染风险，但检查与发布的强原子性应按具体实现评估。
9. **UI 测试环境。** Node 仿真验证脚本状态机，不覆盖实际 Merlin HTTP 并发容量、浏览器布局、屏幕阅读器和固件所有版本。
10. **网络可用性。** 监听存在、本地规则就绪、HTTP 延迟、出口 IP 和 UDP 规则包数不能替代远端 UDP 端到端实测。

对 Xray + Reality 用户，主应用是否成功应依次看对应启停 ID 的退出码、所属核心监听、DNS/UDP 状态，再结合实际业务验证。
如果 UDP 档位就绪但 QUIC 仍失败，还要继续检查流控、服务端和具体 UDP/443 策略，不能只在 UI 保存或国内外 IP 显示层找原因。
