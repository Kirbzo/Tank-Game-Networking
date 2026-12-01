extends Panel
## Shared presentation; callers supply local or host-confirmed player state.
const Powerups = preload("res://scripts/powerups.gd")
var identity: Label
var vitals: Label
var power_line: HBoxContainer
var power_label: Label
var icons: Dictionary = {}

func _ready() -> void:
	name = "PlayerHUD"
	size = Vector2(350, 88)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", StyleBoxEmpty.new())
	identity = make_label(Vector2(12, 4), 21)
	identity.size.x = 326
	identity.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	vitals = make_label(Vector2(12, 33), 16)
	power_line = HBoxContainer.new()
	power_line.position = Vector2(12, 57)
	power_line.add_theme_constant_override("separation", 8)
	power_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(power_line)
	power_label = make_label(Vector2.ZERO, 16)
	remove_child(power_label)
	power_line.add_child(power_label)
	for kind in Powerups.TYPES:
		var icon := TextureRect.new()
		icon.texture = Powerups.ICONS[kind]
		icon.custom_minimum_size = Vector2(24, 24)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		power_line.add_child(icon)
		icons[kind] = icon

func make_label(at: Vector2, font_size: int) -> Label:
	var label := Label.new()
	label.position = at
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", Color("#eef8ff"))
	label.add_theme_color_override("font_outline_color", Color("#102f3c"))
	label.add_theme_constant_override("outline_size", 2)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(label)
	return label

func update_player(player_name: String, _mode: String, values: Dictionary) -> void:
	identity.text = player_name
	var font := identity.get_theme_font("font")
	var font_size := 21
	while font_size > 16 and font.get_string_size(player_name, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x > identity.size.x:
		font_size -= 1
	identity.add_theme_font_size_override("font_size", font_size)
	identity.tooltip_text = identity.text
	vitals.text = "%d HEALTH     %d LIVES" % [values.get("health", 100), values.get("lives", 3)]
	var any_active := false
	for kind in icons:
		icons[kind].visible = float(values.get(kind, 0.0)) > 0.0
		any_active = any_active or icons[kind].visible
	power_label.text = "Power-up:" if any_active else "Power-up: None"

static func header_style() -> StyleBoxTexture:
	# Exact client card_style nine-patch margins and artwork.
	var style := StyleBoxTexture.new()
	style.texture = preload("res://assets/menu_panel.svg")
	style.texture_margin_left = 32
	style.texture_margin_right = 32
	style.texture_margin_top = 32
	style.texture_margin_bottom = 16
	return style
