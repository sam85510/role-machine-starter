#!/usr/bin/env python3
# 老闆講話當下（UserPromptSubmit）跑，只塞提醒、從不擋：
# 1. 上一輪檢查留下的待提醒（state/待提醒/<視窗>.json：講中文、決定沒寫下來、固定開頭），這輪塞給 AI，提醒一次就刪。
# 2. 有開「討論模式」：老闆這句前 200 字說要討論 → 塞提醒，並留記號給 討論守門.py；在問原因 → 塞條件句提醒。
# 3. 有開「沒照做寫檢討」：老闆像在指出沒照他說的做 → 塞條件句提醒（誤中也只是多讀一行）。
# 只看前 200 字：老闆常貼整段會議紀錄，裡面的字不算。
# 別的視窗傳話、背景工作通知那輪不塞提醒（留到老闆真的講話），但會把上一句留下的討論記號清掉，免得誤攔背景工作。
# 待提醒裡屬於選裝的（固定開頭、講中文），那個選裝現在關了就丟掉不送。選裝沒開就不做那段；自己出錯就放行。
# 關掉：刪 ~/.claude/settings.json hooks.UserPromptSubmit 裡指向這支的那段。
import json, os, re, sys, time

HERE = os.path.dirname(os.path.abspath(__file__))
MARK_DIR = os.path.join(HERE, "state", "討論")

TALK = re.compile(r"討論一下|先討論|想討論|來討論|我們討論|讨论一下|先讨论|想讨论|来讨论|我们讨论")
TALK_DONE = re.compile(r"討論過|討論完|討論好|剛討論|照討論|討論的結果|讨论过|讨论完|讨论好|刚讨论|照讨论|讨论的结果")
WHY = re.compile(r"為什麼|为什么|是不是.{0,20}(造成|害的|導致|导致)|詢問|询问|問一下|问一下")
MISS = re.compile(r"沒照|没照|不是叫你|沒叫你|没叫你|誰叫你|谁叫你|我不是說|我不是说|我有說|我有说|我剛剛不是|我刚刚不是|我說的是|我说的是|怎麼又|怎么又|為什麼又|为什么又|誤會我|误会我")
COLLEAGUE = re.compile(r"Another Claude session sent a message|<cross-session-message\b|<task-notification>|<scheduled-task")


def enabled():
    def names(fn):
        try:
            return {l.strip() for l in open(os.path.expanduser(f"~/.claude/{fn}"), encoding="utf-8") if l.strip()}
        except Exception:
            return set()
    return names("角色機_要裝.txt") - names("角色機_不要裝.txt")


def mark(sid, on, head=""):
    """討論記號：記下時間和老闆這句的開頭，討論守門.py 用來確認記號是這一輪的"""
    f = os.path.join(MARK_DIR, re.sub(r"[^0-9A-Za-z_-]", "_", sid or "x"))
    try:
        if on:
            os.makedirs(MARK_DIR, exist_ok=True)
            json.dump({"time": time.time(), "head": head.strip()[:100]}, open(f, "w", encoding="utf-8"), ensure_ascii=False)
        elif os.path.exists(f):
            os.remove(f)
    except Exception:
        pass


def main():
    try:
        d = json.load(sys.stdin)
    except Exception:
        return
    prompt = d.get("prompt") or ""
    sid = d.get("session_id") or ""
    head = prompt[:200]
    if COLLEAGUE.search(prompt[:600]) or head.lstrip().startswith("<"):
        mark(sid, False)
        return
    try:
        boss = json.load(open(os.path.expanduser("~/.claude/角色機設定.json"), encoding="utf-8")).get("boss") or "老闆"
    except Exception:
        boss = "老闆"
    on = enabled()
    out = []

    # 1. 上一輪留下的
    try:
        sys.path.insert(0, HERE)
        import 這輪
        items = 這輪.remind_pop(sid)
    except Exception:
        items = []
    # 屬於選裝的提醒：那個選裝現在關了就不送
    items = [i for i in items if not (str(i).startswith("上一則沒有固定開頭") and "固定開頭" not in on)
             and not (str(i).startswith("上一輪中途短句寫了英文") and "講中文檢查" not in on)]
    if items:
        out.append(f"【上一輪沒補完的小事】下面是上一輪檢查留下的提醒，這輪順手做掉，做完不用跟{boss}提：\n"
                   + "\n".join("・" + str(i)[:700] for i in items))

    # 2. 討論模式
    if "討論模式" in on:
        talk = bool(TALK.search(head) or re.match(r"\s*(討論|讨论)", head)) and not TALK_DONE.search(head)
        mark(sid, talk, head)
        if talk:
            out.append(f"【討論】{boss}這句說要討論：先評估不動手。先寫「好在哪」，再寫「站在反方會怎麼挑」，最後講建議怎麼做，"
                       f"等{boss}定了才改檔。記進筆記本可以。如果{boss}其實是叫你照討論結果改，就照改。")
        elif WHY.search(head):
            out.append(f"【問原因】如果{boss}這句是在問原因（為什麼、是不是…造成）：先回答原因和你的評估，不動手改，等他定。"
                       f"他同時明講要你改的話照改；他只講到一件，就只改那一件。")
    else:
        mark(sid, False)

    # 3. 沒照做寫檢討
    if "沒照做寫檢討" in on and MISS.search(head):
        out.append(f"【檢討】如果{boss}是在指出你沒照他說的做：先照他原本的話做完，回覆加三行「檢討」"
                   f"（①他要的是什麼、我做成了什麼 ②是哪裡害我做錯，選一種寫證據：舊規則或技能寫錯、過期、打架／規則沒錯但沒讀、沒照做／少了約束／聽錯意思 ③修了哪裡：回去修出錯的那個地方，不是再多加一條規則；要改規則、技能或檢查先講改哪句，{boss}說好才改；{boss}說「加規則」才加。不寫「下次會注意」）。不是的話忽略這段。")

    if out:
        print(json.dumps({"hookSpecificOutput": {"hookEventName": "UserPromptSubmit",
                                                 "additionalContext": "\n\n".join(out)}}, ensure_ascii=False))


try:
    main()
except Exception:
    pass
