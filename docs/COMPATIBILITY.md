# Turtle WoW / OctoWoW compatibility notes

Facts below were verified inside this workspace (client tree + installed addons).
Anything not verified is marked **verify in game** and must not be treated as a
constraint until confirmed on the target client.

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

## Inherited-code inventory (what to change and why)

| Location | Issue | Required action |
| --- | --- | --- |
| `ActionBarProfiles.lua:5` | `MAX_ACTIONS = 144` is hardcoded | derive from `GetNumActionBars()` / `GetMaxActionButtons()`, **verify in game** |
| `ActionBarProfiles.lua:84` | `MAX_SKILLLINE_TABS` is the client's own misspelling | keep the name, do not "fix" it |
| `ActionBarProfiles.lua:84-90, 134-141` | spellbook index keyed by `name .. " " .. rank` | move to spell ID, keep rank string as fallback |
| `ActionBarProfiles.lua:97-105, 111-124` | equipped/bag items keyed by display name from a tooltip | use `GetInventoryItemID` / `GetContainerItemID`, keep tooltip name as fallback |
| `ActionBarProfiles.lua:149-152` | `PickupMacro` + `GetSuperMacroInfo` are SuperWoW-only | feature-detect; degrade to vanilla `PickupMacro(index)` path when absent |
| `ActionBarProfiles.lua:30-31, 80-81, 172` | `autoSelfCast` forced to 0, restored at the end | restore on every exit, including early returns and errors |
| `ActionBarProfiles.lua:140-141, 168-169` | unknown action is picked up then `ClearCursor()` | keep cursor cleanup on every branch |
| `ActionBarProfiles.lua:213` | profile key `UnitName .. " of " .. GetCVar("realmName")` | keep, since SavedVariables are per-realm in 1.12 |
| `ActionBarProfiles.lua:240-249` | `string.gfind` (Lua 5.0) | keep; add a shim only if shared code needs `gmatch` |
| `ActionBarProfiles.lua:249` | `for profileName in string.gfind(msg, "list")` matches any substring containing `list` | tokenize the command properly |
| `ActionBarProfiles.toc` | no `## Interface: 11200` line at all | add it as the first header line, keep SavedVariables names |
| `ActionBarProfiles.xml:79` | `<Onload>` (lowercase l) on `ABP_Tooltip` | use `<OnLoad>` |
| `ActionBarProfiles.xml:80` | `this:SetOwner(this, "ANCHOR_NONE")` — tooltip owns itself | set owner at use time, not at load |
| `ActionBarProfiles.xml:3` | icon parented directly to `Minimap` | verify drag behaviour after client updates, keep polar positioning math |

## Field notes (fill in during M0)

Record on the OctoWoW client, then commit the numbers here:

- `GetNumActionBars()`, `GetMaxActionButtons()`, `HasBonusActionBar()` for a
  Warrior, Druid, Paladin, Hunter, and a class with no bonus bar.
- `GetSuperMacroInfo("name", "texture")` — does it return nil for a missing
  macro, and does it exist at all without SuperWoW enabled?
- Spell rank naming for a retuned Turtle spell (does `GetSpellName` return the
  same rank string the tooltip shows?).
- Whether `PickupAction`/`PlaceAction` on bars 11+ is accepted by the client.

## Debug surface

Use the client's Lua console when available (SuperWoW `/dump`), e.g.
`/dump GetNumActionBars()`. If no console command is available, add a temporary
`ABP_Print` debug line behind a `ABP_DEBUG` flag and remove it before commit.
