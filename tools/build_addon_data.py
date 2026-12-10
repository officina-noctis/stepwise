#!/usr/bin/env python3
"""Convert the leveling-guide chapters (zones/en/*.md + data/route.json)
into Stepwise/Data.lua for the in-game addon.

Usage: build_addon_data.py <site_dir> <out_lua> [--ids quest_ids.json] [--questie questie.json]
                             [--zones areaIdToUiMapId.lua] [--report report.txt]

--questie: JSON made by questie_export.lua from QuestieDB (Forever). Gives quest IDs, quest
givers, turn-in NPCs and objective spawns, baked into Data.lua.

quest_ids.json (optional) maps quest keys to quest IDs:
  {"dm004:coldridge-valley-mail-delivery": 12345, ...}
A quest key is "<step id of the first step naming the quest instance>:<slug of the English title>".

Step location (dungeon prep guides): a step carries [[loc:in]] (inside the instance),
[[loc:out]] (outside) or [[loc:both]] (either: mobs inside and around the entrance).
It is not a filter: Data.lua gets it as step.loc = "in" / "out" / "both".

Routes: route.json has one route per starting zone (ironforge, teldrassil, zephras...) and says
which route each race follows. Every chapter is built once; Data.routes lists each route's
chapters and Data.raceRoute the route of each race. Chapters only some routes have (the
starting zones) are built side by side: a quest instance opened in one of them doesn't leak
into another.
"""
import argparse
import json
import math
import re
from pathlib import Path

# Do steps are written "D:" in the guide (older chapters used "C:"); Data.lua keeps the kind "C".
STEP_RE = re.compile(r"^\s*[-*]\s+(TR|A|T|D|C|G|H|S|N):\s+(.*)$")
KIND_ALIAS = {"D": "C"}
ID_RE = re.compile(r"\s\^([\w-]+)\s*$")
FILTER_RE = re.compile(r"\[\[([^\]]+)\]\]")
COORD_RE = re.compile(r"@\((\d{1,2}(?:\.\d+)?),\s*(\d{1,2}(?:\.\d+)?)(?:\|([^)]+))?\)")
QTAG_RE = re.compile(r"\{q:([\d,\s]+)\}")
BOLD_RE = re.compile(r"\*\*([^*]+)\*\*")
LINK_RE = re.compile(r"\[([^\]]+)\]\([^)]+\)")
ITALIC_RE = re.compile(r"(?<![*\w])\*([^*]+)\*(?![*\w])")
# Text allowed between the bold quest titles at the start of a step.
CONNECTOR_RE = re.compile(r"^(?:\s|,|\(|\)|and\b|the\b|second\b|third\b|first\b|next\b|last\b|final\b)*$", re.I)

STEP_KINDS_WITH_QUESTS = {"A", "T", "C", "S"}
LOC_VALUES = {"in", "out", "both"}


def slug(s):
    s = s.lower().replace("'", "")
    return re.sub(r"[^a-z0-9]+", "-", s).strip("-")


def parse_filters(spec, into):
    for part in spec.split(","):
        part = part.strip()
        if ":" in part:
            k, v = part.split(":", 1)
            into[k.strip().lower()] = v.strip().lower()
        elif part and into.get("_last"):
            # "class:priest,hunter,rogue": the values after the first comma belong to the same key
            k = into["_last"]
            into[k] = into[k] + "," + part.lower()
        if ":" in part:
            into["_last"] = part.split(":", 1)[0].strip().lower()
    into.pop("_last", None)


ORDINAL_RE = re.compile(r"\b(next|second|third|last|final)\s*$", re.I)


def quest_head(text, with_ordinal=False):
    """Bold titles at the start of a step, joined only by connectors.
    with_ordinal: also say whether "the next / second / last" comes right before the title."""
    titles = []
    pos = 0
    for m in BOLD_RE.finditer(text):
        between = text[pos:m.start()]
        if not CONNECTOR_RE.match(between):
            break
        title = m.group(1).strip()
        titles.append((title, bool(ORDINAL_RE.search(between))) if with_ordinal else title)
        pos = m.end()
    return titles


def destination(text):
    """Best guess at the place a G: step leads to (English text)."""
    plain = BOLD_RE.sub(r"\1", text)
    plain = COORD_RE.sub("", plain).strip()
    plain = re.split(r"\.(?:\s|$)", plain)[0]   # first sentence only ("... to Southshore. It's new ...")
    head, _, rest = plain.partition(",")
    if head.lower().startswith(("from ", "with ")) and rest:
        head = rest.split(",")[0]
    head = head.split(":")[0]
    low = head.lower()
    # the last "into / to" wins: "follow the road into Duskwood to Darkshire" -> Darkshire
    best = max((low.rfind(sep), sep) for sep in (" into ", " to "))
    if best[0] >= 0:
        head = head[best[0] + len(best[1]):]
        low = head.lower()
    # "into Arathi Highlands and on to Refuge Pointe" -> Refuge Pointe
    m = re.search(r"\s+and\s+(?:on\s+)?to\s+(.+)$", head)
    if m:
        head = m.group(1)
    head = ITALIC_RE.sub(r"\1", head)
    head = re.split(r"\s\(|\salong\s|\saround\s|\sfor\s|\sthrough\s|\sagain\b|\sflight master"
                    r"|\sfrom\s|\sbeside\s|\son\s(?:its|the)\s|\swhere\b|\sand\s(?:south|north|east|west)\b|\sand\s", head)[0].strip()
    head = re.sub(r"^(the|back)\s+", "", head, flags=re.I).strip()
    if len(head) >= 4 and head[0].isupper():
        return head
    return None


def destination_any(text):
    """Fallback for G: steps the first rule can't read: the first capitalized place after
    "into / to / toward(s)" in the first sentence ("... then west into Westfall. You arrive ...")."""
    plain = ITALIC_RE.sub(r"\1", COORD_RE.sub("", BOLD_RE.sub(r"\1", text)))
    first = re.split(r"[.:;](?:\s|$)", plain)[0]
    for m in re.finditer(r"\b(?:into|to|towards?)\s+(?:the\s+)?([A-Z][\w']*(?:\s+(?:of\s+)?[A-Z][\w']*)*)", first):
        place = m.group(1).strip()
        if len(place) >= 4:
            return place
    return None


# Bold names right after "defeat" / "kill" in a Do step: bosses and named mobs, checked off when they die.
KILL_RE = re.compile(r"\b(?:defeat|kill)\s+(?:the\s+)?\*\*([^*]+)\*\*", re.I)


def kill_targets(text):
    names = []
    for m in KILL_RE.finditer(text):
        names.append(m.group(1).strip())
        # "defeat **A** and **B**"
        rest = text[m.end():]
        for m2 in re.finditer(r"^(?:\s*(?:,|and)\s*)\*\*([^*]+)\*\*", rest):
            names.append(m2.group(1).strip())
    return names or None


def hearth_dest(text):
    """"H: hearth to X" -> X (also counts as done when you are already in X)."""
    m = re.match(r"hearth (?:back )?to (?:the )?([A-Z][\w' ]+)", BOLD_RE.sub(r"\1", text))
    return re.split(r"\s+(?:for|if|when|once|and)\b", m.group(1))[0].strip() if m else None


def display(text, ref_titles):
    t = LINK_RE.sub(r"\1", text)
    # a "|" is a WoW escape: drop it, but not the one inside @(x,y|Zone)
    t = COORD_RE.sub(lambda m: m.group(0).replace("|", "\0"), t)
    t = t.replace("|", "/").replace("\0", "|")

    def bold(m):
        inner = m.group(1)
        color = "ffd100" if inner.strip() in ref_titles else "ffffff"
        return "|cff%s%s|r" % (color, inner)

    t = BOLD_RE.sub(bold, t)
    t = ITALIC_RE.sub(r"\1", t)

    def coord(m):
        zone = m.group(3)
        label = "%s, %s" % (m.group(1), m.group(2))
        if zone:
            label += " " + zone
        return "|cff66ccff(%s)|r" % label

    t = COORD_RE.sub(coord, t)
    return re.sub(r"\s{2,}", " ", t).strip()


