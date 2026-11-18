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
| `## SavedVariables` land in the **account** folder on this client | `WTF/Account/CRASH4FUN/SavedVariables/ActionBarProfiles.lua`; `## SavedVariablesPerCharacter` addons land under `WTF/Account/CRASH4FUN/N'Zoth/Guthlaf/SavedVariables/` |
| No Lua syntax checker exists in this workspace | no `lua`, `luac`, `luacheck` on the machine; verification is `/abp diag` in game plus the block-balance check used during editing |

## Inherited-code inventory (what to change and why)

`Status` is the state after M3. A **fixed** row means the code path exists; it is only done once
the matching row in `docs/TESTING.md` passes on N'Zoth, and a row marked **not deployed** means
the code is in a file the TOC does not load.

| Location | Issue | Required action | Status |
| --- | --- | --- | --- |
| `ABP_ActionSlotLimit()` (`ActionBarProfiles.lua:34`) | `MAX_ACTIONS = 144` was hardcoded, and `GetMaxActionButtons` is absent here | probe `GetMaxActionButtons`, `GetNumActionBars`, `C_ActionBar` before calling; floor at 120 | **fixed M1**, bar counts per class still **verify in game** |
| `ABP_ScanSpellBook()` (`ActionBarProfiles.lua:114`) | `MAX_SKILLLINE_TABS` is the client's own misspelling | keep the name, do not "fix" it | **kept** |
| `ABP_ScanSpellBook`, `ABP_LoadProfileBody` | spellbook index keyed by `name .. " " .. rank` | spell ID is the primary key; `name rank` and name-only stay as fallbacks | **fixed M2**, spell IDs from `GetSpellName` **verify in game** |
| `ABP_ScanItems`, `ABP_LoadProfileBody` | equipped/bag items keyed by display name from a tooltip | item ID is the primary key, `GetInventoryItemID`/`GetContainerItemID`; tooltip name is the fallback | **fixed M2**, ID getter signatures **verify in game** |
| `ABP_Layout[player][profile]` | no schema stamp, items stored as plain strings, so the format is guessed | stamp `version = 2` on save; read untagged stores as version 1 and normalise them on load (`ABP_MigrateStore`, `ActionBarProfiles.lua:321`) | **fixed M2** |
| `ABP_InventoryItemID`, `ABP_ContainerItemID` (`ActionBarProfiles.lua:85`) | 3.x passes the unit, 1.12-era addons do not; signature unknown here | call under `pcall`, 2-arg form first, then 1-arg; nil result falls back to names | **verify in game** |
| `ABP_ActionInfoTypeAndID` (`ActionBarProfiles.lua:101`) | ClassicAPI reports an action slot's type and ID; return shape unverified on this client | trust it only when the type string is `spell`/`item` and the ID is numeric; spell IDs are accepted only if present in the book | **verify in game** |
| `ABP_SlotLabel` (`ActionBarProfiles.lua:79`) | slot reports used a bare number, unreadable for a 10-bar layout | reports name the slot as `slot (bar, position)` from the runtime 12-per-bar geometry | **fixed M2** |
| `ABP_LoadProfileBody` macro branch | `PickupMacro` + `GetSuperMacroInfo` are SuperWoW-only | feature-detect, degrade to `GetMacroIndexByName` when absent | **fixed M1** |
| `ABP_SaveProfile`, `ABP_LoadProfile` | `autoSelfCast` forced to 0, restored only on the happy path | `pcall` around the body, restore after every exit | **fixed M1** |
| `ABP_ClearCursor`, `ABP_ReturnSlotAction` | cursor left on some pickup paths | probe `GetCursorInfo` (ClassicAPI) then `CursorHasItem/Spell/Money`, clear after every save/load | **fixed M1** |
| profile key `UnitName .. " of " .. GetCVar("realmName")` | this client writes `ABP_Layout` into the **account** folder, so the key is the only thing separating accounts, realms and alts | keep the realm half | **kept** |
| `ABP_SlashCommand` | `string.gfind` (Lua 5.0) | keep; shim `local gfind = string.gmatch or string.gfind` | **fixed M1** |
| `ActionBarProfiles.toc` | no `## Interface: 11200` line at all | add it as the first header line, keep SavedVariables names | **fixed M1** |
| `ABP_SlashCommand` | `gfind(msg, "list")` matches any substring containing `list` | tokenize the command properly | **fixed M3** (`commands.lua:39`), **not deployed**: the TOC loads no `commands.lua` |
| `ActionBarProfiles.toc` | loads only the monolith, so `core.lua`, `commands.lua` and `gui.lua` never run | load `core.lua` → `commands.lua` → `gui.lua` → `ActionBarProfiles.xml`, then delete the duplicated bodies from `ActionBarProfiles.lua` | **open** |
| `ActionBarProfiles.xml` | `<Onload>` (lowercase l) on `ABP_Tooltip` never ran | drop the load-time script; owner is set at use time with `UIParent` | **fixed M1** |
| `ActionBarProfiles.xml` | tooltip owned itself (`this:SetOwner(this, ...)`) | set owner at use time | **fixed M1** |
| `ActionBarProfiles.xml:3` | icon parented directly to `Minimap` | verify drag behaviour after client updates, keep polar positioning math | **verify in game** |

