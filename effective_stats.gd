extends Reference

# Computes the rows of the Effective Player Stats tab for one player.
#
# Rule: only real game data. Values come from the game's own functions and
# data (Utils.get_stat / get_capped_stat, RunData.get_armor_coef /
# get_hp_regeneration_timer / get_player_max_health, ItemService._tiers_data,
# the enemies' *_stats.tres, the curse / evolution scene behaviors). Where the
# game only has a formula inline (main.gd, entity_service.gd,
# item_service.gd › get_tier_from_wave), it is mirrored with the same inputs
# and the same expression; the source is named above each function.
# Checked against game 1.2.0.5 / 1.2.0.6.
#
# Scope of this version: the player's own and the shared (run) stats, no
# damage of weapons or effects (weapon sections, explosions, burning come in a
# later version; the code is in the mod's Git history).
#
# compute(player_index) returns:
#   { sections = [section, ...] }
#   section = { key, title_parts = [[text, color], ...], background = "" | "curse" | "meca", rows }
#   row     = { label, note, value, value_parts, color, icon, tip }
#             value_parts = [[text, color, small: bool], ...] (empty = use value / color)
#   tip     = { formula, numbers, lines = [bbcode] }
#
# Co-op: every row is a value of this player alone. Rows the game builds from
# all players (team values) have scope EPS_ROW_TEAM and are left out in co-op
# (the Co-op Stats mod shows those for the team).

const EPS_MULT := "×"

const EPS_ROW_PLAYER := 0
const EPS_ROW_TEAM := 1

# player.tscn › LifestealTimer.wait_time (one heal, then this pause).
const EPS_LIFESTEAL_PAUSE := 0.1
# main.gd › spawn_loot: material drop chance.
const EPS_DROP_FULL_UNTIL_WAVE := 5     # current_wave < 5 → 100%
const EPS_DROP_PER_WAVE := 0.015
const EPS_DROP_MIN := 0.5
const EPS_DROP_HORDE := 0.65

const EPS_MAIN_SCRIPT := "res://main.gd"
# The "standard enemy" of the Consumables section (base / item drop chance).
const EPS_STANDARD_ENEMY_STATS := "res://entities/units/enemies/crash_zone/basic/baby_alien/baby_alien_stats.tres"
# item_service.gd › TierData (columns of _tiers_data), fallback if not readable.
const EPS_TIER_COLUMNS := { MIN_WAVE = 5, BASE_CHANCE = 6, WAVE_BONUS_CHANCE = 7, MAX_CHANCE = 8 }
const EPS_TIER_NAMES := ["I", "II", "III", "IV"]

const EPS_ICON_MAX_HP := "res://items/stats/max_hp.png"
const EPS_ICON_ARMOR := "res://items/stats/armor.png"
const EPS_ICON_DODGE := "res://items/stats/dodge.png"
const EPS_ICON_REGEN := "res://items/stats/hp_regeneration.png"
const EPS_ICON_LIFESTEAL := "res://items/stats/lifesteal.png"
const EPS_ICON_HARVESTING := "res://items/stats/harvesting.png"
const EPS_ICON_SPEED := "res://items/stats/speed.png"
const EPS_ICON_CRIT := "res://items/stats/crit_chance.png"
const EPS_ICON_LUCK := "res://items/stats/luck.png"
const EPS_ICON_MATERIAL := "res://items/materials/material_0000.png"
const EPS_ICON_DAMAGE := "res://items/stats/percent_damage.png"
const EPS_ICON_EVOLUTION := "res://items/stats/evolution.png"
const EPS_ICON_BABY_ALIEN := "res://entities/units/enemies/crash_zone/basic/baby_alien/baby_alien.png"
const EPS_ICON_MATERIAL_BAG := "res://items/materials/material_bag_icon.png"
const EPS_ICON_TREE := "res://entities/units/neutral/tree.png"
const EPS_ICON_MAP := "res://dlcs/dlc_1/items/treasure_map/treasure_map_icon.png"
const EPS_ICON_FRUIT := "res://items/consumables/fruit/fruit.png"
const EPS_ICON_CRATE := "res://items/consumables/item_box/item_box.png"
# Materials on the ground are a grey sprite tinted by gold.tscn's modulate.
const EPS_MATERIAL_MODULATE := Color(0.46, 1, 0.46)

const EPS_DLC_CURSE := "abyssal_terrors"
const EPS_DLC_EVOLUTION := "primal_dread"
# Per-system switches in Item Sets (game 1.2.0.5+), see _system_active().
const EPS_SYSTEM_CURSE := "curse"
const EPS_SYSTEM_EVOLUTION := "evolution"
const EPS_CURSE_SCENE := "res://effect_behaviors/scenes/curse_scene_effect_behavior.tscn"
const EPS_EVOLUTION_SCENE := "res://effect_behaviors/scenes/evolution_scene_effect_behavior.tscn"
const EPS_CURSE_ENEMY_SCRIPT := "res://effect_behaviors/enemies/curse_enemy_effect_behavior.gd"
const EPS_MECA_ENEMY_SCRIPT := "res://effect_behaviors/enemies/meca_enemy_effect_behavior.gd"

const EPS_WHITE := Color(1, 1, 1)

var _p := 0
var _wave := 1
var _in_wave := false
var _endless := 0.0        # RunData.get_endless_factor(_wave)
var _green := Color(0, 1, 0)
var _red := Color(1, 0, 0)
var _icons := {}

# Shared between the defense / healing rows.
var _coef := 1.0      # damage taken per hit (armor)
var _dodge := 0.0     # 0-1, capped, negative counts as 0
var _regen_hps := 0.0

# Shared between the curse / evolution / cursed + evolved sections.
var _curse_chance := 0.0
var _evolved_chance := 0.0
var _curse_gold := 0.33
var _meca_color := Color("5b6ee1")
var _mutant_color := Color("6abe30")


func compute(player_index: int) -> Dictionary:
	_p = player_index
	_in_wave = RunData.wave_in_progress
	# RunData.current_wave is raised when leaving the shop: between waves
	# (level-up, shop) the next wave is current_wave + 1. End of run: the wave
	# the run ended in.
	var end_run := _on_end_run()
	if _in_wave or end_run:
		_wave = RunData.current_wave
	else:
		_wave = RunData.current_wave + 1
	_endless = RunData.get_endless_factor(_wave)
	_read_colors()

	var sections := []
	sections.append(_section("DEFENSE", [_row_effective_hp_prepare(), _row_damage_taken(), _row_dodge()]))
	sections.append(_section("HEALING", [_row_hp_regen(), _row_lifesteal(), _row_effective_healing()]))
	sections.append(_section("MATERIALS", [_row_harvesting(), _row_material_value(), _row_material_drops()]))
	if not end_run:
		sections.append(_section_shop())
	sections.append(_section_consumables())

	var caps := _cap_rows()
	if not caps.empty():
		sections.append(_section("CAPS", caps))

	# Run values the game builds from every player: solo only.
	if not RunData.is_coop_run:
		sections.append(_section_enemies())
		var has_curse := _system_active(EPS_SYSTEM_CURSE)
		var has_evolution := _system_active(EPS_SYSTEM_EVOLUTION)
		_curse_chance = 0.0
		_evolved_chance = 0.0
		if has_curse:
			sections.append(_section_curse())
		if has_evolution:
			sections.append(_section_evolution())
		if has_curse and has_evolution:
			sections.append(_section_cursed_and_evolved())

	# Team rows are hidden in co-op (with or without other mods).
	var coop: bool = RunData.is_coop_run
	var result := []
	for section in sections:
		var rows := []
		for row in section.rows:
			if coop and row.scope == EPS_ROW_TEAM:
				continue
			rows.append(row)
		if rows.empty():
			continue
		section.rows = rows
		result.append(section)
	return { sections = result }


