# Stepwise: Forever Leveling Guide

A 1-60 leveling guide for World of Warcraft: Forever, inside the game: the route step by step, waypoints, steps that check themselves off, mob targeting, talent points, an XP recap and dungeon prep guides, for every Alliance and Horde race and class, in English, Italian, German and French.

- Download: CurseForge, project **Stepwise: Forever Leveling Guide**
- What it does and how to use it: [`Stepwise/README.md`](Stepwise/README.md)
- Changes: [`Stepwise/CHANGELOG.md`](Stepwise/CHANGELOG.md)

## Repository

| Path | What |
| --- | --- |
| `Stepwise/` | the addon, as it goes into `Interface\AddOns` (`Data.lua` is generated) |
| `guide/` | the leveling guide `Data.lua` is built from, in YAML ([format](guide/README.md)) |
| `tools/` | the build (`build_addon_data.py`, `questie_export.lua`), the tests (`harness.lua`), the CurseForge upload |
| `docs/` | logo and CurseForge description |

How to rebuild `Data.lua` and run the tests: [`BUILDING.md`](BUILDING.md).

## Releases

Releases are made by [release-please](https://github.com/googleapis/release-please) from the
commit messages, written as [Conventional Commits](https://www.conventionalcommits.org/):

- `fix: ...` a bug fix (1.0.0 -> 1.0.1)
- `feat: ...` a new feature (1.0.0 -> 1.1.0)
- `feat!: ...` or a `BREAKING CHANGE:` footer: a major version (1.0.0 -> 2.0.0)
- `chore:`, `docs:`, `test:`, `refactor:` don't make a release on their own

On every push to `main`, release-please keeps a release pull request up to date with the next
version and its changelog (in `Stepwise/CHANGELOG.md`) and the version in the `.toc` files.
Merging that pull request tags the release. The Release workflow then runs the tests, builds
`Stepwise-<version>.zip`, attaches it to the GitHub release and uploads it to CurseForge.

Release candidates are made by hand, from any branch: Actions → Release candidate → Run workflow, or `gh workflow run release-candidate.yml --ref <branch>`. The workflow runs the tests and publishes `Stepwise-<next>-rc.<n>.zip` as a GitHub pre-release, never marked as latest. The next version comes from the commits since the last release, like release-please does, or from the `version` input. By default it also uploads the zip to CurseForge as a beta file: the CurseForge app offers it only to users who set the addon to Beta or Alpha. Release candidates don't change the changelog, the `.toc` files in the repo or the version release-please will release.

## License

GPLv3 (see `LICENSE`), like the QuestieDB data the addon is built from. Quest data from
[QuestieDB](https://github.com/Questie/QuestieDB). Not affiliated with Blizzard Entertainment.
