#!/bin/sh
# 共用進度日誌：寫一行
# 用法：記進度.sh "<視窗名>" "<主線>" "<做了什麼>" "<下一步或卡在哪>"
# 沒寫進去會講原因、用失敗結束，不會說「已記進」
fail() { echo "沒記成：$1。日誌還沒寫，請告訴使用者。" >&2; exit 1; }
[ $# -lt 3 ] && { echo "用法：記進度.sh \"視窗名\" \"主線\" \"做了什麼\" \"下一步（可省略）\""; exit 1; }
ROOT=""
for py in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
  ROOT=$("$py" -c 'import json,os;print(json.load(open(os.path.expanduser("~/.claude/角色機設定.json"),encoding="utf-8"))["root"])' 2>/dev/null) && [ -n "$ROOT" ] && break
done
[ -n "$ROOT" ] || fail "讀不到 ~/.claude/角色機設定.json 裡的工作資料夾"
DIR="$ROOT/進度日誌"
mkdir -p "$DIR" 2>/dev/null || fail "打不開 $DIR（外接碟沒接，或資料夾被搬走）"
D=$(date +%F); F="$DIR/$D.md"
# 一律接在後面寫（>>）：兩個視窗同時記當天第一筆，也不會把對方那筆清掉
[ -f "$F" ] || { printf '# 進度日誌 %s\n\n格式：時間｜視窗｜主線｜做了什麼｜下一步\n\n' "$D" >> "$F"; } 2>/dev/null || fail "寫不進 $F"
NEXT="${4:-}"
# 一行一筆：把換行和直線符號換掉，避免一筆拆成好幾行
clean() { printf '%s' "$1" | tr '\n' ' ' | sed 's/｜/／/g'; }
{ printf -- '- %s｜%s｜%s｜%s｜%s\n' "$(date +%H:%M)" "$(clean "$1")" "$(clean "$2")" "$(clean "$3")" "$(clean "$NEXT")" >> "$F"; } 2>/dev/null || fail "寫不進 $F"
echo "已記進 $F"