# --- Shop (tier chances) ---------------------------------------------------------------

# item_service.gd › get_tier_from_wave. One random number, rolled from tier IV
# down: IV if rand ≤ chance IV, else III if rand ≤ chance III, … Luck scales
# only the wave part of each chance. The shop rolls with RunData.current_wave
# (base_shop.gd › fill_shop_items), level-up upgrades with the level.
# Own Luck only: a player value, also in co-op.
func _section_shop() -> Dictionary:
	var tiers = ItemService.get("_tiers_data")
	if not (tiers is Array) or tiers.empty():
		return _section("SHOP", [])
	var cols := _tier_columns()
	var wave: int = RunData.current_wave
	var luck: float = Utils.get_stat(Keys.stat_luck_hash, _p) / 100.0

	var with_luck := []
	var without_luck := []
	var wave_parts := []
	for i in tiers.size():
		var d = tiers[i]
		var wave_base: float = max(0.0, ((wave - 1) - d[cols.MIN_WAVE]) * d[cols.WAVE_BONUS_CHANCE])
		var wave_luck: float = wave_base * (1.0 + luck) if luck >= 0 else wave_base / (1.0 + abs(luck))
		wave_parts.append(wave_base)
		with_luck.append(min(d[cols.BASE_CHANCE] + wave_luck, d[cols.MAX_CHANCE]))
		without_luck.append(min(d[cols.BASE_CHANCE] + wave_base, d[cols.MAX_CHANCE]))
	var shares := _tier_shares(with_luck)
	var shares_no_luck := _tier_shares(without_luck)

	var luck_text: String
	if luck >= 0:
		luck_text = "× (1 + %s)" % _num(luck)
	else:
		luck_text = "÷ (1 + %s)" % _num(abs(luck))

	var rows := []
	for i in tiers.size():
		var d = tiers[i]
		var tier_name: String = EPS_TIER_NAMES[i] if i < EPS_TIER_NAMES.size() else str(i + 1)
		var color: Color = _tier_color(i)
		var row := _row("Tier %s" % tier_name, _pct(shares[i]), color, EPS_ICON_LUCK if i == 0 else "")
		if i == 0:
			row.tip.formula = "what the higher tiers leave"
			row.tip.numbers = "100%% − %s = %s" % [_pct(1.0 - shares[0]), _c(_pct(shares[0]), color)]
			row.tip.lines.append("For the shop after wave %d, rerolls included. Each item and weapon rolls its tier on its own." % wave)
			row.tip.lines.append("Rolled from tier IV down with one random number: a higher tier takes its share first.")
			row.tip.lines.append("Level-up upgrades use the same chances with your level instead of the wave.")
			var reroll_line := _increase_tier_line()
			if reroll_line != "":
				row.tip.lines.append(reroll_line)
		else:
			var min_wave: int = int(d[cols.MIN_WAVE])
			var per_wave: float = float(d[cols.WAVE_BONUS_CHANCE])
			var max_chance: float = float(d[cols.MAX_CHANCE])
			row.tip.formula = "min(%s, (wave − 1 − %d) × %s %s)" % [
				_pct(max_chance), min_wave, _pct(per_wave), "× (1 + Luck)" if luck >= 0 else "÷ (1 + |Luck|)"]
			row.tip.numbers = "min(%s, %s %s) = %s" % [_pct(max_chance), _pct(wave_parts[i]), luck_text, _pct(with_luck[i])]
			if shares[i] < with_luck[i] - 0.00001:
				row.tip.numbers += " → %s after the higher tiers" % _c(_pct(shares[i]), color)
			if with_luck[i] >= max_chance - 0.00001 and max_chance > 0:
				row.note = "max reached"
			if wave_parts[i] <= 0:
				row.tip.lines.append("Starts after wave %d." % (min_wave + 1))
			row.tip.lines.append("Without your Luck: %s." % _pct(shares_no_luck[i]))
		rows.append(row)
	return _section("SHOP", rows)


# Chance of each tier from the "rand ≤ chance" thresholds, rolled from the top.
func _tier_shares(chances: Array) -> Array:
	var shares := []
	shares.resize(chances.size())
	var covered := 0.0
	for i in range(chances.size() - 1, -1, -1):
		var top: float = clamp(max(covered, chances[i]), 0.0, 1.0)
		shares[i] = top - covered
		covered = top
	return shares


func _tier_columns() -> Dictionary:
	var cols: Dictionary = EPS_TIER_COLUMNS.duplicate()
	var script = ItemService.get_script()
	if script != null:
		var tier_data = script.get_script_constant_map().get("TierData")
		if tier_data is Dictionary:
			for key in cols.keys():
				cols[key] = int(tier_data.get(key, cols[key]))
	return cols


# base_shop.gd › fill_shop_items: an item (e.g. Goldfish) raises the tier of
# the next reroll once.
func _increase_tier_line() -> String:
	if not ("increase_tier_on_reroll_hash" in Keys):
		return ""
	var effects = RunData.get_player_effect(Keys.increase_tier_on_reroll_hash, _p)
	if not (effects is Array) or effects.empty():
		return ""
	var effect = effects[0]
	if not (effect is Array) or effect.size() < 2:
		return ""
	var source = ItemService.get_item_from_id(effect[0])
	var source_name: String = tr(source.name) if source != null else "an item"
	return "Next reroll: every tier +%s (%s, used up by the reroll)." % [_num(effect[1]), source_name]



# Effective HP needs armor and dodge: compute those first, then the row.
func _row_effective_hp_prepare() -> Dictionary:
	var armor: int = int(Utils.get_stat(Keys.stat_armor_hash, _p))   # player.gd › update_player_stats
	_coef = RunData.get_armor_coef(armor)
	_dodge = clamp(Utils.get_capped_stat(Keys.stat_dodge_hash, _p) / 100.0, 0.0, 1.0)
	return _row_effective_hp()


# Derived: HP ÷ damage taken ÷ (1 − dodge).
func _row_effective_hp() -> Dictionary:
	var hp: int = RunData.get_player_max_health(_p)
	var value_text: String
	var ehp := 0.0
	if _dodge >= 1.0:
		value_text = "∞"
	else:
		ehp = hp / _coef / (1.0 - _dodge)
		value_text = str(int(round(ehp)))
	var color: Color = EPS_WHITE
	if _dodge >= 1.0 or ehp > hp + 0.5:
		color = _green
	elif ehp < hp - 0.5:
		color = _red
	var row := _row("Effective HP", value_text, color, EPS_ICON_MAX_HP)
	row.tip.formula = "HP ÷ damage taken ÷ (1 − Dodge)"
	row.tip.numbers = "%d ÷ %s ÷ (1 − %s) = %s" % [hp, _f2(_coef), _f2(_dodge), _c(value_text, color)]
	row.tip.lines.append("How much raw enemy damage you can take. Ignores the 1-damage minimum per hit and hit protection.")
	return row


