# E18: UI polish: main menu, in-raid HUD, settings, one theme, rarity colours (after E17b)

Request: "Polish the UI: the main menu from 0.2b (add Hideout and Quests buttons between Traders and Quit if
they're not reachable from Character), a clean in-raid HUD (health silhouette, stamina, ammo, active quest
objectives, compass), a settings menu (resolution, volume, keybinds, graphics quality). Use one consistent dark
military theme and rarity colors everywhere items appear."

What exists (check before building): the main menu (§16.1) already has HIDEOUT and QUESTS buttons, but HIDEOUT
sits before CHARACTER; the HUD (`scripts/ui/hud.gd`) has a body silhouette, stamina, ammo, the quest tracker
(3 TRACK slots, E11/E14) and toasts, and no compass; the settings menu (§17, `scripts/ui/settings_menu.gd`) has six
tabs with resolution, volumes, key remapping and the quality preset; there is a theme at
`ui/theme/menu_theme.tres`, but many screens set their own colours and fonts in code; the rarity palette is in
§6.2 (with colorblind palettes and rarity letters). E17a/E17b change the HUD (roll stamina, reload pause, the
Settings switches for shake and hit-stop): build on what they leave.

## Theme

- **One theme**: a single dark military theme (designed here and written into DESIGN as a small style guide:
  background and panel colours, an olive / khaki / amber accent set, text colours, one display font for titles
  and one for text, sizes, borders, focus and hover states, disabled look, the warning and danger colours) as
  one Theme resource applied at the root of every screen, plus a small palette script (e.g. `UiTheme`) for colours
  code must draw itself. Replace hard-coded colours, fonts and style boxes in every screen with the theme or the
  palette (a suite check that no UI script still builds its own colour literals, apart from an allowlist).
- **Screens covered**: main menu, new character, raid setup, loadout (all tabs), stash and inventory, examine,
  traders, flea, hideout and its stations, collectors shelf and figure collection, quests and operations,
  character, slot machine, skins collection, scratch screen, pause menu, settings, raid result, death screen,
  dialogs and tooltips, the HUD.
- **Rarity colours everywhere items appear**: one function gives an item's rarity colour (and its colorblind
  variant and letter); every place an item shows uses it: grid cells (border or corner tab), tooltips and the
  examine panel title, trader and flea offer rows, barter inputs and outputs, Quick Buy lines, quest and
  operations rewards, loot and pickup toasts, the raid result's loot list, body and container search lists,
  hideout craft inputs and outputs, lottery prizes, figures, skins, the death screen. A suite check walks the
  screens and finds every item view using it.

## Main menu

- Order: ENTER RAID, LOADOUT, CHARACTER, TRADERS, FLEA MARKET, HIDEOUT, QUESTS, gap, QUIT (HIDEOUT and QUESTS move
  between TRADERS and QUIT as asked; the flea market stays next to the traders; nothing else is dropped, and the
  collections stay reachable from the hideout). The settings gear and the profile block keep working; tidy the
  layout and spacing with the theme; keep the full keyboard and controller navigation and the hover feel.

## In-raid HUD

- A clean layout (designed here, at 1920×1080 and on a 1280×720 window, with HUD scale and opacity from Settings):
  the health silhouette (body parts coloured by health, status effect icons), stamina (and the roll cost from
  E17a), ammo (magazine, spare, round type, fire mode, reload bar, jam line), the active quest and operations
  objectives (the tracker, compact), and a new **compass**: a strip at the top centre with N/E/S/W and degree
  ticks turning with your facing (or the camera's, designed here), with markers for tracked quest objectives,
  extracts you know, and your squad's or a placed marker if those exist. Nothing overlaps the play area's centre;
  toasts and prompts have fixed places. Touch layout and controller prompts keep working.

## Settings menu

- Check and finish: resolution (windowed, with the display mode), master/music/effects/voice/interface volumes,
  key remapping for every action (conflicts, reset), graphics quality preset and its parts, plus what E17 adds.
  Every option applies and saves, and survives a restart; restyle with the theme; full keyboard and controller
  navigation. Fix anything listed as "not active yet" only if it's cheap; say what stays.

## Tests and docs

- Extend `tests/menu_test.gd` (and others where screens change): the menu order and that each button opens its
  screen; the HUD's parts present and placed inside the safe area at both resolutions, the compass heading and
  its markers; each settings option applies, saves and loads; the theme check and the rarity-colour check above.
- Screenshots under xvfb/opengl3 of every screen listed above, at 1920×1080 (and the HUD at 1280×720), looked at
  and fixed; a contact sheet of them for the final report.
- DESIGN: the style guide (§16 or a new §16.x), §16.1, the HUD section, §17, §6.2 (where rarity colours appear),
  §15, §18; README.
