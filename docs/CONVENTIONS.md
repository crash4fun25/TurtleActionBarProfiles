# Conventions

## Repo = deployment

The repo root is the addon folder inside the live client, so edits are live on
`/reload`. Consequences:

- Commit before editing a lot. Roll back with `git checkout -- <file>`.
- Never add scratch files (`test.lua`, `notes.txt`) that would load inside the
  client; keep experiments in `docs/notes/` as `.md`, which the client ignores.
- `Images/abp.tga` is the minimap icon. The client reads both TGA and BLP;
  keep the shipped TGA so the diff stays asset-free.

## Layout

The split is the layout, and the TOC must load every file in it:

- `ActionBarProfiles.toc` — header + load order: `core.lua`, `commands.lua`,
  `gui.lua`, then `ActionBarProfiles.xml`
- `core.lua` — bar-geometry probes, save/load, persistence, migration
- `commands.lua` — slash parsing and dispatch
- `gui.lua` — minimap icon, dropdown, save popup
- `ActionBarProfiles.xml` — frame declarations. Every script it calls
  (`ABP_OnLoad`, `ABP_OnEvent`, `ABP_OnClick`, `ABPButton_*`) must be defined by
  exactly one loaded Lua file.
- `docs/` — project guidelines
- `Images/abp.tga` — minimap icon

`ActionBarProfiles.lua` is the inherited monolith: delete bodies from it as they
move into the split, and never ship two definitions of the same global.

## Naming

- Addon globals: `ABP_` prefix. Frames: `ABP_<Purpose>`, e.g. `ABP_DropDownMenu`.
- Functions: `ABP_<Verb><Object>`, e.g. `ABP_SaveProfile`, `ABPButton_UpdatePosition`.
  The `ABPButton_` prefix is legacy minimap code; keep it, do not rename.
- Locals for module state; do not rely on `this`/`event` outside XML scripts.
- No new global constants; read client limits from functions at runtime.

## TOC

```
## Interface: 11200
## Title: ActionBarProfiles
## Author: Ermean <Vanguard>, Emerald Dream 1.12.1, Feenix
## Notes: Save and load action bar profiles
## Version: <semver>
## SavedVariables: ABP_Layout, ABP_ButtonPosition
```

Version bumps are part of the change that needs them, not a separate commit.

## SavedVariables

Target schema, stamped with a version so loading is deterministic:

```lua
ABP_Layout[name .. " of " .. realm][profile] = {
  version = 2,
  spells = { [slot] = { id = spellID, name = name, rank = rank } },
  items  = { [slot] = { id = itemID, name = name } },
  macros = { [slot] = macroName },
}
```

- Tables from the original addon have no `version`; read them as version 1,
  then stamp version 2 only after the profile round-trips successfully.
- Names stay as display strings for display and fallback; IDs are the source of
  truth for placement.
- `ABP_ButtonPosition` stays a number in degrees.

## Lua style

- 4-space indent, semicolon-terminated statements as in the existing file, and
  spaces inside parens for readability (`for i = 1, n do`).
- One `ABP_Print(text)` for all chat output, colour-coded by severity.
- Guarded feature detection: `if GetSuperMacroInfo then ... else vanilla path end`.
- No `pcall` wrapping for convenience: fix the branch, then use `pcall` only
  around user-facing load so a broken profile cannot leave the cursor dirty.

## Git

- One logical change per commit, `scope: imperative summary`.
- Commits must state the verified client fact they rely on in the body when the
  change depends on SuperWoW/ClassicAPI behaviour.
- No force pushes, no rewriting history, no rebase of merged work.
