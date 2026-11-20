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
| `SetAction` is a GameTooltip method, not an action-bar setter | `WoW.exe` string table puts `SetAction` in the tooltip block (`SetSpell`, `SetShapeshift`, `SetPetAction`, `SetAction`, `SetHyperlink`); `ClassicAPI.dll` puts it beside `GameTooltip:GetOwner` |
| `DeleteCursorItem` is vanilla 1.12, and it destroys the cursor item | `WoW.exe` string table cursor block, beside `ClearCursor` and `CursorHasItem/Spell/Money`; `../Bagshui/Bagshui.lua:700` aliases it to `ClearCursor` and drops the item's unique ID when it runs |
| `CursorHasMacro` is ClassicAPI | `ClassicAPI.dll` string table lists `CursorHasMacro` with `GetCursorInfo` and `UICursorType` |
| Lua 5.0 has no `string.match` (only `string.find`/`string.gfind`), and 1.12 addons shim `gfind` | `../pfQuest/compat/client.lua:5` shims `string.gmatch or string.gfind`; no 1.12-era addon in this tree calls `string.match` |
| `## SavedVariables` land in the **account** folder on this client | `WTF/Account/CRASH4FUN/SavedVariables/TurtleActionBarProfiles.lua`, copied from `ActionBarProfiles.lua` on the rename so the pre-rename `ABP_Layout` loads; `## SavedVariablesPerCharacter` addons land under `WTF/Account/CRASH4FUN/N'Zoth/Guthlaf/SavedVariables/` |
| the SavedVariables **file** is named after the **addon folder**, not the `## SavedVariables` names | `../pfQuest/pfQuest.toc:7` declares `pfQuest_questcache` and the file is `SavedVariables/pfQuest.lua`; `../TurtleMail/TurtleMail.toc:7` declares `TurtleMail_AutoCompleteNames`, file `TurtleMail.lua`. Renaming the folder renames the saved-data file, so the old file has to be copied to the new name before the first login |
| No Lua syntax checker exists in this workspace | no `lua`, `luac`, `luacheck` on the machine; verification is `/abp diag` in game plus the block-balance check used during editing |

## Inherited-code inventory (what to change and why)

`Status` is the state after M4. A **fixed** row means the code path exists; it is only done once the
matching row in `docs/TESTING.md` passes on N'Zoth, and a row marked **not deployed** means the code is
in a file the TOC does not load. The M4 rows (empty slots, duplicate reporting, the read-only plan probes)
are in the tree and still need their in-game numbers.

