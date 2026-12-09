"""Server-driven screens for the native Planner app (2.0+). The app is a generic renderer: everything it shows,
every button, every swipe, and what happens on tap comes from here. Change this file and the app changes on its
next refresh (planner_server.py reloads it), no rebuild needed.

screen(name, args, state, version, now) -> Screen JSON (see the contract at the bottom of PLAYBOOK 4a)
action(op, args, state, now) -> (changed: bool, response dict)  # response may have screen / sheet / close_sheet / hooks
"""
import datetime
import planner_logic as L

CONFIG_VERSION = "2026-12-08.1"
CHAT_URL = "https://claude.ai/"   # test copy: generic link


def config():
    return {
        "version": CONFIG_VERSION, "kill": False, "kill_message": "Planner is paused for a fix. Back soon.",
        "refresh_s": 15,
        "flags": {"scripts": True, "widgets": True, "live_activity": True, "notifications": True, "siri": True},
        "colors": {
            "bg": {"light": "#e7e4df", "dark": "#171513"}, "card": {"light": "#ffffff", "dark": "#221f1c"},
            "card2": {"light": "#f4f1ec", "dark": "#2a2622"}, "ink": {"light": "#141210", "dark": "#f1ede8"},
            "mute": {"light": "#5f5a54", "dark": "#a9a29a"}, "line": {"light": "#d6d1ca", "dark": "#38332e"},
            "brick": {"light": "#c8371e", "dark": "#e0573d"}, "green": {"light": "#2f6b3a", "dark": "#7fc58b"}},
        "labels": {"offline": "Offline, retrying"},
    }


def short_day(key):
    d = datetime.datetime.strptime(key, "%Y-%m-%d")
    return d.strftime("%a")


def long_day(key):
    d = datetime.datetime.strptime(key, "%Y-%m-%d")
    return "%s, %s %d" % (d.strftime("%a"), d.strftime("%b"), d.day)        # "Mon, Dec 7"


def rel_day(key):
    d = datetime.date.fromisoformat(key)
    t = datetime.date.fromisoformat(L.effective_date())
    n = (d - t).days
    return {0: "Today", 1: "Tomorrow", -1: "Yesterday"}.get(n, ("In %d days" % n) if n > 0 else ("%d days ago" % -n))


def act(op, **args):
    return {"op": op, "args": args}


