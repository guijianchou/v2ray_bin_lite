# 5.3.2 退役功能残留复核与修复

范围为主目录 `shadowsocks/`。Source 仅作上游对照，不修改；5.3.2 单独交付。本轮先复核上次发现，再实施清理，没有连接路由器，也没有提交或推送 Git。

## 再验证与修复

| 问题 | 修前证据 | 最终处理 |
| --- | --- | --- |
| 旧 koolgame 仍可编辑和应用 | 完整页面的示例旧节点可提交 `type=2`，后端停止现有代理后拒绝启动 | 节点显示“已退役”；保留查看、删除、关闭插件和改选普通节点。表单、列表按钮及直接函数调用均拒绝新增、编辑和启用，不再发送启动请求。 |
| 订阅重建旧加速字段 | 普通 SS 导入写 9 个旧字段；再次更新重新写两个关闭开关 | 删除新建/更新路径中的旧字段及变量；排序前调用共享迁移，清理 13 类旧节点选项，停止复制负载均衡字段。 |
| 负载均衡前端死代码 | action=12、hint52 无调用方；`use_lb/weight/lbmode` 读取无消费者 | 删除提示、帮助及无用读取；旧键删除清单保留。 |
| DNS 旧类型残留 | 方案 8 名称仍是“koolgame内置”；残留字段可隐藏正常 DNS 进程 | 名称改为直连 DNS；显式当前协议类型优先，只有缺少类型时才按历史字段识别。退役/未知类型不显示代理 DNS 工作中。 |
| 安装/恢复保留无功能设置 | 原安装只关闭 HAProxy，恢复可重新带回旧加速键 | `ss_migrate.sh` 精确删除上游确认的全局键及带数字编号的旧节点选项。保留未知扩展键、节点资料、身份和分组。 |
| 卸载遗留软链接 | S99socks5.sh 与五个 binary 别名在删除目标后留下断链 | 仅处理指向插件目标的绝对/相对软链，支持断链及 `/koolshare` 本身为软链。同名外部文件、目录和链接保留；安装修正插件旧别名。binary chmod 收窄到分发清单。 |
| 旧文件仍可能重新分发 | 无调用的 `ss_fix_conf.sh` 仍在包内；暂存区还保存退役页面/程序 | 删除旧迁移脚本、无引用 gameV2 图标；从索引定向移除上述文件及此前四个退役文件。本地打包拒绝退役脚本/页面/图标，路由器重打包过滤退役脚本。 |

迁移只删除已确认的旧字段，不按 `ss_*`、`udp_*` 或 `kcp*` 等宽泛前缀清空。旧上游 MTU 开关也已确认只由退役 koolgame 生成器消费，加入精确清单。

## 必须保留的引用

- `ss_lb_port` 与 HAProxy 本地旧节点识别；`xagg_meta/xagg_数字` 的聚合拒绝；koolgame 身份与后端退役保护。它们用于阻止旧数据被当作正常代理执行。
- 节点删除时的旧字段清单，以及安装/卸载删除旧文件的名称。
- 订阅 `group`、Xray `kcpSettings`、SS 游戏模式、当前 UDP/QUIC、SSH 跳过和 HY2 设置。Hysteria2 保存强制 UDP=0 保持原约定。
- 用户 `P*.sh` 在升级时仍按原流程备份恢复；本轮没有修改原有卸载整个插件目录的行为。

## 验证与交付

- `wsl --exec python3 -m unittest discover -s tests -v`：116 项通过，包括迁移、配置恢复、订阅、打包、旧节点拒绝、SSH、UDP/QUIC 和启动失败路径。
- `node tests/test_ui.cjs` 与 `node tests/test_ui_save.cjs`：通过；保存行为覆盖 17 组场景。
- 25 个 Shell 脚本通过 `bash -n`；新增迁移 helper 另通过 dash 语法检查。没有在固件 BusyBox 上执行。
- Edge 完整页面示例验证通过：退役节点直接调用绕过按钮时无写请求，可关闭插件、删除及改选普通节点；普通节点可编辑。此前五项布局修复、DNS 键盘切换、窗口缩放、Hysteria2 保存 UDP=0 均保持，页面 JavaScript 异常为 0。
- `git -c core.autocrlf=false diff --check` 通过；六个明确退役路径已从索引移除，其它暂存状态保留。
- `python3 tools/build_package.py build --output dist/shadowsocks-5.3.2.tar.gz` 成功。包内 80 个文件、14 个目录，共 94 项；逐文件与当前 `shadowsocks/` 内容一致，25 个 binary 与 Source 的适配构建及校验值一致，Hysteria2 为 v2.14.0。
- 归档不含 HAProxy、client_linux_arm5、koolgame、pdu、speederv1/2、udp2raw，亦无退役脚本、页面和 gameV2 图标；脚本使用 LF、无 BOM，三个 helper 均为 0755。校验清单与 SHA256 sidecar 一致。

交付：`dist/shadowsocks-5.3.2.tar.gz`，23,286,324 字节。

```text
SHA256 a7bdf898d4057086ae20e6288f020eea447b31f6d518cf87e4726ad3deccf4b7
```

最终检查时，旧 `dist/shadowsocks-5.3.1.tar.gz` 已不在原路径；本轮没有用新源码重建或冒充旧包。

## 边界

未操作 R7000 的 DBus、iptables、ipset、挂载或网络；Shell 回归在隔离临时文件树和模拟路由器命令下执行，浏览器验证使用示例数据。真实旧内核、动态库、SSH/QUIC 链路仍需实机测试。

旧 PID/FIFO 路径只能从上游代码确认名称，无法由名称证明设备上现有文件的归属，因此没有盲删 `/tmp/fifo.file` 等通用路径。没有扫描或改写路由器上的用户自定义触发脚本。这些不应被表述成“设备所有历史残留已清零”。
