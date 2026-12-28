#!/usr/bin/env python3
"""Build Stepwise/Data.lua, the addon's data, from the leveling guide in guide/ (YAML, see
guide/README.md) and QuestieDB's Forever data.

Usage: build_addon_data.py <guide_dir> <out_lua> [--ids quest_ids.json] [--questie questie.json]
                             [--zones areaIdToUiMapId.lua] [--overrides overrides.json]
                             [--report report.txt]

--questie: JSON made by questie_export.lua from QuestieDB (Forever). Gives quest IDs, quest
givers, turn-in NPCs and objective spawns, baked into Data.lua.

quest_ids.json (optional) maps quest keys to quest IDs:
  {"dm004:coldridge-valley-mail-delivery": 12345, ...}
A quest key is "<step id of the first step naming the quest instance>:<slug of the English title>".

Step location (dungeon prep guides): a step's loc is in (inside the instance), out (outside) or
both (either: mobs inside and around the entrance). Data.lua gets it as step.loc.

Routes: route.yaml has one route per starting zone (ironforge, teldrassil, zephras...) and says
which route each race follows. Every chapter is built once; Data.routes lists each route's
chapters and Data.raceRoute the route of each race. Chapters only some routes have (the
starting zones) are built side by side: a quest instance opened in one of them doesn't leak
into another.
"""
import argparse
import json
import math
import re
import sys
from collections import Counter
from pathlib import Path

import yaml

# Do steps are written "D" in the guide; Data.lua keeps the kind "C".
KIND_ALIAS = {"D": "C"}
STEP_KINDS = {"A", "T", "D", "G", "H", "TR", "S", "N"}
# the guide's languages: English, then the translations
LANGS = ("en", "it", "de", "fr")
TRANSLATIONS = LANGS[1:]
LANG_NAMES = {"it": "Italian", "de": "German", "fr": "French"}
STEP_KEYS = {"id", "k", "class", "race", "faction", "loc", *LANGS}
FACTIONS = ("alliance", "horde")
# faction -> its races in route.yaml, set by main(): a faction filter is a race filter on them
FACTION_RACES = {}
COORD_RE = re.compile(r"@\((\d{1,2}(?:\.\d+)?),\s*(\d{1,2}(?:\.\d+)?)(?:\|([^)]+))?\)")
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


def lang_text(v, lang):
    """A text of the guide: one string for every language, or {en: ..., it: ..., de: ...}."""
    if isinstance(v, dict):
        return v.get(lang) or v.get("en") or ""
    return v if v is not None else ""


def load_yaml(path):
    return yaml.safe_load(path.read_text(encoding="utf-8"))


def filter_value(v):
    """class: [priest, rogue] (or "priest,rogue") -> "priest,rogue", as the step filters keep it."""
    if v is None:
        return None
    vals = v if isinstance(v, list) else str(v).split(",")
    vals = [str(x).strip().lower() for x in vals if str(x).strip()]
    return ",".join(vals) or None


def load_chapter(path, problems):
    """guide/chapters/<id>.yaml or guide/dungeons/<id>.yaml -> (doc, section titles by language,
    steps by language). A step: {id, k, text, filters, loc, coords, sec}; a note (N) takes the id
    "<id of the step before>.n<count>"."""
    doc = load_yaml(path) or {}
    name = path.stem
    sections = {lang: [] for lang in LANGS}
    steps = {lang: [] for lang in LANGS}
    last_id, note_n, seen = None, 0, set()
    for n, sec in enumerate(doc.get("sections") or [], 1):
        for lang in LANGS:
            sections[lang].append(lang_text(sec.get("title"), lang))
        for st in sec.get("steps") or []:
            where = "%s: %s" % (name, st.get("id") or "a note after %s" % (last_id or "the start"))
            extra = set(st) - STEP_KEYS
            if extra:
                problems.append("%s: unknown keys %s" % (where, ", ".join(sorted(extra))))
            kind = st.get("k")
            if kind not in STEP_KINDS:
                problems.append("%s: unknown kind %r" % (where, kind))
                continue
            kind = KIND_ALIAS.get(kind, kind)
            filters = {f: filter_value(st.get(f)) for f in ("class", "race") if filter_value(st.get(f))}
            fac = filter_value(st.get("faction"))
            if fac:
                if fac not in FACTIONS:
                    problems.append("%s: faction %r isn't alliance or horde" % (where, fac))
                else:
                    races = FACTION_RACES.get(fac, [])
                    if filters.get("race"):
                        races = [r for r in filters["race"].split(",") if r in races]
                    if races:
                        filters["race"] = ",".join(races)
                    else:
                        problems.append("%s: no race of the %s fits the step" % (where, fac))
            loc = st.get("loc")
            if loc is not None and loc not in LOC_VALUES:
                problems.append("%s: loc %r isn't in, out or both" % (where, loc))
                loc = None
            sid = st.get("id")
            if kind == "N" or not sid:
                note_n += 1
                sid = "%s.n%d" % (last_id or name, note_n)
            else:
                if sid in seen:
                    problems.append("%s: the id is used twice" % where)
                seen.add(sid)
                last_id = sid
                note_n = 0
            texts = {lang: (st.get(lang) or "").strip() for lang in LANGS}
            if not texts["en"]:
                problems.append("%s: no English text" % where)
                continue
            coords = {lang: [(float(a), float(b), z) for a, b, z in COORD_RE.findall(t)] for lang, t in texts.items()}
            for lang in TRANSLATIONS:
                if texts[lang] and [c[:2] for c in coords[lang]] != [c[:2] for c in coords["en"]]:
                    problems.append("%s: the %s text has other coordinates than the English one" % (where, LANG_NAMES[lang]))
            for lang, t in texts.items():
                if t:
                    steps[lang].append({"id": sid, "k": kind, "text": t, "filters": filters, "loc": loc,
                                        "coords": coords[lang], "sec": n})
    return doc, sections, steps


# ---------------------------------------------------------------------------
# Overview: the guide's reading page, for the addon's Overview mode
# ---------------------------------------------------------------------------

