# Balance report

This report is read straight from the data files: every item in `data/items/`, the guns in `data/weapons/`, the
trader offers in `data/traders/offers.json` and the rules in DESIGN.md (Sections 6, 10, 13.4.4, 14). The last
section lists suggested number changes.

> **Status: approved and applied (2026-12-10).** Every change in Section 5 is now in the data, including the
> bolt-action damage scale and its head-shot exception (`CombatConfig.class_damage_scale` and
> `one_shot_head_classes`, `WeaponData.damage_scale`, `CombatBalance.damage_scale()`). For the Mosin the
> option with change #1 was used: value 26,000, price 42,000. The scale also applies to enemies: Scavs that
> roll a Mosin, USEC PMCs with a Huntsman 700, Old Leshy and his Trappers. The tables in Sections 1–4 show the
> data before the changes. DESIGN.md (Sections 6.4, 10, 12.2, 13.4.4, 13.7 and the Quick Buy table) and the
> tests that quote prices now carry the new numbers.

**How the numbers were worked out**
- **Items:** 571 items are in the data. 15 of them are retired (13 old map keys and the two old maps): they never
  drop and nobody trades them. The tables below count the other **556**.
- **Average values:** these leave out ammo (its value is per round) and the five secure containers (value 0,
  can't be sold).
- **Gun damage:**
  - Each gun fires its caliber's everyday round (the commonest, then the least penetrating), the round found
    guns come loaded with.
  - A bullet does 30% of the round's damage stat (`bullet_damage_scale`). A shot shell's pellets do 60% of that
    each, and all 8 land.
  - Hit points: thorax 85, head 35. No armor, no misses, no fragmentation, so the game's own time-to-kill table
    (DESIGN 13.4.4) can read one hit lower where a round fragments often.
- **Time to kill:** the time from the first hit to the killing hit at the gun's fire rate.
- **Burst DPS:** damage per shot × shots per second.
- **Sustained DPS:** a full magazine's damage divided by the time to empty it plus the reload.
- **Dollars:** converted at RUB 145 (The Broker's selling rate).

## 1. Rarity counts per category

| Category | C | U | R | UR | E | L | Total |
|---|---|---|---|---|---|---|---|
| attachment | 71 | 44 | 37 | 14 | 21 | 9 | 196 |
| junk (barter goods) | 25 | 17 | 9 | 4 | 2 | 1 | 58 |
| figure | 6 | 14 | 18 | 9 | 7 | 1 | 55 |
| ammo | 11 | 16 | 8 | · | 9 | 6 | 50 |
| meds | 6 | 7 | 9 | 5 | 5 | 4 | 36 |
| food | 16 | 13 | 4 | 1 | · | · | 34 |
| valuable | 1 | 5 | 6 | 5 | 7 | 9 | 33 |
| weapon | 2 | 6 | 9 | 3 | 4 | 1 | 25 |
| rig | 3 | 3 | 2 | 2 | 2 | 2 | 14 |
| armor | 2 | 2 | 2 | 3 | 2 | 2 | 13 |
| helmet | 2 | 2 | 2 | 1 | 2 | 1 | 10 |
| backpack | 2 | 2 | 2 | 1 | 1 | 1 | 9 |
| container | · | · | 1 | · | 2 | 2 | 5 |
| face_cover | 2 | 1 | 1 | · | 1 | · | 5 |
| ticket | 1 | 1 | 1 | · | 1 | 1 | 5 |
| key (tier keys) | · | · | 2 | 1 | 2 | · | 5 |
| throwable | 1 | 1 | · | · | · | · | 2 |
| melee | 1 | · | · | · | · | · | 1 |
| **All** | **152** | **134** | **113** | **49** | **68** | **40** | **556** |
| Share | 27% | 24% | 20% | 9% | 12% | 7% | |

What stands out:
- **Ultra Rare is thin.** It has 9% of the items but sits between Rare (20%) and Epic (12%). No round of ammo is
  Ultra Rare, and food, face covers and tickets skip it too.
- **Ammo jumps from Uncommon to Epic** in three calibers: 9x18, 7.62x39 and 7.62x54R. A 7.62x39 round goes
  from RUB 300 (US) to RUB 1,800 (BP) with nothing in between. The .338 Lapua jumps from Rare (TAC-X) to
  Legendary (AP).
- **There is one melee weapon and two throwables.** That's thin next to 25 guns, but it isn't a balance problem.

## 2. Average value per rarity

All items except ammo and the secure containers (roubles):

| Rarity | Items | Mean | Median | Lowest | Highest |
|---|---|---|---|---|---|
| Common | 140 | 5,074 | 4,100 | 400 (PM grip) | 14,000 (Module-3M body armor) |
| Uncommon | 118 | 18,656 | 12,000 | 2,500 (PM rubber grip) | 52,000 (Fuel can) |
| Rare | 104 | 48,705 | 36,000 | 9,000 (AK tactical grip) | 135,000 (Secure flash drive) |
| Ultra Rare | 49 | 135,976 | 95,000 | 26,000 (AK 60-round quad-stack magazine) | 360,000 (Gold bar) |
| Epic | 57 | 255,404 | 130,000 | 38,000 (Hornet 50-round drum) | 900,000 (Graphics card) |
| Legendary | 32 | 703,641 | 435,000 | 160,000 (Vulkan-6 face shield) | 2,600,000 (Imperial jeweled egg) |

By category (mean value; ammo per round):

| Category | C | U | R | UR | E | L |
|---|---|---|---|---|---|---|
| attachment | 3,208 | 7,977 | 19,932 | 46,000 | 64,952 | 213,333 |
| junk (barter goods) | 7,420 | 35,059 | 92,556 | 251,250 | 730,000 | 1,250,000 |
| figure | 11,500 | 34,429 | 84,722 | 208,889 | 504,286 | 1,000,000 |
| ammo (per round) | 198 | 238 | 729 | · | 1,661 | 5,483 |
| meds | 5,000 | 12,500 | 29,889 | 70,400 | 142,000 | 385,000 |
| food | 4,562 | 10,331 | 24,000 | 65,000 | · | · |
| valuable | 14,000 | 38,200 | 98,833 | 290,000 | 657,143 | 1,516,667 |
| weapon | 6,000 | 14,767 | 33,533 | 57,267 | 114,750 | 286,500 |
| rig | 5,000 | 28,000 | 67,500 | 125,000 | 197,500 | 350,000 |
| armor | 11,500 | 30,000 | 58,500 | 163,333 | 310,000 | 470,000 |
| helmet | 5,500 | 17,500 | 65,000 | 150,000 | 235,000 | 480,000 |
| backpack | 6,500 | 21,500 | 72,500 | 95,000 | 160,000 | 300,000 |
| face_cover | 3,750 | 12,000 | 38,000 | · | 120,000 | · |
| ticket | 5,500 | 15,000 | 45,000 | · | 130,000 | 450,000 |
| key | · | · | 50,000 | 110,000 | 270,000 | · |
| throwable | 12,000 | 22,000 | · | · | · | · |
| melee | 12,000 | · | · | · | · | · |

What stands out:
- **Barter goods, valuables and figures** follow the value bands in DESIGN 6.5 (Common 5k–25k up to Legendary 1M+).
  Every one of them is inside its band.
- **Gear is worth far less than loot of the same rarity.** A Legendary gun (286,500) or armor (470,000) is
  worth a quarter to a third of a Legendary valuable (1.5M). That's a sound design call: gear is for using,
  valuables are for selling. It does mean gear "rarity" and loot "rarity" aren't comparable in roubles.
- **Within a category, value rises with rarity almost everywhere.** The few exceptions are listed in Section 4.

## 3. Weapon stat comparison

Handling and price (with each gun's standard parts):

| Gun | Class | Rarity | Value | Trader price | Caliber | Fire rate | Mag | Reload s | Ergo | Recoil V / H | Base spread | Weight kg |
|---|---|---|---|---|---|---|---|---|---|---|---|---|
| Drover revolver | Pistol | C | 6,500 | loot only | .45 ACP | 180 semi | 6 | 3.4 | 64 | 1.5 / 0.6 | 1.1 | 1.05 |
| Vektor P9 | Pistol | U | 12,800 | $120 (Broker LL1) | 9x19 | 450 semi | 17 | 1.7 | 76 | 0.85 / 0.45 | 0.7 | 0.55 |
| PM pistol | Pistol | U | 7,800 | 12,500 (Bulat LL1) | 9x18 | 450 semi | 8 | 1.8 | 70 | 1.0 / 0.55 | 0.8 | 0.64 |
| Bastion 45 | Pistol | R | 23,900 | $230 (Broker LL2) | .45 ACP | 400 semi | 8 | 1.8 | 68 | 1.25 / 0.55 | 0.65 | 0.97 |
| Strelka MP | Pistol | R | 20,200 | 31,000 (Bulat LL2) | 9x18 | 750 auto | 20 | 2.0 | 62 | 0.6 / 0.5 | 0.9 | 0.88 |
| Hornet SMG | SMG | R | 32,400 | $330 (Broker LL2) | 9x19 | 800 auto | 30 | 2.2 | 66 | 0.32 / 0.26 | 0.8 | 1.88 |
| Brigand 45 | SMG | R | 29,600 | 48,000 (Bulat LL2) | .45 ACP | 600 auto | 25 | 2.3 | 63 | 0.45 / 0.3 | 0.85 | 1.92 |
| Wasp PDW | SMG | UR | 54,600 | $560 (Broker LL3) | 9x19 | 850 auto | 30 | 2.1 | 70 | 0.3 / 0.27 | 0.82 | 2.07 |
| Kolkhoz sawn-off | Shotgun | C | 5,500 | loot only | 12ga | 60 break | 1 | 2.2 | 58 | 2.4 / 0.8 | 2.0 | 1.9 |
| Warden 870 | Shotgun | U | 12,000 | 31,000 (Bulat LL1) | 12ga | 70 pump | 6 | 3.6 | 50 | 1.9 / 0.6 | 1.0 | 1.8 |
| Tempest S12 | Shotgun | R | 38,700 | 66,000 (Bulat LL2) | 12ga | 300 semi | 5 | 2.6 | 46 | 1.6 / 0.55 | 1.1 | 2.73 |
| Kestrel AR | Assault rifle | U | 8,000 | loot only (USEC starter) | 5.56x45 | 750 auto | 30 | 2.3 | 50 | 0.52 / 0.33 | 0.5 | 1.4 |
| Tundra 47 | Assault rifle | R | 22,000 | 52,000 (Bulat LL2) | 7.62x39 | 600 auto | 30 | 2.4 | 46 | 0.72 / 0.42 | 0.55 | 1.84 |
| AK-74N | Assault rifle | R | 16,000 | 41,000 (Bulat LL2) | 5.45x39 | 650 auto | 30 | 2.3 | 50 | 0.55 / 0.35 | 0.5 | 1.8 |
| Sentinel AR | Assault rifle | UR | 59,200 | $690 (Broker LL3) | 5.56x45 | 800 auto | 30 | 2.2 | 56 | 0.45 / 0.28 | 0.42 | 1.26 |
| Halcyon B5 | Assault rifle | E | 87,500 | loot only | 5.56x45 | 700, 3-round burst | 30 | 2.6 | 58 | 0.4 / 0.3 | 0.4 | 2.77 |
| Partisan | DMR | U | 22,000 | 34,000 (Bulat LL1) | 7.62x39 | 350 semi | 10 | 2.8 | 45 | 1.0 / 0.35 | 0.26 | 3.1 |
| SVD marksman rifle | DMR | R | 85,000 | 140,000 (Bulat LL2) | 7.62x54R | 300 semi | 10 | 2.7 | 40 | 1.4 / 0.4 | 0.2 | 3.7 |
| Longbow DMR | DMR | E | 101,700 | loot only | 7.62x51 | 400 semi | 20 | 2.6 | 42 | 1.15 / 0.38 | 0.18 | 2.91 |
| Mosin rifle | Bolt-action | U | 26,000 | 32,000 (Bulat LL1) | 7.62x54R | 50 bolt | 5 | 3.2 | 35 | 2.4 / 0.5 | 0.12 | 4.0 |
| Huntsman 700 | Bolt-action | UR | 58,000 | 98,000 (Bulat LL3), $640 (Broker LL3) | 7.62x51 | 45 bolt | 5 | 2.8 | 38 | 2.2 / 0.45 | 0.1 | 2.1 |
| Leviathan .338 | Bolt-action | L | 286,500 | loot only | .338 Lapua | 40 bolt | 5 | 3.2 | 30 | 3.0 / 0.6 | 0.07 | 2.9 |
| Grizzly 74 | LMG | R | 34,000 | 78,000 (Bulat LL2) | 5.45x39 | 600 auto | 45 | 2.6 | 36 | 0.46 / 0.32 | 0.42 | 2.68 |
| Bulwark 249 | LMG | E | 123,300 | loot only | 5.56x45 | 750 auto | 100 | 4.5 | 28 | 0.42 / 0.34 | 0.5 | 4.84 |
| Anvil PK | LMG | E | 146,500 | loot only | 7.62x54R | 650 auto | 100 | 5.0 | 22 | 0.7 / 0.45 | 0.55 | 4.1 |

Damage (everyday round, unarmored target):

| Gun | Everyday round | Damage a hit | Hits to kill: thorax / head | Time to kill (thorax) | Burst DPS | Sustained DPS | Best armor-piercing round (pen) |
|---|---|---|---|---|---|---|---|
| Drover revolver | .45 ACP FMJ | 19.8 | 5 / 2 | 1.33 s | 59 | 22 | .45 ACP AP (38) |
| Vektor P9 | 9x19 FMJ | 16.2 | 6 / 3 | 0.67 s | 122 | 69 | 9x19 PBP (39) |
| PM pistol | 9x18 PM P | 13.8 | 7 / 3 | 0.80 s | 103 | 39 | 9x18 PM PBM (28) |
| Bastion 45 | .45 ACP FMJ | 19.8 | 5 / 2 | 0.60 s | 132 | 53 | .45 ACP AP (38) |
| Strelka MP | 9x18 PM P | 13.8 | 7 / 3 | 0.48 s | 172 | 77 | 9x18 PM PBM (28) |
| Hornet SMG | 9x19 FMJ | 16.2 | 6 / 3 | 0.38 s | 216 | 109 | 9x19 PBP (39) |
| Brigand 45 | .45 ACP FMJ | 19.8 | 5 / 2 | 0.40 s | 198 | 103 | .45 ACP AP (38) |
| Wasp PDW | 9x19 FMJ | 16.2 | 6 / 3 | 0.35 s | 230 | 115 | 9x19 PBP (39) |
| Kolkhoz sawn-off | 12ga 7mm buckshot | 6.7 × 8 | 2 / 1 shells | 1.00 s | 53 | 17 | 12ga AP-20 slug (37) |
| Warden 870 | 12ga 7mm buckshot | 6.7 × 8 | 2 / 1 shells | 0.86 s | 62 | 37 | 12ga AP-20 slug (37) |
| Tempest S12 | 12ga 7mm buckshot | 6.7 × 8 | 2 / 1 shells | **0.20 s** | **266** | 74 | 12ga AP-20 slug (37) |
| Kestrel AR | 5.56x45 FMJ | 16.2 | 6 / 3 | 0.40 s | 202 | 103 | 5.56x45 SSA AP (57) |
| Tundra 47 | 7.62x39 PS | 17.1 | 5 / 3 | 0.40 s | 171 | 95 | 7.62x39 MAI AP (58) |
| AK-74N | 5.45x39 PS | 15.0 | 6 / 3 | 0.46 s | 162 | 89 | 5.45x39 PPBS "Needle" (62) |
| Sentinel AR | 5.56x45 FMJ | 16.2 | 6 / 3 | 0.38 s | 216 | 109 | 5.56x45 SSA AP (57) |
| Halcyon B5 | 5.56x45 FMJ | 16.2 | 6 / 3 | 0.43 s (two bursts, best case) | 189 | 94 | 5.56x45 SSA AP (57) |
| Partisan | 7.62x39 PS | 17.1 | 5 / 3 | 0.69 s | 100 | 38 | 7.62x39 MAI AP (58) |
| SVD marksman rifle | 7.62x54R LPS | 24.3 | 4 / 2 | 0.60 s | 122 | 52 | 7.62x54R BS (70) |
| Longbow DMR | 7.62x51 FMJ | 24.0 | 4 / 2 | 0.45 s | 160 | 86 | 7.62x51 M993 (70) |
| Mosin rifle | 7.62x54R LPS | 24.3 | 4 / 2 | **3.60 s** | 20 | 13 | 7.62x54R BS (70) |
| Huntsman 700 | 7.62x51 FMJ | 24.0 | 4 / 2 | **4.00 s** | 18 | 13 | 7.62x51 M993 (70) |
| Leviathan .338 | .338 Lapua FMJ | 36.6 | 3 / 1 | **3.00 s** | 24 | 17 | .338 Lapua AP (79) |
| Grizzly 74 | 5.45x39 PS | 15.0 | 6 / 3 | 0.50 s | 150 | 95 | 5.45x39 PPBS "Needle" (62) |
| Bulwark 249 | 5.56x45 FMJ | 16.2 | 6 / 3 | 0.40 s | 202 | 130 | 5.56x45 SSA AP (57) |
| Anvil PK | 7.62x54R LPS | 24.3 | 4 / 2 | **0.28 s** | **263** | **171** | 7.62x54R BS (70) |

What the tables show:
- **Bolt-action rifles fall far behind.** All three need 3–4 thorax hits at 40–50 rounds a minute, so killing
  takes 3–4 seconds. A DMR firing the very same round takes 0.45–0.6 s. The flat 30% damage scale (E17a, the
  "no one-shot" rule) hits the slowest guns hardest. The Legendary Leviathan is the worst-value gun in the game.
- **The fastest killers sit low in rarity.** The Anvil PK (Epic) kills in 0.28 s with the highest sustained
  damage by far. The Tempest S12 (Rare, sold at LL2) kills in 0.20 s at close range. Both beat every Ultra Rare
  and Epic rifle.
- **The Kestrel AR (Uncommon, the USEC starter gun) is better than the AK-74N (Rare, the BEAR starter gun)**
  in fire rate, damage a hit, recoil and weight. It nearly matches the Ultra Rare Sentinel AR at a seventh of its value.
- **The Halcyon B5 (Epic)** kills slower than the Uncommon Kestrel and the Ultra Rare Sentinel. Its 3-round burst
  needs a second click to land the sixth hit.
- **Gun weights are inconsistent.** ARs weigh 1.3–1.8 kg, lighter than the Partisan (3.1 kg) and much lighter
  than real rifles. The two belt-fed LMGs (4.1 and 4.8 kg) weigh about the same as the Mosin (4.0 kg), so their
  100-round boxes cost almost no mobility.

## 4. Items that look overpowered, underpowered or wrongly priced

### High

1. **Bolt-action rifles are underpowered** (Mosin rifle, Huntsman 700, Leviathan .338).
   - Time to kill a thorax is 3.0–4.0 s against 0.45–0.6 s for a DMR with the same caliber.
   - Their extra precision (base spread 0.07–0.12) can't make up a 6–9× slower kill.
   - The Leviathan is Legendary (value 286,500) and still needs 3 thorax hits.
2. **The Anvil PK is overpowered** (Epic LMG): fastest kill of any automatic (0.28 s), sustained damage 171
   (next best 130), a 100-round box and up to pen 70. At 4.1 kg it weighs only 0.4 kg more than the SVD.
3. **The Tempest S12 is overpowered up close** (Rare, Bulat LL2, RUB 66,000).
   - Two shells kill in 0.20 s, the fastest of any gun.
   - Its burst DPS of 266 is the highest in the game, and it's on sale from loyalty level 2.
4. **The USEC starting kit beats the BEAR one.** The Kestrel AR kills faster than the AK-74N (0.40 s against
   0.46 s) with less recoil and less weight. The USEC kit's PACA armor (class 2, durability 50) also beats the
   BEAR kit's Module-3M (class 2, durability 40). The two kits were matched on value, not on power.

### Medium

5. **Armor that costs more but protects less:**

   | Armor | Rarity | Value | Class | Durability | Covers | Weight | Compared with |
   |---|---|---|---|---|---|---|---|
   | MMAC plate carrier | R | 62,000 | 3 | 46 | thorax | 3.6 kg | Zhuk-3 (U, 38,000): class 3, 52 durability, thorax and stomach. 6B23-1 (R, 55,000): class 4, thorax and stomach |
   | Hexgrid plate carrier | E | 260,000 | 5 | 55 | thorax | 6.4 kg | Gzhel-K (UR, 140,000): class 5, 65 durability, thorax and stomach |
   | Korund-VM | UR | 160,000 | 5 | 60 | thorax, stomach | 10.2 kg | Gzhel-K (UR, 140,000): cheaper, lighter, more durable, same cover |

6. **The Attack 2 backpack (Epic, 160,000)** holds 48 cells. That's the same as the Rare Large raid pack
   (90,000) and less than the Ultra Rare Pilgrim (49 cells).
7. **The Halcyon B5 is weak for Epic** (Section 3).
8. **The SVD's value is too high for Rare.** At 85,000 it's worth more than every Ultra Rare gun (median
   58,000) and close to the Epic Longbow (101,700). Bulat sells it for 140,000 at LL2.
9. **Guns are marked up unevenly.** Most items sell for about 1.3× their value, guns for 1.6×, but:
   - The AK-74N, Warden 870, Tundra 47 and Grizzly 74 sell for 2.3–2.6×.
   - The Mosin sells for 1.23×.

   The AK-74N is the lowest-valued Rare gun (16,000, against a Rare median of 33,500), yet costs 41,000.
10. **Starter gear is marked up 1.7–2.3×** while the rest of Stitch's stock sells at 1.30×:

    | Item | Value | Stitch's price |
    |---|---|---|
    | SSh-68 helmet | 9,000 | 21,000 |
    | Scav vest | 4,000 | 9,000 |
    | PACA | 22,000 | 38,000 |
    | Tactical chest rig | 18,000 | 32,000 |

11. **Some things are sold below their own value:**

    | Item | Price | Value |
    |---|---|---|
    | Analgin | 6,500 | 9,000 |
    | AI-2 medkit | 5,200 | 7,000 |
    | Red dot sight | 18,000 | 22,000 |
    | 2-4x scope | $420 = 60,900 | 65,000 |
    | Tourist backpack | 24,000 | 25,000 |

    None can be resold for a profit, because trader sell rates top out at 0.74× and Wanted items are never on
    sale. It's an inconsistency, not an exploit.
12. **The Field ration pack (Common, 9,000) out-feeds rarer food.** Its 3 uses give 60 energy and 45 hydration:
    more energy than the Rare MRE (30,000: 75 energy, 15 hydration) and more than the Uncommon Survivor's
    emergency kit (16,000: 50 and 50). It's also one of the commonest food drops (loot weight 3).
13. **The AFAK (Epic, 120,000) heals 400 HP**, the same as the Rare Salewa (32,000). It's faster (2 s against 3)
    and takes one cell instead of two, but that's thin for 3.75× the value.

### Low

14. **The Wasp PDW (Ultra Rare, 54,600)** is only about 6% better than the Rare Hornet (32,400).
15. **Pistol AP rounds are Epic but weaker than any rifle's Rare round.** The 9x18 PBM (pen 28), 9x19 PBP (39)
    and .45 AP (38) are Epic, while the 5.45 BT (Rare) has pen 37. Ammo also has no Ultra Rare tier.
16. **Three Epic weapon parts are worth less than the Ultra Rare median** (43,000; the Epic median is 60,000):
    the Hornet 50-round drum (38,000), Bastion custom grip (42,000) and Carbon fibre foregrip (42,000).
17. **Gun weights** (see Section 3).

### Checked and fine

- Every barter good and valuable is inside its rarity's value band.
- **Ammo:** within each caliber, value rises with rarity. No round is beaten on damage, penetration and armor
  damage together by a cheaper round of the same or lower rarity, with two exceptions that are by design:
  - The budget 9x18 PM P (RUB 35) is weaker than the PSt (RUB 60).
  - The subsonic 7.62x39 US's point is the quieter shot.
- **Lottery tickets:** each sells to traders for 60–65% of what scratching it pays on average (the rule is 70% at
  most), and the payout rises with the tier.
- **Trader prices:** no buy-then-sell profit exists. Trader rates top out at 0.74× an item's value (The Broker)
  and 0.64× (the others), and the ×1.5 Wanted bonus only goes to items no trader sells.
- **Helmets and rigs** step up sensibly:
  - The FAST trades durability for weight against the ZSh.
  - The armored rigs trade grid space for armor.

## 5. Suggested number changes (waiting for approval)

Nothing below has been changed. Items marked **code** need a small code change as well as new numbers; the rest
are data edits.

### High

| # | File | Item | Field | Now | Suggested | Result |
|---|---|---|---|---|---|---|
| 1 | `data/config/combat.tres` (a new per-class scale) + `scripts/combat/combat_balance.gd` (**code**: the damage sum must know the gun's class) | Bolt-action rifles | damage scale | 0.30 (global) | 0.55 for bolt-actions; 0.40 for the Leviathan .338 | Mosin and Huntsman: 2 thorax hits, kill in 1.2–1.33 s. Leviathan: 2 thorax hits (FMJ 48.8 a hit), 1.5 s. **Rule change:** a bolt-action round may kill an unprotected head in one hit (today only "heavy" rounds, damage 85+, may) |
| 1b | `data/items/ammo/338.json` | .338 Lapua TAC-X | damage | 196 | 150 | Keeps the .338 from killing a thorax in one fragmenting hit at the 0.40 scale (60 a hit, 84 fragmenting, thorax 85) |
| 2 | `data/weapons/anvil_pk.tres` | Anvil PK | fire_rate | 650 | 575 | Kill 0.31 s; sustained DPS 171 → 144 |
| 2 | `data/weapons/anvil_pk.tres` | Anvil PK | reload_time | 5.0 | 6.5 | A box change costs more |
| 2 | `data/items/weapons/machine_guns.json` | Anvil PK | weight | 4.1 | 7.0 | Heaviest gun; a mobility cost for the 100-round box |
| 3 | `data/weapons/tempest_s12.tres` | Tempest S12 | fire_rate | 300 | 200 | Kill 0.30 s (an SMG's speed); burst DPS 266 → 178 |
| 4 | `data/weapons/kestrel_ar.tres` | Kestrel AR | fire_rate | 750 | 650 | Kill 0.46 s, the same as the AK-74N |
| 4 | `data/weapons/kestrel_ar.tres` | Kestrel AR | vertical / horizontal recoil | 0.52 / 0.33 | 0.60 / 0.38 | Kicks more than the AK (0.55 / 0.35), as a budget carbine should |
| 4 | `data/weapons/kestrel_ar.tres` | Kestrel AR | ergonomics | 50 | 46 | Below the AK's 50 |

### Medium

| # | File | Item | Field | Now | Suggested | Result |
|---|---|---|---|---|---|---|
| 5 | `data/items/armor/armor.json` | MMAC plate carrier | class | 3 | 4 | A light class 4 thorax plate, against the heavy 6B23-1 that also covers the stomach |
| 5 | `data/items/armor/armor.json` | Hexgrid plate carrier | durability / blunt | 55 / 0.18 | 72 / 0.15 | Out-lasts the Gzhel-K on the thorax; light Epic plate |
| 5 | `data/items/armor/armor.json` | Korund-VM | durability | 60 | 72 | Heavier but tougher than the Gzhel-K |
| 6 | `data/items/backpacks/backpacks.json` | Attack 2 raid backpack | grid | 6×8 | 7×8 | Cells rise with rarity (see the Large raid pack below) |
| 6 | `data/items/backpacks/backpacks.json` | Large raid pack | grid | 6×8 | 6×7 | Rare 36 and 42, UR 49, Epic 56, Legendary 64 |
| 7 | `data/weapons/halcyon_b5.tres` | Halcyon B5 | burst_interval | 0.07 | 0.05 | A tighter burst: about 0.31 s to kill with quick clicks |
| 8 | `data/items/weapons/weapons.json` + `data/traders/offers.json` | SVD marksman rifle | value / Bulat price | 85,000 / 140,000 | 52,000 / 84,000 | Back in the Rare range; 1.6× markup |
| 9 | `data/items/weapons/ak_74n.tres` + offers | AK-74N | value / price | 16,000 / 41,000 | 22,000 / 36,000 | 1.64× |
| 9 | `data/items/weapons/assault_rifles.json` | Kestrel AR | value | 8,000 | 12,000 | Keeps the two starting kits within 10% of each other in value (BEAR 36,000, USEC 34,000) |
| 9 | offers | Warden 870 | Bulat price | 31,000 | 19,500 | 1.63× |
| 9 | `assault_rifles.json` + offers | Tundra 47 | value / price | 22,000 / 52,000 | 26,000 / 42,000 | 1.62× |
| 9 | `machine_guns.json` + offers | Grizzly 74 | value / price | 34,000 / 78,000 | 40,000 / 64,000 | 1.6× |
| 9 | `weapons.json` + offers | Mosin rifle | value / price | 26,000 / 32,000 | with #1: 26,000 / 42,000; without #1: 18,000 / 29,000 | A 1.6× markup either way |
| 10 | offers (Stitch) | SSh-68 / Scav vest / PACA / Tactical chest rig | price | 21,000 / 9,000 / 38,000 / 32,000 | 11,700 / 5,200 / 28,600 / 23,400 | 1.3× like the rest of Stitch's gear; a cheaper start |
| 11 | offers | Red dot sight / 2-4x scope / Tourist backpack | price | 18,000 / $420 / 24,000 | 27,500 / $560 / 32,500 | 1.25–1.3× like the rest of their traders' stock |
| 11 | `data/items/meds/meds.json` | Analgin / AI-2 medkit | value | 9,000 / 7,000 | 5,700 / 4,600 | Their cheap starter prices stay; values now sit below them (Vera's 1.14×) |
| 12 | `data/items/food/food.json` | Field ration pack | uses | 3 | 2 | 40 energy and 30 hydration in all |
| 12 | `data/items/food/food.json` | MRE ration pack | energy / hydration | 75 / 15 | 90 / 30 | The best single meal, as a Rare should be |
| 13 | `data/items/meds/meds.json` | AFAK | hp | 400 | 550 | Above the Salewa (400) and the IFAK (300); below the Grizzly (1,800) |

### Low

| # | File | Item | Field | Now | Suggested | Result |
|---|---|---|---|---|---|---|
| 14 | `data/weapons/wasp_pdw.tres` | Wasp PDW | fire_rate / vertical recoil | 850 / 0.30 | 900 / 0.27 | Kill 0.33 s; a clearer step up from the Hornet |
| 15 | ammo files + offers | 9x18 PM PBM, 9x19 PBP, .45 ACP AP | rarity / trader LL | Epic / 4 | Ultra Rare / 3 | Fills the empty Ultra Rare ammo tier; pistol AP below rifle AP |
| 16 | attachment files | Hornet 50-round drum, Bastion custom grip, Carbon fibre foregrip | value | 38,000 / 42,000 / 42,000 | 60,000 each | At the Epic part median |
| 17 | `machine_guns.json` | Grizzly 74 / Bulwark 249 | weight | 2.68 / 4.84 | 4.5 / 6.5 | LMGs heavier than every rifle (the Anvil is in #2) |

**Knock-on effects to expect if these go in:**
- **Tests:**
  - `tests/combat_test.gd` checks DESIGN's time-to-kill table (the Mosin row changes with #1, and the rule with it).
  - `tests/economy_test.gd` checks the money model's haul per raid (gun values in #8–9 move it a little).
  - `tests/smoke_test.gd` and `tests/lottery_test.gd` are unaffected.
- **DESIGN.md:** Sections 3 (starting kits), 6.4, 12.2, 13.4.4, 13.7 and 14 hold some of these numbers and would
  be updated with them.
- **Saves:** no save format change. Items already in a stash pick up the new stats.
