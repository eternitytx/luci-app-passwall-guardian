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

## 两种切换策略

假设当前美国节点持续故障，可用的普通备用节点有美国 A（71 分）和日本 B（84 分）。

| 策略 | 优先验证 | 选择依据 |
| --- | --- | --- |
| **同地区优先**（默认） | 美国 A | 先尝试当前地区的节点，再考虑其他地区 |
| **高评分优先** | 日本 B | 跨地区比较评分，同分时优先当前地区 |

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
2. 在「节点排行」核对地区和倍率，排除不想使用的节点。
3. 按需选择切换策略，再开启自动切换。请勿同时运行其他自动切换程序。

> [!WARNING]
> **切换节点会重启 PassWall，中断现有连接。** 新线路验证失败时插件会尝试回退，请保留独立访问路由器的方式。自动切换和回退已通过模拟测试，尚未验证实网故障切换。

监控和诊断会产生实际流量。检测成功仅表示网络响应符合预期，不代表可以登录或使用对话服务。统计在重启后清零，设置保存在 `/etc/passwall-guardian.json`。请勿在公开 Issue 中粘贴配置或订阅链接。

---

[依赖、恢复与卸载](docs/GUIDE.md) · [构建流程](.github/workflows/build.yml) · [MIT 许可证](LICENSE)

本项目为独立社区项目，与 OpenWrt、PassWall 及被检测服务无关联。
