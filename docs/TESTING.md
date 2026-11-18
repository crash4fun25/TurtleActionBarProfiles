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
- Two profiles on one character, three characters on one realm: no cross-talk.
- Addon disabled, re-enabled, `/reload`: no orphan frames, no duplicate minimap
  icon.

## Debug helpers

- Temporary `ABP_DEBUG` flag for verbose slot-by-slot output; must be off before
  commit.
- `/abp bounds` prints what the client reports: `GetNumActionBars`, `GetMaxActionButtons`, `HasBonusActionBar`, `C_ActionBar:GetNumBars`, and the slot limit ABP will use. Copy it into the field notes.
- `/dump` (SuperWoW) for `GetNumActionBars()`, `GetMaxActionButtons()`,
  `HasBonusActionBar()`, `GetCursorInfo()`, `GetCVar("autoSelfCast")`.
- Record the numbers you collect into `docs/COMPATIBILITY.md` field notes.

## Release gate

Before tagging a version: smoke matrix on two classes, load-path matrix,
persistence checks, TOC version bumped, `docs/` updated with the verified
numbers, and no `ABP_DEBUG` prints left in the tree.
