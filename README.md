# scripts

可复用运维脚本集合。由原来的 `liwmj/scripts`（fork）和 `liwmj/deploy` 筛选融合而来。

目标：**只保留当前仍通用、可重复执行、无私有凭证的内容**。

## 收录原则

- 过时发行版初始化脚本不收：CentOS 6/8、Ubuntu 14/16 等已 EOL。
- 私有账号、私钥、个人邮箱、特定域名/容器名不收。
- 已被上游官方工具替代的遗留脚本不收：旧 DDNS、旧 Let's Encrypt、旧 nginx 升级脚本等。
- 二进制工具包、字体、过期 GeoIP 库不收。
- 保留的脚本必须能在新机器上按 README 独立使用。

## 目录

```text
ssl/             acme.sh + DNS-01 证书签发/部署/卸载
kali-thinkpad/   Kali ThinkPad 合盖不睡眠与 S4 休眠唤醒配置示例
macos-backup/    macOS 开发环境备份 / 恢复（Intel↔ARM 换机迁移）
AUDIT.md         融合取舍明细
```

## 快速使用

```bash
# 签发并部署证书
sudo ./ssl/install-acme.sh \
  --email admin@example.com \
  --dns aliyun \
  --ali-key "$ALI_KEY" \
  --ali-secret "$ALI_SECRET" \
  --domain example.com \
  --domain api.example.com \
  --nginx-container my-nginx

# 卸载 acme.sh（保留已部署证书）
sudo ./ssl/uninstall-acme.sh

# 恢复 Kali ThinkPad 配置到指定 SSH 主机
./kali-thinkpad/restore.sh kali

# macOS 换机备份 / 恢复（详见 macos-backup/README.md）
./macos-backup/macos_backup_arm.sh ~/iCloud/
./macos-backup/macos_restore_arm2arm.sh dev_backup_xxx.tar.gz --dry-run
```

## 注意

- 不要把 AccessKey、SecretKey、邮箱、域名等敏感信息写进仓库；用命令行参数或环境变量传入。
- `kali-thinkpad/` 是具体设备配置样板，不是通用 Linux 配置；复用时请按硬件/发行版调整。
## 仓库

- 地址：https://github.com/liwmj/scripts
- 克隆：`git clone git@github.com:liwmj/scripts.git`
- 本仓库为自有仓库，不再是 fork；默认分支 `main`。
- 融合取舍见 `AUDIT.md`。
