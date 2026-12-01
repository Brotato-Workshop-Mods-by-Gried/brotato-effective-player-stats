extends Reference

# Draws the tab (data from effective_stats.gd › compute()) into the
# VBoxContainer Tab Manager hands to the tab, and builds the tooltips.
#
# Page layout (all inside one "EPSRoot" MarginContainer):
#   sections (title with a thin line, rows) · EPSTooltip node
# The right margin keeps the values clear of the page's scroll bar; the left
# margin leaves room for the cursed / meca backgrounds, which reach
# EPS_BG_OVERHANG px past the rows on both sides.
#
# Refresh updates the rows in place while the set of rows stays the same, so
# a row a gamepad player has focused keeps its focus. Only when rows appear /
# disappear is the page rebuilt, and the focus moves to the row at the same
# position. (Same approach as the Tab Manager design guidelines.)

const EPS_ROW_SCRIPT := "res://mods-unpacked/GriEd-EffectivePlayerStats/effective_stats_row.gd"
const EPS_TOOLTIP_SCRIPT := "res://mods-unpacked/GriEd-EffectivePlayerStats/effective_stats_tooltip.gd"
const EPS_FONT := "res://resources/fonts/actual/base/font_22.tres"

# Flavor backgrounds of cursed / meca weapons (the game's item borders).
const EPS_BG_TEXTURES := {
	curse = "res://items/global/curse_border.png",
	meca = "res://items/global/meca_border.png",
}
const EPS_BG_DARKEN := { curse = 0.55, meca = 0.5 }
const EPS_BG_OVERHANG := 6
const EPS_OUTLINE_SIZE := 2
const EPS_OUTLINE_COLOR := Color(0, 0, 0, 0.9)

const EPS_ROW_FONT_SIZE := 22
const EPS_NOTE_FONT_SIZE := 14
const EPS_TITLE_FONT_SIZE := 16
const EPS_TIP_FONT_SIZE := 16
const EPS_TIP_SMALL_FONT_SIZE := 14

const EPS_ICON_SIZE := 30
# Cursed enemy icons get the outline cursed enemies get in a wave: the game's
# outline shader (entity.gd › _set_outlines), width scaled to screen px.
const EPS_OUTLINE_SHADER := "res://resources/shaders/outline.gdshader"
const EPS_ICON_OUTLINE_PX := 1.5
const EPS_ROW_SEPARATION := 8
const EPS_SCROLLBAR_MIN_WIDTH := 12
const EPS_SCROLLBAR_GAP := 8

const EPS_TIP_WIDTH := 440      # max; narrower panels get a narrower tooltip
const EPS_TIP_VALUE_WIDTH := 170

const EPS_GRAY := Color(0.65, 0.65, 0.65)
const EPS_LINE_COLOR := Color(1, 1, 1, 0.15)
const EPS_TIP_BG := Color(0.06, 0.055, 0.05, 0.96)
const EPS_TIP_BORDER := Color(0.35, 0.33, 0.3)

# Per player: tooltip hidden with (Y) / (Triangle). Kept while the game runs.
var tooltip_hidden := [false, false, false, false]

var _row_script = null
var _tooltip_script = null
var _base_font: Font = null
var _fonts := {}
var _bg_textures := {}
var _outline_shader = null


func _init() -> void:
	_row_script = load(EPS_ROW_SCRIPT)
	_tooltip_script = load(EPS_TOOLTIP_SCRIPT)
	if ResourceLoader.exists(EPS_OUTLINE_SHADER):
		_outline_shader = load(EPS_OUTLINE_SHADER)
	if ResourceLoader.exists(EPS_FONT):
		_base_font = load(EPS_FONT)
	for kind in EPS_BG_TEXTURES:
		var path: String = EPS_BG_TEXTURES[kind]
		_bg_textures[kind] = load(path) if ResourceLoader.exists(path) else null


func fill(container: VBoxContainer, data: Dictionary, player_index: int) -> void:
	var layout := _layout_key(data)
	var root = container.get_node_or_null("EPSRoot")
	if root != null and root.get_meta("eps_layout") == layout:
		_update(root, data)
		return

	var focused_index := -1
	if root != null:
		focused_index = _focused_row_index(root, player_index)
	for child in container.get_children():
		# Hidden now, freed at the end of the frame: the FocusEmulator may still
		# reference a row until the deferred refocus below.
		child.name = "EPSOld"
		child.hide()
		child.queue_free()

	root = _build(container, data, player_index, layout)
	var page_tooltip = root.get_node("EPSTooltip")
	page_tooltip.attach(root)
	page_tooltip.page_visibility_changed(root)   # built while already visible
	var rows: Array = root.get_meta("eps_row_nodes")
	if focused_index >= 0 and not rows.empty():
		Utils.focus_player_control(rows[min(focused_index, rows.size() - 1)], player_index)


# --- Build / update ------------------------------------------------------------------

