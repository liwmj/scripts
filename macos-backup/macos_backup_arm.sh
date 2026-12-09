#!/bin/bash
# ============================================================
# 开发环境完整备份脚本 ARM 源机版 v1.0 (Apple Silicon + Homebrew) — 2026-09-07
# 来源: 由 macos_backup_intel.sh 拆分（源机 = Apple Silicon，brew 前缀 /opt/homebrew）
# 配套恢复: macos_restore_arm2arm.sh（ARM→ARM 同架构换机）
# 用法: ./macos_backup_arm.sh [输出目录]
#   [输出目录] 备份产物位置（默认脚本所在目录；换机迁移建议放 iCloud/移动盘）
#   始终打包为 tar.gz 并清理原文件夹（只留压缩包）
# 与 Intel 版(v3)的差异:
#   - 源机已是 ARM：不生成 arm64-migration 改写包（路径本就 /opt/homebrew，恢复直拷 dotfiles）
#   - MANUAL_INSTALLS 按 arm64 工具记录（x64-only 项标注 Rosetta 兜底）
#   - README 恢复指引面向同架构换机（可直接调 macos_restore_arm2arm.sh）
# 能力同 v3: brew/pip/uv/conda/npm/nvm/yarn/cargo/gh/dotfiles/LaunchAgents/
#            iTerm2/docker 清单/emsdk 版本/MDC 配置
# ============================================================

set -o errexit  # 遇到错误立即退出
set -o pipefail
# ERR trap：失败时打印行号与命令，便于定位
trap 'rc=$?; echo "❌ 脚本在 $LINENO 行失败（退出码 $rc）: $BASH_COMMAND" >&2; exit $rc' ERR

# 备份脚本不应触发 brew 自动更新（formulae.brew.sh 需代理，会卡死/报错）
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ENV_HINTS=1

# 网络容错：本机直连 formulae.brew.sh / github 时好时坏（GFW 抖动）
# Clash(7897) 可用则一律走代理，避免 brew bundle 拉 API 时无限挂起
# 网络代理（可选）：默认直连；检测常见本地代理端口，命中即启用。
# 可用环境变量 PROXY_PORT 覆盖（如 PROXY_PORT=7897）；无代理环境自动跳过
_PROXY_PORT=""
for _pp in ${PROXY_PORT:-7897 7892 7890 1087 1080}; do
    if curl -s --max-time 2 -x "http://127.0.0.1:${_pp}" -o /dev/null https://www.gstatic.com/generate_204; then
        _PROXY_PORT="$_pp"
        break
    fi
done
if [ -n "$_PROXY_PORT" ]; then
    export HTTPS_PROXY="http://127.0.0.1:${_PROXY_PORT}"
    export HTTP_PROXY="http://127.0.0.1:${_PROXY_PORT}"
    export https_proxy="http://127.0.0.1:${_PROXY_PORT}"
    export http_proxy="http://127.0.0.1:${_PROXY_PORT}"
    export ALL_PROXY="http://127.0.0.1:${_PROXY_PORT}"
    export all_proxy="http://127.0.0.1:${_PROXY_PORT}"
    echo "🌐 检测到本地代理 (127.0.0.1:${_PROXY_PORT})，网络请求走代理"
fi

# ============ 用户自定义区 ============
# 手动 SDK 默认零配置：内置自动探测表已覆盖常见 SDK（Android/ESP-IDF/Emscripten/
# Flutter/Cocos/conda/pyenv/SDKMAN/Go/Rust 等），无需任何配置。
# 仅在【自动探测表未覆盖】的私有工具需要登记时，才用下面两种方式之一：
#   1) 直接追加 MANUAL_SDK（本数组，改动会入库）
#   2) 同目录 sdk_personal.local（不入库；与主脚本同目录即自动生效，
#      类似 docker-compose 的 .env；纯数据行，~ 开头路径自动展开，# 注释）
# 条目格式: "路径|说明" 常规；目录名带版本/架构时行首加 "a|"
MANUAL_SDK=()

# 加载可选个人扩展 sdk_personal.local（存在即生效）
_PERSONAL_SDK="$(dirname "${BASH_SOURCE[0]}")/sdk_personal.local"
if [ -f "$_PERSONAL_SDK" ]; then
    while IFS= read -r _line; do
        _line="$(printf '%s\n' "$_line" | sed -e 's/^[[:space:]]*//' -e 's/[[:space:]]*$//')"
        case "$_line" in ""|\#*) continue ;; esac
        MANUAL_SDK+=( "${_line/#\~/$HOME}" )   # ~/ 展开为 $HOME
    done < "$_PERSONAL_SDK"
fi


