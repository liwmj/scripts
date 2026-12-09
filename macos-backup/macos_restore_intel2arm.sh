#!/bin/bash
# ============================================================
# 恢复脚本：Intel → Apple Silicon 迁移版 v1.0 — 2026-09-07
# 场景: Intel Mac 备份包 → ARM (Apple Silicon) 新机恢复
# 配套: macos_backup_intel.sh 的备份产物（在 ARM 新机上运行本脚本）
# 特色: Rosetta 2 / zshrc 路径改写(arm64-migration) / Intel-only 工具第二套 brew 指引
# 模式参考: https://github.com/xalgord/kali-backup-and-restore
# 用法: ./macos_restore_intel2arm.sh [备份包路径|解包目录] [--yes] [--dry-run]
#   [备份包]    dev_backup_*.tar.gz 或已解包目录
#               （缺省自动取脚本同目录最新的 dev_backup_*.tar.gz）
#   --yes       跳过所有交互确认（无人值守）
#   --dry-run   只检查备份包内容与将执行的动作，不实际改动系统
# 安全设计:
#   - 每阶段默认交互确认（--yes 跳过）；建议在【新机】上运行
#   - 只处理备份内真实存在的文件（逐项 -f/-d 守卫）
#   - 恢复前显示本机信息，防止误在备份源机器上跑
#   - ssh 私钥/凭证不在包内（备份脚本安全设计），末尾有手动清单提醒
# ============================================================

set -o errexit  # 出错即停；非关键步骤各自容错
set -o pipefail
# ERR trap：失败时打印行号与命令，便于定位
trap 'rc=$?; echo "❌ 脚本在 $LINENO 行失败（退出码 $rc）: $BASH_COMMAND" >&2; exit $rc' ERR

# ----- 参数与目录 -----
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BACKUP_ARG=""
ASSUME_YES=0
DRY_RUN=0
for _a in "$@"; do
    case "$_a" in
        --yes)     ASSUME_YES=1 ;;
        --dry-run) DRY_RUN=1 ;;
        --help|-h) sed -n '2,22p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
        --*)       echo "❌ 未知参数: $_a（支持 [备份包路径|解包目录] / --yes / --dry-run）"; exit 1 ;;
        *)         BACKUP_ARG="$_a" ;;
    esac
done

# ----- 网络容错（同备份脚本：Clash 7897 可用则走代理） -----
export HOMEBREW_NO_AUTO_UPDATE=1
export HOMEBREW_NO_ENV_HINTS=1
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

# ============ 用户自定义区（通用版）============
# 手动安装 SDK/工具探测清单：每行 "路径|说明"
#   - 备份时生成 MANUAL_INSTALLS.txt（记录 [存在/缺失] + 安装指引）
#   - 目录名带版本/架构（如 xxx_osx-arm64）时行首加 "a|" 启用通配探测
#   - 个人私有项请放同目录 sdk_personal.local.sh（不入库），勿改本数组默认值
MANUAL_SDK=(
  "$HOME/esp|ESP-IDF 系列 SDK"
  "$HOME/emsdk|Emscripten SDK"
  "$HOME/flutter|Flutter SDK"
  "$HOME/cocos2d-x|Cocos2d-x 引擎"
  "$HOME/Library/Android/sdk|Android SDK（sdkmanager/NDK）"
  "$HOME/miniforge3|Miniforge3"
)

# 可选个人扩展文件（存在即加载，追加到 MANUAL_SDK）
if [ -f "$(dirname "${BASH_SOURCE[0]}")/sdk_personal.local.sh" ]; then
    # shellcheck disable=SC1091
    . "$(dirname "${BASH_SOURCE[0]}")/sdk_personal.local.sh"
fi


say()   { [ "$DRY_RUN" = 1 ] && echo "[DRY] $*" || echo "$*"; }
run()   { if [ "$DRY_RUN" = 1 ]; then echo "[DRY] 执行: $*"; else "$@"; fi; }