`/abp diag`, `/abp dump` and `/abp cursor` are the M0 probe surface: they produce the numbers the
field notes below ask for, in game, one paste per class.

## Field notes (M0 baseline)

Rows below are filled from this workspace: the DLL string tables, `WTF/Config.wtf`, and the
SavedVariables on disk. Rows marked **in game** take their number from `/abp diag`, `/abp dump`
and `/abp cursor`; paste the chat output into the capture block at the end of this section.

### SavedVariables as they are on disk

| Fact | Value |
| --- | --- |
| `## SavedVariables` land in the **account** folder, not the realm folder | `WTF/Account/CRASH4FUN/SavedVariables/ActionBarProfiles.lua` |
| `## SavedVariablesPerCharacter` land in the character folder | `WTF/Account/CRASH4FUN/N'Zoth/Guthlaf/SavedVariables/` holds pfQuest, SuperAPI, Rabuffs, ClassToolkit, StatCompare |
| Consequence for ABP | `ABP_Layout` is account-wide on this client, so `UnitName .. " of " .. GetCVar("realmName")` is the only thing separating realms, accounts and alts |
| Player key on disk | `"Guthlaf of N'Zoth"` |
| `ABP_ButtonPosition` | `147.9974637974966` — the drag position is stored as a float and survives reload |
| profile `frost` | `version = 2`, 49 spells (0 with `id`), 9 items (0 with `id`), 0 macros, slots 1-72 |
| profile `arcane` | `version = 2`, 45 spells (all with `id`), 9 items (all with `id`), 2 macros as plain strings (`AR`, `AS`), slots 1-72 |
| legacy copy `ActionBarProfiles.lua.bak` (original addon) | items as plain display strings, spells as name+rank tables, no `version` key — that is the version-1 shape `ABP_MigrateStore` must read |
| highest slot used by a Mage | 72 = bar 6, position 12. Nothing above 72 on this character |
| second account | `WTF/Account/CRASH4FUN2/SavedVariables/ActionBarProfiles.lua` holds only `["Guthlafzug of N'Zoth"] = {}` — an empty table is the normal "no profiles" state |

### IDs the client hands over (offline, read out of the saved profile)

| Fact | Value |
| --- | --- |
| SuperWoW's third `GetSpellName` return is a numeric spell ID | Arcane Missiles R7 = 10212, Blink = 1953, Fireball R11 = 10151, Teleport: Theramore = 49361, Swift Dawnsaber = 23220 |
| ClassicAPI `GetContainerItemID` returns numeric item IDs | Hearthstone = 6948, Superior Healing Potion = 3928, Superior Mana Potion = 13443, Mana Ruby = 8008, Robe of the Archmage = 14152 |
| Turtle rank strings | `Rank N` on class spells, plus non-numeric ranks on the bars: `Toy`, `Artisan`, `Expert`, `Racial`. A `name .. " " .. rank` key must accept all of them |
| ID coverage is not uniform across saves | `frost` has no ids, `arcane` has every id. The ID path works on this client; entries without ids stay restorable through the name fallback |