# ---------- home ----------
def home(view, sel=None, redo_ok=False):
    eff = L.effective_date()
    today = next((d["key"] for d in view["days"] if d["key"] == eff), view["days"][0]["key"] if view["days"] else None)
    sel = sel if any(d["key"] == sel for d in view["days"]) else today
    blocks = []
    keys = [d["key"] for d in view["days"]]
    k = keys.index(sel) if sel in keys else 0
    # day switcher: always the same three buttons, so it never jumps around
    prev_b = ({"label": short_day(keys[k - 1]), "action": act("show_day", day=keys[k - 1])} if k > 0
              else {"label": "Earlier", "action": {"hook": {"type": "toast", "text": "No earlier days kept"}}})
    next_b = ({"label": short_day(keys[k + 1]), "action": act("show_day", day=keys[k + 1])} if k + 1 < len(keys)
              else {"label": "New day", "action": act("new_day")})
    blocks.append({"type": "hstack", "id": "daynav", "spacing": 8, "children": [
        {"type": "button", "label": prev_b["label"], "icon": "chevron.left", "style": "secondary", "full": True, "action": prev_b["action"]},
        {"type": "button", "label": "Today", "icon": "sun.max", "style": "primary" if sel == today else "secondary", "full": True,
         "action": act("show_day", day="today")},
        {"type": "button", "label": next_b["label"], "icon": "chevron.right", "style": "secondary", "full": True, "action": next_b["action"]}]})
    # a short card of titles only: things due today and locked (time-fixed) steps, so the day's hard edges show first
    drow = next((x for x in view["days"] if x["key"] == sel), None)
    urgent = []
    for r in (drow["items"] if drow else []):
        if r["done"] or r["kind"] != "task" or r.get("note"):
            continue
        if r["locked"]:
            if r.get("ended"):
                continue        # a class that's already over isn't time-sensitive anymore
            urgent.append("%s  %s" % (r["time"], r["title"]))
        elif r["due"]:
            urgent.append(r["title"])
    if urgent:
        blocks.append({"type": "card", "id": "pinned", "tone": "plain", "children":
                       [{"type": "text", "text": "TIME-SENSITIVE", "style": "caption", "color": "brick"}] +
                       [{"type": "text", "text": x if len(x) <= 44 else x[:43] + "...", "style": "body"} for x in urgent[:5]]})
    # morning review: things the overnight check wasn't sure about
    props = view.get("proposals") or []
    if sel == today and props:
        kids = [{"type": "text", "text": "REVIEW · %d" % len(props), "style": "caption", "color": "brick"}]
        for p in props:
            kids += [{"type": "text", "text": p["text"], "style": "body"},
                     {"type": "hstack", "spacing": 8, "children": [
                         {"type": "button", "label": "Approve", "icon": "checkmark", "style": "green", "full": True, "action": act("approve", pid=p["id"])},
                         {"type": "button", "label": "Deny", "icon": "xmark", "style": "secondary", "full": True, "action": act("deny", pid=p["id"])},
                         {"type": "button", "label": "Other", "icon": "text.bubble", "style": "secondary", "full": True,
                          "action": {"sheet": "other", "args": {"pid": p["id"]}}}]}]
        blocks.append({"type": "card", "id": "review", "tone": "outline", "children": kids})
    b = view["banner"]
    dsel = next((x for x in view["days"] if x["key"] == sel), None)
    if sel == today:
        blocks.append({"type": "banner", "id": "banner", "text": b["text"], "sub": b["sub"], "tone": b["tone"]})
        blocks.append({"type": "progress", "value": view["progress"], "color": "green"})
    elif dsel and sel < today:
        # a past day: nothing to plan, just say so (planning it only added old calendar events to it)
        blocks.append({"type": "card", "id": "plan", "tone": "plain", "children": [
            {"type": "text", "text": "Past day. Unfinished steps carry to the next day on their own.", "style": "caption", "color": "mute"}]})
    elif dsel:
        kids = [{"type": "text", "text": ("Planned " + dsel["planned_at"]) if dsel.get("planned_at") else "Not planned yet",
                 "style": "caption", "color": "mute"},
                {"type": "button", "label": "Plan this day" if not dsel.get("planned_at") else "Plan again (adds only what's new)",
                 "icon": "wand.and.stars", "style": "primary", "full": True, "action": act("plan_day", day=sel)}]
        blocks.append({"type": "card", "id": "plan", "tone": "plain", "children": kids})
    if dsel and sel >= today:
        prev_end, messy = None, False
        for r in dsel["items"]:
            if r["done"] or r["kind"] != "task" or r.get("note") or r.get("ended") or r["merged"] or r.get("a_ms") is None:
                continue
            if prev_end is not None and r["a_ms"] + L.SLACK < prev_end:
                messy = True
                break
            prev_end = r.get("b_ms") or r["a_ms"]
        if messy:
            blocks.append({"type": "button", "id": "sortday", "label": "Put this day in time order", "icon": "arrow.up.arrow.down",
                           "style": "secondary", "full": True, "action": act("sort_day", day=sel)})
    nc = view.get("now_card") if sel == today else None
    if nc:
        kids = [{"type": "text", "text": nc["label"].upper(), "style": "caption", "color": "brick"},
                {"type": "text", "text": nc["title"], "style": "title"},
                {"type": "text", "text": nc["meta"], "style": "caption", "color": "mute"},
                {"type": "progress", "value": nc["progress"], "color": "brick"},
                # two big buttons on top (the main move), two small ones under: never more than two per row,
                # so labels never get cut off on a phone
                {"type": "hstack", "spacing": 10, "children": (
                    [{"type": "button", "label": "Start", "icon": "play.fill", "style": "primary", "full": True,
                      "action": act("start", id=nc["id"])}] if nc.get("startable") else []) + [
                    {"type": "button", "label": "Done", "icon": "checkmark", "style": "green", "full": True,
                     "action": act("tick", id=nc["id"])}]},
                {"type": "hstack", "spacing": 10, "children": (
                    [{"type": "button", "label": "+5 min", "icon": "plus", "style": "secondary", "full": True,
                      "action": act("more", id=nc["id"])}] if nc["can_more"] else []) + [
                    {"type": "button", "label": "Edit", "icon": "slider.horizontal.3", "style": "secondary", "full": True,
                     "action": {"sheet": "item", "args": {"id": nc["id"]}}}]}]
        if nc.get("next"):
            kids.append({"type": "text", "text": nc["next"], "style": "caption", "color": "mute"})
        blocks.append({"type": "card", "id": "now", "tone": "outline", "children": kids})
    for d in [x for x in view["days"] if x["key"] == sel]:
        rows = [row(r, d["key"]) for r in d["items"]]
        # finished rows go in their own folded section so the day stays short
        done = [x for x, r in zip(rows, d["items"]) if r["done"]]
        open_ = [x for x, r in zip(rows, d["items"]) if not r["done"]]
        blocks.append({"type": "section", "id": "day-" + d["key"], "title": "Plan", "trailing": d["range"], "children": open_})
        if sel >= today:
            blocks.append(notes_section(d))
        if done:
            blocks.append({"type": "section", "id": "done-" + d["key"], "title": "%d done" % len(done),
                           "collapsible": True, "collapsed": True, "children": done})
    blocks.append({"type": "section", "id": "more", "title": "More", "collapsible": True, "collapsed": True, "children": [
        {"type": "button", "label": "Check calendars again (adds only what's new)", "icon": "calendar", "style": "secondary", "full": True,
         "action": act("plan_day", day=sel)}] + [
        {"type": "button", "label": "Re-plan from now (reset pace colours)", "icon": "arrow.clockwise", "style": "secondary", "full": True, "action": act("replan")},
        {"type": "button", "label": "Trash (%d)" % len(view["trash"]), "icon": "trash", "style": "secondary", "full": True, "action": {"sheet": "trash", "args": {}}},
        {"type": "button", "label": "Open the Claude chat", "icon": "bubble.left", "style": "secondary", "full": True, "action": {"hook": {"type": "open_url", "url": CHAT_URL}}},
    ]})
    return {"title": long_day(sel) if sel else "Planner", "subtitle": rel_day(sel) if sel else "", "nav_title": "planner",
            "toolbar": [{"type": "button", "label": "Undo", "icon": "arrow.uturn.backward", "style": "secondary",
                         "action": act("undo")},
                        {"type": "button", "label": "Trash", "icon": "trash", "style": "secondary", "action": {"sheet": "trash", "args": {}}}] + ([{"type": "button", "label": "Redo", "icon": "arrow.uturn.forward",
                         "style": "secondary", "action": act("redo")}] if redo_ok else []), "blocks": blocks,
            "fab": [{"type": "button", "label": "Add", "icon": "plus", "style": "primary", "action": {"sheet": "add", "args": {"day": sel}}},
                    {"type": "button", "label": "Ask Claude", "icon": "sparkles", "style": "primary", "action": {"sheet": "ask", "args": {}}}]}


