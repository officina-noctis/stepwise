# Stepwise: Forever Leveling Guide

A 1-60 leveling guide for World of Warcraft: Forever, inside the game. It shows the route
step by step, points the way with waypoints and checks off steps on its own as you accept,
complete and turn in quests.

## Routes

The guide covers every race and class of both factions: 28 Alliance pairs and 28 Horde pairs. The addon reads your race and class at login and picks the route on its own:

| Race | Classes | Starting zone |
| --- | --- | --- |
| Human | Warrior, Paladin, Hunter, Rogue, Priest, Mage, Warlock | Elwynn Forest (1-11) |
| Dwarf | Warrior, Paladin, Hunter, Rogue, Priest, Shaman | Dun Morogh (1-11) |
| Gnome | Warrior, Rogue, Priest, Mage, Warlock | Dun Morogh (1-11) |
| Night Elf | Warrior, Hunter, Rogue, Priest, Druid | Teldrassil (1-12) |
| High Order Skyborne | Warrior, Hunter, Rogue, Mage, Druid | Zephras Isle (1-14) |
| Orc | Warrior, Hunter, Rogue, Shaman, Warlock, Mage | Durotar (1-12) |
| Troll | Warrior, Hunter, Rogue, Priest, Shaman, Mage, Warlock | Durotar (1-12) |
| Tauren | Warrior, Hunter, Druid, Shaman | Mulgore (1-12) |
| Undead | Warrior, Paladin, Rogue, Priest, Mage, Warlock | Tirisfal Glades (1-13), then Silverpine Forest (13-16) |
| Windshaper Skyborne | Warrior, Hunter, Rogue, Shaman, Druid | Zephras Isle (1-14) |

After the starting zone the Alliance routes go on through Loch Modan, Westfall, Wetlands, Stranglethorn Vale, The Riverglades, Mount Hyjal and more, up to Silithus at 60. The Horde routes go through the Barrens, Hillsbrad, Ashenvale, Thousand Needles, Stranglethorn Vale, The Riverglades, Mount Hyjal and more, also up to Silithus. Class and race steps only show for the characters they're written for. Each faction has its own dungeon prep guides, 27 for the Alliance and 25 for the Horde. A prep guide can be opened as a detour from the route and brings you back to it when you're done.

A character that already has some levels when the addon is first installed starts at the
chapter and section of its level (a level 7 dwarf: Dun Morogh, *Brewnall Village and Frostmane
Hold (7–9)*): the steps before it count as done. Right-click a step to change it, or
`/sw reset confirm` to place the guide for your level again.

## Overview and talents

The book button in the guide window switches it to the guide's Overview: your class's leveling
talents (your level's row in green), training, class quests, rotation and gear, your race's
racials, and the general pages. `<` and `>` turn the pages, the page name opens the list.
At each level-up from 10 the chat tells you where the new talent point goes.

## XP recap

A line in the guide window gives three figures for the chapter shown: the XP you already turned
in, the XP ready to turn in now, and the XP still to do. They count the quests the chapter's
steps turn in, so they change with the chapter; a step checked by hand, or skipped by the start
at your level, is not counted as to do. Hover the line for the recap panel, with the quests of
each group (click a group to fold or unfold it) and where to turn in the ready ones. A line
under them gives the XP ready to turn in for quests of other chapters. The skull button opens the dungeon prep guides; the options open from
the minimap button or `/sw`.

## Install

Copy the `Stepwise` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
TomTom is optional: with it the arrow points to the nearest spot of the current step;
without it the addon uses the game's own waypoint.

## Commands

| Command | What it does |
| --- | --- |
| `/sw` | Options window |
| `/sw show` | Show or hide the guide window (`/sw hide` only hides it) |
| `/sw style classic \| modern` | Look of the addon (`/sw style` alone switches) |
| `/sw size small \| medium \| large` | Size of the guide window |
| `/sw minimap` | Show or hide the minimap button |
| `/sw next \| prev`, `/sw goto <chapter>` | Change chapter |
| `/sw lang en \| it \| auto` | Language of the guide (auto: the game client's) |
| `/sw font 90 \| 100 \| 115 \| 130` | Text size of the guide windows |
| `/sw overview [page]` | Overview: talents, training, gear, racials, tips (the book button) |
| `/sw talent [on \| off]` | Where this level's talent point goes; on/off for the level-up message |
| `/sw route [name \| auto]` | Route you follow, set by hand or back to your race's |
| `/sw prep [dungeon \| stop]` | Dungeon prep guides |
| `/sw wp auto \| tomtom \| native \| off` | Waypoint mode |
| `/sw check` | Quest log against the route |
| `/sw verify` | Check the route's quest IDs with the server |
| `/sw ids`, `/sw log` | Copyable list of quest IDs and recent quest log |
| `/sw reset confirm` | Clear this character's checks and start again at your level's section |

## Credits and license

Quest IDs, quest givers, turn-in NPCs and objective spawns come from
[QuestieDB](https://github.com/Questie/QuestieDB), used under the GPLv3. Stepwise is
not made by or affiliated with the Questie team.

Talent ranks and trees come from the WoW Forever talent trees as listed by
[Timesaver](https://timesaver.gg/tools/wow-forever/talent-calculator).

Stepwise is free software under the GNU General Public License v3 (see `LICENSE.md`).
