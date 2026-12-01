extends Reference

# Computes the rows of the Effective Player Stats tab for one player.
#
# Rule: only real game data. Values come from the game's own functions
# (Utils.get_stat / get_capped_stat, RunData.get_armor_coef /
# get_hp_regeneration_timer / get_player_max_health, WeaponData.get_current_stats,
# MeleeWeaponStats.get_cooldown_value). Where the game only has a formula
# inline (player_projectile.gd, main.gd), it is mirrored with the same inputs
# and the same expression; the source is named above each function.
# Checked against game 1.2.0.4.
#
# compute(player_index) returns:
#   { sections = [section, ...] }
#   section = { key, title_parts = [[text, color], ...], background = "" | "curse" | "meca", rows }
#   row     = { label, note, value, value_parts, color, icon, tip }
#             value_parts = [[text, color, small: bool], ...] (empty = use value / color)
#   tip     = { formula, numbers, lines = [bbcode] }
#
# Co-op: every row is a value of this player alone. Rows the game builds from
# all players (team values) have scope EPS_ROW_TEAM and are left out in co-op.

const EPS_MULT := "×"
const EPS_ARROW := "→"

const EPS_ROW_PLAYER := 0
const EPS_ROW_TEAM := 1

# Fixed example crowd for the melee Crowd row. Not a game value: the game has
# no limit on enemies per melee attack (weapon.gd › _hit_count_by_attack_id
# only counts them).
const EPS_CROWD := 10
# player.tscn › LifestealTimer.wait_time (one heal, then this pause).
const EPS_LIFESTEAL_PAUSE := 0.1
# main.gd › spawn_loot: material drop chance.
const EPS_DROP_FULL_UNTIL_WAVE := 5     # current_wave < 5 → 100%
const EPS_DROP_PER_WAVE := 0.015
const EPS_DROP_MIN := 0.5
const EPS_DROP_HORDE := 0.65

const EPS_ICON_MAX_HP := "res://items/stats/max_hp.png"
const EPS_ICON_ARMOR := "res://items/stats/armor.png"
const EPS_ICON_DODGE := "res://items/stats/dodge.png"
const EPS_ICON_REGEN := "res://items/stats/hp_regeneration.png"
const EPS_ICON_LIFESTEAL := "res://items/stats/lifesteal.png"
const EPS_ICON_HARVESTING := "res://items/stats/harvesting.png"
const EPS_ICON_SPEED := "res://items/stats/speed.png"
const EPS_ICON_CRIT := "res://items/stats/crit_chance.png"
const EPS_ICON_RANGED := "res://items/stats/ranged_damage.png"
const EPS_ICON_MELEE := "res://items/stats/melee_damage.png"
const EPS_ICON_RANGE := "res://items/stats/range.png"
const EPS_ICON_ATTACK_SPEED := "res://items/stats/attack_speed.png"
const EPS_ICON_MATERIAL := "res://items/materials/material_0000.png"
const EPS_ICON_PIERCE := "res://items/all/00_base_game/sharp_bullet/sharp_bullet_icon.png"
const EPS_ICON_BOUNCE := "res://items/all/00_base_game/ricochet/ricochet_icon.png"
const EPS_ICON_ON_CRIT := "res://dlcs/dlc_1/items/eyepatch/eyepatch_icon.png"
const EPS_ICON_DAMAGE := "res://items/stats/percent_damage.png"
const EPS_ICON_EVOLUTION := "res://items/stats/evolution.png"
const EPS_ICON_BABY_ALIEN := "res://entities/units/enemies/crash_zone/basic/baby_alien/baby_alien.png"
const EPS_ICON_MATERIAL_BAG := "res://items/materials/material_bag_icon.png"
const EPS_ICON_DYNAMITE := "res://items/all/00_base_game/dynamite/dynamite_icon.png"
const EPS_ICON_PLASTIC_EXPLOSIVE := "res://items/all/00_base_game/plastic_explosive/plastic_explosive_icon.png"
# Materials on the ground are a grey sprite tinted by gold.tscn's modulate.
const EPS_MATERIAL_MODULATE := Color(0.46, 1, 0.46)

