#!/bin/bash
# 角色機入門包：第一次安裝和之後更新都跑這支
# 用法：bash 安裝.sh --稱呼 "你要 AI 怎麼叫你" [--資料夾 "工作資料夾路徑"]
# 會動到的只有：~/.claude/CLAUDE.md 裡標記的那一段、~/.claude/settings.json 掛上或撤掉檢查、工作資料夾裡缺的檔案
# 不會動：你原本的規則、原本的設定、已經長出規則的規格、筆記本、日誌
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
BOSS=""; ROOT=""
while [ $# -gt 0 ]; do
  case "$1" in
    --稱呼) BOSS="$2"; shift 2 ;;
    --資料夾) ROOT="$2"; shift 2 ;;
    *) echo "看不懂的參數：$1"; exit 1 ;;
  esac
done
CFG="$HOME/.claude/角色機設定.json"
PY=$(command -v python3 || true)
[ -n "$PY" ] || { echo "這台電腦沒有 python3，先裝好再跑"; exit 1; }
mkdir -p "$HOME/.claude/hooks/角色機" "$HOME/.claude/commands"

# 更新時沿用上次的設定
if [ -f "$CFG" ]; then
  [ -n "$BOSS" ] || BOSS=$("$PY" -c 'import json,sys;print(json.load(open(sys.argv[1])).get("boss",""))' "$CFG")
  [ -n "$ROOT" ] || ROOT=$("$PY" -c 'import json,sys;print(json.load(open(sys.argv[1])).get("root",""))' "$CFG")
fi
[ -n "$BOSS" ] || { echo "第一次裝要說怎麼稱呼你：bash 安裝.sh --稱呼 \"小明\""; exit 1; }
[ -n "$ROOT" ] || ROOT="$HOME/Claude工作室"

# 倉庫有連線就先抓最新版
if [ -d "$HERE/.git" ] && git -C "$HERE" remote get-url origin >/dev/null 2>&1; then
  git -C "$HERE" pull -q --ff-only || echo "抓最新版失敗，先用手上這版繼續裝"
fi

# 1. 程式：有變才換，舊的留備份
# 選裝.txt 列的是選裝：裝過的照舊更新；沒裝過也沒判斷過的先不裝，最後列出來給跑這支的 Claude 判斷
# 選裝名稱跟程式檔名不一樣的，在 opt_name 對應（只有規則、沒有程式的選裝，像「沒照做寫檢討」，在迴圈後面補進還沒判斷清單）
D=$(date +%Y-%m-%d); n=0
YES="$HOME/.claude/角色機_要裝.txt"; NO="$HOME/.claude/角色機_不要裝.txt"; touch "$YES" "$NO"
OPT=$(grep -v '^#' "$HERE/選裝.txt" 2>/dev/null | cut -f1); PENDING=""
opt_name() { case "$1" in 討論守門) echo 討論模式 ;; 固定開頭檢查) echo 固定開頭 ;; *) echo "$1" ;; esac; }
for f in 開工.py 收工.py 記進度.sh 加規則.sh 取名.py 這輪.py 提醒.py 標題檢查.py 講中文檢查.py 主線符號.py 開桌面視窗.sh 討論守門.py 固定開頭檢查.py; do
  dst="$HOME/.claude/hooks/角色機/$f"; k=$(opt_name "${f%.*}")
  grep -qxF "$k" "$NO" && continue
  if echo "$OPT" | grep -qxF "$k" && ! grep -qxF "$k" "$YES"; then
    if [ -f "$dst" ]; then echo "$k" >> "$YES"; else PENDING="$PENDING
$k"; continue; fi
  fi
  if [ ! -f "$dst" ] || ! cmp -s "$HERE/程式/$f" "$dst"; then
    [ -f "$dst" ] && [ ! -e "${dst}.bak-${D}" ] && cp "$dst" "${dst}.bak-${D}"  # 同一天已有備份就不再寫，第一份才是改之前的
    cp "$HERE/程式/$f" "$dst"; chmod +x "$dst"; n=$((n+1)); echo "更新：$f"
  fi
