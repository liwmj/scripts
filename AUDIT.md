# 融合取舍明细

来源：

- `liwmj/scripts`：fork 自 `xdtianyu/scripts`，当前 fork 最后有效提交为 2018-09-08，内容多为 2014-2018 年脚本。
- `liwmj/deploy`：自建仓库，2026-09-08 仍有 SSL 脚本更新。

## 保留

| 来源 | 内容 | 新位置 | 理由 |
|---|---|---|---|
| deploy | `ssl/install-acme.sh` | `ssl/install-acme.sh` | 2026 年仍在维护，交互/非交互皆可用，支持阿里云/腾讯云 DNS-01、ECC 证书、Docker Nginx reload |
| deploy | `ssl/uninstall-acme.sh` | `ssl/uninstall-acme.sh` | 幂等卸载，不删除已部署证书 |
| deploy | `LICENSE` | `LICENSE` | MIT 许可 |
| 本地备份 | `kali-sleep-config-backup/*` | `linux-laptop/` | 已在真机验证：合盖不睡眠、S4 插电唤醒、WiFi monitor 自动恢复、WiFi 省电关闭；新增 `restore.sh` 一键上传。4 个文件均非品牌/发行版专属，2026-12-10 从 `kali-thinkpad/` 重命名 |
| `liwmj/macos-backup-and-restore` | 4 个 .sh + README + `sdk_personal.local.example` | `macos-backup/` | 2026-09 仍在维护，零配置 SDK 探测、明确不备份私钥/Keychain/token，脚本 `bash -n` 通过；原仓库保留不动 |

## 丢弃：liwmj/scripts 全量遗留目录

补充核查（2026-12-10）：逐文件打开 133 个文件后确认，除下表的大类理由外，
还有两条全局性理由：

- **署名归属**：这些脚本是上游 `xdtianyu/scripts` 的资产，不是本仓库作者的原创，
  整体收进自有仓库存在署名问题。真需要某个功能时应自行重写并注明来源。
- **边缘案例**：`net/url.sh`（nginx autoindex 转下载链接，5 行且用 `curl -k`）、
  `zip/d2t.sh` + `d2z.sh`（批量打包子目录，等价于单条 tar/zip 命令，且 `z2t.sh`
  中 `PARAM = "-i"` 带空格本身有 bug）——理论上仍可用，但过于 trivial 且不符合
  “与时俱进、可复用”的收录标准，故不保留。

| 内容 | 原因 |
|---|---|
| `backup/` | `backup.conf` 硬编码 gmail SMTP 账号密码占位、`/root/Dropbox`；`backup.sh` 在 `/opt` 下 `rm -r tmp`，是作者个人 VPS 备份方案 |
| `ddns/`、`le-dns/`、`lets-encrypt/` | 全部依赖作者私人服务 `ip.xdty.org`、`www.xdty.org/resolve.php`，服务已不可控；ACME v1 时代 hook 已被 acme.sh 官方 DNS 插件取代（即本仓库 `ssl/`） |
| `ip/` | 过期 GeoIP 数据库与旧 PHP 解析代码 |
| `net/` | CyanogenMod、YouTube/aria2、Transmission、DownloadHelper 等场景已过时或过私有 |
| `opensips/` | 特定软交换编译/运维脚本，非通用 |
| `nginx/` | 默认 nginx 1.10.0（2016 年），`upgrade-nginx-deb.sh` 从作者私人源 `xdty.org/dl/vps` 拉 deb；当前包管理/容器方案已替代 |
| `speedtest/`、`media/`、`sticker/`、`u2helper/`、`uploader/`、`type/` | 私人项目或一次性工具，不具通用性 |
| `ssh/` | 含一枚**真实 SSH 公钥** `authorized_keys`；`sshrc.sh`/`pam.sh` 硬编码作者 gmail 和私人回调 `xdty.org/mail.php`。最该丢弃的一类 |
| `py/`、`zip/`、`localrt.sh`、`newuser.sh`、`trcp.sh` | 上游 2015 年前后通用小脚本，功能 trivial 或已被现代工具替代 |

## 丢弃：liwmj/deploy 部分目录

| 内容 | 原因 |
|---|---|
| `os/centos6*`、`os/centos7*`、`os/centos8*`、`os/ubuntu1404*`、`os/ubuntu1604*` | EOL 发行版初始化脚本；含个人用户 `super`、私钥生成、固定镜像源、固定 SSH 端口等非通用行为 |
| `os/ubuntu2004.sh` | 虽较新，但仍包含私有用户、固定镜像、私钥分发与 SSH 改写，不可直接复用 |
| `os/manjaro-i3.sh` | 个人桌面环境初始化，过时且私有 |
| `pl/` | 上游许可证文本集合，不属于脚本资产；新仓库用根 `LICENSE` |
| `tools/SwitchySharp.crx`、`tools/wps_symbol_fonts.zip` | 二进制工具包/字体，来源与许可不适合随脚本仓库分发 |

## GitHub 执行记录（2026-12-09）

- 删除前已完整镜像备份旧 fork：`_github-backups/liwmj-scripts-fork.git`，`git fsck` 通过，HEAD `4d04ee21aaae5f7ae72d2486d2b8fd1c59915867`。
- 旧 fork 已改名为 `liwmj/scripts-fork-archive` 以释放名称，仓库仍存在，可完全恢复。
- 新建自有仓库 `liwmj/scripts`，public，默认分支 `main`，已推送 13 个文件、1 个初始提交 `5fecb09`。
- 当前 `gh` token 缺少 `delete_repo` scope，因此 `liwmj/scripts-fork-archive` 尚未删除；需补齐权限后删除，或在 GitHub 网页端删除。
- `liwmj/deploy` 本轮未改动。

## 结论

新仓库保留三类资产：

1. 仍可维护、参数化后通用的 SSL 自动化脚本。
2. 经过真机验证的 Linux 笔记本休眠唤醒与 WiFi 抓包配置样板。
3. 零配置、跨架构（Intel↔ARM）的 macOS 开发环境备份 / 恢复脚本。