LEVELS_RE = re.compile(r"^\s*(\d+)(?:\s*[–-]\s*(\d+))?\s*$")
RANK_RE = re.compile(r"\s*(?:(\d+)/(\d+)|×\s*(\d+))")


def ov_inline(text, plain=False):
    """A text of the overview to WoW text: bold in gold, no links, italics or code."""
    t = LINK_RE.sub(r"\1", text)
    t = t.replace("|", "/").replace("→", "->").replace("↔", "<->").replace("`", "")
    t = BOLD_RE.sub(r"\1" if plain else r"|cffffd100\1|r", t)
    t = ITALIC_RE.sub(r"\1", t)
    return re.sub(r"\s{2,}", " ", t).strip()


def ov_levels(cell):
    """'20–21, 23' -> [20, 21, 23]; None when the cell isn't a level list."""
    out = []
    for part in cell.split(","):
        m = LEVELS_RE.match(part)
        if not m:
            return None
        a = int(m.group(1))
        b = int(m.group(2) or a)
        out.extend(range(a, b + 1))
    return out or None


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


def load_overview(path, problems):
    """guide/overview.yaml -> (pages for the addon, talent plans by class), both by language.
    General pages first, then each class's pages; the addon shows the character's class pages
    first (talents on top), then the racials, then the rest. Lines keep their filters (a page's,
    a block's, a list item's or a table row's class and race), and a table row starting with
    levels carries them (lv)."""
    doc = load_yaml(path) or {}
    out = {lang: [] for lang in LANGS}
    talents = {lang: {} for lang in LANGS}

    def page_filters(o, base=None):
        f = dict(base or {})
        for k in ("class", "race"):
            v = filter_value(o.get(k))
            if v:
                f[k] = v
        return f

    def render(page, cls, lang):
        title_en = ov_inline(lang_text(page.get("title"), "en"), plain=True)
        pf = page_filters(page, {"class": cls} if cls else None)
        p = {"id": slug(title_en), "title": ov_inline(lang_text(page.get("title"), lang), plain=True), "lines": []}
        if pf:
            p["f"] = pf
        lines = p["lines"]

        def add(text, f=None, lv=None):
            line = {"en": text}
            f = {k: v for k, v in (f or {}).items() if pf.get(k) != v}
            if f:
                line["f"] = f
            if lv:
                line["lv"] = [min(lv), max(lv)]
            lines.append(line)

        for blk in page.get("blocks") or []:
            if lines and lines[-1]["en"]:
                add("")                         # a blank line between blocks
            bf = page_filters(blk, pf)
            if "text" in blk:
                add(ov_inline(lang_text(blk["text"], lang)), bf)
            elif "quote" in blk:
                add("|cff999999%s|r" % ov_inline(lang_text(blk["quote"], lang), plain=True), bf)
            elif "heading" in blk:
                add("|cffffd100%s|r" % ov_inline(lang_text(blk["heading"], lang), plain=True), bf)
            elif "list" in blk:
                for item in blk["list"] or []:
                    t = item.get("text") if "text" in item else item
                    add("• " + ov_inline(lang_text(t, lang)), page_filters(item, bf))
            elif "table" in blk:
                tbl = blk["table"] or {}
                head = [lang_text(h, lang) for h in tbl.get("head") or []]
                rows = [(r, {}) if isinstance(r, list) else (r.get("cells") or [], r) for r in tbl.get("rows") or []]
                rows = [([str(lang_text(c, lang)) for c in cells], page_filters(r, bf)) for cells, r in rows]
                if tbl.get("talents"):
                    if not cls:
                        problems.append("overview %s: a talents table outside a class" % title_en)
                    else:
                        talents[lang][cls] = talent_plan([c for c, _ in rows], problems if lang == "en" else [], cls)
                if not head or not rows:
                    continue
                add("|cff999999%s|r" % " · ".join(ov_inline(h, plain=True) for h in head))
                for cells, f in rows:
                    rest = [ov_inline(c) for c in cells[1:]]
                    rest = [c for c in rest if c and c not in ("—", "-")]
                    add("|cffffd100%s|r  %s" % (ov_inline(cells[0], plain=True), " · ".join(rest)), f, ov_levels(cells[0]))
                add("")
            else:
                problems.append("overview %s: a block that is no text, quote, heading, list or table" % title_en)
        while lines and not lines[-1]["en"]:
            lines.pop()
        return p

    for lang in LANGS:
        pages = [(render(pg, None, lang), None) for pg in doc.get("pages") or []]
        # the Help tab's pages: how the addon works
        for pg in doc.get("help") or []:
            hp = render(pg, None, lang)
            hp["help"] = True
            pages.append((hp, None))
        for cls, cpages in (doc.get("classes") or {}).items():
            pages += [(render(pg, cls, lang), cls) for pg in cpages or []]
        # a class's "Spec: ..." goes on top of its talents page
        for p, cls in list(pages):
            if cls and p["id"].startswith("spec"):
                tal = next((q for q, c in pages if c == cls and q["id"] == "leveling-talents"), None)
                if tal:
                    tal["lines"][:0] = [{"en": "|cffffd100%s|r" % p["title"]}] + p["lines"] + [{"en": ""}]
                    pages.remove((p, cls))
        # the character's own pages first: talents, then the rest of the class notes, racials, the guide
        order = {id(p): (0 if cls else 1 if p["id"] == "racials" else 3 if p.get("help") else 2,
                         0 if p["id"] == "leveling-talents" else 1, i)
                 for i, (p, cls) in enumerate(pages)}
        out[lang] = sorted((p for p, _ in pages if p["lines"]), key=lambda p: order[id(p)])
    return out, talents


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

# requiredRaces bits; Forever's Skyborne are bit 32 (Alliance, race 95) and 33 (Horde Windshaper, 96)
RACE_BITS = {"human": 1, "orc": 2, "dwarf": 4, "nightelf": 8, "scourge": 16, "undead": 16,
             "tauren": 32, "gnome": 64, "troll": 128, "skyborne": 4294967296, "windshaper": 8589934592}
# requiredClasses bits (classic): the guide's classes, from route.yaml
CLASS_BITS = {"warrior": 1, "paladin": 2, "hunter": 4, "rogue": 8, "priest": 16, "shaman": 64,
              "mage": 128, "warlock": 256, "druid": 1024}