done
# 還沒判斷的選裝：選裝.txt 有、兩份清單都沒有的（只有規則的選裝也會列進來）
while IFS= read -r k; do
  [ -n "$k" ] || continue
  grep -qxF "$k" "$YES" && continue; grep -qxF "$k" "$NO" && continue
  printf '%s\n' "$PENDING" | grep -qxF "$k" && continue
  PENDING="$PENDING
$k"
done <<< "$OPT"
# 說明檔：加檢查之前讀
if [ ! -f "$HOME/.claude/hooks/角色機/加檢查.md" ] || ! cmp -s "$HERE/程式/加檢查.md" "$HOME/.claude/hooks/角色機/加檢查.md"; then
  cp "$HERE/程式/加檢查.md" "$HOME/.claude/hooks/角色機/加檢查.md"; n=$((n+1)); echo "更新：加檢查.md"
fi
for f in 收工.md 新專長.md 開張.md 收技能.md 收.md; do
  dst="$HOME/.claude/commands/$f"
  if [ ! -f "$dst" ] || ! cmp -s "$HERE/程式/$f" "$dst"; then
    cp "$HERE/程式/$f" "$dst"; n=$((n+1)); echo "更新：指令 $f"
  fi
done
# 技能：規則健檢（rule-checkup，跟 BridgeCLI 同一份）。有變才換；舊的搬到 ~/.claude/skill-backups/，不放在 skills 裡免得載入兩份
SK="$HOME/.claude/skills/rule-checkup"; SKSRC="$HERE/技能/rule-checkup"
if grep -qxF 規則健檢 "$NO"; then
  [ -d "$SK" ] && "$PY" "$SKSRC/scripts/install.py" --uninstall --dest "$HOME/.claude/skills" >/dev/null && echo "關掉：技能 規則健檢（搬到 ~/.claude/skill-backups/，沒刪）"
else
  same=1
  for x in SKILL.md README.md scripts prompts; do
    diff -rq -x __pycache__ -x '*.pyc' "$SKSRC/$x" "$SK/$x" >/dev/null 2>&1 || { same=0; break; }
  done
  if [ "$same" = 0 ]; then
    "$PY" "$SKSRC/scripts/install.py" --force --dest "$HOME/.claude/skills" >/dev/null && n=$((n+1)) && echo "更新：技能 規則健檢"
  fi
fi

# 技能：Widget 製作方法（widget-making，跟 github.com/sam85510/widget-making 同一份）。有變才換；舊的搬到 ~/.claude/skill-backups/
WM="$HOME/.claude/skills/widget-making"; WMSRC="$HERE/技能/widget-making"
if grep -qxF Widget製作方法 "$NO" 2>/dev/null; then
  [ -d "$WM" ] && mkdir -p "$HOME/.claude/skill-backups" && mv "$WM" "$HOME/.claude/skill-backups/widget-making.$(date +%Y%m%d%H%M%S)" && echo "關掉：技能 Widget 製作方法（搬到 ~/.claude/skill-backups/，沒刪）"
elif ! diff -rq "$WMSRC" "$WM" >/dev/null 2>&1; then
  [ -d "$WM" ] && mkdir -p "$HOME/.claude/skill-backups" && mv "$WM" "$HOME/.claude/skill-backups/widget-making.$(date +%Y%m%d%H%M%S)"
  mkdir -p "$HOME/.claude/skills" && cp -R "$WMSRC" "$WM" && n=$((n+1)) && echo "更新：技能 Widget 製作方法"
fi

