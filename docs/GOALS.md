# Project goals

## Mission

Keep Turtle ActionBarProfiles a dependable action-bar manager on OctoWoW (Turtle WoW core,
patched 1.12.1 client with SuperWoW + ClassicAPI), for players who already have saved
profiles. The addon stays dependency-free.

Core set that must keep working:

1. Save the full action-bar layout into a named profile.
2. Load a named profile: place every entry, empty the slots the profile does not have,
   report what cannot be placed and any slot the client will not empty.
3. List, remove and load from chat and from the minimap GUI.
4. A draggable minimap icon for the dropdown UI.

## Shipped (closed goals)

The adaptation rewrite is in the tree, so the original goals are closed: runtime bar
bounds, feature detection, cursor and CVar cleanup on every exit, schema versioning with
migration, stable spell/item IDs with name fallback, load semantics that empty slots and
report duplicates, hardened slash parsing, and a dropdown that refreshes after save and
delete. Row-level detail is the inventory table in `docs/COMPATIBILITY.md`; `docs/TESTING.md`
is the checklist that proves each row. Nothing there is done until G2 runs on N'Zoth.

## Goals

- **G1 — Deploy the split.** The TOC loads only the monolith, so `core.lua`, `commands.lua`
  and `gui.lua` never run. Load `core.lua` → `commands.lua` → `gui.lua` → XML, then delete
  the duplicated bodies from `ActionBarProfiles.lua`.
- **G2 — Verify on N'Zoth.** Every checklist row in `docs/TESTING.md` and every field-note
  row marked **verify in game** is unproven. Paste the probe output into the capture block;
  the numbers decide which clearing attempts `ABP_EmptySlotAction` (`core.lua:120`) keeps.
- **G3 — Bug fixes, as G2 reports them.** These rows cannot be answered offline: which call
  empties a bar slot; whether `PlaceAction` on a filled slot leaves the old action on the
  cursor; the `SetAction` tooltip shape versus the stored name+rank; a bonus bar whose slot
  index starts above the 120-slot floor; `GetSuperMacroInfo` and `GetActionTexture` presence.
- **G4 — General improvements.** Small, and no new persisted state: `/abp diff A B` built
  from the existing read-only slot read, a confirm step before `/abp remove`, a GUI row
  naming the last profile loaded, and a help block that fits on one screen.
- **G5 — New features, considered before coded.** Only with feature detection, and only when
  a failure cannot destroy a saved layout: a pre-load snapshot profile that is restorable by
  name; copy a profile to another character on the account (`ABP_Layout` is account-wide on
  this client); a load bound to the gear worn, whose equip event is unverified in this
  ecosystem; auto-load at login. Each candidate gets a written pro/con note before code.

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
