"""Writes planner/state.json (and a copy for the UI tests to reset with) with a made-up student's day,
built around the current time so "today" and "tomorrow" are always real days.

    python3 make_seed.py <server folder> [<copy path>]

Every id is fixed, so scenarios can name tasks by id (t_reading, t_pset ...) or by title.
"""
import json, os, sys, time, datetime
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import planner_logic as L

now = int(time.time() * 1000)
today = L.effective_date(now)
tomorrow = (datetime.date.fromisoformat(today) + datetime.timedelta(days=1)).isoformat()
MIN = 60000


def lock_at(day, hh, mm):
    fa = L.day_ms(day, hh, mm)
    return {"fix": L.fmt(fa), "fa": fa}


def task(id_, title, hint, m, done=False, **extra):
    it = {"id": id_, "t": title, "h": hint, "m": m, "d": 1 if done else 0}
    if done:
        it["at"] = now - 60 * MIN
    it.update(extra)
    return it


today_items = [
    task("t_wake", "Breakfast + coffee", "", 15, done=True),
    task("t_email", "Reply to lab partner about Thursday", "Two lines is enough", 10, done=True),
    task("t_reading", "Read chapter 7: heat exchangers", "Skim the worked examples first", 45),
    task("t_pset", "Problem set 4: questions 1 to 3", "Due Friday 11:59 PM", 60, u=1),
    task("t_lunch", "Lunch", "", 30),
    task("t_lab", "Lab report: methods section", "Use the template from the course page", 50),
    task("t_flash", "Biology flash cards", "20 cards, then stop", 20),
]
# a locked class a couple of hours from now, if that still lands before midnight
lt = datetime.datetime.fromtimestamp(now / 1000) + datetime.timedelta(hours=2)
lt = lt.replace(minute=0 if lt.minute < 30 else 30, second=0, microsecond=0)
if lt.date().isoformat() == today and 7 <= lt.hour <= 22:
    today_items.insert(5, dict(task("t_class", "Statics lecture", "Room 210, bring the calculator", 65), **lock_at(today, lt.hour, lt.minute)))

state = {
    "start": datetime.datetime.fromtimestamp(now / 1000).astimezone().isoformat(timespec="seconds"),
    "trash": [{"it": task("t_old", "Return library book", "Front desk", 10), "g": "Today", "k": 0, "at": now - 3 * 3600 * 1000}],
    "groups": [
        {"g": "Done", "items": [task("t_d1", "Submit quiz 6", "", 15, done=True),
                                task("t_d2", "Laundry", "", 40, done=True)]},
        {"g": datetime.date.fromisoformat(today).strftime("%A"), "day": today,
         "start": L.day_ms(today, 8, 30), "items": today_items},
        {"g": datetime.date.fromisoformat(tomorrow).strftime("%A"), "day": tomorrow,
         "start": L.day_ms(tomorrow, 8, 30), "items": [
             dict(task("t_calc", "Calculus II class", "", 75), **lock_at(tomorrow, 10, 0)),
             task("t_gym", "Gym", "Legs day", 60),
             task("t_group", "Group project: draft the timeline", "Share it in the group chat after", 40),
             dict(task("t_club", "Robotics club meeting", "", 60), **lock_at(tomorrow, 18, 0)),
         ]},
    ],
}
for g in state["groups"]:
    if L.is_day(g):
        L.arrange_day(g, now)
doc = {"version": 1, "state": state}
out = sys.argv[1] if len(sys.argv) > 1 else "."
os.makedirs(os.path.join(out, "planner"), exist_ok=True)
json.dump(doc, open(os.path.join(out, "planner", "state.json"), "w"), indent=1)
if len(sys.argv) > 2:
    json.dump(state, open(sys.argv[2], "w"), indent=1)
print("seed written for %s (today) and %s; %d tasks today" % (today, tomorrow, len(today_items)))
