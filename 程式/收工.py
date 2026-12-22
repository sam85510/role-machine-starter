#!/usr/bin/env python3
# 收工自動跑，四項檢查：
# 1. 筆記本太長（擋一次；只看這輪改過的，別的任務的不管） 2. 規格太長（只看這輪讀過、改過的規格；不擋，下一句提醒，老闆說好才搬）
# 3. 老闆做了決定卻沒寫下來（不擋：觸發字很寬、常誤中，改存 state/待提醒/，老闆下一句話進來時由 提醒.py 提醒一次）
# 4. 有產出卻沒記日誌（擋一次）
# 1、4 看的是檔案大小和工具動作，所以照舊擋；3 是看老闆講的字，只提醒；2 要搬很多東西，不能叫 AI 自己動手，只提醒。
# 排程自動跑的視窗不擋。自己出錯就放行。關掉：刪 ~/.claude/settings.json 裡指向這支的那一段
import datetime, glob, hashlib, json, os, re, sys

HOOKS = os.path.dirname(os.path.abspath(__file__))
STATE = os.path.join(HOOKS, "state")
LIMIT = 10000  # 筆記本超過這個字數，新視窗就可能讀不完
SPEC_LIMIT = 8000  # 規格超過這個字數，每次帶這位都整份讀，太長就漏
WORK_MIN = 3   # 上次記日誌之後，幾次有產出的動作才擋

DECIDE = re.compile(r"(?<![一確])定|決定|就這樣|以後|不要|別再|改成|改用|換成|規則|記得|一律|都要|不用|用這個|選[A-Za-z0-9一二三四五]|照這樣|取消")
SHORT_OK = re.compile(r"^(好|好的|好啊|可以|OK|ok|對|同意|就這個|[A-Da-d1-5])[。！!～~ ]*$")
ASK = re.compile(r"[？?]\s*$|嗎|是不是|會不會|對不對|要不要|呢")
# 有執行 記進度.sh（後面接了內容）就算記過，不管參數有沒有加引號、有沒有用反斜線換行；只是讀它（cat 記進度.sh）不算
LOGGED = re.compile(r"記進度\.sh[\"']?(?:[ \t]|\\\n)+(?!\d*[|;&<>])[^\s\\]")
WRITE_TOOLS = {"Edit", "Write", "NotebookEdit", "Artifact", "SendMessage"}

def block(reason):
    print(json.dumps({"decision": "block", "reason": reason}, ensure_ascii=False))
    sys.exit(0)

def once(key, value):
    """同一件事只擋一次：value 跟上次一樣就回 False"""
    os.makedirs(STATE, exist_ok=True)
    f = os.path.join(STATE, hashlib.md5(key.encode("utf-8")).hexdigest())  # 用完整路徑算，不同的檔不會共用同一筆
    if os.path.exists(f) and open(f, encoding="utf-8").read() == value:
        return False
    open(f, "w", encoding="utf-8").write(value)
    return True

def remind(sid, text):
    try:
        sys.path.insert(0, HOOKS)
        import 這輪
        這輪.remind_add(sid, text)
    except Exception:
        pass


def this_turn(path):
    """回傳（這一輪用過的工具、這一輪從什麼時候開始）"""
    try:
        sys.path.insert(0, HOOKS)
        import 這輪
        rows = 這輪.load(path)
        start = next((r.get("timestamp") for r in reversed(rows) if 這輪._real_user(r)), None)
        return 這輪.turn(rows)["tools"], when(start)
    except Exception:
        return [], None


def when(ts):
    try:
        return datetime.datetime.fromisoformat(str(ts).replace("Z", "+00:00")).timestamp()
    except Exception:
        return None


def size_of(f):
    """有幾個字。舊檔可能不是 UTF-8（例如 Big5），照樣算得出來，不能整支停掉"""
    with open(f, encoding="utf-8", errors="replace") as fh:
        return len(fh.read())


def books_edited(tools, start, root):
    """這一輪改成功的筆記本：用改檔工具改的，或用終端機指令寫的（指令裡有「資料夾/筆記/檔名」、而且檔案是這輪才變的）"""
    edited = {os.path.realpath(os.path.expanduser(str((t.get("input") or {}).get("file_path") or "")))
              for t in tools if t.get("name") in ("Edit", "Write", "MultiEdit") and not t.get("error")}
    cmds = "\n".join(str((t.get("input") or {}).get("command") or "") for t in tools if t.get("name") == "Bash")
    out = []
    for f in notebooks(root):
        if os.path.basename(f) == "歷史.md":
            continue
        name = os.path.relpath(f, root)  # 別的資料夾可能有同名的筆記，要連資料夾一起看
        if os.path.realpath(f) in edited or (start and name in cmds and os.path.getmtime(f) >= start):
            out.append(f)
    return out


def specs_touched(tools, root):
    """這一輪讀過、改過的規格（含用 加規則.sh 加規則的），只看這些，不掃全部"""
    out = set()
    for tl in tools:
        i = tl.get("input") or {}
        p = str(i.get("file_path") or i.get("notebook_path") or "")
        if p.endswith("/規格.md") and "/角色/" in p:
            out.add(os.path.realpath(os.path.expanduser(p)))
        m = re.search(r"加規則\.sh[\"']?\s+[\"']?([^\"'\s]+)", str(i.get("command", "")))
        if m:
            out.add(os.path.realpath(os.path.join(root, "角色", m.group(1), "規格.md")))
    return [f for f in out if os.path.exists(f)]


