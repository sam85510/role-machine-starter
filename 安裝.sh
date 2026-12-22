#!/bin/bash
# 角色機入門包：第一次安裝和之後更新都跑這支
# 用法：bash 安裝.sh --稱呼 "你要 AI 怎麼叫你" [--資料夾 "工作資料夾路徑"] [--不更新]
#   --不更新：照手上這份裝，不先去 GitHub 抓新版（只是開關選裝時用）
# 會動到的只有：~/.claude/CLAUDE.md 裡標記的那一段、~/.claude/settings.json 掛上或撤掉檢查、
#   ~/.claude 的 hooks/角色機、commands、skills 裡入門包的檔、工作資料夾裡缺的檔案
# 不會動：你原本的規則、原本的設定、你自己寫的同名指令、已經長出規則的規格、筆記本、日誌
# 要蓋掉的檔都先備份成 <檔名>.bak-<日期-時分秒>。移除跑 移除.sh
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
ARGS=("$@")
BOSS=""; ROOT=""; FETCH=1
while [ $# -gt 0 ]; do
  case "$1" in
    --稱呼|--資料夾)
      [ $# -ge 2 ] || { echo "$1 後面要接內容"; exit 1; }
      if [ "$1" = --稱呼 ]; then BOSS="$2"; else ROOT="$2"; fi
      shift 2 ;;
    --不更新) FETCH=0; shift ;;
    *) echo "看不懂的參數：$1"; exit 1 ;;
  esac
done

# 倉庫有連線就先抓最新版。抓到新的，要換成新的安裝程式重跑：這支已經在跑了，不重跑就會用舊的裝法裝新的檔
if [ "$FETCH" = 1 ] && [ -d "$HERE/.git" ] && git -C "$HERE" remote get-url origin >/dev/null 2>&1; then
  echo "先去 GitHub 抓最新版（只想開關選裝、不想更新的話，加 --不更新）"
  BEFORE=$(git -C "$HERE" rev-parse HEAD 2>/dev/null || true)
  git -C "$HERE" pull -q --ff-only || echo "抓最新版失敗，先用手上這版繼續裝"
  AFTER=$(git -C "$HERE" rev-parse HEAD 2>/dev/null || true)
  if [ "$BEFORE" != "$AFTER" ]; then
    echo "抓到新版，用新版的安裝程式重跑"
    exec bash "$HERE/安裝.sh" "${ARGS[@]}" --不更新
  fi
fi

# 0. 動手之前先檢查，有問題就停，什麼都還沒改
. "$HERE/程式/找python.sh"
[ -n "$PY" ] || { echo "這台電腦沒有能用的 python3。打開「終端機」輸入 xcode-select --install 裝好，再跑一次。你的設定和檔案都還沒動。"; exit 1; }
if other_config; then
  echo "你的 Claude 設定放在 $CLAUDE_CONFIG_DIR（有設 CLAUDE_CONFIG_DIR），角色機目前只能裝在 ~/.claude，裝了也不會有作用，所以先停。你的設定和檔案都還沒動。"
  exit 1
