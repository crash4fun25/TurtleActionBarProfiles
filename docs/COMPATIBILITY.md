# Turtle WoW / OctoWoW compatibility notes

Facts below were verified inside this workspace (client tree + installed addons)
or in game on N'Zoth. Anything not verified is marked **verify in game** and must
not be treated as a constraint until confirmed on the target client.

## Verified environment

| Fact | Evidence |
| --- | --- |
| Server is OctoWoW, realm `N'Zoth` | `realmlist.wtf`, `WTF/Config.wtf` (`realmName "N'Zoth"`) |
| Addon version check is disabled | `WTF/Config.wtf` (`checkAddonVersion "0"`) |
| Client is modded 1.12.1 | `SuperWoWhook.dll`, `ClassicAPI.dll`, `VanillaHelpers.dll`, `VanillaFixes.dll`, `nampower.dll` in the client root |
| Lua 5.0 semantics | ecosystem shims, e.g. `../pfQuest/compat/client.lua:5` uses `string.gmatch or string.gfind` |
| SuperWoW extends `GetSpellName` to 3 returns (name, rank, **spellID**) | `../SuperAPI/SuperAPI.lua:113` |
| ClassicAPI exposes ID-based APIs | `ClassicAPI.dll` strings: `GetInventoryItemID`, `GetContainerItemID`, `GetActionInfo`, `HasBonusActionBar`, `C_ActionBar`, `C_SpellBook`, `C_Spell`, `C_Macro`, `GetCursorInfo` |
| TOC convention in this ecosystem | `## Interface: 11200` header, e.g. `../SuperAPI/SuperAPI.toc:1` |
| `GetMaxActionButtons` **does not exist** on this client | in game: `/abp save frost` printed `attempt to call global 'GetMaxActionButtons' (a nil value)` |
| `GetInventoryItemLink` / `GetContainerItemLink` are present | used in this tree: `../Rabuffs/RABuffs_queries.lua:63`, `../_LazyPig/LazyPig.lua:2018` |
| `GetCursorInfo` is not vanilla | `../Bagshui/Components/Bagshui.Cursor.lua:7` states 1.12 has no `GetCursorInfo` |
| Bar geometry neighbours agree: 12 buttons per bar frame | `../ClassToolkit/Spells.lua:150` lists `ActionButton`, `BonusActionButton`, `MultiBar*Button` at 12 each |

## Inherited-code inventory (what to change and why)

`Status` is the state after M1. `M2`/`M3` rows are deliberately left alone.

| Location | Issue | Required action | Status |
| --- | --- | --- | --- |
| `ABP_ActionSlotLimit()` (`ActionBarProfiles.lua:34`) | `MAX_ACTIONS = 144` was hardcoded, and `GetMaxActionButtons` is absent here | probe `GetMaxActionButtons`, `GetNumActionBars`, `C_ActionBar` before calling; floor at 120 | **fixed M1**, bar counts per class still **verify in game** |
| `ABP_ScanSpellBook()` (`ActionBarProfiles.lua:142`) | `MAX_SKILLLINE_TABS` is the client's own misspelling | keep the name, do not "fix" it | **kept** |
| `ABP_ScanSpellBook`, `ABP_LoadProfileBody` | spellbook index keyed by `name .. " " .. rank` | move to spell ID, keep rank string as fallback | **M2** |
| `ABP_ScanItems`, `ABP_LoadProfileBody` | equipped/bag items keyed by display name from a tooltip | use `GetInventoryItemID` / `GetContainerItemID`, keep tooltip name as fallback | **M2** |
| `ABP_LoadProfileBody` macro branch | `PickupMacro` + `GetSuperMacroInfo` are SuperWoW-only | feature-detect, degrade to `GetMacroIndexByName` when absent | **fixed M1** |
| `ABP_SaveProfile`, `ABP_LoadProfile` | `autoSelfCast` forced to 0, restored only on the happy path | `pcall` around the body, restore after every exit | **fixed M1** |
| `ABP_ClearCursor`, `ABP_ReturnSlotAction` | cursor left on some pickup paths | probe `GetCursorInfo` (ClassicAPI) then `CursorHasItem/Spell/Money`, clear after every save/load | **fixed M1** |
| profile key `UnitName .. " of " .. GetCVar("realmName")` | SavedVariables are per-realm in 1.12 | keep | **kept** |
| `ABP_SlashCommand` | `string.gfind` (Lua 5.0) | keep; shim `local gfind = string.gmatch or string.gfind` | **fixed M1** |
| `ABP_SlashCommand` | `gfind(msg, "list")` matches any substring containing `list` | tokenize the command properly | **M3** |
| `ActionBarProfiles.toc` | no `## Interface: 11200` line at all | add it as the first header line, keep SavedVariables names | **fixed M1** |
| `ActionBarProfiles.xml` | `<Onload>` (lowercase l) on `ABP_Tooltip` never ran | drop the load-time script; owner is set at use time with `UIParent` | **fixed M1** |
| `ActionBarProfiles.xml` | tooltip owned itself (`this:SetOwner(this, ...)`) | set owner at use time | **fixed M1** |
| `ActionBarProfiles.xml:3` | icon parented directly to `Minimap` | verify drag behaviour after client updates, keep polar positioning math | **verify in game** |

## Field notes (fill in during M0)

Record on the OctoWoW client, then commit the numbers here:

- `GetNumActionBars()`, `HasBonusActionBar()` for a Warrior, Druid, Paladin,
  Hunter, and a class with no bonus bar. (`GetMaxActionButtons` is already known
  to be nil.)
- `GetSuperMacroInfo("name", "texture")` — does it return nil for a missing
  macro, and does it exist at all without SuperWoW enabled?
- Spell rank naming for a retuned Turtle spell (does `GetSpellName` return the
  same rank string the tooltip shows?).
- Whether `PickupAction`/`PlaceAction` on slots past the visible bars is accepted
  by the client, and which slot index the ClassicAPI bonus bar starts at.

## Debug surface

Use the client's Lua console when available (SuperWoW `/dump`), e.g.
`/dump GetNumActionBars()`. If no console command is available, add a temporary
`ABP_Print` debug line behind a `ABP_DEBUG` flag and remove it before commit.