confirm() {
    # $1 = 描述；返回 0=继续 1=跳过
    [ "$ASSUME_YES" = 1 ] && return 0
    [ "$DRY_RUN" = 1 ] && { echo "[DRY] 阶段: $1"; return 0; }
    printf "❓ %s\n   继续 [y] / 跳过 [n] / 退出 [q]? " "$1" >&2
    read -r _ans
    case "$_ans" in
        y|Y|yes) return 0 ;;
        q|Q|exit) echo "🛑 已退出。"; exit 0 ;;
        *) echo "⏭️  跳过该阶段"; return 1 ;;
    esac
}

# ----- 定位备份包 -----
if [ -n "$BACKUP_ARG" ]; then
    BACKUP_PATH="$BACKUP_ARG"
else
    BACKUP_PATH="$(ls -t "$SCRIPT_DIR"/dev_backup_*.tar.gz 2>/dev/null | head -1 || true)"
    [ -z "$BACKUP_PATH" ] && { echo "❌ 未找到备份包，请指定: ./macos_restore_intel2arm.sh <dev_backup_xxx.tar.gz>"; exit 1; }
fi
echo "📦 备份来源: $BACKUP_PATH"

WORK="$(mktemp -d /tmp/dev_restore.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT

if [ -f "$BACKUP_PATH" ] && [[ "$BACKUP_PATH" == *.tar.gz ]]; then
    echo "🗜️  解压备份包..."
    tar -xzf "$BACKUP_PATH" -C "$WORK"
    # 进入解出的 dev_backup_* 目录
    SRC="$(find "$WORK" -maxdepth 1 -type d -name 'dev_backup_*' | head -1 || true)"
    [ -z "$SRC" ] && SRC="$WORK"
elif [ -d "$BACKUP_PATH" ]; then
    SRC="$BACKUP_PATH"
else
    echo "❌ 无法识别备份来源（需 tar.gz 或已解包目录）"; exit 1
fi
echo "✅ 备份内容目录: $SRC"

# ----- 0. 机器信息 + 防误跑确认 -----
ARCH="$(uname -m)"
HOST="$(scutil --get ComputerName 2>/dev/null || hostname)"
BREW_PREFIX=""
command -v brew &>/dev/null && BREW_PREFIX="$(brew --prefix 2>/dev/null || true)"
echo ""
echo "=============================================="
echo " 🖥️  本机信息（恢复目标）"
echo "    主机名   : $HOST"
echo "    架构     : $ARCH"
echo "    brew     : ${BREW_PREFIX:-未安装}"
echo "=============================================="
echo ""
if ! confirm "确认这是【新机器/目标机】而非备份源机器？"; then
    echo "🛑 已跳过（在备份源机器上恢复会覆盖现配置，谨慎！）"; exit 1
fi

# ----- 0.5 架构校验 + Rosetta 2（Intel→ARM 迁移专属）-----
if [ "$ARCH" != "arm64" ]; then
    echo "❌ 本脚本用于 Intel→ARM 迁移，必须在 Apple Silicon (arm64) 新机上运行（当前: $ARCH）"
    echo "   如目标仍是 Intel 机器，请直接用 dotfiles/ 恢复（同架构，无需本脚本）"
    exit 1
fi
echo "🍎 确认目标为 Apple Silicon (arm64) ✓"
# Rosetta 2：跑 Intel-only 工具与第二套 x86_64 brew 的基础
if ! /usr/bin/arch -x86_64 /usr/bin/true 2>/dev/null; then
    if confirm "安装 Rosetta 2（Intel 工具运行基础，需管理员权限）？"; then
        echo "   softwareupdate --install-rosetta --agree-to-license ..."
        if run softwareupdate --install-rosetta --agree-to-license; then
            echo "   ✅ Rosetta 2 已安装"
        else
            echo "   ⚠️ 自动安装失败（可能需 sudo），请手动执行:"
            echo "      sudo softwareupdate --install-rosetta --agree-to-license"
        fi
    else
        echo "   ⚠️ 跳过 Rosetta（后续 Intel-only 工具将无法运行）"
    fi
