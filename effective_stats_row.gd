extends PanelContainer

# One row of the tab: [icon] label / note ........ value
#
# Shows its tooltip (built by effective_stats_view.gd, shown by
# effective_stats_tooltip.gd) when a gamepad player moves onto it (the game's
# FocusEmulator moves focus between focusable controls) or the mouse hovers it.
# While focused it gets the player-colored frame the game's stats get
# (stat_container.gd › _apply_focus_theme).

var eps_view = null        # effective_stats_view.gd (labels, fonts)
var eps_tooltip = null     # effective_stats_tooltip.gd of this page
var eps_player_index := 0  # the panel's player
var eps_row := {}          # row data from effective_stats.gd

var _outlined := false
var _icon: TextureRect = null
var _label: Label = null
var _note: Label = null
var _value_box: HBoxContainer = null
var _base_style: StyleBoxFlat = null


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS   # the wheel still scrolls the page
	focus_mode = Control.FOCUS_ALL             # reachable with the d-pad / stick
	_base_style = StyleBoxFlat.new()
	_base_style.bg_color = Color(0, 0, 0, 0)
	_base_style.draw_center = false
	_base_style.set_corner_radius_all(4)
	_base_style.content_margin_left = 4
	_base_style.content_margin_right = 4
	_base_style.content_margin_top = 2
	_base_style.content_margin_bottom = 2
	add_stylebox_override("panel", _base_style)
	var _e1 = connect("focus_entered", self, "_on_focus_entered")
	var _e2 = connect("focus_exited", self, "_on_focus_exited")
	var _e3 = connect("mouse_entered", self, "_on_mouse_entered")
	var _e4 = connect("mouse_exited", self, "_on_mouse_exited")


func setup(view, tooltip, player_index: int, outlined: bool) -> void:
	eps_view = view
	eps_tooltip = tooltip
	eps_player_index = player_index
	_outlined = outlined

	var line := HBoxContainer.new()
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_constant_override("separation", view.EPS_ROW_SEPARATION)
	add_child(line)

	_icon = TextureRect.new()
	_icon.expand = true
	_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_icon.rect_min_size = Vector2(view.EPS_ICON_SIZE, view.EPS_ICON_SIZE)
	_icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(_icon)

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	text_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	text_box.add_constant_override("separation", 0)
	_label = view.wrapping_label("", view.EPS_ROW_FONT_SIZE, Color(1, 1, 1), outlined)
	_note = view.wrapping_label("", view.EPS_NOTE_FONT_SIZE, view.EPS_GRAY, outlined)
	text_box.add_child(_label)
	text_box.add_child(_note)
	line.add_child(text_box)

	_value_box = HBoxContainer.new()
	_value_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_value_box.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_value_box.alignment = BoxContainer.ALIGN_END
	_value_box.add_constant_override("separation", 0)
	line.add_child(_value_box)


# Fills / updates the row in place (the page refreshes without rebuilding, so
# a focused row keeps its focus).
func set_row(row: Dictionary) -> void:
	eps_row = row
	_icon.texture = row.icon
	_icon.modulate = row.icon_modulate
	_icon.material = eps_view.outline_material(row.icon, row.get("icon_outline", Color(0, 0, 0, 0)), eps_view.EPS_ICON_SIZE)

	_label.text = row.label
	_note.text = row.note
	_note.visible = row.note != ""

	for child in _value_box.get_children():
		_value_box.remove_child(child)
		child.queue_free()
	if row.value_parts.empty():
		_value_box.add_child(eps_view.label(row.value, eps_view.EPS_ROW_FONT_SIZE, row.color, _outlined))
	else:
		# [text, color, small]: small parts are units (/attack, /s), bottom-aligned.
		for part in row.value_parts:
			var size: int = eps_view.EPS_NOTE_FONT_SIZE if part[2] else eps_view.EPS_ROW_FONT_SIZE
			var l: Label = eps_view.label(part[0], size, part[1], _outlined)
			l.size_flags_vertical = Control.SIZE_SHRINK_END
			_value_box.add_child(l)

	if eps_tooltip != null:
		eps_tooltip.row_changed(self)


# BBCode of the value, for the tooltip title line.
func value_bbcode() -> String:
	if eps_row.value_parts.empty():
		return eps_view.color_text(eps_row.value, eps_row.color)
	var text := ""
	for part in eps_row.value_parts:
		text += eps_view.color_text(part[0], part[1])
	return text


# --- Focus / hover ---------------------------------------------------------------

func _on_focus_entered() -> void:
	var player_index: int = FocusEmulatorSignal.get_player_index(self)
	# Co-op screens move a player's focus with the game's FocusEmulator; the
	# co-op pause menu may use Godot's own focus (player index -1 here).
	var via_emulator: bool = RunData.is_coop_run and player_index >= 0
	if player_index < 0:
		player_index = eps_player_index
	if eps_tooltip != null and eps_tooltip.row_focus_entered(self, player_index, via_emulator):
		return   # redirected to the first row
	var style: StyleBoxFlat = _base_style.duplicate()
	style.draw_center = true
	style.bg_color = Color(0.2, 0.2, 0.2, 0.6)
	style.set_border_width_all(2)
	if RunData.is_coop_run:
		CoopService.change_stylebox_for_player(style, player_index)
	add_stylebox_override("panel", style)
	# Deferred: the screen may still move the focus / relayout this frame.
	call_deferred("_scroll_into_view")


# Solo screens use Godot's own focus, and Tab Manager's tab ScrollContainer has
# no follow_focus: without this the d-pad moves the focus frame off screen while
# the page stays put. Same call the game's FocusEmulator makes in co-op
# (focus_emulator.gd › _ensure_control_visible), so both paths agree.
func _scroll_into_view() -> void:
	if not is_inside_tree() or not is_visible_in_tree() or not has_focus_frame():
		return
	var node = get_parent()
	while node != null:
		if node is ScrollContainer:
			node.ensure_control_visible(self)
			return
		node = node.get_parent()


# True while this row shows the focus frame (it still has the focus).
func has_focus_frame() -> bool:
	return get_stylebox("panel") != _base_style


func _on_focus_exited() -> void:
	add_stylebox_override("panel", _base_style)
	if eps_tooltip != null:
		eps_tooltip.row_focus_exited(self)


func _on_mouse_entered() -> void:
	if eps_tooltip != null:
		eps_tooltip.show_for(self, eps_player_index)


func _on_mouse_exited() -> void:
	if eps_tooltip != null:
		eps_tooltip.hide_for(self)
