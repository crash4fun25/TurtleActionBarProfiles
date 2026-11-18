# Project goals

## Mission

Take the 2018 ActionBarProfiles addon (vanilla 1.12, written for Kronos/Emerald
Dream) and make it a dependable action-bar manager for OctoWoW, a Turtle WoW
core server running the patched 1.12.1 client. The addon must keep working for
players who have existing saved profiles, and must survive the modern client
mod stack (SuperWoW, ClassicAPI, VanillaHelpers).

Core feature set that must keep working:

1. Save the full action-bar layout for the character into a named profile.
2. Load a named profile, reporting anything that can no longer be placed.
3. List, remove, and load profiles from chat and from the minimap GUI.
4. A draggable minimap icon for the dropdown UI.

## Why adaptation is needed

The original code was written against one private server, one client, and the
vanilla name-string APIs. On OctoWoW the layout primitives differ:

- Action-bar count is dynamic (bonus bars, `HasBonusActionBar`), and the
  hardcoded `MAX_ACTIONS = 144` (`ActionBarProfiles.lua:5`) is unverified.
- Spell restore matches `name + " " + rank` against the spellbook
  (`ActionBarProfiles.lua:84-90`). Turtle WoW uses 3.x-style spell IDs and
  retuned ranks, so string matching is the fragile part of the addon.
- Items are restored by display name (`ActionBarProfiles.lua:97-124`), which
  breaks on reagents, named crafted goods, and items not in the bag.
- Macro restore depends on SuperWoW's `GetSuperMacroInfo`
  (`ActionBarProfiles.lua:151`), which is not a vanilla function.
- `SetCVar("autoSelfCast", 0)` is used to make `Pickup*` behave
  (`ActionBarProfiles.lua:30-31`), and its restore must be guaranteed.

## Milestones

- **M0 — Baseline.** Run the unmodified addon on OctoWoW. Record which bars
  exist, which save/load round-trips succeed, and every chat error printed.
  Output: `docs/COMPATIBILITY.md` "field notes" filled in.
  Probe surface: `/abp diag`, `/abp dump [profile]`, `/abp cursor`.
- **M1 — Correctness.** Runtime bar bounds, feature detection for SuperWoW,
  cursor cleanup on all paths, CVar restore on all paths, `string.gfind`
  preserved, single chat-print helper.
- **M2 — Persistence.** SavedVariables schema version key, migration, profile
  entries keyed by stable IDs (spell ID, item ID) with name fallback, respec
  and missing-spell reporting that names the slot.
- **M3 — Interface.** Slash-command parsing hardened (trim, quoting, `/abp
  help`), sorted profile list, GUI refresh after save/delete, minimap drag
  preserved, no frame leaking on UI load.

Status: the M1, M2 and M3 code is in the tree, and M4 was dropped as a goal.
M0 is half done offline: the SavedVariables on disk, the DLL string tables and the profile format are
recorded in `docs/COMPATIBILITY.md`, and the in-game rows stay open until `/abp diag` output is
pasted in from N'Zoth.
None of the three is done by the definition of done: the M1-M3 checklists in
`docs/TESTING.md` have to be run on N'Zoth and the numbers written into
`docs/COMPATIBILITY.md`. M3 has one extra gate — the split files
(`core.lua`, `commands.lua`, `gui.lua`) are not in the TOC, so the client is
still running the monolith.

## Non-goals

- Support for 2.x/3.x clients, Ace3, TBC/WotLK data formats.
- Bundling libraries, a saved-across-characters account vault, raid-wide
  profile sync, combat logging, damage meters.
- Replacing the minimap icon with a side bar, LDB, or a new config window.

## Definition of done

A change is done when: the in-game checklist in `docs/TESTING.md` passes for
the changed path; the compatibility table in `docs/COMPATIBILITY.md` reflects
reality; an existing player's `ABP_Layout` loads without data loss; and the
commit message states the scope in one imperative line.
