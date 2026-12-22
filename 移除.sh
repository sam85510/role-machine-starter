#!/bin/bash
# 角色機入門包：移除
# 用法：bash 移除.sh          只列出會動哪些東西，什麼都不改
#       bash 移除.sh --確定    真的移除
# 順序固定：先從 settings.json 撤掉檢查，再搬檔案（反過來的話，Claude 會找不到檢查程式）。
# 不刪任何檔：全部搬到 ~/.claude/角色機_已移除-<日期時間>/。工作資料夾（筆記、日誌、角色）完全不動。
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
GO=0
case "${1:-}" in "") ;; --確定) GO=1 ;; *) echo "看不懂的參數：$1"; exit 1 ;; esac
. "$HERE/程式/找python.sh"
[ -n "$PY" ] || { echo "這台電腦沒有能用的 python3，沒辦法安全改設定檔，先停。你的設定和檔案都還沒動。"; exit 1; }
if other_config; then
  echo "你的 Claude 設定放在 $CLAUDE_CONFIG_DIR（有設 CLAUDE_CONFIG_DIR），角色機只會裝在 ~/.claude，不確定你要動哪一份，先停。要移除 ~/.claude 那份，就跑：env -u CLAUDE_CONFIG_DIR bash 移除.sh"
  exit 1
fi
"$PY" - "$HOME" "$HERE" "$(date +%Y-%m-%d-%H%M%S)" "$GO" <<'PY'
import hashlib, json, os, re, shutil, sys
home, here, ts, go = sys.argv[1:]
go = go == "1"
C = f"{home}/.claude"
away = f"{C}/角色機_已移除-{ts}"


def stop(msg):
    sys.exit(msg + "\n你的設定和檔案都還沒動。")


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


def read(p):
    return open(p, encoding="utf-8").read() if os.path.exists(p) else ""


# 先全部看過，有問題就停，不做一半
try:
    cfg = json.loads(read(f"{C}/角色機設定.json") or "{}")
except Exception:
    cfg = {}
try:
    st = read(f"{C}/settings.json")
    s = json.loads(st) if st.strip() else {}
    hooks, off = {}, []
    for ev, items in (s.get("hooks") or {}).items():
        keep = []
        for it in items:
            hs = it.get("hooks", [])
            rest = [h for h in hs if "/hooks/角色機/" not in str(h.get("command", ""))]
            off += [str(h.get("command", "")) for h in hs if h not in rest]
            if rest or not hs:
                keep.append({**it, "hooks": rest} if hs else it)
        if keep:
            hooks[ev] = keep
except Exception as e:
    stop(f"{C}/settings.json 讀不出來，格式有錯（{e}）。先請 Claude 幫你修好，再跑一次。")
old = read(f"{C}/CLAUDE.md")
m = marks(old)
if m is False:
    stop(f"{C}/CLAUDE.md 裡角色機那段的開頭、結尾記號對不起來，硬刪可能刪到你自己寫的規則。先請 Claude 幫你看，把記號補好再跑一次。")

# 指令：是我們放的才搬（有紀錄，或跟這包的一模一樣；舊版裝的沒有紀錄，看內容是不是角色機的）
put, move, mine = cfg.get("裝過") or {}, [], []
for f in ("收工.md", "新專長.md", "開張.md", "收技能.md", "收.md"):
    p = f"{C}/commands/{f}"
    if not os.path.exists(p):
        continue
    t = read(p)
    if f"指令/{f}" in put or t == read(f"{here}/程式/{f}") or ("裝過" not in cfg and cfg and "老闆" in t):
        move.append((p, f"commands/{f}"))
    else:
        mine.append(f[:-3])
for p, rel in ((f"{C}/hooks/角色機", "hooks/角色機"), (f"{C}/skills/rule-checkup", "skills/rule-checkup"),
               (f"{C}/skills/widget-making", "skills/widget-making"), (f"{C}/角色機_要裝.txt", "角色機_要裝.txt"),
               (f"{C}/角色機_不要裝.txt", "角色機_不要裝.txt"), (f"{C}/角色機設定.json", "角色機設定.json")):
    if os.path.lexists(p):
        move.append((p, rel))

if not (off or m or cfg or os.path.isdir(f"{C}/hooks/角色機")):  # 只有同名的技能，不是跟著角色機裝的，不動
    print("沒有找到角色機的東西，不用移除。")
    sys.exit(0)
do = "" if go else "會"
known = ("開工.py", "提醒.py", "討論守門.py", "收工.py", "標題檢查.py", "講中文檢查.py", "主線符號.py", "固定開頭檢查.py", "沒找到要再試.py", "互動頁要有開關.py")
own = [c for c in off if not any(f"/角色機/{k}\"" in c for k in known)]
if go:
    os.makedirs(away)
    for f in ("settings.json", "CLAUDE.md"):
        if os.path.exists(f"{C}/{f}"):
            shutil.copy2(f"{C}/{f}", f"{away}/{f}.移除前")
    if off:
        if hooks:
            s["hooks"] = hooks
        else:
            s.pop("hooks", None)
        save(f"{C}/settings.json", json.dumps(s, ensure_ascii=False, indent=2))
    if m:
        a, b = old[:m[0]].rstrip("\n"), old[m[1]:].lstrip("\n")
        save(f"{C}/CLAUDE.md", a + ("\n\n" if a.strip() and b.strip() else "\n" if a.strip() else "") + b)
    left = []
    for p, rel in move:
        try:
            os.makedirs(os.path.dirname(f"{away}/{rel}"), exist_ok=True)
            shutil.move(p, f"{away}/{rel}")
        except OSError as e:  # 有一個搬不動，其他照搬，最後講是哪個
            left.append((rel, e))
    move = [(p, rel) for p, rel in move if rel not in [r for r, _ in left]]
print(f"要動的是這裡：{C}")
if off:
    print(f"1. {do}從 settings.json 撤掉 {len(off)} 支檢查（你自己加的其他檢查留著）")
if own:
    print("   其中這幾支是你自己放在角色機資料夾裡的，會跟著停，程式檔一起搬走：\n" + "\n".join("   - " + c for c in own))
if m:
    print(f"2. {do}拿掉 CLAUDE.md 裡標記的角色機那段（你自己寫的規則留著）")
if move:
    print(f"3. {do}搬走這些（不刪，放到 {away}）：\n" + "\n".join("   - " + r for _, r in move))
if mine:
    print(f"4. 這幾個指令不是角色機放的，不動：{'、'.join('/' + x for x in mine)}")
if cfg.get("root"):
    print(f"工作資料夾 {cfg['root']} 完全不動，要留要刪你自己決定。")
if go:
    if left:
        print("這幾個搬不動，還留在原位（檢查已經撤掉，留著不會有作用）：\n" + "\n".join(f"   - {C}/{r}（{e.strerror}）" for r, e in left))
    print(f"移除完成，開新視窗後生效。\n要反悔：把 {away} 裡的 角色機設定.json、角色機_要裝.txt、角色機_不要裝.txt 搬回 {C}，再跑 bash \"{here}/安裝.sh\" --不更新，就會照原本的稱呼、資料夾、選裝裝回來。\n"
          f"改之前的 settings.json 和 CLAUDE.md 也留在那裡，檔名後面多了「.移除前」。")
else:
    print("以上只是列出來，什麼都還沒動。確定要移除：bash 移除.sh --確定")
PY