const EPS_DLC_CURSE := "abyssal_terrors"
const EPS_DLC_EVOLUTION := "primal_dread"
const EPS_CURSE_SCENE := "res://effect_behaviors/scenes/curse_scene_effect_behavior.tscn"
const EPS_EVOLUTION_SCENE := "res://effect_behaviors/scenes/evolution_scene_effect_behavior.tscn"
const EPS_CURSE_ENEMY_SCRIPT := "res://effect_behaviors/enemies/curse_enemy_effect_behavior.gd"
const EPS_MECA_ENEMY_SCRIPT := "res://effect_behaviors/enemies/meca_enemy_effect_behavior.gd"

# Item / character explosions by trigger (run_data.gd › handle_explode_effect,
# player.gd › explode). `merged`: the game adds up every source of the trigger
# into one explosion (chances summed, damage from RunData.get_explosions_damage).
const EPS_EXPLOSION_TRIGGERS := [
	{ key = "explode_on_death", unit = " /kill", what = "on kill", merged = true },
	{ key = "explode_on_evolved_death", unit = " /evolved kill", what = "on evolved kill", merged = true },
	{ key = "explode_on_overkill", unit = " /overkill", what = "on overkill", merged = true },
	{ key = "explode_on_consumable", unit = " /consumable", what = "on consumable", merged = true },
	{ key = "explode_on_consumable_burning", unit = " /consumable", what = "on consumable", merged = true },
	{ key = "explode_on_hit", unit = " /hit taken", what = "when hit", merged = false },
	{ key = "explode_when_below_hp", unit = " /hit taken", what = "when hit at low HP", merged = false },
]

const EPS_WHITE := Color(1, 1, 1)
const EPS_GRAY := Color(0.65, 0.65, 0.65)

var _p := 0
var _wave := 1
var _in_wave := false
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
# Explosion size multiplier (shared by the Explosions section and weapon rows).
var _size_mult := 1.0


func compute(player_index: int) -> Dictionary:
	_p = player_index
	_in_wave = RunData.wave_in_progress
	# RunData.current_wave is raised when leaving the shop: between waves
	# (level-up, shop) the next wave is current_wave + 1. End of run: the wave
	# the run ended in.
	if _in_wave or _on_end_run():
		_wave = RunData.current_wave
	else:
		_wave = RunData.current_wave + 1
	_read_colors()

	var sections := []
	sections.append(_section("DEFENSE", [_row_effective_hp_prepare(), _row_damage_taken(), _row_dodge()]))
	sections.append(_section("HEALING", [_row_hp_regen(), _row_lifesteal(), _row_effective_healing()]))

	var materials := [_row_harvesting(), _row_material_drops()]
	sections.append(_section("MATERIALS", materials))

	var caps := _cap_rows()
	if not caps.empty():
		sections.append(_section("CAPS", caps))

	# Curse / evolution spawn rates are team values (the game averages every
	# player's chance): solo only, like Material drops.
	if not RunData.is_coop_run:
		var has_curse := _has_dlc(EPS_DLC_CURSE)
		var has_evolution := _has_dlc(EPS_DLC_EVOLUTION)
		_curse_chance = 0.0
		_evolved_chance = 0.0
		if has_curse:
			sections.append(_section_curse())
		if has_evolution:
			sections.append(_section_evolution())
		if has_curse and has_evolution:
			sections.append(_section_cursed_and_evolved())

	var explosions := _section_explosions()
	if not explosions.empty():
		sections.append(explosions)

	for section in _weapon_sections():
		sections.append(section)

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


# --- Defense ----------------------------------------------------------------------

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


# --- Explosions -----------------------------------------------------------------------