def parse_chapter(path):
    """Return (sections, steps) where steps keep raw text for later passes."""
    sections, steps = [], []
    block_filters = []
    last_id = None
    note_n = 0
    for line in path.read_text(encoding="utf-8").splitlines():
        m = re.match(r"^:::\s*(.*)$", line)
        if m:
            spec = m.group(1).strip()
            if spec:
                f = {}
                parse_filters(spec, f)
                block_filters.append(f)
            elif block_filters:
                block_filters.pop()
            continue
        if line.startswith("## "):
            sections.append(line[3:].strip())
            continue
        m = STEP_RE.match(line)
        if not m:
            continue
        kind, text = m.group(1), m.group(2)
        kind = KIND_ALIAS.get(kind, kind)
        sid = None
        mid = ID_RE.search(text)
        if mid:
            sid = mid.group(1)
            text = text[:mid.start()]
        filters = {}
        for f in block_filters:
            filters.update(f)
        for fm in FILTER_RE.finditer(text):
            parse_filters(fm.group(1), filters)
        # [[loc:in|out|both]] says where the step happens; it is not a filter
        loc = filters.pop("loc", None)
        if loc not in LOC_VALUES:
            loc = None
        text = FILTER_RE.sub("", text).strip()
        qtags = []
        for qm in QTAG_RE.finditer(text):
            qtags += [int(x) for x in qm.group(1).replace(" ", "").split(",") if x]
        text = QTAG_RE.sub("", text).strip()
        if kind == "N" or not sid:
            note_n += 1
            sid = "%s.n%d" % (last_id or path.stem, note_n)
        else:
            last_id = sid
            note_n = 0
        coords = [(float(a), float(b), z) for a, b, z in COORD_RE.findall(text)]
        steps.append({
            "id": sid, "k": kind, "text": text, "filters": filters, "loc": loc,
            "coords": coords, "qtags": qtags, "sec": max(len(sections), 1),
        })
    return sections, steps


# ---------------------------------------------------------------------------
# Overview: the guide's reading page, for the addon's Overview mode
# ---------------------------------------------------------------------------

OV_SKIP = {"how-to-use-this-guide", "sources", "come-usare-la-guida", "fonti"}   # about the website, or links
LEVELS_RE = re.compile(r"^\s*(\d+)(?:\s*[–-]\s*(\d+))?\s*$")
RANK_RE = re.compile(r"\s*(?:(\d+)/(\d+)|×\s*(\d+))")


def ov_inline(text, plain=False):
    """Markdown of the overview to WoW text: bold in gold, no links, italics, code or filters."""
    t = FILTER_RE.sub("", text)
    t = LINK_RE.sub(r"\1", t)
    t = t.replace("|", "/").replace("→", "->").replace("↔", "<->").replace("`", "")
    t = BOLD_RE.sub(r"\1" if plain else r"|cffffd100\1|r", t)
    t = ITALIC_RE.sub(r"\1", t)
    return re.sub(r"\s{2,}", " ", t).strip()


def ov_levels(cell):
    """'20–21, 23' -> [20, 21, 23]; None when the cell isn't a level list."""
    out = []
    for part in FILTER_RE.sub("", cell).split(","):
        m = LEVELS_RE.match(part)
        if not m:
            return None
        a = int(m.group(1))
        b = int(m.group(2) or a)
        out.extend(range(a, b + 1))
    return out or None


def ov_filters(text, base):
    f = dict(base)
    for spec in FILTER_RE.findall(text):
        parse_filters(spec, f)
    f.pop("loc", None)
    return f


def load_quest_xp(forever_dir):
    """QuestieDB's Forever quest XP: {quest ID: [quest level, XP at full value]}. The traces
    (XP seen in game) win over the generated table."""
    out = {}
    base = Path(forever_dir) / "QuestXP"
    for name in ("xpDB-classic.lua", "xpDB-traces.lua"):
        f = base / name
        if not f.exists():
            continue
        for qid, lvl, xp in re.findall(r"\[(\d+)\]\s*=\s*\{\s*(-?\d+)\s*,\s*(\d+)\s*\}", f.read_text(encoding="utf-8")):
            if int(xp) > 0:
                out[int(qid)] = [int(lvl), int(xp)]
    return out


def load_talent_trees(path):
    """talent_ranks.json -> {class: {talent name: (tree, ranks, points needed in the tree)}}"""
    if not path or not Path(path).exists():
        return {}
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    out = {}
    for cls, trees in data.get("classes", {}).items():
        for tree, rows in trees.items():
            for name, ranks, req in rows:
                out.setdefault(cls, {})[name.lower()] = (tree, ranks, req, name)
    return out


TALENT_TREES = {}


def talent_plan(rows, problems, cls):
    """Leveling talents table -> {level: 'Spirit Tap 3/5 (Shadow)'}, one point per level from 10.
    Rows: 'Levels | Points | Talent'. A row with one talent spreads its points over its levels
    (the last level reaches the rank written, 5/5 or ×5); a row with several talents
    ('Improved Frostbolt ×5, Precision ×3') takes them in order, ×n points each, n/m up to rank n.
    The game's talent trees (tools/talent_ranks.json) give each talent its maximum rank and its
    tree, and check the plan: ranks within the maximum, points enough in the tree to reach each
    talent. A row that isn't one point per level (a respec) gives its text at each of its levels."""
    tree = TALENT_TREES.get(cls, {})
    plan, ranks, spent = {}, {}, {}
    checking = bool(tree)

    def info(name):
        return tree.get(name.lower())

    def label(name, note, k):
        t = info(name)
        if t:
            tname, mx = t[0], t[1]
            if note.strip("() ").lower() == tname.lower():
                note = ""
            return "%s %d/%d (%s)%s" % (t[3], k, mx, tname, note)
        return "%s rank %d%s" % (name, k, note)

    def take(name, lv):
        nonlocal checking
        ranks[name] = ranks.get(name, 0) + 1
        t = info(name)
        if not checking:
            return
        if not t:
            problems.append("overview %s talents: %s isn't in the %s talent trees (level %d)" % (cls, name, cls, lv))
            return
        tname, mx, req = t[0], t[1], t[2]
        if ranks[name] > mx:
            problems.append("overview %s talents: %s rank %d at level %d, the talent has %d" % (cls, name, ranks[name], lv, mx))
        if spent.get(tname, 0) < req:
            problems.append("overview %s talents: %s at level %d needs %d points in %s, the plan has %d"
                            % (cls, name, lv, req, tname, spent.get(tname, 0)))
        spent[tname] = spent.get(tname, 0) + 1

    for cells in rows:
        if len(cells) < 3:
            continue
        levels = ov_levels(cells[0])
        if not levels:
            continue
        text = ov_inline(cells[2], plain=True)
        pts = cells[1].strip()
        if not pts.isdigit():
            for lv in levels:
                plan[lv] = "%s: %s" % (pts.capitalize(), text)
            checking = False        # a respec moves points the table doesn't count
            continue
        pts = int(pts)
        items = [x.strip() for x in re.split(r",\s*(?![^()]*\))", text) if x.strip()]
        parsed = []
        for it in items:
            m = RANK_RE.search(it)
            note = re.search(r"\s*(\([^)]*\))\s*$", it)
            name = it[:m.start()] if m else (it[:note.start()] if note else it)
            name = re.sub(r"\s*\([^)]*\)\s*$", "", name).strip()
            parsed.append({"name": name, "note": " " + note.group(1) if note else "",
                           "n": m and int(m.group(1) or m.group(3)), "times": bool(m and m.group(3))})
        if len(levels) == 1 and len(parsed) > 1:
            plan[levels[0]] = text          # "Bestial Swiftness 1/1, or Summon Hawk"
            for p in parsed[:1]:
                take(p["name"], levels[0])
            continue
        if len(levels) != pts:
            problems.append("overview %s talents: %s levels for %d points (%s)" % (cls, len(levels), pts, cells[0]))
            for lv in levels:
                plan[lv] = text
            continue
        # points each talent of the row takes
        if len(parsed) == 1:
            counts = [pts]
            p = parsed[0]
            if checking and p["n"] and ranks.get(p["name"], 0) + pts != p["n"] and not p["times"]:
                problems.append("overview %s talents: %s to %d/? with %d points from rank %d (%s)"
                                % (cls, p["name"], p["n"], pts, ranks.get(p["name"], 0), cells[0]))
            if p["n"] and p["times"] and p["n"] != pts and ranks.get(p["name"], 0) + pts != p["n"]:
                problems.append("overview %s talents: %s ×%d with %d points (%s)" % (cls, p["name"], p["n"], pts, cells[0]))
            # the rank reached is what's written: start from it, not from the talents counted
            if p["n"] and not (p["times"] and p["n"] == pts and ranks.get(p["name"], 0) + pts != p["n"]):
                ranks[p["name"]] = p["n"] - pts
        else:
            counts = []
            for p in parsed:
                if p["n"] is None:
                    counts.append(1)
                elif p["times"]:
                    counts.append(p["n"])
                else:
                    counts.append(p["n"] - ranks.get(p["name"], 0))
        if sum(counts) != pts:
            problems.append("overview %s talents: row %s gives %d points, written %d" % (cls, cells[0], sum(counts), pts))
            for lv in levels:
                plan[lv] = "%s (%d points over levels %s)" % (text, pts, cells[0].strip())
            continue
        i = 0
        for p, c in zip(parsed, counts):
            for _ in range(c):
                lv = levels[i]
                take(p["name"], lv)
                plan[lv] = label(p["name"], p["note"], ranks[p["name"]])
                i += 1
    return plan


