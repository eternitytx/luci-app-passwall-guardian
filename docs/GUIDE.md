# PassWall Guardian · 使用指南 / Guide

[返回首页 / README](../README.md)

OpenWrt LuCI companion for **PassWall**. Monitor HTTPS destinations through your own main SOCKS listener, test ordinary standby nodes and optionally fail over. Independent community project. **Preview** — start in monitor-only mode.

OpenWrt 的 PassWall 辅助插件。在 LuCI 的 **服务 → PassWall Guardian** 中配置。默认不探测、不切换。建议先用仅监控模式，确认检测结果和候选范围后再开启自动切换。

## 兼容范围 / Compatibility

* PassWall with unified `@global[0].node`, local `node_socks_port`, `app.sh run_socks no_run=1`, and `acl/default/global.json`. Developed against PassWall 26.12.13-r1. No PassWall 2, split TCP/UDP, shunt or load-balancer support.
* Requires LuCI Lua controllers (native or compatible bridge), Lua 5.1, UCI, nixio, jsonc, curl with SOCKS5h, timeout, flock, procd, CA certificates and iproute utilities. BusyBox flock is sufficient. If flock is missing, install it separately before using automatic switching. Some custom images include the bridge in LuCI itself. Use matching firmware feeds. If a dependency is unavailable, do not force installation.
* Candidate testing uses the installed Xray or sing-box generator for ordinary Shadowsocks, VLESS, VMess, Trojan, Hysteria2 and TUIC entries. Actual protocol and transport support depends on the installed core. A mismatching generated listener, tag or server is rejected. Not every combination has been tested.
* 只接管使用统一主节点的 PassWall。旧版分离 TCP/UDP、复杂分流、负载均衡和 PassWall 2 暂不支持。需要支持 Lua 控制器的 LuCI。不要同时运行其他自动切换程序。发现名称匹配的旧故障切换脚本时会暂停工作。

## 安装 / Installation

Download **one** archive from [Releases](https://github.com/eternitytx/luci-app-passwall-guardian/releases/tag/v0.1.0), verify the matching entry in SHA256SUMS, then copy the package to the router. Back up PassWall before enabling automatic changes. These are unsigned third-party packages. Only install after checking the source and provenance.

先安装并配置 PassWall，确认本地 SOCKS 可用。在发布页选择系统对应的安装包，核对 SHA256 后上传到路由器。下面两种命令按包管理器二选一。第三方安装包没有固件签名。

```sh
# opkg
opkg update
opkg install ./luci-app-passwall-guardian_0.1.0-r1_all.ipk
# OR apk v3
apk add --allow-untrusted ./luci-app-passwall-guardian-0.1.0-r1.apk
```

1. Open **Services → PassWall Guardian → Settings**. Toggle Chinese / English in the header. Enable monitoring and save. Wait for a cycle. Candidate checks create a temporary loopback-only proxy. One ordinary backup is sampled per healthy cycle. No node changes in monitor-only mode.
2. 检测地址每行一个，例如 `https://example.com/ 200,204`。限 1–6 个 HTTPS 域名和简单路径。不接受凭据、查询参数、端口或 IP。使用 HEAD，目标必须支持它。请只填允许检测的公开地址。未列为成功的 4xx（408 除外）等响应仅供参考，不自动认定断网。
3. Use the Nodes page to exclude entries. Exclusions use UCI IDs, which may change on subscription replacement. Configure keywords for persistent exclusions. Regions are inferred from flag emoji, common names and uppercase two-letter codes. Add aliases such as `JP=Tokyo`. Region order is a tie-breaker. Check parsed regions and cost classifications before enabling automatic switching.
4. 同地区优先会先保留当前地区，高评分优先会跨区比较，评分相同先选当前地区。评分按最近 30 次备用检测计算，80 分看平滑通过率，20 分看成功耗时。未采样排在已评分之后。流量倍率识别形如 5x、5×、5 倍，也可设置关键词。5 倍为默认门槛。高倍率应急需单独开启，普通备选必须非空且全部实测失败。启用后仍会消耗流量。普通节点连续两次验证成功后尝试退出自动应急线路。
5. **Auto mode restarts PassWall and interrupts connections.** A single target must keep failing through all retries. Before changing nodes Guardian tests the candidate against every configured target and rechecks the current route. Candidate tests run sequentially, so large lists can take time. It checks for pending edits and config changes, but cannot serialize every third-party writer. Avoid editing or updating PassWall during a switch. After commit the new live route must pass verification or Guardian attempts to restore the prior setting and restart. Rollback is best effort, not a guarantee of service. Keep independent access to the router.

## 诊断与数据 / Diagnostics and data

Enabling monitoring generates traffic to configured destinations, plus ChatGPT, Claude, Gemini and GitHub robots.txt over the main proxy, local gateway ICMP, DNS and example.com HTTPS without an explicit proxy. Transparent routing can still affect these checks. Diagnostics run roughly every three minutes or longer depending on cycle duration. They never trigger switching. Responses do not prove login, location eligibility, API quota or chat success. No external dashboard, analytics or subscription downloads. Node names and available balance / expiry come from local PassWall. Feed changes are differences in UCI IDs between samples, not billing records.

统计保存在内存，重启清零。设置保存在 `/etc/passwall-guardian.json`。若提示未完成切换，先停用服务，核对 PassWall 的主节点、连接和待处理的配置，必要时恢复备份。仅在人工确认后移走 `/etc/passwall-guardian.json.pending`，再启动服务。不要把这些文件或订阅链接发到公开 issue。

## Remove / 卸载

Disable monitoring first and wait for any active check to finish. Run `opkg remove luci-app-passwall-guardian` or `apk del luci-app-passwall-guardian`. Settings and any pending recovery record stay on disk. Uninstalling does not revert a previous successful node selection.

## Build & test

```sh
lua5.1 tests/core.lua
node --check root/www/luci-static/resources/guardian.js
python3 tools/package.py
# In a disposable Linux environment with apk-tools v3 and root-owned payload:
python3 tools/package.py apk
```

CI packages both formats on pushes. Git tags starting with v produce prereleases. No automatic router deployment. The optional integration harness is for a temporary lab copy only. Tests cover policy validation, regional priority, recovery, metered gating and simulated rollback. Real standby tests covered Xray and sing-box. Live failover, firmware upgrades and the full firmware matrix remain unverified.

MIT. Not affiliated with OpenWrt, PassWall or the monitored services.

### 保障分析

打开「保障分析」查看节点趋势、订阅通过率、今日最佳和重试详情。安装 Sidecar 网络中心后，页面还会按当前节点汇总最近 24 小时的站点探测。未安装采样器时仍可使用 Guardian 自身的统计。

「策略设置」中的自动隔离默认关闭。启用后，连续 3 次失败的备用节点暂时退出自动切换候选，复测通过后恢复。若整组均失败，仍按原顺序尝试。手动切换和主动复测保持可用。