# weapon_service.gd › init_base_stats / get_explosion_damage (Explosion damage is
# added to Damage %), player_explosion.gd › set_area (size), run_data.gd ›
# handle_explode_effect / get_explosions_damage, player.gd › explode.
# Empty when the player has no explosion source and no Explosion stat.
func _section_explosions() -> Dictionary:
	var dmg_stat: float = Utils.get_stat(Keys.explosion_damage_hash, _p)
	var size_stat: float = Utils.get_stat(Keys.explosion_size_hash, _p)
	var pct_dmg: float = Utils.get_stat(Keys.stat_percent_damage_hash, _p)
	_size_mult = max(0.1, 1.0 + size_stat / 100.0)

	var source_rows := _item_explosion_rows()
	var has_weapon := false
	for weapon in RunData.get_player_weapons(_p):
		if _weapon_exploding_effect(weapon) != null:
			has_weapon = true
			break
	if source_rows.empty() and not has_weapon and dmg_stat == 0 and size_stat == 0:
		return {}

	var rows := []
	var mult: float = 1.0 + pct_dmg / 100.0 + dmg_stat / 100.0
	var row := _row("Explosion damage", EPS_MULT + _f2(mult), _col_sign(dmg_stat), EPS_ICON_DYNAMITE)
	row.tip.formula = "explosion damage = damage × (1 + Damage + Explosion damage) · added to Damage %, not multiplied"
	row.tip.numbers = "1 + %s%% + %s%% = %s (without it: %s%s)" % [
		_num(pct_dmg), _num(dmg_stat), _c(EPS_MULT + _f2(mult), _col_sign(dmg_stat)), EPS_MULT, _f2(1.0 + pct_dmg / 100.0)]
	row.tip.lines.append("Exploding weapons get it on every hit, not only on the blast: the game raises the whole weapon's damage.")
	row.tip.lines.append("Item explosions get it too.")
	rows.append(row)

	row = _row("Explosion size", EPS_MULT + _f2(_size_mult), _col_sign(size_stat), EPS_ICON_PLASTIC_EXPLOSIVE)
	row.tip.formula = "blast radius = base size × (1 + Explosion size), at least 0.1"
	row.tip.numbers = "1 + %s%% = %s" % [_num(size_stat), _c(EPS_MULT + _f2(_size_mult), _col_sign(size_stat))]
	row.tip.lines.append("Each source's own size is in its tooltip.")
	rows.append(row)

	var area: float = _size_mult * _size_mult
	row = _row("Explosion area", EPS_MULT + _f2(area), _col_sign(size_stat), "")
	row.tip.formula = "the ground a blast covers grows with the square of its size"
	row.tip.numbers = "%s² = %s" % [_f2(_size_mult), _c(EPS_MULT + _f2(area), _col_sign(size_stat))]
	rows.append(row)

	for r in source_rows:
		rows.append(r)
	return _section("EXPLOSIONS", rows)


# One row per item / character explosion trigger the player has.
func _item_explosion_rows() -> Array:
	var rows := []
	for trigger in EPS_EXPLOSION_TRIGGERS:
		var list = _effect_by_name(trigger.key, [])
		if not (list is Array) or list.empty():
			continue
		var effects := []
		for effect in list:
			if effect != null and effect.get("stats") != null:
				effects.append(effect)
		if effects.empty():
			continue
		if trigger.merged:
			rows.append(_merged_explosion_row(trigger, effects))
		else:
			for effect in effects:
				rows.append(_single_explosion_row(trigger, effect))
	return rows


# run_data.gd › handle_explode_effect: all sources of the trigger explode as one.
func _merged_explosion_row(trigger: Dictionary, effects: Array) -> Dictionary:
	var chance := 0.0
	for effect in effects:
		chance += effect.chance
	chance = min(1.0, chance)
	var damage: int = RunData.get_explosions_damage(effects, _p)
	var size: float = max(0.1, effects[0].scale * _size_mult)
	var row := _explosion_source_row(effects, trigger, damage, chance)
	row.tip.formula = "item explosion %s: Σ of each source's damage (as in its tooltip) × (1 + Damage + Explosion damage) · chances add up" % trigger.what
	row.tip.numbers = "%d per blast · %s%s · size %s × %s = %s" % [
		damage, _pct(chance), trigger.unit, _f2(effects[0].scale), _f2(_size_mult), _f2(size)]
	if effects.size() > 1:
		row.tip.lines.append("Several sources with this trigger explode together: one blast with their damage added up.")
	return row


