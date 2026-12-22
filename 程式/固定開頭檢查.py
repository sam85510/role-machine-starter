#!/usr/bin/env python3
# 選裝「固定開頭」：每則回覆第一行要是「hi <稱呼>」。開頭不見了＝AI 可能忘了規則的警報，這支會提醒它重讀規則。
# 收工時（Stop）看這輪最後一則的第一行，**不擋、也不叫它補字**（補上去警報就失效了）：
#   沒寫 → 存一句到 state/待提醒/，老闆下一句話進來時由 提醒.py 叫它把規則整段重讀一次。
#   寫了 → 把之前存的這類提醒拿掉。
# 不看：這輪不是老闆講話開始的（別的視窗傳話、背景工作、排程、壓縮）、這輪 AI 沒寫字、沒開這個選裝。
# 自己出錯就放行。關掉：把「固定開頭」寫進 ~/.claude/角色機_不要裝.txt 再跑一次安裝。
import json, os, re, sys

HERE = os.path.dirname(os.path.abspath(__file__))
TAG = "上一則沒有固定開頭"


def main():
    try:
        on = {l.strip() for l in open(os.path.expanduser("~/.claude/角色機_要裝.txt"), encoding="utf-8") if l.strip()}
        no = {l.strip() for l in open(os.path.expanduser("~/.claude/角色機_不要裝.txt"), encoding="utf-8") if l.strip()}
        if "固定開頭" not in on or "固定開頭" in no:
            return
        cfg = json.load(open(os.path.expanduser("~/.claude/角色機設定.json"), encoding="utf-8"))
        d = json.load(sys.stdin)
    except Exception:
        return
    boss, sid, path = cfg.get("boss") or "老闆", d.get("session_id") or "", d.get("transcript_path") or ""
    if not sid or not os.path.exists(path):
        return
    sys.path.insert(0, HERE)
    import 這輪
    rows = 這輪.load(path)
    if 這輪.opener(rows) != "boss":
        return
    # 收工那一刻，對話紀錄檔不一定寫到最後一則，所以先用 Claude 直接給的那份
    last = d.get("last_assistant_message") or 這輪.turn(rows)["last"]
    if not last.strip():
        return
    first = next((l for l in last.splitlines() if l.strip()), "")
    first = re.sub(r"^[\s#>*_]+", "", first)
    if first.lower().startswith(f"hi {boss}".lower()):
        這輪.remind_drop(sid, TAG)
        return
    這輪.remind_add(sid, f"{TAG}「hi {boss}」，代表規則可能沒讀到。這輪先把 ~/.claude/CLAUDE.md 的角色機規則整段重讀一次再回，回覆照常寫開頭。")


try:
    main()
except Exception:
    pass
