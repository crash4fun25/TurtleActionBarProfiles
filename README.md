# ActionBarProfiles
Vanilla WoW (1.12) addon that saves and restores the layout of one's action bars.
This fork targets OctoWoW, a Turtle WoW core server on the patched 1.12.1 client
(SuperWoW + ClassicAPI).

`Created by Threewords of the guild "Vanguard"`

## Usage

`/abp` Prints a list of commands into the chat window.

`/abp save profilename` Saves current action bar layout under the name 'profilename'.

`/abp load profilename` Loads the action bar layout that has been previously saved under the name 'profilename'.

`/abp list` Lists all action bar profiles that have been saved for the character.

## GUI

The addon also has a basic GUI that can be acessed via the MiniMap icon, and looks like the following:
![Image of ABP GUI](https://i.imgur.com/AL5w5HE.png)

## Project docs

- `AGENTS.md` — agent guidelines: working rules, conventions, non-goals.
- `docs/GOALS.md` — mission, milestones, definition of done.
- `docs/COMPATIBILITY.md` — verified API facts and inherited-code issues.
- `docs/CONVENTIONS.md` — code, TOC, SavedVariables, and git conventions.
- `docs/TESTING.md` — in-game checklist, the release gate.