# player.gd › init_exploding_stats / explode: each source explodes on its own.
func _single_explosion_row(trigger: Dictionary, effect) -> Dictionary:
	var args = WeaponServiceInitStatsArgs.new()
	args.effects = [ExplodingEffect.new()]
	var stats = WeaponService.init_base_stats(effect.stats, _p, args)
	var damage: int = stats.damage
	if effect.has_method("get_additional_scaling_damage"):
		damage += effect.get_additional_scaling_damage(_p)
	var chance: float = clamp(effect.chance, 0.0, 1.0)
	var size: float = max(0.1, effect.scale * _size_mult)
	var row := _explosion_source_row([effect], trigger, damage, chance)
	row.tip.formula = "explosion %s: the source's damage (as in its tooltip) × (1 + Damage + Explosion damage)" % trigger.what
	row.tip.numbers = "%d per blast · %s%s · size %s × %s = %s" % [
		damage, _pct(chance), trigger.unit, _f2(effect.scale), _f2(_size_mult), _f2(size)]
	if effect.get("scale_with_missing_health") == true:
		row.tip.lines.append("Damage grows with your missing HP (shown: now).")
	return row


func _explosion_source_row(effects: Array, trigger: Dictionary, damage: int, chance: float) -> Dictionary:
	var names := []
	var icon = null
	for effect in effects:
		var item = _source_item(effect)
		if item == null:
			continue
		var item_name: String = tr(item.name)
		if not item_name in names:
			names.append(item_name)
		if icon == null:
			icon = item.get("icon")
	var label: String = PoolStringArray(names).join(" + ") if not names.empty() else "Explosion %s" % trigger.what
	var row := _row(label, "", EPS_WHITE, "")
	row.icon = icon if icon != null else _icon(EPS_ICON_DYNAMITE)
	row.value_parts = [
		[str(damage), EPS_WHITE, false], [" /blast  ", EPS_GRAY, true],
		[_pct(chance), EPS_WHITE, false], [trigger.unit, EPS_GRAY, true],
	]
	return row


# The item or character an explosion effect comes from: its tracking_key is
# the source's my_id (item_rip_and_tear, character_bull).
func _source_item(effect):
	var key = effect.get("tracking_key")
	if key == null or key == "":
		return null
	var sources: Array = RunData.get_player_items(_p)
	var character = RunData.get_player_character(_p)
	if character != null:
		sources.append(character)
	for item in sources:
		if item != null and item.get("my_id") == key:
			return item
	return null


# --- Weapons ------------------------------------------------------------------------

# One section per weapon + tier (identical copies merged, like the game's
# ItemService.is_same_weapon). Ranged first, sorted by All hits / shot; then
# melee, sorted by Damage / attack.
func _weapon_sections() -> Array:
	var groups := []   # { weapon, count }
	for weapon in RunData.get_player_weapons(_p):
		var found := false
		for g in groups:
			if ItemService.is_same_weapon(g.weapon, weapon):
				g.count += 1
				found = true
				break
		if not found:
			groups.append({ weapon = weapon, count = 1 })

	var ranged := []
	var melee := []
	for g in groups:
		var stats = g.weapon.get_current_stats(_p)
		if stats == null:
			continue
		if stats is MeleeWeaponStats:
			melee.append(_melee_section(g.weapon, g.count, stats))
		elif stats is RangedWeaponStats:
			ranged.append(_ranged_section(g.weapon, g.count, stats))
	ranged.sort_custom(self, "_sort_by_value")
	melee.sort_custom(self, "_sort_by_value")
	return ranged + melee


func _sort_by_value(a: Dictionary, b: Dictionary) -> bool:
	return a.sort_value > b.sort_value


func _weapon_section(weapon, count: int, rows: Array, sort_value: float) -> Dictionary:
	var tier_color := _tier_color(weapon.tier)
	var parts := [["DAMAGE · ", Utils.SECONDARY_FONT_COLOR], [_weapon_name(weapon), tier_color]]
	if count > 1:
		parts.append([" %s%d" % [EPS_MULT, count], tier_color])
	var background := ""
	if weapon.is_cursed:
		background = "curse"
	elif weapon.is_meca:
		background = "meca"
	var key: String = "W:%s|%d|%s|%d" % [weapon.my_id, weapon.tier, background, count]
	return { key = key, title_parts = parts, background = background, rows = rows, sort_value = sort_value }


