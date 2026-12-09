# macOS 备份 / 恢复（已并入 liwmj/scripts）

本目录原为独立仓库 `liwmj/macos-backup-and-restore`，2026-12-09 起并入 `liwmj/scripts/macos-backup/`。
原仓库保留不动，此处为融合后的 source of truth。

macOS 开发环境**备份 / 恢复**脚本集：换机迁移（跨架构 Intel→ARM / 同架构 ARM→ARM）一条龙。

灵感与结构参考 [xalgord/kali-backup-and-restore](https://github.com/xalgord/kali-backup-and-restore)，但面向 macOS + Homebrew 生态，并按迁移场景拆分为两套。

## 文件与场景

| 文件 | 作用 | 在哪儿跑 |
|---|---|---|
| `macos_backup_intel.sh` | 备份 **Intel** Mac 环境（生成 arm64-migration 改写包） | Intel 源机 |
| `macos_backup_arm.sh` | 备份 **Apple Silicon** Mac 环境 | ARM 源机 |
| `macos_restore_intel2arm.sh` | Intel 备份 → **ARM 新机**恢复（Rosetta/zshrc 路径改写/Intel-only 工具指引） | ARM 新机 |
| `macos_restore_arm2arm.sh` | ARM 备份 → **ARM 新机**恢复（同架构，零改写） | ARM 新机 |

> 备份脚本只生成一个 `dev_backup_<时间戳>.tar.gz`（自动打包清理），拷到新机即可。

## 快速上手

```bash
# 备份（源机）
./macos_backup_arm.sh            # 输出到脚本所在目录（可用参数指定输出目录）
./macos_backup_arm.sh ~/iCloud/  # 指定输出位置

# 恢复（新机，先 --dry-run 演练一遍）
./macos_restore_arm2arm.sh dev_backup_xxx.tar.gz --dry-run
./macos_restore_arm2arm.sh dev_backup_xxx.tar.gz --yes     # 无人值守
```

参数：`[备份包路径|解包目录]` `--yes`（跳过所有交互确认）`--dry-run`（只演练不落盘）。

## 备份了什么

- **Homebrew**：Brewfile（formulae/casks/mas）+ brew services 状态
- **语言生态**：pip/uv/conda 环境 yml、npm 全局、nvm 版本、yarn/cargo/gh/dotnet 清单
- **dotfiles**：shell/git/npm 配置、`.config/*`（nvim/clash 等）、oh-my-zsh custom、`.ssh/config`（**不含私钥**）
- **系统层**：LaunchAgents plist、iTerm2 配置、用户字体（`fonts-backup.tar.gz`）
- **登记类**：docker 镜像/容器/卷清单、emsdk 版本、手动安装 GUI 应用清单（见下）
- **手动 SDK**：`MANUAL_INSTALLS.txt`（探测结果 + 安装指引）

## 手动 SDK 探测：默认零配置

备份时**自动探测**常见手动 SDK/工具（内置通用表：Android SDK、ESP-IDF、Emscripten、
Flutter、Cocos2d-x、conda 系列、pyenv、SDKMAN、Go、Rust 等），把探测到的
[存在] 项连同版本写入 `MANUAL_INSTALLS.txt`，供新机对照重装——**日常使用无需任何配置**。

## 高级：`sdk_personal.local`（可选，docker-compose 的 `.env` 角色）

仅在自动探测表**未覆盖**的私有工具需要登记时使用：同目录放 `sdk_personal.local`，
与主脚本同目录即**自动生效**，无需改主脚本：

```
# sdk_personal.local —— 用法示例（# 开头为注释）
~/esp|ESP-IDF 系列 SDK                        # 常规探测：路径|说明
a|~/N_m3u8DL-RE*osx-arm64|N_m3u8DL-RE         # 通配探测：目录名带版本/架构时行首加 a|
```

- 备份时这些条目会写入 `MANUAL_INSTALLS.txt`（记录 `[存在]/[缺失]`），新机照单安装
- 路径写 `~/` 开头或绝对路径
- **本文件不应入库**（已加入 .gitignore）；仓库提供可提交模板：
  **`sdk_personal.local.example`** —— 拷贝一份改成自己的即可：
  `cp sdk_personal.local.example sdk_personal.local`

> 原理：主脚本启动时探测同目录 `sdk_personal.local`，逐行读取、`~/` 展开后并入探测列表。
> 纯数据文件、不执行代码，比放 .sh 更安全。

## 手动安装 GUI 应用是怎么检测的（manual-apps/）

不写死任何应用名，恢复/换机时对新机器同样有效，规则（运行时推导）：

```
/Applications + ~/Applications 全部 .app
  − Apple 系统应用     （Bundle ID 前缀 com.apple.*）
  − brew cask 已装的   （扫 Caskroom 实装 .app 名做归一化比对）
  − App Store 已装的   （mas 可用时按名比对）
= 手动安装的 GUI 应用  → 记录 名称 | BundleID | 版本 | 来源
```

输出 `manual-apps/manual_apps.txt`，新机按清单重装（brew 有同名 cask 的直接
`brew install --cask <名>`）。

### 检测边界（重要，使用前请读）

**能查到的**（全自动，零配置）：
- 位于 `/Applications` 或 `~/Applications` 的 `.app`，且非 Apple 系统应用、
  非 brew cask、非 App Store（已装 mas 且登录时）；带名称/BundleID/版本
- 来源信息：优先 WhereFroms（浏览器下载 URL）；缺失时回退 quarantine
  下载标记（可得到来源应用+日期，如 `quarantine: Edge @ 2026-09-01`）

**查不到的 / 已知盲区**：
| 盲区 | 说明 |
|---|---|
| 无 `.app` 的解压/绿色工具 | MDC、N_m3u8DL-RE 这类 zip 解压即用的目录工具不在 /Applications，GUI 检测不覆盖；属手动 SDK 探测范畴（见下） |
| 非标准位置的 .app | 只扫 `/Applications` 与 `~/Applications` 顶层；其他盘/自定义目录/子文件夹内不扫 |
| 来源信息 | 拖拽安装或 quarantine 已被系统清除的 .app：存在性可查，来源标 `(未知来源)` |
| App Store 应用 | mas 未装/未登录时无法排除，会落入手装清单（归类不准） |

### 手动 SDK 探测的边界

内置自动探测表（Android/ESP-IDF/Emscripten/Flutter/Cocos/conda/pyenv/SDKMAN/Go/Rust）
覆盖常见 SDK；**表外私有工具**（如 MDC、N_m3u8DL-RE 等解压型工具）只能通过
`sdk_personal.local` 登记（见上节）——零配置无法穷尽任意私有工具形态。

## 网络代理

默认直连。需要代理时自动探测常见本地代理端口
（`7897 → 7892 → 7890 → 1087 → 1080`），命中即启用；也可显式指定：

```bash
PROXY_PORT=7897 ./macos_backup_arm.sh
```

## 安全与凭证

备份包**不含**：SSH 私钥、Keychain、gh/token、代理订阅、IDE 登录态。
这些请手动迁移（恢复脚本结尾有逐项提醒）。

## 声明

仅供个人换机迁移参考；恢复会覆盖目标机同名配置，请在**新机器**上执行，
重要数据自行备份。作者不对误用后果负责。