fi
precheck() {  # 印兩行：稱呼、工作資料夾的完整路徑
"$PY" - "$HOME" "$BOSS" "$ROOT" "$PWD" "$HERE" <<'PY'
import json, os, re, sys
home, boss, root, cwd, here = sys.argv[1:]

def stop(msg):
    print(msg + "\n你的設定和檔案都還沒動。", file=sys.stderr)
    sys.exit(1)

def marks(t):
    """角色機那段的位置（開頭、結尾）；沒有就 None；記號少一半、重複、順序反了就 False"""
    a = list(re.finditer(r"<!-- 角色機規則開始[^\n]*?-->", t))
    b = list(re.finditer(r"<!-- 角色機規則結束[^\n]*?-->", t))
    na, nb = t.count("<!-- 角色機規則開始"), t.count("<!-- 角色機規則結束")
    if na == nb == 0:
        return None
    if not (len(a) == len(b) == na == nb == 1 and a[0].end() <= b[0].start()):
        return False
    return a[0].start(), b[0].end()

need = ("規則範本.md", "選裝.txt", "彎路清單.md", "程式/開工.py", "程式/收工.py", "程式/這輪.py", "程式/提醒.py", "程式/開張.md",
        "工作資料夾範本", "技能/rule-checkup/SKILL.md", "技能/rule-checkup/scripts/install.py", "技能/widget-making/SKILL.md")
lost = [x for x in need if not os.path.exists(f"{here}/{x}")]
if lost:
    stop(f"入門包不完整，少了：{'、'.join(lost)}。重新下載、解壓一次再跑。")

def load(p):
    try:
        t = open(p, encoding="utf-8").read()
        d = json.loads(t) if t.strip() else {}
        if not isinstance(d, dict):
            raise ValueError("內容不是一組設定")
        return d
    except Exception as e:
        stop(f"{p} 讀不出來，格式有錯（{e}）。先請 Claude 幫你看是哪裡壞掉、修好，再跑一次。")

p = f"{home}/.claude/角色機設定.json"
cfg = load(p) if os.path.exists(p) else {}
boss = " ".join((boss or cfg.get("boss") or "").split())
if not boss:
    stop('第一次裝要說怎麼稱呼你：bash 安裝.sh --稱呼 "小明"')
r = os.path.expanduser(root or cfg.get("root") or f"{home}/Claude工作室")
if not os.path.isabs(r):
    if not root:
        stop(f'上次存的工作資料夾「{r}」不是完整路徑，不知道是哪裡。加 --資料夾 "完整路徑" 再跑一次。')
    r = os.path.join(cwd, r)
r = os.path.normpath(r)
if os.path.exists(r) and not os.path.isdir(r):
    stop(f"工作資料夾 {r} 是一個檔案，不是資料夾。換一個位置再跑一次。")

p = f"{home}/.claude/settings.json"
hooks = (load(p) if os.path.exists(p) else {}).get("hooks", {})
if not (isinstance(hooks, dict) and all(isinstance(v, list) and all(isinstance(i, dict) and isinstance(i.get("hooks", []), list)
        and all(isinstance(h, dict) and isinstance(h.get("command", ""), str) for h in i.get("hooks", [])) for i in v) for v in hooks.values())):
    stop(f"{p} 裡 hooks 那段的寫法不對。先請 Claude 幫你看，修好再跑一次。")

p = f"{home}/.claude/CLAUDE.md"
if os.path.exists(p):
    try:
        t = open(p, encoding="utf-8").read()
    except Exception as e:
        stop(f"{p} 不是一般的文字檔（{e}），先請 Claude 幫你看。")
    if marks(t) is False:
        stop(f"{p} 裡角色機那段的開頭、結尾記號對不起來，硬改可能刪到你自己寫的規則，所以先停。\n"
             "給跑這支的 Claude：找到角色機那段（標題「# 角色機規則」），讓它前面剛好一行「<!-- 角色機規則開始 -->」、"
             "後面剛好一行「<!-- 角色機規則結束 -->」，使用者自己寫的規則放在兩行外面。改之前先備份、先給使用者看，再跑一次這支。")
print(boss)
print(r)
PY
}
OUT=$(precheck) || exit 1
BOSS=$(printf '%s\n' "$OUT" | sed -n 1p); ROOT=$(printf '%s\n' "$OUT" | sed -n 2p)

# 之前有沒有裝過（要在放檔案之前看）
SEEN=0
if [ -f "$HOME/.claude/角色機設定.json" ] || [ -f "$HOME/.claude/hooks/角色機/開工.py" ]; then SEEN=1; fi
mkdir -p "$HOME/.claude/hooks/角色機" "$HOME/.claude/commands" "$ROOT/進度日誌"

# 1. 程式：有變才換，舊的留備份
# 選裝.txt 列的是選裝：裝過的照舊更新；沒裝過也沒判斷過的先不裝，最後列出來給跑這支的 Claude 判斷
# 選裝名稱跟程式檔名不一樣的，在 opt_name 對應
TS=$(date +%Y-%m-%d-%H%M%S); n=0; bad=""
# 同一秒又跑一次：換一個編號，備份才不會蓋到上一份
LAST="$HOME/.claude/hooks/角色機/state/上次安裝"; mkdir -p "${LAST%/*}"
while [ "$(cat "$LAST" 2>/dev/null)" = "$TS" ]; do sleep 1; TS=$(date +%Y-%m-%d-%H%M%S); done
echo "$TS" > "$LAST"
YES="$HOME/.claude/角色機_要裝.txt"; NO="$HOME/.claude/角色機_不要裝.txt"; touch "$YES" "$NO"
# 清單先整理成一行一個、前後沒有空白：下面和各支檢查才會看到一樣的名稱
"$PY" - "$YES" "$NO" <<'PY'
import sys
for p in sys.argv[1:]:
    old = open(p, "rb").read()
    names = [l.strip() for l in old.decode("utf-8-sig", "replace").splitlines()]
    new = "".join(n + "\n" for n in dict.fromkeys(names) if n).encode("utf-8")
    if new != old:
        open(p, "wb").write(new)