func _build(container: VBoxContainer, data: Dictionary, player_index: int, layout: String) -> Control:
	var root := MarginContainer.new()
	root.name = "EPSRoot"
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	root.add_constant_override("margin_right", _scrollbar_space(container))
	root.add_constant_override("margin_left", EPS_BG_OVERHANG)
	root.add_constant_override("margin_top", 0)
	root.add_constant_override("margin_bottom", 0)
	container.add_child(root)

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_constant_override("separation", 4)
	root.add_child(box)

	var tooltip = _tooltip_script.new()
	tooltip.eps_view = self
	tooltip.page_player_index = player_index
	root.add_child(tooltip)   # a Node, ignored by the container layout
	var _e = root.connect("visibility_changed", tooltip, "page_visibility_changed", [root])

	var items := []       # per section: [row nodes]
	var row_nodes := []   # all focusable rows, in page order
	var first := true
	for section in data.sections:
		if not first:
			box.add_child(_spacer(6))
		first = false
		var outlined: bool = section.background != ""
		var section_box := _section_box(box, section)
		section_box.add_child(_section_title(section.title_parts, outlined))
		var nodes := []
		for row in section.rows:
			var node = _row_script.new()
			node.setup(self, tooltip, player_index, outlined)
			section_box.add_child(node)
			node.set_row(row)
			nodes.append(node)
			row_nodes.append(node)
		items.append(nodes)

	tooltip.rows = row_nodes
	_link_rows(row_nodes)

	root.set_meta("eps_layout", layout)
	root.set_meta("eps_items", items)
	root.set_meta("eps_row_nodes", row_nodes)
	return root


func _update(root: Control, data: Dictionary) -> void:
	var items: Array = root.get_meta("eps_items")
	for s in data.sections.size():
		var section: Dictionary = data.sections[s]
		var nodes: Array = items[s]
		for r in section.rows.size():
			nodes[r].set_row(section.rows[r])


# Same sections and row labels = same nodes can be reused. Weapon sections
# carry their weapon, tier, flavor and copy count in the key.
func _layout_key(data: Dictionary) -> String:
	var parts := []
	for section in data.sections:
		parts.append(section.key)
		for row in section.rows:
			parts.append(row.label)
	return PoolStringArray(parts).join("|")


func _focused_row_index(root: Control, player_index: int) -> int:
	var emulator = Utils.get_focus_emulator(player_index)
	if emulator == null:
		return -1
	var focused = emulator.focused_control
	if focused == null or not is_instance_valid(focused):
		return -1
	var rows: Array = root.get_meta("eps_row_nodes")
	return rows.find(focused)


func _scrollbar_space(container: Control) -> int:
	var width := EPS_SCROLLBAR_MIN_WIDTH
	var scroll = container.get_parent()
	if scroll is ScrollContainer:
		var bar: VScrollBar = scroll.get_v_scrollbar()
		if bar != null:
			width = int(max(width, bar.get_combined_minimum_size().x))
	return width + EPS_SCROLLBAR_GAP


# Explicit up / down links between the rows: holding the d-pad walks row by
# row instead of the game's geometric search. Leaving the list is left to the
# screen (no top link on the first row, no bottom link on the last row).
func _link_rows(rows: Array) -> void:
	for i in rows.size():
		var row: Control = rows[i]
		if i > 0:
			row.focus_neighbour_top = row.get_path_to(rows[i - 1])
		if i < rows.size() - 1:
			row.focus_neighbour_bottom = row.get_path_to(rows[i + 1])


# Plain section: a VBox. Cursed / meca section: a PanelContainer whose first
# child draws the flavor texture (covering, darkened) behind the VBox.
func _section_box(parent: VBoxContainer, section: Dictionary) -> VBoxContainer:
	var content := VBoxContainer.new()
	content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	content.add_constant_override("separation", 4)
	var texture = _bg_textures.get(section.background) if section.background != "" else null
	if texture == null:
		parent.add_child(content)
		return content

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_stylebox_override("panel", StyleBoxEmpty.new())
	var bg := EPSSectionBackground.new()
	bg.texture = texture
	bg.darken = EPS_BG_DARKEN.get(section.background, 0.5)
	bg.overhang = EPS_BG_OVERHANG
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(bg)
	panel.add_child(content)
	parent.add_child(panel)
	return content


# Draws the texture scaled to cover the section (aspect kept, centered), with a
# dark overlay. Reaches `overhang` px past the section left and right, so the
# rows stay exactly where they are in plain sections.
class EPSSectionBackground extends Control:
	var texture: Texture = null
	var darken := 0.5
	var overhang := 6

	func _init() -> void:
		var _e = connect("resized", self, "update")

	func _draw() -> void:
		if texture == null:
			return
		var rect := Rect2(-overhang, -2, rect_size.x + 2 * overhang, rect_size.y + 4)
		var tex_size: Vector2 = texture.get_size()
		if tex_size.x <= 0 or tex_size.y <= 0 or rect.size.x <= 0 or rect.size.y <= 0:
			return
		var scale: float = max(rect.size.x / tex_size.x, rect.size.y / tex_size.y)
		var src_size: Vector2 = rect.size / scale
		var src := Rect2((tex_size - src_size) / 2.0, src_size)
		draw_texture_rect_region(texture, rect, src)
		draw_rect(rect, Color(0, 0, 0, darken))


