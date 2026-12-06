# Effective Player Stats (GriEd-EffectivePlayerStats)

Adds an **Effective Player Stats** tab to the stats panel (shop, level-up
screen, pause menu, end of run): what the raw numbers on Primary / Secondary
actually mean for you and your run. Solo: a tab button with the game's Brotato
icon; co-op: a page in every player's carousel with that player's values.

- Game 1.2.0.4, 1.2.0.5 / 1.2.0.6, ModLoader 6.3.0
- Requires **Tab Manager** (`GriEd-TabManager`); the tab is registered there
  with `SCOPE_PLAYER`.
- Everything the mod adds is prefixed `eps_` / `EPS_`.

## What the tab shows

| Section | Rows | Co-op |
|---|---|---|
| Defense | Effective HP, Damage taken, Dodge (cap and wasted points) | ✅ |
| Healing | HP regen, Life steal, Effective healing | ✅ |
| Materials | Harvesting next wave; Material value, Material drops | Harvesting only |
| Shop | Tier I–IV chance for the shop (your own Luck) | ✅ |
| Consumables · standard enemy | Consumable / kill, Crate share, Crate / kill, Bonus fruit / kill (only with %Fruit drops) | – |
| Caps | Max HP / Speed / Crit chance cap, only when lowered | ✅ |
| Enemies | Enemy count, Enemy HP, Enemy damage, Trees, Map size | – |
| Curse · Abyssal Terrors | Cursed enemies, Cursed HP / damage / speed, Cursed materials | – |
| Evolution · Primal Dread | Evolved enemies, Evolved elites, Meca : Mutant (dual-camp), Evolved HP / damage / speed, Boss evolved | – |
| Cursed + evolved | Spawn chance, Materials | – |

Curse / Evolution sections only show when the system is on for the run
(game 1.2.0.5+: the Curse / Evolution switches in Item Sets, saved with the
run; 1.2.0.4: the DLC). Evolved values are in the camp color (blue meca, green
mutant); a dual-camp character sees `meca | mutant` when the two differ.

Each row has a tooltip with the formula and the formula filled in with your
numbers. It shows on gamepad focus (d-pad / left stick) or mouse hover;
(Y) / (Triangle) hides / shows it.

**Co-op:** only values that belong to one player are shown. Values the game
builds from every player (material value, drop chances from the team's Luck,
enemy scaling, curse / evolution spawn rates) are left out.

**Not in this version:** damage of weapons and effects (one section per
weapon, explosions, burning). They are planned for a later version.

## Files

| File | What |
|---|---|
| `mod_main.gd` | registers the tab with Tab Manager, refreshes it when stats change |
| `effective_stats.gd` | computes the rows for one player (game functions) |
| `effective_stats_view.gd` | draws sections and tooltips (also the cursed / meca section backgrounds for the later weapon sections) |
| `effective_stats_row.gd` | one row (focusable); shows the tooltip on focus / hover |
| `effective_stats_tooltip.gd` | the page's tooltip: position, (Y) toggle, d-pad entry |

## Notes

- Only real game data: values come from the game's functions and data
  (`Utils.get_stat` / `get_capped_stat`, `RunData.get_armor_coef` /
  `get_hp_regeneration_timer`, `ItemService._tiers_data`, the enemies'
  `*_stats.tres`, `TeamEvolution`, the curse / evolution scene behaviors).
  Formulas the game only has inline (`main.gd`, `entity_service.gd`,
  `item_service.gd › get_tier_from_wave`) are mirrored with the same inputs;
  each function names its source.
- No save data.