def parse_overview(path, problems, rename=None):
    """overview.md -> pages for the addon and each class's talent plan.
    General sections (## ...) are one page each; a class's notes (::: class:x) are split at
    ### into pages of their own (Training, Leveling talents...). Lines keep their filters:
    ::: blocks and [[class:x]] / [[race:y]] in the line or in a table row."""
    pages, talents = [], {}
    stack = []                      # filters of the open ::: blocks
    page = None
    table, table_head, in_talents = [], None, False
    cls_notes = None                # class whose "## X notes" we're in

    def cur_f():
        f = {}
        for b in stack:
            f.update(b)
        return f

    def add(en, f=None, lv=None):
        if page is None:
            return
        line = {"en": en}
        f = {k: v for k, v in (f or {}).items() if k in ("class", "race")}
        pf = page.get("f") or {}
        f = {k: v for k, v in f.items() if pf.get(k) != v}
        if f:
            line["f"] = f
        if lv:
            line["lv"] = [min(lv), max(lv)]
        page["lines"].append(line)

    def flush_table():
        nonlocal table, table_head, in_talents
        if table_head and table:
            if in_talents and cls_notes and any(w in h.lower() for h in table_head for w in ("point", "punt")):
                talents[cls_notes] = talent_plan([c for c, _ in table], problems, cls_notes)
            add("|cff999999%s|r" % " · ".join(ov_inline(h, plain=True) for h in table_head))
            for cells, f in table:
                lv = ov_levels(cells[0])
                rest = [ov_inline(c) for c in cells[1:]]
                rest = [c for c in rest if c and c not in ("—", "-")]
                add("|cffffd100%s|r  %s" % (ov_inline(cells[0], plain=True), " · ".join(rest)), f, lv)
            add("")
        table, table_head = [], None

    def new_page(title, f=None):
        nonlocal page
        page = {"id": slug(title), "title": title, "lines": []}
        if f:
            page["f"] = f
        pages.append(page)

    for raw in path.read_text(encoding="utf-8").splitlines():
        line = raw.rstrip()
        if line.startswith("|"):
            cells = [c.strip() for c in line.strip().strip("|").split("|")]
            if all(re.match(r"^:?-+:?$", c) for c in cells if c):
                continue
            if table_head is None:
                table_head = cells
            else:
                table.append((cells, ov_filters(line, cur_f())))
            continue
        flush_table()
        m = re.match(r"^:::\s*(.*)$", line)
        if m:
            spec = m.group(1).strip()
            if spec:
                f = {}
                parse_filters(spec, f)
                stack.append(f)
            elif stack:
                if "class" in stack[-1]:
                    cls_notes = None
                stack.pop()
            continue
        m = re.match(r"^(#{2,3})\s+(.*)$", line)
        if m:
            level, title = len(m.group(1)), ov_inline(m.group(2), plain=True)
            f = {k: v for k, v in cur_f().items() if k in ("class", "race")}
            low = title.lower()
            in_talents = "talent" in low and "leveling" in low      # "Leveling talents", "Talenti di leveling"
            if level == 2 and "class" in f:
                cls_notes = f["class"]
                new_page(title, f)          # replaced by its ### pages if it has any
                page["notes"] = True
            elif level == 2:
                if slug(title) in OV_SKIP:
                    page = None
                    continue
                new_page(title, f or None)
            elif cls_notes:
                if page and page.get("notes") and not [l for l in page["lines"] if l["en"]]:
                    pages.remove(page)
                new_page(title, f)
                page["group"] = cls_notes
            else:
                add("|cffffd100%s|r" % title, f)
            continue
        if not line.strip():
            if page and page["lines"] and page["lines"][-1]["en"]:
                add("")
            continue
        f = ov_filters(line, cur_f())
        if line.startswith(">"):
            add("|cff999999%s|r" % ov_inline(line.lstrip("> "), plain=True), f)
        elif re.match(r"^\s*[-*]\s+", line):
            indent = "   " if line.startswith((" ", "\t")) else ""
            add(indent + "• " + ov_inline(re.sub(r"^\s*[-*]\s+", "", line)), f)
        else:
            add(ov_inline(line), f)
    flush_table()
    pages = [p for p in pages if p["lines"] or p.get("notes")]
    raw_ids = [p["id"] for p in pages]
    # the Italian page takes the id of the English one in the same place (same sections, same order)
    if rename is not None:
        if len(rename) == len(pages):
            for p, pid in zip(pages, rename):
                p["id"] = pid
        else:
            problems.append("overview: %d Italian pages for %d English ones" % (len(pages), len(rename)))
    # a class's "Spec: ..." goes on top of its talents page
    for p in list(pages):
        if p.get("group") and p["id"].startswith("spec"):
            tal = next((q for q in pages if q.get("group") == p["group"] and q["id"] == "leveling-talents"), None)
            if tal:
                head = [{"en": "|cffffd100%s|r" % p["title"]}] + p["lines"] + [{"en": ""}]
                tal["lines"][:0] = head
                pages.remove(p)
    # the character's own pages first: talents, then the rest of the class notes, racials, the guide
    rank = {id(p): (0 if p.get("group") else 1 if p["id"] == "racials" else 2,
                    0 if p["id"] == "leveling-talents" else 1, i) for i, p in enumerate(pages)}
    pages.sort(key=lambda p: rank[id(p)])
    for p in pages:
        p.pop("notes", None)
        p.pop("group", None)
        while p["lines"] and not p["lines"][-1]["en"]:
            p["lines"].pop()
    return [p for p in pages if p["lines"]], talents, raw_ids


