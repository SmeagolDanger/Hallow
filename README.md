# Hallow

**A paladin buff helper for WoW: Forever.** A lantern above your chat lights up when a blessing, aura, seal or Righteous Fury needs casting, and picks the right blessing for each group member.

The lantern stays dim while everything is covered. When something needs casting, it lights up and shows exactly what to cast and on whom. **Click it, or press a key, and it casts that.**

## What it does

- **Picks a blessing for each group member.** It goes by class and role, and skips any blessing another paladin has already given them. Warriors and rogues get Might, casters get Wisdom, tanks and paladins (you included) get Kings.
- **Warns before your blessings run out.** The default is 5 minutes left, and you can change it.
- **Greater Blessings.** At level 52+ with Symbol of Kings, it swaps several casts on one class for a single Greater Blessing. It never suggests one that would wipe a different blessing you gave someone else in that class.
- **Your own buffs:**
  - your aura (it remembers the one you last used)
  - Righteous Fury, when you're the group's tank (or always, if you choose)
  - Oath of Light, if you have the Holy talent and you're the group's healer
- **One click per cast.** The lantern always holds the next cast. The rest of the queue sits beside it as small icons with names, and you can click any of them.
- **Bless people you meet.** Target a friendly player outside your group, and a button above their target frame offers a blessing. Click it, or bind a key, to buff them as you run past. It skips whatever they already have and offers the next blessing in their class's order. If your own blessing on them isn't the best choice, it offers to swap it. It steps aside during combat.
- **Seal bar.** A bar the size of your health and mana bars sits just right of your player frame. It drains as your seal runs out and turns red with "No seal" when you're fighting, or have an enemy targeted, without one. Click it to cast your seal.
- **Range aware.** Out-of-range targets are tinted red, and the lantern picks someone in range first.
- **Resurrects after a wipe.** Out of combat, the lantern offers Redemption on dead group members, healers first, then tanks. It skips anyone already being resurrected.
- **Watches your Symbol of Kings.** With Greater Blessings, the lantern shows how many you have left, and warns under the lantern and in chat when you're running low.
- **Stays quiet** while you're dead. Members who are offline or far away are skipped.

## How to use it

- **Left-click** the lantern or an icon to cast that buff.
- **Right-click** to snooze a blessing for 15 minutes. On a reminder for one of your own buffs (aura, Righteous Fury, Oath of Light), right-click dismisses it until you cast that spell again.
- **Drag** the lantern to move everything. You can lock it in settings.
- **Hover** the lantern and click the small gear to open settings.
- **Bind keys** under Key Bindings > AddOns > Hallow: "cast next", "bless your target" and "cast your seal".
- **Click the seal bar** to cast your seal.

## Settings

Open them from Options > AddOns > Hallow, with `/hallow`, or with the gear on the lantern.

- **Lantern:**
  - size and lock position
  - which way the other targets go, and how many to show
  - how visible it is when everything's up (or hidden completely)
  - a sound when it lights up
  - a 15-second preview to help you place it
- **Reminders:** turn each one on or off (aura, seal, Righteous Fury, Oath of Light and resurrect), choose the seal bar or a small seal button above the lantern, and choose how early to renew your blessings.
- **Blessings:** the target button on or off, a blessing order for each class, picked from a dropdown, when to use Greater Blessings, and when to warn about Symbol of Kings.

Default blessing order:

- Paladins, you included: Kings, then Might, then Wisdom
- Warriors and rogues: Might, then Kings
- Hunters, shamans, druids, priests, mages and warlocks: Wisdom, then Kings
- Tanks: Kings, then Might
- Healers: Wisdom first

Blessing of Kings is trained at level 20. Before that, an order that starts with Kings moves on to the next blessing.

## In combat

WoW: Forever doesn't let addons read buffs during combat. Hallow works with that:

- It keeps what it saw before the fight, and the timers keep counting down.
- Its buttons keep working mid-fight.
- The suggestions refresh when combat ends.
- The seal bar keeps counting down mid-fight if the game lets addons see your casts. If it can't tell, it shows `?`.

Every cast needs your click or key press. Hallow never casts on its own.

## Install

The easiest way is to search for **Hallow** in WowUp or the Wago app, with your WoW: Forever installation selected.

To install by hand, unzip the download into `World of Warcraft\_forever_\Interface\AddOns\`, so that you end up with `AddOns\Hallow\Hallow.toc`. Then restart the game.

## Notes

- Paladins only. On other classes it stays switched off.
- Made for WoW: Forever (1.60.1).
- Your last-used aura and seal are remembered per character. Layout settings are shared by all your characters.
- `/hallow status` prints what Hallow sees for your group. Include its output when you report a bug.
- MIT licence.