def notes_section(d):
    """The day's notes (same blocks as the real server's notes_section): one box per saved note with its own
    Delete, an empty box to add the first one, "Add another note" after that."""
    kids = []
    for k, n in enumerate(d.get("notes") or []):
        kids += [{"type": "textfield", "id": "note-" + n["id"], "label": "Note" if len(d["notes"]) == 1 else "Note %d" % (k + 1),
                  "value": n["text"], "placeholder": "Note", "multiline": True, "submit_label": "Save",
                  "accessibility_label": "Note for " + d["title"], "action": act("note_edit", nid=n["id"])},
                 {"type": "button", "label": "Delete note", "icon": "trash", "style": "destructive",
                  "accessibility_label": "Delete this note", "action": act("note_delete", nid=n["id"], day=d["key"])}]
    if d.get("notes"):
        kids.append({"type": "button", "label": "Add another note", "icon": "plus", "style": "secondary", "full": True,
                     "action": {"sheet": "day_note", "args": {"day": d["key"]}}})
    else:
        kids.append({"type": "textfield", "id": "note-add-" + d["key"], "label": "Note", "value": "",
                     "placeholder": "Add a note for " + d["title"], "multiline": True, "submit_label": "Save note",
                     "accessibility_label": "Note for " + d["title"], "action": act("note_add", day=d["key"])})
    return {"type": "section", "id": "notes-" + d["key"], "title": "Notes",
            "trailing": str(len(d.get("notes") or [])) if d.get("notes") else "", "children": kids}


def day_note_sheet(view, args):
    day = (args or {}).get("day")
    d = next((x for x in view["days"] if x["key"] == day), None)
    if not d:
        return {"title": "Gone", "gone": True, "blocks": []}
    return {"title": "New note, " + d["title"], "detents": ["medium"], "blocks": [
        {"type": "textfield", "id": "note-new-" + day, "label": "Note", "value": "", "placeholder": "Type a note",
         "multiline": True, "submit_label": "Save note", "action": act("note_add", day=day, close=True)}]}


def row(r, day):
    task = r["kind"] == "task"
    out = {"type": "row", "id": r["id"], "time": r["time"], "title": r["title"], "sub": r["sub"],
           "strike": r["done"], "indent": r["merged"], "lock": r["locked"], "highlight": r["now"],
           "dim": r["done"] or not task, "draggable": r["can_drag"], "drag_group": day}
    if r["color"]:
        out["time_color"] = r["color"]
    if r["due"] and not r["done"]:
        out["badge"] = {"text": "due", "color": "brick"}
    if r["kind"] == "free":
        out["action"] = {"sheet": "free", "args": {"day": day}}
    if task:
        out["check"] = {"on": r["done"], "action": act("tap_check", id=r["id"])}
        if r.get("started"):
            out["highlight"] = True
            out["badge"] = {"text": "started", "color": "green"}
        out["action"] = {"sheet": "item", "args": {"id": r["id"]}}
        out["swipe"] = {"leading": [{"label": "Undo" if r["done"] else "Done", "icon": "checkmark", "color": "green",
                                     "action": act("untick" if r["done"] else "tick", id=r["id"])}],
                        "trailing": [{"label": "Delete", "icon": "trash", "color": "brick", "action": act("delete", id=r["id"])}]}
    return out


# ---------- sheets ----------
def find_row(view, id_):
    for d in view["days"]:
        for r in d["items"]:
            if r["id"] == id_:
                return d, r
    return None, None


