#!/bin/bash
set -euo pipefail
unset CDPATH
mkdir -p "$HOME/.local/bin"
link="$HOME/.local/bin/quotatwin"
app_path=$(cd -- "$1" && pwd -P)
cli_target="$app_path/Contents/MacOS/quotatwin"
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
    echo '保留已有同名命令或第三方软链，请手动处理' >&2
fi
case ":$PATH:" in *":$HOME/.local/bin:"*) ;; *) echo 'export PATH="$HOME/.local/bin:$PATH"';; esac