### API presence (offline, exact matches in the DLL string tables)

| API | Evidence | Status |
| --- | --- | --- |
| `GetMaxActionButtons` | no exact match in `WoW.exe`, `ClassicAPI.dll`, `SuperWoWhook.dll`, `VanillaHelpers.dll` | nil, and the chat error is already recorded |
| `GetNumActionBars` | no exact match in any of them | **in game**: `/abp diag` |
| `C_ActionBar.GetNumBars` | ClassicAPI lists `EnableActionRangeCheck`, `GetSpell`, `GetItemActionOnEquipSpellID`, `IsStackableAction`, `IsMacroActionWithShowTooltip` — no `GetNumBars` | absent, so `ABP_ActionSlotLimit` runs on the 120-slot floor |
| `HasBonusActionBar` | ClassicAPI string: "Returns 1 if a bonus action bar is active, for example in a stance or form." | present. Its value tracks stance/form, so the ABP slot limit is stance-dependent |
| `GetActionInfo`, `GetContainerItemID`, `GetInventoryItemID`, `GetCursorInfo`, `C_ActionBar`, `C_SpellBook`, `C_Spell`, `C_Macro`, `GetSpellInfo`, `GetItemSpell` | exact match in `ClassicAPI.dll` | present |
| `GetSuperMacroInfo` | no `Macro` symbol in `SuperWoWhook.dll` (only `macron` texture names) and none in `ClassicAPI.dll` | **in game**: `/abp diag` macro lines |
| `PickupMacro`, `GetMacroInfo`, `GetMacroIndexByName`, `GetActionText`, `GetActionTexture`, `GetSpellTabInfo`, `GetSpellName`, `GetContainerItemLink`, `GetInventoryItemLink`, `GetAddOnInfo`, `GetNumAddOns`, `GetAddOnEnableState`, `SetCursor` | exact match in `WoW.exe` | vanilla present |

### Rows still open

| Row | Command that fills it |
| --- | --- |
| bars per class: `GetNumActionBars`, `HasBonusActionBar`, `C_ActionBar.GetNumBars`, ABP slot limit, frame families | `/abp diag` on a Warrior, Druid, Paladin, Hunter, and one class with no bonus bar |
| slot index the ClassicAPI bonus bar starts at | `/abp diag` on a class with a bonus bar: the `HasAction non-nil` line and the `frame family` lines |
| `GetActionInfo` return shape and whether the ID is numeric | `/abp diag` macro-slot and non-macro-slot lines |
| which `GetInventoryItemID` form the client answers | `/abp diag` `GetInventoryItemID(player,1)` and `GetInventoryItemID(1)` lines |
| `GetSuperMacroInfo` without SuperWoW, and for a missing macro | `/abp diag` macro lines: ABSENT, RAISED, or nil |
| rank string vs tooltip for a retuned Turtle spell | `/abp save test`, `/abp dump test`, compare the stored rank with the tooltip |
| spell ID survives a talent respec | respec, then `/abp load test` — the report names the slot and the ID path finds the book index |
| cursor empty after a save and a load | `/abp load test` then `/abp cursor` |
| legacy profile migration | copy a version-1 profile in, `/abp load` it: migration line prints, `/abp dump` shows `version = 2` and ids |

### Capture block

Paste one `/abp diag` block per class tested, plus the `/abp cursor` line after a load, so the rows
above get numbers without re-running the probes:

```text
(paste here)
```

## Debug surface

`/abp diag` is the permanent M0 probe: read-only, one chat line per field-note row, pcall-guarded so
a client without SuperWoW or ClassicAPI prints ABSENT instead of raising. `/abp bounds` is the short
version for the slot-limit rows, `/abp dump [profile]` counts a stored profile, `/abp cursor` is the
M1 cursor check. SuperWoW's `/dump` is still useful for one-off reads
(`/dump GetNumActionBars()`) when a value is not in the probe list.