# player_projectile.gd › _on_Hitbox_hit_something / bounce / _on_Hitbox_critically_hit_something,
# weapon_service.gd › _set_common_ranged_stats / set_projectile_effects
func _ranged_section(weapon, count: int, stats) -> Dictionary:
	var damage: int = stats.damage
	var projectiles: int = int(max(1, stats.nb_projectiles))
	var pierce: int = int(max(0, stats.piercing))
	var bounce: int = int(max(0, stats.bounce))
	var pierce_loss: float = stats.piercing_dmg_reduction
	var bounce_loss: float = stats.bounce_dmg_reduction
	var pierce_on_crit: int = _on_crit(weapon, Keys.pierce_on_crit_hash)
	# Bounce on crit adds bounces even when can_bounce is off (player_projectile.gd).
	var bounce_on_crit: int = _on_crit(weapon, Keys.bounce_on_crit_hash)
	# A weapon that can't crit (e.g. Rocket Launcher, 0%) never gets the extras.
	if stats.crit_chance <= 0:
		pierce_on_crit = 0
		bounce_on_crit = 0

	# Best case: every bounce (first) and pierce (then) hits, every extra on crit happens.
	var all_bounces: int = bounce + bounce_on_crit
	var all_pierces: int = pierce + pierce_on_crit
	var hits := _hits(damage, all_bounces, bounce_loss, all_pierces, pierce_loss)
	var per_shot := 0
	for h in hits:
		per_shot += h
	var total: int = per_shot * projectiles
	var name_bb := _weapon_name_bbcode(weapon)

	var rows := []
	var row := _row("All hits / shot", str(total), EPS_WHITE, EPS_ICON_RANGED)
	row.tip.formula = "best case: every bounce and pierce hits, and every possible extra on crit happens · all bounces first, then the pierces; each further hit = current damage × (1 − its loss), cut to a whole number, min 1 · × projectiles"
	var sum_text := _hits_sum_text(hits, bounce, bounce_on_crit, pierce, pierce_on_crit)
	if projectiles > 1:
		row.tip.numbers = "%s: (%s) × %d projectiles = %d" % [name_bb, sum_text, projectiles, total]
	else:
		row.tip.numbers = "%s: %s = %d" % [name_bb, sum_text, total]
	row.tip.lines.append("Weapon damage as in the weapon tooltip. Crit damage and burning not included.")
	_add_flavor_lines(row, weapon)
	rows.append(row)

	if pierce > 0:
		rows.append(_chain_row("Pierce", EPS_ICON_PIERCE, damage, pierce, pierce_loss, false, name_bb, stats))
	if bounce > 0:
		rows.append(_chain_row("Bounce", EPS_ICON_BOUNCE, damage, bounce, bounce_loss, true, name_bb, stats))
	if pierce_on_crit > 0:
		rows.append(_on_crit_row("Pierce on crit", pierce_on_crit, stats.crit_chance, name_bb, "pierce"))
	if bounce_on_crit > 0:
		rows.append(_on_crit_row("Bounce on crit", bounce_on_crit, stats.crit_chance, name_bb, "bounce"))
	var explosion = _weapon_explosion_row(weapon, stats, damage, name_bb, false)
	if explosion != null:
		rows.append(explosion)
	return _weapon_section(weapon, count, rows, total)


# Damage of each hit: first hit, then bounces, then pierces.
# Same expression as player_projectile.gd: the hitbox damage is an int, so
# max(1, d − d × loss) is cut, not rounded.
func _hits(damage: int, bounces: int, bounce_loss: float, pierces: int, pierce_loss: float) -> Array:
	var hits := [damage]
	var d: int = damage
	for _i in bounces:
		if d > 0:
			d = int(max(1, d - (d * bounce_loss)))
		hits.append(d)
	for _i in pierces:
		if d > 0:
			d = int(max(1, d - (d * pierce_loss)))
		hits.append(d)
	return hits