| Location | Issue | Required action | Status |
| --- | --- | --- | --- |
| `ABP_ActionSlotLimit()` (`ActionBarProfiles.lua:49`) | `MAX_ACTIONS = 144` was hardcoded, and `GetMaxActionButtons` is absent here | probe `GetMaxActionButtons`, `GetNumActionBars`, `C_ActionBar` before calling; floor at 120 | **fixed M1**, bar counts per class still **verify in game** |
| `ABP_ScanSpellBook()` (`ActionBarProfiles.lua:267`) | `MAX_SKILLLINE_TABS` is the client's own misspelling | keep the name, do not "fix" it | **kept** |
| `ABP_ScanSpellBook`, `ABP_SpellBookAddKeys` (`ActionBarProfiles.lua:224`), `ABP_LoadProfileBody` | spellbook index keyed by `name .. " " .. rank`, so a Turtle rank retune breaks the key | spell ID is the primary key; then the rank's number (`base#number` in `ABP_SpellBookRankToIndex`), then `name rank`, then name-only. Book names and stored names are normalised by `ABP_BaseSpellName` (`ActionBarProfiles.lua:201`) so `Name\nRank`, `Name: Rank 10` and a stored name+rank pair share one key | **fixed M2/M4**, the rank-number key surviving a retune **verify in game** |
| `ABP_RankNumber` (`ActionBarProfiles.lua:210`) | the first version read the rank number with `tostring(text):match(...)`, and Lua 5.0 has no `string.match` | `string.find` carries the `%d+` capture, and `string.sub` reads the digits back when the client's `find` returns only the indices, so the rank-number key works on both 5.0 return conventions | **fixed M4**, `find` return shape **verify in game** (a rank entry in `/abp dump test` must carry the number the book has) |
| `ABP_ScanItems`, `ABP_ResolveItemLocation` (`ActionBarProfiles.lua:496`), `ABP_LoadProfileBody` | equipped/bag items keyed by a display name read from a tooltip, and scanned once per load, so a location went stale as soon as the load moved anything | the item ID is read out of the item link (`ABP_ItemLinkParts`, `ActionBarProfiles.lua:193`) with the ClassicAPI getters as fallback, the fallback name key is the trimmed lower-case name (`ABP_ItemNameKey`, `ActionBarProfiles.lua:187`), and the scan re-runs for every item entry so a pickup never aims at a stale bag slot | **fixed M2/M5**, item link shape **verify in game** with the `/abp diag` `item link parse` line |
| `ABP_Layout[player][profile]` | no schema stamp, items stored as plain strings, so the format is guessed | stamp `version = 2` on save; read untagged stores as version 1 and normalise them on load (`ABP_MigrateStore`, `ActionBarProfiles.lua:853`); `ABP_FillMissingIDs` (`ActionBarProfiles.lua:879`) then writes ids into name-only entries from the scans the load just ran, so a version-2 stamp means the entries have ids | **fixed M2/M4**, id backfill on the profile with 0 ids (`frost`) **verify in game** |
| `ABP_InventoryItemID`, `ABP_ContainerItemID` (`ActionBarProfiles.lua:151`, `ActionBarProfiles.lua:161`) | 3.x passes the unit, 1.12-era addons do not; signature unknown here | call under `pcall`, 2-arg form first, then 1-arg; nil result falls back to names | **verify in game** |
| `ABP_ActionInfoTypeAndID` (`ActionBarProfiles.lua:168`) | ClassicAPI reports an action slot's type and ID; return shape unverified on this client | trust it only when the type string is `spell`/`item` and the ID is numeric; spell IDs are accepted only if present in the book | **verify in game** |
| `ABP_SlotLabel` (`ActionBarProfiles.lua:143`) | slot reports used a bare number, unreadable for a 10-bar layout | reports name the slot as `slot (bar, position)` from the runtime 12-per-bar geometry | **fixed M2** |
| `ABP_LoadProfileBody` macro branch, `ABP_ResolveMacroIndex` (`ActionBarProfiles.lua:486`) | `PickupMacro` + `GetSuperMacroInfo` are SuperWoW-only | feature-detect, degrade to `GetMacroIndexByName` when absent | **fixed M1** |
| `ABP_SaveProfile`, `ABP_LoadProfile` | `autoSelfCast` forced to 0, restored only on the happy path; a cursor already holding something from the player's own dragging was filed into the save | `pcall` around the body, restore after every exit, and `ABP_ClearCursor` before each body as well as after it | **fixed M1/M5** |
| `ABP_ClearCursor` (`ActionBarProfiles.lua:69`) | the `CursorHas*` probes miss a cursor holding a macro, and a macro left on the cursor swaps into the next slot `PickupAction` touches | call `ClearCursor()` blind, which is a no-op on an empty cursor; the probes print all four cursor kinds, `CursorHasMacro` included | **fixed M1**, `CursorHasMacro` presence **verify in game** |
| `ABP_ReturnSlotAction`, deleted (replaced by `ABP_EmptySlotAction`, `ActionBarProfiles.lua:113`) | "leave the slot as it is" was implemented as pick the slot up and drop the cursor. On this client that restores the slot, so a switched profile kept the actions the loaded profile did not have; on a client where `ClearCursor` discards, it destroyed the action | empty slots go through `ABP_EmptySlotAction`, verified with `HasAction`; an entry that cannot be placed now goes through the same clearing instead of leaving the previous profile's action behind | **fixed M4/M5**, which attempt empties a slot **verify in game** with `/abp cleartest` |
| `ABP_LoadProfileBody` empty-slot branch (`ActionBarProfiles.lua:917`) | slots with no entry in the loaded profile were left as found: the inherited retention bug | `ABP_EmptySlotAction` tries bag-swap (item actions only), then `ClearCursor`, then `DeleteCursorItem` guarded so a player item is never destroyed, and counts emptied slots against slots the client would not empty | **fixed M4**, which attempt empties a slot **verify in game** with `/abp cleartest` |
| `ABP_LoadProfileBody` unplaceable-entry branches (`ActionBarProfiles.lua:917`) | an unlearnt spell, a macro that does not exist and an item nobody carries each printed "leaving the slot as it is", which left the previous profile's action on a button the loaded profile does not want | resolve harder first (item links, a rescan per item entry, and the bars themselves as the last source in `ABP_FindActionOnBar`, `ActionBarProfiles.lua:471`), then empty the button through `ABP_ClearUnfilledSlot` (`ActionBarProfiles.lua:625`) and say why it is empty: the bank location, the same item wanted by a second slot, or a client that will not empty | **fixed M5**, verify in game after `/abp check` |
| `ABP_PlaceIntoSlot` (`ActionBarProfiles.lua:644`) | `PlaceAction` on a filled button is a swap, so the action the swap leaves on the cursor is what the next pickup in the loop inherits and a switch degraded slot by slot | empty the button, lift the entry, check the cursor before and after `PlaceAction`, then read the button back (`ABP_SlotHoldsEntry`, `ActionBarProfiles.lua:435`) before the slot counts as placed; one retry after a fresh resolve | **fixed M5**, whether `PlaceAction` swaps is still **verify in game** |
| `ABP_FindEmptyBagSlot` (`ActionBarProfiles.lua:99`) | a bag swap needs a free slot, and the bag count is a client global, not a constant | scan `NUM_BAG_SLOTS` (bag 0 = the bank-side slot) with `GetContainerNumSlots`/`GetContainerItemInfo`, and report would-not-empty when no slot is free | **fixed M4**, bag count on this client **verify in game** (`/abp diag` prints `NUM_BAG_SLOTS`) |
| `ABP_ReportDuplicateSlots` (`ActionBarProfiles.lua:699`) | a profile switch can leave the same action in two slots, and the old summary line never said so | group the bar by signature after every placement; a group the profile wants in every slot is planned, a group with a slot the profile does not want is printed as a warn and counted | **fixed M4**, which groups print **verify in game** |
| `ABP_BarSignature` (`ActionBarProfiles.lua:668`), `ABP_StoredKey` (`ActionBarProfiles.lua:685`) | a bar slot and a stored entry live in two namespaces (ClassicAPI kind+id, tooltip name+rank, macro text), so a duplicate is invisible to a naive compare | one key namespace, category-prefixed (`id#spell#`, `id#item#`, `macro#`, `key#`) so a spell ID and an item ID cannot compare equal, names normalised the same way the book keys are | **fixed M4**, key shape depends on the `ABP_ActionInfoTypeAndID` row above, **verify in game** |
| `ABP_SlotTooltip` (`ActionBarProfiles.lua:409`), `ABP_KeptActionLabel` (`ActionBarProfiles.lua:423`) | 1.12 has no name getter for an action slot, so "what is this slot holding" is unanswerable without a pickup | `SetAction` on the shared `ABP_Tooltip` under `pcall`, owner `UIParent`, so a probe reads a slot without moving anything and leaves no tooltip on screen | **fixed M4**, tooltip text shape (`Name: Rank 10` vs `Name\nRank`) **verify in game** |
| `ABP_SlotFact` (`ActionBarProfiles.lua:1287`) | two slots showing the same icon are only visible as the same texture path | `/abp inspect` prints `GetActionTexture` for every slot and lists the textures two slots share | **fixed M4**, `GetActionTexture` presence **verify in game** |
| `ABP_CheckProfile` (`ActionBarProfiles.lua:1469`), `ABP_Inspect` (`ActionBarProfiles.lua:1403`) | profile switching left duplicates with no way to read the plan before moving anything | read-only plan and per-slot compare: no pickup, no CVar, no SavedVariables write; the tooltip is the only state touched | **fixed M4**, the printed rows **verify in game** |
| `ABP_LoadProfile` summary line (`ActionBarProfiles.lua:1036`) | the summary counted placed and missing only, so a load that emptied nothing and left stale actions looked clean | counts placed (a button already holding exactly the wanted action counts as placed with no pickup), emptied, entries not available with how many of those slots were emptied, slots that would not empty, spells matched by name only, and actions the profile does not want | **fixed M4/M5**, counts must match the warn lines, **verify in game** |
| profile key `UnitName .. " of " .. GetCVar("realmName")` | this client writes `ABP_Layout` into the **account** folder, so the key is the only thing separating accounts, realms and alts | keep the realm half | **kept** |
| `ABP_SlashCommand` | `string.gfind` (Lua 5.0) | keep; shim `local gfind = string.gmatch or string.gfind` | **fixed M1** |
| `TurtleActionBarProfiles.toc` | no `## Interface: 11200` line at all | add it as the first header line, keep SavedVariables names | **fixed M1** |
| `ABP_SlashCommand` | `gfind(msg, "list")` matches any substring containing `list` | tokenize the command properly | **fixed M3** (`commands.lua:39`), **not deployed**: the TOC loads no `commands.lua` |
| `TurtleActionBarProfiles.toc` | loads only the monolith, so `core.lua`, `commands.lua` and `gui.lua` never run | load `core.lua` → `commands.lua` → `gui.lua` → `ActionBarProfiles.xml`, then delete the duplicated bodies from `ActionBarProfiles.lua` | **open** |
| `TurtleActionBarProfiles.toc` co-author line | the fields this client's TOC parser is known to read are Interface, Title, Author, Version, Notes, SavedVariables, SavedVariablesPerCharacter, Required/OptionalDeps; `## X-Co-Author:` is not one of them | keep the co-author below the original author line as an `X-` field, which the parser should skip | **verify in game**: the addon list must read `Turtle ActionBarProfiles`, version 1.2, with no load error |
| `ActionBarProfiles.xml` | `<Onload>` (lowercase l) on `ABP_Tooltip` never ran | drop the load-time script; owner is set at use time with `UIParent` | **fixed M1** |
| `ActionBarProfiles.xml` | tooltip owned itself (`this:SetOwner(this, ...)`) | set owner at use time | **fixed M1** |
| `ActionBarProfiles.xml:3` | icon parented directly to `Minimap` | verify drag behaviour after client updates, keep polar positioning math | **verify in game** |