PY
OPT=$(grep -v '^#' "$HERE/選裝.txt" 2>/dev/null | cut -f1)
opt_name() { case "$1" in 討論守門) echo 討論模式 ;; 固定開頭檢查) echo 固定開頭 ;; *) echo "$1" ;; esac; }
for f in 開工.py 收工.py 記進度.sh 加規則.sh 取名.py 這輪.py 提醒.py 標題檢查.py 講中文檢查.py 主線符號.py 開桌面視窗.sh 討論守門.py 固定開頭檢查.py 加檢查.md 開張.md; do
  dst="$HOME/.claude/hooks/角色機/$f"; k=$(opt_name "${f%.*}")
  grep -qxF "$k" "$NO" && continue
  if echo "$OPT" | grep -qxF "$k" && ! grep -qxF "$k" "$YES"; then
    if [ -f "$dst" ]; then echo "$k" >> "$YES"; else continue; fi
  fi
  if [ ! -f "$dst" ] || ! cmp -s "$HERE/程式/$f" "$dst"; then
    if [ -f "$dst" ]; then cp "$dst" "${dst}.bak-${TS}"; fi
    cp "$HERE/程式/$f" "$dst"; n=$((n+1)); echo "更新：$f"
    case "$f" in *.md) ;; *) chmod +x "$dst" ;; esac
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
    had=""; [ -d "$SK" ] && had="（換掉的那份在 ~/.claude/skill-backups/）"
    if "$PY" "$SKSRC/scripts/install.py" --force --dest "$HOME/.claude/skills" >/dev/null && [ -f "$SK/SKILL.md" ]; then
      n=$((n+1)); echo "更新：技能 規則健檢$had"
    else bad="$bad 規則健檢"; fi
  fi
fi

# 技能：Widget 製作方法（widget-making，跟 github.com/sam85510/widget-making 同一份）。有變才換；舊的搬到 ~/.claude/skill-backups/
WM="$HOME/.claude/skills/widget-making"; WMSRC="$HERE/技能/widget-making"
if grep -qxF Widget製作方法 "$NO" 2>/dev/null; then
  [ -d "$WM" ] && mkdir -p "$HOME/.claude/skill-backups" && mv "$WM" "$HOME/.claude/skill-backups/widget-making.$(date +%Y%m%d%H%M%S)" && echo "關掉：技能 Widget 製作方法（搬到 ~/.claude/skill-backups/，沒刪）"
elif ! diff -rq "$WMSRC" "$WM" >/dev/null 2>&1; then
  # 先複製好一份，好了才換，中間出錯舊的還在
  NEW="$HOME/.claude/skill-backups/widget-making.new.$$"; had=""; mkdir -p "$HOME/.claude/skills" "$HOME/.claude/skill-backups"
  if cp -R "$WMSRC" "$NEW" && [ -f "$NEW/SKILL.md" ]; then
    if [ -d "$WM" ]; then mv "$WM" "$HOME/.claude/skill-backups/widget-making.$TS"; had="（換掉的那份在 ~/.claude/skill-backups/）"; fi
    mv "$NEW" "$WM"; n=$((n+1)); echo "更新：技能 Widget 製作方法$had"
  else bad="$bad Widget製作方法"; fi
fi

# 2. 指令、工作資料夾、設定、全域規則
"$PY" - "$HOME" "$PY" "$HERE" "$BOSS" "$ROOT" "$TS" "$SEEN" "$n" "$bad" <<'PY'
import hashlib, json, os, re, shutil, sys
home, py, here, boss, root, ts, seen, n, bad = sys.argv[1:]
n = int(n)
cfgp = f"{home}/.claude/角色機設定.json"
t = open(cfgp, encoding="utf-8").read() if os.path.exists(cfgp) else ""
cfg = json.loads(t) if t.strip() else {}
legacy = seen == "1" and "裝過" not in cfg  # 12/22 以前的版本裝的，沒有留下裝過哪些檔的紀錄
put = cfg.get("裝過") if isinstance(cfg.get("裝過"), dict) else {}  # 檔名 → 上次放進去那版的指紋


