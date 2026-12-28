# Building Stepwise

The addon in `Stepwise/` is plain Lua; only `Stepwise/Data.lua` is generated. It is committed,
so the repository installs as it is.

## Data.lua

`Data.lua` is built from the leveling guide in `guide/` (YAML: `route.yaml`, the chapters in
`chapters/`, the dungeon prep guides in `dungeons/`, the Overview in `overview.yaml`; the
format is in [`guide/README.md`](guide/README.md)) and from QuestieDB's Forever data. The build
needs Python 3 with PyYAML (`pip install pyyaml`, or the `python3-yaml` package):

```sh
# 1. QuestieDB's Forever data (raw tables + corrections) to JSON
git clone https://github.com/Questie/QuestieDB ext/QuestieDB
texlua tools/questie_export.lua ext/QuestieDB ext/questie-forever.json

# 2. Guide + QuestieDB to Data.lua
mkdir -p out
python3 -I tools/build_addon_data.py guide Stepwise/Data.lua \
    --questie ext/questie-forever.json \
    --zones ext/QuestieDB/support/Forever/Zones/areaIdToUiMapId.lua \
    --overrides tools/overrides.json \
    --report out/match-report.txt
```

- `tools/talent_ranks.json` holds the game's talent trees (ranks, and points needed in the
  tree, per talent): the build numbers each talent point with it and checks the guide's talent
  plans (a `WARN` line for each problem).
- `tools/overrides.json` pins the quest IDs QuestieDB can't tell apart, the zones of a few
  coordinates, and the objectives QuestieDB gets wrong (`_objectives`).
- The build fails with an `ERROR` line when an Accept step offers a quest whose prerequisite (QuestieDB's `preQuestSingle` and `preQuestGroup`) the guide hasn't turned in by then: the game wouldn't offer it there. On the route, the prerequisite must be turned in earlier in the chapter or in an earlier chapter of every route through it. A prep guide can be opened at any time, so it starts from nothing: it turns the prerequisite in first, or the step, its notes or its section name it ("after Redemption"). Fix the guide, or list the step in `_prereq_ok` of `tools/overrides.json` with the reason.
- The build also fails when a Do step has no coordinates, some of its mobs are at the previous Do step's spot and others are far from it: the arrow would follow them over the whole map. Write the spot in the step ("from the same murlocs @(43.9,70.0)"), or list it in `_spread_ok` of `tools/overrides.json` with the reason.
- A Go step whose coordinates come with a flight, boat, zeppelin, tram or portal ("fly to Ironforge @(33.9,50.8)", "back to Southshore @ and fly to Stormwind") marks where you board (`dep`): the addon checks it off where it takes you, the last stop in that sentence the game knows as a zone or subzone, never at the coordinates. Coordinates after a leg on foot ("take the zeppelin, then get off at the tower @") stay the place to reach. Each destination also gets its area IDs (`da`), so the addon matches the game's own place names in any client language.
- A breadcrumb quest (QuestieDB's `breadcrumbForQuestId`) gets the ID of the quest it leads to (`bc`): the game stops offering it once that quest is in the log or turned in, so the addon then counts its steps as done if you never took it (Tormus Deepforge after Ironband's Compound).
- `out/match-report.txt` lists the quests left ambiguous or not found.
- The NPCs a step targets are the quest's objective mobs, and QuestieDB's `startedBy` and `finishedBy` NPCs for Accept and Turn in steps. The German and French names of these NPCs come from QuestieDB's `l10n/Forever` folder, beside `--questie` (`--l10n` to point elsewhere). A Train step points to, and targets, your class trainer: the build takes the class trainers from QuestieDB's `subName` and picks, per class, the one the step names, else the one in the city it names or nearest the steps around it. The quest item a step can use is, as in Questie, the quest log's own item (`GetQuestLogSpecialItemInfo`) first, then QuestieDB's `sourceItemId`, shown only if it has a "Use:" effect.

## Tests

`tools/harness.lua` loads the addon in a mock of the WoW API and plays through it:

```sh
lua -e "table.unpack=table.unpack or unpack" tools/harness.lua Stepwise enUS
lua -e "table.unpack=table.unpack or unpack" tools/harness.lua Stepwise deDE
lua -e "table.unpack=table.unpack or unpack" tools/harness.lua Stepwise frFR
lua -e "table.unpack=table.unpack or unpack" tools/harness.lua Stepwise itIT
```

The tests need Lua 5.1, the version of the game. Newer versions fail where the game doesn't:
Lua 5.3 and later refuse a decimal number in `string.format("%x")`, and Lua 5.4 changes the
order of `pairs` at every run. LuaJIT can't load `Data.lua` (too many constants).

`.tool-versions` pins Lua 5.1.5 for [asdf](https://asdf-vm.com): with
`asdf plugin add lua && asdf install`, `lua` in the repository is Lua 5.1 (on macOS too, where
Homebrew has no Lua 5.1). Without asdf:

- Linux: the `lua5.1` package, or QuestieDB's `tools/lua-binary/linux-x64/lua`
- Windows: QuestieDB's `tools/lua-binary/lua.exe`

The CI workflow runs the three with Lua 5.1 on every push and pull request.

## Release setup (once)

1. **GitHub, Settings > Actions > General > Workflow permissions**: "Read and write
   permissions" and "Allow GitHub Actions to create and approve pull requests" (release-please
   opens the release pull request).
2. **GitHub, Settings > Secrets and variables > Actions**:
   - secret `CF_API_TOKEN`: a token from https://www.curseforge.com/account/api-tokens
   - variable `CF_PROJECT_ID`: the project's numeric ID (CurseForge project page, sidebar)
   - optional variable `CF_GAME_VERSION`: the game version to tag files with, by name
     (default `1.60.1`). If CurseForge has that name for more than one WoW flavor, the upload
     stops and lists them: set `CF_GAME_VERSION_TYPE` (the Forever one) or `CF_GAME_VERSION_IDS`.
   Without the token or the project ID the release still happens, only the CurseForge upload
   is skipped.
3. **The current version**: 1.0.0 was released by hand. Tag the first commit so release-please
   starts from it: `git tag v1.0.0 && git push origin v1.0.0`.

To check what the upload would send, without uploading:

```sh
python3 tools/curseforge_upload.py Stepwise-1.0.0.zip --version 1.0.0 --dry-run
```

## License

GPLv3, like QuestieDB's data the addon is built from. See `LICENSE`.