func _hits_sum_text(hits: Array, bounce: int, bounce_on_crit: int, pierce: int, pierce_on_crit: int) -> String:
	var parts := [str(hits[0])]
	var i := 1
	var groups := [[bounce, "bounce"], [bounce_on_crit, "bounce on crit"], [pierce, "pierce"], [pierce_on_crit, "pierce on crit"]]
	for g in groups:
		var n: int = g[0]
		if n <= 0:
			continue
		var values := hits.slice(i, i + n - 1)
		i += n
		var all_same := true
		for v in values:
			if v != values[0]:
				all_same = false
		if all_same and n > 1:
			parts.append("%d × %d (%s)" % [values[0], n, g[1]])
		else:
			var strs := []
			for v in values:
				strs.append(str(v))
			parts.append("%s (%s)" % [PoolStringArray(strs).join(" + "), g[1]])
	return PoolStringArray(parts).join(" + ")


func _chain_row(label: String, icon: String, damage: int, count: int, loss: float, is_bounce: bool, name_bb: String, stats) -> Dictionary:
	var hits: Array
	if is_bounce:
		hits = _hits(damage, count, loss, 0, 0.0)
	else:
		hits = _hits(damage, 0, 0.0, count, loss)
	var color: Color = EPS_WHITE
	if loss < 0.5 - 0.0001:
		color = _green
	elif loss > 0.5 + 0.0001:
		color = _red

	var all_same := true
	for h in hits:
		if h != hits[0]:
			all_same = false
	var text: String
	if all_same:
		text = "%d %s %d" % [hits[0], EPS_MULT, count]
	else:
		var shown := []
		for i in min(3, hits.size()):
			shown.append(str(hits[i]))
		if hits.size() > 3:
			shown.append("…")
		text = PoolStringArray(shown).join(" %s " % EPS_ARROW)

	var row := _row(label, text, color, icon)
	var stat_name: String = "Bounce damage" if is_bounce else "Piercing damage"
	var what: String = "bounce" if is_bounce else "pierce"
	row.tip.formula = "each %s: damage × (1 − the weapon's %s loss), cut to a whole number, min 1 · loss = weapon's own (most 50%%) − %s, 0–100%%" % [what, what, stat_name]
	var stat: float = Utils.get_stat(Keys.bounce_damage_hash if is_bounce else Keys.piercing_damage_hash, _p)
	row.tip.numbers = "%s: %d %s%s · %s" % [name_bb, count, what, "s" if count != 1 else "", _c("%s loss" % _pct(loss), color)]
	if stat != 0:
		row.tip.numbers += " (%s %s%%)" % [stat_name, _signed(stat)]
	var all := []
	for h in hits:
		all.append(str(h))
	row.tip.lines.append("All hits: %s" % PoolStringArray(all).join(", "))
	if is_bounce:
		row.tip.lines.append("A bounce flies to a random enemy, no range limit.")
	else:
		row.tip.lines.append("A pierce only hits if another enemy is in the line.")
	return row


func _on_crit_row(label: String, n: int, crit_chance: float, name_bb: String, what: String) -> Dictionary:
	var chance: float = clamp(crit_chance, 0.0, 1.0)
	var row := _row(label, "", _green, EPS_ICON_ON_CRIT)
	# Crowd style: each number followed by what it is, small and gray.
	row.value_parts = [
		["+%d" % n, _green, false], [" /crit  ", EPS_GRAY, true],
		[_pct(chance), _green, false], [" /hit", EPS_GRAY, true],
	]
	row.tip.formula = "each critical hit gives the bullet +1 %s, up to the count · count = player's %s on crit + the weapon's own" % [what, what.capitalize()]
	row.tip.numbers = "%s: +%d · crit chance %s per hit" % [name_bb, n, _c(_pct(chance), _green)]
	row.tip.lines.append("If it triggers: one more %s after the last one." % what)
	row.tip.lines.append("Counted in All hits / shot as best case.")
	return row


# Player's on-crit effect + the weapon's own (weapon_service.gd › set_projectile_effects).
# Not calling set_projectile_effects itself: it changes the effects' values in place.
func _on_crit(weapon, key_hash: int) -> int:
	var n: int = int(max(0, _effect_num(key_hash)))
	for effect in weapon.effects:
		if effect != null and effect.get("key_hash") == key_hash:
			n += int(effect.value)
	return n