func _section_title(parts: Array, outlined: bool) -> Control:
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_constant_override("separation", 2)
	var text := ""
	for part in parts:
		text += color_text(part[0], part[1])
	# RichTextLabel: wraps inside the panel and mixes the tier color in.
	box.add_child(_rich(text, EPS_TITLE_FONT_SIZE, 0, outlined))
	box.add_child(_line())
	return box


# --- Tooltip --------------------------------------------------------------------------

func make_tooltip(title: String, value_bbcode: String, tip: Dictionary, width: int) -> Control:
	var value_width: int = int(min(EPS_TIP_VALUE_WIDTH, width * 0.45))

	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var style := StyleBoxFlat.new()
	style.bg_color = EPS_TIP_BG
	style.border_color = EPS_TIP_BORDER
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 10
	style.content_margin_bottom = 10
	panel.add_stylebox_override("panel", style)
	var inner: int = width - 28   # minus the content margins

	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_constant_override("separation", 4)
	box.rect_min_size.x = inner
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.mouse_filter = Control.MOUSE_FILTER_IGNORE
	head.add_child(wrapping_label(title, EPS_ROW_FONT_SIZE, Color(1, 1, 1)))
	head.add_child(_rich("[right]%s[/right]" % value_bbcode, EPS_ROW_FONT_SIZE, value_width))
	box.add_child(head)

	if tip.formula != "":
		box.add_child(_rich(color_text(tip.formula, EPS_GRAY), EPS_TIP_FONT_SIZE, inner))
	if tip.numbers != "":
		box.add_child(_rich(tip.numbers, EPS_TIP_FONT_SIZE, inner))

	if not tip.lines.empty():
		box.add_child(_line())
		for text in tip.lines:
			box.add_child(_rich("· " + text, EPS_TIP_SMALL_FONT_SIZE, inner))
	return panel


# --- Widgets (also used by effective_stats_row.gd) -----------------------------------------

func label(text: String, size: int, color: Color, outlined: bool = false) -> Label:
	var l := Label.new()
	# Our texts are not translation keys: without this the game's translation
	# may turn e.g. "MATERIALS" into "Materials".
	l.set_message_translation(false)
	l.text = text
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_color_override("font_color", color)
	var f := eps_font(size, outlined)
	if f != null:
		l.add_font_override("font", f)
	return l


# Label that wraps inside the panel width (a plain Label is never narrower
# than its text and would widen the page).
func wrapping_label(text: String, size: int, color: Color, outlined: bool = false) -> Label:
	var l := label(text, size, color, outlined)
	l.autowrap = true
	l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return l


# Outline material for an icon (null = none), like entity.gd › _set_outlines.
func outline_material(texture, color: Color, display_size: int):
	if _outline_shader == null or texture == null or color.a <= 0.0:
		return null
	var tex_size: Vector2 = texture.get_size()
	var material := ShaderMaterial.new()
	material.shader = _outline_shader
	material.set_shader_param("texture_size", tex_size)
	material.set_shader_param("width", EPS_ICON_OUTLINE_PX * max(tex_size.x, tex_size.y) / float(display_size))
	material.set_shader_param("alpha", 1.0)
	material.set_shader_param("desaturation", 0.0)
	material.set_shader_param("outline_color_0", color)
	return material


func color_text(text: String, color: Color) -> String:
	return "[color=#%s]%s[/color]" % [color.to_html(false), text]


func _rich(bbcode: String, size: int, width: int, outlined: bool = false) -> RichTextLabel:
	var r := RichTextLabel.new()
	r.set_message_translation(false)
	r.bbcode_enabled = true
	r.fit_content_height = true
	r.scroll_active = false
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	r.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if width > 0:
		# A fixed width up front, so the text wraps (and the height is right)
		# before the tooltip sizes itself.
		r.rect_min_size.x = width
		r.rect_size.x = width
	var f := eps_font(size, outlined)
	if f != null:
		r.add_font_override("normal_font", f)
		r.add_font_override("bold_font", f)
	r.bbcode_text = bbcode
	return r


func _line() -> Control:
	var rect := ColorRect.new()
	rect.color = EPS_LINE_COLOR
	rect.rect_min_size = Vector2(0, 1)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rect


func _spacer(height: int) -> Control:
	var c := Control.new()
	c.rect_min_size = Vector2(0, height)
	c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return c


# The game font at `size`; `outlined` adds a dark outline (text on the
# cursed / meca backgrounds).
func eps_font(size: int, outlined: bool = false) -> Font:
	if _base_font == null:
		return null
	var key: String = "%d%s" % [size, "o" if outlined else ""]
	if _fonts.has(key):
		return _fonts[key]
	var f = _base_font
	if _base_font is DynamicFont and (_base_font.size != size or outlined):
		f = _base_font.duplicate()
		f.size = size
		if outlined:
			f.outline_size = EPS_OUTLINE_SIZE
			f.outline_color = EPS_OUTLINE_COLOR
	_fonts[key] = f
	return f