GUIDE_CLASSES = ["priest"]   # replaced by the classes route.yaml lists for the races
CLASS_RACES = {"priest": ["gnome"]}  # class -> races the guide is written for (route.yaml races)
MAX_OBJECTIVE_POINTS = None  # keep every spawn: the addon picks the nearest ones in game
MAX_NPC_POINTS = 3


def class_trainers(qdb):
    """class -> {"ids": every trainer of the class, "spots": [(npc, x, y, uiMap, name)] of those
    with a spawn}. A mage's portal trainers teach the teleports and portals."""
    out = {}
    for nid, e in qdb.npcs.items():
        sub = (e.get("subName") or "").strip()
        m = re.fullmatch(r"(\w+) Trainer", sub)
        cls = m and m.group(1).lower()
        if sub.startswith("Portal") and sub.endswith("Trainer"):
            cls = "mage"
        if cls not in GUIDE_CLASSES:
            continue
        t = out.setdefault(cls, {"ids": set(), "spots": []})
        t["ids"].add(nid)
        for x, y, ui in qdb.points(e.get("spawns")):
            t["spots"].append((nid, x, y, ui, e.get("name") or ""))
    return out


def place_trainers(chapters_out, cids, trainers, zone_maps):
    """st.tc on each Train step: {class: [x, y, zone, npc]}, the trainer the step means."""
    zone_of = {}
    for name, ui in sorted(zone_maps.items(), key=lambda kv: -len(kv[0])):
        if ui:
            zone_of.setdefault(ui, name)
    plain = lambda t: re.sub(r"\|c[0-9a-fA-F]{8}|\|r", "", t or "")
    # a place by its name ("the Cathedral of Light"): the zone of the steps that name it with a spot
    PLACE_RE = re.compile(r"\b(?:in|on|at) the ((?:[A-Z][\w']+)(?: (?:of|the|[A-Z][\w']+))*)")
    place_zones = {}
    for cid in cids:
        for st in chapters_out[cid]["steps"]:
            c = st.get("c")
            if c and zone_maps.get(c[0][2]):
                for m in PLACE_RE.finditer(plain(st.get("en"))):
                    place_zones.setdefault(m.group(1), Counter())[zone_maps[c[0][2]]] += 1
    for cid in cids:
        steps = chapters_out[cid]["steps"]
        for i, st in enumerate(steps):
            if st["k"] != "TR":
                continue
            text = plain(st.get("en"))
            classes = (st.get("f") or {}).get("class")
            classes = classes.split(",") if classes else GUIDE_CLASSES
            # where the step is: its written spot, else the nearest step with one (back first)
            anchor = None
            for j in [i] + list(range(i - 1, -1, -1)) + list(range(i + 1, len(steps))):
                c, dest = steps[j].get("c"), steps[j].get("dest")
                if j < i and steps[j]["k"] in ("G", "H") and zone_maps.get(dest):
                    anchor = (None, None, zone_maps[dest])     # "fly from Southshore to Ironforge"
                    break
                if c and zone_maps.get(c[0][2]):
                    anchor = (c[0][0], c[0][1], zone_maps[c[0][2]])
                    break
            # a city named in the text ("from your class trainer in Thunder Bluff")
            named_zone = None
            for name, ui in zone_maps.items():
                if ui and re.search(r"\bin (the )?%s\b" % re.escape(name), text):
                    if not named_zone or len(name) > len(named_zone[0]):
                        named_zone = (name, ui)
            if not named_zone:
                for m in PLACE_RE.finditer(text):
                    z = place_zones.get(m.group(1))
                    if z:
                        named_zone = (m.group(1), z.most_common(1)[0][0])
                        break
            tc = {}
            for cls in classes:
                spots = (trainers.get(cls) or {}).get("spots") or []
                if not spots:
                    continue
                # the trainer the text names, nearest the step
                pick = [sp for sp in spots if len(sp[4]) > 3 and sp[4] in text]
                if not pick and st.get("c"):
                    # a written spot: the class's trainer standing there
                    x, y, ui = st["c"][0][0], st["c"][0][1], zone_maps.get(st["c"][0][2])
                    pick = [sp for sp in spots if sp[3] == ui and (sp[1] - x) ** 2 + (sp[2] - y) ** 2 <= 16]
                if not pick and named_zone:
                    pick = [sp for sp in spots if sp[3] == named_zone[1]]
                    if not pick:
                        continue    # the class has no trainer in the city the step names
                if not pick and anchor and not st.get("c"):
                    pick = [sp for sp in spots if sp[3] == anchor[2]]
                if not pick:
                    continue
                if anchor and anchor[0] is not None:
                    pick.sort(key=lambda sp: (sp[3] != anchor[2], (sp[1] - anchor[0]) ** 2 + (sp[2] - anchor[1]) ** 2))
                nid, x, y, ui, _ = pick[0]
                if zone_of.get(ui):
                    tc[cls] = [x, y, zone_of[ui], nid]
            st["tc"] = tc or None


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


def area_ids_from_lua(path):
    """Zone and subzone name -> area IDs, from the same comments ("[271] = 1424, -- Southshore -> ...")."""
    names = {}
    if not path or not Path(path).exists():
        return names
    for line in Path(path).read_text(encoding="utf-8").splitlines():
        m = re.match(r"\s*\[(\d+)\]\s*=\s*(\d+),\s*--\s*(.+)$", line)
        if m and int(m.group(2)) and "Referenced" not in m.group(3) and "Synthetic" not in m.group(3):
            names.setdefault(m.group(3).split("->")[0].strip(), []).append(int(m.group(1)))
    return names


def place_areas(name, area_ids):
    """Area IDs of a place the guide names: the same name, else the shortest that starts with it
    ("Grom'gol" -> Grom'gol Base Camp). The addon asks the game for their names in its language."""
    p = place_norm(name)
    if len(p) < 4:
        return None
    exact = [i for n, ids in area_ids.items() if place_norm(n) == p for i in ids]
    if exact:
        return sorted(exact)
    pre = [(len(place_norm(n)), ids) for n, ids in area_ids.items()
           if place_norm(n).startswith(p) or p.startswith(place_norm(n))]
    if not pre:
        return None
    best = min(l for l, _ in pre)
    return sorted(i for l, ids in pre if l == best for i in ids)


