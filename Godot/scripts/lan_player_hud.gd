extends Panel
## Rica-style roster entries with authoritative icons/timers in the solo frame.
const Powerups = preload("res://scripts/powerups.gd")
const EFFECTS := ["heavy", "shield", "speed"]
var rows: HBoxContainer
var names: Array[Label] = []
var vitals: Array[Label] = []
var effects: Array[Label] = []
var icons: Array[Dictionary] = []
var timer_labels: Array[Dictionary] = []
var peer_order: Array = []

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_left = 112
	offset_right = -112
	offset_top = 8
	offset_bottom = 86
	var style := StyleBoxTexture.new()
	style.texture = preload("res://assets/menu_panel.svg")
	style.texture_margin_left = 32
	style.texture_margin_right = 32
	style.texture_margin_top = 32
	style.texture_margin_bottom = 16
	add_theme_stylebox_override("panel", style)
	rows = HBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rows)
	rows.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	rows.offset_left = 24
	rows.offset_right = -24
	rows.offset_top = 7
	rows.offset_bottom = -7
	rows.add_theme_constant_override("separation", 16)
	for slot in range(4):
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		rows.add_child(column)
		names.append(add_line(column, 21))
		names[-1].resized.connect(fit_name.bind(names[-1]))
		vitals.append(add_line(column, 14))
		var power_line := HBoxContainer.new()
		power_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		power_line.add_theme_constant_override("separation", 6)
		column.add_child(power_line)
		var status := add_line(column, 14)
		status.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
		column.remove_child(status)
		power_line.add_child(status)
		effects.append(status)
		icons.append({})
		timer_labels.append({})
		for kind in EFFECTS:
			var pair := HBoxContainer.new()
			pair.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pair.add_theme_constant_override("separation", 2)
			power_line.add_child(pair)
			var icon := TextureRect.new()
			icon.texture = Powerups.ICONS[kind]
			icon.custom_minimum_size = Vector2(18, 18)
			icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			pair.add_child(icon)
			icons[slot][kind] = icon
			var timer := add_line(column, 12)
			timer.text_overrun_behavior = TextServer.OVERRUN_NO_TRIMMING
			column.remove_child(timer)
			pair.add_child(timer)
			timer_labels[slot][kind] = timer
	rows.hide()

func add_line(column: VBoxContainer, font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#eef8ff"))
	label.add_theme_color_override("font_outline_color", Color("#102f3c"))
	label.add_theme_constant_override("outline_size", 2)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(label)
	return label

func fit_name(label: Label) -> void:
	var font := label.get_theme_font("font")
	var font_size := 21
	while font_size > 16 and font.get_string_size(label.text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > label.size.x:
		font_size -= 1
	label.add_theme_font_size_override("font_size", font_size)

func update_players(roster: Dictionary, state: Dictionary, playing: bool) -> void:
	rows.visible = playing
	var peers: Array = [1] if roster.has(1) else []
	for peer in roster:
		if peer != 1:
			peers.append(peer)
	peer_order = peers
	for i in range(names.size()):
		names[i].get_parent().visible = i < peers.size()
		if i >= peers.size():
			continue
		var peer: int = peers[i]
		var values: Dictionary = state.get(peer, {})
		names[i].text = str(roster[peer])
		names[i].tooltip_text = names[i].text
		fit_name(names[i])
		vitals[i].text = "%d HEALTH     %d LIVES" % [int(values.get("health", 100)), int(values.get("lives", 3))]
		var eliminated := int(values.get("lives", 3)) <= 0
		var any_active := false
		for kind in EFFECTS:
			var seconds := ceili(float(values.get(kind, 0.0)))
			var active := seconds > 0 and not eliminated
			icons[i][kind].get_parent().visible = active
			icons[i][kind].visible = active
			timer_labels[i][kind].text = "%ds" % seconds if active else ""
			any_active = any_active or active
		effects[i].text = "Eliminated" if eliminated else "No power-up"
		effects[i].visible = not any_active