def item_sheet(view, id_):
    d, r = find_row(view, id_)
    if not r:
        return {"title": "Gone", "blocks": [{"type": "text", "text": "That task isn't there anymore.", "style": "body"}]}
    blocks = [{"type": "text", "text": ((r["start"] + (" to " + r["end"] if r["end"] else "")) if r["start"] else "") +
               (" · " + r["hint"] if r["hint"] else ""), "style": "caption", "color": "mute"},
              {"type": "button", "label": "Mark not done" if r["done"] else "Done", "icon": "checkmark",
               "style": "secondary" if r["done"] else "green", "full": True,
               "action": act("untick" if r["done"] else "tick", id=id_, close=True)}]
    if r.get("gone"):
        # the calendar event behind this step was cancelled or moved off the calendar: one tap either way
        blocks[1:1] = [{"type": "text", "text": "This isn't on your calendar anymore.", "style": "body"},
                       {"type": "hstack", "spacing": 8, "children": [
                           {"type": "button", "label": "Remove (to Trash)", "icon": "trash", "style": "destructive", "full": True,
                            "action": act("delete", id=id_, close=True)},
                           {"type": "button", "label": "Keep it", "icon": "checkmark", "style": "secondary", "full": True,
                            "action": act("keep", id=id_, close=True)}]},
                       {"type": "divider"}]
    if r["kind"] == "task":
        blocks.append({"type": "textfield", "label": "Name", "value": r["title"], "placeholder": "Task name", "action": act("rename", id=id_)})
        if not r["locked"]:
            blocks.append({"type": "stepper", "label": "Minutes", "value": r["minutes"], "step": 5, "min": 5, "max": 600, "action": act("minutes", id=id_)})
            if r["m0"] is not None and r["m0"] != r["minutes"]:
                blocks.append({"type": "button", "label": "Reset to %d min" % r["m0"], "style": "secondary", "action": act("reset_minutes", id=id_)})
        blocks.append({"type": "divider"})
        if r["locked"]:
            blocks.append({"type": "timepicker", "label": "Locked at", "value": r["lock_time"], "action": act("set_time", id=id_)})
            if r.get("note"):
                blocks += [{"type": "text", "text": "Marker: pinned to this time, takes no time, other steps flow past it.",
                            "style": "caption", "color": "mute"},
                           {"type": "button", "label": "Make it block time instead", "icon": "lock", "style": "secondary",
                            "action": act("set_note", id=id_, value=False)}]
            else:
                blocks += [{"type": "stepper", "label": "Length (min)", "value": r["minutes"], "step": 5, "min": 0, "max": 600, "action": act("minutes", id=id_)},
                           {"type": "button", "label": "Just a marker (deadline, doesn't block)", "icon": "flag", "style": "secondary",
                            "action": act("set_note", id=id_)}]
            blocks.append({"type": "button", "label": "Unlock", "icon": "lock.open", "style": "secondary", "action": act("unlock", id=id_)})
        else:
            # pick a time straight away (it used to take Lock first, then change the time)
            if not r["done"]:
                hm = datetime.datetime.fromtimestamp(r["a_ms"] / 1000).strftime("%H:%M") if r.get("a_ms") else None
                blocks.append({"type": "timepicker", "label": "Do at a set time", "value": hm, "action": act("set_time", id=id_)})
            blocks.append({"type": "hstack", "spacing": 8, "children": [
                {"type": "button", "label": "Lock at %s" % (r["start"] or "now"), "icon": "lock", "style": "secondary", "full": True, "action": act("lock", id=id_)},
                {"type": "button", "label": "Marker (deadline)", "icon": "flag", "style": "secondary", "full": True, "action": act("set_note", id=id_)}]})
        if not r["done"] and not r.get("note"):
            blocks.append({"type": "toggle", "id": "leave-" + id_, "label": "Leave alarm", "on": bool(r.get("leave_alarm")),
                           "action": act("leave_alarm", id=id_)})
        if not r["done"] and not r["locked"]:
            if r["merged"]:
                blocks.append({"type": "button", "label": "Unmerge", "style": "secondary", "action": act("split", id=id_)})
            else:
                hs = []
                if r["can_merge_up"]:
                    hs.append({"type": "button", "label": "Alongside above", "icon": "arrow.up", "style": "secondary", "full": True, "action": act("merge", id=id_, dir="up")})
                if r["can_merge_down"]:
                    hs.append({"type": "button", "label": "Alongside below", "icon": "arrow.down", "style": "secondary", "full": True, "action": act("merge", id=id_, dir="down")})
                if hs:
                    blocks.append({"type": "hstack", "spacing": 8, "children": hs})
        blocks.append({"type": "divider"})
        # moving: later today, the next day, or another day still ahead (past days aren't offered), two per row
        eff = L.effective_date()
        keys = [x["key"] for x in view["days"]]
        k = keys.index(d["key"])
        moves = []
        if not r["done"] and not r["locked"]:
            moves.append({"type": "button", "label": "Later today" if d["key"] == eff else "To the end", "icon": "arrow.down.to.line",
                          "style": "secondary", "full": True, "action": act("to_end", id=id_, close=True)})
        nxt = keys[k + 1] if k + 1 < len(keys) else "next"
        moves.append({"type": "button", "label": "Tomorrow" if d["key"] == eff else "Next day", "icon": "arrow.right",
                      "style": "secondary", "full": True, "action": act("move", id=id_, day=nxt, close=True)})
        others = [x for x in view["days"] if x["key"] >= eff and x["key"] not in (d["key"], nxt)]
        moves += [{"type": "button", "label": "To " + x["title"], "style": "secondary", "full": True,
                   "action": act("move", id=id_, day=x["key"], close=True)} for x in others]
        for n in range(0, len(moves), 2):
            blocks.append({"type": "hstack", "spacing": 8, "children": moves[n:n + 2]})
        blocks.append({"type": "button", "label": "Delete (goes to Trash)", "icon": "trash", "style": "destructive", "full": True,
                       "action": act("delete", id=id_, close=True)})
    elif r["kind"] == "bed":
        blocks.append({"type": "timepicker", "label": "Bedtime", "value": r["lock_time"], "action": act("set_time", id=id_)})
    return {"title": r["title"], "blocks": blocks}


