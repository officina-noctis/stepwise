# The guide

The leveling guide that `tools/build_addon_data.py` turns into `Stepwise/Data.lua`
(see [`BUILDING.md`](../BUILDING.md)). Every file is YAML, with English (`en`) and its
translations side by side: Italian (`it`), German (`de`) and French (`fr`).

| Path | What |
| --- | --- |
| `route.yaml` | the routes (one per starting zone), the route, faction and classes of each race, the dungeon prep guides in their menu order |
| `chapters/<id>.yaml` | a chapter of the route; the file name is the id `route.yaml` uses |
| `dungeons/<id>.yaml` | a dungeon prep guide, same format as a chapter |
| `overview.yaml` | the Overview (the book button): general pages, racials, each class's notes and talents |

## Texts

A text is one string when every language says the same, or `{en: ..., it: ..., de: ..., fr: ...}`.
A translation keeps quest titles, names and coordinates as the English text has them. Inside a
text:

- `**Quest Title**` in bold. At the start of an A, T, D or S step the bold titles are the
  quests the step accepts, turns in, works on or skips: the build looks them up in QuestieDB,
  so write them as the game does. Elsewhere bold is only emphasis.
- `*italics*`, shown as plain text in game.
- `@(x,y)` coordinates in the chapter's zone, or `@(x,y|Zone)` in another zone. They stay in
  the text and become the step's waypoints; every translation has the same coordinates, in
  the same order.

Quote a text (`'...'`, with `''` for an apostrophe) when it starts with `*`, `@`, `[`, `{`,
`!`, `&`, `%`, `|`, `>` or a quote, or holds `: ` or ` #`; a number written as text (`'10'`)
is quoted too. A YAML editor shows the mistakes.

## route.yaml

```yaml
version: 2026-12-09d            # Data.version
races:
  dwarf: {name: Dwarf, route: ironforge, classes: [warrior, shaman, priest, hunter, rogue, paladin]}
  orc: {name: Orc, faction: horde, route: durotar, classes: [...]}   # faction: alliance when not said
main: {alliance: ironforge, horde: durotar}    # for a race or class without a route of its own
routes:
  ironforge: [dun-morogh, loch-modan, ...]     # chapters, in order
dungeons: [dg-hall-of-thanes, ...]             # prep guides, in the order of the menu
```

A route belongs to the faction of the races that follow it, and so do its chapters: the build
matches their quests among the quests of that faction. A chapter both factions have (Zephras
Isle, for the two Skyborne) marks its faction-only steps with `faction`. The Skyborne are
`skyborne` in the Alliance and `windshaper` in the Horde.

## Chapters and prep guides

```yaml
title: Dun Morogh               # or {en: ..., it: ...}
zone: Dun Morogh                # the zone of coordinates that don't name one
levels: 1–11
provisional: true               # optional: marks the chapter as not yet tested
faction: alliance               # prep guides: the faction it is for (both when not said)
sections:
- title: 1 · Coldridge Valley (1–3)
  steps:
  - id: dm001
    k: A
    en: '**Dwarven Outfitters** from Sten Stoutarm @(29.9,71.2)'
    it: '**Dwarven Outfitters** da Sten Stoutarm @(29.9,71.2)'
  - id: dm005
    k: A
    class: [priest]             # only for these classes
    race: [gnome]               # only for these races
    en: ...
    it: ...
```

The `(1–3)` at the end of a section title is the level range the addon uses to place a new
character in the right section.

A step:

| Key | |
| --- | --- |
| `id` | unique in the guide, and kept once published: the addon saves progress by step id. Not on notes. |
| `k` | `A` accept, `T` turn in, `D` do (kill, collect, use), `G` go to, `H` hearth (or set it), `TR` train, `S` skip a quest (it doesn't hold up the route), `N` note |
| `class`, `race` | optional: the step shows only for these classes or races |
| `faction` | optional: `alliance` or `horde`, the step shows only for the races of that faction |
| `loc` | prep guides: `in` inside the instance, `out` outside, `both` either |
| `en`, `it`, `de`, `fr` | the text, in each language |

A note (`N`) is shown under the step before it in the section that shows for the same
classes and races (or under the next one when there is none).

## overview.yaml

```yaml
pages:                          # general pages, in order
- title: {en: ..., it: ...}
  blocks:
  - text: ...                   # a paragraph
  - quote: ...                  # a grey aside
  - heading: ...                # a heading inside the page
  - list:
    - text: ...                 # an item the same in every language
    - en: ...                   # or in each language
      it: ...
    - class: [priest]           # an item for some classes or races only
      en: ...
      it: ...
  - race: [gnome]               # any block can carry class or race
    table:
      head: [Level, {en: Spells, it: Spell}]
      rows:
      - ['10', Shoot]           # a row starting with levels is shown from those levels
      - {race: [dwarf], cells: ['12', Fear Ward]}
help:                           # the Help tab's pages: how the addon works, same format
- title: {en: Steps, it: Gli step}
  blocks: [...]
classes:
  priest:                       # the class's pages, shown first to a character of that class
  - title: Training
    blocks: [...]
```

In a class, a page whose title starts with `Spec` is shown on top of the `Leveling talents`
page. The talents table is marked `talents: true`; its rows are `[levels, points, talent]`
and the build turns them into the talent point of each level (`Data.talents`), checking them
against `tools/talent_ranks.json`:

```yaml
    - table:
        talents: true
        head: [{en: Levels, it: Livelli}, {en: Points, it: Punti}, {en: Talent, it: Talento}]
        rows:
        - [10–11, '2', Wand Specialization 2/2 (Discipline)]
        - [12–16, '5', Spirit Tap 5/5 (Shadow)]
        - ['31', respec, {en: Shadowform and ..., it: Shadowform e ...}]
```
