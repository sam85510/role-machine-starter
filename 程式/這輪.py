#!/usr/bin/env python3
# 收工檢查共用：讀對話紀錄，整理「這一輪」（老闆最後一句真的話、或別的視窗傳來的訊息之後）AI 做了哪些工具動作、講了什麼。
# 檢查程式看「有沒有真的去查」這種動作，不靠掃 AI 用字決定擋不擋。
import json, os, re

# 算「去查」的工具：讀檔、搜尋、跑指令、上網、開瀏覽器、讀頁面資料庫、派子助手
LOOK_TOOLS = {"Read", "Grep", "Glob", "Bash", "WebFetch", "WebSearch", "Agent", "Task",
              "ArtifactData", "ArtifactComments", "NotebookRead", "ReadMcpResourceTool"}
NOT_LOOK = {"ToolSearch", "TodoWrite", "Skill", "SendMessage", "AskUserQuestion", "Edit", "Write",
            "NotebookEdit", "ScheduleWakeup", "ExitPlanMode", "EnterPlanMode"}

# 打不開、被擋、逾時（＝沒查成，要換方法）；不含「檔案不存在／404」那種＝查過確實沒有
ACCESS_FAIL = re.compile(
    r"timed? ?out|(?-i:\b(ETIMEDOUT|ECONNREFUSED|ECONNRESET|ENOTFOUND)\b)|Unable to connect|Failed to connect|"
    r"Could not resolve host|net::ERR|Forbidden|Unauthorized|rate.?limit|Too Many Requests|"
    r"Service Unavailable|Bad Gateway|Operation not permitted|Permission denied|not connected|"
    r"HTTPError|URLError|ConnectionError|TimeoutError|TimeoutExpired|"
    r"HTTP[/ 0-9.]*(Error )?(401|403|407|429|5\d\d)\b|status( code)?[ :=]+(401|403|429|5\d\d)\b|"
    r"無法連接|連不上|逾時|超時|拒絕存取", re.I)
# 被老闆或權限系統拒絕：規則是不硬試、交給老闆，不算要再試的失敗
USER_DENY = re.compile(r"doesn't want to proceed|was rejected|denied by|has been denied|"
                       r"user declined|auto mode classifier|blocked by (a )?hook|hook.*block", re.I)
# 指令自己寫錯（指令不存在、語法錯）＝不是被擋，是要改指令，不算
SELF_ERR = re.compile(r"command not found|syntax error|SyntaxError|unrecognized option|usage:", re.I)


def is_look(name, inp=None):
    if name in NOT_LOOK:
        return False
    if name == "Artifact":
        return (inp or {}).get("action") in ("read", "list")
    return name in LOOK_TOOLS or name.startswith("mcp__")


def _text(c):
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        out = []
        for b in c:
            if isinstance(b, dict):
                if b.get("type") == "text":
                    out.append(b.get("text", ""))
                elif b.get("type") == "tool_result":
                    out.append(_text(b.get("content")))
        return "\n".join(out)
    return ""


def _peer(r):
    """別的視窗傳來的訊息（isMeta 但算新的一輪；沒算的話，舊的那輪會一直被重查）"""
    if r.get("type") != "user":
        return False
    if (r.get("origin") or {}).get("kind") == "peer":
        return True
    c = (r.get("message") or {}).get("content")
    return _text(c).lstrip().startswith("Another Claude session sent a message")


def _real_user(r):
    if _peer(r):
        return True
    if r.get("type") != "user" or r.get("isMeta"):
        return False
    c = (r.get("message") or {}).get("content")
    if isinstance(c, str):
        return not c.startswith("Stop hook feedback")
    if isinstance(c, list):
        has_text = any(isinstance(b, dict) and b.get("type") == "text" for b in c)
        has_res = any(isinstance(b, dict) and b.get("type") == "tool_result" for b in c)
        if has_text and not has_res:
            t = _text(c)
            return not t.startswith("Stop hook feedback")
    return False


def load(path):
    rows = []
    try:
        with open(path, encoding="utf-8", errors="ignore") as fh:
            for ln in fh:
                try:
                    rows.append(json.loads(ln))
                except Exception:
                    pass
    except Exception:
        pass
    return rows


