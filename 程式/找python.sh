# 給 安裝.sh、移除.sh 用（用 . 讀進去）：找一個之後也還在的 python3，放進 PY；找不到就是空的。
# 先找固定位置，最後才用現在這個視窗的：那可能是某個專案的虛擬環境，專案一刪，所有檢查就一起失效。
py_ok() {
  [ -x "$1" ] || return 1
  # Mac 沒裝開發者工具時 /usr/bin/python3 只是空殼，一跑就跳安裝視窗，所以先問有沒有裝
  if [ "$1" = /usr/bin/python3 ] && [ "$(uname)" = Darwin ]; then xcode-select -p >/dev/null 2>&1 || return 1; fi
  "$1" -c 'import sys; sys.exit(0 if sys.version_info >= (3, 7) else 1)' >/dev/null 2>&1
}
PY=""
for c in /opt/homebrew/bin/python3 /usr/local/bin/python3 /usr/bin/python3 "$(command -v python3 || true)"; do
  if [ -n "$c" ] && py_ok "$c"; then PY="$c"; break; fi
done
if [ -n "$PY" ]; then  # 還是只找到虛擬環境的：它底下真正的那個能用，就改用那個
  REAL=$("$PY" -c 'import os, sys
print(os.path.join(sys.base_prefix, "bin", "python3") if sys.prefix != sys.base_prefix else "")')
  if [ -n "$REAL" ] && py_ok "$REAL"; then PY="$REAL"; fi
fi

# 角色機只能裝在 ~/.claude。有人用 CLAUDE_CONFIG_DIR 把設定放在別的地方，裝或移除都會動錯地方，所以要停
other_config() {
  [ -n "$CLAUDE_CONFIG_DIR" ] || return 1
  "$PY" -c 'import os, sys
a, b = (os.path.realpath(os.path.expanduser(p)) for p in sys.argv[1:])
sys.exit(1 if a == b else 0)' "$CLAUDE_CONFIG_DIR" "$HOME/.claude"
}