def marks(t):
    """角色機那段的位置（開頭、結尾）；沒有就 None；記號少一半、重複、順序反了就 False"""
    a = list(re.finditer(r"<!-- 角色機規則開始[^\n]*?-->", t))
    b = list(re.finditer(r"<!-- 角色機規則結束[^\n]*?-->", t))
    na, nb = t.count("<!-- 角色機規則開始"), t.count("<!-- 角色機規則結束")
    if na == nb == 0:
        return None
    if not (len(a) == len(b) == na == nb == 1 and a[0].end() <= b[0].start()):
        return False
    return a[0].start(), b[0].end()


def save(p, text):
    """先寫到旁邊的暫存檔，寫完整了才換上去：寫到一半出錯（例如硬碟滿了），原本的檔還是好的"""
    p = os.path.realpath(p)  # 設定檔可能是連結，換掉的是真的那份，連結留著
    tmp = f"{p}.{os.getpid()}.tmp"
    with open(tmp, "w", encoding="utf-8") as fh:
        fh.write(text)
    if os.path.exists(p):
        shutil.copymode(p, tmp)
    os.replace(tmp, p)


def mark(p):
    return hashlib.sha256(open(p, "rb").read()).hexdigest()


def bak(p):
    """要蓋掉之前先備份。檔名帶到秒，每次跑都有自己的一份"""
    b = f"{p}.bak-{ts}"
    if os.path.exists(p) and not os.path.exists(b):
        shutil.copy2(p, b)
    return b


def place(src, dst, key, label, ask=False):
    """放一個檔。使用者改過的不會不見：這版沒變就不動他改的；這版有變就先備份再換，並講備份在哪。
    ask：第一次放、那裡已經有使用者自己的同名檔 → 不蓋，回 False 讓最後面去問"""
    global n
    new = mark(src)
    if not os.path.exists(dst):
        os.makedirs(os.path.dirname(dst), exist_ok=True)
        shutil.copy(src, dst)
        n += 1
        print(f"更新：{label}")
    else:
        cur = mark(dst)
        if cur != new:
            if ask and key not in put and not legacy:
                return False
            if put.get(key) == new:
                return True
            if put.get(key) != cur:
                print(f"更新：{label}（換掉的那份留在 {bak(dst)}，你自己改過的內容在那裡面）")
            else:
                print(f"更新：{label}")
            shutil.copy(src, dst)
            n += 1
    put[key] = new
    return True


# 指令
clash = [f[:-3] for f in ("收工.md", "新專長.md", "開張.md", "收技能.md", "收.md")
         if not place(f"{here}/程式/{f}", f"{home}/.claude/commands/{f}", f"指令/{f}", f"指令 /{f[:-3]}", ask=True)]

# 工作資料夾：只補缺的；_範本 和彎路清單會跟著更新
opened = os.path.exists(f"{root}/角色/.已開張")
base = f"{here}/工作資料夾範本"
for d, _, files in os.walk(base):
    for f in sorted(files):
        if f == ".DS_Store":
            continue
        rel = os.path.relpath(os.path.join(d, f), base)
        dst = os.path.join(root, rel)
        if "/_範本/" in rel:
            place(os.path.join(d, f), dst, f"資料夾/{rel}", rel)
        elif not os.path.exists(dst) and not (opened and rel.startswith("角色/") and rel.endswith("/規格.md")):  # 開張後預設專長已併進名字，不再補回來
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            shutil.copy(os.path.join(d, f), dst)
place(f"{here}/彎路清單.md", f"{root}/彎路清單.md", "資料夾/彎路清單.md", "彎路清單.md")

cfg.update({"boss": boss, "root": root, "pack": here, "裝過": put})
text = json.dumps(cfg, ensure_ascii=False, indent=1)
save(cfgp, text)

