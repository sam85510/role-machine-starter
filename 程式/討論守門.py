#!/usr/bin/env python3
# 選裝「討論模式」：老闆這句說要討論（提醒.py 留了記號），AI 卻要改檔 → 在動手前擋一次（PreToolUse）。
# 擋了老闆看不到；如果老闆其實是叫它改（例：照剛討論的改），AI 讀到理由後再做一次就會過。
# AI 同一則回覆可能一次改好幾個檔：那則的全部攔，下一則才放行（只攔第一個的話，第二個會在它讀到理由之前就改掉）。
# 只認這一輪的記號：記號記的那句要是這輪老闆講的那句、而且 2 小時內；不是就當沒有，放行並清掉。
# 放行：「筆記」「進度日誌」資料夾裡的 .md、檔名有這幾個字的 .md（討論時記筆記本是該做的）。
# 只攔 Edit、Write、NotebookEdit 這幾種一般改檔；用終端機指令改檔的不管（判斷不準，記日誌也是終端機指令），不保證全攔。
# 每次擋記一行到 state/擋人紀錄.txt。沒開這個選裝、記號壞了、清不掉記號、讀不到對話紀錄，一律放行。
# 關掉：把「討論模式」寫進 ~/.claude/角色機_不要裝.txt 再跑一次安裝。
import datetime, json, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
NOTE = "(筆記|笔记|進度日誌|进度日志)"
ALLOW = re.compile(rf"(^|/){NOTE}/.*\.md$|{NOTE}[^/]*\.md$")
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


def same_reply(path, first, tid):
    """這次改檔跟剛剛擋掉的那次，是不是 AI 同一則回覆裡的"""
    sys.path.insert(0, HERE)
    import 這輪
    ids = {}
    for r in 這輪.load(path):
        m = r.get("message") or {}
        if r.get("type") == "assistant" and isinstance(m.get("content"), list):
            for b in m["content"]:
                if isinstance(b, dict) and b.get("type") == "tool_use":
                    ids[b.get("id")] = m.get("id")
    a, b = ids.get(first.get("id")), ids.get(tid)
    if a and b:
        return a == b
    # 對話紀錄還沒寫到，只能看時間：同一則裡的幾個動作幾乎同時來，AI 讀完理由再做一次要好幾秒。判斷不準時最多讓它多做一次
    return time.time() - float(first.get("time") or 0) < 5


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
    m = {}
    try:
        m = json.load(open(f, encoding="utf-8"))
        head = this_turn_head(d.get("transcript_path") or "")
        valid = (time.time() - float(m["time"]) < MAX_AGE and head is not None
                 and m.get("head") and head.strip()[:100].startswith(m["head"][:60]))
    except Exception:
        valid = False
    tid = d.get("tool_use_id") or ""
    if not valid or ("擋過" in m and not same_reply(d.get("transcript_path") or "", m["擋過"], tid)):
        try:
            os.remove(f)
        except Exception:
            pass
        return
    # 擋之前先記下擋了哪一個；記不進去就放行（不然會一直擋）
    if "擋過" not in m:
        m["擋過"] = {"id": tid, "time": time.time()}
        try:
            text = json.dumps(m, ensure_ascii=False)
            open(f, "w", encoding="utf-8").write(text)
        except Exception:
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
