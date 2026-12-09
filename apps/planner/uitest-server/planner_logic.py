"""Planner logic, server side. The native app only draws what build_view() returns and sends actions to apply().
Same rules as the web checklist:
- Open steps chain in his order: each starts when the one before ends, from now (or the day's start if later).
- Locked steps (classes, meetings) sit at their set time; the chain continues after them. Steps never jump a lock.
- A merged step runs alongside the step it's merged with.
- Each day ends with Free time, then a locked Bed. Free time shrinks first when he runs late, then bed slides.
- Pace colour on each time: green ahead, plain on track (within 5 min), yellow to orange to red the later it is.
planner_server.py reloads this file when it changes, so logic fixes go live without a restart.
"""
import colorsys, copy, datetime, time, uuid

MIN = 60000
SLACK = 5 * MIN
BUFFER_MIN = 10      # breathing room after every open step, like passing time between classes (his ask, 12/8)


# ---------- helpers ----------
def fmt(ms):
    d = datetime.datetime.fromtimestamp(ms / 1000)
    return "%d:%02d" % (d.hour % 12 or 12, d.minute)


def hhmm(ms):
    d = datetime.datetime.fromtimestamp(ms / 1000)
    return "%02d:%02d" % (d.hour, d.minute)


def day_ms(day, hh, mm):
    """Local time on a YYYY-MM-DD day, in ms. Times before 5 AM count as after midnight."""
    d = datetime.datetime.strptime(day, "%Y-%m-%d").replace(hour=hh, minute=mm)
    if hh < 5:
        d += datetime.timedelta(days=1)
    return int(d.timestamp() * 1000)


def is_lock(i):
    return bool(i.get("fix"))


def is_day(g):
    return bool(g.get("day"))


def items(state):
    return [i for g in state.get("groups", []) for i in g.get("items", [])]


def find(state, id_):
    return next((i for i in items(state) if i.get("id") == id_), None)


def group_of(state, id_):
    return next((g for g in state.get("groups", []) if any(i.get("id") == id_ for i in g.get("items", []))), None)


def notes_on(state, day):
    """The day notes showing on `day`: from a note's start day on, until the day it was cleared."""
    return [n for n in state.get("notes") or [] if n.get("start") and n["start"] <= day
            and (not n.get("cleared") or day < n["cleared"])]


def openish(i):
    return not i.get("d") and not is_lock(i) and not i.get("free") and not i.get("bed")


# ---------- schedule ----------
def effective_date(now_ms=None):
    """The planner's 'today': before 5 AM still counts as the day before (he goes to bed around 1)."""
    t = datetime.datetime.fromtimestamp((now_ms or time.time() * 1000) / 1000) - datetime.timedelta(hours=5)
    return t.date().isoformat()


def normalize(state):
    # two groups for the same day (e.g. the app made "Next day" and a nightly job added it too): merge them
    seen = {}
    for g in list(state.get("groups", [])):
        if not is_day(g):
            continue
        if g["day"] in seen:
            keep = seen[g["day"]]
            ids = {i.get("id") for i in keep["items"]}
            keep["items"] += [i for i in g.get("items", []) if i.get("id") not in ids and not i.get("free") and not i.get("bed")]
            state["groups"].remove(g)
        else:
            seen[g["day"]] = g
    # carry copies (pre-planned "if not finished today"): gone once the original is done or deleted; once the
    # original's day is over and it's still open, the original itself moves into the carry's spot
    today = effective_date()
    by_id = {i.get("id"): (g, i) for g in state.get("groups", []) for i in g.get("items", [])}
    for g in state.get("groups", []):
        for c in [i for i in g.get("items", []) if i.get("carry")]:
            og = by_id.get(c["carry"])
            if not og or og[1].get("d"):
                g["items"].remove(c)
            elif (og[0].get("day") or "9999") < today:
                og[0]["items"].remove(og[1])
                og[1].pop("p", None)
                g["items"][g["items"].index(c)] = og[1]
    # a finished past day (only Free time / Bed left) folds into "Done", so the planner opens on today
    done_g = next((g for g in state.get("groups", []) if g.get("g") == "Done" and not is_day(g)), None)
    for g in list(state.get("groups", [])):
        if is_day(g) and g["day"] < today and done_g is not None:
            real = [i for i in g.get("items", []) if not i.get("free") and not i.get("bed")]
            if all(i.get("d") for i in real):
                done_g.setdefault("items", []).extend(real)
                state["groups"].remove(g)
    # time moved past a class: steps he hasn't started that still sit above a class that already began can't
    # happen before it anymore, so they move to just below it (keeps the day a line instead of a web)
    now_ms = time.time() * 1000
    for g in state.get("groups", []):
        if not is_day(g) or g["day"] != today:
            continue
        its = g.get("items", [])
        began = [n for n, i in enumerate(its) if is_lock(i) and not i.get("note") and not i.get("free") and not i.get("bed")
                 and i.get("fa") and i["fa"] <= now_ms]
        if not began:
            continue
        cut = began[-1]
        live = {i.get("id") for i in its if not i.get("d")}       # a rider whose partner is done stands on its own
        heads = [i for i in its[:cut] if openish(i) and not i.get("s") and not i.get("note") and not (i.get("w") in live)]
        if heads:
            moving = []
            for h in heads:
                moving.append(h)
                moving += [x for x in its if x.get("w") == h["id"] and x not in moving]
            rest = [x for x in its if x not in moving]
            k = rest.index(its[cut]) + 1
            while k < len(rest) and rest[k].get("w") == its[cut].get("id"):
                k += 1
            g["items"] = rest[:k] + moving + rest[k:]
    for g in state.get("groups", []):
        if not is_day(g):
            continue
        its = g.setdefault("items", [])
        free = next((i for i in its if i.get("free")), None)
        bed = next((i for i in its if i.get("bed")), None)
        if not bed:
            fa = day_ms(g["day"], 1, 0)
            bed = {"id": "bed-" + g["day"], "t": "Bed", "h": "Lights out", "m": 0, "d": 0, "bed": 1, "fix": fmt(fa), "fa": fa}
        if not free:
            free = {"id": "free-" + g["day"], "t": "Free time", "h": "Whatever's left before bed", "m": 0, "d": 0, "free": 1}
        g["items"] = [i for i in its if i is not free and i is not bed] + [free, bed]