# weapon_service.gd › init_melee_stats (Range ÷ 2), melee_weapon_stats.gd › get_cooldown_value,
# melee_shooting_data.gd, melee_weapon_shooting_behavior.gd
func _melee_section(weapon, count: int, stats) -> Dictionary:
	var damage: int = stats.damage
	var name_bb := _weapon_name_bbcode(weapon)
	var rows := []

	var row := _row("Damage / attack", str(damage), EPS_WHITE, EPS_ICON_MELEE)
	row.tip.formula = "melee: the weapon's damage (as in its tooltip), dealt to every enemy the attack touches, no loss per enemy"
	row.tip.numbers = "%s: %d per enemy" % [name_bb, damage]
	_add_flavor_lines(row, weapon)
	row.tip.lines.append("Life steal rolls on every enemy hit. Crits not included.")
	rows.append(row)

	var range_stat: float = Utils.get_stat(Keys.stat_range_hash, _p)
	var reach: int = stats.max_range
	row = _row("Reach", str(reach), EPS_WHITE, EPS_ICON_RANGE)
	row.tip.formula = "melee reach = weapon range + Range ÷ 2 (ranged weapons get the full Range)"
	row.tip.numbers = "%s: %d + %s ÷ 2 = %d" % [name_bb, weapon.stats.max_range, _num(range_stat), reach]
	rows.append(row)

	var cycle: float = stats.get_cooldown_value(_p, 1.0)
	var per_second: float = 1.0 / cycle if cycle > 0 else 0.0
	row = _row("Attacks / s", _f2(per_second), EPS_WHITE, EPS_ICON_ATTACK_SPEED)
	if stats.is_animation_driven():
		row.tip.formula = "1 ÷ (attack animation + cooldown)"
		row.tip.numbers = "%s: %s s + %d frames = %s s → %s / s" % [name_bb, _f2(stats.attack_duration), stats.cooldown, _f2(cycle), _f2(per_second)]
	else:
		row.tip.formula = "1 ÷ (attack time + cooldown) · attack time grows with reach, shrinks with Attack speed"
		row.tip.numbers = "%s: attack %s s + cooldown %d frames (%s s) = %s s → %s / s" % [
			name_bb, _f2(cycle - stats.cooldown / 60.0), stats.cooldown, _f2(stats.cooldown / 60.0), _f2(cycle), _f2(per_second)]
		# attack_type is not copied by init_melee_stats: read it from the base stats.
		var thrust: bool = weapon.stats.attack_type == MeleeWeaponStats.AttackType.THRUST
		if stats.alternate_attack_type:
			row.tip.lines.append("Alternates thrust and sweep.")
		if thrust or stats.alternate_attack_type:
			row.tip.lines.append("Thrust: always stabs to full reach, so more reach = slower stabs.")
		if not thrust or stats.alternate_attack_type:
			row.tip.lines.append("Sweep: swings at the enemy's distance, but at least %d (or the full reach if shorter). Shown: full reach." % MeleeWeaponShootingBehavior.MIN_SWEEP_DISTANCE)
	row.tip.lines.append("The cooldown doesn't count down while the weapon attacks; the game adds a small random jitter per attack.")
	rows.append(row)

	var per_attack: int = damage * EPS_CROWD
	var crowd_ps: float = per_attack * per_second
	row = _row("Crowd", "", EPS_WHITE, EPS_ICON_MELEE)
	row.value_parts = [
		[str(per_attack), EPS_WHITE, false], [" /attack  ", EPS_GRAY, true],
		[str(int(round(crowd_ps))), EPS_WHITE, false], [" /s", EPS_GRAY, true],
	]
	row.tip.formula = "damage against a crowd of %d enemies · /attack = Damage / attack × %d · /s = that × Attacks / s" % [EPS_CROWD, EPS_CROWD]
	row.tip.numbers = "%s: %d × %d = %d per attack · %d × %s attacks/s = %d per second" % [
		name_bb, damage, EPS_CROWD, per_attack, per_attack, _f2(per_second), int(round(crowd_ps))]
	row.tip.lines.append("The game has no limit on enemies per melee attack: every enemy the attack touches is hit once.")
	row.tip.lines.append("How many really get hit depends on the crowd: a thrust hits a line, a sweep an arc.")
	row.tip.lines.append("%d is a fixed example, not a game value." % EPS_CROWD)
	rows.append(row)

	var explosion = _weapon_explosion_row(weapon, stats, damage, name_bb, true)
	if explosion != null:
		rows.append(explosion)
	return _weapon_section(weapon, count, rows, damage)


