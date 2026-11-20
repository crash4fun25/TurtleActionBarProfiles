# Testing

There is no automated test and no Lua toolchain on this machine. Every check is
in game, in the live addon folder. Test on a character you can wreck, on the
`N'Zoth` realm, with the mod stack loaded.

## Preflight

1. `git status` clean, `git log -1` shows your baseline.
2. `/reload` after edits; the addon loads with no red errors in chat.
   A **folder rename needs a client restart**, not `/reload`: the addon list is built at login.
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
| `/abp load other` right after loading another profile | every slot the loaded profile does not have is empty, every slot whose entry could not be placed is empty too, and the summary line reports placed, emptied, not-available (with how many of those were emptied) and would-not-empty |
| `/abp check test` and `/abp inspect` before any load | bars unchanged, `GetCVar("autoSelfCast")` unchanged, `/abp cursor` empty: both probes read state and move nothing |
| Logout/login | icon position and profiles intact |
| After the rename to `TurtleActionBarProfiles` | the addon list shows `Turtle ActionBarProfiles`, the icon draws from `Interface\AddOns\TurtleActionBarProfiles\Images\abp`, and `/abp list` shows the profiles saved before the rename (the saved file is `SavedVariables/TurtleActionBarProfiles.lua`) |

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
  No red string error means the Lua 5.0 path holds: `ABP_RankNumber` (`ActionBarProfiles.lua:210`) reads
  the rank number with `string.find`, and a rank entry loads through the rank-number key with no
  name-only warn.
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
  `Slot 34 (bar 3, position 10): spell "X Rank 2" is not learnt at the moment, so the slot is empty now.`,
  naming slot, bar and position, and the button is empty afterwards.
- One profile with a missing item, a missing macro and an unlearned spell: all three slots are empty, the
  summary line's counts match the number of warn lines, and `/dump GetCursorInfo()` shows an empty cursor.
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

## M4 checks (profile switching, run with the smoke matrix)

The bug is a slot that the loaded profile does not have keeping its old action. These checks are the
definition of that fix.

- `/abp save full`, then empty slots 5, 10 and 20 by hand, then `/abp save sparse`: `/abp load sparse`
  prints `3 slot(s) emptied`, those slots are empty, and every other slot is where `full` put it.
- `/abp load full` straight after: slots 5, 10, 20 are re-filled from the profile, nothing else changes.
- Switch `full` → `sparse` → `full` three times: the bars end in the state of the first `full` load, with
  no extra actions, and each summary line reports the same counts.
- `/abp cleartest 12` on a slot holding an item, then on a spell slot, then on a macro slot. Paste each
  block into the capture block in `docs/COMPATIBILITY.md`. The attempt that prints `HasAction = nil` is the
  technique the load path relies on; drop the attempts that never work from `ABP_EmptySlotAction`.
  Attempt 4 (the `PickupSpell` swap) is probe-only and stays out of the load path: a client that accepts
  that swap would write a bar action into the spellbook.
- `/abp cleartest` on an item slot with the bags full: chat names the slot as would-not-empty, `/abp cursor`
  shows an empty cursor, and the item is still on the bar.
- `/abp cleartest` on an item slot with a free bag slot: the slot empties, the item is in a bag slot, and
  nothing is destroyed.
- A profile whose entry is an unlearned spell, a missing macro, or an item nobody owns: the load first looks
  for that very action on the bars, and moves it when it sits on a button the profile has no entry for; when
  nothing has it the slot is emptied and the line says so. `/abp cursor` is empty afterwards either way.
- `autoSelfCast` ON before switching profiles: after the load, `GetCVar("autoSelfCast")` is back to its
  prior value.
- `/abp check sparse` before loading it: every stored entry prints the target a load lifts it from (book
  slot, macro index, equipped slot, bag and slot, or another action-bar button) and the resolver path, and the
  entry a load cannot place prints the reason and says the load empties that slot. The trailing
  `check "sparse":` counts match the warn lines.
- `/abp inspect` on the two slots a player sees as duplicated: both lines print the same texture, and the
  `shared texture` warn names both slots. Slot numbers make it a range, so `/abp inspect sparse 51 52` is
  the two-slot read.
- After `/abp load sparse`, chat prints `same action (X) in 2 slots: slot A, slot B (profile has nothing
  here)` for every pair the profile did not plan, and `slot N keeps X, the profile wants Y` for a slot the
  profile wants in a different shape. The `unplanned` count on the summary line equals those warn lines.