def schedule(state, now):
    times, ends, hits = {}, [], []
    t_floor = (now // MIN) * MIN
    today = effective_date(now)
    past = set()
    for g in state.get("groups", []):
        if is_day(g) and g["day"] < today:
            # a day that's over keeps its own times; leftovers there don't run on today's clock as a second chain
            past |= {i.get("id") for i in g.get("items", [])}
            cur = g.get("start") or 0
        else:
            cur = max(g.get("start") or 0, t_floor)
        last, hit = cur, None
        buf, pad = BUFFER_MIN * MIN, 0      # pad = the buffer currently sitting in front of `cur`
        for i in g.get("items", []):
            iid = i.get("id")
            if i.get("d"):
                times[iid] = {"a": i.get("at") or i.get("fa")}
                continue
            if i.get("free"):
                bed = next((x for x in g["items"] if x.get("bed")), None)
                room = max(0, bed["fa"] - cur) if bed and bed.get("fa") else 0
                times[iid] = {"a": cur, "b": cur + room, "free": 1}
                i["m"] = round(room / MIN)
                continue
            if i.get("bed"):
                a = max(i["fa"], cur, t_floor if now > i["fa"] and iid not in past else 0)
                times[iid] = {"a": a, "b": a, "lock": 1, "slid": a > i["fa"] + SLACK}
                last = max(last, a)
                continue
            if i.get("note") and i.get("fa"):
                # a marker ("submit by 11:30"): pinned to its time but takes no time and blocks nothing,
                # so open steps keep flowing past it
                times[iid] = {"a": i["fa"], "b": i["fa"], "lock": 1, "note": 1}
                continue
            if is_lock(i) and i.get("fa"):
                t = times[iid] = {"a": i["fa"], "b": i["fa"] + (i.get("m") or 0) * MIN, "lock": 1}
                # (a lock that starts before the day does, like an early gym, isn't something the day ran into)
                if cur - pad > t["a"] + SLACK and t["a"] > now and t["a"] >= (g.get("start") or 0) and not hit:
                    hit = i
                if t["b"] >= cur:
                    pad = 0
                cur = max(cur, t["b"])
                last = max(last, t["b"])
                continue
            p = find(state, i.get("w")) if i.get("w") else None
            if p and not p.get("d") and times.get(p["id"], {}).get("a") is not None:
                a = times[p["id"]]["a"]
                b = a + (i.get("m") or 0) * MIN
                times[iid] = {"a": a, "b": b}
                cur, last = max(cur, b + buf), max(last, b)
                pad = buf
                continue
            if i.get("s"):
                # started: it began when he tapped start; if he runs past the estimate the end creeps up with
                # the clock (never down), so everything after it slides later in real time
                a = i["s"]
                b = max(a + (i.get("m") or 0) * MIN, t_floor)
                times[iid] = {"a": a, "b": b, "started": 1, "over_by": max(0, (t_floor - (a + (i.get("m") or 0) * MIN)) // MIN)}
                last = max(last, cur, b)
                cur, pad = last + buf, buf
                continue
            times[iid] = {"a": cur, "b": cur + (i.get("m") or 0) * MIN}
            last = max(last, times[iid]["b"])
            pad = buf if i.get("m") else 0
            cur = last + pad
        ends.append({"chain": cur, "last": last})
        hits.append(hit)
    # an open step that runs into the next locked step below it counts as late
    for g in state.get("groups", []):
        its = g.get("items", [])
        for k, i in enumerate(its):
            if i.get("d") or is_lock(i) or i.get("free") or i.get("id") not in times:
                continue
            nxt = next((x for x in its[k + 1:] if not x.get("d") and is_lock(x) and x.get("fa") and x.get("m")), None)
            if nxt and times[i["id"]].get("b", 0) > nxt["fa"] + SLACK and i.get("w") != nxt["id"]:
                times[i["id"]]["over"] = 1
    opens = [i for i in items(state) if not i.get("d") and not i.get("free") and not i.get("bed")
             and times.get(i["id"], {}).get("b") is not None and i["id"] not in past]
    # a step he started stays "now" until he finishes it, even when it runs over
    now_ids = [i["id"] for i in opens if (times[i["id"]]["a"] <= now < times[i["id"]]["b"] or times[i["id"]].get("started"))
               and i.get("m")]
    if not now_ids:
        cands = sorted([i for i in opens if not i.get("note") and (not is_lock(i) or times[i["id"]]["a"] >= now)],
                       key=lambda i: times[i["id"]]["a"])
        if cands:
            now_ids = [cands[0]["id"]]
    return times, ends, hits, now_ids


def rebase(state, now):
    """Reset the plan he's measured against to the current schedule (after re-planning moves)."""
    times = schedule(state, now)[0]
    for i in items(state):
        if openish(i) and i["id"] in times:
            i["p"] = times[i["id"]]["a"]


def plan_missing(state, now):
    times = schedule(state, now)[0]
    for i in items(state):
        if openish(i) and i.get("p") is None and i["id"] in times:
            i["p"] = times[i["id"]]["a"]


DEFAULT_GOAL = 60   # minutes of free time he aims for each day (change per day from the Free time row)


def day_alert(g, times):
    """How worried to be about a day, from its free time versus his goal. Free time is the buffer: below the
    goal it warns (yellow to orange), at zero (eating into sleep) it's urgent red."""
    free = next((i for i in g.get("items", []) if i.get("free")), None)
    bed = next((i for i in g.get("items", []) if i.get("bed")), None)
    goal = g.get("goalFree", DEFAULT_GOAL)
    fm = free.get("m", 0) if free else 0
    slid = bool(bed and times.get(bed["id"], {}).get("slid"))
    if slid or fm <= 0:
        return {"level": "urgent", "free": fm, "goal": goal}
    if fm < goal:
        return {"level": "warn", "free": fm, "goal": goal, "frac": fm / goal}
    return {"level": "ok", "free": fm, "goal": goal}


def pace_color(i, t, alert=None):
    """Hex colours (light, dark) for an open step's time, or None for plain. Based on the day's free time
    versus his goal; a step that runs into a locked one is always red."""
    if not t or t.get("a") is None or not openish(i):
        return None
    red = {"light": "#b3120f", "dark": "#f54b47"}
    if t.get("over") or (alert and alert["level"] == "urgent"):
        return red
    if alert and alert["level"] == "warn":
        h = (50 * alert["frac"]) / 360        # yellow when just under the goal, orange-red near zero

        def hx(l, s):
            r, g, b = colorsys.hls_to_rgb(h, l, s)
            return "#%02x%02x%02x" % (round(r * 255), round(g * 255), round(b * 255))
        return {"light": hx(0.38, 0.85), "dark": hx(0.62, 0.90)}
    return None


# ---------- view for the app ----------
def build_view(state, version, now):
    normalize(state)
    plan_missing(state, now)
    times, ends, hits, now_ids = schedule(state, now)
    days = [g for g in state.get("groups", []) if is_day(g)]
    real = [i for g in days for i in g["items"] if not i.get("free") and not i.get("bed")]
    view = {"version": version, "now": now, "title": days[0]["g"] if days else "Planner",
            "progress": (sum(1 for i in real if i.get("d")) / len(real)) if real else 0}
    # banner: the first day that still has open steps
    # (days that are already over don't count: their leftovers are shown on that day, not in today's banner)
    gi = next((k for k, g in enumerate(state["groups"]) if is_day(g) and g["day"] >= effective_date(now)
               and any(openish(i) for i in g["items"])), None)
    if gi is None:
        view["banner"] = {"text": "All done.", "sub": "Enjoy it.", "tone": "early"}
    else:
        g = state["groups"][gi]
        op = [i for i in g["items"] if openish(i)]
        last_open = max((times[i["id"]]["b"] for i in op), default=now)
        planned = max((i["p"] + (i.get("m") or 0) * MIN for i in op if i.get("p") is not None), default=0)
        bed = next((i for i in g["items"] if i.get("bed")), None)
        free = next((i for i in g["items"] if i.get("free")), None)
        bt = times.get(bed["id"]) if bed else None
        al = day_alert(g, times)
        tone = {"urgent": "late", "warn": "", "ok": "early"}[al["level"]]
        vs = {"urgent": " · into sleep", "warn": " · under your free-time goal", "ok": " · on track"}[al["level"]]
        if hits[gi]:
            tone = "late"
        sub = ("bed slides to " + fmt(bt["a"])) if bt and bt.get("slid") else "%d min free (goal %d)" % (al["free"], al["goal"])
        if hits[gi]:
            sub += " · won't fit before " + hits[gi].get("t", "")
        view["banner"] = {"text": "Done ~%s · %d left%s" % (fmt(last_open), len(op), vs), "sub": sub, "tone": tone,
                          "short": ("Into sleep · done by %s" % fmt(last_open)) if al["level"] == "urgent" else "Done by %s" % fmt(last_open),
                          "short_sub": "%d min free · goal %d · %d left" % (al["free"], al["goal"], len(op)) +
                                       ((" · won't fit before " + hits[gi].get("t", "")) if hits[gi] else "")}
    # now card
    nw = [find(state, x) for x in now_ids]
    nw = [x for x in nw if x]
    if nw:
        i = nw[0]
        t = times[i["id"]]
        running = t["a"] <= now
        left = max(0, round((t["b"] - now) / MIN))
        nxt = sorted([x for x in items(state) if not x.get("d") and not x.get("free") and not x.get("bed")
                      and x["id"] in times and times[x["id"]].get("a") is not None and times[x["id"]]["a"] >= t["b"]
                      and x["id"] != i["id"]], key=lambda x: times[x["id"]]["a"])
        if t.get("started"):
            meta = ("started %s · over by %d min" % (fmt(t["a"]), t["over_by"])) if t.get("over_by") else \
                   "started %s · %d min left · ends %s" % (fmt(t["a"]), left, fmt(t["b"]))
        else:
            meta = ("%d min · ends %s if you start now" % (i.get("m") or 0, fmt(t["b"]))) if running else "%d min" % (i.get("m") or 0)
        if i.get("h"):
            meta += " · " + i["h"]
        gday = (group_of(state, i["id"]) or {}).get("day")
        when = fmt(t["a"]) if not gday or gday == effective_date(now) else \
            datetime.datetime.strptime(gday, "%Y-%m-%d").strftime("%a ") + fmt(t["a"])
        view["now_card"] = {"id": i["id"], "label": "Now" if running else "Next at " + when, "title": i.get("t", ""),
                            "meta": meta, "progress": (min(1, (now - t["a"]) / (t["b"] - t["a"])) if running and t["b"] > t["a"] else 0),
                            "can_more": not is_lock(i),
                            "startable": not is_lock(i) and not t.get("started") and (not gday or gday <= effective_date(now)),
                            "next": ("Then %s · %s" % (fmt(times[nxt[0]["id"]]["a"]), nxt[0].get("t", ""))) if nxt else ""}
    else:
        view["now_card"] = None
    # days
    out = []
    for g in days:
        its = g["items"]
        alert = day_alert(g, times)
        op = [times[i["id"]] for i in its if openish(i) and i["id"] in times]
        rng = ("%s to %s" % (fmt(min(t["a"] for t in op)), fmt(max(t["b"] for t in op)))) if op else ""
        # markers show where their time falls in the day, wherever they sit in the list
        marks = sorted([i for i in its if i.get("note") and not i.get("d") and i.get("fa")], key=lambda i: i["fa"])
        its = [i for i in its if i not in marks]
        for n in marks:
            pos = next((k for k, x in enumerate(its) if not x.get("d") and not x.get("w")
                        and times.get(x["id"], {}).get("a") is not None and times[x["id"]]["a"] >= n["fa"]), len(its))
            its.insert(pos, n)
        rows = []
        for k, i in enumerate(its):
            t = times.get(i["id"], {})
            lock = is_lock(i)
            partner = find(state, i.get("w")) if i.get("w") else None
            merged = bool(partner and not partner.get("d"))
            if i.get("d"):
                tm = fmt(i["at"]) if i.get("at") else (fmt(i["fa"]) if i.get("fa") else (i.get("fix") or ""))
            else:
                tm = fmt(t["a"]) if t.get("a") is not None else (i.get("fix") or "")
            bits = []
            if i.get("free"):
                bits.append(("%d min, shrinks first when you run late" % i["m"]) if i.get("m") else "none left")
            elif i.get("bed"):
                bits.append(("slid %d min" % round((t["a"] - i["fa"]) / MIN)) if t.get("slid") else "set time")
            elif not i.get("d") and t.get("started"):
                left = round((t["b"] - now) / MIN)
                bits.append(("started %s · over by %d min" % (fmt(t["a"]), t["over_by"])) if t.get("over_by") else
                            "started %s · %d min left" % (fmt(t["a"]), max(0, left)))
            elif not i.get("d"):
                if i.get("note"):
                    bits.append("marker, doesn't block")
                else:
                    bits.append(("until " + fmt(t["b"])) if lock and i.get("m") and t.get("b") else ("" if lock else "%d min" % (i.get("m") or 0)))
                if merged:
                    bits.append("alongside " + partner.get("t", ""))
            if not i.get("d") and t.get("over"):
                bits.append("runs into a locked step")
            if lock and not i.get("d") and not i.get("note") and not i.get("bed") and i.get("m") and t.get("a") is not None:
                # two calendar events at the same time (lab and office hours): say so on the later one
                clash = next((x for x in its[:k] if x is not i and is_lock(x) and not x.get("d") and not x.get("note")
                              and x.get("m") and times.get(x["id"], {}).get("a") is not None
                              and times[x["id"]]["a"] <= t["a"] < times[x["id"]]["b"]), None)
                if clash:
                    bits.append("overlaps " + clash.get("t", "")[:30])
            if i.get("h") and not i.get("free") and not i.get("bed"):
                bits.append(i["h"])
            root = lambda x: x and (x.get("w") if x.get("w") and find(state, x["w"]) and not find(state, x["w"]).get("d") else x.get("id"))
            above = [x for x in its[:k] if not x.get("d") and not x.get("free") and not x.get("bed") and x.get("w") != i.get("id")]
            below = [x for x in its[k + 1:] if not x.get("d") and not x.get("free") and not x.get("bed") and x.get("w") != i.get("id")]
            rows.append({
                "id": i["id"], "title": i.get("t", ""), "time": tm, "sub": " · ".join(b for b in bits if b), "hint": i.get("h", ""),
                "color": pace_color(i, t, alert), "started": bool(t.get("started")) and not i.get("d"), "done": bool(i.get("d")), "locked": lock, "merged": merged, "due": bool(i.get("u")),
                "now": i["id"] in now_ids, "ended": bool(lock and not i.get("d") and t.get("b") and t["b"] < now), "kind": "free" if i.get("free") else ("bed" if i.get("bed") else "task"),
                "minutes": i.get("m") or 0, "m0": i.get("m0"), "gone": bool(i.get("gone")), "note": bool(i.get("note")), "lock_time": hhmm(i["fa"]) if (lock and i.get("fa")) else None,
                "leave_alarm": bool(i.get("leave_alarm")) and not i.get("d"), "can_drag": openish(i), "can_merge_up": bool(above) and openish(i) and not merged,
                "can_merge_down": bool(below) and openish(i) and not merged,
                "start": fmt(t["a"]) if t.get("a") else "", "end": fmt(t["b"]) if t.get("b") else "",
                "a_ms": t.get("a"), "b_ms": t.get("b")})
        out.append({"key": g["day"], "title": g.get("g", g["day"]), "range": rng, "goal_free": alert["goal"], "alert": alert["level"],
                    "done_count": sum(1 for i in its if i.get("d") and not i.get("free") and not i.get("bed")), "items": rows})
    view["days"] = out
    view["trash"] = [{"index": n, "title": x["it"].get("t", ""), "from": x.get("g", ""), "when": fmt(x["at"]) if x.get("at") else ""}
                     for n, x in enumerate(state.get("trash", []))]
    return view


# ---------- actions ----------
def _next_day(state, g, make=True):
    days = [x for x in state["groups"] if is_day(x)]
    k = days.index(g)
    if k + 1 < len(days):
        return days[k + 1]
    if not make:
        return None
    d = datetime.datetime.strptime(g["day"], "%Y-%m-%d") + datetime.timedelta(days=1)
    iso = d.strftime("%Y-%m-%d")
    ng = {"g": d.strftime("%A"), "day": iso, "start": day_ms(iso, 9, 30), "items": []}
    state["groups"].append(ng)
    normalize(state)
    return ng


def _day(state, key, ref_group=None):
    days = [x for x in state["groups"] if is_day(x)]
    if key == "next":
        return _next_day(state, ref_group or days[-1])
    return next((x for x in days if x["day"] == key), None)


def _insert_tail(g, it):
    tail = next((k for k, y in enumerate(g["items"]) if y.get("free") or y.get("bed")), len(g["items"]))
    g["items"].insert(tail, it)


def _seat_lock(g, it, now=0):
    """Put a step with a set time where that time falls in the day, so the list reads as one line in time order.
    It goes in front of the first later lock, or in front of the first open step that would otherwise run into it
    (that step then follows it). Merged riders stay with their head; finished steps are skipped."""
    g["items"].remove(it)
    its = g["items"]
    ids = {x.get("id") for x in its}
    cur = max(g.get("start") or 0, (now // MIN) * MIN)
    k = None
    for n, x in enumerate(its):
        if x.get("d") or x.get("note") or (x.get("w") in ids):
            continue
        if x.get("free") or x.get("bed"):
            k = n
            break
        if is_lock(x) and x.get("fa"):
            if x["fa"] > it["fa"]:
                k = n
                break
            cur = max(cur, x["fa"] + (x.get("m") or 0) * MIN)
            continue
        m = (x.get("m") or 0) * MIN
        end = max(x["s"] + m, now) if x.get("s") else cur + m
        if end > it["fa"] + SLACK:
            k = n
            break
        cur = end + (BUFFER_MIN * MIN if m else 0)
    if k is None:
        k = next((n for n, x in enumerate(its) if x.get("free")), len(its))
    its.insert(k, it)


def _to_front(g, it, now):
    """He started this step, so it's what he's doing now: put it (and anything riding with it) right after the
    finished steps and the classes already under way, so the list stays a line in time."""
    moving = [it] + [x for x in g["items"] if x.get("w") == it["id"]]
    rest = [x for x in g["items"] if x not in moving]
    k = next((n for n, x in enumerate(rest) if not x.get("d") and not x.get("s") and not x.get("note")
              and not (is_lock(x) and x.get("fa", 0) <= now)), len(rest))
    g["items"] = rest[:k] + moving + rest[k:]


def arrange_day(g, now=0):
    """Put locked steps (classes, meetings) where their time falls among the open steps, so the day reads in time
    order and a step that fits before a lock isn't flagged as running into it. A step that wouldn't finish before
    the next lock goes after that lock. Finished steps stay in front; only the open ones are arranged."""
    its = g.get("items", [])
    tail = [i for i in its if i.get("free") or i.get("bed")]
    # finished steps stay where they are, in front; only the open ones get arranged
    past = [i for i in its if i.get("d") and not (i.get("free") or i.get("bed"))]
    body = [i for i in its if not (i.get("free") or i.get("bed")) and not i.get("d")]
    ids = {i["id"] for i in body}
    notes = [i for i in body if i.get("note")]
    locks = sorted([i for i in body if is_lock(i) and i.get("fa") and not i.get("note")], key=lambda i: i["fa"])
    riders = {}
    for i in body:
        if i.get("w") in ids:
            riders.setdefault(i["w"], []).append(i)
    heads = [i for i in body if i not in locks and i not in notes and not (i.get("w") in ids)]
    out, cur, k = [], max(g.get("start") or 0, now), 0

    def put(x):
        out.append(x)
        out.extend(riders.pop(x["id"], []))
    for h in heads:
        m = (h.get("m") or 0) * MIN
        while k < len(locks) and (locks[k]["fa"] <= cur or cur + m > locks[k]["fa"]):
            put(locks[k])
            cur = max(cur, locks[k]["fa"] + (locks[k].get("m") or 0) * MIN)
            k += 1
        put(h)
        cur += m + (BUFFER_MIN * MIN if m else 0)
    for lk in locks[k:]:
        put(lk)
    for n in notes:
        put(n)
    for rest in list(riders.values()):      # a rider whose head went missing
        out.extend(rest)
    g["items"] = past + out + tail


def apply(state, a, now):
    """Change the state for one app action. Returns a short note for the change log."""
    op = a.get("op")
    normalize(state)
    it = find(state, a.get("id")) if a.get("id") else None
    g = group_of(state, a.get("id")) if a.get("id") else None
    if op in ("tick", "untick"):
        it["d"] = 1 if op == "tick" else 0
        if it["d"]:
            it["at"] = now
        else:
            it.pop("at", None)
            if is_lock(it) and it.get("fa") and g.get("day") and not it.get("bed"):
                _seat_lock(g, it, now)      # back where its time falls, not wherever it sat while done
    elif op == "start":
        it["s"] = now
        if g and not it.get("w"):
            _to_front(g, it, now)
    elif op == "unstart":
        it.pop("s", None)
    elif op == "tap_check":
        # first tap starts the step, second tap finishes it; a done step goes back to not done
        if it.get("d"):
            it["d"] = 0
            it.pop("at", None)
            if is_lock(it) and it.get("fa") and g.get("day"):
                _seat_lock(g, it, now)
        elif it.get("s") or is_lock(it) or (g and g.get("day") and g["day"] > effective_date(now)):
            # (a step on a later day can't be "started" now: one tap just checks it off)
            it["d"], it["at"] = 1, now
        else:
            it["s"] = now
            if g and not it.get("w"):
                _to_front(g, it, now)
    elif op == "set_goal":
        g2 = group_of(state, a.get("id")) or _day(state, a.get("day"))
        g2["goalFree"] = max(0, min(600, int(round(float(a.get("value", a.get("m", DEFAULT_GOAL)))))))
    elif op == "delete":
        if it.get("free") or it.get("bed"):
            return "ignored"
        k = g["items"].index(it)
        g["items"].remove(it)
        for x in items(state):
            if x.get("w") == it["id"]:
                x.pop("w", None)
        state["trash"] = ([{"it": it, "g": g.get("g"), "k": k, "at": now}] + state.get("trash", []))[:40]
        rebase(state, now)
    elif op == "restore":
        tr = state.get("trash", [])
        n = int(a.get("index", 0))
        if n >= len(tr):
            return "ignored"
        x = tr.pop(n)
        if find(state, x["it"].get("id")):
            return "ignored"        # it's already back (the same thing was in the trash twice)
        days = [y for y in state["groups"] if is_day(y)]
        today = effective_date(now)
        g2 = next((y for y in days if y.get("g") == x.get("g") and y["day"] >= today), None) or \
            next((y for y in days if y["day"] == today), days[0] if days else None)   # a day that's over: back to today
        if any(openish(y) and y.get("t") == x["it"].get("t") for y in g2["items"]):
            return "ignored"        # the same step is already open on that day (a daily one, say)
        if x["it"].get("fa") and g2.get("day"):
            g2["items"].append(x["it"])
            _seat_lock(g2, x["it"], now)
        else:
            tail = next((k for k, y in enumerate(g2["items"]) if y.get("free") or y.get("bed")), len(g2["items"]))
            g2["items"].insert(min(x.get("k", tail), tail), x["it"])
        rebase(state, now)
    elif op == "keep":
        # a calendar event that vanished from the calendar: he wants it anyway, stop asking
        it.pop("gone", None)
        it["kept"] = 1
        it["h"] = "Kept (not on your calendar)"
    elif op == "empty_trash":
        state["trash"] = []
    elif op == "minutes":
        v = max(1, min(600, int(round(float(a.get("m", it.get("m", 1)))))))
        if v != it.get("m"):
            if it.get("m0") is None:
                it["m0"] = it.get("m")
            it["m"] = v
            if it.get("m0") == v:
                it.pop("m0", None)
    elif op == "reset_minutes":
        if it.get("m0") is not None:
            it["m"] = it.pop("m0")
    elif op == "rename":
        t = (a.get("title") or "").strip()
        if t:
            it["t"] = t
    elif op == "lock":
        a_ = schedule(state, now)[0][it["id"]]["a"] or now
        it["fa"], it["fix"] = a_, fmt(a_)
        it.pop("w", None)
    elif op == "set_due":
        # mark a step as due today (shows in the Time-sensitive card) or clear it
        if a.get("value", True) in (False, 0, "0", "false"):
            it.pop("u", None)
        else:
            it["u"] = 1
    elif op == "set_note":
        # turn a step into a marker (pinned time, no length, blocks nothing) or back into a normal locked step
        if a.get("value", True) in (False, 0, "0", "false"):
            it.pop("note", None)
        else:
            if not it.get("fa"):
                a_ = schedule(state, now)[0].get(it["id"], {}).get("a") or now
                it["fa"], it["fix"] = a_, fmt(a_)
            it.pop("w", None)
            it["note"], it["m"] = 1, 0
            _seat_lock(g, it, now)
        rebase(state, now)
    elif op == "unlock":
        it.pop("note", None)
        it.pop("fix", None)
        it.pop("fa", None)
        it.pop("p", None)
        if not it.get("m"):
            it["m"] = 15
        plan_missing(state, now)
    elif op == "set_time":
        hh, mm = [int(x) for x in a["hhmm"].split(":")]
        it["fa"] = day_ms(g["day"], hh, mm)
        it["fix"] = fmt(it["fa"])
        if not it.get("bed"):
            _seat_lock(g, it, now)
    elif op == "merge":
        its = g["items"]
        k = its.index(it)
        pool = its[:k][::-1] if a.get("dir") == "up" else its[k + 1:]
        cand = next((x for x in pool if not x.get("d") and not x.get("free") and not x.get("bed") and x.get("w") != it["id"]), None)
        if not cand:
            return "ignored"
        head = cand if not (cand.get("w") and find(state, cand["w"]) and not find(state, cand["w"]).get("d")) else find(state, cand["w"])
        moving = [it] + [x for x in its if x.get("w") == it["id"]]
        for x in moving:
            x["w"] = head["id"]
        g["items"] = [x for x in its if x not in moving]
        at = g["items"].index(head)
        end = at + 1
        while end < len(g["items"]) and g["items"][end].get("w") == head["id"]:
            end += 1
        g["items"][end:end] = moving
        rebase(state, now)
    elif op == "split":
        it.pop("w", None)
        rebase(state, now)
    elif op == "move":
        g2 = _day(state, a.get("day"), g)
        if not g2 or g2 is g:
            return "ignored"
        g["items"].remove(it)
        it.pop("w", None)
        it.pop("p", None)
        it.pop("s", None)       # it isn't running on the day it moves to
        for x in items(state):
            if x.get("w") == it["id"]:
                x.pop("w", None)
        if it.get("fa") and g.get("day") and g2.get("day"):
            # a locked step keeps its clock time on the new day (it used to keep the old date and show up in the past)
            shift = (datetime.date.fromisoformat(g2["day"]) - datetime.date.fromisoformat(g["day"])).days
            it["fa"] = int((datetime.datetime.fromtimestamp(it["fa"] / 1000) + datetime.timedelta(days=shift)).timestamp() * 1000)
            it["fix"] = fmt(it["fa"])
            g2["items"].append(it)
            _seat_lock(g2, it, now)
        else:
            _insert_tail(g2, it)
        plan_missing(state, now)
    elif op == "add":
        # no day given (Siri, Shortcuts): today, or the first day in the list
        if a.get("day"):
            g2 = _day(state, a["day"])
        else:
            today = effective_date(now)
            days = [x for x in state["groups"] if is_day(x)]
            g2 = next((x for x in days if x["day"] == today), days[0] if days else _day(state, "next"))
        new = {"id": "t" + uuid.uuid4().hex[:8], "t": (a.get("title") or "New task").strip(), "h": "",
               "m": max(1, int(a.get("m") or 30)), "d": 0}
        if a.get("hhmm"):
            hh, mm = [int(x) for x in a["hhmm"].split(":")]
            new["fa"] = day_ms(g2["day"], hh, mm)
            new["fix"] = fmt(new["fa"])
            g2["items"].append(new)
            _seat_lock(g2, new, now)
        else:
            _insert_tail(g2, new)
        plan_missing(state, now)
    elif op == "reorder":
        g2 = _day(state, a.get("day") or a.get("group"))
        if not g2:
            return "ignored"
        by = {x["id"]: x for x in g2["items"]}
        ids = [x for x in (a.get("ids") or []) if x in by]
        # the app may send only some of the day's rows (say, just the open ones): put them in its new order into
        # the slots those rows held, and leave every other row exactly where it was
        slots = [n for n, x in enumerate(g2["items"]) if x["id"] in ids]
        for n, x in zip(slots, ids):
            g2["items"][n] = by[x]
        # a stack stays under its head
        kids = [x for x in g2["items"] if x.get("w") and x["w"] in by]
        g2["items"] = [x for x in g2["items"] if x not in kids]
        for head in dict.fromkeys(k["w"] for k in kids):
            pos = next(n for n, x in enumerate(g2["items"]) if x["id"] == head) + 1
            g2["items"][pos:pos] = [k for k in kids if k["w"] == head]
        normalize(state)
        rebase(state, now)
    elif op == "to_end":
        # "Later today": send a step to the end of its day, just before free time
        g["items"].remove(it)
        it.pop("w", None)
        for x in items(state):
            if x.get("w") == it["id"]:
                x.pop("w", None)
        _insert_tail(g, it)
        rebase(state, now)
    elif op == "sort_day":
        # "Put this day in time order": classes and meetings go where their time falls, open steps keep his
        # order around them (a step that won't finish before a class goes after it)
        g2 = _day(state, a.get("day")) if a.get("day") else g
        if not g2:
            return "ignored"
        arrange_day(g2, now)
        rebase(state, now)
    elif op == "replan":
        rebase(state, now)
    elif op == "leave_alarm":
        # the "Leave alarm" switch in the item sheet (real server: his choice sticks over the auto rule)
        it["leave_alarm"] = a.get("value", True) not in (False, 0, "0", "false", "off")
    elif op == "note_add":
        # a day note: plain text under the plan, carried forward to later days until deleted (same as the real server)
        g2 = _day(state, a.get("day")) if a.get("day") else None
        text = (a.get("text") or a.get("value") or "").strip()
        if not g2 or not text:
            return "ignored"
        state.setdefault("notes", []).append({"id": "n" + uuid.uuid4().hex[:8], "text": text[:2000], "at": now, "start": g2["day"]})
    elif op == "note_delete":
        n = next((x for x in state.get("notes") or [] if x.get("id") == a.get("nid")), None)
        if n is None:
            return "ignored"
        day = a.get("day") or max(effective_date(now), n["start"])
        if n not in notes_on(state, day):
            return "ignored"
        if day <= n["start"]:
            state["notes"] = [x for x in state["notes"] if x is not n]
            if not state["notes"]:
                state.pop("notes")
        else:
            state["notes"] = [dict(x, cleared=day) if x is n else x for x in state["notes"]]
    else:
        return "unknown op"
    normalize(state)
    plan_missing(state, now)
    return op