# The weapon's ExplodingEffect, or null.
func _weapon_exploding_effect(weapon):
	for effect in weapon.effects:
		if effect is ExplodingEffect:
			return effect
	return null


# weapon.gd › _on_Hitbox_hit_something (melee), unit.gd › take_damage (projectiles),
# weapon_service.gd › explode / init_base_stats (is_exploding), player_explosion.gd › set_area
func _weapon_explosion_row(weapon, stats, damage: int, name_bb: String, melee: bool):
	var effect = _weapon_exploding_effect(weapon)
	if effect == null:
		return null
	var chance: float = clamp(effect.chance, 0.0, 1.0)
	var row := _row("Explosion", "", EPS_WHITE, EPS_ICON_DYNAMITE)
	row.value_parts = [
		[str(damage), EPS_WHITE, false], [" /blast  ", EPS_GRAY, true],
		[_pct(chance), EPS_WHITE, false], [" /hit", EPS_GRAY, true],
	]
	var size: float = max(0.1, effect.scale * _size_mult)
	if melee:
		row.tip.formula = "every enemy the attack touches rolls the chance: blast damage = the attack's damage"
	else:
		row.tip.formula = "every hit can explode: blast damage = that hit's damage · chance and base size from the weapon"
	row.tip.numbers = "%s: %d per blast · %s per hit · size %s × %s = %s" % [
		name_bb, damage, _pct(chance), _f2(effect.scale), _f2(_size_mult), _f2(size)]
	if melee:
		row.tip.lines.append("The blast skips the enemy that was hit; it damages the ones around it.")
	else:
		row.tip.lines.append("The enemy that was hit takes the hit and the blast; every other enemy in the blast takes the blast.")
		row.tip.lines.append("With pierce / bounce every further hit can explode too, with that hit's lower damage. Not counted in All hits / shot.")
	var bonus: float = Utils.get_stat(Keys.explosion_damage_hash, _p)
	if bonus != 0:
		row.tip.lines.append("Explosion damage %s%% also raises this weapon's normal hits: the game adds it to the whole weapon's damage." % _signed(bonus))
	row.tip.lines.append("The blast rolls its own crit (same crit chance and damage).")
	return row


# Cursed / meca: their boosts are already in weapon.stats
# (dlc_1_data.gd › _boost_weapon_stats_damage, dlc_2_data.gd › _boost_evolved_weapon_stats).
func _add_flavor_lines(row: Dictionary, weapon) -> void:
	if weapon.is_cursed:
		var factor = weapon.get("curse_factor")
		if factor != null and float(factor) > 0:
			row.tip.lines.append("Cursed +%s (purple flame behind the section): damage and scaling raised, already in all numbers." % _pct(float(factor)))
		else:
			row.tip.lines.append("Cursed (purple flame behind the section): its boosts are already in all numbers.")
	elif weapon.is_meca:
		var power = weapon.get("meca_power")
		var text := "Meca (blue circuit behind the section)"
		if power != null and int(power) > 0:
			text += ", meca power %d" % int(power)
		row.tip.lines.append(text + ": its boosts are already in all numbers.")


# --- Weapon names -----------------------------------------------------------------------

# tr(name) + tier number (ItemService.get_tier_number: II–IV; I is ours).
func _weapon_name(weapon) -> String:
	var number: String = ItemService.get_tier_number(weapon.tier)
	if number == "":
		number = "I"
	return "%s %s" % [tr(weapon.name).to_upper(), number]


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


func _has_dlc(id: String) -> bool:
	# TODO 1.2.0.5: also check the per-system toggle (see CLAUDE.md › Open items).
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