# run_data.gd › get_armor_coef, player.gd › get_damage_value
func _row_damage_taken() -> Dictionary:
	var armor: int = int(Utils.get_stat(Keys.stat_armor_hash, _p))
	var color := _col_mult(_coef, false)
	var row := _row("Damage taken", _pct(_coef), color, EPS_ICON_ARMOR)
	if armor < 0:
		row.note = "negative armor (%d)" % armor
	row.tip.formula = "10 ÷ (10 + |Armor| ÷ 1.5); negative armor: 2 − that"
	row.tip.numbers = "Armor %d → %s" % [armor, _c(_pct(_coef), color)]
	row.tip.lines.append("Each hit: damage × %s, rounded, at least 1." % _pct(_coef))
	return row


# utils.gd › get_capped_stat, player.gd › get_damage_value
func _row_dodge() -> Dictionary:
	var raw: float = Utils.get_stat(Keys.stat_dodge_hash, _p)
	var cap: float = RunData.get_player_effect(Keys.dodge_cap_hash, _p)
	var capped: float = Utils.get_capped_stat(Keys.stat_dodge_hash, _p)
	var color: Color = _green if _dodge > 0 else (_red if raw < 0 else EPS_WHITE)
	var row := _row("Dodge", _pct(_dodge), color, EPS_ICON_DODGE)
	if raw > cap:
		row.note = "capped at %s · %s points wasted" % [_num(cap), _num(raw - cap)]
	elif raw < 0:
		row.note = "negative dodge (%s) counts as 0" % _num(raw)
	row.tip.formula = "min(Dodge, cap) · cap 60 unless your character changes it"
	row.tip.numbers = "min(%s, %s) = %s" % [_num(raw), _num(cap), _c(_pct(max(0.0, capped) / 100.0), color)]
	row.tip.lines.append("Rolled before armor: a dodged hit does 0 damage.")
	return row


# --- Healing ----------------------------------------------------------------------

# player.gd › set_hp_regen_timer_value / on_health_regen, run_data.gd › get_hp_regeneration_timer
func _row_hp_regen() -> Dictionary:
	var torture: float = _effect_num(Keys.torture_hash)
	var regen: float = Utils.get_stat(Keys.stat_hp_regeneration_hash, _p)
	var row: Dictionary
	if torture > 0:
		_regen_hps = torture   # torture: wait_time 1 s, heals the torture value
		row = _row("HP regen", "%s /s" % _num(_regen_hps), _green, EPS_ICON_REGEN)
		row.tip.formula = "Torture: heals its value every second instead of HP regen"
		row.tip.numbers = "%s HP every 1 s = %s" % [_num(torture), _c("%s HP/s" % _num(_regen_hps), _green)]
		return row
	if regen <= 0:
		_regen_hps = 0.0
		row = _row("HP regen", "off", EPS_WHITE, EPS_ICON_REGEN)
		row.tip.formula = "1 HP every 5 ÷ (1 + (HP regen − 1) ÷ 2.25) s"
		row.tip.numbers = "HP regen %s" % _num(regen)
		row.tip.lines.append("HP regen 0 or less: off.")
		return row
	var timer: float = RunData.get_hp_regeneration_timer(int(regen))
	_regen_hps = 1.0 / timer
	row = _row("HP regen", "%s /s" % _f2(_regen_hps), _green, EPS_ICON_REGEN)
	row.tip.formula = "1 HP every 5 ÷ (1 + (HP regen − 1) ÷ 2.25) s"
	row.tip.numbers = "HP regen %d → every %s s → %s" % [int(regen), _f2(timer), _c("%s HP/s" % _f2(_regen_hps), _green)]
	# [multiplier, below % of max HP]: regen × (1 + multiplier) while below.
	var bonus = RunData.get_player_effect(Keys.hp_regen_bonus_hash, _p)
	if bonus is Array:
		for effect in bonus:
			if effect is Array and effect.size() >= 2:
				row.tip.lines.append("Below %s%% HP: %s%s (%s HP/s)." % [
					_num(effect[1]), EPS_MULT, _num(1.0 + effect[0]), _f2(_regen_hps * (1.0 + effect[0]))])
	return row


# run_data.gd › manage_life_steal, player.gd › on_lifesteal_effect
func _row_lifesteal() -> Dictionary:
	var stat: float = Utils.get_stat(Keys.stat_lifesteal_hash, _p)
	var heal := 1
	if RunData.get_player_effects(_p).has(Keys.stat_double_lifesteal_bonus_hash) \
			and RunData.get_player_effect_bool(Keys.stat_double_lifesteal_bonus_hash, _p):
		heal = 2
	var max_hps: float = heal / EPS_LIFESTEAL_PAUSE

	var weapon_lines := []
	var any_chance: bool = stat > 0
	for weapon in RunData.get_player_weapons(_p):
		var stats = weapon.get_current_stats(_p)
		if stats != null and stats.lifesteal > 0:
			any_chance = true
			if weapon.stats.lifesteal > 0:
				weapon_lines.append("%s: %s per hit" % [_weapon_name_bbcode(weapon), _pct(stats.lifesteal)])

	var row: Dictionary
	if any_chance:
		row = _row("Life steal", "≤ %s /s" % _num(max_hps), _green, EPS_ICON_LIFESTEAL)
	else:
		row = _row("Life steal", "0 /s", EPS_WHITE, EPS_ICON_LIFESTEAL)
	row.tip.formula = "chance per hit = weapon life steal + Life steal stat; heals %d HP, then %s s pause" % [heal, _num(EPS_LIFESTEAL_PAUSE)]
	row.tip.numbers = "%s per hit · at most %s" % [_pct(max(0.0, stat) / 100.0), _c("%s HP/s" % _num(max_hps), _green if any_chance else EPS_WHITE)]
	for line in weapon_lines:
		row.tip.lines.append(line)
	if heal == 2:
		row.tip.lines.append("Double life steal: 2 HP per heal.")
	else:
		row.tip.lines.append("Double life steal: 2 HP per heal, at most %s HP/s." % _num(2 / EPS_LIFESTEAL_PAUSE))
	return row


# Derived: HP regen measured like Effective HP.
func _row_effective_healing() -> Dictionary:
	var value := 0.0
	var text: String
	if _regen_hps <= 0:
		text = "0 /s"
	elif _dodge >= 1.0:
		text = "∞"
	else:
		value = _regen_hps / _coef / (1.0 - _dodge)
		text = "%s /s" % _f1(value)
	var color: Color = _green if _regen_hps > 0 else EPS_WHITE
	var row := _row("Effective healing", text, color, EPS_ICON_MAX_HP)
	row.tip.formula = "HP regen ÷ damage taken ÷ (1 − Dodge)"
	row.tip.numbers = "%s ÷ %s ÷ (1 − %s) = %s" % [_f2(_regen_hps), _f2(_coef), _f2(_dodge), _c(text, color)]
	row.tip.lines.append("Healing measured like Effective HP: what it's worth in raw enemy damage.")
	return row


