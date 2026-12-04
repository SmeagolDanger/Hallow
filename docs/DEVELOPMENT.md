# Developing Hallow

The player-facing description is `README.md`; Wago imports it for the project page, so keep it written for players.

## Layout

The addon lives at the repo root (`Hallow.toc`, the `.lua` files, `Bindings.xml`, `Media/`). `tests/`, `tools/`, `docs/` and `README.md` are left out of the release zip (see `.pkgmeta`).

| File | What it holds |
| --- | --- |
| `Data.lua` | Spell IDs and default blessing orders |
| `Core.lua` | Buff scanning (secret-value safe) and the blessing planner |
| `UI.lua` | Lamp, seal button, chips, tooltips, drag, preview |
| `UnitFrames.lua` | Target blessing button (child of `TargetFrame`, above its health bar) and the seal bar (child of `PlayerFrame`, right of its health/mana bars) |
| `Options.lua` | Settings page (Blizzard Settings API) |
| `Hallow.lua` | Saved settings, events, the update loop, slash commands |

## Build and install locally

- `tools/package.sh` builds `dist/Hallow-<version>.zip` with the same files a release ships.
- `tools/package.sh --install` also copies the addon into the Mac's Forever AddOns folder (`/Applications/World of Warcraft/_forever_/Interface/AddOns/Hallow`).

Restart the game the first time; after that, `/reload` picks up changed files.

## Tests

`luajit tests/run.lua` runs the planner, UI and settings against a mock of the Forever client. The mock includes:
- hidden combat data as values that error when used
- single buffs that are always hidden
- click-to-cast buttons that throw if they're changed in combat
- a stub of Blizzard's Settings API

It needs LuaJIT (`brew install luajit`). The same tests run on GitHub for every push to `main` and before every release.

## Icons

`python3 tools/make_icon.py` redraws:
- the lantern (`Media/Lamp.tga`, 64×64)
- the gear (`Media/Gear.tga`, 32×32)
- the 512px project logo (`docs/logo.png`)

The TGA files are 32-bit, uncompressed, top-left origin, the same format other Forever addons ship. The script needs Pillow.

## Spell data

Spell IDs come from the Forever client tables (build 1.60.1.70938): SkillLineAbility, SpellLevels and SpellName. Spells not listed in `Data.lua` are still recognised by their English names, such as "Blessing of …" and "Seal of …".

## In-combat behaviour

Forever runs the Midnight addon rules. During combat, boss fights and PvP matches, aura data and some event payloads are "secret" values that addons may not compare or use. To stay safe:
- Hallow checks `issecretvalue` before touching any value.
- It scans buffs only when they're readable.
- It never changes secure buttons in combat.
- It shows the lamp and seal button in `PLAYER_REGEN_DISABLED`, just before lockdown, so they can still light up mid-fight.

## Releasing

Releases are built by [BigWigs packager](https://github.com/BigWigsMods/packager) v2.7.0, the first version that maps Interface 16001 to WoW: Forever. Pushing a `v*` tag runs `.github/workflows/release.yml`, which:
1. runs the tests
2. builds the zip
3. uploads it to Wago and to a GitHub release

Already set up:
- `## X-Wago-ID` in `Hallow.toc`
- the `WAGO_API_TOKEN` repository secret

To add CurseForge:
1. Create the project at authors.curseforge.com, with the Forever game version.
2. Add `## X-Curse-Project-ID: <id>` to `Hallow.toc`.
3. Add the `CF_API_TOKEN` secret.

Each release:

1. Add notes to `CHANGELOG.md` and commit.
2. Tag and push:
   ```
   git tag v0.3.1
   git push origin v0.3.1
   ```
   The tag becomes the version shown in game.
