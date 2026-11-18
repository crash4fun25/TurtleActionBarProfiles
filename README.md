# ActionBarProfiles
Vanilla WoW (1.12) addon that saves and restores the layout of one's action bars.
This fork targets OctoWoW, a Turtle WoW core server on the patched 1.12.1 client
(SuperWoW + ClassicAPI).

`Created by Threewords of the guild "Vanguard"`

## Usage

`/abp` Prints a list of commands into the chat window.

`/abp help` Prints the same list plus the quoting rule.

`/abp save profilename` Saves current action bar layout under the name 'profilename'.

`/abp load profilename` Loads the action bar layout that has been previously saved under the name 'profilename'.

`/abp list` Lists all action bar profiles that have been saved for the character.

`/abp remove profilename` Deletes the saved profile 'profilename'.

`/abp bounds` Prints the action-bar limits the client reports, for the compatibility field notes.

`/abp diag` Prints the client facts recorded in `docs/COMPATIBILITY.md`: API presence, bar frames,
slot coverage, spell and item ID getters, `GetActionInfo`, the macro probe, and the cursor. Read-only.

`/abp dump profilename` Counts what a saved profile holds: `version`, how many entries carry an ID,
plain-string entries, and the slot range.

`/abp cursor` Prints the cursor state, the check to run after a save or a load.

## M0 field notes

`docs/COMPATIBILITY.md` has a field-notes section with a capture block. Run `/abp diag` on each class
the milestones care about, paste the output into that block, and the open rows get their numbers.

Profiles are stored per character in `ABP_Layout` with a schema version. Spells and items are keyed
by spell ID / item ID, with the display name kept as the fallback for clients without SuperWoW or
ClassicAPI. Profiles written by the original addon load as version 1 and are migrated on the first
successful load.

## GUI

The addon also has a basic GUI that can be accessed via the MiniMap icon, and looks like the following:
![Image of ABP GUI](https://i.imgur.com/AL5w5HE.png)

## Project docs

- `AGENTS.md` — agent guidelines: working rules, conventions, non-goals.
- `docs/GOALS.md` — mission, milestones, definition of done.
- `docs/COMPATIBILITY.md` — verified API facts and inherited-code issues.
- `docs/CONVENTIONS.md` — code, TOC, SavedVariables, and git conventions.
- `docs/TESTING.md` — in-game checklist, the release gate.