# --- Materials ---------------------------------------------------------------------

# main.gd › _on_HarvestingTimer_timeout (end of each wave)
func _row_harvesting() -> Dictionary:
	var h: float = Utils.get_stat(Keys.stat_harvesting_hash, _p)
	var row: Dictionary
	if h <= 0:
		row = _row("Harvesting next wave", "0", EPS_WHITE, EPS_ICON_HARVESTING)
		row.tip.formula = "ceil(Harvesting × growth)"
		row.tip.numbers = "Harvesting %s: no payout, no growth" % _num(h)
		return row
	if _wave > RunData.nb_of_waves:
		var decrease: float = RunData.ENDLESS_HARVESTING_DECREASE
		var val: float = ceil(h * (decrease / 100.0))
		row = _row("Harvesting next wave", "-%s" % _num(val), _red, EPS_ICON_HARVESTING)
		row.note = "endless: -%s%% per wave" % _num(decrease)
		row.tip.formula = "endless: −ceil(Harvesting × %s%%)" % _num(decrease)
		row.tip.numbers = "−ceil(%s × %s%%) = %s" % [_num(h), _num(decrease), _c("-" + _num(val), _red)]
	else:
		var growth: float = _effect_num(Keys.harvesting_growth_hash)
		var val2: float = ceil(h * (growth / 100.0))
		var color: Color = _green if val2 > 0 else EPS_WHITE
		row = _row("Harvesting next wave", _signed(val2), color, EPS_ICON_HARVESTING)
		row.tip.formula = "ceil(Harvesting × growth) · growth 5% unless your character changes it"
		row.tip.numbers = "ceil(%s × %s%%) = %s" % [_num(h), _num(growth), _c(_signed(val2), color)]
		row.tip.lines.append("After the last wave: −ceil(Harvesting × %s%%) per wave." % _num(RunData.ENDLESS_HARVESTING_DECREASE))
	row.tip.lines.append("Paid at wave end: %s materials and %s XP." % [_num(h), _num(h)])
	return row


# main.gd › spawn_loot. Same for every player: a team value (hidden in co-op).
func _row_material_drops() -> Dictionary:
	var chance: float = 1.0 if _wave < EPS_DROP_FULL_UNTIL_WAVE else max(EPS_DROP_MIN, 1.0 - _wave * EPS_DROP_PER_WAVE)
	var horde := false
	var main = _find_main()
	if _in_wave and main != null and main.get("_is_horde_wave") == true:
		horde = true
		chance *= EPS_DROP_HORDE
	var color: Color = EPS_WHITE if chance >= 1.0 else _red
	var row := _row("Material drops", _pct(chance), color, EPS_ICON_MATERIAL)
	row.icon_modulate = EPS_MATERIAL_MODULATE
	row.scope = EPS_ROW_TEAM
	if _wave >= EPS_DROP_FULL_UNTIL_WAVE and chance <= EPS_DROP_MIN + 0.0001 and not horde:
		row.note = "minimum from wave %d" % int(ceil((1.0 - EPS_DROP_MIN) / EPS_DROP_PER_WAVE))
	row.tip.formula = "100%% until wave %d, then max(%s, 1 − %s × wave)" % [EPS_DROP_FULL_UNTIL_WAVE - 1, _pct(EPS_DROP_MIN), _num(EPS_DROP_PER_WAVE)]
	if _wave < EPS_DROP_FULL_UNTIL_WAVE:
		row.tip.numbers = "wave %d: %s" % [_wave, _c("100%", color)]
	else:
		row.tip.numbers = "1 − %s × %d = %s" % [_num(EPS_DROP_PER_WAVE), _wave, _c(_pct(chance), color)]
	if horde:
		row.tip.lines.append("Horde wave: × %s." % _num(EPS_DROP_HORDE))
	row.tip.lines.append("Elites and bosses always drop. Luck doesn't change it.")
	if not _in_wave:
		row.tip.lines.append("In the shop / level-up this is for the next wave.")
	return row


# --- Caps (only when lowered) ---------------------------------------------------------

# player_run_data.gd defaults (Utils.LARGE_NUMBER = no cap), stat_container.gd
func _cap_rows() -> Array:
	var rows := []
	var caps := [
		{ label = "Max HP cap", stat = Keys.stat_max_hp_hash, cap = Keys.hp_cap_hash, icon = EPS_ICON_MAX_HP, pct = false },
		{ label = "Speed cap", stat = Keys.stat_speed_hash, cap = Keys.speed_cap_hash, icon = EPS_ICON_SPEED, pct = true },
		{ label = "Crit chance cap", stat = Keys.stat_crit_chance_hash, cap = Keys.crit_chance_cap_hash, icon = EPS_ICON_CRIT, pct = true },
	]
	for c in caps:
		var cap: float = RunData.get_player_effect(c.cap, _p)
		if cap >= Utils.LARGE_NUMBER:
			continue
		var raw: float = Utils.get_stat(c.stat, _p)
		var wasted: float = max(0.0, raw - cap)
		var value_text: String = (_num(cap) + "%") if c.pct else _num(cap)
		var color: Color = _red if wasted > 0 else EPS_WHITE
		var row := _row(c.label, value_text, color, c.icon)
		row.note = "now %s" % _num(raw)
		if wasted > 0:
			row.note += " · %s points wasted" % _num(wasted)
		row.tip.formula = "Your character or an item lowers this cap. Points above it do nothing."
		row.tip.numbers = "min(%s, %s) = %s" % [_num(raw), _num(cap), _num(min(raw, cap))]
		rows.append(row)
	return rows


# --- Curse (Abyssal Terrors, solo only) -------------------------------------------------

