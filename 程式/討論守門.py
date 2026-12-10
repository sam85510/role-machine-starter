#!/usr/bin/env python3
# 選裝「討論模式」：老闆這句說要討論（提醒.py 留了記號），AI 卻要改檔 → 在動手前擋一次（PreToolUse）。
# 擋了老闆看不到；如果老闆其實是叫它改（例：照剛討論的改），AI 再做一次就會過（擋之前先把記號用掉）。
# 只認這一輪的記號：記號記的那句要是這輪老闆講的那句、而且 2 小時內；不是就當沒有，放行並清掉。
# 放行：路徑有「筆記」「進度日誌」的（討論時記筆記本是該做的）。所以檔名剛好叫「討論筆記.md」也會放行。
# 只攔 Edit、Write、NotebookEdit 這幾種一般改檔；用終端機指令改檔的不管（判斷不準，記日誌也是終端機指令），不保證全攔。
# 每次擋記一行到 state/擋人紀錄.txt。沒開這個選裝、記號壞了、清不掉記號、讀不到對話紀錄，一律放行。
# 關掉：把「討論模式」寫進 ~/.claude/角色機_不要裝.txt 再跑一次安裝。
import datetime, json, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
ALLOW = re.compile(r"筆記|笔记|進度日誌|进度日志")
MAX_AGE = 2 * 3600


def this_turn_head(path):
    """這輪老闆講的那句開頭；這輪不是老闆開的就回 None"""
    sys.path.insert(0, HERE)
    import 這輪
    rows = 這輪.load(path)
    if 這輪.opener(rows) != "boss":
        return None
    for r in reversed(rows):
        if 這輪._real_user(r):
            return 這輪._text((r.get("message") or {}).get("content"))
    return None


def main():
    try:
        on = {l.strip() for l in open(os.path.expanduser("~/.claude/角色機_要裝.txt"), encoding="utf-8") if l.strip()}
        no = {l.strip() for l in open(os.path.expanduser("~/.claude/角色機_不要裝.txt"), encoding="utf-8") if l.strip()}
        if "討論模式" not in on or "討論模式" in no:
            return
        d = json.load(sys.stdin)
    except Exception:
        return
    sid = d.get("session_id") or ""
    f = os.path.join(HERE, "state", "討論", re.sub(r"[^0-9A-Za-z_-]", "_", sid or "x"))
    if not os.path.exists(f):
        return
    ti = d.get("tool_input") or {}
    path = str(ti.get("file_path") or ti.get("notebook_path") or "")
    if ALLOW.search(path):
        return
    # 記號是不是這一輪的
    try:
        m = json.load(open(f, encoding="utf-8"))
        head = this_turn_head(d.get("transcript_path") or "")
        valid = (time.time() - float(m["time"]) < MAX_AGE and head is not None
                 and m.get("head") and head.strip()[:100].startswith(m["head"][:60]))
    except Exception:
        valid = False
    # 先把記號用掉；清不掉就放行（不然會一直擋）
    try:
        os.remove(f)
    except Exception:
        return
    if not valid:
        return
    try:
        boss = json.load(open(os.path.expanduser("~/.claude/角色機設定.json"), encoding="utf-8")).get("boss") or "老闆"
    except Exception:
        boss = "老闆"
    try:
        with open(os.path.join(HERE, "state", "擋人紀錄.txt"), "a", encoding="utf-8") as fh:
            fh.write(f"{datetime.datetime.now():%Y-%m-%d %H:%M}｜討論守門｜{d.get('tool_name', '')} {path}\n")
    except Exception:
        pass
    print(json.dumps({"hookSpecificOutput": {"hookEventName": "PreToolUse", "permissionDecision": "deny",
        "permissionDecisionReason": f"{boss}這句說要討論，先評估不動手：先寫「好在哪」、再寫「站在反方會怎麼挑」，等他定了才改。"
                                    f"如果他其實是叫你改（例：照剛討論的改），再做一次就會過。"}}, ensure_ascii=False))


try:
    main()
except Exception:
    pass
