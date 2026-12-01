extends Node

# Tooltip and d-pad navigation of one Effective Player Stats page (one per player's panel).
#
# Navigation (rows are focusable; see effective_stats_view.gd › _link_rows):
# - rows are chained top / bottom, so holding the d-pad walks row by row and
#   never jumps sideways (items) or past rows (tab buttons); down from the last
#   row leaves the page (e.g. to Restart on the end-of-run screen);
# - entering the page with d-pad down from outside (GO button, tab buttons)
#   always lands on the first row. Without this the game's geometric search
#   (or a focus link the screen set to the hidden Primary page's first stat)
#   picked a row in the middle.
# - a gamepad player whose page is shown with nothing focused gets the first
#   row: the co-op end-of-run screen clears the focus on every carousel page
#   after Primary (coop_end_run_player_container.gd › focus()), and the
#   FocusEmulator ignores the d-pad while nothing is focused.
# - R1 / L1 on the last carousel page doesn't move the page, but the carousel
#   still emits index_changed, and the screens react as if the page changed:
#   the end-of-run screen clears the focus, the shop moves it to the GO button.
#   If a row had the focus and the page is still shown, it gets it back.
#
# - Shown for the row a player moved onto with the d-pad / left stick, or the
#   row under the mouse.
# - (Y) / (Triangle) — the game's "ui_info" action, the same button that
#   hides / shows the item popups in the co-op shop — hides the tooltip; the
#   next press shows it again. The choice is kept per player
#   (effective_stats_view.gd › tooltip_hidden) until the game is closed.
# - Drawn on its own CanvasLayer so the page's ScrollContainer doesn't clip it,
#   inside the player's stats panel, above or below the row like the game's
#   stat popups (base_popup.gd).

const EPS_LAYER := 100
const EPS_DIST := 10            # px between row and tooltip (BasePopup.DIST)
const EPS_PANEL_INSET := 4

var eps_view = null
var rows := []            # focusable rows of the page, top to bottom (set by the view)
var _exit_frame := -1     # frame a row of this page last lost focus
var page_player_index := 0  # the panel's player (set by the view)
var _last_row = null      # row that had the focus last (kept after it lost it)
var _row_has_focus := false
var _page: Control = null
var _layer: CanvasLayer = null
var _panel: Control = null
var _row = null
var _player_index := -1


func _init() -> void:
	name = "EPSTooltip"
	_layer = CanvasLayer.new()
	_layer.layer = EPS_LAYER
	add_child(_layer)
	set_process(false)


# Connected to the page root's visibility_changed (also fires when the
# carousel shows / hides the page). Deferred: the screen's own index_changed
# handler (which may clear the focus) runs after the page is shown.
func page_visibility_changed(page: Control) -> void:
	if page.is_visible_in_tree():
		call_deferred("_focus_first_row_if_unfocused", page)


func _focus_first_row_if_unfocused(page: Control) -> void:
	if not is_instance_valid(page) or not page.is_visible_in_tree() or rows.empty():
		return
	if not RunData.is_coop_run or not CoopService.is_player_using_gamepad(page_player_index):
		return
	var emulator = Utils.get_focus_emulator(page_player_index)
	if emulator == null or emulator.focused_control != null:
		return   # the screen already put the focus somewhere (e.g. the shop's GO button)
	emulator.focused_control = rows[0]


# Called by the view after building: listens to the carousel around the page.
func attach(page: Control) -> void:
	_page = page
	var node = page.get_parent()
	while node != null:
		if node is Carousel:
			if not node.is_connected("index_changed", self, "_on_carousel_index_changed"):
				var _e = node.connect("index_changed", self, "_on_carousel_index_changed")
			return
		node = node.get_parent()


func _exit_tree() -> void:
	var node = _page.get_parent() if _page != null and is_instance_valid(_page) else null
	while node != null:
		if node is Carousel:
			if node.is_connected("index_changed", self, "_on_carousel_index_changed"):
				node.disconnect("index_changed", self, "_on_carousel_index_changed")
			return
		node = node.get_parent()


# The screens' own index_changed handlers ran before this one (connected in
# their scenes). The shop moves the focus two deferred steps later
# (call_deferred + set_deferred), so the check waits two steps as well.
func _on_carousel_index_changed(_index: int) -> void:
	if _page == null or not is_instance_valid(_page) or not _page.is_visible_in_tree():
		return   # a real page change: this page isn't shown any more
	var had_focus: bool = _row_has_focus or _exit_frame == Engine.get_idle_frames()
	if had_focus and _last_row != null and is_instance_valid(_last_row):
		call_deferred("_restore_focus_step", _last_row)


func _restore_focus_step(row) -> void:
	call_deferred("_restore_focus", row)


