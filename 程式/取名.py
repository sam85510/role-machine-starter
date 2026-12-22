#!/usr/bin/env python3
# 幫專長取人名：把一項或好幾項專長併進同一個名字
# 用法：取名.py "<名字>" "<專長>" ["<專長>" ...]
#       取名.py --完成    （開張做完，之後更新不再補回預設的 5 項）
import json, os, re, shutil, sys

RULE = "## 規則（日期｜規則｜原因）"
FLAG = ".已開張"


def split(text):
    """切成：專長內容、規則列"""
    head, _, rules = text.partition(RULE)
    return head.strip(), [l for l in rules.splitlines() if l.strip()]


def section(skill, body):
    """把一份專長規格變成名字底下的一段"""
    out = [f"## 專長：{skill}"]
    for line in body.splitlines():
        if line.startswith("# "):
            continue
        out.append("#" + line if line.startswith("## ") else line)
    return "\n".join(out).strip()


def update_table(path, name, gone, gained):
    """名單表格：拿掉已併進來的那幾列（gone），名字那列換成最新的"""
    rows = open(path, encoding="utf-8").read().splitlines()
    cells = lambda l: [c.strip() for c in l.strip().strip("|").split("|")]
    is_row = lambda l: l.startswith("|") and not l.startswith("|---")
    keep, at, old = [], None, []
    for l in rows:
        if is_row(l) and cells(l)[0] != "名字" and cells(l)[0] in gone + [name]:
            if at is None:
                at = len(keep)
            if cells(l)[0] == name:
                old = [s.strip() for s in cells(l)[1].split("、")]
            continue
        keep.append(l)
    if at is None:
        at = max([i for i, l in enumerate(keep) if l.startswith("|")] or [len(keep) - 1]) + 1
    all_skills = old + [s for s in gained if s not in old]
    keep.insert(at, f"| {name} | {'、'.join(all_skills)} | {name}/規格.md |")
    text = "\n".join(keep).rstrip() + "\n"
    open(path, "w", encoding="utf-8").write(text)
    return all_skills


def move_in(src, dst, skill):
    """把 src 資料夾裡的東西全部搬進 dst，不蓋掉也不刪：撞名的在檔名後面加上原本是誰的"""
    for name in sorted(os.listdir(src)):
        a, b = os.path.join(src, name), os.path.join(dst, name)
        if name == ".DS_Store":
            os.remove(a)
        elif os.path.isdir(a) and os.path.isdir(b):
            move_in(a, b, skill)
        else:
            stem, ext = os.path.splitext(name)
            n = 1
            while os.path.lexists(b):
                n += 1
                b = os.path.join(dst, f"{stem}（原{skill}{'' if n == 2 else n - 1}）{ext}")
            shutil.move(a, b)
    os.rmdir(src)


def main():
    cfg = json.load(open(os.path.expanduser("~/.claude/角色機設定.json"), encoding="utf-8"))
    base = os.path.join(cfg["root"], "角色")
    args = sys.argv[1:]
    if args == ["--完成"]:
        open(os.path.join(base, FLAG), "w").close()
        print("開張完成")
        return
    if len(args) < 2:
        sys.exit('用法：取名.py "<名字>" "<專長>" ["<專長>" ...]')
    args = [a.strip() for a in args]
    name, skills = args[0], list(dict.fromkeys(args[1:]))
    # 名字和專長都會變成資料夾名，先檢查，有問題就停，什麼都不動
    for a in args:
        if not a or any(c in a for c in "/\\|\n\r\t") or a.startswith((".", "_")):
            sys.exit(f"「{a}」不能用：名字和專長不能是空的，不能有 / \\ | 或換行，也不能用 . 或 _ 開頭")
    me, table = os.path.join(base, name), os.path.join(base, "團隊名單.md")
    target = os.path.join(me, "規格.md")
    template = open(os.path.join(base, "_範本", "規格.md"), encoding="utf-8").read()
    open(table, encoding="utf-8").close()
    for i, a in enumerate([name] + skills):
        d = os.path.join(base, a)
        if os.path.islink(d):
            sys.exit(f"角色/{a} 是一個連結，不是真的資料夾，先停。")
        for b in ([name] + skills)[:i]:
            if a != b and os.path.exists(d) and os.path.exists(os.path.join(base, b)) and os.path.samefile(d, os.path.join(base, b)):
                sys.exit(f"「{a}」和「{b}」在這台電腦上是同一個資料夾（大小寫不算不同名字），先停。只想改大小寫，請直接改資料夾名和團隊名單。")

    # 名字已經有規格就接在後面，不蓋掉長出來的規則
    if os.path.isfile(target) and not (name in skills and len(open(target, encoding="utf-8").read().split("## 專長：")) == 1):
        head, rules = split(open(target, encoding="utf-8").read())
        parts = [head]
    else:
        head, rules = f"# {name}｜規格", []
        parts = [head]
    has = lambda s: any(re.search(rf"^## 專長：{re.escape(s)}\s*$", x, re.M) for x in parts)  # 整行一樣才算有，「企劃」不會被「企劃書」頂掉

    moved, gained = [], []
    for skill in skills:
        src = os.path.join(base, skill, "規格.md")
        body = split(template)[0]
        if os.path.isfile(src):
            body, more = split(open(src, encoding="utf-8").read())
            if skill != name:
                moved.append(skill)
            rules += [r for r in more if r not in rules]
        whole = re.split(r"(?m)^(?=## 專長：)", body)
        if len(whole) > 1:  # 這位自己就身兼好幾項：一項一項接過來，名單才會寫他真的會什麼
            for sec in whole[1:]:
                title, _, rest = sec.strip().partition("\n")
                s = title[len("## 專長："):].strip()
                gained.append(s)
                if not has(s):
                    parts.append(sec.strip())
                elif not any(rest.strip() in x for x in parts):
                    parts.append(f"## 專長：{s}（原{skill}）\n{rest}".strip())
            continue
        gained.append(skill)
        if not has(skill):
            parts.append(section(skill, body))

    os.makedirs(me, exist_ok=True)
    text = "\n\n".join(parts) + f"\n\n{RULE}\n" + "\n".join(rules) + ("\n" if rules else "")
    open(target, "w", encoding="utf-8").write(text)
    for skill in moved:
        # 規格已經併進去，原檔留一份在「合併前」；做法、歷史、筆記跟著搬過去
        old, keep = os.path.join(base, skill), os.path.join(me, "合併前")
        os.makedirs(keep, exist_ok=True)
        b, n = os.path.join(keep, f"{skill}_規格.md"), 1
        while os.path.lexists(b):
            n += 1
            b = os.path.join(keep, f"{skill}_規格_{n}.md")
        shutil.move(os.path.join(old, "規格.md"), b)
        more = [f for f in sorted(os.listdir(old)) if f != ".DS_Store"]
        move_in(old, me, skill)
        print(f"{skill} 併進 {name}：原本的規格留在 {b}" + (f"，{'、'.join(more)} 搬到 {me}" if more else ""))
    done = update_table(table, name, skills, gained)
    print(f"{name} 會：{'、'.join(done)}")


if __name__ == "__main__":
    main()