# Same formulas as Co-op Stats with one player: curse_scene_effect_behavior.gd,
# curse_enemy_effect_behavior.gd, utils.gd › get_curse_factor.
func _section_curse() -> Dictionary:
	var hp_boost := 150
	var damage_boost := 25
	var speed_boost := 15
	var max_hp_curse := 300
	var behavior = _instance(EPS_CURSE_SCENE)
	if behavior != null:
		hp_boost = int(behavior.hp_boost)
		damage_boost = int(behavior.damage_boost)
		speed_boost = int(behavior.speed_boost)
		var script_consts: Dictionary = behavior.get_script().get_script_constant_map()
		max_hp_curse = int(script_consts.get("MAX_CURSE_HP_BOOST", 300))
		behavior.free()
	_curse_gold = float(_script_const(EPS_CURSE_ENEMY_SCRIPT, "CURSED_ENEMIES_BONUS_GOLD", 0.33))

	var curse: int = int(max(0, Utils.get_max_capped_stat(Keys.stat_curse_hash, _p)))
	var endless: float = RunData.get_endless_factor(_wave)
	var factor: float = Utils.get_curse_factor(curse)
	_curse_chance = min(1.0, (factor / 100.0 / 2.0) * (1.0 + endless / 2.0))
	var rows := []

	var row := _row("Cursed enemies", _pct(_curse_chance), _red if _curse_chance > 0 else EPS_WHITE, EPS_ICON_BABY_ALIEN)
	row.icon_outline = Utils.CURSE_COLOR   # the outline cursed enemies get
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "min(1, curseFactor(Curse) ÷ 200%s) · curseFactor(c) = 100 × (1 − 1 ÷ (1 + c ÷ 50))" % (" × (1 + endless ÷ 2)" if endless > 0 else "")
	row.tip.numbers = "Curse %d → curseFactor %s → %s" % [curse, _f1(factor), _c(_pct(_curse_chance), _red if _curse_chance > 0 else EPS_WHITE)]
	row.tip.lines.append("Share of spawned enemies that are cursed. Bosses and loot aliens are never cursed.")
	row.tip.lines.append("Solo only: in co-op the game averages every player's chance.")
	rows.append(row)

	var hp: int = hp_boost + int(min(curse, max_hp_curse)) * 2
	row = _row("Cursed HP", "+%d%%" % hp, _red, EPS_ICON_MAX_HP)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "+%d%% + 2%% × min(Curse, %d)" % [hp_boost, max_hp_curse]
	row.tip.numbers = "%d%% + 2%% × %d = %s" % [hp_boost, int(min(curse, max_hp_curse)), _c("+%d%%" % hp, _red)]
	row.tip.lines.append("What a cursed enemy gets on top of its normal HP.")
	rows.append(row)

	row = _row("Cursed damage", "+%d%%" % damage_boost, _red, EPS_ICON_DAMAGE)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "fixed +%d%%, whatever your Curse" % damage_boost
	rows.append(row)

	row = _row("Cursed speed", "+%d%%" % speed_boost, _red, EPS_ICON_SPEED)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "fixed +%d%%, whatever your Curse" % speed_boost
	rows.append(row)

	row = _row("Cursed materials", "+%d%%" % int(round(_curse_gold * 100)), _green, EPS_ICON_MATERIAL_BAG)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "a cursed enemy drops materials worth +%d%% (fixed)" % int(round(_curse_gold * 100))
	row.tip.lines.append("The reward for the tougher enemies above.")
	rows.append(row)

	return _section("CURSE · ABYSSAL TERRORS", rows)


# --- Evolution (Primal Dread, solo only) ------------------------------------------------

# global/team_evolution.gd (one player = the team), evolution_scene_effect_behavior.gd
func _section_evolution() -> Dictionary:
	var team = TeamEvolution.new()
	var elite_mult: float = float(team.get_script().get_script_constant_map().get("ELITE_CHANCE_MULTIPLIER", 4.0))
	var evolution: float = _effect_num(Keys.stat_evolution_hash)
	var chance_stat: float = _effect_num(Keys.enemy_evolution_chance_hash)
	var weighted: float = abs(evolution * (1.0 + chance_stat / 100.0))
	var endless: float = RunData.get_endless_factor(_wave)
	# Same as TeamEvolution._init, with the wave the values apply to.
	var player_chance: float = Utils.get_evolution_factor(weighted) / 100.0 / 2.0 * (1.0 + endless / 2.0)
	var has_camp: bool = team.has_any_camp()
	_evolved_chance = min(1.0, player_chance) if has_camp else 0.0
	var rows := []

	var row := _row("Evolved enemies", _pct(_evolved_chance), EPS_WHITE, EPS_ICON_EVOLUTION)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "min(1, evoFactor(|Evolution| × (1 + %%Evolution chance)) ÷ 200%s) · evoFactor(x) = 100 × (1 − 1 ÷ (1 + x ÷ 50))" % (" × (1 + endless ÷ 2)" if endless > 0 else "")
	row.tip.numbers = "Evolution %s → evoFactor %s → %s" % [_signed(evolution), _f1(Utils.get_evolution_factor(weighted)), _pct(_evolved_chance)]
	row.tip.lines.append("Positive Evolution: they turn meca. Negative: mutant.")
	if not has_camp:
		row.tip.lines.append("Evolution 0 (no camp): no enemy evolves.")
	row.tip.lines.append("Loot aliens never evolve. Solo only: in co-op the game averages every player's chance.")
	rows.append(row)

	# Only zones with meca / mutant elites use team.elite_chance.
	if ZoneService.has_evolved_elites(RunData.current_zone):
		var elite: float = min(1.0, player_chance * elite_mult) if has_camp else 0.0
		row = _row("Evolved elites", _pct(elite), EPS_WHITE, "")
		row.scope = EPS_ROW_TEAM
		row.tip.formula = "like Evolved enemies, chance × %s (max 100%%)" % _num(elite_mult)
		row.tip.numbers = "%s × %s = %s" % [_pct(min(1.0, player_chance)), _num(elite_mult), _pct(elite)]
		row.tip.lines.append("Rolled once per elite wave: the elite is replaced by this zone's meca / mutant elite.")
		rows.append(row)

	var both: bool = team.meca_weight > 0 and team.mutant_weight > 0
	if both:
		var total: float = team.meca_weight + team.mutant_weight
		var meca_share: int = int(round(team.meca_weight / total * 100.0))
		row = _row("Meca : Mutant", "", EPS_WHITE, "")
		row.scope = EPS_ROW_TEAM
		row.value_parts = [[str(meca_share), _meca_color, false], [" : ", EPS_WHITE, false], [str(100 - meca_share), _mutant_color, false]]
		row.tip.formula = "which camp an evolved enemy joins"
		row.tip.numbers = "%s : %s" % [_c(_num(team.meca_weight), _meca_color), _c(_num(team.mutant_weight), _mutant_color)]
		row.tip.lines.append("Your character is in both camps: your Evolution counts fully for each.")
		rows.append(row)

	var behavior = _instance(EPS_EVOLUTION_SCENE)
	var threshold := 30
	if behavior != null:
		threshold = int(behavior.get_script().get_script_constant_map().get("THRESHOLD_BOSS_EVOLUTION", 30))
		if has_camp:
			var meca_args = behavior.call("_get_meca_boost_args", team.meca_magnitude) if team.meca_weight > 0 else null
			var mutant_args = behavior.call("_get_mutant_boost_args", team.mutant_magnitude) if team.mutant_weight > 0 else null
			rows.append(_boost_row("Evolved HP", EPS_ICON_MAX_HP, "hp_boost", meca_args, mutant_args, behavior))
			rows.append(_boost_row("Evolved damage", EPS_ICON_DAMAGE, "damage_boost", meca_args, mutant_args, behavior))
			rows.append(_boost_row("Evolved speed", EPS_ICON_SPEED, "speed_boost", meca_args, mutant_args, behavior))
		behavior.free()

	# evolution_scene_effect_behavior.gd: boss always evolved above the threshold.
	var always_boss: bool = abs(evolution) > threshold
	var boss_chance: float = 1.0 if always_boss else _evolved_chance
	row = _row("Boss evolved", _pct(boss_chance), EPS_WHITE, "")
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "100%% when |Evolution| > %d, otherwise the Evolved enemies chance" % threshold
	row.tip.numbers = "|%s| %s %d → %s" % [_num(evolution), ">" if always_boss else "≤", threshold, _pct(boss_chance)]
	if not always_boss:
		row.tip.lines.append("From |Evolution| %d on, every boss is evolved: %s more Evolution." % [threshold + 1, _num(threshold + 1 - abs(evolution))])
	rows.append(row)

	return _section("EVOLUTION · PRIMAL DREAD", rows)


