extends Panel
## Solo's permanent panel art with two LAN roster columns; no match statistics.
var rows: HBoxContainer
var names: Array[Label] = []
var vitals: Array[Label] = []
var effects: Array[Label] = []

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
	rows.add_theme_constant_override("separation", 28)
	for slot in range(2):
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		column.mouse_filter = Control.MOUSE_FILTER_IGNORE
		column.add_theme_constant_override("separation", 0)
		rows.add_child(column)
		names.append(add_line(column, 16))
		vitals.append(add_line(column, 16))
		effects.append(add_line(column, 12))
	rows.hide()

func add_line(column: VBoxContainer, font_size: int) -> Label:
	var label := Label.new()
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#eef8ff"))
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	column.add_child(label)
	return label

func update_players(roster: Dictionary, state: Dictionary, playing: bool) -> void:
	rows.visible = playing
	var peers: Array = [1] if roster.has(1) else []
	for peer in roster:
		if peer != 1:
			peers.append(peer)
	for i in range(2):
		names[i].get_parent().visible = i < peers.size()
		if i >= peers.size():
			continue
		var peer: int = peers[i]
		var values: Dictionary = state.get(peer, {})
		names[i].text = str(roster[peer])
		vitals[i].text = "%d HEALTH     %d LIVES" % [int(values.get("health", 100)), int(values.get("lives", 3))]
		var timers: PackedStringArray = []
		for effect in [["heavy", "HEAVY"], ["shield", "SHIELD"], ["speed", "SPEED"], ["recovery", "HEALED"]]:
			var seconds := ceili(float(values.get(effect[0], 0.0)))
			if seconds > 0:
				timers.append("%s %ds" % [effect[1], seconds])
		effects[i].text = " / ".join(timers) if not timers.is_empty() else "No power-up"
