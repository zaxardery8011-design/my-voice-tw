#!/usr/bin/env bash
# 內部資訊掃描：在 .md/.py/.ps1/.sh/.json 找 Windows 使用者或磁碟路徑、email 格式字串。
# 有命中就非 0。pattern 用字元集寫，掃描器自己的原始碼不會命中自己。
# 用法：bash tests/scan_internal.sh <掃描根目錄>
set -u
root=${1:-}
[ -d "$root" ] || { echo "usage: scan_internal.sh DIR" >&2; exit 2; }

win_path='(^|[^A-Za-z0-9_])[A-Za-z]:\\'   # 獨立的磁碟代號加一個反斜線，例如 C 槽或 D 槽開頭的路徑
email='[A-Za-z0-9._%+-]+@[A-Za-z0-9-]+(\.[A-Za-z0-9-]+)*\.[A-Za-z]{2,}'

scan() {
  grep -rEn --include='*.md' --include='*.py' --include='*.ps1' --include='*.sh' --include='*.json' \
    --exclude-dir=.git -e "$win_path" -e "$email" "$1"
}

if scan "$root"; then
  echo "FAIL: 找到疑似內部資訊（見上）"
  exit 1
fi
echo "PASS: 沒有 Windows 路徑或 email 命中"