# One boost stat for the player's camp(s). Both camps (dual-camp character):
# "meca | mutant" in camp colors, or one value colored by its effect when equal.
func _boost_row(label: String, icon: String, field: String, meca_args, mutant_args, behavior) -> Dictionary:
	var meca = int(meca_args.get(field)) if meca_args != null else null
	var mutant = int(mutant_args.get(field)) if mutant_args != null else null
	var row := _row(label, "", EPS_WHITE, icon)
	row.scope = EPS_ROW_TEAM
	if meca != null and mutant != null and meca != mutant:
		row.value_parts = [["+%d%%" % meca, _meca_color, false], [" | ", EPS_WHITE, false], ["+%d%%" % mutant, _mutant_color, false]]
	elif meca != null and mutant != null:
		# Same for both camps: colored by its effect (stronger enemies = red).
		row.value = "+%d%%" % meca
		row.color = _red if meca > 0 else (_green if meca < 0 else EPS_WHITE)
	elif meca != null:
		row.value = "+%d%%" % meca
		row.color = _meca_color
	else:
		row.value = "+%d%%" % mutant
		row.color = _mutant_color

	match field:
		"hp_boost":
			row.tip.formula = "meca: +%d%% + %d%% × min(Evolution, 300) · mutant: +%d%% + %s%% × min(|Evolution|, 300)" % [
				behavior.hp_boost_meca, behavior.hp_boost_per_evolution_meca,
				behavior.hp_boost_mutant, _num(behavior.hp_boost_per_evolution_mutant)]
		"damage_boost":
			row.tip.formula = "meca: %d–%d%% (√ scaled up to Evolution 100) · mutant: %d–%d%% (linear up to 150)" % [
				behavior.damage_boost_meca_min, behavior.damage_boost_meca_max,
				behavior.damage_boost_mutant_min, behavior.damage_boost_mutant_max]
		_:
			row.tip.formula = "meca: %d–%d%% · mutant: %d–%d%% (√ scaled up to Evolution 100)" % [
				behavior.speed_boost_meca_min, behavior.speed_boost_meca_max,
				behavior.speed_boost_mutant_min, behavior.speed_boost_mutant_max]
	var parts := []
	if meca != null:
		parts.append(_c("meca +%d%%" % meca, _meca_color))
	if mutant != null:
		parts.append(_c("mutant +%d%%" % mutant, _mutant_color))
	row.tip.numbers = PoolStringArray(parts).join(" · ")
	row.tip.lines.append("What an evolved enemy gets on top of its normal stats. Blue = meca, green = mutant.")
	row.tip.lines.append("Not on cursed enemies: they keep only the curse boost.")
	return row


# --- Cursed + evolved (both DLCs, solo only) ------------------------------------------

# Both scene behaviors react to a spawn; the curse rolls first and blocks the
# evolution boost. main.gd › get_gold_value sums both material bonuses.
func _section_cursed_and_evolved() -> Dictionary:
	var evo_gold: float = float(_script_const(EPS_MECA_ENEMY_SCRIPT, "MECA_ENEMIES_BONUS_GOLD", 0.33))
	var chance: float = _curse_chance * _evolved_chance
	var rows := []

	var row := _row("Spawn chance", _pct(chance), _red if chance > 0 else EPS_WHITE, EPS_ICON_BABY_ALIEN)
	row.icon_outline = Utils.CURSE_COLOR
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "cursed chance × evolved chance (two separate rolls at spawn)"
	row.tip.numbers = "%s × %s = %s of all enemies" % [_pct(_curse_chance), _pct(_evolved_chance), _c(_pct(chance), _red if chance > 0 else EPS_WHITE)]
	row.tip.lines.append("The curse rolls first and blocks the evolution boost: these enemies get the curse boost only.")
	rows.append(row)

	var total: int = int(round((_curse_gold + evo_gold) * 100))
	row = _row("Materials", "+%d%%" % total, _green, EPS_ICON_MATERIAL_BAG)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "cursed + evolved material bonus"
	row.tip.numbers = "+%d%% + %d%% = %s" % [int(round(_curse_gold * 100)), int(round(evo_gold * 100)), _c("+%d%%" % total, _green)]
	rows.append(row)

	return _section("CURSED + EVOLVED", rows)



# --- Materials: run values (solo only) ----------------------------------------------------

# main.gd › get_gold_value (enemy kills). Co-op averages every player's
# %Materials: a team value.
func _row_material_value() -> Dictionary:
	var coop: float = CoopService.get_coop_materials_factor()   # 0 in solo
	var avg: int = int(_effect_num(Keys.gold_drops_hash)) + int(_effect_num(Keys.enemy_gold_drops_hash))
	var min_factor: float = float(_script_const(EPS_MAIN_SCRIPT, "MIN_GOLD_CHANCE", 0.5))
	var total: float = max((1.0 + coop) * (1.0 + avg / 100.0), min_factor)
	var color := _col_mult(total, true)
	var row := _row("Material value", EPS_MULT + _f2(total), color, EPS_ICON_MATERIAL_BAG)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "1 + %%Materials, at least %d%%" % int(round(min_factor * 100))
	row.tip.numbers = "1 + %s = %s" % [_num(avg / 100.0), _c(EPS_MULT + _f2(total), color)]
	row.tip.lines.append("Value of each material a killed enemy drops.")
	if _system_active(EPS_SYSTEM_CURSE) or _system_active(EPS_SYSTEM_EVOLUTION):
		row.tip.lines.append("Cursed / evolved enemies add their own bonus on top.")
	return row


# item_service.gd › get_consumable_to_drop: a kill that drops no consumable
# rolls %Fruit drops (Fruit Basket, …) for a fruit. Value = the real chance
# per standard kill. Only shown with %Fruit drops: at 0 it is always 0%.
func _row_bonus_fruit(std: Dictionary):
	var v: float = _effect_num(Keys.enemy_fruit_drops_hash)
	if v == 0:
		return null
	var stat: float = clamp(v / 100.0, 0.0, 1.0)
	var chance: float = (1.0 - std.consumable) * stat
	var color: Color = _green if chance > 0 else EPS_WHITE
	var row := _row("Bonus fruit / kill", _pct(chance), color, EPS_ICON_FRUIT)
	row.scope = EPS_ROW_TEAM
	row.note = "from %s%% Fruit drops" % _signed(v)
	row.tip.formula = "(1 − consumable / kill) × %Fruit drops"
	row.tip.numbers = "(1 − %s) × %s = %s" % [_pct(std.consumable), _pct(stat), _c(_pct(chance), color)]
	row.tip.lines.append("Kills that drop no consumable get a second roll: %Fruit drops for a fruit.")
	row.tip.lines.append("On top of Consumable / kill.")
	return row


# --- Consumables (standard enemy, solo only) ----------------------------------------------