def turn(rows):
    """回傳 dict：said（這輪 AI 講的字，依序）、last（最後一則有字的回覆）、tools（[{name,input,error,result}]）、fb（這輪收到的收工檢查回饋）"""
    start = 0
    for i in range(len(rows) - 1, -1, -1):
        if _real_user(rows[i]):
            start = i + 1
            break
    said, tools, fb, by_id = [], [], [], {}
    for r in rows[start:]:
        m = r.get("message") or {}
        c = m.get("content")
        if r.get("type") == "assistant" and isinstance(c, list):
            for b in c:
                if not isinstance(b, dict):
                    continue
                if b.get("type") == "text" and b.get("text", "").strip():
                    said.append(b["text"])
                elif b.get("type") == "tool_use":
                    t = {"name": b.get("name", ""), "input": b.get("input") or {}, "error": False, "result": ""}
                    tools.append(t)
                    by_id[b.get("id")] = t
        elif r.get("type") == "user":
            if isinstance(c, str) and c.startswith("Stop hook feedback"):
                fb.append(c)
                continue
            if isinstance(c, list):
                for b in c:
                    if isinstance(b, dict) and b.get("type") == "tool_result":
                        t = by_id.get(b.get("tool_use_id"))
                        if t is not None:
                            t["error"] = bool(b.get("is_error"))
                            t["result"] = _text(b.get("content"))[:2000]
                    elif isinstance(b, dict) and b.get("type") == "text" and b.get("text", "").startswith("Stop hook feedback"):
                        fb.append(b["text"])
    return {"said": said, "last": said[-1] if said else "", "tools": tools, "fb": fb}


def looks(tools):
    return [t for t in tools if is_look(t["name"], t["input"])]


def access_fail(t):
    """這個工具動作是不是「打不開、被擋、逾時」。被老闆／權限擋的不算（規則是交給老闆）。"""
    if not is_look(t["name"], t["input"]):
        return False
    r = t["result"][:600]
    if USER_DENY.search(r) or SELF_ERR.search(r):
        return False
    if t["error"] and ACCESS_FAIL.search(r):
        return True
    # 網頁類工具：沒標錯但內容開頭就是連線錯誤
    if (t["name"] in ("WebFetch",) or "navigate" in t["name"] or "get_page_text" in t["name"]) and ACCESS_FAIL.search(r[:200]):
        return True
    return False


def edited_notes(tools):
    for t in tools:
        if t["name"] in ("Edit", "Write", "MultiEdit"):
            p = str(t["input"].get("file_path", ""))
            if "筆記" in p or "/角色/" in p:
                return True
        if t["name"] == "Bash" and "筆記" in str(t["input"].get("command", "")) and re.search(r">>|tee|sed -i|python", str(t["input"].get("command", ""))):
            return True
    return False


NOT_BOSS = re.compile(r"<task-notification>|<scheduled-task|<cross-session-message|Another Claude session sent a message")


def opener(rows):
    """這一輪是誰開的：「boss」＝老闆真的講話；「other」＝別的視窗傳話、背景工作通知、排程、壓縮摘要；找不到回 None"""
    for i in range(len(rows) - 1, -1, -1):
        r = rows[i]
        if not _real_user(r):
            continue
        if _peer(r) or r.get("isCompactSummary"):
            return "other"
        kind = (r.get("origin") or {}).get("kind")
        if kind and kind != "human":  # 背景工作通知、排程這類，不是老闆講話
            return "other"
        t = _text((r.get("message") or {}).get("content")).lstrip()
        if t.startswith("<") or t.startswith("This session is being continued") or NOT_BOSS.search(t[:600]):
            return "other"
        return "boss"
    return None


# 待提醒：檢查不擋，把要講的話存起來，老闆下一句話進來時由 提醒.py 塞給視窗（提醒一次就刪）
REMIND_DIR = os.path.join(os.path.dirname(os.path.abspath(__file__)), "state", "待提醒")


def _remind_file(sid):
    return os.path.join(REMIND_DIR, re.sub(r"[^0-9A-Za-z_-]", "_", sid or "x") + ".json")


def _remind_load(sid):
    try:
        items = json.load(open(_remind_file(sid), encoding="utf-8"))
        return items if isinstance(items, list) else []
    except Exception:
        return []


def remind_add(sid, text):
    if not sid or not text:
        return
    os.makedirs(REMIND_DIR, exist_ok=True)
    items = _remind_load(sid)
    if text not in items:
        items.append(text)
    json.dump(items[-6:], open(_remind_file(sid), "w", encoding="utf-8"), ensure_ascii=False)


def remind_drop(sid, prefix):
    """拿掉開頭是 prefix 的提醒（例：這輪已經改好了）"""
    items = _remind_load(sid)
    keep = [i for i in items if not str(i).startswith(prefix)]
    if len(keep) != len(items):
        json.dump(keep, open(_remind_file(sid), "w", encoding="utf-8"), ensure_ascii=False)


def remind_pop(sid):
    """拿出全部待提醒並刪檔"""
    items = _remind_load(sid)
    try:
        os.remove(_remind_file(sid))
    except Exception:
        pass
    return items