def free_sheet(view, args):
    d = next((x for x in view["days"] if x["key"] == (args or {}).get("day")), view["days"][0] if view["days"] else None)
    if not d:
        return {"title": "Free time", "blocks": []}
    fr = next((r for r in d["items"] if r["kind"] == "free"), None)
    return {"title": "Free time, " + d["title"], "blocks": [
        {"type": "text", "text": "Free time is your buffer. The goal is the ideal amount. Colours only warn when you drop "
                                 "below it, and go red when you'd eat into sleep.", "style": "caption", "color": "mute"},
        {"type": "text", "text": "Right now: %d min" % (fr["minutes"] if fr else 0), "style": "headline"},
        {"type": "stepper", "label": "Goal (min)", "value": d.get("goal_free", 60), "step": 15, "min": 0, "max": 300,
         "action": act("set_goal", day=d["key"])}]}


def other_sheet(view, args):
    p = next((x for x in view.get("proposals") or [] if x["id"] == (args or {}).get("pid")), None)
    return {"title": "Tell Claude", "blocks": [
        {"type": "text", "text": p["text"] if p else "", "style": "caption", "color": "mute"},
        {"type": "textfield", "label": "What should happen instead?", "value": "", "placeholder": "Type it", "multiline": True,
         "submit_label": "Send", "action": act("other_submit", pid=(args or {}).get("pid"))}]}


def add_sheet(view, args):
    # the day the Add button was pressed on (it used to always add to the oldest day kept)
    keys = [d["key"] for d in view["days"]]
    day = (args or {}).get("day")
    if day not in keys and day != "next":
        eff = L.effective_date()
        day = eff if eff in keys else (keys[-1] if keys else "next")
    opts = [{"value": day, "label": day}]
    return {"title": "Add a task", "blocks": [
        {"type": "text", "text": ("Adds to %s, at the end before free time. Drag it after." % long_day(day)) if day != "next" else
                 "Adds to a new day after the last one.", "style": "caption", "color": "mute"},
        {"type": "textfield", "label": "What is it?", "value": "", "placeholder": "Task name", "submit_label": "Add",
         "action": act("add_submit", day=opts[0]["value"] if opts else "next", m=30)},
        # switch which day it goes on without closing the sheet
        {"type": "hstack", "spacing": 8, "children": [
            {"type": "button", "label": "Today" if x == L.effective_date() else ("Tomorrow" if n == 1 else
                                                                                  ("New day" if x == "next" else short_day(x))),
             "style": "primary" if x == day else "secondary", "full": True, "action": {"sheet": "add", "args": {"day": x}}}
            for n, x in enumerate(([k for k in keys if k >= L.effective_date()] + ["next"])[:3])]},
        {"type": "text", "text": "30 min to start; change it on the task.", "style": "caption", "color": "mute"}]}


def ask_sheet(state=None):
    """Like the real server: the conversation (last 4 lines) above the message box. The test server answers
    every message itself with a fixed line (no Claude routine here)."""
    thread = [{"type": "text", "text": "%s: %s" % ("You" if m["by"] == "me" else "Claude", m["text"]), "style": "caption",
               "color": "mute" if m["by"] == "me" else "ink"} for m in ((state or {}).get("ask_thread") or [])[-4:]]
    return {"title": "Ask Claude", "blocks": [
        {"type": "text", "text": "Goes to your main Claude chat. The reply shows here.", "style": "caption", "color": "mute"}] +
        ([{"type": "section", "id": "s-conversation-", "title": "Conversation", "children": thread}] if thread else []) + [
        {"type": "textfield", "id": "askbox", "label": "Message", "value": "", "placeholder": "Type your message", "multiline": True,
         "submit_label": "Send", "return_submits": True, "action": act("ask")},
        {"type": "button", "label": "Open the Claude chat", "icon": "bubble.left", "style": "secondary", "full": True,
         "action": {"hook": {"type": "open_url", "url": CHAT_URL}}}]}