`/abp diag`, `/abp dump` and `/abp cursor` are the M0 probe surface: they produce the numbers the
field notes below ask for, in game, one paste per class.
`/abp check` and `/abp inspect` add the read-only M4 surface (a load plan and a slot-by-slot
comparison), and `/abp cleartest` is the destructive probe for the slot-clearing rows.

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
| rank number key (`base#number`) surviving a Turtle retune | save a spell at a rank the book no longer has, `/abp load test`: the load places through the rank-number path with no name-only warn, and `/abp dump test` shows the stored rank number |
| id backfill on a profile with 0 ids | `/abp load frost`, then `/abp dump frost`: the load prints `gained N stable ID(s)` and the dump shows the ids |
| the key two slots compare with, for a slot the profile does not want | `/abp check test` before a load names the pair; after `/abp load test`, chat prints `slot N keeps X, the profile wants Y` and `same action (X) in 2 slots` |
| `GetActionTexture` presence, and the texture two duplicate slots share | `/abp inspect` on both slots: the same texture path on two lines, `ABSENT` if the getter is missing |
| tooltip name+rank shape (`SetAction`) vs the stored name+rank | `/abp inspect test 51`, then `/abp dump test`: the bar label and the stored label must read the same for the same spell |
| read-only guarantee of the new probes | `/abp check test` and `/abp inspect` on a character with duplicates, then `/abp cursor` and `GetCVar("autoSelfCast")`: bars unchanged, cursor empty, CVar unchanged |
| does `PlaceAction` on a filled slot leave the old action on the cursor | `/abp load test` over a full bar, then `/abp cursor`: a non-empty cursor is the swap behaviour, and it contaminates the next slot the loop picks up |
| the item link carries the ID and the name | `/abp diag` `item link parse (bag,pos)` line: a numeric id and the item name, not `nil` |
| a load finds an entry on the bars rather than in the bags | `/abp check` prints the source as a slot with path `bar`; after the load, chat prints `was moved from slot N, the only place the client had it` |
| an entry the client cannot place leaves the slot empty | a profile with an unlearnt spell: the warn line reads `so the slot is empty now`, the button is empty, and the summary counts the slot as emptied |
| the bank explains a missing item | bank open, `/abp load test`: the warn line names `bank bag N, slot M` |
| the same item wanted in two slots | `/abp load test`: the second slot names the first one and says one stack sits on one button |
| which call empties a bar slot: bag swap, `ClearCursor`, `DeleteCursorItem` | `/abp cleartest` on a slot holding an item, a spell and a macro; one paste per slot in the capture block |
| does the bag swap leave the item in an empty bag slot, nothing destroyed | `/abp cleartest` on an item slot with bags not full, then check the bags and `/abp cursor` |
| spell ID survives a talent respec | respec, then `/abp load test` — the report names the slot and the ID path finds the book index |
| cursor empty after a save and a load | `/abp load test` then `/abp cursor` |
| legacy profile migration | copy a version-1 profile in, `/abp load` it: migration line prints, `/abp dump` shows `version = 2` and ids |

