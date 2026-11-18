# Testing

There is no automated test and no Lua toolchain on this machine. Every check is
in game, in the live addon folder. Test on a character you can wreck, on the
`N'Zoth` realm, with the mod stack loaded.

## Preflight

1. `git status` clean, `git log -1` shows your baseline.
2. `/reload` after edits; the addon loads with no red errors in chat.
3. `/abp` prints the help block.

## Smoke matrix (run on every change)

| Step | Expected |
| --- | --- |
| `/abp save test` | confirmation message, no "nil" errors |
| Move one spell manually, then `/abp load test` | layout returns exactly, including the moved spell |
| `/abp list` | `test` listed |
| `/abp remove test` | confirmation, `test` gone from `/abp list` |
| Minimap icon click | dropdown opens, profiles listed |
| Minimap icon right-drag | icon follows the cursor, position persists after `/reload` |
| Logout/login | icon position and profiles intact |

## M0 checks (the baseline run)

The point is measurement, not fixing. Paste every result into the capture block in
`docs/COMPATIBILITY.md`, and write down every red chat line with the file and function that raised.

- `/abp diag` on a Warrior in a stance and out of it, a Druid in each form, a Paladin with an aura
  up, a Hunter with a trap, and one class with no bonus bar. The bars, the slot limit, the frame
  families and the highest slot the client accepts all come out of this run.
- `/abp save test` then `/abp dump test`: entry counts, `version`, how many entries carry `id`, the
  slot range. Compare a rank string against the tooltip on a Turtle-retuned spell.
- `/abp load test` then `/abp cursor`: cursor empty, `GetCVar("autoSelfCast")` back to its prior value.
- A profile from the original addon (no `version`, items as plain strings): `/abp load` prints the
  migration line, the layout returns, and a second `/abp dump` shows `version = 2`.
- `/abp save test` with SuperWoW and ClassicAPI disabled: the fallbacks carry it, no red error.
- `../ActionBarProfiles_bak` is the unmodified reference copy. One save/load pair of it on a
  character you can wreck is the baseline the rest of the milestones are measured against.

## M1 checks (run with the smoke matrix)

- `SetCVar("autoSelfCast", 1)` then `/abp save test`: `GetCVar("autoSelfCast")`
  is back to `1` afterwards, and `/abp load test` leaves it at `1` as well.
- Load a profile that contains a spell you have not learned, a macro that does
  not exist, and an item you do not own: every line names the slot, and
  `/dump GetCursorInfo()` (or `CursorHasItem()`) shows an empty cursor.
- `/abp save test` with the mod stack disabled (stock 1.12 behaviour): no red
  error, the save completes through the fallbacks.
- Bonus bar: save/load a class with a bonus bar and confirm only slots that
  exist are touched.

## M2 checks (run with the smoke matrix)

- `/abp save test` then `/dump` the profile: `version = 2`, spell entries carry
  `id`, item entries are tables with `name`, macros stay plain names.
- Legacy profile from the original addon (no `version`, items as strings):
  `/abp load test` prints the migration line, the layout returns, and the second
  `/dump` shows `version = 2`. Loading it twice gives the same placed count.
- Shuffle bag slots (move a bag item elsewhere), then `/abp load test`: the item
  returns to the same action slot through the ID path, not the name path.
- Unlearn a spell, then load: the report reads
  `Slot 34 (bar 3, position 4): spell "X Rank 2" is not learnt at the moment,`
  naming slot, bar and position, and the summary counts it as left as it was.
- One profile with a missing item, a missing macro and an unlearned spell: the
  summary line's counts match the number of warn lines, and
  `/dump GetCursorInfo()` shows an empty cursor.
- Save with an item that is not in the bags at save time: the profile stores a
  `name` with no `id`, and loading it uses the name fallback.
- Stock 1.12 with SuperWoW and ClassicAPI disabled: `/abp save test` and
  `/abp load test` complete through the name fallbacks, no red error.
- Save on one character and load on another in the same realm: no cross-talk,
  each profile carries its own `version`.

## M3 checks (run with the smoke matrix)

- The TOC loads `core.lua`, `commands.lua`, `gui.lua` before the XML, and
  `/abp help` output proves the split is running rather than the monolith.
- `/abp help` lists every command, including `/abp bounds` and the quoting line.
- `/abp save "frost mage"` then `/abp list`: the profile name keeps its space,
  carries no quotes, and the list is sorted.
- `/abp load` and `/abp remove` with no name: a warn, no action, no red error.
- `/abp listsave` and `/abp listsave`: no profile containing `list` is created,
  and the unknown-command warn names the word.
- Dropdown after `/abp save test` and after `/abp remove test`: the menu shows
  the new set on the next open, with no stale rows and no button pool overrun.
- `/reload` twice: exactly one minimap icon, one dropdown, one tooltip, and no
  `ABP_` global defined by two files.

## Load-path matrix (run for M2 changes)

- Save with a bag item, an equipped item, and a macro on the bars; reload UI;
  load profile. All three must return to the same slots.
- Empty bag, item on cooldown, item not present: chat reports the slot, cursor
  is empty afterwards (`/dump GetCursorInfo()` shows nothing).
- Spell that is not learned (talent respec): chat names the missing spell, no
  cursor left on the screen.
- `autoSelfCast` ON before load: after load, `GetCVar("autoSelfCast")` is
  restored to its prior value.
- Bars beyond the standard 10 (bonus bar / extra bars): save/load touches only
  buttons that exist.
- Class coverage: Warrior (stances), Druid (forms), Paladin (auras), Hunter
  (traps), plus one class with no bonus bar.

## Persistence checks

- `ABP_Layout` from the original addon loads with the new code, and the new
  code can save into the same table.
  Check `/dump ABP_Layout[UnitName("player") .. " of " .. GetCVar("realmName")]`
  after load: keys are the profile names only, no extra schema keys.
- Two profiles on one character, three characters on one realm: no cross-talk.
- Addon disabled, re-enabled, `/reload`: no orphan frames, no duplicate minimap
  icon.

## Debug helpers

- `/abp diag` prints one line per field-note row: API presence, bar frames, slot coverage,
  `GetSpellName` returns, the two item-ID forms, `GetActionInfo` on real slots, the macro probe and
  the cursor. It is read-only and pcall-guarded, so a stock 1.12 client prints ABSENT rows.
- `/abp dump [profileName]` counts a stored profile (version, entries with `id`, plain strings,
  slot range) instead of dumping the table raw.
- `/abp cursor` is the cursor check after a save or load: `GetCursorInfo` when ClassicAPI is loaded,
  the vanilla `CursorHas*` probes when it is not.
- Temporary `ABP_DEBUG` flag for verbose slot-by-slot output; must be off before commit.
- `/abp bounds` prints what the client reports: `GetNumActionBars`, `GetMaxActionButtons`, `HasBonusActionBar`, `C_ActionBar:GetNumBars`, and the slot limit ABP will use. Copy it into the field notes.
- `/dump` (SuperWoW) for `GetNumActionBars()`, `GetMaxActionButtons()`,
  `HasBonusActionBar()`, `GetCursorInfo()`, `GetCVar("autoSelfCast")`.
- Record the numbers you collect into `docs/COMPATIBILITY.md` field notes.

## Release gate

Before tagging a version: smoke matrix on two classes, load-path matrix,
persistence checks, TOC version bumped, `docs/` updated with the verified
numbers, and no `ABP_DEBUG` prints left in the tree.
