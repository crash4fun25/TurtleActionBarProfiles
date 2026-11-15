# AGENTS.md — ActionBarProfiles

Agent-facing guidelines for this repo. Read `docs/GOALS.md` for scope and
`docs/COMPATIBILITY.md` for API facts before writing code.

## Goal

Adapt the inherited 1.12 ActionBarProfiles addon so it runs correctly on the
OctoWoW server (Turtle WoW core, client 1.12.1 with SuperWoW + ClassicAPI), then
extend it: stable ID-based restore, safe action-bar bounds, versioned
SavedVariables, and a cleaner GUI.

## Ground truth for this workspace

- This repo **is** the live addon folder
  (`Interface/AddOns/ActionBarProfiles`). Every edit is deployed on the next
  `/reload`. Never edit files you do not intend to ship.
- `ActionBarProfiles_bak` is a read-only reference copy of the original. Do not
  touch it.
- Target client: 1.12.1. Loaded DLLs include `SuperWoWhook.dll`,
  `ClassicAPI.dll`, `VanillaHelpers.dll`, `VanillaFixes.dll`, `nampower.dll`.
- Target server/realm: `play.octowow.st`, realm `N'Zoth` (Turtle WoW core fork).
- Lua is **5.0**: `string.gfind` exists, `string.gmatch` does not, `getglobal`
  and `mod` exist, `this` and `event` are implicit script globals.
- SavedVariables: `ABP_Layout`, `ABP_ButtonPosition` (`ActionBarProfiles.toc:5`).
- No `lua`, `luac`, `luacheck`, or `xmllint` on this machine. Verification is
  in-game, not static.

## Working rules

1. Write for 1.12 Lua semantics. If a helper needs `gmatch`, shim it the way
   `../pfQuest/compat/client.lua:5` does (`local gfind = string.gmatch or
   string.gfind`).
2. Feature-detect, never version-detect. Guard non-vanilla APIs with existence
   checks (`if GetSuperMacroInfo then ... end`) and fall back to vanilla
   behaviour when they are absent.
3. Never hardcode action-bar limits. Read them at runtime
   (`GetNumActionBars()`, `GetMaxActionButtons()`, ClassicAPI `HasBonusActionBar`).
   The inherited `MAX_ACTIONS = 144` (`ActionBarProfiles.lua:5`) is unverified.
4. Cursor discipline: every `Pickup*` path ends in `PlaceAction` or
   `ClearCursor`, on success *and* failure. No half-picked-up cursor state.
5. Restore CVars exactly as found. `autoSelfCast` is forced to 0 during
   save/load (`ActionBarProfiles.lua:30-31`); keep the restore on every exit,
   including error paths.
6. SavedVariables are player data. Add a schema version key, migrate forward on
   load, never invalidate an existing `ABP_Layout` table.
7. Keep global pollution low: `local` for state, one `ABP_` namespace for
   globals, no re-entrancy tricks around `UIDropDownMenu`.
8. No bundled libraries (no Ace2, FuBar, Tablet). The addon stays
   dependency-free; SuperWoW and ClassicAPI are client features, not vendored
   libs.
9. Prefer IDs over name strings for restore: ClassicAPI `GetInventoryItemID`,
   `GetContainerItemID`, and SuperWoW's `GetSpellName`, which returns a spell ID
   as its 3rd value (`../SuperAPI/SuperAPI.lua:113`). Keep name matching only as
   the fallback path.
10. UI stays XML-declared (`ActionBarProfiles.xml`) plus Lua frames for dynamic
    bits. The minimap icon keeps right-button drag positioning.
11. Preserve the MIT `LICENSE` text and the original author credit
    (`ActionBarProfiles.toc:3`). New authors go below the original line.
12. Markdown in this folder ships inside the addon. Keep docs out of the TOC and
    keep the docs set small.

## Code conventions

- Prefix every addon global with `ABP_`; frame names are `ABP_<Purpose>` (for
  example `ABP_DropDownMenu`).
- TOC header order: `## Interface: 11200`, Title, Author, Notes, Version,
  SavedVariables, then every `.lua`/`.xml` in load order.
- Tabs for XML, 4-space indent for Lua, single-file layout until size forces a
  split.
- Chat output goes through one helper (`ABP_Print`), not scattered
  `DEFAULT_CHAT_FRAME:AddMessage` calls.
- Comments explain **why** (server quirks, API gaps), not what a line does.
- Commit messages: `scope: imperative summary`, one logical change per commit
  (e.g. `save: read bar count at runtime`).

## Verification

No automated tests exist. Every change is verified in game against the checklist
in `docs/TESTING.md`, and that checklist is the definition of done. Minimum smoke
test: `/reload`, `/abp list`, `/abp save test`, `/abp load test`,
`/abp remove test`, minimap icon click and right-drag.

## Non-goals

- No 2.x/3.x client support, no Ace3 rewrite, no localisation, no combat
  logging, no WeakAuras-style import format.
- No CI, no lint toolchain installation, no split into multiple addon folders.

## When in doubt

Ask "does this work on a stock 1.12 client with no SuperWoW?" If not, gate the
feature. Ask "does this destroy a player's saved layout?" If yes, add versioning
and migration before shipping.
