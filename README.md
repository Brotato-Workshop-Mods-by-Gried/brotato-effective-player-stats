# Effective Player Stats (GriEd-EffectivePlayerStats)

Adds an **Effective Player Stats** tab to the stats panel (shop, level-up
screen, pause menu, end of run): what the raw numbers on Primary / Secondary
actually mean. Solo: a tab button with the game's Brotato icon; co-op: a page
in every player's carousel with that player's values.

- Game 1.2.0.4, ModLoader 6.3.0
- Requires **Tab Manager** (`GriEd-TabManager`); the tab is registered there
  with `SCOPE_PLAYER`.
- Everything the mod adds is prefixed `eps_` / `EPS_`.

## What the tab shows

| Section | Rows |
|---|---|
| Defense | Effective HP, Damage taken, Dodge (cap and wasted points) |
| Healing | HP regen, Life steal, Effective healing |
| Materials | Harvesting next wave, Material drops (solo only) |
| Caps | Max HP / Speed / Crit chance cap, only when lowered |
| Curse · Abyssal Terrors (solo) | Cursed enemies, Cursed HP / damage / speed, Cursed materials |
| Evolution · Primal Dread (solo) | Evolved enemies, Evolved elites, Meca : Mutant (dual-camp), Evolved HP / damage / speed, Boss evolved |
| Cursed + evolved (solo, both DLCs) | Spawn chance, Materials |
| Explosions | Explosion damage, Explosion size, Explosion area, one row per item / character explosion trigger |
| Damage · *ranged weapon* | All hits / shot, Pierce, Bounce, Pierce on crit, Bounce on crit, Explosion |
| Damage · *melee weapon* | Damage / attack, Reach, Attacks / s, Crowd (10 enemies), Explosion |

Curse / Evolution sections only show when that DLC is active for the run.
Evolved values are in the camp color (blue meca, green mutant); a dual-camp
character sees `meca | mutant` when the two differ. The Explosions section
shows when the player has an explosion source or an Explosion stat.

One damage section per weapon and tier (identical copies merged as `×n`),
ranged first sorted by All hits / shot, then melee sorted by Damage / attack.
Cursed and meca weapons get the game's curse flame / meca circuit behind
their section.

Each row has a tooltip with the formula and the formula filled in with your
numbers. It shows on gamepad focus (d-pad / left stick) or mouse hover;
(Y) / (Triangle) hides / shows it.

In co-op only values that belong to one player are shown; team values (the
material drop chance, Curse / Evolution spawn rates) are left out.

## Files

| File | What |
|---|---|
| `mod_main.gd` | registers the tab with Tab Manager, refreshes it when stats change |
| `effective_stats.gd` | computes the rows for one player (game functions) |
| `effective_stats_view.gd` | draws sections, flavor backgrounds and tooltips |
| `effective_stats_row.gd` | one row (focusable); shows the tooltip on focus / hover |
| `effective_stats_tooltip.gd` | the page's tooltip: position, (Y) toggle, d-pad entry |

## Notes

- Only real game data: values come from the game's functions
  (`Utils.get_stat` / `get_capped_stat`, `RunData.get_armor_coef` /
  `get_hp_regeneration_timer` / `get_explosions_damage`,
  `WeaponData.get_current_stats`, `MeleeWeaponStats.get_cooldown_value`,
  `TeamEvolution`, the curse / evolution scene behaviors). Formulas the game only has inline
  (`player_projectile.gd`, `main.gd`) are mirrored with the same inputs; each
  function names its source.
- No save data.