def trash_sheet(view):
    rows = [{"type": "row", "id": "tr%d" % x["index"], "title": x["title"], "sub": "from %s, deleted %s" % (x["from"], x["when"]),
             "swipe": {"leading": [{"label": "Restore", "icon": "arrow.uturn.backward", "color": "green", "action": act("restore", index=x["index"], close=True)}]},
             "action": act("restore", index=x["index"], close=True)} for x in view["trash"]]
    if not rows:
        rows = [{"type": "text", "text": "Trash is empty.", "style": "body", "color": "mute"}]
    else:
        rows = [{"type": "text", "text": "Tap a task to put it back.", "style": "caption", "color": "mute"}] + rows + \
               [{"type": "button", "label": "Empty trash", "style": "destructive", "action": act("empty_trash", close=True)}]
    return {"title": "Trash", "blocks": rows}


def screen(name, args, state, version, now):
    view = L.build_view(state, version, now)
    view["proposals"] = state.get("proposals") or []
    for d in view["days"]:
        g = next((x for x in state["groups"] if x.get("day") == d["key"]), {})
        if g.get("planned_at"):
            d["planned_at"] = L.fmt(g["planned_at"])
        d["notes"] = L.notes_on(state, d["key"])
    if name == "item":
        sc = item_sheet(view, (args or {}).get("id"))
    elif name == "add":
        sc = add_sheet(view, args)
    elif name == "ask":
        sc = ask_sheet(state)
    elif name == "trash":
        sc = trash_sheet(view)
    elif name == "free":
        sc = free_sheet(view, args)
    elif name == "other":
        sc = other_sheet(view, args)
    elif name == "day_note":
        sc = day_note_sheet(view, args)
    else:
        sc = home(view, state.get("view_day"),
                  redo_ok=state.get("undo_base") is not None and state["undo_base"] < state.get("undo_top", -1))
    return {"name": name, "args": args or {}, "config": config(), "screen": sc, "hooks": [], "scripts": {}}


# ---------- actions ----------
def log_decision(p, decided, text=None):
    """Every approve / deny / other goes in planner/decisions.jsonl, so Claude learns what he wants."""
    import json, os
    path = os.path.join(os.path.dirname(os.path.abspath(__file__)), "planner", "decisions.jsonl")
    with open(path, "a", encoding="utf-8") as f:
        f.write(json.dumps({"at": datetime.datetime.now().isoformat(timespec="seconds"), "decided": decided,
                            "proposal": p, "text": text}, ensure_ascii=False) + "\n")