# main.gd › spawn_consumables + item_service.gd › get_consumable_to_drop.
# Co-op sums every player's Luck: team values.
func _section_consumables() -> Dictionary:
	var std := _drop_chances(_standard_enemy_stats())
	var luck: float = Utils.get_stat(Keys.stat_luck_hash, _p) / 100.0
	var crates := _crates_this_wave()
	var crate_bonus: float = _effect_num(Keys.crate_chance_hash) / 100.0
	var endless: bool = _is_endless_wave()
	var rows := []

	var row := _row("Consumable / kill", _pct(std.consumable), _green, EPS_ICON_LUCK)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "min(1, enemy chance × (1 + Luck))" + (" ÷ (1 + endless)" if endless else "")
	row.tip.numbers = "%s × (1 %s)%s = %s" % [
		_pct(std.base), _plus_minus(luck), (" ÷ %s" % _f2(1.0 + _endless)) if endless else "", _c(_pct(std.consumable), _green)]
	row.tip.lines.append("Standard enemy (Baby Alien, …). Elites, bosses and loot aliens always drop one.")
	rows.append(row)

	row = _row("Crate share", _pct(min(1.0, std.share)), _green, EPS_ICON_CRATE)
	row.scope = EPS_ROW_TEAM
	if _in_wave:
		row.note = "of those consumables · %d crate%s this wave" % [crates, "" if crates == 1 else "s"]
	else:
		row.note = "of those consumables"
	row.tip.formula = "enemy chance × (1 + Luck) ÷ (1 + crates this wave) × (1 + %Crate chance)"
	row.tip.numbers = "%s × (1 %s) ÷ (1 + %d) × (1 + %s) = %s" % [
		_pct(std.item), _plus_minus(luck), crates, _num(crate_bonus), _c(_pct(std.share), _green)]
	row.tip.lines.append("Otherwise the consumable is a fruit.")
	rows.append(row)

	row = _row("Crate / kill", _pct(std.crate), _green, EPS_ICON_CRATE)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "consumable / kill × crate share"
	row.tip.numbers = "%s × %s = %s" % [_pct(std.consumable), _pct(min(1.0, std.share)), _c(_pct(std.crate), _green)]
	row.tip.lines.append("Falls with each crate dropped this wave.")
	rows.append(row)

	var fruit = _row_bonus_fruit(std)
	if fruit != null:
		rows.append(fruit)

	return _section("CONSUMABLES · STANDARD ENEMY", rows)


# Returns { base, item, consumable, share, crate } as fractions (one player).
func _drop_chances(stats) -> Dictionary:
	var base := 1.0
	var item := 1.0
	var always := false
	if stats != null:
		base = float(stats.get("base_drop_chance"))
		item = float(stats.get("item_drop_chance"))
		always = bool(stats.get("always_drop_consumables"))
	var luck: float = Utils.get_stat(Keys.stat_luck_hash, _p) / 100.0
	var consumable: float = min(1.0, base * (1.0 + luck))
	if _is_endless_wave():
		consumable /= (1.0 + _endless)
	var share: float = (item * (1.0 + luck)) / (1.0 + _crates_this_wave())
	share += share * (_effect_num(Keys.crate_chance_hash) / 100.0)
	if always and item >= 1.0 and _wave <= RunData.nb_of_waves:
		share = 1.0
	if always:
		consumable = 1.0
	return {
		base = base, item = item, consumable = consumable, share = share,
		crate = consumable * min(1.0, share),
	}


func _standard_enemy_stats():
	if not ResourceLoader.exists(EPS_STANDARD_ENEMY_STATS):
		return null
	return load(EPS_STANDARD_ENEMY_STATS)


# --- Enemies (solo only) ----------------------------------------------------------------

func _section_enemies() -> Dictionary:
	var rows := [_row_enemy_count(), _row_enemy_scaling(true), _row_enemy_scaling(false), _row_trees(), _row_map_size()]
	return _section("ENEMIES", rows)


# entity_spawner.gd › on_group_spawn_timing_reached
func _row_enemy_count() -> Dictionary:
	var v: float = _effect_num(Keys.number_of_enemies_hash)
	var total: float = 1.0 + v / 100.0
	var color := _col_mult(total, false)
	var row := _row("Enemy count", EPS_MULT + _f2(total), color, EPS_ICON_BABY_ALIEN)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "1 + %Enemies"
	row.tip.numbers = "1 + %s = %s" % [_num(v / 100.0), _c(EPS_MULT + _f2(total), color)]
	row.tip.lines.append("At least 1 enemy per spawn group. Loot alien groups don't change.")
	return row


# entity_service.gd › get_final_enemy_health / get_final_enemy_damage (one player)
func _row_enemy_scaling(health: bool) -> Dictionary:
	var stat_key: int = Keys.enemy_health_hash if health else Keys.enemy_damage_hash
	var danger_key: int = Keys.danger_enemy_health_hash if health else Keys.danger_enemy_damage_hash
	var access_key: String = "health" if health else "damage"
	var stat_name: String = "%Enemy HP" if health else "%Enemy damage"

	var sum: float = Utils.get_stat(stat_key, _p)
	var effects: float = max(0.01, 1.0 + sum / 100.0)
	var danger: float = max(0.01, 1.0 + _effect_num(danger_key) / 100.0)
	var access: float = float(RunData.current_run_accessibility_settings.get(access_key, 1.0))

	# Game 1.2.0.5+: the curse factor only counts with Curse on for the run.
	var curse_on: bool = _system_active(EPS_SYSTEM_CURSE)
	var curse: float = Utils.get_stat(Keys.stat_curse_hash, _p)
	var curse_factor := 0.0
	if curse_on and curse > 0:
		curse_factor = sqrt(curse) / (10.0 if health else 25.0)
	var endless: float
	if health:
		endless = max(0.01, 1.0 + (_endless * 2.25) * (1.0 + curse_factor))
	else:
		endless = max(0.01, 1.0 + (_endless * (1.0 + curse_factor)))

	var total: float = danger * access * effects * endless
	var color := _col_mult(total, false)
	var row := _row("Enemy HP" if health else "Enemy damage", EPS_MULT + _f2(total), color, EPS_ICON_MAX_HP if health else EPS_ICON_DAMAGE)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "(1 + %s) × danger × accessibility × endless" % stat_name
	row.tip.numbers = "(1 + %s) × %s × %s × %s = %s" % [
		_num(sum / 100.0), _f2(danger), _f2(access), _f2(endless), _c(EPS_MULT + _f2(total), color)]
	if _endless > 0:
		if not curse_on:
			row.tip.lines.append("Endless: 1 + %s%s = %s" % [_f2(_endless), " × 2.25" if health else "", _f2(endless)])
		elif health:
			row.tip.lines.append("Endless: 1 + %s × 2.25 × (1 + √curse ÷ 10) = %s" % [_f2(_endless), _f2(endless)])
		else:
			row.tip.lines.append("Endless: 1 + %s × (1 + √curse ÷ 25) = %s" % [_f2(_endless), _f2(endless)])
	row.tip.lines.append("Multiplies every enemy's base %s for this wave." % ("HP" if health else "damage"))
	return row


# entity_spawner.gd › on_group_spawn_timing_reached (NEUTRAL units)
func _row_trees() -> Dictionary:
	var v: int = int(_effect_num(Keys.trees_hash))
	var row := _row("Trees", _signed(v), _col_sign(v), EPS_ICON_TREE)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "+ Trees per tree spawn group"
	row.tip.numbers = "%s trees per group" % _signed(v)
	return row


