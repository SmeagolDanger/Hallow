# Hallow

A paladin buff helper for WoW: Forever (client 1.60.1, interface 16001).

```
           [seal]
  [ LAMP ] Thrall            [i] Jaina    [i] You     +2
           Kings  3m
```

A lamp sits just above your chat box.

- **Dim grey lantern:** all your buffs are up.
- **Lit and pulsing:** something needs casting. The lamp shows that spell and who it's for. Click it, or press a key you bind, to cast it.
- **Chips:** the rest of the queue sits beside the lamp, one per target. Click a chip to cast that one.
- **Right-click** the lamp or a chip to snooze that suggestion for 15 minutes.
- **Drag** the lamp to move everything. Letting go after a drag doesn't cast. You can lock the position in settings.
- **Hover** the lamp to show a small gear. Click the gear (or type `/hallow`) to open the settings.

To bind a key: Key Bindings > AddOns > Hallow.

## What it watches

- **Blessings on your group.** Hallow picks a blessing for each person by class and role. It skips any blessing another paladin has already given them. It also warns when one of your own blessings is running out: under 5 minutes left by default, or a quarter of the buff's length if that's shorter.
- **Greater Blessings.** These need level 52+ and Symbol of Kings in your bags. When 3 or more people of one class need the same blessing, Hallow suggests one Greater Blessing instead. Renewing an existing Greater Blessing is always one cast. A Greater Blessing replaces your blessing on everyone in that class, so Hallow never suggests one that would wipe a classmate's different blessing from you.
- **Your aura.** Lights up if no aura is on, and suggests the aura you last used.
- **Righteous Fury.** Lights up if you're queued as tank, or if you've used it in the last 40 minutes.
- **Your seal.** A small button above the lamp. It appears when you have no seal and you're in combat or targeting an enemy, and casts the seal you last used.
- **Oath of Light** (Holy talent). Keeps it on your last Oath target or the group's tank.

Nothing lights up while you're dead. Members who are dead, offline or out of sight are skipped. Targets out of range are tinted red, and the lamp prefers someone in range.

## Settings

Options > AddOns > Hallow, or `/hallow`, or the gear on the lamp.

- **Lamp:** lock position, size, which way the other targets go, how many targets to show, idle opacity (0 hides the lamp until something is needed), sound, a 15-second layout preview, and reset to the chat box.
- **Reminders:** aura, seal, Righteous Fury (when tanking or recently used / always / never), Oath of Light, and how early to renew your blessings.
- **Blessings:** when to use Greater Blessings, and the blessing order for each class, picked from a dropdown.

Default blessing order:

- Paladins, you included: Kings, then Might, then Wisdom
- Warrior and Rogue: Might, then Kings
- Hunter, Shaman, Druid, Priest, Mage and Warlock: Wisdom, then Kings
- Tanks: Kings, then Might
- Healers: Wisdom first

Blessing of Kings is trained at level 20 in Forever. Until then, a blessing order that starts with Kings falls through to the next blessing.

Your last-used aura and seal are remembered per character. Layout settings are shared by all your characters.

The old slash commands still work; `/hallow help` lists them. `/hallow status` prints what everyone has and what Hallow would cast.

## Install

Unzip a release zip (it contains a `Hallow` folder) into:

- Windows: `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\`
- Mac: `/Applications/World of Warcraft/_forever_/Interface/AddOns/`

To build the zip from this repo, run `tools/package.sh`; it writes to `dist/`. On the Mac, `tools/package.sh --install` also copies the addon straight into the Forever AddOns folder.

Restart the game the first time; a `/reload` won't pick up a new addon. After that, a `/reload` is enough to pick up updated files. Hallow loads only on paladins.

## In combat

Forever uses the Midnight addon rules: during combat, boss fights and PvP matches, addons can't read buffs. Because of that:

- Hallow checks buffs only out of combat. During a fight it keeps what it last saw, and the timers keep counting down.
- The lamp and chips keep the suggestions they had when combat started, because the game doesn't let addons change click-to-cast buttons mid-fight. Clicking them still works. They update when combat ends.
- The lamp stays lit in combat but stops pulsing. Only the seal button pulses.
- The seal button uses your own casts if the game lets addons see them: it assumes a seal lasts 30 seconds after you cast it, since Judgement doesn't use it up in Forever. If the game hides those too, the seal button shows `?` during combat.
- Opening the settings during combat waits until the fight ends.

## Development

`luajit tests/run.lua` runs the planner, UI and settings against a mock of the Forever client. The mock includes:
- hidden combat data as values that error when used
- single buffs that are always hidden
- click-to-cast buttons that throw if they're changed in combat
- a stub of Blizzard's Settings API

It needs LuaJIT (`brew install luajit`).

`python3 tools/make_icon.py` redraws the lantern and gear icons in `Media/` (64×64 and 32×32 TGA). It needs Pillow.

Spell IDs in `Data.lua` come from the Forever client data (build 1.60.1.70938). Spells not listed there are still recognised by their English names, such as "Blessing of …" and "Seal of …".

## Releasing

Releases are built by [BigWigs packager](https://github.com/BigWigsMods/packager), v2.7.0 or later, which maps Interface 16001 to WoW: Forever. `.pkgmeta` lists what's left out of the zip. Pushing a version tag runs `.github/workflows/release.yml`: it runs the tests, builds the zip, attaches it to a GitHub release and uploads it to CurseForge and Wago.

One-time setup:

1. Create the project:
   - **Wago:** at addons.wago.io. The short project ID is what you need.
   - **CurseForge:** at authors.curseforge.com, with the Forever game version. The numeric project ID is what you need.
2. Add the project IDs to `Hallow.toc`:
   ```
   ## X-Wago-ID: abcd1234
   ## X-Curse-Project-ID: 123456
   ```
3. Add each site's API token as a repository secret: Settings > Secrets and variables > Actions, named `WAGO_API_TOKEN` and `CF_API_TOKEN`. You can also run `gh secret set WAGO_API_TOKEN`, which asks for the value.

Any site missing its ID or token is skipped. WowUp picks the addon up from Wago (or from CurseForge in the WowUp-CF edition). The `X-Wago-ID` / `X-Curse-Project-ID` lines also let it recognise copies people already installed by hand.

Each release:

1. Add notes to `CHANGELOG.md` and commit.
2. Tag and push:
   ```
   git tag v0.3.1
   git push origin v0.3.1
   ```
   The tag becomes the version shown in game.

Both sites ask for a licence when you create the project. There is no `LICENSE` file yet; add one before the first public release.
