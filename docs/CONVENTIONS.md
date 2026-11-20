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

- `TurtleActionBarProfiles.toc` — header + load order: `core.lua`, `commands.lua`,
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
- Addon folder and TOC file share one name: `TurtleActionBarProfiles/` with
  `TurtleActionBarProfiles.toc`, because the client loads `<folder>\<folder>.toc`.
  `ActionBarProfiles.lua` and `ActionBarProfiles.xml` are load-order names, not the project name.
  `## SavedVariables` land in `SavedVariables/<folder>.lua`, so the folder name is the saved-data file name.
- Functions: `ABP_<Verb><Object>`, e.g. `ABP_SaveProfile`, `ABPButton_UpdatePosition`.
  The `ABPButton_` prefix is legacy minimap code; keep it, do not rename.
- Locals for module state; do not rely on `this`/`event` outside XML scripts.
- No new global constants; read client limits from functions at runtime.

## TOC

```
## Interface: 11200
## Title: |cffabd473Turtle|cffffffffActionBarProfiles
## Author: Ermean <Vanguard>, Emerald Dream 1.12.1, Feenix
## X-Co-Author: Guthlaf, N'Zoth (OctoWoW)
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
- Migration writes ids, not only the stamp: the scans a load has just run backfill `id` into name-only
  entries, so a `version = 2` profile means the entries really carry ids.
- Spell keys are one namespace: `base name` normalised for the `Name\nRank` and `Name: Rank 10` shapes,
  keyed as `id`, `base#ranknumber`, `base rank`, then `base`. A name-only hit is reported as rank drift.
- `ABP_ButtonPosition` stays a number in degrees.

## Lua style

- 4-space indent, semicolon-terminated statements as in the existing file, and
  spaces inside parens for readability (`for i = 1, n do`).
- One `ABP_Print(text)` for all chat output, colour-coded by severity.
- String work uses `string.find`, `string.gsub` and the `gfind` shim. No `string.match`, no
  `string.gmatch`: Lua 5.0 has neither.
- Guarded feature detection: `if GetSuperMacroInfo then ... else vanilla path end`.
- No `pcall` wrapping for convenience: fix the branch, then use `pcall` only
  around user-facing load so a broken profile cannot leave the cursor dirty.
- Probes that read client state are read-only: the shared tooltip is the only state they touch, owner
  `UIParent`, so nothing appears on screen; no pickup, no CVar, no SavedVariables write.
- A destructive probe names itself, requires its argument, warns before the first pickup, and prints the
  result of every attempt (`/abp cleartest [slot]`).

## Git

- One logical change per commit, `scope: imperative summary`.
- Commits must state the verified client fact they rely on in the body when the
  change depends on SuperWoW/ClassicAPI behaviour.
- No force pushes, no rewriting history, no rebase of merged work.