def notebooks(root):
    """任務筆記本：<資料夾>/筆記/<任務>.md，和客戶案的 <資料夾>/<客戶>/筆記.md"""
    return glob.glob(os.path.join(root, "*", "筆記", "*.md")) + glob.glob(os.path.join(root, "*", "*", "筆記.md"))

def read_turns(path):
    """回傳（是不是排程、老闆最後一句、上次記日誌後的產出次數、上次記日誌的編號）"""
    last, work, sched, first, logs, made, log_id = None, 0, False, True, {}, set(), ""
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for line in fh:
            try:
                d = json.loads(line)
            except Exception:
                continue
            c = d.get("message", {}).get("content") if isinstance(d.get("message"), dict) else None
            if d.get("type") == "user" and isinstance(c, list):
                for b in c:  # 沒做成的不算：改檔失敗不算產出；記日誌失敗（例如外接碟沒接）不算記過，把次數加回來
                    if isinstance(b, dict) and b.get("type") == "tool_result" and b.get("is_error"):
                        i = b.get("tool_use_id")
                        work += logs.pop(i, 0) - (1 if i in made else 0)
                        made.discard(i)
            if d.get("type") == "user" and not d.get("isMeta") and not d.get("isCompactSummary"):  # 壓縮後的摘要不是老闆講的話
                if isinstance(c, list):  # 有的版本把打字內容包成清單；工具結果不算老闆講的話
                    c = "".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text") or None
                if isinstance(c, str):
                    if first and "<scheduled-task" in c[:200]:
                        sched = True
                    first = False
                    human = (d.get("origin") or {}).get("kind") in (None, "human")
                    if human and not c.lstrip().startswith(("<", "This session is being continued", "Stop hook feedback")):
                        last = (d.get("uuid") or "", d.get("timestamp") or "", c.strip())
            elif d.get("type") == "assistant" and isinstance(c, list):
                for b in c:
                    if not isinstance(b, dict) or b.get("type") != "tool_use":
                        continue
                    if b.get("name") == "Bash" and LOGGED.search(str((b.get("input") or {}).get("command", ""))):
                        logs[b.get("id")], log_id = work, str(b.get("id"))
                        work, made = 0, set()
                    elif b.get("name") in WRITE_TOOLS:
                        work += 1
                        made.add(b.get("id"))
    return sched, last, work, log_id

def main():
    try:
        inp = json.load(sys.stdin)
        cfg = json.load(open(os.path.expanduser("~/.claude/角色機設定.json"), encoding="utf-8"))
    except Exception:
        return
    if inp.get("stop_hook_active"):
        return
    path, sid = inp.get("transcript_path") or "", inp.get("session_id") or "x"
    if not os.path.exists(path):
        return
    root, boss = cfg["root"], cfg.get("boss") or "老闆"
    sched, last, work, log_id = read_turns(path)
    if sched:
        return
    files = notebooks(root) + glob.glob(os.path.join(root, "角色", "*", "規格.md"))
    tools, start = this_turn(path)

    for f in books_edited(tools, start, root):
        size = size_of(f)
        if size > LIMIT and once(f"long-{f}", str(size // 1500)):
            block(f"{f} 已經 {size} 字，超過 1 萬字，新視窗可能讀不完。"
                  f"請現在整理：做完的事和舊決定搬到同資料夾的 歷史.md（不刪），筆記本只留手上的事和最近的決定，壓到 8000 字內。"
                  f"整理完在回覆補一句：搬了哪幾件到 歷史.md。")

    for f in specs_touched(tools, root):
        size = size_of(f)
        if size > SPEC_LIMIT and once(f"spec-{f}", str(size // 1500)):
            remind(sid, f"{f} 已經 {size} 字，超過 8000 字，每次帶這位都整份讀，太長就漏。"
                        f"如果{boss}還沒說過要整理：先用一兩句問他要不要照工作資料夾 彎路清單.md 第 27 條，把「做某件事才用到的做法」搬到同一位底下的 做法/<做什麼>.md，"
                        f"他說好才搬；搬完逐條對過，一條都不能少。他說過不用就忽略這段。")

    if last:
        uid, ts, text = last
        if not ASK.search(text) and (DECIDE.search(text) or SHORT_OK.match(text)):
            t = when(ts)
            newest = max([os.path.getmtime(f) for f in files] or [0])
            if t and newest < t and once(f"decide-{sid}", uid):
                short = text if len(text) <= 40 else text[:40] + "…"
                remind(sid, f"上一輪{boss}說「{short}」，像是一個決定或同意，但筆記本沒更新。如果是決定：寫進這件任務筆記本的「試行中」（附日期），不用問{boss}要不要建規則；"
                            f"{boss}說「加規則」才用 加規則.sh 寫進那位的規格。不是決定就忽略這段。")

    if work >= WORK_MIN and once(f"log-{sid}", f"{log_id}-{work}"):
        helper = os.path.join(HOOKS, "記進度.sh")
        block(f"收工前先記一行進度日誌（上次記錄後做了 {work} 次有產出的動作）。記完照原本的方式回覆，不用提這件事：\n"
              f"sh \"{helper}\" \"<視窗名>\" \"<主線>\" \"<做了什麼，一句話>\" \"<下一步或卡在哪>\"")


try:
    main()
except Exception:
    pass
