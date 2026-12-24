<h1 align="center">PassWall Guardian</h1>

<p align="center">在 OpenWrt 的 LuCI 面板里监控 PassWall 线路、比较备用节点，并在故障时自动切换。</p>

<p align="center">
  <a href="https://github.com/eternitytx/luci-app-passwall-guardian/actions/workflows/build.yml"><img src="https://github.com/eternitytx/luci-app-passwall-guardian/actions/workflows/build.yml/badge.svg" alt="Build"></a>
  <a href="https://github.com/eternitytx/luci-app-passwall-guardian/releases/tag/v0.1.0"><img src="https://img.shields.io/badge/preview-v0.1.0-orange" alt="Preview v0.1.0"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT"></a>
  <img src="https://img.shields.io/badge/OpenWrt-LuCI-4d9fde" alt="OpenWrt">
</p>

<p align="center">
  <a href="https://github.com/eternitytx/luci-app-passwall-guardian/releases/tag/v0.1.0">下载 v0.1.0</a> ·
  <a href="https://github.com/eternitytx/luci-app-passwall-guardian/releases">历史版本</a> ·
  <a href="docs/GUIDE.md">安装指南</a> ·
  <a href="https://github.com/eternitytx/luci-app-passwall-guardian/issues">反馈问题</a>
</p>

---

PassWall Guardian is an independent OpenWrt LuCI companion for PassWall. It monitors HTTPS destinations through your main SOCKS listener, tests ordinary standby nodes and can fail over when the current route keeps failing. [English setup guide](docs/GUIDE.md)

> [!IMPORTANT]
> 预览版适用于使用**统一主节点**的 PassWall，开发时使用 26.12.13-r1。暂不支持 PassWall 2、分离 TCP/UDP、分流节点和负载均衡。首次安装默认关闭监控和自动切换。

## 功能

| 功能 | 说明 |
| --- | --- |
| 目标监控 | 通过主线路的 SOCKS 代理，用 HEAD 请求检测 1–6 个 HTTPS 地址 |
| 备用测试 | 主线路正常时，每轮抽测一个普通备用节点，按最近 30 次检测的通过率和耗时评分 |
| 自动切换 | 同一目标连续失败后验证备用节点，再复查主线路。主线路恢复就保留原节点 |
| 应急线路 | 需单独开启，只有普通备选节点非空且全部实测失败，才会尝试高倍率节点 |
| 订阅与记录 | 查看订阅余额和到期时间（如有），追踪复查恢复、切换与回退事件 |
| 区域识别 | 从旗帜 emoji、常见名称和大写两字母代码推断，可加别名 |
| 流量倍率 | 识别 5x、5×、5 倍及自定义关键词，5 倍为默认门槛 |
| 诊断面板 | 查看 ChatGPT、Claude、Gemini、GitHub 连通性和本地网络状态，诊断结果不触发切换 |

## 保障分析与诊断

- 运行概览显示最近 60 轮首测、今日统计、最近一次各目标响应和各地区备用通过率。地区比例只统计过去一小时有明确结果的备选。
- 保障分析按路由器自然日累计，保留 60 分钟平均耗时、16 组失败复查详情和 80 条事件。首测耗时取同轮并行请求的最大值。重试恢复不会计作切换。订阅表现按普通节点的抽测次数统计。
- 策略设置中可单独开启 API 检查，默认关闭。启用后按轮次检查 api.openai.com 的 robots.txt，200 或 404 视为可达。备用验证也会检查该目标。结果不代表账号、额度或对话可用。
- 服务与诊断保留当前节点最近 60 次结果。诊断会探测默认网关、223.5.5.5、本机 DNS、example.com、百度和四个代理站点。诊断失败不会直接触发切换。
- 可批量重测普通节点。手动切换需要启用自动切换权限，在节点池选择「验证并切换」。只接受当前策略允许的普通节点，先验证再重启 PassWall，切换后复核，失败尝试回退。可能短暂断开连接。

## 三种切换策略

假设当前美国节点持续故障，可用的普通备用节点有美国 A（71 分）和日本 B（84 分）。

| 策略 | 优先验证 | 选择依据 |
| --- | --- | --- |
| **同地区优先**（默认） | 美国 A | 先尝试当前地区的节点，再考虑其他地区 |
| **高评分优先** | 日本 B | 同等健康状态下跨地区比较评分，同分时优先当前地区 |
| **不参考评分** | 视实测结果而定 | 参考近期健康状态、地区顺序和耗时，评分和订阅仍正常更新 |

线路正常时，即使其他节点评分更高，也不会因此切换。默认每轮结束后等待 60 秒，单次超时 6 秒，含首次在内最多检测 3 次，切换冷却期 120 秒。

