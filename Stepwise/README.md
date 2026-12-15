# Stepwise: Forever Leveling Guide

A 1-60 leveling guide for World of Warcraft: Forever, inside the game. It shows the route
step by step, points the way with waypoints and checks off steps on its own as you accept,
complete and turn in quests.

## Routes

The guide covers every race and class of both factions, from the starting zone to 60. The addon reads your race and class at login and picks your route on its own: class and race steps only show for the characters they're written for.

Each faction has its own dungeon prep guides, 27 for the Alliance and 25 for the Horde. A prep guide can be opened as a detour from the route and brings you back to it when you're done.

A character that already has some levels when the addon is first installed starts at the chapter and section of its level: the steps before it count as done. Right-click a step to change it, or `/sw reset confirm` to place the guide for your level again.

Click a step to set its waypoint; right-click it to mark it done or not done. There's no check box: a step still to do is bright, a done one greyed out. Hover a step for its tooltip: the whole text and its notes, if any; a small dot on the step's icon tells you it has some. Hold Shift for the details, like quest IDs and coordinates.

## Overview and talents

The book button in the guide window opens the Overview, a window of its own in the middle of the screen. Its tabs, under the window, are your class (leveling talents, training, class quests, rotation and gear), your race (its racials), the guide (the general pages) and, on the right, Help and Settings. Help, also opened by the guide window's `?` button and `/sw help`, explains in the guide's language how the addon works: the clicks on a step, targeting, quest items and the windows. Talents, training and the route read as a timeline: what you already have, your level, what comes next. At each level-up from 10 the chat tells you where the new talent point goes.

## XP recap

A line in the guide window gives three figures for the chapter shown: the XP you already turned
in, the XP ready to turn in now, and the XP still to do. They count the quests the chapter's
steps turn in, so they change with the chapter; a step checked by hand, or skipped by the start
at your level, is not counted as to do. Hover the line for the recap panel, with the quests of
each group (click a group to fold or unfold it) and where to turn in the ready ones. A line
under them gives the XP ready to turn in for quests of other chapters. Click the chapter's title for the list of your route's chapters with their levels, and jump to another one. The skull button opens the dungeon prep guides; the options are the Settings tab of the Overview window, opened by the minimap button or `/sw`. Hiding the guide and the compact mode are there too, and a right-click on the minimap button shows or hides the guide.

## Targeting NPCs and using quest items

Clicking a step with mobs still to kill, or mobs that drop what it still needs, targets the nearest of those mobs, alive, besides setting the waypoint; when an objective is done its mobs leave the list. Several steps open at once each target their own mobs, so you can switch from one quest's mobs to another's. The step's tooltip names them.

The other quest steps target their NPC the same way: an Accept step the quest giver, until you take the quest; a Turn in step the NPC that takes it. So on a busy escort you spot its NPC as soon as it's back.

A step whose quest item has a "Use:" effect, like the Draco-Incarcinatrix 900, shows that item on its right while it's in your bags: click it to use it. Only that step gives up some width for it.

The game lets an addon change targeting and item buttons only out of combat. So in a fight, while such buttons are out, the step list holds still: done steps grey out at once, but the list moves on, scrolls and lets you drag or resize the window only when the fight is over. The buttons keep the NPCs and items they had when it started. NPC names come in English, German and French; in other client languages the addon learns them from the NPCs you see.

## Install

Copy the `Stepwise` folder into `World of Warcraft\_forever_\Interface\AddOns\`.
TomTom is optional: with it the arrow points to the nearest spot of the current step;
without it the addon uses the game's own waypoint.

## Commands

| Command | What it does |
| --- | --- |
| `/sw` | Options: the Settings tab of the Overview window |
| `/sw help` | How the guide works: the Help tab of the Overview window |
| `/sw show` | Show or hide the guide window (`/sw hide` only hides it) |
| `/sw style classic \| modern` | Look of the addon (`/sw style` alone switches) |
| `/sw size small \| medium \| large` | Size of the guide window |
| `/sw minimap` | Show or hide the minimap button |
| `/sw next \| prev`, `/sw goto <chapter>` | Change chapter (or click the chapter's title) |
| `/sw lang en \| it \| de \| fr \| auto` | Language of the guide (auto: the game client's) |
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