def action(op, args, state, now, ask_fn):
    """Returns (changed, extra) where extra may hold hooks / close_sheet / sheet name to re-show."""
    args = dict(args or {})
    close = args.pop("close", False)
    hooks, sheet = [], None
    if op == "noop":
        return False, {}
    # a tap on something that's already gone (deleted on another device) just refreshes
    if args.get("id") and op not in ("set_goal",) and not L.find(state, args["id"]):
        return False, {"hooks": [{"type": "toast", "text": "That task isn't there anymore"}], "close_sheet": True}
    if op == "undo":
        return undo(state)
    if op == "redo":
        return redo(state)
    # any real change starts a fresh undo history (so Redo is gone after it)
    state.pop("undo_base", None)
    state.pop("undo_top", None)
    if op == "reorder":
        args["day"] = args.get("group")
    if op == "plan_day":
        import planner_planday as P
        notes = P.plan_day(state, args.get("day"), now)
        return True, {"hooks": [{"type": "haptic", "style": "success"},
                                {"type": "toast", "text": ("Added %d: " % len([n for n in notes if n[0] in "+c"]) + ", ".join(n.lstrip("+ ") for n in notes[:3])) if notes else "Nothing new to add"}]}
    if op in ("approve", "deny", "other_submit"):
        props = state.setdefault("proposals", [])
        p = next((x for x in props if x["id"] == args.get("pid")), None)
        if not p:
            return False, {"close_sheet": True}
        props.remove(p)
        decided = {"approve": "approved", "deny": "denied", "other_submit": "other"}[op]
        log_decision(p, decided, args.get("value"))
        if op == "approve" and p.get("action"):
            note = L.apply(state, dict(p["action"]), now)
            return True, {"hooks": [{"type": "haptic", "style": "success"}, {"type": "toast", "text": "Done: " + p["text"][:40]}]}
        if op == "other_submit":
            ask_fn("About this suggestion: \"%s\"\n%s" % (p["text"], args.get("value") or ""))
            return True, {"close_sheet": True, "hooks": [{"type": "toast", "text": "Saved for Claude"}]}
        return True, {"hooks": [{"type": "haptic", "style": "light"}]}
    if op == "show_day":
        state["view_day"] = None if args.get("day") == "today" else args.get("day")
        return True, {"hooks": [{"type": "haptic", "style": "light"}, {"type": "scroll_to", "id": "daynav"}]}
    if op == "new_day":
        days = [g for g in state["groups"] if L.is_day(g)]
        ng = L._next_day(state, days[-1]) if days else None
        state["view_day"] = ng["day"] if ng else None
        return True, {"hooks": [{"type": "haptic", "style": "light"}]}
    if op == "more":
        it = L.find(state, args["id"])
        L.apply(state, {"op": "minutes", "id": args["id"], "m": (it.get("m") or 0) + 5}, now)
        hooks.append({"type": "toast", "text": "+5 min"})
    elif op == "tick_now":
        times, ends, hits, now_ids = L.schedule(state, now)
        if not now_ids:
            return False, {"hooks": [{"type": "toast", "text": "Nothing running right now"}]}
        L.apply(state, {"op": "tick", "id": now_ids[0]}, now)
        hooks.append({"type": "haptic", "style": "success"})
    elif op == "add_submit":
        title = (args.get("value") or "").strip()
        if not title:
            return False, {"hooks": [{"type": "toast", "text": "Type a name first"}]}
        L.apply(state, {"op": "add", "title": title, "m": args.get("m", 30), "day": args.get("day", "next")}, now)
        hooks += [{"type": "haptic", "style": "success"}, {"type": "toast", "text": "Added " + title}]
        close = True
    elif op == "ask":
        text = (args.get("value") or "").strip()
        if not text:
            return False, {}
        ask_fn(text)
        th = state.setdefault("ask_thread", [])
        th += [{"by": "me", "text": text[:2000]}, {"by": "claude", "text": "Got it (test server reply)."}]
        return True, {"sheet_name": ("ask", {}), "hooks": [{"type": "haptic", "style": "success"},
                                                          {"type": "toast", "text": "Sending to Claude", "seconds": 3}]}
    else:
        a = {"op": op}
        a.update(args)
        if "value" in args:     # generic controls send their value; map it onto the op's own field
            v = args["value"]
            if op == "minutes":
                a["m"] = v
            elif op == "rename":
                a["title"] = v
            elif op == "set_time":
                a["hhmm"] = v
        note = L.apply(state, a, now)
        if note in ("ignored", "unknown op"):
            return False, {"hooks": [{"type": "toast", "text": "Couldn't do that (%s)" % note}]}
        it = L.find(state, args.get("id")) if args.get("id") else None
        if op == "tick" or (op == "tap_check" and it and it.get("d")):
            # finished steps fold away into "done", so always say so and offer the way back
            hooks += [{"type": "haptic", "style": "success"},
                      {"type": "toast", "text": "Done: " + (it.get("t", "")[:40] if it else ""), "action_label": "Undo",
                       "action": act("untick", id=args.get("id"))}]
        elif op in ("note_add", "note_delete"):
            hooks.append({"type": "toast", "text": "Note added" if op == "note_add" else "Note deleted"})
        elif op == "delete":
            hooks += [{"type": "haptic", "style": "warning"},
                      {"type": "toast", "text": "Deleted", "action_label": "Undo", "action": act("restore", index=0)}]
        if op in ("rename", "minutes", "reset_minutes", "lock", "unlock", "set_time", "merge", "split", "leave_alarm") and not close:
            sheet = ("item", {"id": args.get("id")})
        if op == "set_goal":
            sheet = ("free", {"day": args.get("day")})
        if op in ("start", "tap_check"):
            hooks.append({"type": "haptic", "style": "light"})
    return True, {"hooks": hooks, "close_sheet": close, "sheet_name": sheet}


def _flat(state):
    """id -> (title, day, done, minutes, locked time) for every real item, to say what an undo changed."""
    out = {}
    for g in state.get("groups", []):
        for i in g.get("items", []):
            if i.get("bed") or i.get("free"):
                continue
            out[i["id"]] = (i.get("t", ""), g.get("day") or g.get("g"), bool(i.get("d")), i.get("m") or 0, i.get("fa"))
    return out


def describe_change(before, after):
    """Short plain list of what changed going from `before` to `after` (titles only)."""
    a, b = _flat(before), _flat(after)
    bits = []
    for k in b:
        if k not in a:
            bits.append("restored: " + b[k][0])
    for k in a:
        if k not in b:
            bits.append("removed: " + a[k][0])
    for k in a:
        if k in b and a[k] != b[k]:
            t0, d0, x0, m0, f0 = a[k]
            t1, d1, x1, m1, f1 = b[k]
            if x0 != x1:
                bits.append(("unticked: " if x0 else "ticked: ") + t1)
            elif t0 != t1:
                bits.append("renamed: %s → %s" % (t0, t1))
            elif d0 != d1:
                bits.append("moved: %s → %s" % (t1, d1))
            elif m0 != m1:
                bits.append("%s: %d → %d min" % (t1, m0, m1))
            elif f0 != f1:
                bits.append("time: " + t1)
    if not bits:
        return "order or settings only"
    more = len(bits) - 3
    return "; ".join(b_[:45] for b_ in bits[:3]) + (" (+%d more)" % more if more > 0 else "")


