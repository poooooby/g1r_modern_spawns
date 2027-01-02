# WoobleSpawns: developer guide

For mod authors and contributors. Players only need the [README](README.md).

## Tests

Suites run from the gen1recomp root with the mod linked at `mods/modern_spawns`:

```sh
luajit mods/modern_spawns/tests/<name>_test.lua
```

Most need an imported game (Red under `red/`, FireRed under `firered/`, Gold under `gold/`,
HeartGold under `heartgold/`: `gen4_test.lua` skips itself without it; the `_ss` suites run the
same checks on SoulSilver under `soulsilver/`, and `gen5_test.lua`, `trainers_gen5_test.lua`,
`starter_choice_bw_test.lua` and `options_bw_test.lua` need Black under `black/`, their `_white` twins White)
and, for Gen 3, `mods/national_dex_gen3`. `tests/rse_test.lua` runs against Ruby, Sapphire
and Emerald directly. `MS_DEX=1` runs a DS suite with WoobleDex loaded too; several at once need an engine folder
each, or some load without it and say GENERATIONS has no species past the cartridge's. Every test, fixture and the data generator are listed by exact path in
`.modkitignore` so none of them ships.

Keep [README.md](README.md) and the player guides in [docs/](docs/) describing the mod as it is
now (players read them); what changed goes in [CHANGELOG.md](CHANGELOG.md).

## Mod API 3 and HeartGold / SoulSilver

The mod runs on mod API 3 on every game: `mod.content`, `mod.hooks` and `mod.events` hand it the same
record and payload shapes from Red to SoulSilver, and nothing goes around them.

`src/content.lua` is the one reader of the game's records. Its answers are copies; species are kept
until the tables are dropped (`Runtime.invalidate`). It puts two things back the engine's way, since
saves, seeds, exports and the live data go by them: Gold's species spelling (API 3 writes FARFETCH_D
as FARFETCHD) and Gen 3's type `PSYCHIC`. Fields a species mod adds are under `native` in API 3 and are read beside
the others again.

What API 3's hooks ask of a wrapper (`src/mods/UnifiedCallbacks.lua`):

- `next` runs the chain below once; a second call answers the same. A script command of our own
  cannot go through it (`S.setVar` sets the variable instead).
- A NEW table given to `next` in place of an argument is written into the game's own. So
  `encounter.roll` passes its table on untouched and `encounter.species` swaps the species of the
  slot that was rolled, on every game; a script row is changed for one call and put back
  (`S.withRow`).
- Changing a record in place keeps the fields only the engine knows; a new one is built from what it
  holds. Trainer Pokémon are changed in place (Gen 1: a new row).
- On Gen 3 a species is named by its number as a string (`A.hookId`): a name a form shares is refused
  as ambiguous. A trainer's new moves are given after its old ones are emptied, or they find no PP.
- On Gen 2 a rod's rows must end on odds of 256. The cart writes 255, and any other set is evened out,
  so `fishRows` ends them on 256.

`src/adapters/gen4.lua` is the Gen 4 side. The engine's roll says only `{ species, level }`, so
`encounter.species` maps it back to the map's slots and swaps the species; a roll that fits no slot is
not the map's own and is left alone. Its registries are frozen, so there is no live sync. `KEPT`
and `DRY` in it are maps that get no table (their Pokemon are the point of the place, or the map has a water
table and no water). Its grass entry sets `perTime`: the generator then keeps COMPLETE's minimum share
within each time of day (`mergeByTime`). The WoobNav is loaded there too (Kanto Gear's app, else the WoobPad's). `src/adapters/trainers_gen4.lua` is MODERN TRAINERS' side: trainers
go by number, who is who by class number (class 119 is Silver's first battle, `OTHERS` fight beside
the player or stand in for the Frontier), and a new species always gets new moves, as the engine
keeps the old ones. Test: `trainers_gen4_test.lua`, every trainer through the engine's `Trainer.load`. Options changed in the launcher raise no
event, so `runtime.lua` `adoptLauncherSeed` takes up SEED and REROLL SEED when an adventure opens.

There is no Mod Manager in these games. `src/options_page_ds.lua` adds the WOOBLESPAWNS row to their
OPTIONS screen (`ui.options.rows`) and pushes a page of our own on the engine's page stack
(`game.menu.recomp`, `src/core/ds/Recomp.lua`), which draws it and takes its taps. The page's rows
are `ManagerState:buildOptionRows` on a stand-in manager, so a change is saved and announced
(`mod.options_changed`) as on the other games; SEED goes through the game's naming screen. A Gen 4 mod can't
load `src.ui.OptionsMenu`, so the page takes its methods from the page it opens from.
Every option works there. The setup sits on the mods' own screen stack (`game.stack`), which holds the game, and its words
may have a `.ds` form in `lang/`. Tests: `options_ds_test.lua` (and `_ss`); driver
`tests/drivers/settings_ds_probe.lua` (sandbox only: it writes options). `tests/drivers/water_ds_probe.lua`
surfs, fishes and walks for real encounters and checks each against `encounters()` (`TZ` moves the hour).

STARTER CHOICE there is `src/starter_choice/hgss.lua`: it wraps the engine's machine (`Starter.update` /
`draw`), hands it the pick's picture, cry and words, and sets the species on `pokemon.before_give`.
`p.starter` stays the ball's on every DS game, since scripts and rivals read it. Tests:
`starter_choice_ds_test.lua` (and `_ss`); driver `tests/drivers/starter_ds_probe.lua`.

### Black / White

`src/adapters/gen5.lua` is the Gen 5 side; `H.gen5Data` in the tests is the engine's own `Game5`, headless.

- Seven tables a map, named by the hook's `ctx.table`. The record is spring's; `seasonTable` reads the
  others and `A.defNow` answers what a table is this season. Generated species belong to the slot all
  year. A table some season lacks is `passing`: its picks don't count as COMPLETE's place for a species.
- Copied rooms (Relic Castle and others) are one map: `A.sharedMap`.
- The engine rolls the second Pokémon of a dark-grass pair, and a partner's team in a double battle, without
  the hooks: `A.installPairs` wraps `Identity.encounter`, `trainers_gen5.lua` wraps
  `Formation.configure`. The first also sets Deerling's coat, as a hook can't name a form.
- `src/starter_choice/bw.lua` answers the running game's own `press`, `step` and `audio.cry` while the gift box is
  open, and wraps `Story.pickStarter`, `Battle.name` and `Naming.begin`, so the story names the pick and what the
  friends bring until Route 1.
- `game.host` is the options table there; `game.save` is nil. The settings page types SEED through
  `game.naming` (`P.typeOnBlack`).
- Drivers: `tests/drivers/gen5_probe.lua` (walks, a battle, a pair), `starter_bw_probe.lua` (gift box,
  settings, setup).

The engine's own OPTIONS > MODS page lists the same options as ours. Never wrap `render.compose`, `letterbox`, `output` or
`zones` there: any wrapper turns off the engine's full-width field.

`tests/drivers/hooks_probe.lua` (`SHOT_DIR`, `POKEPORT_GAME`, `POKEPORT_VERSION`) checks the wild and trainer
hooks in the running game: thousands of the engine's own rolls over every map, that its tables stay
as they were, and a few trainers' battles.

## API (`mod.exports`)

```lua
local spawns = mod:find("modern_spawns")
if spawns and (spawns.exports.apiVersion or 0) >= 1 and spawns.exports.isActive() then
  local grass = spawns.exports.tableFor("ROUTE_1", "grass")  -- { rate, slots, buckets? }
end
```

`apiVersion` is 3. It goes up only when an existing export changes meaning (2: `isActive()` is
true on GEN 1 and with only the cart's own species, and `maxGeneration()` can answer 1; 3:
GENERATIONS can be any set, so `maxGeneration()` is only the highest generation in force); added
exports don't bump it, so test for a newer one by presence,
`type(exports.chainBonus) == "function"`.