# main.gd › _ready (map_size_coef, MIN_MAP_SIZE)
func _row_map_size() -> Dictionary:
	var v: float = _effect_num(Keys.map_size_hash)
	var coef: float = 1 + (v / 100.0)
	var min_size: int = int(_script_const(EPS_MAIN_SCRIPT, "MIN_MAP_SIZE", 12))
	var row := _row("Map size", EPS_MULT + _f2(coef), EPS_WHITE, EPS_ICON_MAP)
	row.scope = EPS_ROW_TEAM
	row.tip.formula = "(1 + %%Map size), at least %d tiles per side" % min_size
	var zone = ZoneService.get_zone_data(RunData.current_zone)
	if zone != null:
		var w: int = int(max(min_size, zone.width * coef))
		var h: int = int(max(min_size, zone.height * coef))
		row.tip.numbers = "(1 + %s) = %s → %d × %d tiles (base %d × %d)" % [_num(v / 100.0), _f2(coef), w, h, zone.width, zone.height]
	else:
		row.tip.numbers = "(1 + %s) = %s" % [_num(v / 100.0), _f2(coef)]
	return row


# --- Names, tiers ---------------------------------------------------------------------

# tr(name) + tier number (ItemService.get_tier_number: II–IV; I is ours), in
# the tier color.
func _weapon_name_bbcode(weapon) -> String:
	var number: String = ItemService.get_tier_number(weapon.tier)
	if number == "":
		number = "I"
	return _c("%s %s" % [tr(weapon.name), number], _tier_color(weapon.tier))


func _tier_color(tier: int) -> Color:
	if tier <= 0:
		return EPS_WHITE   # tier I: white
	return ItemService.get_color_from_tier(tier)


# --- Run state helpers --------------------------------------------------------------

func _on_end_run() -> bool:
	var tree = Engine.get_main_loop()
	if not (tree is SceneTree):
		return false
	return tree.current_scene is BaseEndRun


func _find_main():
	var tree = Engine.get_main_loop()
	if not (tree is SceneTree):
		return null
	var scene = tree.current_scene
	if scene != null and "_is_horde_wave" in scene:
		return scene
	return null


# main.gd › _items_spawned_this_wave (crates dropped this wave; 0 between waves).
func _crates_this_wave() -> int:
	var main = _find_main()
	if main != null and _in_wave:
		var v = main.get("_items_spawned_this_wave")
		if v != null:
			return int(v)
	return 0


func _is_endless_wave() -> bool:
	return _wave > RunData.nb_of_waves


# Player effect as a number with a default, so a key a DLC adds never breaks the tab.
func _effect_num(key: int) -> float:
	var effects: Dictionary = RunData.get_player_effects(_p)
	var v = effects.get(key, 0)
	if v is int or v is float:
		return float(v)
	return 0.0


func _read_colors() -> void:
	_green = _settings_color("color_positive", Color(0, 1, 0))
	_red = _settings_color("color_negative", Color(1, 0, 0))
	_meca_color = Utils.get_evolution_color(1.0)
	_mutant_color = Utils.get_evolution_color(-1.0)


# Curse / Evolution on for THIS run: the Item Sets switches as they were when
# the run started (saved with the run), not the menu selection.
func _system_active(system: String) -> bool:
	var run_stats = RunData.get("active_dlc_stats")   # game 1.2.0.5+
	if run_stats is Array:
		return run_stats.has(system)                  # [] = both switches off
	# Game 1.2.0.4: no switch, the DLC decides.
	return _has_dlc(EPS_DLC_CURSE if system == EPS_SYSTEM_CURSE else EPS_DLC_EVOLUTION)


# DLC active for the run. On 1.2.0.5+ only the fallback of _system_active().
func _has_dlc(id: String) -> bool:
	var ids = RunData.get("active_update_data_ids")
	if ids is Array and not ids.empty():
		return id in ids
	return id in ProgressData.active_update_data


func _script_const(path: String, name: String, default):
	if not ResourceLoader.exists(path):
		return default
	var script = load(path)
	if script == null or not script.has_method("get_script_constant_map"):
		return default
	return script.get_script_constant_map().get(name, default)


# Scene instanced without adding it to the tree (no _ready); caller frees it.
func _instance(path: String):
	if not ResourceLoader.exists(path):
		return null
	var scene = load(path)
	if not (scene is PackedScene):
		return null
	return scene.instance()


# Player effect by its key name (missing keys = default).
func _effect_by_name(key: String, default):
	var effects: Dictionary = RunData.get_player_effects(_p)
	return effects.get(Keys.generate_hash(key), default)


func _settings_color(key: String, default: Color) -> Color:
	var value = ProgressData.settings.get(key)
	if value is Color:
		return value
	if typeof(value) == TYPE_STRING and value != "":
		return Color(value)
	return default


# --- Row / text helpers -----------------------------------------------------------------

func _section(title: String, rows: Array) -> Dictionary:
	return { key = title, title_parts = [[title, Utils.SECONDARY_FONT_COLOR]], background = "", rows = rows }


func _row(label: String, value: String, color: Color, icon_path: String) -> Dictionary:
	return {
		label = label, note = "", value = value, value_parts = [], color = color,
		icon = _icon(icon_path), icon_modulate = EPS_WHITE, scope = EPS_ROW_PLAYER,
		icon_outline = Color(0, 0, 0, 0),   # alpha 0 = no outline
		tip = { formula = "", numbers = "", lines = [] },
	}


func _icon(path: String):
	if path == "":
		return null
	if _icons.has(path):
		return _icons[path]
	var tex = null
	if ResourceLoader.exists(path):
		tex = load(path)
	_icons[path] = tex
	return tex


# Green for a player bonus above 0, red below, white for 0.
func _col_sign(value: float) -> Color:
	if value == 0:
		return EPS_WHITE
	return _green if value > 0 else _red


# Green = good for the player, red = bad, white = no effect.
func _col_mult(value: float, higher_is_good: bool) -> Color:
	if abs(value - 1.0) < 0.0005:
		return EPS_WHITE
	return _green if (value > 1.0) == higher_is_good else _red


func _c(text: String, color: Color) -> String:
	return "[color=#%s]%s[/color]" % [color.to_html(false), text]


func _pct(fraction: float) -> String:
	var v: float = fraction * 100.0
	if abs(v - round(v)) < 0.05 or abs(v) >= 10:
		return "%d%%" % int(round(v))
	return "%.1f%%" % v


func _f1(value: float) -> String:
	return "%.1f" % value


func _f2(value: float) -> String:
	return "%.2f" % value


func _num(value) -> String:
	var v: float = float(value)
	if abs(v - round(v)) < 0.0005:
		return str(int(round(v)))
	return ("%.3f" % v).rstrip("0").rstrip(".")   # 0.015 stays 0.015


func _signed(value) -> String:
	var s := _num(value)
	return ("+" + s) if float(value) > 0 else s


# "+ 0.5" / "− 0.5" for "(1 ± x)" in tooltips.
func _plus_minus(value: float) -> String:
	return ("− " + _num(abs(value))) if value < 0 else ("+ " + _num(value))