def _backups():
    import os, glob
    bdir = os.path.join(os.path.dirname(os.path.abspath(__file__)), "planner", "backups")
    return bdir, sorted(int(os.path.basename(f)[6:12]) for f in glob.glob(os.path.join(bdir, "state-*.json")))


def _load(bdir, v):
    import json, os
    with open(os.path.join(bdir, "state-%06d.json" % v), encoding="utf-8") as f:
        return json.load(f).get("state", {})


def _jump(state, v, top, verb):
    bdir, _ = _backups()
    old = _load(bdir, v)
    what = describe_change(state, old)
    keep_day = state.get("view_day")
    state.clear()
    state.update(old)
    state["undo_base"], state["undo_top"] = v, top
    if keep_day:
        state["view_day"] = keep_day
    can_redo = v < top
    hook = {"type": "toast", "text": "%s: %s" % (verb, what)}
    if verb == "Undid":
        hook.update({"action_label": "Redo", "action": act("redo")})
    elif can_redo:
        hook.update({"action_label": "Redo", "action": act("redo")})
    return True, {"hooks": [{"type": "haptic", "style": "light"}, hook]}


def undo(state):
    """Step back one saved version and say exactly what came back or went away. Each press goes one further back;
    Redo walks forward again; any new change ends the chain. Uses planner/backups/state-NNNNNN.json
    (= the state at version NNNNNN)."""
    bdir, vers = _backups()
    if state.get("undo_base") is not None:
        top = state.get("undo_top", state["undo_base"])
        target = [v for v in vers if v < state["undo_base"]]
    else:
        top = vers[-1] + 1 if vers else 0          # the current version, saved as a backup on the next write
        target = [v for v in vers if v < top]
    if not target:
        return False, {"hooks": [{"type": "toast", "text": "Nothing left to undo"}]}
    return _jump(state, target[-1], top, "Undid")


def redo(state):
    """Walk forward again after Undo, up to where the undo chain started."""
    if state.get("undo_base") is None:
        return False, {"hooks": [{"type": "toast", "text": "Nothing to redo"}]}
    bdir, vers = _backups()
    top = state.get("undo_top", state["undo_base"])
    target = [v for v in vers if state["undo_base"] < v <= top]
    if not target:
        return False, {"hooks": [{"type": "toast", "text": "Nothing to redo"}]}
    return _jump(state, target[0], top, "Redid")


# ---------- widget + notifications ----------
def widget(state, version, now):
    view = L.build_view(state, version, now)
    nc = view.get("now_card") or {}
    times = L.schedule(state, now)[0]
    end = times.get(nc.get("id"), {}).get("b") if nc else None
    return {"title": view["title"], "now_title": nc.get("title", "All done"), "now_meta": nc.get("meta", ""),
            "now_end_ms": end, "next": nc.get("next", ""), "banner": view["banner"]["text"],
            "progress": view["progress"], "updated_ms": now}


MY_CAL = "calendar.my_calendar"   # test copy: generic name


def notifications(state, now):
    """Local notifications for the next 24 h: a heads-up 5 min before each locked step, and when each open step
    is due to start. The app replaces all pending ones with this list on every refresh."""
    L.normalize(state)          # carries move into today first, so yesterday's leftovers don't notify twice
    times = L.schedule(state, now)[0]
    today = L.effective_date(now)
    out = []
    for g in state.get("groups", []):
        if g.get("day") and g["day"] < today:
            continue                # steps left on a past day don't get their own alarms
        for i in g.get("items", []):
            t = times.get(i.get("id"), {})
            if i.get("d") or i.get("free") or t.get("a") is None or t["a"] <= now or t["a"] > now + 86400000:
                continue
            if i.get("bed"):
                out.append({"id": "n-" + i["id"], "at_ms": t["a"] - 20 * L.MIN, "title": "Bed in 20 min", "body": "Wind down."})
            elif L.is_lock(i) and i.get("cal") == MY_CAL and not i.get("note"):
                continue            # My Calendar events already ring 15 min before (Apple's own alert): one alert each
            elif i.get("note") and i.get("u"):
                out.append({"id": "n-" + i["id"], "at_ms": t["a"] - 60 * L.MIN, "title": i.get("t", ""),
                            "body": "Due at %s" % L.fmt(t["a"])})     # a deadline: an hour's warning, not 5 min
            elif L.is_lock(i):
                out.append({"id": "n-" + i["id"], "at_ms": t["a"] - 5 * L.MIN, "title": i.get("t", ""),
                            "body": "Starts at %s" % L.fmt(t["a"])})
            elif not i.get("w"):
                out.append({"id": "n-" + i["id"], "at_ms": t["a"], "title": "Next: " + i.get("t", ""),
                            "body": "%d min" % (i.get("m") or 0)})
    return [n for n in out if n["at_ms"] > now][:40]