# 設定：掛上或撤掉檢查
p = f"{home}/.claude/settings.json"
t = open(p, encoding="utf-8").read() if os.path.exists(p) else ""
s = json.loads(t) if t.strip() else {}
add = 0
names = lambda fn: [l.strip() for l in open(fn, encoding="utf-8") if l.strip()]
no, ok = set(names(f"{home}/.claude/角色機_不要裝.txt")), set(names(f"{home}/.claude/角色機_要裝.txt"))
opts = [l.split("\t") for l in names(f"{here}/選裝.txt") if not l.startswith("#")]
opt = [o[0] for o in opts]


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
    f = f"{home}/.claude/hooks/角色機/{name}"
    if k in no or (k in opt and k not in ok) or not os.path.exists(f):
        off += unhook(ev, name)  # 寫進不要裝、還沒決定要裝、程式檔不在：掛過的撤掉，程式留著
        continue
    # 先看檔案在不在：python3 找不到檔的結束碼剛好是 2，Claude 會當成「擋下來」，你講的每句話都會被擋
    cmd = f'[ ! -f "{f}" ] || "{py}" "{f}"'
    items = s.setdefault("hooks", {}).setdefault(ev, [])
    mine = [h for it in items for h in it.get("hooks", []) if ours(h, name)]
    if mine:
        for h in mine:  # 已經掛了：寫法或 python3 路徑換過就改成新的，不另外再掛一份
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
        os.rename(f, f"{f}.停用-{ts}")
if gone:
    print(f"撤掉舊檢查：{gone} 支")
if add or gone or off:
    bak(p)
    save(p, json.dumps(s, ensure_ascii=False, indent=2))

# 全域規則：只換標記的那一段
A, B = "<!-- 角色機規則開始：這段由安裝程式更新，要加自己的規則請寫在這段外面 -->", "<!-- 角色機規則結束 -->"
rule = open(f"{here}/規則範本.md", encoding="utf-8").read()
# 選裝的規則：<!--選裝:名稱--> 開了留前半；沒開留 <!--否則--> 後半，沒有否則就整段拿掉
rule = re.sub(r"^<!--選裝:(.+?)-->\n(.*?)(?:^<!--否則-->\n(.*?))?^<!--/選裝-->\n?",
              lambda m: m.group(2) if (m.group(1) in ok and m.group(1) not in no) else (m.group(3) or ""),
              rule, flags=re.M | re.S)
# 「老闆的招」是團隊名單裡那段的標題，不換成稱呼，不然會對不上
rule = rule.replace("老闆的招", "\0").replace("老闆", boss).replace("\0", "老闆的招").replace("<入門包位置>", here).strip()
rule += f"\n\n> 規格和指令裡寫的「老闆」，就是{boss}。"
block = f"{A}\n{rule}\n{B}"
p = f"{home}/.claude/CLAUDE.md"
old = open(p, encoding="utf-8").read() if os.path.exists(p) else ""
m = marks(old)
new = old[:m[0]] + block + old[m[1]:] if m else (old.rstrip() + "\n\n" if old.strip() else "") + block + "\n"
if new != old:
    bak(p)
    save(p, new)
    print("全域規則已更新")
if add:
    print(f"檢查掛上或更新 {add} 支")

if bad:
    print(f"沒裝成的技能：{'、'.join(bad.split())}（其他都裝好了）。給跑這支的 Claude：看上面的錯誤訊息，修好再跑一次這支。")
print(f"完成。程式、指令、技能更新 {n} 項。工作資料夾：{root}")
if clash:
    print(f"\n你原本就有同名的指令，沒有蓋掉：{'、'.join('/' + c for c in clash)}\n"
          f"給跑這支的 Claude：問使用者要不要換成角色機的。要換，就把他原本的檔改名（例：{home}/.claude/commands/{clash[0]}.md 改成 我的{clash[0]}.md）再跑一次這支；"
          f"不換就跟他說：之後打 /{clash[0]} 跑的還是他自己那個。")
wait = [o for o in opts if o[0] not in ok and o[0] not in no]
if wait:
    print("\n有選裝功能還沒判斷，先沒裝：")
    for o in wait:
        o = [x.replace("老闆", boss) for x in o] + [""] * 4
        print(f"- {o[0]}：{o[1]}（{o[2]}）" + ("【要先問使用者】" if o[3].startswith("要問") else ""))
    print("給跑這支的 Claude：標【要先問使用者】的，照 README「選裝引導」用白話問他要不要（討論模式、沒照做寫檢討、固定開頭三個合成一題問），要的話一步步帶他設定；"
          "其他的照「什麼情況才裝」自己判斷，看不出來就問一句。\n"
          f"要裝的寫進 {home}/.claude/角色機_要裝.txt，不裝的寫進 {home}/.claude/角色機_不要裝.txt，一行一個完整名稱（不是編號），另一份有同名的要刪掉，再跑一次這支，加 --不更新。")
print("重開 Claude 或開新視窗後生效。")
PY