def lua_str(s):
    s = s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n")
    return '"%s"' % s


def lua_val(v):
    if v is None:
        return "nil"
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return repr(v)
    if isinstance(v, str):
        return lua_str(v)
    if isinstance(v, list):
        return "{" + ",".join(lua_val(x) for x in v) + "}"
    if isinstance(v, dict):
        parts = []
        for k, x in v.items():
            if x is None:
                continue
            if isinstance(k, int):
                parts.append("[%d]=%s" % (k, lua_val(x)))
                continue
            key = k if re.match(r"^[A-Za-z_]\w*$", k) else "[%s]" % lua_str(k)
            parts.append("%s=%s" % (key, lua_val(x)))
        return "{" + ",".join(parts) + "}"
    raise TypeError(v)



# ---------------------------------------------------------------------------
# QuestieDB matching
# ---------------------------------------------------------------------------

# requiredRaces bits; Forever's Alliance Skyborne (race 95) is bit 32
RACE_BITS = {"human": 1, "orc": 2, "dwarf": 4, "nightelf": 8, "scourge": 16, "undead": 16,
             "tauren": 32, "gnome": 64, "troll": 128, "skyborne": 4294967296}
# requiredClasses bits (classic): the guide's classes, from route.json
CLASS_BITS = {"warrior": 1, "paladin": 2, "hunter": 4, "rogue": 8, "priest": 16, "shaman": 64,
              "mage": 128, "warlock": 256, "druid": 1024}
GUIDE_CLASSES = ["priest"]   # replaced by the classes route.json lists for the races
CLASS_RACES = {"priest": ["gnome"]}  # class -> races the guide is written for (route.json races)
MAX_OBJECTIVE_POINTS = None  # keep every spawn: the addon picks the nearest ones in game
MAX_NPC_POINTS = 3


def norm_name(s):
    return re.sub(r"[^a-z0-9]", "", (s or "").lower())


def zone_maps_from_lua(path):
    """Zone name -> uiMapID from the comments of QuestieDB's Forever areaIdToUiMapId.lua."""
    names = {}
    area_to_map = {}
    if not path or not Path(path).exists():
        return names, area_to_map
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(r"\s*\[(\d+)\]\s*=\s*(\d+),\s*--\s*(.+)$", line)
        if not m:
            continue
        area, ui, label = int(m.group(1)), int(m.group(2)), m.group(3).strip()
        if ui and "->" not in label and "Referenced" not in label and "Synthetic" not in label:
            names.setdefault(label, ui)
    return names, area_to_map


class Questie:
    def __init__(self, path):
        d = json.loads(Path(path).read_text(encoding="utf-8"))
        self.quests = {int(k): v for k, v in d["quests"].items()}
        self.npcs = {int(k): v for k, v in d["npcs"].items()}
        self.objects = {int(k): v for k, v in d["objects"].items()}
        self.items = {int(k): v for k, v in d["items"].items()}
        self.area_to_map = {int(k): int(v) for k, v in d["areaToUiMap"].items() if v}
        self.by_name = {}
        for qid, q in self.quests.items():
            self.by_name.setdefault(norm_name(q.get("name")), []).append(qid)

    @staticmethod
    def allowed(q, classes_for=None, races_for=None):
        """Open to one of the guide's race+class pairs (Gnome Priest, Dwarf Warrior...) among
        the classes whose steps name the quest (all the guide's classes when a step without a
        class filter names it), and the races whose steps name it (a step with a race filter:
        a class letter or a racial spell quest is a different quest for each race)."""
        races = int(q.get("requiredRaces") or 0)
        classes = int(q.get("requiredClasses") or 0)
        for c in (classes_for or GUIDE_CLASSES):
            if classes and not classes & CLASS_BITS.get(c, 0):
                continue
            rmask = 0
            for r in CLASS_RACES.get(c, []):
                if races_for and r not in races_for:
                    continue
                rmask |= RACE_BITS.get(r, 0)
            if races and not races & rmask:
                continue
            return True
        return False

    def points(self, spawns):
        out = []
        for sp in spawns or []:
            if not isinstance(sp, list) or len(sp) < 3:
                continue
            zone, x, y = sp[0], sp[1], sp[2]
            ui = self.area_to_map.get(int(zone))
            if ui and 0 <= x <= 100 and 0 <= y <= 100:
                out.append((round(x, 1), round(y, 1), ui))
        return out

    def entity_points(self, group_kind, ids):
        table = self.npcs if group_kind == 0 else self.objects
        pts = []
        for i in ids or []:
            if not isinstance(i, (int, float)):
                continue
            e = table.get(int(i))
            if e:
                pts += self.points(e.get("spawns"))
        return pts

    def item_points(self, item_ids):
        pts = []
        for i in item_ids or []:
            if not isinstance(i, (int, float)):
                continue
            it = self.items.get(int(i))
            if not it:
                continue
            pts += self.entity_points(0, it.get("npcDrops"))
            pts += self.entity_points(1, it.get("objectDrops"))
        return pts

    def givers(self, groups):
        """(names, points) for startedBy / finishedBy groups: [npcs, objects, items]."""
        groups = as_list(groups, 3)
        names, pts = [], []
        for gi, ids in enumerate(groups[:3]):
            ids = ids if isinstance(ids, list) else []
            for i in ids:
                if gi == 0:
                    e = self.npcs.get(int(i))
                elif gi == 1:
                    e = self.objects.get(int(i))
                else:
                    e = self.items.get(int(i))
                if e and e.get("name"):
                    names.append(e["name"])
            if gi < 2:
                pts += self.entity_points(gi, ids)
            else:
                pts += self.item_points(ids)
        return names, pts

    def objective_list(self, q):
        """[(name, points)] for each objective, in quest order: creatures, objects, items, kill credit."""
        obj = as_list(q.get("objectives"), 6)
        out = []

        def ids_of(group):
            return [o[0] for o in as_list(group, 0) if isinstance(o, list) and o]

        kinds = ("monster", "object", "item")
        for gi in (0, 1, 2):
            for i in (ids_of(obj[gi]) if obj[gi] else []):
                if not isinstance(i, (int, float)):
                    continue
                table = (self.npcs, self.objects, self.items)[gi]
                e = table.get(int(i)) or {}
                pts = self.item_points([i]) if gi == 2 else self.entity_points(gi, [i])
                out.append((e.get("name"), pts, kinds[gi], int(i)))
        if obj[4]:
            for kc in as_list(obj[4], 0):
                if isinstance(kc, list) and kc and isinstance(kc[0], list):
                    base = kc[1] if len(kc) > 1 and isinstance(kc[1], (int, float)) else None
                    e = self.npcs.get(int(base)) if base else None
                    out.append(((e or {}).get("name"), self.entity_points(0, kc[0]), "monster", int(base or 0)))
        return out

    def objective_points(self, q):
        obj = as_list(q.get("objectives"), 6)
        pts = []
        if len(obj) > 0 and obj[0]:
            pts += self.entity_points(0, [o[0] for o in as_list(obj[0], 0) if isinstance(o, list) and o])
        if obj[1]:
            pts += self.entity_points(1, [o[0] for o in as_list(obj[1], 0) if isinstance(o, list) and o])
        if obj[2]:
            pts += self.item_points([o[0] for o in as_list(obj[2], 0) if isinstance(o, list) and o])
        if obj[4]:
            for kc in as_list(obj[4], 0):
                if isinstance(kc, list) and kc and isinstance(kc[0], list):
                    pts += self.entity_points(0, kc[0])
        te = q.get("triggerEnd")
        te = as_list(te, 2) if te else None
        if te and te[1]:
            pts += self.points(te[1])
        return pts