else
    echo "🍎 Rosetta 2 已就绪 ✓"
fi

# ----- 1. Homebrew 安装（缺失时）-----
if [ "$DRY_RUN" = 1 ]; then
    if command -v brew &>/dev/null; then say "阶段1 Homebrew: 已存在 ($(brew --prefix))"; else say "阶段1 Homebrew: 将安装"; fi
else
    if command -v brew &>/dev/null; then
        echo "🍺 Homebrew 已存在 ($(brew --prefix))，跳过安装"
    else
        echo "🍺 未检测到 Homebrew，准备安装..."
        if confirm "安装 Homebrew（官方脚本；Apple Silicon 装到 /opt/homebrew）？"; then
            echo "   如需 Intel-only 工具，稍后可在 Rosetta 终端装第二套（/usr/local）"
            /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            echo "   ✅ Homebrew 安装完成"
        else
            echo "   ⚠️ 跳过安装（后续 brew 相关步骤将不可用）"
        fi
    fi
fi

echo "📦 备份源为 Intel (x86_64)，目标为 ARM (arm64) —— 跨架构迁移流程启动"

# ----- 2. Brewfile 恢复 -----
if [ -f "$SRC/Brewfile" ]; then
    if confirm "恢复 Homebrew 软件（brew bundle install，含 casks；mas 条目需已登录 App Store）？"; then
        if command -v brew &>/dev/null; then
            echo "🍺 执行 brew bundle install（可能较久，请耐心）..."
            if run brew bundle install --file="$SRC/Brewfile"; then
                echo "   ✅ brew bundle 完成"
            else
                echo "   ⚠️ brew bundle 部分失败——常见原因：网络/代理、mas 未登录、个别包无本架构版本"
                echo "      修复后重跑: brew bundle install --file=$SRC/Brewfile"
            fi
        else
            echo "   ⚠️ 无 brew，跳过 Brewfile（先安装 Homebrew 再重跑）"
        fi
    fi
else
    echo "ℹ️ 备份内无 Brewfile，跳过"
fi

# ----- 3. dotfiles 恢复（含 arm64 路径改写）-----
if [ -d "$SRC/dotfiles" ]; then
    if confirm "恢复 dotfiles 到 ~/？（.zshrc/.gitconfig/.config/* 等；会覆盖同名文件）"; then
        # 架构自适应：Apple Silicon + 备份含 arm64-migration 且 zshrc 含 /usr/local → 用改写版
        ZSHRC_SRC="$SRC/dotfiles/.zshrc"
        ZPROFILE_SRC="$SRC/dotfiles/.zprofile"
        if [ "$ARCH" = "arm64" ]; then
            if [ -f "$SRC/arm64-migration/zshrc.arm64" ]; then
                echo "🍎 检测到 Apple Silicon + ARM 迁移包 → .zshrc 采用路径改写版 (arm64-migration/zshrc.arm64)"
                ZSHRC_SRC="$SRC/arm64-migration/zshrc.arm64"
                [ -f "$SRC/arm64-migration/zprofile.arm64" ] && ZPROFILE_SRC="$SRC/arm64-migration/zprofile.arm64"
            elif [ -f "$SRC/dotfiles/.zshrc" ] && grep -q "/usr/local/" "$SRC/dotfiles/.zshrc" 2>/dev/null; then
                echo "🍎 Apple Silicon 但备份无 ARM 改写版 → 现场替换 .zshrc 中 /usr/local→/opt/homebrew"
                ZSHRC_SRC="$(mktemp /tmp/zshrc.arm64.XXXXXX)"
                sed 's|/usr/local/|/opt/homebrew/|g' "$SRC/dotfiles/.zshrc" > "$ZSHRC_SRC"
                trap 'rm -f "$ZSHRC_SRC"; rm -rf "$WORK"' EXIT
            fi
        fi
        echo "📋 复制 dotfiles（隐藏文件；Finder 需 ⌘⇧. 查看）..."
        run mkdir -p "$HOME"
        run cp -R "$SRC/dotfiles/." "$HOME/" || echo "   ⚠️ dotfiles 复制失败（部分文件可能未复制）"
        # zshrc/zprofile 覆盖为架构适配版（普通 dotfiles 复制已包含，这里按需覆写）
        if [ "$ZSHRC_SRC" != "$SRC/dotfiles/.zshrc" ]; then
            run cp -f "$ZSHRC_SRC" "$HOME/.zshrc" || echo "   ⚠️ .zshrc 覆写失败"
            echo "   ✅ ~/.zshrc 已用 ARM 适配版"
        fi
        if [ -f "$ZPROFILE_SRC" ] && [ "$ZPROFILE_SRC" != "$SRC/dotfiles/.zprofile" ]; then
            run cp -f "$ZPROFILE_SRC" "$HOME/.zprofile" || echo "   ⚠️ .zprofile 覆写失败"
            echo "   ✅ ~/.zprofile 已用 ARM 适配版"
        fi
        # oh-my-zsh custom（主题/插件）
        if [ -d "$SRC/dotfiles/.oh-my-zsh/custom" ]; then
            echo "✨ 恢复 oh-my-zsh custom..."
            run mkdir -p "$HOME/.oh-my-zsh/custom"
            run cp -R "$SRC/dotfiles/.oh-my-zsh/custom/." "$HOME/.oh-my-zsh/custom/" || echo "   ⚠️ oh-my-zsh custom 恢复失败"
        fi
        echo "   ⚠️ 提醒: .ssh/config 已恢复但【不含私钥】；clash 配置已恢复但订阅需重新导入"
    fi