def place_norm(s):
    return norm_name(re.sub(r"^the\s+", "", (s or "").strip(), flags=re.I))


# a clause that boards a flight, boat, zeppelin, tram or portal
TRANSPORT_RE = re.compile(r"^(?:then\s+)?(?:fl(?:y|ies)\b|(?:take\s+)?(?:[\w']+\s+){0,3}flight\s+to\b"
                          r"|(?:take\s+)?the\s+(?:[\w']+\s+)?(?:boat|zeppelin|tram|portal|skycutter)\b(?!\s+(?:is|lands)\b)"
                          r"|boat\b|portal\s+(?:up|down|back)\b)", re.I)
# a clause that moves on by other means: coordinates after it are where that leg ends
MOVE_RE = re.compile(r"^(?:then\s+)?(?:ride|go|walk|run|get\s+off|follow|head|swim|cross|climb|enter|step|into|out|up|down"
                     r"|through|north|south|east|west|back|past|along)\b", re.I)
TRAVEL_TO_RE = re.compile(r"\bto\s+(?:the\s+)?([A-Z][\w']*(?:\s+(?:of\s+)?[A-Z][\w']*)*)")
CLAUSE_SPLIT_RE = re.compile(r"[,;:]\s+|\s+and\s+|\s+then\s+")


def travel_steps(all_steps, raw_text, area_ids):
    """Go steps whose coordinates are where you board a flight, boat, zeppelin, tram or portal
    (st.dep): done on arrival at the last stop the sentence names that the game knows as a zone or
    subzone, else at the next step's place, never at the coordinates. Coordinates that come after
    a leg on foot ("take the zeppelin, then get off at the tower @") are where the step ends."""
    def is_place(name):
        return bool(place_areas(name, area_ids))

    for st in all_steps:
        text = re.sub(r"\*\*?([^*]+)\*\*?", r"\1", raw_text.get(st["id"], ""))
        at = text.find("@(")
        if st["k"] != "G" or not st.get("c") or at < 0:
            continue
        start = max([m.end() for m in re.finditer(r"[.?](?:\s|$)", text[:at])] or [0])
        end = re.search(r"[.?](?:\s|$)", text[at:])
        sentence = text[start:at + end.start()] if end else text[start:]
        clauses = [c.strip() for c in CLAUSE_SPLIT_RE.split(COORD_RE.sub("@", sentence))]
        here = next(i for i, c in enumerate(clauses) if "@" in c)
        rides = [i for i, c in enumerate(clauses) if TRANSPORT_RE.match(c)]
        if not rides or (rides[-1] < here and any(MOVE_RE.match(c) for c in clauses[rides[-1] + 1:here + 1])):
            continue
        # each ride's "to X", and "get off at X" after a ride
        legs = [TRAVEL_TO_RE.search(clauses[i]) for i in rides]
        legs += [re.match(r"get\s+off\s+(?:at|in)\s+(?:the\s+)?([A-Z][\w']*(?:\s+[A-Z][\w']*)*)", c)
                 for i, c in enumerate(clauses) if i > rides[0]]
        stops = [m.group(1) for m in sorted((m for m in legs if m), key=lambda m: clauses.index(m.string))
                 if is_place(m.group(1))]
        dest = stops[-1] if stops else st.get("dest")
        st["dest"], st["dep"] = dest if dest and is_place(dest) else None, True
    for st in all_steps:
        if st.get("dest"):
            st["da"] = place_areas(st["dest"], area_ids)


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

    def npc_ids(self, groups):
        """The NPCs of a startedBy / finishedBy group, without objects and items."""
        ids = as_list(groups, 3)[0]
        ids = ids if isinstance(ids, list) else []
        return [int(i) for i in ids if isinstance(i, (int, float)) and int(i) in self.npcs][:MAX_TARGETS]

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

    def objective_targets(self, q, zone_pref=None):
        """[[NPC IDs]] to target for each objective, in objective_list order: the mob to kill, or
        the mobs that drop the item. An object can't be targeted: its list is empty."""
        obj = as_list(q.get("objectives"), 6)
        out = []

        def ids_of(group):
            return [o[0] for o in as_list(group, 0) if isinstance(o, list) and o]

        for gi in (0, 1, 2):
            for i in (ids_of(obj[gi]) if obj[gi] else []):
                if not isinstance(i, (int, float)):
                    continue
                if gi == 0:
                    out.append([int(i)] if int(i) in self.npcs else [])
                elif gi == 1:
                    out.append([])
                else:
                    out.append(self.droppers(int(i), zone_pref))
        if obj[4]:
            for kc in as_list(obj[4], 0):
                if isinstance(kc, list) and kc and isinstance(kc[0], list):
                    ids = [int(x) for x in kc[0] if isinstance(x, (int, float)) and int(x) in self.npcs]
                    out.append(ids[:MAX_TARGETS])
        return out

    def droppers(self, item, zone_pref=None):
        """The mobs that drop an item, those of the quest's zone first, most spawns first."""
        it = self.items.get(item) or {}
        ranked = []
        for n in it.get("npcDrops") or []:
            if not isinstance(n, (int, float)) or int(n) not in self.npcs:
                continue
            pts = self.points(self.npcs[int(n)].get("spawns"))
            if not pts:
                continue
            here = sum(1 for p in pts if p[2] == zone_pref)
            ranked.append((here, len(pts), int(n)))
        if any(r[0] for r in ranked):
            ranked = [r for r in ranked if r[0]]
        ranked.sort(key=lambda r: (-r[0], -r[1], r[2]))
        return [r[2] for r in ranked[:MAX_TARGETS]]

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


# the most mobs one objective's target button tries: a common drop has dozens
MAX_TARGETS = 5