# 2. 工作資料夾：只補缺的，不蓋已經存在的檔案
mkdir -p "$ROOT/進度日誌"
(cd "$HERE/工作資料夾範本" && find . -type f) | while IFS= read -r f; do
  dst="$ROOT/${f#./}"
  # 開張後預設專長已併進名字，不再補回來
  if [ -f "$ROOT/角色/.已開張" ]; then
    case "$f" in ./角色/總入口/*|./角色/審核/*|./角色/工程/*|./角色/研究/*|./角色/企劃/*) continue ;; esac
  fi
  case "$f" in
    */_範本/*) mkdir -p "$(dirname "$dst")"; cp "$HERE/工作資料夾範本/$f" "$dst" ;;
    *) [ -f "$dst" ] || { mkdir -p "$(dirname "$dst")"; cp "$HERE/工作資料夾範本/$f" "$dst"; } ;;
  esac
done
cp "$HERE/彎路清單.md" "$ROOT/彎路清單.md"

# 3. 設定和全域規則：改之前先備份
"$PY" - "$HOME" "$PY" "$HERE" "$BOSS" "$ROOT" <<'PY'
import datetime, json, os, shutil, sys
home, py, here, boss, root = sys.argv[1:]
day = datetime.date.today().isoformat()
json.dump({"boss": boss, "root": root, "pack": here}, open(f"{home}/.claude/角色機設定.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)

p = f"{home}/.claude/settings.json"
s = json.load(open(p, encoding="utf-8")) if os.path.exists(p) else {}
add = 0
no = set(l.strip() for l in open(f"{home}/.claude/角色機_不要裝.txt", encoding="utf-8") if l.strip())
ok = set(l.strip() for l in open(f"{home}/.claude/角色機_要裝.txt", encoding="utf-8") if l.strip())
opt = set(l.split("\t")[0] for l in open(f"{here}/選裝.txt", encoding="utf-8") if l.strip() and not l.startswith("#"))

def ours(h, name):
    """這個檢查是不是入門包的 <name>：看腳本路徑，不看 python3 在哪（換過 python3 路徑也認得）"""
    return f'/hooks/角色機/{name}"' in h.get("command", "")


def unhook(ev, name):
    """只拿掉入門包那一支，同一組裡使用者自己的檢查留著；整組空了才拿掉那組。回傳拿掉幾支"""
    items = s.get("hooks", {}).get(ev, [])
    n, keep = 0, []
    for it in items:
        hs = it.get("hooks", [])
        rest = [h for h in hs if not ours(h, name)]
        n += len(hs) - len(rest)
        if rest:
            keep.append({**it, "hooks": rest})
        elif not hs:
            keep.append(it)
    if n:
        if keep:
            s["hooks"][ev] = keep
        else:
            del s["hooks"][ev]
    return n

# （時間點、程式、秒數、只看哪些工具、選裝名稱）
HOOKS = (("SessionStart", "開工.py", 15, None, "開工"), ("UserPromptSubmit", "提醒.py", 10, None, "提醒"),
         ("PreToolUse", "討論守門.py", 10, "Edit|Write|NotebookEdit", "討論模式"),
         ("Stop", "收工.py", 15, None, "收工"), ("Stop", "標題檢查.py", 15, None, "標題檢查"),
         ("Stop", "講中文檢查.py", 15, None, "講中文檢查"), ("Stop", "主線符號.py", 15, None, "主線符號"),
         ("Stop", "固定開頭檢查.py", 15, None, "固定開頭"))
off = 0
for ev, name, sec, matcher, k in HOOKS:
    if k in no or (k in opt and k not in ok):
        off += unhook(ev, name)  # 寫進不要裝、或還沒決定要裝：之前掛過的撤掉，程式留著
        continue
    cmd = f'"{py}" "{home}/.claude/hooks/角色機/{name}"'
    items = s.setdefault("hooks", {}).setdefault(ev, [])
    mine = [h for it in items for h in it.get("hooks", []) if ours(h, name)]
    if mine:
        for h in mine:  # 已經掛了：python3 路徑換過就改成新的，不另外再掛一份
            if h.get("command") != cmd:
                h["command"] = cmd; add += 1
        if len(mine) > 1:  # 之前重複掛的，只留一份
            add += unhook(ev, name)
            items = s.setdefault("hooks", {}).setdefault(ev, [])
            mine = []
    if not mine:
        it = {"hooks": [{"type": "command", "command": cmd, "timeout": sec}]}
        if matcher:
            it = {"matcher": matcher, **it}
        items.append(it); add += 1
if off:
    print(f"撤掉不要裝的檢查：{off} 支")
# 2026/11/26 拿掉的檢查：舊版裝過的，從設定撤掉（只拿那一支，同組別的檢查留著），程式改名留著不刪
gone = 0
for ev, name in (("Stop", "沒找到要再試.py"), ("PreToolUse", "互動頁要有開關.py")):
    gone += unhook(ev, name)
    f = f"{home}/.claude/hooks/角色機/{name}"
    if os.path.exists(f):
        os.rename(f, f"{f}.停用-{day}")
if gone:
    print(f"撤掉舊檢查：{gone} 支")
if add or gone or off:
    if os.path.exists(p) and not os.path.exists(f"{p}.bak-{day}"):  # 同一天已有備份就不再寫
        shutil.copy(p, f"{p}.bak-{day}")
    json.dump(s, open(p, "w", encoding="utf-8"), ensure_ascii=False, indent=2)

A, B = "<!-- 角色機規則開始：這段由安裝程式更新，要加自己的規則請寫在這段外面 -->", "<!-- 角色機規則結束 -->"
rule = open(f"{here}/規則範本.md", encoding="utf-8").read()
# 選裝的規則：<!--選裝:名稱--> 開了留前半；沒開留 <!--否則--> 後半，沒有否則就整段拿掉
import re
rule = re.sub(r"^<!--選裝:(.+?)-->\n(.*?)(?:^<!--否則-->\n(.*?))?^<!--/選裝-->\n?",
              lambda m: m.group(2) if (m.group(1) in ok and m.group(1) not in no) else (m.group(3) or ""),
              rule, flags=re.M | re.S)
rule = rule.replace("<入門包位置>", here).replace("老闆", boss).strip()
rule += f"\n\n> 規格和指令裡寫的「老闆」，就是{boss}。"
block = f"{A}\n{rule}\n{B}"
p = f"{home}/.claude/CLAUDE.md"
old = open(p, encoding="utf-8").read() if os.path.exists(p) else ""
if A in old and B in old:
    new = old[:old.index(A)] + block + old[old.index(B) + len(B):]
else:
    new = (old.rstrip() + "\n\n" if old.strip() else "") + block + "\n"
if new != old:
    if old and not os.path.exists(f"{p}.bak-{day}"):  # 同一天已有備份就不再寫
        shutil.copy(p, f"{p}.bak-{day}")
    open(p, "w", encoding="utf-8").write(new)
    print("全域規則已更新")
print(f"檢查新掛上 {add} 支")
PY

echo "完成。程式和指令更新 $n 項。工作資料夾：$ROOT"
PENDING=$(echo "$PENDING" | sed '/^$/d')
if [ -n "$PENDING" ]; then
  echo ""
  echo "有選裝功能還沒判斷，先沒裝："
  while IFS= read -r k; do grep -F "$k	" "$HERE/選裝.txt" | head -1 | awk -F'\t' '{print "- "$1"："$2"（"$3"）"($4 ~ /^要問/ ? "【要先問使用者】" : "")}' | sed "s/老闆/${BOSS}/g"; done <<< "$PENDING"
  echo "給跑這支的 Claude：標【要先問使用者】的，照 README「選裝引導」用白話問他要不要（討論模式、沒照做寫檢討、固定開頭三個合成一題問），要的話一步步帶他設定；其他的照「什麼情況才裝」自己判斷，看不出來就問一句。"
  echo "要裝的寫進 ${YES}，不裝的寫進 ${NO}，一行一個完整名稱（不是編號），另一份有同名的要刪掉，再跑一次這支。"
fi
echo "重開 Claude 或開新視窗後生效。"
