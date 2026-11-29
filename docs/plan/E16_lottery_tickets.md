# E16: Scratch-off lottery tickets

Request: "Add scratch-off lottery tickets as loot items found in raid (gas stations, convenience stores, Scav
bodies, desk drawers, jackets). Ticket types by rarity: Lucky Scratch (Common), Silver Rush (Uncommon), Gold
Jackpot (Rare), Diamond Fortune (Epic), Mythic Million (Legendary). Using one opens a scratch-card screen where I
drag the mouse to scratch off the panels (with a 'scratch all' button). Each ticket rolls a prize from its own
table: nothing, roubles, Drip, junk or valuables, a free slot spin, or a cosmetic skin, with better odds and
bigger prizes on higher tiers (Mythic Million has a small chance at a Legendary skin or a huge rouble payout).
Tickets can also be sold to traders unscratched or used in barters, and are tracked in 'found in raid' status for
a quest that asks me to hand in unscratched tickets. Put all prize tables in data files."

What exists to reuse: the rarity scale (§6.2), the container loot tables (`data/loot_tables/containers/`:
`gas_station`, `store_shelf` (the convenience stores), `drawer`, `jacket`) and the Scav body loot
(`data/loot_tables/scav_kit/`), FIR (§2.1), the item "use" actions of the inventory context menu, barters
(`data/traders/barters/`, §10 Barters and their value checks), quests and hand-ins (§11, QuestLog), Drip and
the slot machine (§6.7: `Cosmetics`, its seeded rolls, wear, duplicates to Drip, seasons), Operations' "owed"
items that wait for stash room (§11 Operations).

## Data and logic

- **Ticket items** (`data/items/tickets/`): five 1×1 items, one per tier, with the rarity the request names
  (no Ultra Rare ticket), a new category or tag that marks them as lottery tickets, a trader sell value, a
  weight, an icon and a small placeholder 3D model (a flat card in the tier's colours). Original names and
  card art only (the five names above are the user's).
- **Where they drop**: added to the gas station, store shelf, drawer and jacket container tables and to Scav
  bodies, weighted by tier like other loot of that rarity (Commons often, Mythic Million very rarely). Tickets
  from raids are found in raid like any loot.
- **Prize tables** (`data/config/lottery.json` or `data/lottery/*.json`, loader with `problems()`): one table
  per ticket, a list of weighted prizes of these kinds: nothing; roubles (a fixed amount or a range); Drip; an
  item (junk or a valuable, picked by rarity or tag, or a named item); a free slot spin (banked on the machine,
  separate from the Oddities daily spin); a cosmetic skin of a given rarity (rolled from the machine's current
  pool through `Cosmetics`, with wear; a duplicate turns into Drip as on the machine; it never moves the
  machine's pity counter). Higher tiers: better odds (less "nothing") and bigger prizes; Mythic Million has a
  small chance of a Legendary skin and a small chance of a huge rouble payout. `problems()` checks the weights,
  the kinds, the rarities and that every item exists.
- **Economy rules**: tickets are never sold by traders or bought on the flea market (they come only from
  raids), so no ticket can be bought below what scratching it is worth. A ticket's trader price is the safe
  choice: below the roubles-and-items value scratching it is expected to pay (designed here: write the target
  share into DESIGN and check it in the suite from the tables), with Drip, spins and skins on top. Prize items
  are not found in raid (they weren't), so tickets can't be turned into FIR hand-ins. A prize item that
  doesn't fit waits for room like Operations' owed items. Barters that take tickets follow the existing barter
  value checks.
- **Scratching**: only outside a raid (stash, LOADOUT, the hideout); in a raid the action says to scratch it
  after the raid. Using a ticket takes it out of the stash, rolls the prize (seeded by the profile and a
  scratch counter, saved before the screen opens, so quitting or reloading can't re-roll or lose it: an
  unfinished card is paid on the next load or reopened) and opens the scratch screen. A scratched ticket is
  gone (no scratched leftover item), so every ticket item is an unscratched one.
- **Trader use**: sell (unscratched) to the traders who buy that kind of item; at least three barters across
  traders take tickets (one taking several Lucky Scratch, one taking a higher tier); a short quest line (two or
  three quests, from the trader whose flavour fits best, e.g. Mole) that asks for found-in-raid unscratched
  tickets of rising tiers, with original flavour text, rewards following the quest reward rules, and the line
  in the quest data like the others (QuestLog's hand_in with "fir": true).
- **Save**: v22 → v23 for anything new on the profile (the scratch counter, an unfinished card, the banked free
  spins, lifetime stats such as tickets scratched and best prize).

## Screens

- **Scratch screen**: the ticket as a card in its tier's colours with its name, a row or grid of panels under
  a scratch coating (more panels on higher tiers), and the prize revealed under them as symbols (a win shows its
  matching symbols, a loss can tease a near-miss; the prize is decided before, the panels only show it). Drag
  with the mouse (left button held) to scratch: the coating is erased under the cursor (an image mask, a soft
  brush), a panel reveals fully once enough of it is scratched; touch drags scratch too and a controller moves a
  scratch cursor with the stick while a button is held. SCRATCH ALL reveals everything at once; the prize shows
  with a short animation and sound (synthesized scratch and win sounds, no copied assets), then COLLECT / CLOSE.
  The screen keeps focus as a modal (the ground rules), Esc closes it only after the prize is paid.
- **Item text**: the tooltip and item panel show the tier, "Unscratched", its sell price and "Scratch it outside
  a raid to win a prize", plus the needed-for marker when a quest or barter wants it.
- **DESIGN**: a new §6 subsection (Lottery tickets) with each ticket's prize table and its expected value
  generated from the data and checked by the suite, the drop sources, the economy rules and the design calls;
  §10 barters, §11 the quest line, §15 code map, §16 the screen, §18 changelog; README.

## Tests

`tests/lottery_test.gd`: the data and broken copies; drops in each named source (seeded rolls over many
containers and bodies: every tier appears, Commons far more often than Mythic Million) and FIR on found tickets;
prize rates over many seeded scratches match each table; every prize kind pays correctly (roubles, Drip, item
not FIR, banked spin used on the machine, skin with wear and duplicates to Drip, pity counter untouched);
higher tiers pay more on average; trader price below the expected roubles-and-items value; no trader or flea
offer sells a ticket; reload can't re-roll and an unfinished card is paid once; no scratching in a raid; sell,
barter and hand-in (FIR only) work; save round trip and a v22 save. `tests/menu_test.gd`: open a ticket from
the stash, scratch by dragging (simulated mouse motion over a panel reveals it), SCRATCH ALL, the prize line,
focus kept. Screenshots of the scratch screen at the start, half scratched and revealed (a win and a loss),
looked at and fixed.
