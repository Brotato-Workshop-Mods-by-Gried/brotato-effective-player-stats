extends Node

# Effective Player Stats for Brotato (1.2.0.4, 1.2.0.5 / 1.2.0.6)
# Adds a tab (through Tab Manager, SCOPE_PLAYER) with derived stats per player:
# what the raw numbers on Primary / Secondary actually mean. Solo: tab button
# with the game's Brotato icon; co-op: a carousel page per player.
#
# effective_stats.gd          computes the rows for one player (game functions)
# effective_stats_view.gd     draws the rows into Tab Manager's container
# effective_stats_row.gd      one row; focusable, shows its tooltip
# effective_stats_tooltip.gd  the page's tooltip, (Y) toggle, d-pad entry

const LOG_NAME := "EffectivePlayerStats"
const EPS_MOD_ID := "GriEd-EffectivePlayerStats"
const EPS_TAB_MANAGER_PATH := "/root/ModLoader/GriEd-TabManager"

# Hover label (solo) and carousel page title (co-op).
const EPS_TAB_LABEL := "Effective Player Stats"
# The game's own Brotato icon (logo potato with the red bandana).
const EPS_TAB_ICON := "res://brotato_icon.png"
# The potato only fills x 20-234 / y 11-242 of the 256x256 image (alpha bbox).
const EPS_TAB_ICON_REGION := Rect2(20, 11, 215, 232)
const EPS_TAB_ORDER := 20             # after Mutation Log (10)

const EPS_CALC := "res://mods-unpacked/GriEd-EffectivePlayerStats/effective_stats.gd"
const EPS_VIEW := "res://mods-unpacked/GriEd-EffectivePlayerStats/effective_stats_view.gd"

var mod_dir_path := ""
var _eps_tab_manager = null
var _eps_calc = null
var _eps_view = null
var _eps_run_data_connected := false


func _init() -> void:
	mod_dir_path = get_script().resource_path.get_base_dir()


func _ready() -> void:
	# get_node only works from _ready (ModLoader adds mod_main to the tree after _init).
	_eps_tab_manager = get_node_or_null(EPS_TAB_MANAGER_PATH)
	if _eps_tab_manager == null or not _eps_tab_manager.has_method("register_tab"):
		ModLoaderLog.error("Tab Manager not found: the Effective Player Stats tab can't be added", LOG_NAME)
		return

	_eps_calc = load(EPS_CALC).new()
	_eps_view = load(EPS_VIEW).new()

	var tab := {
		id = EPS_MOD_ID,
		label = EPS_TAB_LABEL,
		title = EPS_TAB_LABEL,
		scope = _eps_tab_manager.SCOPE_PLAYER,
		order = EPS_TAB_ORDER,
		build = funcref(self, "_eps_build"),
		refresh = funcref(self, "_eps_build"),   # fill() updates in place when it can
		is_available = funcref(self, "_eps_is_available"),
	}
	if ResourceLoader.exists(EPS_TAB_ICON):
		tab.icon = EPS_TAB_ICON
		tab.icon_region = EPS_TAB_ICON_REGION
	else:
		ModLoaderLog.info("%s missing: text tab button" % EPS_TAB_ICON, LOG_NAME)
	var _ok = _eps_tab_manager.register_tab(tab)
	# RunData (an autoload added after ModLoader) may not be in the tree yet.
	call_deferred("_eps_connect_run_data")


func _eps_is_available() -> bool:
	_eps_connect_run_data()
	return true


func _eps_build(container: VBoxContainer, player_index: int) -> void:
	var data: Dictionary = _eps_calc.compute(player_index)
	_eps_view.fill(container, data, player_index)


func _eps_connect_run_data() -> void:
	if _eps_tab_manager == null or _eps_run_data_connected:
		return
	if not RunData.has_signal("stats_updated"):
		return
	_eps_run_data_connected = true
	var _e = RunData.connect("stats_updated", self, "_eps_on_stats_updated")


func _eps_on_stats_updated(player_index: int) -> void:
	# Lazy in Tab Manager: only rebuilds pages that are on screen.
	_eps_tab_manager.request_refresh(EPS_MOD_ID, player_index)