### Capture block

Paste one `/abp diag` block per class tested, plus the `/abp cursor` line after a load, so the rows
above get numbers without re-running the probes:
Add one `/abp cleartest` block per slot type (item, spell, macro), and one `/abp check` plus
`/abp inspect` pair for the duplicated pair, so the M4 rows get numbers from the same paste.

```text
(paste here)
```

## Debug surface

`/abp diag` is the permanent M0 probe: read-only, one chat line per field-note row, pcall-guarded so
a client without SuperWoW or ClassicAPI prints ABSENT instead of raising. `/abp bounds` is the short
version for the slot-limit rows, `/abp dump [profile]` counts a stored profile, `/abp cursor` is the
M1 cursor check. SuperWoW's `/dump` is still useful for one-off reads
(`/dump GetNumActionBars()`) when a value is not in the probe list.
`/abp cursor` and `/abp diag` print all four cursor kinds, `CursorHasMacro` and `DeleteCursorItem`
included, so the ClassicAPI-only additions show as ABSENT on a stock client instead of raising.

`/abp check [profileName]` is the M4 plan probe: for each slot the profile has, the entry, the target a
load would place from (book slot, macro index, equipped slot, bag and slot) and the resolver path used
(id, ranknumber, name, index), plus every slot the bar is holding that the profile does not want.
Read-only: no pickup, no CVar, no SavedVariables write, so it runs on the character that has the
duplicates.

`/abp inspect [profileName] [slot]` is the M4 slot probe: texture, tooltip name+rank, ClassicAPI kind
and id, the book index a load would place from, and the stored entry for that slot, one line per slot.
Slot numbers are a range (`/abp inspect frost 51 52`), no numbers walks every slot with an action, and
textures shared between slots print as warns. Read-only, and it cannot move an action.

`/abp cleartest [slot]` is the destructive probe for the slot-clearing rows: one slot, every clearing
attempt in the order the load uses them, `HasAction` and the four cursor kinds printed before and after
each attempt: bag swap, `ClearCursor`, `DeleteCursorItem`, then the probe-only `PickupSpell` swap. It
removes that slot's action if any attempt works, so the slot number is required.