# ----- 参数与目录 -----
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
OUT_BASE="$SCRIPT_DIR"            # 输出目录（默认脚本所在目录；可用首个非 -- 参数指定）
AUTO_TAR=0
for _a in "$@"; do
    case "$_a" in
        --tar) AUTO_TAR=1 ;;
        --with-docker) AUTO_COLIMA=1 ;;
        --*)   echo "❌ 未知参数: $_a（支持 [输出目录] / --tar / --with-docker）"; exit 1 ;;
        *)     OUT_BASE="$_a" ;;
    esac
done
AUTO_COLIMA=${AUTO_COLIMA:-0}
BACKUP_DATE="$(date +%Y%m%d_%H%M%S)"
BACKUP_DIR="${OUT_BASE}/dev_backup_${BACKUP_DATE}"

echo "📁 创建备份目录: $BACKUP_DIR"
mkdir -p "$BACKUP_DIR"
cd "$BACKUP_DIR"

# ============================================================
# 1. 备份 Homebrew Bundle (Brewfile)
# ============================================================
if command -v brew &>/dev/null; then
    echo "🍺 备份 Homebrew 软件列表 (Brewfile)..."
    # 新版 brew 的 --global 已不生成 ~/.Brewfile（实测 exit 0 无文件），改用显式 --file 直写备份目录
    if brew bundle dump --file="$BACKUP_DIR/Brewfile" --force 2>/dev/null; then
        echo "   ✅ Brewfile 已保存 ($(wc -l < "$BACKUP_DIR/Brewfile" | tr -d ' ') 行)"
    else
        echo "   ⚠️ brew bundle dump 失败，跳过"
    fi
else
    echo "⚠️ 未找到 brew 命令，跳过 Homebrew 备份"
fi

# ============================================================
# 2. 备份 Python 生态（pip3/pip fallback + uv + conda）
# ============================================================
PY_CMD=""
for c in pip3 pip; do command -v "$c" &>/dev/null && PY_CMD="$c" && break; done
if [ -n "$PY_CMD" ]; then
    echo "🐍 备份 Python 全局包 ($PY_CMD freeze)..."
    "$PY_CMD" freeze > python_requirements.txt || true
    echo "   ✅ python_requirements.txt 已保存"
else
    echo "⚠️ 未找到 pip/pip3，跳过 pip 备份"
fi

# uv 工具（2024+ 主流，本机已装）
if command -v uv &>/dev/null; then
    echo "🦀 uv tool 列表..."
    uv tool list > uv_tools.txt 2>/dev/null || true
    echo "   ✅ uv_tools.txt 已保存"
fi

# conda 环境（探测常见安装路径）
CONDA_CMD=""
command -v conda &>/dev/null && CONDA_CMD="$(command -v conda)"
if [ -z "$CONDA_CMD" ]; then
    for c in "$HOME/.anaconda/bin/conda" "$HOME/anaconda3/bin/conda" "$HOME/miniforge3/bin/conda" "/opt/anaconda3/bin/conda" "/opt/miniconda3/bin/conda"; do
        [ -x "$c" ] && CONDA_CMD="$c" && break
    done
fi
if [ -n "$CONDA_CMD" ]; then
    echo "📦 导出 conda 环境 ($CONDA_CMD)..."
    mkdir -p conda_envs
    "$CONDA_CMD" env list > conda_envs/env_list.txt 2>/dev/null || true
    for env_name in $("$CONDA_CMD" env list 2>/dev/null | awk '!/^#/ && !/^$/ {print $1}'); do
        echo "   导出环境: $env_name"
        "$CONDA_CMD" env export -n "$env_name" > "conda_envs/${env_name}.yml" 2>/dev/null || true
    done
    echo "   ✅ conda 环境已保存到 conda_envs/"
else
    echo "⚠️ 未找到 conda（PATH 与常见安装路径均无），跳过 conda 导出"
fi

# ============================================================
# 3. 备份 Node.js 生态（npm parseable + nvm 版本 + yarn）
# ============================================================
if command -v npm &>/dev/null; then
    echo "📦 备份 Node.js 全局包 (npm ls parseable)..."
    # parseable 格式：每行完整路径，取 node_modules/ 后段（保留 @scope）
    npm ls -g --depth=0 --parseable 2>/dev/null | tail -n +2 | sed 's|.*node_modules/||' > npm_global_packages.txt
    echo "   ✅ npm_global_packages.txt 已保存（纯包名，每行一个）"
fi

# nvm 已装版本
if [ -d "$HOME/.nvm/versions/node" ]; then
    echo "🔁 记录 nvm 已装 Node 版本..."
    ls "$HOME/.nvm/versions/node" > nvm_versions.txt
    echo "   ✅ nvm_versions.txt: $(tr '\n' ' ' < nvm_versions.txt)"
fi

# yarn global
if command -v yarn &>/dev/null; then
    echo "🧶 备份 yarn global..."
    yarn global list --depth=0 > yarn_global_packages.txt 2>/dev/null || true
    echo "   ✅ yarn_global_packages.txt 已保存"