| Export | Returns |
|---|---|
| `isActive()` | whether generated tables are in use: MODERN SPAWNS ON and at least one species registered (the cart's own count) |
| `generation()` | `1` (Red/Blue/Yellow), `2` (Gold/Silver/Crystal), `3` (FireRed/LeafGreen/Ruby/Sapphire/Emerald), `4` (HeartGold/SoulSilver) or `5` (Black/White): which shapes the table functions return |
| `maxGeneration()` | the highest generation in force, or nil |
| `generations()` | the generations in force, ascending (`{ 1, 3, 6 }` under CUSTOM), or nil while inactive |
| `settings()` | `{ enabled, maxGeneration, generations, spawnMode, legendaries, shinyChain, timeOfDay, trainerTeams, starterChoice, rivalStarter }` as the player set them (`timeOfDay`: `"off"`, `"prefer"` or `"strict"`; `trainerTeams`: `"off"`, `"on"` or `"items"`) |
| `period()` | `"day"` or `"night"` on the clock TIME OF DAY SPAWNS follows (WoobleDex's Clock Source on Ruby/Sapphire/Emerald, the device's on FireRed/LeafGreen and Red/Blue/Yellow, the cart's on Gold/Silver/Crystal), whatever the option is set to; nil without a clock |
| `spawnMode()` | `"seeded"` (LIMITED), `"map"` (EVERY MAP), `"randomized"` (RANDOM, since 1.1.0), `"random"` (CHAOS, called RANDOM before 1.1.0) or `"complete"`; under CHAOS there is no fixed table, so `tableFor` / `superRodFor` / `explain` return nil |
| `seed()` / `setSeed(text)` / `rerollSeed()` | read or change the loaded save's seed |
| `legendaryHomes()` | `{ [mapId] = { grass = { {id, score, category} }, water = … } }`: where legendaries would appear |
| `tableFor(mapId, terrain, period?)` | the generated grass / indoor / water table (copy) in the running game's own shape, or nil. Gen 1: `{ rate, slots, buckets? }`. Gen 2 grass: `{ map, rates, slots = { MORN, DAY, NITE } }`; Gen 2 water: `{ map, rate, slots }`. Gen 4 grass: `{ rate, slots = { MORN, DAY, NITE } }`, water `{ rate, slots }`, slots `{ species, level, minLevel, maxLevel }`. With TIME OF DAY SPAWNS on, `period` (`"day"`/`"night"`) picks that roster, by default the one in force now; OFF has one roster and ignores it |
| `superRodFor(mapId)` | the Super Rod catches (copy): Gen 1 `{ { species, level } }`, Gen 2 fish rows `{ { chance, species, level } }`, Gen 3 `{ rate, slots = { { species, minLevel, maxLevel } } }`; or nil |
| `poolFor(mapId, terrain, period?)` | COMPLETE and RANDOM only (terrain `land`/`grass`, `water`, and on Gen 3 `fish.good`/`fish.super`): `{ [slot] = { species ids } }`, what each slot can turn into (its main species first, the cart's own species for the slot last where it keeps one of its homes); nil in other modes. With TIME OF DAY SPAWNS on, what it can turn into at `period` (STRICT leaves out species that only come out at the other time), that period's main species first |
| `encounters(mapId?, opts?)` | every species on a map (default: the player's) with its odds, method by method: `{ mapId, name, active, random, mode, period, time, sections = { { method, kind, time?, rate, mons = { { id, chance, minLevel, maxLevel, pooled } } } }, rare = { { id, category, method, odds } } }`. `method` is `grass`/`cave`/`surf`/`old`/`good`/`super`/`rock`; `chance` is percent of that method's encounters (the cart's slot odds; the pools of COMPLETE and RANDOM split as the `encounter.species` hook draws them, TIME OF DAY SPAWNS weights included; looks folded into their base); `pooled` when only a pool supplies it. `opts.period` `"day"`/`"night"` (default now); `opts.time` on Gen 2 and Gen 4 grass `"MORN"`/`"DAY"`/`"NITE"`/`"all"` (default now). Answers while inactive too, from the game's own tables (`active` false); under CHAOS (`random` true) only the game's own sections (the Old Rod, Gen 1's Good Rod, Gen 3's Rock Smash). `rare`: legendaries hosted there once the League is beaten and not owned (`odds` = 1 in that many). Read only. Since 0.18.0 |
| `currentMap()` | the player's map id (the last `map.entered`, else the engine's position), as the other functions take it. Since 0.18.0 |
| `areaName(mapId)` | the place's name as the game shows it (Town Map, landmark, map section). Since 0.18.0 |
| `locate(speciesId)` | `{ [mapId] = { land/grass/water = true } }`: where a species can be met under the current settings (empty under CHAOS, nil while inactive). What the Gen 3 Pokédex AREA page shows |
| `drawFor(mapId, terrain, period?)` | for a mod that picks species itself, once per pick (visible overworld spawns): `tableFor` under LIMITED / EVERY MAP, a draw from each slot's pool under COMPLETE and RANDOM, a fresh one-off draw under CHAOS; `period` as for `tableFor` |
| `legendaryFor(mapId, terrain)` | the LEGENDARIES roll for such a pick: a hosted, not-yet-owned legendary (1/1024), mythical (1/2048) or Ultra Beast (1/1024; `special` `"ultra_beast"`) id once the League is beaten, or nil |
| `speciesFor(mapId, rolled, ctx)` | HeartGold / SoulSilver / Black / White only, absent elsewhere (test by presence): for a mod that rolls the map's own table itself, what this mod makes of that roll. `rolled` `{ species = the engine's number or an id, level }` (not modified); `ctx` `{ terrain, table?, kind?, rng? }` as the `encounter.species` hook gets it. Returns id, level and the engine's species number (a form has its own), or nil to keep the game's (inactive, or not one of the map's slots). LEGENDARIES, the chain and the spawn mode are included, so don't also ask `legendaryFor` / `chainSpeciesFor`; once per pick. The hook runs the same code (`runtime.lua` `decide`) |
| `chain()` | the current shiny chain `{ species, count }`, or nil |
| `chainSpeciesFor(mapId, terrain)` | for such a pick: the chained species when the chain makes this encounter it (rolled here), else nil |
| `chainBonus(species)` | for an encounter of `species` (an id or the engine's number): `{ shiny = chance 0..1, perfectIvs = 0..3 }`, or nil. The consumer makes it shiny and sets the stats |
| `chainRecord(species, result)` | count a fight that wasn't a real battle (an overworld companion's): `"win"` / `"catch"` extend the chain, `"run"` ends it |
| `explain(mapId, terrain, period?)` | per-slot records: species, replaced, score, reasons, penalties (`period` as for `tableFor`) |
| `candidates(opts)` | the candidate pool, filterable by generation (`maxGeneration`, or `generations` = a list), terrain, level range and habitat |
| `profileOf(speciesId)` | one species' spawn profile (with `candidates`: `timeOfDay` `"day"`/`"night"`/nil, `timeOfDayOnly` when it only comes out then, and `evolvesFrom`, the species it evolves from) |
| `invalidate()` | drop cached tables |
| `trainerTeams()` | TRAINER TEAMS (shown as MODERN TRAINERS): `{ mode, maxGeneration, generations, active, levels }`; `active` while it is not OFF and species are registered (independent of MODERN SPAWNS); `levels` is TRAINER LEVELS (`off` / `match` / `tough`) |
| `trainerTeamFor(class, id, party)` | with the `trainer.party` hook's own arguments for the running game: a copy of the team that battle fields, or nil when TRAINER TEAMS leaves it alone |
| `trainerIdentity(class, id, party)` | who that battle's trainer is (`"rival"`, `"LEADER:ROXANNE"`, `"FALKNER:FALKNER"`, ...): rematches and rounds share one identity and so one family map; nil when left alone |
| `facilitySpecies(name)` | a battle facility's one-to-one species map for this save, `{ [original id] = new id }`, or nil (OFF, or no such facility on this cart). Names: `crystal_battle_tower`, `emerald_frontier` (every Frontier facility, the Battle Tents, Pyramid and Pike wild Pokémon), `trainer_hill`, `rs_battle_tower`, `frlg_trainer_tower` |
| `starter()` | the save's STARTER CHOICE pick from another region: `{ dex, generation, ball, species }` (`ball` `"grass"`/`"fire"`/`"water"`, `species` the registry id), or nil (no pick, or the cart's own starter). Since 0.25.0 |
| `starterChoice()` | `{ enabled }`: STARTER CHOICE's option (false on Yellow). Since 0.25.0 |
| `rivalRegion()` | RIVAL STARTER's region for this save (1 Kanto .. 9 Paldea, 10 Generation X; the cart's own under ORIGINAL), or nil while the rival keeps the game's own (SAME REGION without a pick, Yellow). Since 0.25.0 |

Every return value is a copy. The event `mod.modern_spawns.tables_changed` fires whenever
tables are regenerated, and `mod.modern_spawns.period_changed { period, previous }` when TIME OF
DAY SPAWNS sees the clock turn (a mod holding visible spawns can redraw them), and
`mod.modern_spawns.starter_chosen { dex, gen, ball }` when the player takes a starter on a
STARTER CHOICE screen. WoobleSpawns wraps `encounter.roll`, `encounter.fishing`,
`encounter.table` and `encounter.species` as the innermost wrapper (priority -100), so its
tables are what the engine rolls; outer mods can still suppress an encounter or post-process
it through `encounter.species` (see "Changing species on top" below).

`encounter.table` is the engine's preview, `mod.world:effectiveEncounters`, which Kanto Gear reads on
Gen 3 to 5 (its `ENCOUNTER_PREVIEW.md` is the contract) and Galar Rising on the DS games. `Runtime.previewOf`
answers it with `encounters()`'s odds, the pools of COMPLETE and RANDOM included, on the game's own scale of weights; on
HeartGold / SoulSilver for the `daytime` asked about, on Black / White the same in every season. Each list is
worked out once per set of pools and handed out as a copy. `H.previewAgainstOdds` in the tests compares the two on
every map.

### Changing species on top (randomizers)

A mod that replaces the species WoobleSpawns chose needs no export: wrap the hooks at any
priority above -100 and edit what `next` returns. `tests/compose_test.lua` holds this contract
on Emerald in every SPAWN MODE.

- `encounter.species(next, encounter, ctx)`: call `next(encounter, ctx)` first, then change the
  result. On Gen 3 its `species` is the engine's numeric slot and `speciesId` the same number
  (the engine's own unhooked result has `species` as a name, e.g. `"ZIGZAGOON"`, so read
  `tonumber(r.speciesId) or tonumber(r.species)`); hand back a numeric `species`. `ctx` has
  `mapId` and `terrain`.
- `encounter.fishing(next, rod, mapId, candidates)`: `next(rod, mapId, candidates)` returns the
  ONE rolled encounter (`{ species, speciesId, level, ... }`), not the list; change that. The
  Old Rod passes through WoobleSpawns untouched.
- Copy the table before changing it, and keep `level` and the other fields.
- Visible spawns don't run these hooks: Wilds of Hoenn applies WoobleSpawns' species and then
  its own `addSpawnFilter` filters, so register one there too.

A mod that suppresses step encounters and picks species itself (visible overworld spawns)
bypasses those hooks: it should read `drawFor`, `legendaryFor` and `chainSpeciesFor` per
pick (Wilds of Kanto Revival and Wilds of Hoenn do). On the DS games `speciesFor` answers all of it in one call.

For a mod that can't call anything (a wild-encounter guide reading
`game.data.encounters` / `gen2Encounters` / `gen3Encounters` directly, like Kanto Gear's on Gen 1 and 2),
**live sync** writes the generated species into those tables too, restored on OFF. Its gaps:
under CHAOS the live tables hold one snapshot per map visit; under EVERY MAP only visited maps
are synced; and if another mod writes the same tables, the last writer wins.

## How species are chosen

The game's own tables are the skeleton; only data the game lacks is added.

- **Generations.** `Config.generations(mod)` is the player's set: Gen 1 through N for a
  numeric GENERATIONS, or the `gen_1` … `gen_9` toggles under CUSTOM (shown only then, by
  `visible_if`). `Runtime.registeredGenerations()` intersects it with the generations that
  have registered species and wraps it in `Config.genSet`: `{ has, list, max, key }`. The
  generator and the trainer planner test `gens[c.gen]`. `key` enters every RNG hash and cache
  key: `"N"` for Gen 1-N, exactly the old single cap, so those settings never drift, and the
  list (`"1,3,6"`) otherwise. An empty set is inactive (the game's own tables). A pure ctx
  with a numeric `maxGen` and no `gens` means Gen 1 through it (the fixture tests).

- **From the running game:** each map's rate, slot levels, odds ladder and Super Rod groups;
  the tileset; which species are registered; their dex number, types and base stats; and
  evolution links (the ROM's own, plus the dex mod's for later species).
- **Shipped with the mod:** `data/spawn_profiles.lua`, built from PokéAPI's wild-encounter
  data: each species' usual wild level range, habitats, terrains, rarity and
  legendary/mythical status (and the Ultra Beasts, `ULTRA_BEASTS`: PokéAPI flags them neither). Species with no wild data (all of Gen 9) get an estimated
  profile from evolution stage, base stats and types.

Slots that held the same species form a *role*, and each role gets one new species, scored on
level fit (and not below its evolution level), terrain and habitat fit, sharing types with the
species it replaces or the map's theme, rarity against the role's share of the odds, and
penalties for repeats within the map and the previous few maps. A map's habitats and theme
types come from [src/map_context.lua](src/map_context.lua): its tileset or map type, plus
keyword rules on the map id for named places in every region (Mt. Pyre is ruins + GHOST, the
Lost Cave cave + GHOST). On a themed map (a theme type, or a place habitat such as cave,
forest, ruins, snow, desert, mountain, water or coast) the strict tier only takes species that
share a theme type or a place habitat; a thin tier widens as before. A shared "route" or
"general" tag is only a weak hint (`habitat_generic`), since nearly every species has one.
Legendaries never enter a table: each gets up to two home maps (levels 30+, fitting terrain,
habitat or theme), at most three per table, rolled after the game's own encounter and only once
the save has beaten the League (each adapter's `leagueCleared(game)`: the Hall of Fame on Gen 1
and 2, `FLAG_SYS_GAME_CLEAR` on Gen 3). How wide each mode draws is
`SpawnConfig.selection[mode]`: LIMITED (`seeded`) is the classic mode, the tightest draw plus a
`resemble` bonus per type a replacement shares with the species it replaces; COMPLETE draws
wider, so the two differ on one seed. COMPLETE gives each slot a small pool (its main species
first, then extras from coverage, then the cart's own species for that slot), as big as keeps
every member at `SpawnConfig.complete.min_share` (5%) of the table's encounters or more (a 40%
role holds 8; at most `max_pool`). A role under 5% (Gen 3's 4% and 1% slots, Gen 2's 4% and 1%,
Gen 1's 11/256 and 3/256) never draws a species of its own: `mergeSmallRoles` hands its slots to
the table's biggest role out at the same times (Gen 2 grass: one host for all its times when
one exists, else slot by slot), so those slots carry the host's species and pool; the slot odds
and levels stay the cart's. With TIME OF DAY SPAWNS the 3:1 lean is floored (`Rates.floored`,
used by `poolPick` and `Rates.section` alike): no member that may come out drops under 5% of the
table, and when a pool cannot keep everyone there, the other period's primary steps aside. Coverage seats only species
the player cannot evolve into (`evolved_by_evolving`: no non-special parent under the cap), so
every first stage lives somewhere and the rest come from evolving; a main species in a role
under 5% doesn't count as placed. The cart's own species go back into at most `original_homes`
(3) of their roles, the biggest first, and an evolved one not at all. COMPLETE's primaries take
`selection.complete.stage_penalty` per stage past the first, `mid_stage_penalty` more for one
that evolves further (a final second stage wins over a middle one), and `repeat_penalty` per seat
the species already holds; a role under 5% takes a first stage only (`small_role_first_stage`, a
filter in `eligible`). With TIME OF DAY SPAWNS, a role with room for one species (under twice
`min_share`) keeps its day pick at night (`keptByNight`), unless that pick is day-only under
STRICT. (Then the role holds a second, night pick, and by day the floor above sets it aside: the day
pick keeps the whole role. `tests/time_of_day_gen3_test.lua` checks the 5% and the PREFER lean on
`exports.encounters`, the odds the game draws with, never a model of its own: its old 3:1 model
knew nothing of the floor and failed on such a role, e.g. SKIPLOOM 4.5% where the game gives 9%.) An extra that misses a
themed map's theme tries the maps it fits and plain routes before any other. Gen 2 replaces a species across morning, day and night at once, keeping night-only
roles nocturnal. On Gen 3 the engine rolls its own table regardless, so the species is swapped
right after the roll, at the rolled level.

RANDOM (`randomized`, `selection.randomized.anywhere`) is a fixed world like COMPLETE's with nothing
scored. `buildAtlas` runs its first pass for the seats alone (which slots belong together, which host
a small role's), then `dealDeck` empties them and deals one shuffled deck of everything GENERATIONS
allow, evolved species included: a card to every seat, then to the rooms left. A seat has as many
rooms as keep each member at `min_share` at every hour (`seat.least`, up to `max_pool`). A deck that
runs out is shuffled again until every seat has a card and `selection.randomized.fill` (0.4) of the
rooms are taken, which leaves a route about as varied as COMPLETE's. The species only the wild can
give (`needsSeat`) are always in the deck and keep to seats that are there all year at 5% or more;
the others fill what is left, so where there is less room than species (Red: about 950 of 971) it is
evolved ones that stay out. STRICT still keeps one-time species to their time, and a seat's first
card is never one. Special species stay with LEGENDARIES. The draws come from one key,
`hash(seed, "deck", maxGen, dataVersion)`. Tables without pools (the rods of Gen 1 and 2) go through
`chooseAny`. CHAOS (`random`) keeps its stored value from when it was called RANDOM.

**TIME OF DAY SPAWNS** (OFF by default). OFF builds exactly what 0.13.x did:

- no extra pass;
- no extra RNG field, so `poolPick` keeps its single `rng:int`;
- no cache-key suffix.

With PREFER or STRICT, every table without a time per slot gets a second, **night** roster.
That is every Gen 1 and Gen 3 table, plus Gen 2's water and rods; Gen 2 grass already has its
MORN/DAY/NITE slots.

- **The night pass** has its own memory (`memory.night`) and appends `"night"` to every RNG
  key, so it never moves a day roster.
- **The day roster** uses the usual keys and memory.
- **Scoring.** Both passes score `tod_match` / `tod_mismatch`. The night pass also scores
  `tod_keep`, which keeps a role's day species unless it is a day one.
- **STRICT** is a hard filter at every tier, like the special filter, for species that only
  come out at one time: a main species must suit every period it is shown in, a COMPLETE pool
  member at least one.
- **COMPLETE pools** are shared by day and night: a role's night pick joins its day seat's
  pool. The coverage pass is period-neutral, so every species stays catchable at some hour.
  Each draw is weighted by `SpawnConfig.time_of_day.off_hours` (3:1 toward the current
  period; 0 for a STRICT species out of its time).
- **The clock** ([src/clock.lua](src/clock.lua)) is WoobleDex's:
  - its `clockSource()` export, else its stored option, else `"game"`;
  - the side-effect-free RTC reading on Ruby/Sapphire/Emerald, the device clock otherwise;
  - night 20:00-04:00, except Gold/Silver/Crystal, which use the encounter's own `daytime`
    (night from 18:00).
- **A turn** is checked in the roll hook before the engine rolls (Gen 3 rolls on the live
  tables), on `map.entered`, `world.tod_changed` and WoobleDex's `clock_source` changing. It
  re-applies live sync and fires `period_changed`.
- **The data** is `data/time_of_day.lua`, kept out of `DATA_VERSION` and every hash (see
  below). Its own version is part of the cache key only while the option is on.

- **Never below a first move (Gen 3).** The battle builds a wild Pokemon's moves from its
  learnset and stops the game when it knows none at its level ("species 803 has no moves at
  level 3": WoobleDex 1.22.3's Crabrawler started at Rock Smash 5). `A.firstMoveLevel` (Gen 3
  adapter) reads the live learnset; every encounter this mod decides (`decided` in
  src/runtime.lua: tables, CHAOS, COMPLETE, RANDOM, LEGENDARIES, chains) and each Good / Super Rod
  slot (`A.fishingValue`) is raised to it, species kept. With every species knowing a move at
  level 1 nothing moves. Trainer teams already skip such a species (`A.canShow`). Test:
  `tests/first_move_test.lua` (every learnset pushed to start at 10).

Tuning numbers live in `SpawnConfig`
([src/config.lua](src/config.lua)); shiny chains are [src/chain.lua](src/chain.lua).

## WoobNav (Kanto Gear app)

`src/woobnav/` registers a Silph Store app through Kanto Gear's module hook
(`mod:find("kanto_gear").exports.modules`, `api == 1`: `register{ id, label, category,
description, icon, accent, available, shown, open }`). Without the Gear nothing registers and no
hook is installed. While the app is open (`shown()` true) the Gear stands down entirely, so the
WoobNav draws and takes input itself:

| File | What |
|---|---|
| `init.lua` | state, the model (`exports.encounters` -> six-a-page cards; a species' HERE rows at each time of day), input actions, events, the registration |
| `gear.lua` | the Store spec: words, 24x24 pal/rows icon, translations (Kanto Gear's language) |
| `view.lua` | the two screens on 240x216 (Kanto Gear's bottom screen) and their hit-testing (pure) |
| `art.lua` | Kanto Gear's Pokegear palette in its light and dark variants (`A.setDark` swaps `A.C` in place), header plate, windows and buttons; its HGSS pixel fonts (`assets/fonts`, the Japanese atlases as their fallbacks); Pokémon pictures (Gen 1/2 coloured on the CPU, Gen 3 `frontPic`, the DS games through the engine's battle picture by the species' number in the game, painted once and read back), trimmed to their opaque part |
| `info.lua` | the summary page from the game's own Pokédex data (the sources WoobOS reads) |
| `display.lua` | where it shows, following the Gear's DISPLAY MODE: second display (gate at `render.compose` 900, async readback push), handheld (the game to the second display), combined / fullscreen split (Gen 1/2 and the DS games `render.viewport` capture + `render.window`; Gen 3 `Playfield.cutout` + `render.hud`); touches from `pollTouch`, `input.pointer`, Gen 3 `TouchControls` and a desktop mouse poll. No input layer: buttons stay with the game |
| `layout.lua`, `gate.lua`, `surface.lua`, `host.lua` | geometry, the second-display gate, the canvas, the engine seams; condensed from NaviPlay (MIT, same author), engine wraps keyed `__woobnav*` so they chain with NaviPlay's |

The theme button (top right, `View.hit` -> `"theme"`) flips `Art.setDark`; the choice is kept per
playthrough like Kanto Gear's Home: `mod.save` key `woobnav_dark`, plus `mod.storage`
`woobnav/theme` written at once and read on `save.loaded` / `save.created` /
`checkpoint.restored` (never at load: a storage read can name the playthrough).

On the DS games Kanto Gear lists them from 5.1.0. Its own hooks already turn off the engine's full-width
field (`src/core/ds/FieldLayer.lua`), so ours cost nothing there; without the Gear none is installed, which
`tests/woobnav_ds_test.lua` (Black; `woobnav_hg_test.lua` HeartGold, both with the `../../kanto-gear`
checkout when there) checks. `N.inBattle`: Gen 4 `game.battle`, Gen 5 `game.mode == "battle"`. A species
mod's number in the game isn't its National one: pictures and caught marks go by `rec.index`.
`tests/drivers/woobnav_ds_probe.lua` opens it from the Gear's Store in the running game, touches its way
through, walks, fights and closes it (a sandbox with `kanto_gear` and `modern_spawns`).

### The WoobPad app

`pad.lua` is the fallback: the WoobNav as a WoobOS app, registered on `game.ready` through WoobOS's
public API (`mod:find("woob_os").exports.apps.register`; its DEVELOPMENT.md, "Adding an app"). It is offered
(`available`) only while Kanto Gear has not registered the WoobNav, so there is never one of each. It draws in
WoobOS's kit (`env.K`), not on the 240x216 canvas: no hook, no canvas, no `display.lua` (whose
`render.*` wraps would turn off the DS games' full-width field). Everything shown is made in `build` /
`pageOf` when it changes, so a draw makes no garbage; the list is read again every 3 seconds, as the time
of day may turn. `here.lua` (a species' rows at each time of day) and `info.lua` (its page; on Gen 4 from the
API 3 species record) are shared with the Kanto Gear app. Species go to WoobOS's pictures as it knows
them: the id on Gen 1/2, the engine's number from Gen 3 on.

`exports._woobpad` is a test seam. `tests/woobpad_test.lua` walks every row and page on a game of each
generation, on a stand-in kit; `tests/drivers/woobpad_probe.lua` opens it in the running game (a sandbox with
`modern_spawns` and `woob_os`; `DS_SIZE`, `PAD_MAP`).

### Languages

LANGUAGE (`options.lua` `language`, default `en`) picks the WoobNav's words: `src/i18n.lua` loads
`lang/<code>.lua` for WoobOS's and Kanto Gear's seven languages (`en de es fr it ja pt-br`,
`T.CODES`, the row's order). `lang/en.lua` is the master: every key, and what another file
leaves out shows in English. The files are data only (an empty environment). Words stay out of
every RNG and cache key: `runtime.lua` returns early on a `language` change, so no table is
dropped and EVERY MAP's rosters stay. The game's own text (Pokémon and place names, categories,
Pokédex entries, ability and item names) is never translated. The Store tile's words follow
Kanto Gear's own language (`gear.lua` `translations`, `pt-BR` there).

The HGSS atlases have Latin and accents but no kana. `assets/fonts/ja_small.png` /
`ja_label.png` (+ `ja_glyphs.lua`) are image fonts of every kana plus whatever `lang/` uses that
HGSS lacks, rendered from Fusion Pixel 8px (OFL 1.1, Kanto Gear's Japanese face; notices in
`assets/fonts/fusion-pixel/`) at the HGSS heights and baseline, and `art.lua` hands them to
`Font:setFallbacks` (an image font only takes image fonts). After adding a character to a
`lang/` file, rebuild them (needs Pillow and the sibling kanto-gear checkout):

```sh
python tools/woobnav_ja_font/generate.py
```

`tests/language_test.lua` checks every file against English (keys, `%s`/`%d`), every character
against the fonts, and a live switch in the WoobNav that leaves the tables alone. The probe
driver takes `WOOBNAV_LANG=<code>` (in memory only).

`exports._woobnav` is a test seam (not API). `tests/woobnav_test.lua` covers the spec, the layout,
the gate, registering with the real Gear (Crystal) and the whole tap flow;
`tests/drivers/woobnav_probe.lua` shoots it in the running game (combined and fullscreen; a
stand-in Store hook where the Gear is switched off on the machine):

```sh
SHOT_DIR=<dir> POKEPORT_GAME=crystal POKEPORT_VERSION=crystal WOOBNAV_MAP=ROUTE_29   POKEPORT_DRIVER=mods/modern_spawns/tests/drivers/woobnav_probe.lua love .
```

## Starter choice

`src/starters.lua` (pure: lines by generation, `candidates`, `counterOf`) and
`src/starter_choice/` (loaded optionally from `main.lua`; a failure leaves everything else
working):

| File | What it does |
|---|---|
| `init.lua` | the lists (`S.list(ball)`: registered first stages of the ball's element within `Runtime.registeredGenerations()`, plus the cart's own, opening on it), the picker (`S.open`, `tick` with hold-repeat 0.35 / 0.14 s, the cry once settled, `slide()` over 0.18 s), per-ball session memory, the save record (`mod.save` `starter` = `{ dex, gen, ball }`, cleared for the cart's own) and the rival (`S.rivalRegion(entry?)`: RIVAL STARTER's region or nil; `S.rivalDex(ball, entry?)` his first stage there, `beats` or, under MODERN TRAINERS, `fair`) |
| `view.lua` | the look in `render.hud` at priority 110, from the host's layout in game pixels (`H.layout`: `box`, `pic`, `keys`, rows; `unit` = game pixels a kit unit, 0.8 on Game Boy screens) mapped by `compat.lua`: the element's box and scene, the Pokémon drawn again in it at window resolution (`V.picture`; `pic.paint` colours a picture of shades), the plate, name, ticks and keys. It covers the game's own window, which keeps drawing underneath: `withSlide` turns the game's one draw of the picture into two quad-cropped draws and centres a settled one. WoobleSpritePack's `restBox(image)` export says where its Pokémon stand at rest (`Compat.restBox`), right from the first frame; for any other picture, or an older pack, `V.measure` reads a picture's opaque box: once for a still one, and for a sprite pack's animation (by species) 24 times over its first two seconds, keeping the middle reading, so a hop doesn't shift it; `pic.room` draws a taller Pokémon smaller (Red's page), so the screen still works if the look can't be drawn. `input.pointer` taps on the keys. Both hooks are wrapped only while a picker is open (`attach` / `detach`); `Picker:lock()` keeps the picture up without keys once A is pressed |
| `compat.lua` | WoobleView `uiMap()`, OmniUI's exports / `overlay` option, WoobleOS layers on top (`woobBusy`) |
| `omni.lua` | OmniUI: `registerScreen("modern_spawns_starter")` (picked over OmniUI's own kinds) drawing a card per ball with `view.lua`'s parts from `Host.omniModel(state)`; the game's own screen keeps the input. Also keeps OmniUI's own starter renderer (which calls `onDone` itself and so gave the starter twice) off our bag |
| `gen1.lua` | Red/Blue `oaks_lab.lua` rows through `script.command`: `push_screen DexEntryMenu` (the page's `update` / `draw` overridden on the instance, the species swapped in place), `ask`, `_OaksLabReceivedMonText`, `give_pokemon`; `_OaksLabRivalReceivedMonText` (RIVAL STARTER, picker or not: the script names the ball he took); `load_player_starter_name` |
| `gen2.lua` | Elm's `pokepic` / `cry` / `waitbutton` (the instance's `pollWaitButton` ticks the picker) / `writetext` (the name swapped in `vm.text` for that box) / `getmonname` / `givepoke` |
| `frlg.lua` | after `showmonpic VAR_TEMP_2` a native wait (`ctx.mode = "native"`, `nativePoll`) ticks the picker; A sets `VAR_TEMP_2` (`S.setVar`); after `givemon VAR_TEMP_2` (picker or not) `VAR_TEMP_3`, the rival's species, follows RIVAL STARTER; the confirm text goes through our own text key; `MonPic.draw` wrapped once (`__modernSpawnsStarter`) to slide, centre and refresh the animated frame |
| `rse.lua` | the engine's `StarterChoose` wrapped once and re-pointed: `species` (label, picture, Emerald's give, `IsStarterInParty`, the credits: the open bag's picker, else the saved pick for that ball), `frame` (up / down in `input`), `open` (records the pick before the screen's `onDone`, arms a one-shot `Party.giveMonToPlayer` swap for Ruby/Sapphire's named gift) |

After the pick the game's flags stay the ball's (Red `EVENT_CHOSE_*`, Crystal
`EVENT_GOT_*_FROM_ELM`, Gen 3 `VAR_STARTER_MON`: the rival, the roamer). What names the
starter later is answered with the pick: Red `load_player_starter_name` (`gen1.lua`), FR/LG
`specialvar GetStarterSpecies` (`frlg.lua`), RSE's type lesson `loadword` and Ruby/Sapphire's
`specialvar IsStarterInParty` (`rse.lua` `H.sync`, a `script.command` wrap only while a pick is
saved; Emerald's goes through `StarterChoose.species`).

Trainers (RIVAL STARTER, `TR.setRivalSource(S.rivalRegion)`): `trainer_runtime.lua` wraps
`trainer.party` while the rival's region differs from the cart's (or MODERN TRAINERS / TRAINER
LEVELS is on). `rivalSwap` moves each rival row whose ORIGINAL species is a starter line to the
region's line of the same element at the same stage (`Trainers.starterSwap`); with MODERN
TRAINERS on, `planIdentity`'s 8th argument `hint` (a function of the weaker type -> dex) makes
the rival's tier 1 that region's line when every appearance fits, and `rivalSwap` runs after
the plan for a region outside GENERATIONS. RANDOM: `Rng.hash(seed, "starter_rival")` over the
cart's own region and GENERATIONS' with every starter registered. SAME REGION without a pick:
teams byte-identical, no `ALGO` bump.

Tests: `tests/starter_choice_test.lua` (Red: lists, GENERATIONS / CUSTOM / OFF / Yellow, the Oak's
Lab rows, the rival with MODERN TRAINERS off and on), `tests/starter_choice_gen3_test.lua`
(Emerald and Ruby through the real `StarterChoose`, FireRed's lists). The engine probe
`tests/drivers/starter_probe.lua` (Red, Crystal, FireRed, Ruby, Emerald) shoots each screen,
mid-slide included, taps both keys and logs the look's cost; `STARTER_THEME=dark`, `STARTER_LANG=ja`,
`STARTER_ONLY=3`, `STARTER_NOPACK=1` (Gen 3: the engine's own pictures),
`STARTER_NOOMNI=1` (OmniUI's overlay off in memory), `STARTER_DPI=3` (our canvases take a phone's
DPI scale unless they name one), `STARTER_MEASURE=1` (Gen 3, with `STARTER_DPI`: every starter's
centring offset at DPI 1 and at `STARTER_DPI`, which must match, then stops). `View.measure` must
keep its canvas at `dpiscale = 1`. The probe keeps the first-run setup shut.

## First-run setup

`src/setup/` (loaded optionally from `main.lua`, after STARTER CHOICE; shares its `T`):

| File | What it does |
|---|---|
| `init.lua` | the save's mark (`mod.save` `setup_pending`, set on `save.created`; a loaded save has its own bucket, so it never sees it), the trigger (a `render.hud` wrap at 105 only while marked: `Host.free` for 0.6 s in a row opens it), the session (pages `welcome`, `Setup.KEYS` minus Yellow's starter pages and BOSS POWER-UPS without MODERN TRAINERS, `summary`; choices from `options.lua`, GENERATIONS' CUSTOM only when already set), input (`Setup.input(pressed)`, presses ignored for 0.35 s after opening), DONE (`Setup.write`: `ManagerState.setOption` with a stand-in self, Gen 3's `save` = `{ options = game.options }` as its own Manager does; `Config.write` if that fails) |
| `host.lua` | free in the field (Gen 1: the overworld on top and still, as WoobleOS tests it; Gen 2: empty stack and `world:acceptsMenuInput()`; Gen 3: field running and unlocked, no stack layer, `Hud.busy()` false, START allowed; HeartGold / SoulSilver: roaming and `world:isBusy()` false; Black / White: the field on screen and the engine's `quickSaveAllowed()`, as `isBusy()` there says busy until Route 1, past the gift box), the screen (Gen 1/2 a non-opaque state on `game.stack`, `screenId` writes refused for OmniUI; Gen 3 a `Stack.push("modern_spawns_setup", layer, { hideBelow = false, isMenu = true })` layer whose `handleInput` the HUD calls), sounds |
| `view.lua` | the card in `render.hud` at 120 and taps in `input.pointer` (both only while open, taps over the card swallowed), game pixels through WoobleView's `uiMap()` or the viewport; `describe(key, value)` is each choice's line (`setup.<key>.<value>`, GENERATIONS `n` / RIVAL STARTER `region` formatted). One look on every page: the grass element. `V.place` sizes the box to the window (big under the picture on an upright phone, inside the safe area). Up to four choices get a key each (`choose`; two by two when a row is too narrow, `session.cols`, which `Session:moveRow` reads), more get arrow keys. Button caps are hidden on a phone until a button is pressed (`Setup.buttonsUsed`) |

The look itself is `src/look/`, with nothing of the setup in it:

| File | What it does |
|---|---|
| `init.lua` | shared by the setup and STARTER CHOICE (`main.lua` passes it as `Look`): the one kit, the theme rule and the elements' colours and scenes |
| `kit.lua` | box, plate, key, lettering, text, ticks, arrows, button caps, the light sweep; built with `{ read, load, log, theme }` and measured in units of about one GBA pixel (`K.frame(sc, x, y, now)`). A shader that won't compile is drawn plain |
| `words.lua`, `key_shaders.lua`, `box_shaders.lua` | copies of WoobOS's `battle_words.lua`, `battle_shaders.lua` and `dialogue_shaders.lua` (same author): change them there first, then copy |

Theme (`Look.theme`): Gen 1 and 2 `retro` / `retroDark`, Gen 3 `light` / `dark` / `oled`, dark when the
player's WoobOS theme is; light without WoobOS. The box and key shaders work in window pixels (LÖVE
transforms the vertices first), so draw with `G.origin()`.
Fonts are in `assets/fonts/`; `tools/look_ja_font.py` (needs fonttools) cuts M PLUS 1p to its kana,
`tools/look_retro_font.py` the Retro look's Galmuri11 from WoobOS's two files (made there for its digits:
WoobOS's DEVELOPMENT.md). Rerun both after a new character in `lang/`.

Words: `lang/*.lua` `setup.*` (all seven; `setup_test` checks none is missing). Test:
`tests/setup_test.lua` (Red: mark, trigger, pages, summary edits, DONE through the Manager,
Yellow, words). Probe: `tests/drivers/setup_probe.lua` (Red starts a NEW GAME without the intro,
Gen 2 marks the boot save, Gen 3 a NEW GAME; `SETUP_LANG=de`,
`SETUP_THEME=dark`, `SETUP_SIZE=540x1100`, `SETUP_CHECK=1` for taps, a high-DPI canvas and the draw's
cost); its writes are only logged.

## Trainer teams

TRAINER TEAMS (option key `trainer_teams`, shown as MODERN TRAINERS; OFF / ON / ON + ITEMS,
default OFF) lives apart from the wild tables:
[src/trainers.lua](src/trainers.lua) (pure planner), [src/trainer_items.lua](src/trainer_items.lua)
(item catalog), [src/trainer_runtime.lua](src/trainer_runtime.lua) (option, cache, hook),
`src/adapters/trainers_gen<N>.lua` (each game's trainer data and party shape) and
`src/facilities_gen<N>.lua` (battle facilities). It follows GENERATIONS and the save's seed,
not MODERN SPAWNS, and never touches the wild generator's RNG keys or memory: wild output is
identical with it ON or OFF.

- **TRAINER LEVELS** (`trainer_levels`, OFF / MATCH / TOUGH, default OFF, independent of
  TRAINER TEAMS): `trainer_runtime.lua` `levelsFor(battle)` raises a story battle's rows by one
  amount until the team's mean meets the player's party mean (`adapter.playerLevels(game)`:
  Gen 1/2 `save.party`, Gen 3 `session.party`, eggs out) plus TOUGH's `bonusOf` (Elite Four,
  Champion, the rival's `lastTop` battle +4; a Gym, the rival, a villain leader, Gen 3 `story`
  else Gen 1/2 `boss` +2; `TrainerConfig.levels`). Never lowered, capped at Lv 100; nil when no
  row rises, so OFF and an already-strong team are byte-identical. The raised levels go to
  `battle.levels`, which each adapter's `write` applies (Gen 2 rebuilds the Mon and keeps its
  own custom moves while the species stays). With TRAINER TEAMS on, the planner gets rows at
  the raised levels with `raised = true` (`Trainers.team` then drops the rival starter's
  `exact` stage pin, so it evolves); with it off, `evolveOwn` walks `Trainers.stageFor` over an
  index of the cart's own generations (`ownState`). Held items keep the game's own levels.
  Facilities never scale. Tests: `tests/trainer_levels_test.lua` (Red) and the TRAINER LEVELS
  blocks of `trainers_gen2_test` (Crystal) and `trainers_gen3_test` (Emerald).
- **The hook.** `trainer.party` is wrapped at priority -100 only while TRAINER TEAMS or TRAINER
  LEVELS is not OFF, and unwrapped when both are OFF (on Gen 3 any wrapper reroutes every battle through the
  engine's mod path). Story trainers only: Gen 2's Battle Tower call (member id 1), link
  battles, Gen 3's trainer ids 0, 1024 and nil pass through.
- **Identity and families.** A trainer's rematches share an identity (the rival is one across
  every class it fights under). Each original evolution family of an identity maps to one new
  family, drawn with `Rng.hash(seed, cap, "trainers", identity, root)`; the shown stage follows
  the level (non-level evolutions at Lv 25 / 35) and is never below the original's. Gym
  Leaders and the Elite Four are typed (`GYM_TYPES` per adapter); a gym may keep an original
  family at a penalty when the cart has too few of its type. Scoring: shared types
  (`type_weight`) plus `bst_per_point` per point of base stat total away from the original,
  where a typed boss measures from the original + `gym_bst_lift` (60), so it favours the
  stronger families of its type (`TrainerConfig`, `src/config.lua`).
- **Generations** apply to trainers as to wild spawns: `TR.generations()` is
  `Runtime.registeredGenerations()` (a `Config.genSet`). `Trainers.index(pool, key, gens)`
  allows `gens[c.gen]`; `ix.next(id)` steps through a stage left out only for its generation
  (GEN 2 + 4: Happiny -> Blissey), which never happens for Gen 1-N. Items take `gens` (the
  picks plus the cart's own generations) in place of `maxGen`.
- **The rival's starter** (`planIdentity`'s `rival` flag: identity `"rival"`, or May / Brendan
  on Ruby/Sapphire/Emerald via `info.rival`). The original rival's starter beats the player's,
  so its line is replaced by a starter line the player's starter beats (`Trainers.BEATS`
  twice: Fire -> Water, Water -> Grass, Grass -> Fire), with no shown type in
  `Trainers.RESISTS` of the player's type, at exactly the original's stage in every fight
  (`plan.exact`, `stageFor`'s `maxStage`). Its starter lines are planned before its other lines.
  Falls back to the usual tiers (still stage-capped) when nothing fits.
- **Moves.** A Pokémon the game gave custom moves gets a built set (`buildSet`): the best
  same-type attack of each of its types, one coverage attack, one listed status move, then the
  rest, all from its own level-up moves at that level.
- **Items** (ON + ITEMS): an item is offered only when its generation is at most
  `max(cap, the cart's generation)`, it exists, and its held effect runs (the cart's own, or
  WoobleDex's `_held` / `_heldModern`). Who holds an item scales with progress
  (`trainer_runtime.lua` `holdersOf`, numbers in `TrainerConfig.items`): the battle's stage is
  its ace's level (early < `mid_level` 20 <= mid < `late_level` 35 <= late). Elite Four and
  champions (adapter `elite`) and the rival's final battle (top level = the identity's
  `lastTop`): every Pokémon, `strong`. The rival's first battle (`firstTop`): none. Another boss:
  its ace always (`basic` early, `ace` mid, `ace` + `strong` late), each other with
  `others[stage]`. Ordinary trainers: `ordinary[stage]` items per team (fraction = chance of one
  more), the strongest first, `basic` only, the game's own items counting. `basic` = type
  booster or Berry; `strong` gates the competitive rows of `Items.ACE`. No item twice on a team,
  told apart by `adapter.itemNumber` where the game has one. The game's own held items are kept. Choice Band / Specs read each move's `category` from the adapter: with WoobleDex's
  MOVE SPLIT on, the move's own class (Gen 3: its hub `Types.__ndxSplit.categoryOf(num)`, nil
  while off; Gen 2: its `move_split` option and `moveById(id).damageClass`), else the split by
  type. `exports._trainerMovesFor(id, level)` is the test seam
  (`tests/trainers_move_split_test.lua`; WoobleDex installs the hub on `game.ready`).
- **Facilities.** Each facility gets one one-to-one species map per save
  (`Planner.facilityMap`: replacements come only from species outside the facility's own, so
  two sets never collapse into one species). The facilities' own "no repeated species / item"
  draws therefore pick the same sets ON as OFF, and cannot hang. Wrapped engine functions,
  installed once and re-pointed on reload, answering the engine's own result on OFF or any
  error: Crystal `BattleTower.roster`; Emerald `D.pack` (`mons`, `brains`, `tents`),
  `Pyramid.generateWildMon`, `Pike.tryGenerateWildMon` and `Hill.trainer`; Ruby/Sapphire's
  tower `T.pack`; FireRed/LeafGreen `Tower.buildEnemyParty`. Unown stays itself in the Frontier
  (the Factory's draws skip it by species). `tests/facilities_gen3_test.lua` and
  `tests/trainers_gen2_test.lua` pin the same-draws property.

- **Boss power-ups** (BOSS POWER-UPS, `boss_power`, ON by default, `visible_if` TRAINER TEAMS
  `not_equals` OFF). [src/trainer_power.lua](src/trainer_power.lua) is pure: `Power.plan(p)`
  picks at most one `{ slot, kind = mega | z | tera, teraType, item }` for a battle's ace
  (`Power.ace`: highest level, ties to the last, as `itemsFor`). `Power.tierOf`: `finale` (the
  adapter's `elite`: every adapter's Elite Four, Red's `ELITE` included, the rival's battle at its identity's `lastTop`, a `villain = "leader"`
  battle at its `lastTop` unless `villainFinale == false`) always; `boss` (`boss` and not
  `story == false`, the rival in between, villain leaders) `TrainerConfig.power.boss_chance`
  0.75; `admin` (`villain = "admin"`) `admin_chance` 0.5, Mega / Tera only; none for the
  rival's first battle (`firstTop`) and ordinary trainers. The roll is drawn from
  `Rng.hash(seed, cap, "trainers", "power", key)` before anything else. A kind is allowed when
  WoobleDex says so (`exports.gimmicks.foeAllowed`: its option on, the player owns the key item)
  and `gens[6 | 7 | 9]`. Mega needs a held stone (`megaStonesFor`, not Rayquaza's move nor a
  gendered row) and `adapter.powerItems`; a Z-Move a damaging move of the theme type (else the
  ace's first type) in `adapter.movesFor` and `zCrystalFor`. Theme: `gymType`, the team's element
  (`TEAM_THEMES`, the ace's own first), the rival's starter element, the ace's first type.
  - Runtime: `TR.party` plans after `itemsFor`, puts `power.item` in the ace's item slot (Gen 3
    `A.powerItemNumber` = `ItemsData.toNumericId`: a stone has no held effect, so
    `itemNumber` refuses it), keeps the plan in `cache.power[battle.key]` and hands WoobleDex
    `TR.powerAsked` (`setTrainerPlanner`). WoobleDex asks as the battle starts with
    `{ trainerId, trainerClass, ... }`; `adapter.keyOf(info)` turns that into `read`'s key
    (Gen 3 `trainer:<id>`, Gen 1 `<class>#<partyIndex>`, Gen 2 `<class>:<memberId>`).
  - Villain roles, read by nothing but the planner (species, items and ALGO unchanged): Gen 3
    MAGMA / AQUA LEADER, BOSS and FireRed's LEADER GIOVANNI `leader` (BOSS `villainFinale =
    false`: Hideout / Silph are never his last), MAGMA / AQUA ADMIN and TEAM ROCKET "ADMIN"
    `admin`; Gen 1 OPP_GIOVANNI `leader` (Gen 1 identities now carry `firstTop` / `lastTop`);
    Gen 2 EXECUTIVEM / EXECUTIVEF `admin`. Gen 3 `story`: the adapter's `boss` also takes in
    every COOLTRAINER (its class holds "TRAINER"; held items since 0.15.0), so power-ups use
    `story` (the BOSS classes, POKéMON TRAINER with a name) instead.
  - Two trainers at once: WoobleDex asks for one trainer a battle. On Gen 4 `trainers_gen4.lua` `A.install`
    wraps `Modes.trainer` and names the second trainer and the player's partner in `adapter.beside` while
    their teams are built, so `powerFor` plans nothing for them; on Gen 5 only the partner (Cheren, Bianca):
    no script there pairs two bosses. The scripts' pairs with a boss: Lance (733) + Clair (734) beside
    Silver (735-737), Ariana (479) + a Grunt beside Lance (675). Real-engine check:
    `PAIR=733,734,736 KIND=...` with `tests/drivers/power_ds_probe.lua`.
  - Dynamax: where Galar Rising lets a boss Dynamax (its band in the Bag), WoobleDex offers no
    power-up to either side, so Dynamax comes first; the planned stone is then simply held.
  - HeartGold / SoulSilver / Black / White: `powerItems` (stones and crystals are the engine's own item ids
    there), `adapter.movesAt(battle, slot, species, level)` (the moves it will really have, which `write` gives
    it; it takes `movesFor`'s place), and the hash is hashed once more: trainers with neighbouring numbers
    draw nearly the same first number from one hash, so a whole region's Leaders went the same way (Gen 1-3
    keep that, so saves don't change). A partner on the player's side gets no plan (`adapter.beside`). WoobleDex finds
    the slot in the team as it was built; HeartGold reorders `trainer.party` as Pokemon come out
    (`Switching:_moveUp`). Tests `trainers_power_ds_test.lua` (Black) / `trainers_power_hg_test.lua`; driver
    `tests/drivers/power_ds_probe.lua` (`KIND=mega|z|tera`, a real battle, sandbox only).
  - Test: `tests/trainers_power_test.lua` (pure rules, then every Emerald story trainer with
    WoobleDex: no key item none, the tiers, admins never Z, stones held, species and items the
    same ON / OFF, GENERATIONS 1-5 none).

Bump `ALGO` in `src/trainer_runtime.lua` when a change would hand existing saves different
teams, and say so in the CHANGELOG.

## Web spawn finder (WoobleDex site)

Where every wild Pokémon lives for a save's seed, on the WoobleDex Pokédex site: a **MAP tab**
on every Pokédex page (that Pokémon's places) and a full **spawn finder** page (BY POKÉMON / BY
AREA). Both run this mod's own `src/` Lua in the browser (wasmoon: Lua 5.4 in WebAssembly), so
the generator is never re-implemented. Every game: Red, Blue, Yellow, Gold, Silver, Crystal,
FireRed, LeafGreen, Ruby, Sapphire, Emerald, always with WoobleDex. Nothing in `tools/web/`
ships (`.modkitignore`).

```bash
# from the gen1recomp root: snapshot a game + the real mod's answers over a grid of settings
luajit mods/modern_spawns/tools/web/export.lua emerald        # or red, crystal, firered, ...
# from tools/web: the page's engine (same wasm build browsers load) against those answers
npm install && node parity.mjs all                           # or one or more games
# copy it into the WoobleDex checkout next to this one (docs/spawns/); commits nothing
node publish.mjs
# view the dev copy: serve the mod root, open /tools/web/site/index.html?game=crystal&seed=WOOBLE;
# view the site copy: serve national_dex_gen3/docs, open /pokedex/#bulbasaur/map or /spawns/
python -m http.server 8765 --bind 127.0.0.1
```

Files (`tools/web/`):

| File | What |
|---|---|
| `export.lua` | one game's snapshot (`out/<game>.lua`) and the real mod's answers (`out/<game>_expected.txt`) |
| `spawn_web.lua` | replays the adapter from a snapshot, mirrors `Runtime.encountersAt` |
| `parity.mjs` | the page's engine against `_expected.txt`, every game |
| `publish.mjs` | copies the site into `national_dex_gen3/docs/spawns/` |
| `ignore.mjs` | keeps `out/` and `node_modules/` out of this mod's package (below) |
| `site/finder.js` | the engine: boots wasmoon, loads a snapshot, builds a seed, answers `where` / `encounters` |
| `site/spawns.js`, `spawns.css` | shared by both pages: settings, the explanation and settings card, the engine queue and caches, the places list, the region map |
| `site/index.html` | the full finder page |
| `site/maptab.js` | the Pokédex's MAP tab (`mapTab({ key, dex, form, name, wild, gameHint })`) |
| `site/paths.js` | where the files are (dev copy; `publish.mjs` writes the site's own) |

- **`export.lua`** loads the cart headless with WoobleDex (Gen 3 `H.mountGen3`/`H.gen3Data`,
  Gen 2 `H.gen2Data`, Gen 1 `Data:load` with the cart's own encounters / field / maps / map
  order swapped in, as `yellow_test` does), builds the world exactly as `src/runtime.lua` does
  (the generation's adapter over the merged registries, `SpeciesPool.build` with WoobleDex's
  `evolutionsOf`) and writes `tools/web/out/<game>.lua`: every map's `tables` / `fixedTables` /
  map record (tileset and environment only, all MapContext reads) / name, the `mapOrder`, the
  finished candidate pool, the registered ids and names, Gen 2's `timeOf` habits and rod-less
  maps (`hasWater`), and the region map. It also writes the real `exports.encounters` (Gen 2
  grass: `time = "all"`) for every listed map over 3 seeds × COMPLETE/RANDOM/LIMITED × GENERATIONS
  (GEN 1-9, GEN 1-3, GEN 1-9 + GENERATION X, CUSTOM 1,3,6) plus TIME OF DAY strict/prefer
  (`<game>_expected.txt`) and checks `spawn_web.lua` against it under LuaJIT. A case's `gen` is
  `"N"` (GEN 1-N) or a list (`"9,10"`, `"1,3,6"`), as the page passes generations.
  - The tables are copied **before the mod is asked anything**: live sync writes the generated
    species into the game's data, and on Gen 1/2 the registry is that very data.
  - Every map stays in the snapshot, even one with nothing to list (Gen 2 rods on a map
    without water): the generator draws for each map in map order and those draws move its
    history. Only the page's list (`mapList`) leaves them out.
  - A name several maps share (a Gen 1/2 cave's floors) becomes the map's id, so the list can
    tell them apart.
- **`spawn_web.lua`** replays the adapter from the snapshot and mirrors `Runtime.encountersAt`
  for an active save without LEGENDARIES. Change one, change the other: the parity check fails
  when they drift. Re-run export + parity (and publish) after any change to the generator,
  rates, adapters, `encountersAt`, the profile data or WoobleDex's species.
- **`site/finder.js`**: wasmoon's `doString` runs on an unanchored Lua thread, so a garbage
  collection mid-call frees the running code ("memory access out of bounds", `_ENV` nil; every
  release through 2.0.0-next). It uses `doString` only at boot with the collector stopped, then
  calls Lua functions, which are safe. One engine serves every game (`loadGame` swaps the
  snapshot). `loadGame` also hands the page each species' `parent` (evolves from) and `special`
  (legendary / mythical / ultra_beast).
- **`site/spawns.js`** runs every engine call through one queue (a game switch never lands
  mid-build), keeps each game's info, and caches `where` per game + seed + options + period, so
  after the first build (about 1-2.5 s) every other Pokédex page answers at once.
- **Parity (WoobleSpawns 0.21.1 + WoobleDex 1.25.0):** all 11 games identical under LuaJIT and
  under wasmoon, 36 cases each (Red 22,272 lines, Crystal 66,044, FireRed 48,550, Emerald 41,466, ...; slowest
  build 0.9-1.1 s Gen 1, 1.7-1.8 s Gen 2, 1.5-1.7 s Hoenn, 2.6 s FireRed/LeafGreen). Snapshots are 0.4-0.5 MB each.
- Only LIMITED, COMPLETE and RANDOM can be shown: EVERY MAP and CHAOS draw as you play. (A link names the
  mode `mode=limited` or `mode=random`; COMPLETE needs none.)

### Settings, the explanation and the seed box

Both pages open with the same explanation (`introBox`): what the map is, that it needs the
WoobleSpawns mod (without it the game keeps its original wild Pokémon), and where the seed is
in game (OPTIONS → WOOBLESPAWNS → SEED). The SEED box is empty and red (pulsing, unless the
player asked for reduced motion) until a seed is typed. The options a seed's spawns depend on
(SPAWN MODE, GENERATIONS with CUSTOM and GENERATION X, TIME OF DAY SPAWNS and day/night) fold
away under one line that names them. Everything is kept in `localStorage` (`woobspawns.settings`),
so a seed typed on one page is there on the other. On the finder a link carrying a seed is a
whole setup: options it doesn't name are the defaults, not what the browser remembers.

### The MAP tab (in the Pokédex)

`docs/pokedex/index.html` (WoobleDex's repo) adds `map` to its tabs and, only when it is opened,
imports `../spawns/maptab.js`. A form matches the finder's species by its link key
(`vulpix-alola` = `VULPIX_ALOLA`; every form id in every snapshot has a Pokédex key, checked),
a base Pokémon by its dex number. A look the finder folds into its base (Flabébé's colours)
shows the base's places; a form that is never wild (Rotom-Wash) says so and shows the base's.
When a Pokémon has no place it says why: legendary / mythical / Ultra Beast (LEGENDARIES only), GENERATION X
off, a generation left out, else the nearest earlier stage that is wild ("Catch Gible and evolve
it", with Gible's map), else LIMITED. A row opens the finder on that area; "Open the spawn
finder" opens it on the Pokémon. Before the player has stored settings, the game follows the
Pokédex's evolutions game (Red, Crystal, else Emerald).

### Publishing

`publish.mjs` rewrites `national_dex_gen3/docs/spawns/` whole (only a folder holding its
`.woobspawns` marker): the pages and modules, the engine's Lua at the paths `finder.js` asks for
(`engine/src/...`, `engine/tools/web/spawn_web.lua`), the snapshots as `games/<game>.txt` (text,
so GitHub Pages compresses them), wasmoon with its MIT licence (`vendor/`, no CDN), and a
`paths.js` pointing at them (the Pokédex at `../pokedex/`). It lists every file in a managed
block of WoobleDex's `.modkitignore`, as WoobleDex's own `tools/build_dist.py` does for `dist/`:
modkit only skips exact paths, and the site must never ship in WoobleDex's package. About 5.6 MB.
Committing and pushing the WoobleDex repo is a separate, deliberate step: the snapshots are each
game's own encounter tables and region map grids.

`ignore.mjs` does the same for this repo: `out/` and `node_modules/` are gitignored, but modkit
never reads `.gitignore`, so a local `modkit pack` would carry them. Their files are listed in a
managed block of `.modkitignore`, rewritten by `parity.mjs`, `publish.mjs`, `export.lua` and
`npm install`.

### The region map

Our own SVG schematic, never the game's map picture. `export.lua` writes one shape for every
game: `region = { name, panels = { { name, width, height, layout } }, sections = { [id] = { name,
kind, panel, x, y, dungeon } } }`, layout cells holding section ids (-1 none). A map's section:
Gen 3 `regionMapSectionId`, Gen 2 its landmark, Gen 1 its town map location (numbered by name).

- Hoenn (R/S/E): the Pokenav map's 28×15 layout; a dungeon at its region map rectangle.
- Kanto + Sevii (FR/LG): the four region map layouts and their dungeon grids. Places the map
  has no spot for are put where they are in the game: the Tanoby chambers west to east along
  Tanoby Ruins, the S.S. Anne at Vermilion, Altering Cave on Outcast Island.
- Gen 1 (16×16 town map points) / Gen 2 (Johto and Kanto landmark pixels ÷ 8): the outdoor
  places (maps with connections) get a cell at their point, each connection is drawn as a line
  of cells (a route keeps the cells between it and a town, two routes split them), and
  everything else is a dungeon at its point.
- The page crops each panel to what it shows, puts two a row, colours cells town / land / sea
  route (a section whose maps all surf and none walk is sea) and draws dungeons as diamonds,
  nudged apart where several share a spot.
- A species' places: one numbered pin per place matching its list row (cave floors share their
  section's pin; overlapping pins take the nearest free spot). Gen 2's per-time rows are merged
  into one row per place and method ("any time", or the times; each time's chance under the
  best when they differ). Hovering a row or pin lights the other.
- BY AREA: the map is a picker (a town or route is clicked square by square, a dungeon on its
  diamond). A place opens its first wild map in list order; its other maps (a cave's floors)
  are buttons under the map. The chosen area, picked on the map or from the search list, is
  marked.

Still open: a Web Worker so a build doesn't block the page for its second or two, and
regional-form sprites in the finder's lists (the PokeAPI picture by dex number is the base's).

## Regenerating the profile data

```bash
cd pokemon_spawn_generator
python -m pip install requests
python generate_spawn_data.py --out <a folder outside the mod> --lua ../data/spawn_profiles.lua
```

Regenerating `spawn_profiles.lua` changes `DATA_VERSION`'s inputs and reshuffles every seed,
so only do it on purpose (CHANGELOG). The day/night data is separate and can be regenerated
alone:

```bash
python generate_spawn_data.py --out <a folder outside the mod> \
  --time-of-day ../data/time_of_day.lua --tod-report <folder>/tod_report.json
```

- **Where the calls come from.**
  - **#1-493:** PokéAPI's time-of-day encounter conditions, which only Gold/Silver/Crystal,
    HeartGold/SoulSilver and Diamond/Pearl/Platinum record. Johto decides for #1-251 and
    Sinnoh for the rest.
  - **Newer species:** [pokemon_spawn_generator/time_of_day_overrides.py](pokemon_spawn_generator/time_of_day_overrides.py),
    our own review of their Pokédex text. The report lists the candidates; leans only. Never
    copy another mod's lists.
  - **A family member** with no evidence follows its family.
- **The report** also lists every difference from the Gold/Silver/Crystal reference
  (`EXPECTED`): "softened" means only → mostly.
- **Keep `--out` outside the mod root.** `.modkitignore` matches exact paths, so a cache
  folder inside it would ship.

See [pokemon_spawn_generator/README.md](pokemon_spawn_generator/README.md).
