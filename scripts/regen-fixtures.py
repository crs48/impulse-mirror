"""Regenerate all 18 fixtures as recordings of a real digest (0055).

Each fixture keeps its identity: the same week-ending, the same apps and totals,
the same authored reflections, the same firstWeek/lastHeadline framing. What
changes is that every derived field is now DERIVED -- the histogram, the app
counts, the comparisons, the peak hours, the reflection blocks -- so a fixture
can no longer contradict itself.

Two deliberate changes of substance, both from the audit:
  * The log is COMPLETE, one row per reach and the words in full, because
    that is what the app writes.
    Fixtures that carried a 10-row sample of a 119-reach week now carry 119 rows.
  * Most reaches have NO reflection. Across the old 398 rows not one showed a
    skipped answer, yet a real week is mostly skips. Authored answers are kept
    verbatim and land on their original rows; the filler is honest silence.
"""
import json, re, os
from collections import Counter

D = "AttentionMirror/Review/Fixtures/"
DAYS = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]

# A tiny deterministic PRNG so reruns are byte-identical.
class Rng:
    def __init__(self, seed): self.s = seed & 0xFFFFFFFF
    def next(self):
        self.s = (1103515245 * self.s + 12345) & 0x7FFFFFFF
        return self.s
    def pick(self, seq): return seq[self.next() % len(seq)]
    def below(self, n): return self.next() % n


def clock(h, m):
    return f"{h % 12 or 12}:{m:02d}{'pm' if h >= 12 else 'am'}"


# ---------- the app's own rendering, mirrored exactly ----------

def log_row(day, h, m, app, words):
    """The user's words WHOLE (0055): only the column separator and any
    newlines are edited, because those would break the row."""
    w = (words or "no reason given").lower().replace(" | ", " / ")
    w = " ".join(line.strip() for line in w.splitlines() if line.strip())
    return f"{day} | {clock(h, m)} | {app} | {w}"


def render_block(app, day, h, m, words):
    return f"### {app}, {day.lower()} {clock(h, m)}\nA: {words}"


def select(rows):
    """ReflectionSelector.select: >12 chars, <=8 total, <=3 per app,
    ranked by answer length, then chronological."""
    cands = [r for r in rows if r["words"] and len(r["words"].strip()) > 12]
    cands.sort(key=lambda r: -len(r["words"]))
    kept, per_app = [], Counter()
    for r in cands:
        if len(kept) >= 8 or per_app[r["app"]] >= 3:
            continue
        kept.append(r)
        per_app[r["app"]] += 1
    kept.sort(key=lambda r: (DAYS.index(r["day"]), r["hour"], r["minute"]))
    return kept


def build(week_ending, rows, priors, first_week, last_headline):
    rows = sorted(rows, key=lambda r: (DAYS.index(r["day"]), r["hour"], r["minute"]))

    counts = Counter(r["app"] for r in rows)
    apps = []
    for app, n in counts.items():
        comparison = None
        if not first_week:
            before = priors.get(app, 0)
            comparison = (f"{n} reaches, up from {before} last week" if n > before
                          else f"{n} reaches, down from {before} last week" if n < before
                          else f"{n} reaches, same as last week")
        hours = [r["hour"] for r in rows if r["app"] == app]
        apps.append({"app": app, "reaches": n, "comparison": comparison,
                     "peakHour": Counter(hours).most_common(1)[0][0]})
    apps.sort(key=lambda a: (-a["reaches"], a["app"]))

    hist = [0] * 24
    for r in rows:
        hist[r["hour"]] += 1

    digest = {
        "weekEnding": week_ending,
        "firstWeek": first_week,
        "lastHeadline": last_headline,
        "apps": apps,
        "hourHistogram": hist,
        "reachLog": [log_row(r["day"], r["hour"], r["minute"], r["app"], r["words"]) for r in rows],
    }
    blocks = [render_block(r["app"], r["day"], r["hour"], r["minute"], r["words"])
              for r in select(rows)]
    if blocks:
        digest["reflections"] = blocks
    return digest


# ---------- harvesting what each fixture already says ----------

def parse_existing(path):
    d = json.load(open(path))
    rows = []
    for raw in d.get("reachLog", []):
        p = [x.strip() for x in raw.split(" | ")]
        m = re.match(r"(\d+):(\d+)(am|pm)", p[1])
        h = int(m.group(1)) % 12 + (12 if m.group(3) == "pm" else 0)
        rows.append(dict(day=p[0], hour=h, minute=int(m.group(2)), app=p[2],
                         words=None if p[3] == "no reason given" else p[3]))

    # Authored answers, keyed by (app, day, hour) so they can be re-attached.
    answers = {}
    for b in d.get("reflections", []) or []:
        m = re.match(r"### ([^,]+), (\w+) (\d+):(\d+)(am|pm)", b)
        if not m:
            continue
        text = " ".join(l[3:] for l in b.split("\n") if l.startswith("A: "))
        h = int(m.group(3)) % 12 + (12 if m.group(5) == "pm" else 0)
        answers[(m.group(1), m.group(2).capitalize(), h)] = text

    priors = {}
    for a in d["apps"]:
        c = a.get("comparison") or ""
        m = re.search(r"from (\d+) last week", c)
        if m:
            priors[a["app"]] = int(m.group(1))
        elif "same as last week" in c:
            priors[a["app"]] = a["reaches"]
    return d, rows, answers, priors
