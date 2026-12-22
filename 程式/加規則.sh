#!/bin/sh
# 往那位的規格最後加一行，兩個視窗同時加也不會互蓋
# 用法：加規則.sh "<名字>" "<規則>" "<原因>"
[ -n "$1" ] && [ -n "$(printf '%s' "$2" | tr -d ' \n')" ] && [ -n "$(printf '%s' "$3" | tr -d ' \n')" ] || { echo '沒加成：三個都要填。用法：加規則.sh "<名字>" "<規則>" "<原因>"'; exit 1; }
case "$1" in */*|.*|_*) echo "沒加成：「$1」不是團隊名單上的名字"; exit 1 ;; esac
ROOT=""
for py in python3 /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3; do
  ROOT=$("$py" -c 'import json,os;print(json.load(open(os.path.expanduser("~/.claude/角色機設定.json"),encoding="utf-8"))["root"])' 2>/dev/null) && [ -n "$ROOT" ] && break
done
[ -n "$ROOT" ] || { echo "沒加成：讀不到 ~/.claude/角色機設定.json 裡的工作資料夾"; exit 1; }
f="$ROOT/角色/$1/規格.md"
[ -f "$f" ] || { echo "找不到 $f"; exit 1; }
# 一條一行：規則裡的換行換成空格；檔案最後一行沒有換行的話先補，不然會黏在上一條後面
clean() { printf '%s' "$1" | tr '\n' ' '; }
NL=""; [ -z "$(tail -c 1 "$f")" ] || NL='\n'
{ printf -- "${NL}- %s｜%s｜原因：%s\n" "$(date +%F)" "$(clean "$2")" "$(clean "$3")" >> "$f"; } 2>/dev/null || { echo "沒加成：寫不進 $f"; exit 1; }
echo "已加進 $f"