fi

# ============================================================
# 3.5 Rust / GitHub CLI
# ============================================================
if command -v cargo &>/dev/null; then
    echo "🦀 备份 cargo 全局工具..."
    cargo install --list > cargo_packages.txt 2>/dev/null || true
    echo "   ✅ cargo_packages.txt 已保存"
fi

if command -v gh &>/dev/null; then
    echo "🐙 备份 gh CLI extensions..."
    { gh --version | head -1; gh extension list; } > gh_extensions.txt 2>/dev/null || true
    echo "   ✅ gh_extensions.txt 已保存"
fi

# ============================================================
# 4. 备份用户配置文件 (dotfiles)
# ============================================================
echo "📋 备份用户配置文件 (dotfiles)..."

DOTFILES_LIST=(
    # --- 基础 shell ---
    ".zshrc"
    ".zprofile"
    ".bashrc"
    ".bash_profile"
    ".p10k.zsh"
    # --- git / 包管理 ---
    ".gitconfig"
    ".gitignore_global"
    ".npmrc"
    ".pip/pip.conf"
    # --- 编辑器（nvim 配置含 lazy-lock.json，可完整重建插件）---
    ".vimrc"
    ".config/nvim"
    ".ideavimrc"
    # --- ssh 仅配置不含私钥 ---
    ".ssh/config"
    # --- 代理配置---
    ".config/clash"
    # --- AI / 其他工具 ---
    ".config/opencode"
    ".config/yarn"
    ".config/bat"
    ".config/ripgrep"
    ".config/fd"
    ".config/exa"
    ".aliases"
    ".functions"
    ".exports"
    ".env"
    # --- 命令历史（⚠️ 含敏感命令可能，备份包外传前请自查）---
    ".zsh_history"
    ".bash_history"
)

DOTFILES_DIR="${BACKUP_DIR}/dotfiles"
mkdir -p "$DOTFILES_DIR"

for item in "${DOTFILES_LIST[@]}"; do
    src="$HOME/$item"
    dest="$DOTFILES_DIR/$item"
    if [ -e "$src" ]; then
        mkdir -p "$(dirname "$dest")"
        cp -LR "$src" "$dest" 2>/dev/null || echo "   ⚠️ 部分文件复制失败（可能含断链/权限问题）: $item"   # -L 跟随符号链接, -R 递归
        echo "   ✅ 已备份: $item"
    else
        echo "   ⚠️ 跳过（不存在）: $item"
    fi
done

