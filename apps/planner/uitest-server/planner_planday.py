"""UI test stand-in for planner_planday.py. The real one reads calendars and school feeds;
the test server has no outside sources, so planning a day adds nothing."""
import datetime


def plan_day(state, day, now):
    return []


def leave_by(state, now):
    return None


def wake_time(day, state):
    hh, mm = (state.get("wake", {}).get(day) or "08:00").split(":")
    return int(hh), int(mm)