- Rank drift: save a spell at a rank the book no longer has, then load. A rank-number key match places
  silently; a name-only match prints `matched the book by name only` and the summary counts one spell.
- `/abp load frost` on a profile stored with 0 ids: the load prints `gained N stable ID(s)`, `/abp dump
  frost` shows the ids, and the next load resolves those slots by id with no name-only warns.
- `/abp check` and `/abp inspect` on the character with the duplicates, then `/abp cursor`: bars, CVar and
  SavedVariables untouched, cursor empty. The probes read state and cannot move an action.
- `/abp load test` twice in a row: the second load reports the same counts, moves nothing that was already
  right, and leaves the cursor empty.
- Switch `full` → `other` → `full` with an item that is carried for `full` and sits on a button for `other`:
  chat prints `was moved from slot N (bar b, position p), the only place the client had it`, and the item is
  back on the wanted button.
- A profile that wants the same item in two buttons: one button gets it, the other is emptied and the line
  names the other slot and says one stack sits on one button.
- The wanted item in the bank with the bank window open: the warn line names `bank bag N, slot M` instead of
  only saying the bags do not have it.
- Target button holds an item and the bags are full: the line says no bag slot is empty, the item is still on
  the character afterwards, and nothing is destroyed.
- Start `/abp save test` or `/abp load test` with an item on the cursor: the cursor is cleared first, the item
  returns to where it came from, and the dragged action is not filed into the profile.

## Load-path matrix (run for M2 changes)

- Save with a bag item, an equipped item, and a macro on the bars; reload UI;
  load profile. All three must return to the same slots.
- Empty bag, item on cooldown, item not present: chat reports the slot and empties it, and the cursor is
  empty afterwards (`/dump GetCursorInfo()` shows nothing).
- Spell that is not learned (talent respec): chat names the missing spell, no
  cursor left on the screen.
- `autoSelfCast` ON before load: after load, `GetCVar("autoSelfCast")` is
  restored to its prior value.
- Bars beyond the standard 10 (bonus bar / extra bars): save/load touches only
  buttons that exist.
- A profile that is a subset of the current bars: every slot the profile does not have is empty, and the
  slots the client would not empty are named in chat and counted.
- The same action in two slots after a switch: `/abp inspect` prints the shared texture for both slots, the
  load's `same action` warn names both, and the unplanned count is the number of slots the profile does not
  want.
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
  the cursor (`CursorHasItem`, `CursorHasSpell`, `CursorHasMoney`, `CursorHasMacro`,
  `DeleteCursorItem`). It is read-only and pcall-guarded, so a stock 1.12 client prints ABSENT rows.
- `/abp dump [profileName]` counts a stored profile (version, entries with `id`, plain strings,
  slot range) instead of dumping the table raw.
- `/abp cursor` is the cursor check after a save or load: `GetCursorInfo` when ClassicAPI is loaded,
  the vanilla `CursorHas*` probes when it is not. All four cursor kinds print, so a macro left on the
  cursor is visible.
- `/abp check [profileName]` is the read-only load plan: the source and resolver path for every entry the
  profile stores, the entries a load cannot place with the reason and the fact that the slot gets emptied, and
  the count of actions on the bars the profile does not want.
- `/abp inspect [profileName] [slot]` is the read-only slot read: texture, tooltip name+rank, ClassicAPI
  kind+id, the book index a load would place from, and the stored entry, with the textures two slots share
  printed as warns.
- `/abp cleartest [slot]` is the destructive slot probe: `HasAction` and the four cursor kinds printed
  before and after each clearing attempt, so the technique that empties a bar slot gets a number.
- Temporary `ABP_DEBUG` flag for verbose slot-by-slot output; must be off before commit.
- `/abp bounds` prints what the client reports: `GetNumActionBars`, `GetMaxActionButtons`, `HasBonusActionBar`, `C_ActionBar:GetNumBars`, and the slot limit ABP will use. Copy it into the field notes.
- `/dump` (SuperWoW) for `GetNumActionBars()`, `GetMaxActionButtons()`,
  `HasBonusActionBar()`, `GetCursorInfo()`, `GetCVar("autoSelfCast")`.
- Record the numbers you collect into `docs/COMPATIBILITY.md` field notes.

## Release gate

Before tagging a version: smoke matrix on two classes, load-path matrix,
persistence checks, TOC version bumped, `docs/` updated with the verified
numbers, and no `ABP_DEBUG` prints left in the tree.