def npc_name_lookup(folder):
    """{locale: {NPC ID: name}} from QuestieDB's l10n lookupNpcs files (and their traces), for the
    clients whose names differ from English: the target button needs the name the client shows."""
    out = {}
    folder = Path(folder)
    for loc, lang in (("deDE", "de"), ("frFR", "fr")):
        names = {}
        for f in (folder / "lookupNpcs" / ("%s.lua" % loc), folder / "traces" / "lookupNpcs" / ("%s.lua" % loc)):
            if not f.exists():
                continue
            for m in re.finditer(r'^\[(\d+)\] = \{"((?:[^"\\]|\\.)*)"', f.read_text(encoding="utf-8"), re.M):
                names[int(m.group(1))] = re.sub(r"\\(.)", r"\1", m.group(2))
        out[lang] = names
    return out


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

    def shared(a, b):
        """Whether two keys can be the same character's: their races overlap."""
        ra, rb = (key_races or {}).get(a), (key_races or {}).get(b)
        return not ra or not rb or bool(set(ra) & set(rb))

    for key, q in quests.items():
        steps = key_steps.get(key, [])
        kc = (key_classes or {}).get(key)
        kr = (key_races or {}).get(key)
        # the same title in another race's starting zone is another chain
        mine = {qid for qid, k in used.items() if shared(k, key)}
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
            earlier = [quests[s].get("qid") for s in siblings[:siblings.index(key)]
                       if quests[s].get("qid") and shared(s, key)]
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
                if i in mine:
                    s -= 6
                # same title, different chains ("Return to Chillwind Camp" after each cauldron):
                # the one whose prerequisite the route has already met
                if len(cands) > 1 and pre & mine:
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
        # the mobs to target for each objective (the target button of a Do step)
        tg = qdb.objective_targets(qq, zone_pref)
        q["tg"] = tg if any(tg) else None
        # the item the quest giver hands over: if it has a "Use:" effect, a Do step shows a button for it
        q["si"] = qq.get("sourceItemId") or None
        # the NPCs that give and take the quest: a click on its Accept or Turn in step targets them
        q["gn"] = qdb.npc_ids(qq.get("startedBy")) or None
        q["fn"] = qdb.npc_ids(qq.get("finishedBy")) or None
        # an optional lead-in: the game stops offering it once you have the quest it leads to
        q["bc"] = qq.get("breadcrumbForQuestId") or None
    for q in quests.values():
        q.pop("qid", None)
    return report


GENERIC_WORDS = {"mountaineer", "captain", "chief", "engineer", "pilot", "senator", "foreman", "sergeant",
                 "deputy", "marshal", "father", "brother", "sister", "high", "priestess", "priest"}


def filters_meet(a, b):
    """Whether a character can see both steps: their class and race filters overlap."""
    for k in ("class", "race"):
        x, y = (a or {}).get(k), (b or {}).get(k)
        if x and y and not {s.strip() for s in x.split(",")} & {s.strip() for s in y.split(",")}:
            return False
    return True


def objects(groups):
    """The object IDs of a QuestieDB startedBy / finishedBy: {npcs, objects, items}."""
    return set((groups or [])[1] or []) if len(groups or []) > 1 else set()


def step_ids(q, f):
    """A quest's IDs for the races a step is for: race-split quests have one per race
    (To Valanaar: 92701 Alliance, 92579 Horde)."""
    by_race = q.get("r") or {}
    races = {r.strip() for r in ((f or {}).get("race") or "").split(",") if r.strip()}
    if not races:
        return {x for x in [q.get("id")] + list(by_race.values()) if x}
    out = {by_race[r] for r in races if r in by_race}
    if races - set(by_race) and q.get("id"):
        out.add(q["id"])
    return out


def plain_words(text):
    """Lowercase words between spaces, without the game's color codes, to look a title up."""
    t = re.sub(r"\|c[0-9a-fA-F]{8}|\|r", " ", text or "")
    return " %s " % " ".join(re.findall(r"[a-z0-9]+", t.lower()))


def missing_spots(chapters_out, cids, quests, zone_maps, spread_ok):
    """ERROR lines for Do steps with no coordinates whose mobs are at the previous Do step's spot
    and also far from it: the arrow would follow them over the whole map."""
    out = []
    for cid in cids:
        spot = None
        for st in chapters_out[cid]["steps"]:
            if st["k"] == "N":
                continue
            if st["k"] != "C":
                spot = None
                continue
            if st.get("c"):
                spot = st
                continue
            if not spot or not st.get("q") or st.get("loc") == "in" or st["id"] in spread_ok:
                continue
            for key in st["q"]:
                near = far = 0     # a single stray spawn doesn't count
                for p in quests.get(key, {}).get("o") or []:
                    d = min((max(abs(p[0] - c[0]), abs(p[1] - c[1])) for c in spot["c"] if zone_maps.get(c[2]) == p[2]), default=99)
                    near, far = near + (d <= 6), far + (d > 15)
                if near > 1 and far > 1:
                    out.append("%s: %s has no coordinates and its mobs are all over the map: write the spot (%s has %s,%s) "
                               "or list it in _spread_ok" % (st["id"], key, spot["id"], spot["c"][0][0], spot["c"][0][1]))
    return out