func _restore_focus(row) -> void:
	if not is_instance_valid(row) or not row.is_visible_in_tree():
		return
	var emulator = Utils.get_focus_emulator(page_player_index)
	if emulator == null or emulator.focused_control == row:
		return
	emulator.focused_control = row


# Returns true when the focus was sent to the first row instead.
func row_focus_entered(row, player_index: int, via_emulator: bool) -> bool:
	var from_own_row: bool = _exit_frame == Engine.get_idle_frames()
	if not from_own_row and not rows.empty() and row != rows[0] and _down_held(player_index, via_emulator):
		_focus_row(rows[0], player_index, via_emulator)
		return true
	_last_row = row
	_row_has_focus = true
	show_for(row, player_index)
	return false


func row_focus_exited(row) -> void:
	_exit_frame = Engine.get_idle_frames()
	_row_has_focus = false
	hide_for(row)


func _down_held(player_index: int, via_emulator: bool) -> bool:
	if not via_emulator:
		return Input.is_action_pressed("ui_down")
	var device: int = CoopService.get_remapped_player_device(player_index)
	if device < 0:
		return false
	var action := "ui_down_%s" % device
	return InputMap.has_action(action) and Input.is_action_pressed(action)


func _focus_row(row, player_index: int, via_emulator: bool) -> void:
	if via_emulator:
		var emulator = Utils.get_focus_emulator(player_index)
		if emulator != null:
			emulator.set_deferred("focused_control", row)
			return
	row.call_deferred("grab_focus")


func show_for(row, player_index: int) -> void:
	_row = row
	_player_index = player_index
	_rebuild()
	set_process(true)


func hide_for(row) -> void:
	if row != _row:
		return
	_row = null
	_clear()
	set_process(false)


# The page refreshed: rebuild the tooltip of the row that has it.
func row_changed(row) -> void:
	if row == _row:
		_rebuild()


func _process(_delta: float) -> void:
	if _row == null or not is_instance_valid(_row) or not _row.is_visible_in_tree():
		_row = null
		_clear()
		set_process(false)
		return

	if _info_just_pressed(_player_index):
		eps_view.tooltip_hidden[_player_index] = not eps_view.tooltip_hidden[_player_index]
		_rebuild()

	_reposition()


func _info_just_pressed(player_index: int) -> bool:
	if not RunData.is_coop_run:
		return Input.is_action_just_pressed("ui_info")
	var device: int = CoopService.get_remapped_player_device(player_index)
	if device < 0:
		return false
	var action := "ui_info_%s" % device
	return InputMap.has_action(action) and Input.is_action_just_pressed(action)


func _rebuild() -> void:
	_clear()
	if _row == null or not is_instance_valid(_row):
		return
	if _player_index >= 0 and _player_index < eps_view.tooltip_hidden.size() and eps_view.tooltip_hidden[_player_index]:
		return
	var area := _area()
	var width: int = int(min(eps_view.EPS_TIP_WIDTH, area.size.x - 2 * EPS_PANEL_INSET))
	_panel = eps_view.make_tooltip(_row.eps_row.label, _row.value_bbcode(), _row.eps_row.tip, width)
	_layer.add_child(_panel)
	_reposition()


func _clear() -> void:
	if _panel != null and is_instance_valid(_panel):
		_panel.queue_free()
	_panel = null


# Above the row when it is in the lower half of the panel, else below
# (base_popup.gd › _get_new_position), centered in the panel, kept on screen.
func _reposition() -> void:
	if _panel == null or _row == null or not is_instance_valid(_row):
		return
	_panel.rect_size = _panel.get_combined_minimum_size()
	var size: Vector2 = _panel.rect_size
	var area := _area()
	var row_rect: Rect2 = _row.get_global_rect()

	var pos := Vector2()
	pos.x = area.position.x + (area.size.x - size.x) / 2.0
	if row_rect.position.y + row_rect.size.y / 2.0 >= area.position.y + area.size.y / 2.0:
		pos.y = row_rect.position.y - size.y - EPS_DIST
	else:
		pos.y = row_rect.end.y + EPS_DIST

	var screen: Rect2 = _panel.get_viewport_rect()
	pos.x = clamp(pos.x, screen.position.x, max(screen.position.x, screen.end.x - size.x))
	pos.y = clamp(pos.y, screen.position.y, max(screen.position.y, screen.end.y - size.y))
	_panel.rect_position = pos


# The player's stats panel: the carousel around the page, else the page's
# ScrollContainer, else the row.
func _area() -> Rect2:
	var node = _row
	var scroll = null
	while node != null:
		if node is Carousel:
			return node.get_global_rect()
		if scroll == null and node is ScrollContainer:
			scroll = node
		node = node.get_parent()
	if scroll != null:
		return scroll.get_global_rect()
	return _row.get_global_rect()
