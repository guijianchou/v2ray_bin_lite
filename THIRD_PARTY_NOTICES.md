# 第三方组件声明

本仓库的自有代码（插件脚本的本仓库改动、`tests/`、`tools/`、`docs/` 及文档）以
GPLNC-1.0（PerryLink edition, revised 2026-12-21；
`LicenseRef-PerryLink-GPLNC-1.0`）发布，见 [LICENSE](LICENSE) 与
[NOTICE](NOTICE)。GPLNC-1.0 是 GPLv3 衍生的 source-available 协议，
NC 指 No Claude（非 NonCommercial）：不向 Anthropic, PBC 及协议定义的
Excluded Party 授予任何权利，被许可人也不得使用 Claude / Anthropic 工具
处理本作品；非排除方的商业使用不受此限制。

下列第三方组件不属于 GPLNC-1.0 的覆盖范围，各按其原协议分发，
本声明不改变、也不收回原作者已经授予的权利。离线包对这些 binary
是聚合分发（mere aggregation）。

## 上游脚本

插件脚本衍生自 fancyss / cary-sas 的 v2ray_bin，上游仓库未附 LICENSE，
相关代码版权归原作者所有；本仓库的改动部分按 GPLNC-1.0 发布。

- fancyss：https://github.com/hq450/fancyss
- v2ray_bin：https://github.com/cary-sas/v2ray_bin

## 打包 binary（`shadowsocks/bin/`，版本见 tools/binary-manifest.json）

| binary | 上游项目 | 协议 |
| --- | --- | --- |
| anytls | [anytls-go](https://github.com/anytls/anytls-go)（本仓库固定构建，见 tools/anytls/build-lock.json） | 上游未声明，以原项目为准 |
| base64_encode | fancyss / v2ray_bin 随包工具 | 上游未声明，以原项目为准 |
| cdns | fancyss / v2ray_bin 随包工具 | 上游未声明，以原项目为准 |
| chinadns | [ChinaDNS](https://github.com/clowwindy/ChinaDNS) | GPL-3.0 |
| chinadns-ng | [chinadns-ng](https://github.com/zfl9/chinadns-ng) | AGPL-3.0-only |
| chinadns1 | fancyss / v2ray_bin 随包工具 | 上游未声明，以原项目为准 |
| dns2socks | [dns2socks](https://github.com/phuslu/dns2socks) | BSD-3-Clause |
| dnsmasq | [dnsmasq](https://thekelleys.org.uk/dnsmasq/doc.html) | GPL-2.0-or-later |
| haveged | [haveged](https://github.com/jirka-h/haveged) | GPL-3.0 |
| httping | [httping](https://github.com/folkertvanheusden/httping) | 以原项目为准 |
| https_dns_proxy | [https_dns_proxy](https://github.com/aarond10/https_dns_proxy) | 以原项目为准 |
| hysteria | [Hysteria](https://github.com/apernet/hysteria) | MIT |
| jq | [jq](https://github.com/jqlang/jq) | MIT |
| koolbox | koolshare 随包工具 | 上游未声明，以原项目为准 |
| naive | [NaïveProxy](https://github.com/klzgrad/naiveproxy) | BSD-3-Clause |
| obfs-local | [simple-obfs](https://github.com/shadowsocks/simple-obfs) | GPL-3.0 |
| resolveip | MariaDB / MySQL 工具 | GPL-2.0 |
| rss-local | [shadowsocks-rust](https://github.com/shadowsocks/shadowsocks-rust) | MIT |
| rss-redir | [shadowsocks-rust](https://github.com/shadowsocks/shadowsocks-rust) | MIT |
| smartdns | [SmartDNS](https://github.com/pymumu/smartdns) | GPL-3.0 |
| ss-curl | [curl](https://github.com/curl/curl) | curl license（MIT 式） |
| ss-local | [shadowsocks-libev](https://github.com/shadowsocks/shadowsocks-libev) | GPL-3.0-or-later |
| ss-redir | [shadowsocks-libev](https://github.com/shadowsocks/shadowsocks-libev) | GPL-3.0-or-later |
| ss-tunnel | [shadowsocks-libev](https://github.com/shadowsocks/shadowsocks-libev) | GPL-3.0-or-later |
| trojan-go | [trojan-go](https://github.com/p4gefau1t/trojan-go) | GPL-3.0 |
| xray | [Xray-core](https://github.com/XTLS/Xray-core) | MPL-2.0 |

各 binary 的确切版本、来源路径与哈希见
[tools/binary-manifest.json](tools/binary-manifest.json)。
GPL/AGPL 组件的对应源码可从上表上游项目获取。
