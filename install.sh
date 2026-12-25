#!/bin/bash
set -euo pipefail
unset CDPATH
version=${QUOTATWIN_VERSION:-v1.0.0}
install_dir=${QUOTATWIN_INSTALL_DIR:-$HOME/Applications}
repo=${QUOTATWIN_REPO:-shangzz2004-glitch/quota-twin}
while [[ $# -gt 0 ]]; do
    case "$1" in
        --version) version=${2:?}; shift 2;;
        --install-dir) install_dir=${2:?}; shift 2;;
        --repo) repo=${2:?}; shift 2;;
        --local-archive) QUOTATWIN_LOCAL_ARCHIVE=${2:?}; shift 2;;
        --help|-h) echo 'Usage: install.sh [--version v1.0.0|latest] [--install-dir DIR] [--repo OWNER/REPO] [--local-archive ZIP]'; exit 0;;
        *) echo "未知参数: $1" >&2; exit 1;;
    esac
done
[[ $(uname -s) == Darwin ]] || { echo '仅支持 macOS' >&2; exit 1; }
mkdir -p "$install_dir"
install_dir=$(cd -- "$install_dir" && pwd -P)
tmp=$(mktemp -d "${TMPDIR:-/tmp}/quotatwin.XXXXXX")
staged=''
backup=''
target="$install_dir/QuotaTwin.app"
committed=0
cleanup() {
    result=$?
    if [[ $committed == 0 && -n "$backup" && -e "$backup/QuotaTwin.app" ]]; then
        [[ ! -e "$target" ]] || mv "$target" "$backup/failed.app"
        mv "$backup/QuotaTwin.app" "$target"
    fi
    [[ -z "$staged" ]] || rm -rf "$staged"
    if [[ $committed == 1 && -n "$backup" ]]; then rm -rf "$backup"; fi
    rm -rf "$tmp"
    exit "$result"
}
trap cleanup EXIT
if [[ -n ${QUOTATWIN_LOCAL_ARCHIVE:-} ]]; then
    archive=$QUOTATWIN_LOCAL_ARCHIVE
    sums=${QUOTATWIN_LOCAL_SUMS:-$(dirname "$archive")/SHA256SUMS.txt}
else
    if [[ "$version" == latest ]]; then
        version=$(curl -fsSL "https://api.github.com/repos/$repo/releases/latest" | /usr/bin/plutil -extract tag_name raw -o - -)
    fi
    [[ "$version" =~ ^v[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo '版本格式无效' >&2; exit 1; }
    archive="$tmp/QuotaTwin-${version}-macos-universal.zip"
    sums="$tmp/SHA256SUMS.txt"
    curl -fsSL "https://github.com/$repo/releases/download/$version/$(basename "$archive")" -o "$archive"
    curl -fsSL "https://github.com/$repo/releases/download/$version/SHA256SUMS.txt" -o "$sums"
fi
name=$(basename "$archive")
expected=$(awk -v name="$name" '$2 == name || $2 == "*"name { print $1 }' "$sums")
[[ "$expected" =~ ^[0-9a-fA-F]{64}$ ]] || { echo '缺少唯一有效 SHA-256' >&2; exit 1; }
actual=$(shasum -a 256 "$archive" | awk '{print $1}')
[[ "$actual" == "$expected" ]] || { echo 'SHA-256 校验失败' >&2; exit 1; }
ditto -x -k "$archive" "$tmp/unpacked"
app="$tmp/unpacked/QuotaTwin.app"
[[ -d "$app" && ! -L "$app" && -f "$app/Contents/Info.plist" && -x "$app/Contents/MacOS/AIQuotaBar" ]]
[[ $(plutil -extract CFBundleIdentifier raw "$app/Contents/Info.plist") == local.ai.quotabar ]]
[[ $(plutil -extract CFBundleExecutable raw "$app/Contents/Info.plist") == AIQuotaBar ]]
[[ -L "$app/Contents/MacOS/quotatwin" && $(readlink "$app/Contents/MacOS/quotatwin") == AIQuotaBar ]]
codesign --verify --deep --strict "$app"
mkdir -p "$install_dir"
[[ ! -L "$target" ]] || { echo '拒绝替换软链安装目录' >&2; exit 1; }
if [[ -e "$target" ]]; then
    [[ $(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist") == local.ai.quotabar ]]
fi
staged=$(mktemp -d "$install_dir/.quotatwin-stage.XXXXXX")
ditto "$app" "$staged/QuotaTwin.app"
xattr -cr "$staged/QuotaTwin.app"
codesign --verify --deep --strict "$staged/QuotaTwin.app"
if pgrep -x AIQuotaBar >/dev/null; then
    echo '正在退出旧版 QuotaTwin…'
    pkill -TERM -x AIQuotaBar || true
    for ((i=0; i<50; i++)); do
        pgrep -x AIQuotaBar >/dev/null || break
        sleep 0.1
    done
    if pgrep -x AIQuotaBar >/dev/null; then echo '旧进程未退出，保留原安装' >&2; exit 1; fi
fi
if [[ -e "$target" ]]; then
    backup=$(mktemp -d "$install_dir/.quotatwin-backup.XXXXXX")
    mv "$target" "$backup/QuotaTwin.app"
fi
mv "$staged/QuotaTwin.app" "$target"
codesign --verify --deep --strict "$target"
mkdir -p "$HOME/.local/bin"
link="$HOME/.local/bin/quotatwin"
cli_target="$target/Contents/MacOS/quotatwin"
may_update_cli() {
    [[ ! -e "$link" && ! -L "$link" ]] && return 0
    [[ -L "$link" ]] || return 1
    local existing candidate bundle_id app_path
    existing=$(readlink "$link")
    for candidate in "$cli_target" "$HOME/Applications/QuotaTwin.app/Contents/MacOS/quotatwin" "/Applications/QuotaTwin.app/Contents/MacOS/quotatwin"; do
        [[ "$existing" == "$candidate" ]] || continue
        app_path=${candidate%/Contents/MacOS/quotatwin}
        if [[ -e "$app_path" || -L "$app_path" ]]; then
            bundle_id=$(plutil -extract CFBundleIdentifier raw "$app_path/Contents/Info.plist" 2>/dev/null) || return 1
            [[ "$bundle_id" == local.ai.quotabar ]] || return 1
        fi
        return 0
    done
    return 1
}
if may_update_cli; then
    ln -sfn "$cli_target" "$link"
else
    echo '保留已有同名命令或第三方软链，请手动处理；可直接运行安装包内 Contents/MacOS/quotatwin'
fi
committed=1
case ":$PATH:" in
    *":$HOME/.local/bin:"*) ;;
    *) echo '请添加 PATH：export PATH="$HOME/.local/bin:$PATH"';;
esac
open "$target"
echo 'QuotaTwin 安装成功。请查看菜单栏双环；终端运行 quotatwin 或 quotatwin --json。'