def prereq_order(qdb, chapters_out, routes, prep_cids, quests, allowed):
    """Accept steps offering a quest whose prerequisite the guide hasn't turned in by then.

    A prerequisite counts as turned in when a Turn in step before it in the chapter has it, or,
    for a chapter of the route, an earlier chapter of every route through it does. A prep guide
    starts from nothing: it can be opened at any time. A step, its notes or its section that names
    the prerequisite ("if you did For The Horde!") tells the player, and passes too."""
    found = {}

    def check(cid, before):
        ch = chapters_out[cid]
        steps = ch["steps"]
        ids = [sorted({x for k in st.get("q") or () for x in step_ids(quests.get(k, {}), st.get("f"))})
               for st in steps]
        for i, st in enumerate(steps):
            if st["k"] != "A" or st["id"] in allowed:
                continue
            sec = ch["sections"]["en"]
            told = plain_words(" ".join([st["en"]] + (st.get("notes") or {}).get("en", [])
                                        + [sec[st["sec"] - 1] if 0 < st["sec"] <= len(sec) else ""]))
            for qid in ids[i]:
                qq = qdb.quests.get(int(qid)) or {}
                single = [p for p in as_list(qq.get("preQuestSingle"), 0) if isinstance(p, (int, float))]
                group = [p for p in as_list(qq.get("preQuestGroup"), 0) if isinstance(p, (int, float))]

                def met(p):
                    pq = qdb.quests.get(int(p)) or {}
                    name = plain_words(pq.get("name"))
                    # the step's own title doesn't tell: "the next A Dark Threat Looms"
                    if p in before or (name.strip() and name != plain_words(qq.get("name")) and name in told):
                        return True
                    # turned in at the object that offers this quest (Bitter Rivals at the barrel):
                    # the steps before that take the player there are enough
                    if objects(pq.get("finishedBy")) & objects(qq.get("startedBy")) and any(p in ids[j] for j in range(i)):
                        return True
                    return any(steps[j]["k"] == "T" and p in ids[j] and filters_meet(st.get("f"), steps[j].get("f"))
                               for j in range(i))
                # all of preQuestGroup, one of preQuestSingle
                missing = [p for p in group if not met(p)]
                if single and not any(met(p) for p in single):
                    missing += single
                if missing:
                    def names(ps):
                        return ["%s (%d)" % ((qdb.quests.get(int(p)) or {}).get("name") or p, p) for p in ps]
                    parts = names(p for p in missing if p in group)
                    if any(p not in group for p in missing):
                        parts.append(" or ".join(names(p for p in missing if p not in group)))
                    found.setdefault((st["id"], qid), "%s: %s (%d) needs %s turned in first, and the guide doesn't do it before" % (
                        st["id"], qq.get("name") or qid, qid, " and ".join(parts)))
        return {q for st, qs in zip(steps, ids) if st["k"] == "T" for q in qs}

    for lst in routes.values():
        before = set()
        for cid in lst:
            before = before | check(cid, before)
    for cid in prep_cids:
        check(cid, set())
    return list(found.values())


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
    have (a starting zone) right after the chapter that comes before it in its own route, or
    first when it opens the route."""
    order = []
    for name in [main_route] + [n for n in routes_all if n != main_route]:
        prev = None
        for cid in routes_all[name]:
            if cid not in order:
                order.insert(order.index(prev) + 1 if prev is not None else 0, cid)
            prev = cid
    return order


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("guide")
    ap.add_argument("out")
    ap.add_argument("--ids")
    ap.add_argument("--questie")
    ap.add_argument("--zones")
    ap.add_argument("--report")
    ap.add_argument("--overrides", help="JSON {step id: [quest IDs]} for steps the guide simplifies")
    ap.add_argument("--l10n", help="QuestieDB l10n folder of the flavor (default: QuestieDB/l10n/Forever beside --questie)")
    args = ap.parse_args()
    guide = Path(args.guide)
    out = Path(args.out)
    known_ids = {}
    if args.ids and Path(args.ids).exists():
        known_ids = json.loads(Path(args.ids).read_text(encoding="utf-8"))
    overrides = {}
    coord_zones = {}   # step id -> zone of its written coordinates, when the guide doesn't name it
    prereq_ok = {}     # step id -> why its quest may come before the prerequisite's turn-in
    spread_ok = {}     # step id -> why it has no coordinates although its mobs are all over the map
    objectives = {}    # quest ID -> objectives that replace QuestieDB's
    if args.overrides and Path(args.overrides).exists():
        raw = json.loads(Path(args.overrides).read_text(encoding="utf-8"))
        coord_zones = raw.get("_coord_zones") or {}
        prereq_ok = raw.get("_prereq_ok") or {}
        spread_ok = raw.get("_spread_ok") or {}
        objectives = {int(k): v for k, v in (raw.get("_objectives") or {}).items() if k.isdigit()}
        # quest key -> ID, where QuestieDB has several equal candidates the build can't tell apart
        known_ids.update({k: v for k, v in (raw.get("_ids") or {}).items() if not k.startswith("_")})
        overrides = {k: v for k, v in raw.items() if not k.startswith("_")}
    zone_maps, _ = zone_maps_from_lua(args.zones)
    zone_maps.setdefault("Stormwind", zone_maps.get("Stormwind City"))
    zone_maps.setdefault("The Riverglades", zone_maps.get("Riverglades"))
    key_steps = {}
    raw_text = {}

    problems = []
    errors = []   # mistakes the game would show: the build fails on them
    route = load_yaml(guide / "route.yaml")
    global GUIDE_CLASSES, CLASS_RACES
    CLASS_RACES = {}
    race_route = {}
    race_faction = {}
    FACTION_RACES.clear()
    for race, rmeta in route.get("races", {}).items():
        race_route[race] = rmeta.get("route", "ironforge")
        race_faction[race] = rmeta.get("faction", "alliance")
        if race_faction[race] not in FACTIONS:
            problems.append("race %s: faction %r isn't alliance or horde" % (race, race_faction[race]))
        FACTION_RACES.setdefault(race_faction[race], []).append(race)
        for c in rmeta.get("classes") or []:
            CLASS_RACES.setdefault(c, []).append(race)
    if CLASS_RACES:
        GUIDE_CLASSES = list(CLASS_RACES)
    routes_all = {name: list(lst) for name, lst in route["routes"].items()}
    # the route of each faction a character falls back on when its race has none
    main_routes = {f: r for f, r in (route.get("main") or {}).items() if r in routes_all}
    main_route = main_routes.get("alliance") or ("ironforge" if "ironforge" in routes_all else next(iter(routes_all)))
    main_routes.setdefault("alliance", main_route)
    order = chapter_order(routes_all, main_route)
    routes_of = {cid: frozenset(n for n, lst in routes_all.items() if cid in lst) for cid in order}
    # a route is the faction's of the races that follow it; a chapter, of its routes
    route_factions = {}
    for race, r in race_route.items():
        route_factions.setdefault(r, set()).add(race_faction[race])
    for r in routes_all:
        if len(route_factions.get(r, ())) > 1:
            problems.append("route %s: races of both factions follow it" % r)

    def scope_of(factions):
        """The races a chapter of these factions is for; None when it's for every race."""
        if not factions or set(factions) >= set(FACTION_RACES):
            return None
        return {r for f in factions for r in FACTION_RACES.get(f, [])}
    # dungeon prep guides: chapters outside the route, opened as a detour in game
    prep_order = list(route.get("dungeons") or [])

    quests = {}          # key -> {title, id}
    open_instance = {}   # (slug, class filter, race filter) -> key of the latest instance
    key_classes = {}     # key -> classes whose steps name it (None: every class)
    key_races = {}       # key -> races whose steps name it (None: every race)
    key_scope = {}       # key -> races the chapters naming it are for (None: every race)
    race_siblings = {}   # key -> race-split instances a step without a race filter also stands for
    turned_in = set()    # keys already turned in
    chapters_out = {}
    route_out = []
    prep_out = []
    key_group = {}       # key -> "main" (or "main-horde"), or the prep chapter that created it
    global TALENT_TREES
    TALENT_TREES = load_talent_trees(Path(__file__).with_name("talent_ranks.json"))
    zones_path = Path(args.zones) if args.zones else None
    # QuestieDB's support/Forever folder, next to the zone table
    quest_xp = load_quest_xp(zones_path.parents[1]) if zones_path else {}
    ov_path = guide / "overview.yaml"
    ov_pages, ov_plans = load_overview(ov_path, problems) if ov_path.exists() else (
        {lang: [] for lang in LANGS}, {lang: {} for lang in LANGS})
    ov_talents = ov_plans["en"]
    # translated talent points: only where the text differs (a respec, a row told as a whole)
    talents_lang = {}
    for lang in TRANSLATIONS:
        for cls, plan in ov_plans[lang].items():
            diff = {lv: t for lv, t in plan.items() if t != ov_talents.get(cls, {}).get(lv)}
            if diff:
                talents_lang.setdefault(lang, {})[cls] = diff
    # Quest state along each route: {open, turned, base, seq}. Routes share one state until a
    # chapter only some of them have (a starting zone); there they go on with a copy each, and a
    # chapter they have again in common merges their copies. Every faction has its own routes.
    seq = [0]
    route_state = {}
    init = {"open": {}, "turned": set(), "base": None, "seq": 0}
    for name in routes_all:
        route_state[name] = init

    def branch_off(st):
        seq[0] += 1
        return {"open": dict(st["open"]), "turned": set(st["turned"]),
                "base": (dict(st["open"]), set(st["turned"])), "seq": seq[0]}

    def state_for(rset):
        """The state a chapter of the routes rset starts from (and goes on with)."""
        states = []
        for name in routes_all:
            st = route_state[name]
            if name in rset and all(st is not x for x in states):
                states.append(st)
        states.sort(key=lambda x: x["seq"])
        holders = {n for n, x in route_state.items() if any(x is y for y in states)}
        if len(states) == 1:
            st = states[0]
            if holders != set(rset) or st is init:
                st = branch_off(st)
        else:
            # what every copy started from, and what each one changed
            base_open, base_turned = next((x["base"] for x in states if x["base"]), ({}, set()))
            open_instance, turned_in = dict(base_open), set(base_turned)
            for x in states:
                o, t = x["open"], x["turned"]
                for k, v in o.items():
                    # an instance its own starting zone already turned in stays there
                    if base_open.get(k) != v and v not in t:
                        prev = open_instance.get(k)
                        if prev not in (None, base_open.get(k)) and not (prev in turned_in and v in t):
                            problems.append("two starting zones open %s: %s kept" % (k[0], v))
                        open_instance[k] = v
                turned_in |= t
            seq[0] += 1
            st = {"open": open_instance, "turned": turned_in, "base": None, "seq": seq[0]}
        for name in rset:
            route_state[name] = st
        return st

    for cid in order + prep_order:
        is_prep = cid in prep_order and cid not in order
        if is_prep:
            # each prep guide is its own sequence: chains start over, separate from the route
            open_instance = {}
            turned_in = set()
        else:
            st = state_for(routes_of[cid])
            open_instance, turned_in = st["open"], st["turned"]
        ch_path = guide / ("dungeons" if is_prep else "chapters") / ("%s.yaml" % cid)
        if not ch_path.exists():
            problems.append("%s: no %s" % (cid, ch_path.relative_to(guide)))
            continue
        meta, sections, steps_by_lang = load_chapter(ch_path, problems)
        steps_en = steps_by_lang["en"]
        tr_by_id = {lang: {s["id"]: s for s in steps_by_lang[lang]} for lang in TRANSLATIONS}
        zone = meta.get("zone") or ""
        # the factions the chapter is for: a prep guide says it (both when it doesn't), a
        # chapter of the route is its routes'
        if is_prep:
            factions = {meta["faction"]} if meta.get("faction") else set(FACTIONS)
            if not factions <= set(FACTIONS):
                problems.append("%s: faction %r isn't alliance or horde" % (cid, meta["faction"]))
        else:
            factions = set().union(*(route_factions.get(r, set()) for r in routes_of[cid]))
        scope = scope_of(factions)
        # a chapter of the route is for the races that follow its routes
        if not is_prep:
            followers = {r for r, rt in race_route.items() if rt in routes_of[cid]}
            if followers and followers != set(race_route) and (scope is None or followers < scope):
                scope = followers
        # the route's quests are matched by faction: the same title is often a quest of each
        group = cid if is_prep else ("main" if "alliance" in factions or not factions else "main-" + "-".join(sorted(factions)))

        steps_out = []
        for s in steps_en:
            if s["id"] in raw_text and s["k"] != "N":
                problems.append("%s: step id %s is used in another chapter too" % (cid, s["id"]))
            raw_text[s["id"]] = s["text"]
            refs = []
            heads = quest_head(s["text"], True) if s["k"] in STEP_KINDS_WITH_QUESTS else []
            titles = [t for t, _ in heads]
            # a step with an override names its quests by ID: it doesn't open or close a title's instance
            for i, (title, ordinal) in enumerate(heads if s["id"] not in overrides else []):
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
                # a turn-in goes to the quest still open: two same-title quests can be held at
                # once, and the later one may be turned in first (The Videre Elixir: Gregan's, then Donova's)
                if s["k"] == "T" and key in turned_in:
                    held = [k for k in quests if k not in turned_in and k.split(":", 1)[-1] == sl
                            and quests[k].get("title") == title and k in key_group and key_group[k] == group]
                    if held:
                        key = held[-1]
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
                # the races of the chapter's factions, for a quest no step limits by race
                if scope is None or key_scope.get(key, set()) is None:
                    key_scope[key] = None
                else:
                    key_scope.setdefault(key, set()).update(scope)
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
            }
            for lang in TRANSLATIONS:
                tr = tr_by_id[lang].get(s["id"])
                step[lang] = display(tr["text"], ref_titles) if tr else None
                if s["k"] != "N" and not tr:
                    problems.append("no %s text for %s" % (LANG_NAMES[lang], s["id"]))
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
            notes = owner.setdefault("notes", {**{lang: [] for lang in LANGS}, "f": []})
            for lang in LANGS:
                notes[lang].append(st.get(lang) or st["en"])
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
        title = dict(title) if isinstance(title, dict) else {"en": title}
        for lang in TRANSLATIONS:
            title.setdefault(lang, title["en"])
        chapters_out[cid] = {
            "title": title,
            "zone": zone,
            "levels": meta.get("levels", ""),
            "provisional": bool(meta.get("provisional")) or None,
            "sections": sections,
            "steps": steps_out,
            "prep": True if is_prep else None,
            "faction": meta.get("faction") if is_prep else None,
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
        for qid, obj in objectives.items():
            if qid not in qdb.quests:
                raise SystemExit("ERROR %s: _objectives of quest %d, which QuestieDB doesn't have" % (args.overrides, qid))
            qdb.quests[qid]["objectives"] = obj
        kc = {k: sorted(v) for k, v in key_classes.items() if v}
        kr = {k: set(v) for k, v in key_races.items() if v}
        for k, v in key_scope.items():
            if v and k not in kr:
                kr[k] = set(v)
        # the route of each faction, then each prep guide on its own: same-title chains restart
        # in every guide
        main_groups = sorted({g for g in key_group.values() if g.startswith("main")}, key=lambda g: (g != "main", g))
        for grp in (main_groups or ["main"]) + prep_out:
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

    travel_steps(all_steps, raw_text, area_ids_from_lua(args.zones))

    # Train steps: the class trainers QuestieDB knows. Each step gets, per class, the trainer it
    # means (st.tc[class] = {x, y, zone, npc}): the one it names, else the class's trainer in the
    # city it names or nearest the chapter's steps around it. The addon points there when the step
    # has no written spot, targets the trainer, and checks the step off only at your class trainer.
    trainers = {}
    if args.questie:
        trainers = class_trainers(qdb)
        place_trainers(chapters_out, route_out + prep_out, trainers, zone_maps)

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
        if not key_group.get(key, "main").startswith("main"):
            continue
        if q.get("id"):
            main_by_id.setdefault(q["id"], key)
        else:
            main_by_title.setdefault(norm_name(q.get("title")), []).append(key)
    alias = {}
    for key, q in quests.items():
        if key_group.get(key, "main").startswith("main"):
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
    if args.questie:
        errors += prereq_order(qdb, chapters_out, routes_out, prep_out, quests, prereq_ok)
        errors += missing_spots(chapters_out, route_out + prep_out, quests, zone_maps, spread_ok)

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

    # names of the mobs the target buttons look for: English, and German and French where they differ
    npc_names = {"en": {}, "de": {}, "fr": {}}
    if args.questie:
        l10n = Path(args.l10n) if args.l10n else Path(args.questie).parent / "QuestieDB" / "l10n" / "Forever"
        loc = npc_name_lookup(l10n) if l10n.exists() else {}
        wanted = {n for q in quests.values() for ids in (q.get("tg") or []) for n in ids}
        wanted |= {n for q in quests.values() for f in ("gn", "fn") for n in (q.get(f) or [])}
        wanted |= {t[3] for cid in route_out + prep_out for st in chapters_out[cid]["steps"]
                   for t in (st.get("tc") or {}).values()}
        for nid in sorted(wanted):
            en = qdb.npcs[nid].get("name")
            npc_names["en"][nid] = en
            for lang in ("de", "fr"):
                name = (loc.get(lang) or {}).get(nid)
                if name and name != en:
                    npc_names[lang][nid] = name

    lines = [
        "-- Generated by tools/build_addon_data.py from guide/. Do not edit by hand.",
        "local _, ns = ...",
        "ns.Data = {",
        "  version = %s," % lua_str(route.get("version", "")),
        # the default route; the addon switches to the character's (Data.routes / Data.raceRoute)
        "  route = %s," % lua_val(routes_out[main_route]),
        "  routes = %s," % lua_val(routes_out),
        "  mainRoute = %s," % lua_str(main_route),
        "  raceRoute = %s," % lua_val(race_route),
        # only once the guide has the Horde: the addon reads a missing table as Alliance only
        *(["  raceFaction = %s," % lua_val(race_faction),
           "  mainRoutes = %s," % lua_val(main_routes)] if set(race_faction.values()) != {"alliance"} else []),
        "  prep = %s," % lua_val(prep_out),
        "  overview = %s," % lua_val({lang: ov_pages[lang] or None for lang in LANGS}),
        "  talents = %s," % lua_val(ov_talents),
        "  talentsLang = %s," % lua_val(talents_lang),
        "  questXP = %s," % lua_val(dict(sorted(quest_xp.items()))),
        "  classes = %s," % lua_val(GUIDE_CLASSES),
        "  races = %s," % lua_val(CLASS_RACES),
        "  raceNames = %s," % lua_val({r: m.get("name") or r for r, m in route.get("races", {}).items()}),
        "  zoneMaps = %s," % lua_val({k: v for k, v in sorted(zone_maps.items()) if v}),
        "  npcNames = %s," % lua_val(npc_names),
        "  trainers = %s," % lua_val({c: sorted(t["ids"]) for c, t in sorted(trainers.items())}),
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
    for e in errors:
        print("ERROR", e)
    if errors:
        sys.exit(1)


if __name__ == "__main__":
    main()