## 快速安装

先备份 PassWall 配置，确认本地 SOCKS 可用。打开[发布页](https://github.com/eternitytx/luci-app-passwall-guardian/releases/tag/v0.1.0)，按固件的包管理器下载一个安装包和 `SHA256SUMS`。第三方安装包未签名，请核对来源，将两个文件放在路由器同一目录下，进入该目录后**只执行对应的一组命令**。

**opkg · IPK**

```sh
grep -F '  luci-app-passwall-guardian_0.1.0-r1_all.ipk' SHA256SUMS | sha256sum -c - &&
  opkg update && opkg install ./luci-app-passwall-guardian_0.1.0-r1_all.ipk
```

**apk v3 · APK**

```sh
grep -F '  luci-app-passwall-guardian-0.1.0-r1.apk' SHA256SUMS | sha256sum -c - &&
  apk add --allow-untrusted ./luci-app-passwall-guardian-0.1.0-r1.apk
```

安装后打开 **服务 → PassWall Guardian → 策略设置**，页首可切换中英文。

1. 先只开启监控并保存，在「运行概览」查看首轮结果。
2. 在「节点池」核对地区和倍率，排除不想使用的节点。
3. 按需选择切换策略，再开启自动切换。请勿同时运行其他自动切换程序。

> [!WARNING]
> **切换节点会重启 PassWall，中断现有连接。** 新线路验证失败时插件会尝试回退，请保留独立访问路由器的方式。自动切换和回退已通过模拟测试，尚未验证实网故障切换。

监控和诊断会产生实际流量。检测成功仅表示网络响应符合预期，不代表可以登录或使用对话服务。统计在重启后清零，设置保存在 `/etc/passwall-guardian.json`。请勿在公开 Issue 中粘贴配置或订阅链接。

---

[依赖、恢复与卸载](docs/GUIDE.md) · [构建流程](.github/workflows/build.yml) · [MIT 许可证](LICENSE)

本项目为独立社区项目，与 OpenWrt、PassWall 及被检测服务无关联。

### OpenAI 精选订阅（源码版 0.2）

在 Guardian 中打开「中转订阅」，点击「查看与复制链接」获取 Shadowrocket 和 Clash / Mihomo 地址。上游订阅和通过率在「节点池」中，网络诊断在「运行概览」中，保障分析在「切换记录」中。节点池展示本次订阅名单，进入「全部节点」可查看全部节点。主线路单独计分。两种模式的名称都按排名、节点原名、评分、订阅来源排列。可选择两种订阅方式。

- 勾选「订阅全部节点，按评分排序」并保存，原链接随即包含全部可转换节点，包括检测失败、未评分、高倍率和已排除节点。名称依次显示排名、节点原名、评分和订阅来源。同分时延迟低的排在前面，未评分的排在最后。更新订阅后排名和显示名可能变化。此选项不改变自动切换策略。
- 默认采用精选模式，可设置最低评分、最少样本数和数量上限。默认按评分选前 10 个普通节点，至少 80 分和 3 次样本。主线路单独统计，备用节点使用排行样本。只接受最近一小时末次检测通过的节点，已排除、高倍率和无法转换的节点会跳过。需同时监控 chatgpt.com 与 openai.com。重启后需重新采样，名单为空时返回 HTTP 503。

- Shadowrocket 使用 Base64 URI 列表。Clash / Mihomo 使用完整配置，在规则模式下，OpenAI 和境外代理可分别手选节点。局域网、常用国内域名、中国大陆 IP 和指定 Steam 下载及静态资源直连，Google、YouTube、GitHub、Steam 商店和未匹配流量走境外代理。客户端需有 GeoIP 数据。更新订阅时刷新节点和规则，不同步路由器私有列表或实时切换状态。VLESS XHTTP 需要客户端支持相应传输方式。
- 默认不开通。管理员在路由器上创建权限为 600 的 `/etc/passwall-guardian-endpoint.json`，包含三个字符串字段。将 `url` 设为完整 HTTPS 地址（不含参数），`proxy` 设为反代的直连来源 IP，`bind` 设为路由器接收请求的本地 IP。仅将订阅精确路径代理到路由器的 `/cgi-bin/guardian-feed`，保留查询参数，禁用缓存和请求日志。不要代理管理页面。
- 在面板生成密钥后才能使用。订阅包含可用凭据，使用受信任的管理连接，勿分享链接或交给在线转换服务。密钥与筛选条件保存在 `/etc/passwall-guardian-feed.json`，可在面板更换或停用。更换只能撤销后续下载，不能收回已经下载的凭据。客户端更新订阅时重新筛选，路由器切换不直接控制客户端。