def as_list(v, n):
    """Lua positional tables come out of JSON as lists, or as dicts when sparse."""
    if isinstance(v, dict):
        return [v.get(str(i + 1)) for i in range(n)]
    v = list(v or [])
    return v + [None] * (n - len(v))


def spread(points, n, prefer_map=None):
    """Up to n points, spread out (farthest-point sampling), preferring one map."""
    pts = list(dict.fromkeys(points))
    if prefer_map:
        local = [p for p in pts if p[2] == prefer_map]
        if local:
            pts = local
    if n is None or len(pts) <= n:
        return pts
    # stay on the map with most points
    counts = {}
    for p in pts:
        counts[p[2]] = counts.get(p[2], 0) + 1
    best_map = max(counts, key=counts.get)
    pts = [p for p in pts if p[2] == best_map]
    cx = sum(p[0] for p in pts) / len(pts)
    cy = sum(p[1] for p in pts) / len(pts)
    chosen = [min(pts, key=lambda p: (p[0] - cx) ** 2 + (p[1] - cy) ** 2)]
    while len(chosen) < n:
        far = max(pts, key=lambda p: min((p[0] - c[0]) ** 2 + (p[1] - c[1]) ** 2 for c in chosen))
        if far in chosen:
            break
        chosen.append(far)
    return chosen


def per_map(points, per, total):
    """NPC locations: keep a few points on every map (a city NPC shows on the city and the zone map)."""
    out, count = [], {}
    for p in dict.fromkeys(points):
        if count.get(p[2], 0) < per and len(out) < total:
            out.append(p)
            count[p[2]] = count.get(p[2], 0) + 1
    return out


def match_quests(qdb, quests, key_steps, zone_maps, key_classes=None, key_races=None):
    """Assign QuestieDB IDs and points to quest keys. Returns report lines."""
    report = []
    used = {}
    by_slug = {}
    for key in quests:
        by_slug.setdefault(key.split(":", 1)[-1], []).append(key)

    for key, q in quests.items():
        steps = key_steps.get(key, [])
        kc = (key_classes or {}).get(key)
        kr = (key_races or {}).get(key)
        cands = [i for i in qdb.by_name.get(norm_name(q["title"]), []) if qdb.allowed(qdb.quests[i], kc, kr)]
        if q.get("id"):
            chosen, conf = q["id"], q.get("src") or "data"
        elif not cands:
            report.append("NOT FOUND  %-55s %s" % (key, q["title"]))
            continue
        else:
            text_a = " ".join(after_word(t, "from") for k, t, z in steps if k in ("A", "S")).lower()
            text_t = " ".join(after_word(t, "to") for k, t, z in steps if k == "T").lower()
            zone_ids = {zone_maps.get(z) for k, t, z in steps} - {None}
            step_coords = [(x, y, zone_maps.get(zz)) for cs in key_coords(steps) for (x, y, zz) in cs]
            # instances of the same title earlier in the route
            siblings = by_slug[key.split(":", 1)[-1]]
            earlier = [quests[s].get("qid") for s in siblings[:siblings.index(key)] if quests[s].get("qid")]
            scored = []
            for i in cands:
                qq = qdb.quests[i]
                s = 0
                gnames, gpts = qdb.givers(qq.get("startedBy"))
                enames, epts = qdb.givers(qq.get("finishedBy"))
                s += name_score(gnames, text_a) + name_score(enames, text_t)
                if zone_ids & {p[2] for p in gpts + epts}:
                    s += 2
                for (x, y, m) in step_coords:
                    if any(p[2] == m and abs(p[0] - x) < 3 and abs(p[1] - y) < 3 for p in gpts + epts):
                        s += 3
                        break
                pre = set(x for x in as_list(qq.get("preQuestSingle"), 0) + as_list(qq.get("preQuestGroup"), 0)
                          if isinstance(x, (int, float)))
                if earlier and pre & set(earlier):
                    s += 3
                if not earlier and not pre & set(cands):
                    s += 2  # first instance: prefer the start of a same-name chain
                if earlier and i in earlier:
                    s -= 10
                if i in used:
                    s -= 6
                # same title, different chains ("Return to Chillwind Camp" after each cauldron):
                # the one whose prerequisite the route has already met
                if len(cands) > 1 and pre & set(used):
                    s += 3
                scored.append((s, -i, i))
            scored.sort(reverse=True)
            chosen = scored[0][2]
            conf = "db" if len(scored) == 1 or scored[0][0] > scored[1][0] else "db?"
            if conf == "db?":
                report.append("AMBIGUOUS  %-55s %s -> %d among %s" % (
                    key, q["title"], chosen, [(c[2], c[0]) for c in scored[:4]]))
        q["qid"] = chosen
        used[chosen] = key
        qq = qdb.quests.get(int(chosen))
        q["id"], q["src"] = int(chosen), conf
        if not qq:
            continue
        if not q.get("title"):
            q["title"] = qq.get("name")
        zone_pref = None
        for k, t, z in steps:
            zone_pref = zone_maps.get(z)
            if zone_pref:
                break
        _, gpts = qdb.givers(qq.get("startedBy"))
        _, epts = qdb.givers(qq.get("finishedBy"))
        opts = qdb.objective_points(qq)
        q["g"] = [list(p) for p in per_map(gpts, 2, 4)] or None
        q["e"] = [list(p) for p in per_map(epts, 2, 4)] or None
        q["o"] = [list(p) for p in spread(opts, MAX_OBJECTIVE_POINTS, zone_pref)] or None
        # several objectives: each point carries the number of its objective (4th field), so a Do
        # step about one objective ("4 Kobold Diggers") points and checks off on that one alone
        # The 4th field is a bit mask (objective 1 = 1, 2 = 2, 3 = 4, ...): a mob can drop the
        # items of two objectives (Crocolisk Meat and Crocolisk Skin).
        objs = qdb.objective_list(qq)
        if len(objs) > 1 and q["o"] and all(o[0] for o in objs):
            which = {}
            for n, o in enumerate(objs, 1):
                for p in set(o[1]):
                    which[tuple(p)] = which.get(tuple(p), 0) | (1 << (n - 1))
            q["o"] = [p + [which[tuple(p)]] if tuple(p) in which else p for p in q["o"]]
            q["on"] = [o[0] for o in objs]
            q["ot"] = [o[2] for o in objs]        # monster / object / item, as the game names them
            q["oi"] = [o[3] for o in objs]        # item IDs give the localized name in game
            q["_opts"] = [set(o[1]) for o in objs]
        q["lvl"] = qq.get("questLevel") or None
    for q in quests.values():
        q.pop("qid", None)
    return report


GENERIC_WORDS = {"mountaineer", "captain", "chief", "engineer", "pilot", "senator", "foreman", "sergeant",
                 "deputy", "marshal", "father", "brother", "sister", "high", "priestess", "priest"}


def after_word(text, word):
    """The part of a step after "from" / "to", where the guide names the NPC."""
    plain = BOLD_RE.sub(r"\1", text)
    m = re.search(r"\b%s\s+(.*)" % word, plain, re.I)
    return re.split(r"[.:;]", m.group(1))[0] if m else ""


def name_score(names, segment):
    best = 0
    for n in names:
        low = n.lower()
        if low in segment:
            best = max(best, 4)
            continue
        tokens = [w for w in re.findall(r"[a-z']+", low) if len(w) >= 5 and w not in GENERIC_WORDS]
        if any(re.search(r"\b%s\b" % re.escape(w), segment) for w in tokens):
            best = max(best, 2)
    return best


def key_coords(steps):
    return [[(float(a), float(b), zz or z) for a, b, zz in COORD_RE.findall(t)] for k, t, z in steps]