# oh-my-zsh custom（主题 powerlevel9k + 插件，排除 example 占位）
if [ -d "$HOME/.oh-my-zsh/custom" ]; then
    echo "✨ 备份 oh-my-zsh custom（主题/插件）..."
    mkdir -p "$DOTFILES_DIR/.oh-my-zsh/custom"
    cp -R "$HOME/.oh-my-zsh/custom/themes" "$DOTFILES_DIR/.oh-my-zsh/custom/" 2>/dev/null || true
    cp -R "$HOME/.oh-my-zsh/custom/plugins" "$DOTFILES_DIR/.oh-my-zsh/custom/" 2>/dev/null || true
    [ -f "$HOME/.oh-my-zsh/custom"/*.zsh ] && cp "$HOME/.oh-my-zsh/custom"/*.zsh "$DOTFILES_DIR/.oh-my-zsh/custom/" 2>/dev/null || true
    echo "   ✅ oh-my-zsh custom 已备份"
fi

echo "   ✅ dotfiles 备份完成"

# ============================================================
# 4.5 LaunchAgents（自动化任务，重装系统必丢）
# ============================================================
if [ -d "$HOME/Library/LaunchAgents" ]; then
    echo "⚙️  备份 LaunchAgents..."
    mkdir -p launchagents
    cp "$HOME"/Library/LaunchAgents/*.plist launchagents/ 2>/dev/null || true
    echo "   ✅ $(ls launchagents | wc -l | tr -d ' ') 个 plist 已备份"
fi

# ============================================================
# 4.6 iTerm2 配置（字体/配色/profile）
# ============================================================
if [ -f "$HOME/Library/Preferences/com.googlecode.iterm2.plist" ]; then
    echo "🖥️  导出 iTerm2 配置..."
    defaults export com.googlecode.iterm2 ./iterm2-profile.plist 2>/dev/null && \
        echo "   ✅ iterm2-profile.plist 已保存" || echo "   ⚠️ iTerm2 导出失败"
fi

# ============================================================
# 4.7 手动安装软件清单（非 brew 项，Brewfile 管不到，恢复时照着装）
# ============================================================
cat > MANUAL_INSTALLS.txt << 'EOF'
============================================================
  手动安装 / 非 brew 软件清单
  生成时间: TIMESTAMP
============================================================
说明：
- brew 管理的软件由 Brewfile 自动恢复，此处不列。
- 下列为手动下载 / git clone 的 SDK 与工具，需手动重装。
- [存在] = 本次备份时检测到；[缺失] = 未检测到（新机按清单补装即可）

EOF
sed "s/TIMESTAMP/$(date)/" MANUAL_INSTALLS.txt > MANUAL_INSTALLS.txt.ts && mv MANUAL_INSTALLS.txt.ts MANUAL_INSTALLS.txt

# ---- 自动探测表：常见手动 SDK/工具（内置，零配置）----
# 字段: 探测(路径glob 或 命令)|说明|版本命令(可选；$W 运行时替换为实际路径)
_AUTO_SDKS=(
  "$HOME/Library/Android/sdk|Android SDK|ls -d \$W/ndk/* \$W/platforms/* 2>/dev/null | xargs -n1 basename | tr '\n' ' '"
  "$HOME/esp/esp-idf|ESP-IDF|git -C \$W describe --tags 2>/dev/null"
  "$HOME/emsdk|Emscripten SDK|ls -d \$W/emscripten/* 2>/dev/null | xargs -n1 basename | tr '\n' ' '"
  "$HOME/flutter|Flutter SDK|git -C \$W describe --tags 2>/dev/null"
  "$HOME/cocos2d-x-*|Cocos2d-x 引擎|basename \$W"
  "$HOME/miniforge3|Miniforge3 (conda)|\$W/bin/conda --version 2>/dev/null"
  "$HOME/miniconda3|Miniconda3 (conda)|\$W/bin/conda --version 2>/dev/null"
  "$HOME/anaconda3|Anaconda3 (conda)|\$W/bin/conda --version 2>/dev/null"
  "$HOME/.pyenv/versions|pyenv 版本|ls \$W | tr '\n' ' '"
  "$HOME/.sdkman/candidates|SDKMAN candidates|ls \$W | tr '\n' ' '"
  "go|Go 工具链|go version"
  "cargo|Rust 工具链|rustc --version"
)

# ============================================================
# 生成 MANUAL_INSTALLS.txt：自动探测 + 可选配置扩展
# ============================================================
{
    echo ""
    echo "--- 自动探测：手动安装 SDK/工具（内置通用表，零配置）---"
    _auto_n=0
    for _e in "${_AUTO_SDKS[@]}"; do
        _p="${_e%%|*}"; _r="${_e#*|}"; _d="${_r%%|*}"; _v="${_r#*|}"
        _found=0; _where=""
        case "$_p" in
            /*) # 路径/glob 探测（/ 开头）
                if ls -d $_p >/dev/null 2>&1; then _found=1; _where="$(ls -d $_p 2>/dev/null | head -1 || true)"; fi ;;
            *)  # 命令探测（PATH 内可执行）
                if command -v "$_p" >/dev/null 2>&1; then _found=1; _where="$(command -v "$_p")"; fi ;;
        esac
        [ "$_found" = 0 ] && continue
        _ver=""
        if [ -n "$_v" ]; then
            _cmd="${_v//\$W/$_where}"   # $W → 实际路径
            _ver="$($_cmd 2>/dev/null | head -1 || true)"
        fi
        echo "  [存在] $_d | $_where${_ver:+ | $_ver}"
        _auto_n=$((_auto_n + 1))
    done
    if [ "$_auto_n" = 0 ]; then
        echo "  （未检测到额外手动 SDK/工具；brew 类见 Brewfile）"
    fi
    echo ""
    echo "--- 可选配置扩展（MANUAL_SDK / sdk_personal.local，如有）---"
    if [ "${#MANUAL_SDK[@]}" -gt 0 ]; then
        for _entry in "${MANUAL_SDK[@]}"; do
            _first="${_entry%%|*}"
            case "$_first" in
                m|a|any)  # 三字段: 模式|路径|说明
                    _mode="$_first"; _p="${_entry#*|}"; _d="${_p#*|}"; _p="${_p%%|*}"
                    ;;
                *)        # 两字段: 路径|说明
                    _mode="m"; _p="$_first"; _d="${_entry#*|}"
                    ;;
            esac
            case "$_mode" in
                a|any) ls -d $_p >/dev/null 2>&1 || continue
                       echo "  [存在] $_d | $(ls -d $_p 2>/dev/null | head -1 || true)" ;;
                *)     [ -e "$_p" ] || continue
                       echo "  [存在] $_d | $_p" ;;
            esac
        done
    else
        echo "  （无；探测表外的私有工具才需要 sdk_personal.local）"
    fi
    echo ""
    echo "--- 新机安装指引 ---"
    echo "  1. brew 类 : brew bundle install --file=Brewfile"
    echo "  2. 语言生态 : 按 README_BACKUP.txt【二】执行（pip/npm/nvm/conda/cargo/gh）"
    echo "  3. 上方 [存在] 项 : 逐个装到新机对应路径（版本列作参照）"
} >> MANUAL_INSTALLS.txt
echo "   ✅ MANUAL_INSTALLS.txt 已生成"

# ============================================================
# 4.8 容器与可重装工具登记（本体不备份，登记恢复所需命令/版本）
# ============================================================
# docker 镜像清单：colima 未运行时自动启动获取（拿完即关，不打扰原本运行状态）
# ⚠️ 安全设计：只停脚本自己启动的 colima；用户本来就开着的 → 只取清单不动 VM
# ⚠️ 超时保护：colima start/stop、docker info 均加 perl alarm，防止半死状态卡死脚本
_COLIMA_STARTED=0
# 默认快速模式：colima 没跑就直接跳过（不等待不卡壳）；仅 --with-docker 时才自动启动拿清单
if [ "$AUTO_COLIMA" = 1 ] && command -v colima &>/dev/null && ! perl -e 'alarm 5; exec @ARGV' colima status >/dev/null 2>&1; then
    echo ""
    echo "⏳ colima 未运行：正在自动启动以登记 docker 镜像清单（--with-docker 模式）"
    echo "   （需 1-2 分钟，下方是启动日志——请勿中断，完成后自动继续并关闭 colima）"
    echo ""
    if perl -e 'alarm 180; exec @ARGV' colima start; then
        _COLIMA_STARTED=1
        echo "   ✅ colima 已启动（登记完自动关闭）"
    else
        echo "   ⚠️ colima 启动失败（超时/异常），跳过容器登记"
    fi
fi
if command -v docker &>/dev/null && perl -e 'alarm 10; exec @ARGV' docker info >/dev/null 2>&1; then
    echo "🐳 登记 docker 镜像/容器/卷清单..."
    docker images --format "{{.Repository}}:{{.Tag}}  {{.Size}}" > docker_images.txt 2>/dev/null || true
    docker ps -a --format "{{.Names}} | {{.Image}} | {{.Status}}" > docker_containers.txt 2>/dev/null || true
    docker volume ls -q > docker_volumes.txt 2>/dev/null || true
    echo "   ✅ 已保存 docker_images.txt / docker_containers.txt / docker_volumes.txt"
else
    echo "⚠️ docker 不可用，跳过容器登记"
fi
if [ "$_COLIMA_STARTED" = 1 ]; then
    echo "🛑 关闭本次自动启动的 colima（恢复原状态）..."
    perl -e 'alarm 120; exec @ARGV' colima stop >/dev/null 2>&1 && echo "   ✅ colima 已关闭" || echo "   ⚠️ colima 关闭超时（可稍后手动 colima stop）"
fi
# # dotnet 全局工具清单
if command -v dotnet &>/dev/null; then
    dotnet tool list -g > dotnet_global_tools.txt 2>/dev/null && echo "   ✅ dotnet 全局工具清单已保存" || true
fi
# emsdk 激活版本登记（Emscripten，本体 git 可重拉，只记版本）
if [ -f "$HOME/emsdk/emsdk" ]; then
    "$HOME/emsdk/emsdk" list --active > emsdk_active.txt 2>/dev/null && echo "   ✅ emsdk 激活版本已登记" || echo "   ⚠️ emsdk 查询失败（跳过）"
fi


# ============================================================
# （ARM 源机版：无需 arm64-migration 改写包——源机路径已是 /opt/homebrew，
#   同架构换机恢复时直接用 dotfiles/ 原件，由 macos_restore_arm2arm.sh 处理）
# ============================================================

# ============================================================
# 4.10 用户字体备份（手动安装字体，brew cask 管不到）
# ============================================================
if [ -d "$HOME/Library/Fonts" ] && [ "$(ls "$HOME/Library/Fonts" 2>/dev/null | wc -l | tr -d ' ')" -gt 0 ]; then
    echo "🔤 备份用户字体 (~/Library/Fonts)..."
    tar -czf fonts-backup.tar.gz -C "$HOME/Library/Fonts" . 2>/dev/null && \
        echo "   ✅ fonts-backup.tar.gz ($(du -h fonts-backup.tar.gz | cut -f1))" || \
        echo "   ⚠️ 字体打包失败"
else
    echo "⚠️ 无用户字体，跳过"
fi

# ============================================================
# 4.11 brew services 启用状态登记
# ============================================================
if command -v brew &>/dev/null && brew services list >/dev/null 2>&1; then
    echo "⚙️  登记 brew services 状态..."
    brew services list > brew_services.txt 2>/dev/null && \
        echo "   ✅ brew_services.txt ($(wc -l < brew_services.txt | tr -d ' ') 行)" || \
        echo "   ⚠️ brew services 查询失败"
else
    echo "⚠️ brew 不可用，跳过 brew services 登记"
fi

# ============================================================
# 4.12 手动安装 GUI 应用动态登记（开源通用，不写死任何应用名）
#   规则: /Applications + ~/Applications 全部 .app
#         − Apple 系统应用 (BundleID com.apple.*)
#         − brew cask 已装 (扫 Caskroom 实装 .app 名归一化比对)
#         − App Store 应用 (mas 可用时，双向模糊匹配防目录名≠商店名)
#   → 剩余 = 官网 dmg/手动安装 → 记录 名称 | BundleID | 版本 | 来源
# 边界: 仅扫 /Applications 与 ~/Applications；mas 未装/未登录时 MAS 应用会落入清单
# ============================================================
echo "🖥️  动态检测手动安装的 GUI 应用..."
mkdir -p manual-apps
: > manual-apps/manual_apps.txt

# brew cask 实装 .app 名集合（归一化: 小写去 空格-_.）
_cr=""
if [ -d "/opt/homebrew/Caskroom" ]; then _cr="/opt/homebrew/Caskroom"; elif [ -d "/usr/local/Caskroom" ]; then _cr="/usr/local/Caskroom"; fi
_cask_apps=""
if [ -n "$_cr" ]; then
    _cask_apps="$(find "$_cr" -maxdepth 3 -name "*.app" 2>/dev/null | sed 's|.*/||; s|\.app$||' | tr '[:upper:]' '[:lower:]' | sed 's/[-_. ]//g' | sort -u)"
fi
_norm() { echo "$1" | tr '[:upper:]' '[:lower:]' | sed 's/[-_. ]//g'; }

# App Store 商店名集合（去掉行首数字 ID 与行尾版本号）
_mas_names=""
if command -v mas &>/dev/null; then
    _mas_names="$(mas list 2>/dev/null | sed -E 's/^[[:space:]]*[0-9]+[[:space:]]*//; s/[[:space:]]*\([0-9].*\)$//' | sed '/^$/d')"
fi

_found_manual=0
for _dir in /Applications "$HOME/Applications"; do
    [ -d "$_dir" ] || continue
    for _app in "$_dir"/*.app; do
        [ -d "$_app" ] || continue
        _name="$(basename "$_app" .app)"
        _bid="$(mdls -raw -name kMDItemCFBundleIdentifier "$_app" 2>/dev/null | head -1 || true)"
        [ -z "$_bid" ] && _bid="unknown"
        case "$_bid" in com.apple.*) continue ;; esac                       # 系统应用
        if [ -n "$_cask_apps" ] && echo "$_cask_apps" | grep -qx "$(_norm "$_name")"; then
            continue                                                         # brew cask 已装
        fi
        # App Store 排除：目录名 == 商店名，或双向包含（防 目录名≠商店名），短名防误杀
        _in_mas=0
        if [ -n "$_mas_names" ]; then
            _name_l="$(echo "$_name" | tr '[:upper:]' '[:lower:]')"
            while IFS= read -r _mn; do
                [ -z "$_mn" ] && continue
                _mn_l="$(echo "$_mn" | tr '[:upper:]' '[:lower:]')"
                case "$_name_l" in
                    *"$_mn_l"*) _in_mas=1; break ;;
                esac
                if [ "${#_name}" -ge 4 ]; then
                    case "$_mn_l" in
                        *"$_name_l"*) _in_mas=1; break ;;
                    esac
                fi
            done <<MASEOF
$_mas_names
MASEOF
        fi
        [ "$_in_mas" = 1 ] && continue
        _ver="$(mdls -raw -name kMDItemVersion "$_app" 2>/dev/null | head -1 || true)"
        # 来源：优先 WhereFroms（浏览器下载 URL）；缺失则读 quarantine
        #   quarantine 格式: flags;hex时间戳;来源App;[UUID] —— 字段2=hex时间，字段3=来源应用
        _from="$(mdls -raw -name kMDItemWhereFroms "$_app" 2>/dev/null | head -c 200 || true)"
        if [ -z "$_from" ] || [ "$_from" = "(null)" ]; then
            _qa="$(xattr -p com.apple.quarantine "$_app" 2>/dev/null || true)"
            if [ -n "$_qa" ]; then
                _src="$(printf '%s' "$_qa" | awk -F';' '{print $3}')"
                _qts="$(printf '%s' "$_qa" | awk -F';' '{print $2}')"
                case "$_qts" in *[!0-9a-fA-F]*) _qts="" ;; esac   # 非纯 hex（如 UUID）视为无时间
                _qdate=""
                [ -n "$_qts" ] && _qdate="$(date -r "$((16#$_qts))" '+%Y-%m-%d' 2>/dev/null || true)"
                _from="quarantine: ${_src}${_qdate:+ @ $_qdate}"
                [ -z "$_src" ] && _from="(未知来源)"
            else
                _from="(未知来源)"
            fi
        fi
        echo "$_name | ${_bid} | ${_ver:-?} | $_from" >> manual-apps/manual_apps.txt
        _found_manual=1
    done
done
if [ "$_found_manual" = 1 ]; then
    echo "   ✅ manual-apps/manual_apps.txt ($(wc -l < manual-apps/manual_apps.txt | tr -d ' ') 个手动应用)"
else
    echo "   ✅ 未检测到非系统/非brew/非MAS 的手动应用"
fi
echo "   提示: 新机可按 manual_apps.txt 逐个重装；brew 有同名 cask 的直接 brew install --cask"

# ============================================================
# 5. 生成恢复指引文件
# ============================================================
cat > README_BACKUP.txt << 'EOF'
============================================================
              开发环境备份恢复手册（通用版）
              备份时间: TIMESTAMP
============================================================

【零】一键恢复（推荐）
    Intel 源机备份 → ARM 新机 : ./macos_restore_intel2arm.sh dev_backup_*.tar.gz --yes
    ARM 源机备份 → ARM 换机   : ./macos_restore_arm2arm.sh   dev_backup_*.tar.gz --yes
    先加 --dry-run 演练一遍；交互确认模式可逐步选择。

【一】本压缩包内容
- Brewfile / python_requirements.txt / uv_tools.txt / conda_envs/
- npm_global_packages.txt / nvm_versions.txt / yarn_global_packages.txt
- cargo_packages.txt / gh_extensions.txt / dotnet_global_tools.txt
- docker_images.txt / docker_containers.txt / docker_volumes.txt / emsdk_active.txt
- dotfiles/（全部配置文件，含隐藏文件）    - launchagents/（LaunchAgents plist）
- iterm2-profile.plist / fonts-backup.tar.gz（用户字体）
- brew_services.txt / manual-apps/（手动安装 GUI 应用动态登记）
- MANUAL_INSTALLS.txt（手动 SDK 探测结果 + 安装指引）

【二】手动恢复步骤（不用恢复脚本时）
1. 解压: tar -xzf dev_backup_*.tar.gz
2. 装 Homebrew: /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
3. brew bundle install --file=Brewfile（mas 条目需先登录 App Store）
4. cd dotfiles && cp -R . ~/        （⚠️ 不含 ssh 私钥，安全设计）
5. LaunchAgents: cp launchagents/*.plist ~/Library/LaunchAgents/ → 重启加载
6. iTerm2: defaults import com.googlecode.iterm2 iterm2-profile.plist
7. 字体: tar -xzf fonts-backup.tar.gz -C ~/Library/Fonts
8. 语言生态: pip3 install -r python_requirements.txt；npm/nvm/yarn/conda/cargo/gh 按各自清单
9. 手动 SDK: 对照 MANUAL_INSTALLS.txt 逐个安装

【三】凭证类手动迁移（压缩包不含！）
    SSH 私钥 / gh auth login / macOS Keychain / 代理订阅 / 各 IDE 登录态

【四】验证清单
    □ brew/nvim/git 正常    □ 语言运行时可用    □ colima start 后 docker ps 正常
    □ nvim 首次启动自动装插件    □ 字体已生效    □ 手动 SDK 装齐

【五】FAQ
    Q brew 下载卡住?   A 开代理后重试（脚本支持 PROXY_PORT 指定代理端口）
    Q 个别工具无本架构版? A 找替代版，或装 Rosetta（Intel 软件运行基础）
    Q conda 导入报缺包? A 该包无对应架构版，conda install 替代品

EOF

sed "s/TIMESTAMP/$(date)/" README_BACKUP.txt > README_BACKUP.txt.ts && mv README_BACKUP.txt.ts README_BACKUP.txt
echo "📄 已生成恢复指引 README_BACKUP.txt"

# ============================================================
# 6. 打包 tar.gz 并清理原文件夹（只留压缩包）
# ============================================================
cd "$OUT_BASE"
echo "⏳ 正在打包（目录较大时需数十秒，请勿中断）..."
# 磁盘空间预检：所需 ≈ 源目录大小 + 20% 余量
_src_kb=$(du -sk "$BACKUP_DIR" 2>/dev/null | awk '{print $1}')
_need_kb=$(( ${_src_kb:-0} * 12 / 10 ))
_free_kb=$(df -k "$OUT_BASE" 2>/dev/null | awk 'NR==2 {print $4}')
if [ -n "$_free_kb" ] && [ "${_free_kb:-0}" -lt "$_need_kb" ]; then
    echo "❌ 磁盘空间不足：需要约 $((_need_kb/1024))MB，可用 $((_free_kb/1024))MB" >&2
    echo "   备份目录保留在: $BACKUP_DIR（未删除）" >&2
    exit 1
fi
# 原子写：先写 .tmp，校验通过后再改名；中途中断不会留下假的完整包
_tar_tmp="${BACKUP_DIR}.tar.gz.tmp"
rm -f "$_tar_tmp"
if tar -czf "$_tar_tmp" "$(basename "$BACKUP_DIR")"; then
    if tar -tzf "$_tar_tmp" >/dev/null 2>&1; then
        mv -f "$_tar_tmp" "${BACKUP_DIR}.tar.gz"
        rm -rf "$BACKUP_DIR"
        echo "📦 已打包并清理原文件夹: ${BACKUP_DIR}.tar.gz"
    else
        echo "❌ 压缩包校验失败，保留原目录，删除残包" >&2
        rm -f "$_tar_tmp"
        exit 1
    fi
else
    echo "❌ 打包失败，保留原目录，删除残包" >&2
    rm -f "$_tar_tmp"
    exit 1
fi
echo "📦 已打包并清理原文件夹: ${BACKUP_DIR}.tar.gz"
echo "   （只保留压缩包，方便拷贝到 iCloud/移动盘）"

# 6.5 清理历史中断残留（上次备份中途退出留下的 dev_backup_* 文件夹）
# 已有压缩包 → 直接删重复文件夹；无压缩包 → 补压缩保留后再删。保证目录只留 .tar.gz
for _old in "$OUT_BASE"/dev_backup_*/; do
    [ -d "$_old" ] || continue
    _old="${_old%/}"
    # 跳过正在写入的目录（最近 10 分钟内有改动 → 可能另一个实例在用）
    if [ -n "$(find "$_old" -maxdepth 0 -mmin -10 2>/dev/null)" ]; then
        echo "⏭️ 跳过可能正在使用的残留: $(basename "$_old")"
        continue
    fi
    if [ -f "${_old}.tar.gz" ]; then
        # 已有包也要校验，坏包不能作为删原目录的依据
        if tar -tzf "${_old}.tar.gz" >/dev/null 2>&1; then
            rm -rf "$_old" && echo "🗑️ 清理重复残留: $(basename "$_old")（已有有效压缩包）"
        else
            echo "⚠️ 已有压缩包损坏，先重压: $(basename "$_old")"
            mv -f "${_old}.tar.gz" "${_old}.tar.gz.broken" 2>/dev/null || true
            _need_kb=$(du -sk "$_old" 2>/dev/null | awk '{print $1}')
            _free_kb=$(df -k "$OUT_BASE" 2>/dev/null | awk 'NR==2 {print $4}')
            if [ -n "$_free_kb" ] && [ "${_free_kb:-0}" -lt $(( ${_need_kb:-0} * 12 / 10 )) ]; then
                echo "   ❌ 空间不足，跳过: $(basename "$_old")"; continue
            fi
            if tar -czf "${_old}.tar.gz.tmp" "$(basename "$_old")" && tar -tzf "${_old}.tar.gz.tmp" >/dev/null 2>&1; then
                mv -f "${_old}.tar.gz.tmp" "${_old}.tar.gz"
                rm -rf "$_old" && echo "📦 补压缩中断残留: ${_old}.tar.gz"
            else
                rm -f "${_old}.tar.gz.tmp"; echo "   ❌ 压缩失败，保留原目录: $(basename "$_old")"
            fi
        fi
    else
        echo "⏳ 补压缩历史残留: $(basename "$_old")..."
        _need_kb=$(du -sk "$_old" 2>/dev/null | awk '{print $1}')
        _free_kb=$(df -k "$OUT_BASE" 2>/dev/null | awk 'NR==2 {print $4}')
        if [ -n "$_free_kb" ] && [ "${_free_kb:-0}" -lt $(( ${_need_kb:-0} * 12 / 10 )) ]; then
            echo "   ❌ 空间不足，跳过: $(basename "$_old")"; continue
        fi
        if tar -czf "${_old}.tar.gz.tmp" "$(basename "$_old")" && tar -tzf "${_old}.tar.gz.tmp" >/dev/null 2>&1; then
            mv -f "${_old}.tar.gz.tmp" "${_old}.tar.gz"
            rm -rf "$_old" && echo "📦 补压缩中断残留: ${_old}.tar.gz"
        else
            rm -f "${_old}.tar.gz.tmp"; echo "   ❌ 压缩失败，保留原目录: $(basename "$_old")"
        fi
    fi
done

# ============================================================
echo ""
echo "🎉 备份完成！产物: ${BACKUP_DIR}.tar.gz（仅压缩包）"
echo "如需传输到新机，直接复制该压缩包到 iCloud/移动盘即可。"