else
    echo "ℹ️ 备份内无 dotfiles，跳过"
fi

# ----- 4. LaunchAgents -----
if [ -d "$SRC/launchagents" ] && ls "$SRC"/launchagents/*.plist >/dev/null 2>&1; then
    if confirm "恢复 LaunchAgents plist（复制到 ~/Library/LaunchAgents，暂不自动 load）？"; then
        run mkdir -p "$HOME/Library/LaunchAgents"
        run cp -f "$SRC"/launchagents/*.plist "$HOME/Library/LaunchAgents/" || echo "   ⚠️ plist 复制失败"
        echo "   ✅ $(ls "$SRC"/launchagents/*.plist | wc -l | tr -d ' ') 个 plist 已复制"
        echo "   ⚠️ 部分 plist 可能绑定旧机绝对路径，建议重启系统让 launchd 重新加载；"
        echo "     或手动: launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/<名字>.plist"
    fi
else
    echo "ℹ️ 备份内无 launchagents，跳过"
fi

# ----- 5. iTerm2 -----
if [ -f "$SRC/iterm2-profile.plist" ]; then
    if confirm "导入 iTerm2 配置（defaults import，重启 iTerm 生效）？"; then
        run defaults import com.googlecode.iterm2 "$SRC/iterm2-profile.plist" && \
            echo "   ✅ iTerm2 配置已导入" || echo "   ⚠️ iTerm2 导入失败（可能未装 iTerm2）"
    fi
fi

# ----- 5.5 字体恢复（备份含 fonts-backup.tar.gz 时）-----
if [ -f "$SRC/fonts-backup.tar.gz" ]; then
    if confirm "恢复用户字体（解压 fonts-backup.tar.gz → ~/Library/Fonts）？"; then
        run mkdir -p "$HOME/Library/Fonts"
        if [ "$DRY_RUN" = 1 ]; then
            echo "[DRY] 解压字体 → ~/Library/Fonts"
        else
            tar -xzf "$SRC/fonts-backup.tar.gz" -C "$HOME/Library/Fonts" 2>/dev/null && \
                echo "   ✅ 字体已恢复 ($(ls "$HOME/Library/Fonts" | wc -l | tr -d ' ') 个)" || \
                echo "   ⚠️ 字体恢复失败"
        fi
    fi
fi

# ----- 6. Node 生态（nvm + npm + yarn）-----
if [ -f "$SRC/nvm_versions.txt" ] && [ -s "$SRC/nvm_versions.txt" ]; then
    if confirm "恢复 Node（nvm 安装备份中的版本列表）？"; then
        # ⚠️ 整个阶段放子 shell + set +e：nvm.sh 在 set -e 下 source 非交互环境可能退出
        #    且本机可能未装 nvm（~/.nvm 为空）——子 shell 内失败不影响主脚本
        (
            set +e
            export NVM_DIR="$HOME/.nvm"
            # 兼容常见 nvm.sh 位置（brew 安装 / 官方安装）
            _nvm_sh=""
            for _cand in "$NVM_DIR/nvm.sh" "/opt/homebrew/opt/nvm/nvm.sh" "/usr/local/opt/nvm/nvm.sh"; do
                if [ -s "$_cand" ]; then _nvm_sh="$_cand"; break; fi
            done
            if [ -n "$_nvm_sh" ]; then
                # shellcheck disable=SC1090
                . "$_nvm_sh"
            fi
            if command -v nvm >/dev/null 2>&1; then
                while read -r _nv; do
                    [ -z "$_nv" ] && continue
                    echo "   nvm install $_nv ..."
                    run nvm install "$_nv" >/dev/null 2>&1 || echo "   ⚠️ nvm install $_nv 失败"
                done < "$SRC/nvm_versions.txt"
                _latest="$(grep -v '^$' "$SRC/nvm_versions.txt" | tail -1)"
                if [ -n "$_latest" ]; then
                    run nvm alias default "$_latest" >/dev/null 2>&1 || true
                fi
            else
                echo "   ⚠️ 未检测到 nvm（~/.nvm/nvm.sh 与 brew opt 路径均无）"
                echo "      → 先安装 nvm（brew install nvm 或官方脚本），重开终端后重跑本脚本即可"
            fi
        )
    fi
fi

if [ -f "$SRC/npm_global_packages.txt" ] && [ -s "$SRC/npm_global_packages.txt" ]; then
    if confirm "恢复 npm 全局包？"; then
        if command -v npm &>/dev/null; then
            echo "   npm install -g $(tr '\n' ' ' < "$SRC/npm_global_packages.txt")"
            run npm install -g $(tr '\n' ' ' < "$SRC/npm_global_packages.txt") || echo "   ⚠️ 部分包安装失败（个别包可能需特定 node 版本）"
        else
            echo "   ⚠️ npm 不可用，跳过"
        fi
    fi
fi

if [ -f "$SRC/yarn_global_packages.txt" ] && [ -s "$SRC/yarn_global_packages.txt" ]; then
    if confirm "恢复 yarn global 包？"; then
        if command -v yarn &>/dev/null; then
            # 备份为 yarn global list 输出；提取所有 "名字@版本" 包名（兼容树形/info 两种格式），去重后逐个装
            while read -r _pkg; do
                [ -z "$_pkg" ] && continue
                _pkg="$(echo "$_pkg" | sed -E 's/@[^@]*$//')"   # 剥掉尾部 @版本（保留 @scope/name）
                case "$_pkg" in ""|"yarn"|"info") continue ;; esac
                echo "   yarn global add $_pkg ..."
                run yarn global add "$_pkg" >/dev/null 2>&1 || echo "   ⚠️ $_pkg 安装失败"
            done < <(grep -oE '[@A-Za-z0-9._~/-]+@[0-9][A-Za-z0-9._-]*' "$SRC/yarn_global_packages.txt" | sort -u)
        else
            echo "   ⚠️ yarn 不可用，跳过"
        fi
    fi
fi

# ----- 7. Python / uv / conda -----
if [ -f "$SRC/python_requirements.txt" ] && [ -s "$SRC/python_requirements.txt" ]; then
    if confirm "恢复 Python 全局包（pip install -r）？"; then
        PY_CMD=""
        for c in pip3 pip; do command -v "$c" &>/dev/null && PY_CMD="$c" && break; done
        if [ -n "$PY_CMD" ]; then
            run "$PY_CMD" install -r "$SRC/python_requirements.txt" || echo "   ⚠️ 部分包安装失败（个别包可能无本架构 wheel）"
        else
            echo "   ⚠️ pip 不可用，跳过"
        fi
    fi
fi

if [ -f "$SRC/uv_tools.txt" ] && [ -s "$SRC/uv_tools.txt" ]; then
    if confirm "恢复 uv 工具？"; then
        if command -v uv &>/dev/null; then
            while read -r _line; do
                [ -z "$_line" ] && continue
                # 取行内首个以字母/@ 开头的 token 作为工具名（兼容 "- name" 与 "name vX" 两种格式）
                _tool="$(echo "$_line" | tr ' ' '\n' | grep -E '^[A-Za-z@]' | head -1 || true)"
                [ -z "$_tool" ] && continue
                echo "   uv tool install $_tool ..."
                run uv tool install "$_tool" >/dev/null 2>&1 || echo "   ⚠️ $_tool 安装失败"
            done < "$SRC/uv_tools.txt"
        else
            echo "   ⚠️ uv 不可用，跳过"
        fi
    fi
fi

if [ -d "$SRC/conda_envs" ] && ls "$SRC"/conda_envs/*.yml >/dev/null 2>&1; then
    if confirm "恢复 conda 环境（conda env create -f 逐个导入 yml）？"; then
        CONDA_CMD=""
        command -v conda &>/dev/null && CONDA_CMD="$(command -v conda)"
        if [ -z "$CONDA_CMD" ] && [ "$ARCH" = "arm64" ]; then
            echo "   ⚠️ 未检测到 conda——Apple Silicon 建议先: brew install --cask miniforge"
        fi
        if [ -n "$CONDA_CMD" ]; then
            for _yml in "$SRC"/conda_envs/*.yml; do
                [ -f "$_yml" ] || continue
                echo "   conda env create -f $(basename "$_yml") ..."
                run "$CONDA_CMD" env create -f "$_yml" 2>/dev/null || \
                    echo "   ⚠️ $(basename "$_yml") 导入失败（环境可能已存在 → conda env update -f）"
            done
        fi
    fi
fi

# ----- 8. Rust / gh / dotnet -----
if [ -f "$SRC/cargo_packages.txt" ] && [ -s "$SRC/cargo_packages.txt" ]; then
    if confirm "恢复 cargo 全局工具？"; then
        if command -v cargo &>/dev/null; then
            while read -r _line; do
                [ -z "$_line" ] && continue
                _tool="$(echo "$_line" | awk '{print $1}')"
                case "$_tool" in "" | "warning:"* | "info:"*) continue ;; esac
                echo "   cargo install $_tool ..."
                run cargo install "$_tool" >/dev/null 2>&1 || echo "   ⚠️ $_tool 安装失败（可能需系统依赖）"
            done < "$SRC/cargo_packages.txt"
        else
            echo "   ⚠️ cargo 不可用，跳过"
        fi
    fi
fi

if [ -f "$SRC/gh_extensions.txt" ] && [ -s "$SRC/gh_extensions.txt" ]; then
    if confirm "恢复 gh CLI extensions？"; then
        if command -v gh &>/dev/null; then
            # 备份格式: 首行为 gh version 头，后续为扩展列表；只取 owner/repo 形态的首字段
            while read -r _repo; do
                echo "   gh extension install $_repo ..."
                run gh extension install "$_repo" >/dev/null 2>&1 || echo "   ⚠️ $_repo 安装失败"
            done < <(awk 'NF >= 1 && $1 ~ /\// {print $1}' "$SRC/gh_extensions.txt" | sort -u)
        else
            echo "   ⚠️ gh 不可用，跳过"
        fi
    fi
fi

if [ -f "$SRC/dotnet_global_tools.txt" ] && [ -s "$SRC/dotnet_global_tools.txt" ]; then
    echo "ℹ️ dotnet 全局工具清单在备份中：$(head -1 "$SRC/dotnet_global_tools.txt" 2>/dev/null | cut -c1-80)"
    echo "   需要时按清单逐个 dotnet tool install -g（默认跳过自动安装）"
fi

# ----- 9. Docker / MDC / emsdk（登记类，给指引不自动拉大件）-----
if [ -f "$SRC/docker_images.txt" ] && [ -s "$SRC/docker_images.txt" ]; then
    echo "🐳 docker 镜像清单（$(wc -l < "$SRC/docker_images.txt" | tr -d ' ') 条）——镜像不随包走，需要时对照拉取:"
    echo "   colima start && docker pull <镜像名>"
    head -5 "$SRC/docker_images.txt" | sed 's/^/     /'
fi
if [ -f "$SRC/mdc_config.ini" ]; then
    echo "🎬 MDC config.ini 在备份中：装好 MDC 后复制到对应目录即可（$SRC/mdc_config.ini）"
fi
if [ -f "$SRC/emsdk_active.txt" ]; then
    echo "🟢 emsdk 激活版本登记: $(tr '\n' ' ' < "$SRC/emsdk_active.txt" 2>/dev/null | cut -c1-120)"
    echo "   需要时: git clone https://github.com/emscripten-core/emsdk.git ~/emsdk && ./emsdk install <版本>"
fi

# ----- 10. MANUAL_INSTALLS 手动清单 -----
if [ -f "$SRC/MANUAL_INSTALLS.txt" ]; then
    echo ""
    echo "🧰 以下 SDK/工具 brew 管不到，请按备份中的手动清单逐步安装:"
    echo "   ${SRC}/MANUAL_INSTALLS.txt"
    echo "   （含 [存在/缺失] 状态与安装指引）"
if [ -f "$SRC/manual-apps/manual_apps.txt" ] && [ -s "$SRC/manual-apps/manual_apps.txt" ]; then
    echo "   📋 手动安装 GUI 应用清单: $SRC/manual-apps/manual_apps.txt —— 新机按清单重装（brew 有同名 cask 的直接 brew install --cask）"
fi
fi

# ----- 11. 收尾 & 凭证提醒 -----
echo ""
echo "=============================================="
echo " 🎉 恢复流程执行完毕！"
echo "=============================================="
echo ""
echo "🔐 凭证类【不在备份包内】，务必手动处理："
echo "   1. SSH 私钥  ~/.ssh/id_*（备份只含 config）；gh auth login 重新授权"
echo "   2. macOS Keychain（WiFi/App 密码）随 Apple ID 迁移"
echo "   3. clash 订阅 URL 重新导入"
echo "   4. 各 IDE/工具登录态重新登录"
echo ""
echo "🧩 Intel→ARM 迁移特有确认（MANUAL_INSTALLS.txt 中 ⚠️ 项）:"
echo "   1. x64-only 工具 → 优先找 arm64 替代版，或 Rosetta 终端跑原版"
echo "   2. 需要第二套 Intel brew 时（Rosetta 终端）:"
echo "      arch -x86_64 zsh && /bin/bash -c \"\$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)\""
echo "   3. conda 环境个别包无 arm64 版 → miniforge(arm64) 导入后按报错逐个处理"
echo ""
echo "✅ 验证清单（建议逐项打勾）:"
echo "   □ 重开终端后: brew --version / nvim --version / git --version 正常"
echo "   □ 敲 vim 打开的是 nvim（alias 已在 .zshrc）"
echo "   □ colima start 后 docker ps 正常"
echo "   □ nvim 首次启动自动装插件（lazy-lock.json 锁版本）"
echo "   □ 手动 SDK 按 MANUAL_INSTALLS.txt 装齐"
echo ""
echo "💡 没装齐的步骤可重跑本脚本（已完成的阶段会再确认一遍，选 n 跳过即可）"