def chapter_order(routes_all, main_route):
    """Every route's chapters once: the main route in its order, and a chapter only other routes
    have (a starting zone) right after the chapter that comes before it in its own route."""
    order = []
    for name in [main_route] + [n for n in routes_all if n != main_route]:
        prev = None
        for cid in routes_all[name]:
            if cid not in order:
                order.insert(order.index(prev) + 1 if prev in order else len(order), cid)
            prev = cid
    return order


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("site")
    ap.add_argument("out")
    ap.add_argument("--ids")
    ap.add_argument("--questie")
    ap.add_argument("--zones")
    ap.add_argument("--report")
    ap.add_argument("--overrides", help="JSON {step id: [quest IDs]} for steps the guide simplifies")
    args = ap.parse_args()
    site = Path(args.site)
    out = Path(args.out)
    known_ids = {}
    if args.ids and Path(args.ids).exists():
        known_ids = json.loads(Path(args.ids).read_text(encoding="utf-8"))
    overrides = {}
    coord_zones = {}   # step id -> zone of its written coordinates, when the guide doesn't name it
    if args.overrides and Path(args.overrides).exists():
        raw = json.loads(Path(args.overrides).read_text(encoding="utf-8"))
        coord_zones = raw.get("_coord_zones") or {}
        # quest key -> ID, where QuestieDB has several equal candidates the build can't tell apart
        known_ids.update({k: v for k, v in (raw.get("_ids") or {}).items() if not k.startswith("_")})
        overrides = {k: v for k, v in raw.items() if not k.startswith("_")}
    zone_maps, _ = zone_maps_from_lua(args.zones)
    zone_maps.setdefault("Stormwind", zone_maps.get("Stormwind City"))
    zone_maps.setdefault("The Riverglades", zone_maps.get("Riverglades"))
    key_steps = {}
    raw_text = {}

    route = json.loads((site / "data/route.json").read_text(encoding="utf-8"))
    global GUIDE_CLASSES, CLASS_RACES
    CLASS_RACES = {}
    race_route = {}
    for race, rmeta in route.get("races", {}).items():
        race_route[race] = rmeta.get("route", "ironforge")
        for c in rmeta.get("classes") or []:
            CLASS_RACES.setdefault(c, []).append(race)
    if CLASS_RACES:
        GUIDE_CLASSES = list(CLASS_RACES)
    routes_all = {name: [c["id"] for c in lst] for name, lst in route["routes"].items()}
    main_route = "ironforge" if "ironforge" in routes_all else next(iter(routes_all))
    order = chapter_order(routes_all, main_route)
    all_routes = frozenset(routes_all)
    routes_of = {cid: frozenset(n for n, lst in routes_all.items() if cid in lst) for cid in order}
    # dungeon prep guides: chapters outside the route, opened as a detour in game
    prep_order = [d["id"] for d in route.get("dungeons", [])]

    quests = {}          # key -> {title, id}
    open_instance = {}   # (slug, class filter, race filter) -> key of the latest instance
    key_classes = {}     # key -> classes whose steps name it (None: every class)
    key_races = {}       # key -> races whose steps name it (None: every race)
    race_siblings = {}   # key -> race-split instances a step without a race filter also stands for
    turned_in = set()    # keys already turned in
    chapters_out = {}
    route_out = []
    prep_out = []
    key_group = {}       # key -> "main" or the prep chapter that created it
    problems = []
    global TALENT_TREES
    TALENT_TREES = load_talent_trees(Path(__file__).with_name("talent_ranks.json"))
    zones_path = Path(args.zones) if args.zones else None
    # QuestieDB's support/Forever folder, next to the zone table
    quest_xp = load_quest_xp(zones_path.parents[1]) if zones_path else {}
    ov_path = site / "zones/en/overview.md"
    ov_pages, ov_talents, ov_ids = parse_overview(ov_path, problems) if ov_path.exists() else ([], {}, [])
    ov_it_path = site / "zones/it/overview.md"
    ov_pages_it, ov_talents_it = [], {}
    if ov_it_path.exists():
        ov_pages_it, ov_talents_it, _ = parse_overview(ov_it_path, problems, ov_ids)
    # Italian talent points: only where the text differs (a respec, a row told as a whole)
    talents_it = {}
    for cls, plan in ov_talents_it.items():
        diff = {lv: t for lv, t in plan.items() if t != ov_talents.get(cls, {}).get(lv)}
        if diff:
            talents_it[cls] = diff
    branch = None        # (open_instance, turned_in before the starting zones, {routes: state})

    for cid in order + prep_order:
        is_prep = cid in prep_order and cid not in order
        if is_prep:
            # each prep guide is its own sequence: chains start over, separate from the route
            open_instance = {}
            turned_in = set()
        else:
            # chapters only some routes have (starting zones) start from the same state, each
            # on its own; the chapters all routes share go on with what all of them opened
            rset = routes_of.get(cid, all_routes)
            if rset != all_routes:
                if branch is None:
                    branch = (dict(open_instance), set(turned_in), {})
                base_open, base_turned, states = branch
                if rset not in states:
                    states[rset] = (dict(base_open), set(base_turned))
                open_instance, turned_in = states[rset]
            elif branch is not None:
                base_open, base_turned, states = branch
                open_instance, turned_in = dict(base_open), set(base_turned)
                for o, t in states.values():
                    for k, v in o.items():
                        # an instance its own starting zone already turned in stays there
                        if base_open.get(k) != v and v not in t:
                            prev = open_instance.get(k)
                            if prev not in (None, base_open.get(k)) and not (prev in turned_in and v in t):
                                problems.append("two starting zones open %s: %s kept" % (k[0], v))
                            open_instance[k] = v
                    turned_in |= t
                branch = None
        group = cid if is_prep else "main"
        meta = route["chapters"].get(cid)
        if not meta:
            continue
        if not meta.get("zone"):
            continue  # overview / recommended addons: reading pages, not route chapters
        en_path = site / "zones/en" / meta.get("file", "")
        if not meta.get("file") or not en_path.exists():
            continue
        sections_en, steps_en = parse_chapter(en_path)
        if not any(s["k"] != "N" for s in steps_en):
            continue  # overview / addons: no steps
        # the Italian chapter: same step IDs, the addon shows it when the language is Italian
        it_path = site / "zones/it" / meta["file"]
        sections_it, steps_it = parse_chapter(it_path) if it_path.exists() else ([], [])
        it_by_id = {s["id"]: s for s in steps_it}
        zone = meta.get("zone") or ""

        steps_out = []
        for s in steps_en:
            raw_text[s["id"]] = s["text"]
            refs = []
            heads = quest_head(s["text"], True) if s["k"] in STEP_KINDS_WITH_QUESTS else []
            titles = [t for t, _ in heads]
            for i, (title, ordinal) in enumerate(heads):
                sl = slug(title)
                # one instance per class filter: class quests with the same title can be different
                # quests (a step without a filter shares the instance of the filtered ones)
                cls = s["filters"].get("class")
                # and per race filter: a class letter or a racial quest is a different quest
                # for each race (Tome of Divinity: human 3681, dwarf 2999)
                rc = s["filters"].get("race")
                rset = set(rc.split(",")) if rc else None
                def fits(c, r):
                    if cls is not None and c is not None and c != cls:
                        return False
                    return not (rset and r and not rset & set(r.split(",")))
                cands = [(((c == cls) + (r == rc)), list(quests).index(k), k)
                         for (o, c, r), k in open_instance.items() if o == sl and fits(c, r)]
                key = max(cands)[2] if cands else None
                # a new instance: the first time, after a turn-in, or "the next / second ..." on an Accept
                if key is None or (s["k"] == "A" and (key in turned_in or ordinal)):
                    key = "%s:%s" % (s["id"], sl)
                    open_instance[(sl, cls, rc)] = key
                    quests[key] = {"title": title, "id": None}
                    key_group[key] = group
                # a step for every race after race-split instances ("T: The Tome of Valor to
                # Duthorian"): it stands for each of them, so each race checks its own quest ID
                if rc is None:
                    sib = [k for (o, c, r), k in open_instance.items()
                           if o == sl and k != key and r and k not in turned_in
                           and (cls is None or c in (None, cls))]
                    if sib:
                        race_siblings.setdefault(key, set()).update(sib)
                        if s["k"] == "T":
                            turned_in.update(sib)
                if s["k"] == "T":
                    turned_in.add(key)
                if i < len(s["qtags"]):
                    quests[key]["id"] = s["qtags"][i]
                refs.append(key)
                key_steps.setdefault(key, []).append((s["k"], s["text"], zone))
                if cls is None:
                    key_classes[key] = None
                elif key not in key_classes or key_classes[key] is not None:
                    key_classes.setdefault(key, set()).update(c.strip() for c in cls.split(","))
                rcs = s["filters"].get("race")
                if rcs is None:
                    key_races[key] = None
                elif key not in key_races or key_races[key] is not None:
                    key_races.setdefault(key, set()).update(r.strip() for r in rcs.split(","))
            if s["id"] in overrides:
                refs = []
                for qid in overrides[s["id"]]:
                    key = "q%d" % qid
                    quests.setdefault(key, {"title": titles[0] if titles else None, "id": int(qid), "src": "override"})
                    key_group.setdefault(key, group)
                    refs.append(key)
                    key_steps.setdefault(key, []).append((s["k"], s["text"], zone))
            ref_titles = set(titles)
            if is_prep and s["k"] != "N" and not s.get("loc"):
                problems.append("no [[loc:in|out|both]] for prep step %s" % s["id"])
            step = {
                "id": s["id"],
                "k": s["k"],
                "sec": s["sec"],
                "q": refs or None,
                "c": [[x, y, z or coord_zones.get(s["id"]) or zone] for x, y, z in s["coords"]] or None,
                "f": s["filters"] or None,
                # where the step happens: "in" the instance, "out"side, or "both" (prep guides)
                "loc": s.get("loc"),
                "dest": (destination(s["text"]) or destination_any(s["text"])) if s["k"] == "G"
                        else hearth_dest(s["text"]) if s["k"] == "H" else None,
                # Go to a dungeon: done when you enter the instance
                "inst": True if s["k"] == "G" and re.search(r"\b(dungeon|instance|entrance)\b|^with your group\b", s["text"], re.I) else None,
                # Do step with no quest that names a boss: done when it dies
                "kill": kill_targets(s["text"]) if s["k"] == "C" and not refs else None,
                "en": display(s["text"], ref_titles),
                "it": display(it_by_id[s["id"]]["text"], ref_titles) if s["id"] in it_by_id else None,
            }
            if s["k"] != "N" and s["id"] not in it_by_id:
                problems.append("no Italian text for %s" % s["id"])
            steps_out.append(step)

        # Notes (N:) go inside the step they follow (or the next one, at the start of a section);
        # the addon shows them in a pop-up from an "i" marker on that step's row. A note with a
        # class filter goes to the closest step before it that the same class sees (a step of
        # another class would hide it), and keeps its own filter in notes.f (false = none).
        def compatible(note_f, step_f):
            for k in ("class", "race"):
                a, b = (note_f or {}).get(k), (step_f or {}).get(k)
                if a and b and not set(a.split(",")) & set(b.split(",")):
                    return False
            return True

        def add_note(owner, st):
            notes = owner.setdefault("notes", {"en": [], "it": [], "f": []})
            notes["en"].append(st["en"])
            notes["it"].append(st.get("it") or st["en"])
            notes["f"].append(st.get("f") or False)

        merged, pending = [], []
        for st in steps_out:
            if st["k"] == "N":
                owner = None
                for prev in reversed(merged):
                    if prev["sec"] != st["sec"]:
                        break
                    if compatible(st.get("f"), prev.get("f")):
                        owner = prev
                        break
                if owner is not None:
                    add_note(owner, st)
                else:
                    pending.append(st)
                continue
            for n in [n for n in pending if compatible(n.get("f"), st.get("f"))]:
                add_note(st, n)
                pending.remove(n)
            merged.append(st)
        for n in pending:
            owner = next((m for m in reversed(merged) if compatible(n.get("f"), m.get("f"))), merged[-1] if merged else None)
            if owner is not None:
                add_note(owner, n)
        for st in merged:
            notes = st.get("notes")
            if notes and not any(notes["f"]):
                del notes["f"]
        steps_out = merged

        title = meta["title"]
        title = dict(title) if isinstance(title, dict) else {"en": title, "it": title}
        title.setdefault("it", title["en"])
        chapters_out[cid] = {
            "title": title,
            "zone": zone,
            "levels": meta.get("levels", ""),
            "provisional": bool(meta.get("provisional")) or None,
            "sections": {"en": sections_en, "it": sections_it if len(sections_it) == len(sections_en) else sections_en},
            "steps": steps_out,
            "prep": True if is_prep else None,
        }
        (prep_out if is_prep else route_out).append(cid)

    routes_out = {name: [c for c in lst if c in chapters_out and c in route_out] for name, lst in routes_all.items()}

    # Names the game may give as the bind location: the village or the inn itself.
    BIND_ALIASES = [["Thelsamar", "Stoutlager Inn"], ["Kharanos", "Thunderbrew Distillery"],
                    ["Menethil Harbor", "Deepwater Tavern"], ["Sentinel Hill", "Sentinel Hill Inn"],
                    ["Booty Bay", "The Salty Sailor Tavern"], ["Theramore", "Theramore Isle", "Foothold Citadel"]]

    # "H: set your hearthstone ..." -> the place of the next "H: hearth to X" (before another set),
    # along each route and each prep guide
    sequences = [[st for cid in lst for st in chapters_out[cid]["steps"]] for lst in routes_out.values()]
    sequences += [chapters_out[cid]["steps"] for cid in prep_out]
    all_steps = [st for cid in route_out + prep_out for st in chapters_out[cid]["steps"]]
    bound = set()
    for seq in sequences:
        for i, st in enumerate(seq):
            if st["k"] != "H" or "set" not in raw_text.get(st["id"], "").lower() or st["id"] in bound:
                continue
            bound.add(st["id"])
            st["set"] = True
            for nxt in seq[i + 1:]:
                if nxt["k"] != "H":
                    continue
                t = raw_text.get(nxt["id"], "")
                if "set" in t.lower():
                    break
                dest = hearth_dest(t)
                if dest:
                    st["bind"] = dest
                    break
            if not st.get("bind"):
                m = re.search(r"\bin the ([A-Z][\w' ]+)", BOLD_RE.sub(r"\1", raw_text.get(st["id"], "")))
                if m:
                    st["bind"] = m.group(1).strip()
            names = [st["bind"]] if st.get("bind") else []
            for group in BIND_ALIASES:
                if st.get("bind") in group:
                    names = [st["bind"]] + [n for n in group if n != st["bind"]]
            if names:
                st["bind"] = names

    for key, q in quests.items():
        if key in known_ids:
            q["id"] = int(known_ids[key])

    report = []
    if args.questie:
        qdb = Questie(args.questie)
        kc = {k: sorted(v) for k, v in key_classes.items() if v}
        kr = {k: set(v) for k, v in key_races.items() if v}
        # the route, then each prep guide on its own: same-title chains restart in every guide
        for grp in ["main"] + prep_out:
            sub = {k: q for k, q in quests.items() if key_group.get(k, "main") == grp}
            lines_r = match_quests(qdb, sub, key_steps, zone_maps, kc, kr)
            report += [l if grp == "main" else l.replace("  ", "  [%s] " % grp, 1) for l in lines_r]
        if args.report:
            Path(args.report).write_text("\n".join(report) + "\n", encoding="utf-8")
        # "G: go to Howin Kindfeather @(49.4,42.1)": the destination is an NPC, not a place the
        # game names as a zone: done on arrival at the coordinates (or the next step's NPC) instead
        npc_names = {norm_name(n.get("name")) for n in qdb.npcs.values() if n.get("name")}
        zone_names = {norm_name(z) for z in zone_maps}
        for st in all_steps:
            d = st.get("dest")
            if st["k"] == "G" and d and norm_name(d) in npc_names and norm_name(d) not in zone_names:
                st["dest"] = None

    # race -> quest ID, on a key whose steps stand for race-split instances with other IDs
    for key, sibs in race_siblings.items():
        by_race = {}
        for k in sorted(sibs) + [key]:
            if quests.get(k, {}).get("id"):
                for r in sorted(key_races.get(k) or ()):
                    by_race[r] = quests[k]["id"]
        if len(set(by_race.values()) | {quests[key].get("id")}) > 1:
            quests[key]["r"] = by_race

    # A prep guide's quest that the route also has (same quest ID, or the same title when neither
    # has an ID yet) uses the route's key: one quest, one state, checked in both places.
    main_by_id, main_by_title = {}, {}
    for key, q in quests.items():
        if key_group.get(key, "main") != "main":
            continue
        if q.get("id"):
            main_by_id.setdefault(q["id"], key)
        else:
            main_by_title.setdefault(norm_name(q.get("title")), []).append(key)
    alias = {}
    for key, q in quests.items():
        if key_group.get(key, "main") == "main":
            continue
        if q.get("id") and q["id"] in main_by_id:
            alias[key] = main_by_id[q["id"]]
        elif not q.get("id") and len(main_by_title.get(norm_name(q.get("title")), [])) == 1:
            alias[key] = main_by_title[norm_name(q["title"])][0]
    for cid in prep_out:
        for st in chapters_out[cid]["steps"]:
            if st.get("q"):
                st["q"] = [alias.get(k, k) for k in st["q"]]
    used_keys = {k for cid in route_out + prep_out for st in chapters_out[cid]["steps"] for k in (st.get("q") or [])}
    for key in list(quests):
        if key in alias and key not in used_keys:
            del quests[key]

    # A quest whose objectives the guide splits over several Do steps ("4 Kobold Diggers" here,
    # "6 Riverpaw Miners" there): each of those steps remembers the objectives it names, so it
    # checks off, and points, on those alone. Quests with a single Do step keep the whole quest.
    def stems(text):
        out = set()
        for w in re.findall(r"[a-z][a-z']*", text.lower()):
            if w.endswith("ies") and len(w) > 4:
                w = w[:-3] + "y"
            elif w.endswith("es") and w[:-2].endswith(("sh", "ch", "x", "ss")):
                w = w[:-2]
            elif w.endswith("s") and not w.endswith("ss") and len(w) > 3:
                w = w[:-1]
            out.add(w)
        return out

    do_steps = {}
    for cid in route_out + prep_out:
        grp = cid if cid in prep_out else "main"
        for st in chapters_out[cid]["steps"]:
            if st["k"] == "C" and st.get("q"):
                for key in st["q"]:
                    do_steps.setdefault((grp, key), []).append(st)
    for (grp, key), sts in do_steps.items():
        names = quests.get(key, {}).get("on")
        if not names or len(sts) < 2:
            continue
        lasts = [stems(n.split()[-1]) for n in names]
        for st in sts:
            text = stems(BOLD_RE.sub(r"\1", raw_text.get(st["id"], "")).replace(quests[key]["title"], ""))
            hit = []
            for n, name in enumerate(names, 1):
                words = stems(name)
                last = lasts[n - 1]
                unique_last = sum(1 for l in lasts if l == last) == 1
                if words <= text or (unique_last and last <= text):
                    hit.append(n)
            # "Black Ravagers" also covers "Young Black Ravager": a name inside another one counts for both
            for n, name in enumerate(names, 1):
                if n not in hit and any(stems(names[h - 1]) < stems(name) for h in hit):
                    hit.append(n)
            hit.sort()
            if hit and len(hit) < len(names):
                st.setdefault("obj", {})[key] = hit

    # Coordinates written in a Do step of a quest with several objectives: which objectives have
    # spawns around each of them (bit mask in the 4th field, step.ck = the quest). Once those
    # objectives are done the arrow leaves the written spot for the spawns of what is left.
    NEAR = 3.0
    for cid in route_out + prep_out:
        for st in chapters_out[cid]["steps"]:
            if st["k"] != "C" or not st.get("q") or not st.get("c"):
                continue
            key = next((k for k in st["q"] if quests.get(k, {}).get("_opts")), None)
            if not key:
                continue
            opts = quests[key]["_opts"]
            any_mask = False
            for c in st["c"]:
                m = zone_maps.get(c[2])
                mask = 0
                for n, pts in enumerate(opts, 1):
                    if any(p[2] == m and (p[0] - c[0]) ** 2 + (p[1] - c[1]) ** 2 <= NEAR * NEAR for p in pts):
                        mask |= 1 << (n - 1)
                c.append(mask)
                any_mask = any_mask or mask
            st["ck"] = key
    for q in quests.values():
        q.pop("_opts", None)

    lines = [
        "-- Generated by build_addon_data.py from the leveling-guide site. Do not edit by hand.",
        "local _, ns = ...",
        "ns.Data = {",
        "  version = %s," % lua_str(route.get("version", "")),
        # the default route; the addon switches to the character's (Data.routes / Data.raceRoute)
        "  route = %s," % lua_val(routes_out[main_route]),
        "  routes = %s," % lua_val(routes_out),
        "  mainRoute = %s," % lua_str(main_route),
        "  raceRoute = %s," % lua_val(race_route),
        "  prep = %s," % lua_val(prep_out),
        "  overview = %s," % lua_val({"en": ov_pages, "it": ov_pages_it or None}),
        "  talents = %s," % lua_val(ov_talents),
        "  talentsIt = %s," % lua_val(talents_it),
        "  questXP = %s," % lua_val(dict(sorted(quest_xp.items()))),
        "  classes = %s," % lua_val(GUIDE_CLASSES),
        "  races = %s," % lua_val(CLASS_RACES),
        "  raceNames = %s," % lua_val({r: m.get("name") or r for r, m in route.get("races", {}).items()}),
        "  zoneMaps = %s," % lua_val({k: v for k, v in sorted(zone_maps.items()) if v}),
        "  quests = {",
    ]
    for key, q in quests.items():
        lines.append("    [%s] = %s," % (lua_str(key), lua_val(q)))
    lines.append("  },")
    lines.append("  chapters = {")
    for cid in route_out + prep_out:
        ch = chapters_out[cid]
        steps = ch.pop("steps")
        lines.append("    [%s] = {" % lua_str(cid))
        for k, v in ch.items():
            if v is not None:
                lines.append("      %s = %s," % (k, lua_val(v)))
        lines.append("      steps = {")
        for st in steps:
            lines.append("        %s," % lua_val(st))
        lines.append("      },")
        lines.append("    },")
    lines.append("  },")
    lines.append("}")
    out.write_text("\n".join(lines) + "\n", encoding="utf-8")

    print("chapters:", len(route_out), "prep guides:", len(prep_out), "quests:", len(quests),
          "with id:", sum(1 for q in quests.values() if q.get("id")),
          "ambiguous:", sum(1 for q in quests.values() if q.get("src") == "db?"),
          "not found:", sum(1 for line in report if line.startswith("NOT FOUND")))
    print("routes:", {n: len(l) for n, l in routes_out.items()})
    for p in problems:
        print("WARN", p)


if __name__ == "__main__":
    main()
