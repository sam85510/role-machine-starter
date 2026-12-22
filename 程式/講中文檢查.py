#!/usr/bin/env python3
# Stop hook：這輪 AI 最後一則回覆裡有整句英文，就擋一次，叫它整則改用繁體中文重寫。
# 起因：規則第一行寫了要講中文，AI 還是常講英文（規則一長就漏），改用程式擋。
# 程式碼區塊、`行內程式碼`、網址、檔案路徑、連結網址、「」裡引用的原文都先拿掉。
# 算英文句：一行裡連續 6 個以上英文單字、而且裡面至少 2 個小寫一般單字；或一行沒有中文、4 個以上英文單字、至少 2 個小寫一般單字。
#   產品名、指令、檔名、名稱串（例：Chrome、Claude in Chrome）這種不算。
# 只有最後一則有英文才擋（中途短句有英文就擋，整則重寫反而讓老闆看到重複；實測一個月 92 次擋有 88 次是這種）。
#   中途短句有英文 → 不擋，存進 state/待提醒/，老闆下一句話進來時由 提醒.py 提醒一次。
# 別的視窗傳來的訊息也算新的一輪（不然同一句舊英文會在之後每輪被重擋）。
# 同一則只擋一次（stop_hook_active）。自己出錯就放行。
# 關掉：刪 ~/.claude/settings.json hooks.Stop 裡指向這支的那段。
import json, os, re, sys

WORD = r"[A-Za-z][A-Za-z'’\-]*"
RUN = re.compile(r"(?:%s[ ,;:.!?()\"/]+){5,}%s" % (WORD, WORD))
CJK = re.compile(r"[㐀-鿿]")
STRIP = [
    re.compile(r"<system-reminder>.*?</system-reminder>", re.S),  # 系統提示混進回覆不算
    re.compile(r"```.*?```", re.S),
    re.compile(r"`[^`\n]*`"),
    re.compile(r"\[[^\]\n]*\]\([^)]*\)"),
    re.compile(r"https?://\S+"),
    re.compile(r"(?<![0-9A-Za-z\u3400-\u9fff])(?:~|\.{0,2})?/[^\s，。、）)]+"),  # 日期斜線（11/17：）不當路徑
    re.compile(r"\S+@\S+|@\w+"),  # 信箱、帳號
    re.compile(r"\b[\w\-]+\.(?:py|sh|md|json|txt|html|js|css|mov|mp4|png|jpg|pdf|zip)\b"),
    re.compile(r"<[^>\n]+>"),
    re.compile(r"「[^」\n]*」|『[^』\n]*』"),  # 中文引號裡引用的英文（錯誤訊息、原句）
    re.compile(r"\b\w*_\w*\b"),  # 有底線的工具名、變數名
    re.compile(r"\b[0-9a-fA-F]{6,}(?:-[0-9a-fA-F]+)+\b"),  # uuid、視窗編號
    re.compile(r"\b[A-Za-z0-9\-]+(?:\.[A-Za-z0-9\-]+)+(?:/\S*)?"),  # 網域、帶點的名字
]
LOWER = re.compile(r"\b[a-z][a-z'’]+\b")  # 一般小寫單字（句子才會有）


def text_of(c):
    if isinstance(c, str):
        return c
    if isinstance(c, list):
        return "\n".join(b.get("text", "") for b in c if isinstance(b, dict) and b.get("type") == "text")
    return ""


def turn_start(r):
    """這一輪從哪開始：老闆的話、別的視窗傳來的訊息、收工檢查回饋"""
    if r.get("type") != "user":
        return False
    if (r.get("origin") or {}).get("kind") == "peer":
        return True
    t = text_of((r.get("message") or {}).get("content"))
    if t.startswith("Stop hook feedback") or t.lstrip().startswith("Another Claude session sent a message"):
        return True
    return real_user(r)


def real_user(r):
    if r.get("type") != "user" or r.get("isMeta"):
        return False
    c = (r.get("message") or {}).get("content")
    if isinstance(c, list) and any(isinstance(b, dict) and b.get("type") == "tool_result" for b in c):
        return False
    t = text_of(c)
    return bool(t.strip()) and not t.startswith("Stop hook feedback")


def said_this_turn(path):
    rows = []
    with open(path, encoding="utf-8", errors="ignore") as fh:
        for ln in fh:
            try:
                rows.append(json.loads(ln))
            except Exception:
                pass
    start = 0
    for i in range(len(rows) - 1, -1, -1):
        if turn_start(rows[i]):
            start = i + 1
            break
    out = []
    for r in rows[start:]:
        c = (r.get("message") or {}).get("content")
        if r.get("type") == "assistant" and isinstance(c, list):
            for b in c:
                if isinstance(b, dict) and b.get("type") == "text" and b.get("text", "").strip():
                    out.append(b["text"])
    return out


def english_lines(text):
    for rx in STRIP:
        text = rx.sub(" ", text)
    bad = []
    for line in text.splitlines():
        s = line.strip(" \t-*>#|0123456789.、")
        if not s or s.startswith(("UserPromptSubmit hook", "Stop hook feedback", "Linked sessions now")):
            continue
        if s.startswith(("{", "[")) and '":' in s:  # 整行 JSON 資料
            continue
        words = re.findall(WORD, s)
        cjk = len(CJK.findall(s))
        m = next((m for m in RUN.finditer(s) if len(LOWER.findall(m.group(0))) >= 2), None)
        if m:
            bad.append(m.group(0)[:100])
        elif len(words) >= 4 and cjk == 0 and len(LOWER.findall(s)) >= 2:
            bad.append(s[:100])
    return bad


def main():
    try:
        d = json.load(sys.stdin)
    except Exception:
        return
    if d.get("stop_hook_active") or not d.get("transcript_path"):
        return
    try:
        said = said_this_turn(d["transcript_path"])
    except Exception:
        return
    # 收工那一刻，對話紀錄檔不一定寫到最後一則，所以先用 Claude 直接給的那份；沒給才拿紀錄檔的最後一則
    last = d.get("last_assistant_message") or (said[-1] if said else "")
    if said and said[-1].strip() == last.strip():
        said = said[:-1]
    bad = english_lines(last)
    if not bad:
        mid = []
        for t in said:
            mid += english_lines(t)
        if mid and d.get("session_id"):
            try:
                sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
                import 這輪
                這輪.remind_add(d["session_id"], "上一輪中途短句寫了英文（例：「" + mid[0] + "」）。中途短句也要用繁體中文（角色機規則開頭講繁體中文那行），這輪起注意。")
            except Exception:
                pass
        return
    print(json.dumps({"decision": "block", "reason":
        "【講中文】這輪寫給老闆看的字裡有英文句子，例如：「" + bad[0] + "」" + ("（共 " + str(len(bad)) + " 處）" if len(bad) > 1 else "") +
        "。角色機規則開頭講繁體中文那行：給老闆看的字都用繁體中文，包括中途短句、表格、說明；只有程式碼、檔名、網址、產品名可以留英文；要給別的工具用的英文提示詞放進 ``` 程式碼區塊。"
        "請把整則改用繁體中文重寫，老闆只看你重寫的這一則，前一則的結論和要他做的事都要寫進來。"}, ensure_ascii=False))


main()
