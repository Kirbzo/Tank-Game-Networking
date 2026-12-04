extends RefCounted

const TYPES := ["heavy", "shield", "speed"]
const DURATION := 30.0
const SHIELD_DURATION := 10.0
const HEAVY_SHIELD_PENALTY := 2.0
const SPEED_MULTIPLIER := 1.5
const BLAST_RADIUS := 58.0
const ICONS := {
	"heavy": preload("res://assets/powerup_heavy.svg"),
	"shield": preload("res://assets/powerup_shield_green.svg"),
	"speed": preload("res://assets/powerup_speed.svg"),
}
const COLORS := {
	"heavy": Color("#ffae45"), "shield": Color("#62ff70"),
	"speed": Color("#9aff7a"),
}

# Preserve the former fourth (health) reward slot as an empty opportunity.
static func reward_for_slot(slot: int) -> String:
	return TYPES[posmod(slot, 4)] if posmod(slot, 4) < TYPES.size() else ""

static func random_reward() -> String:
	return reward_for_slot(randi_range(0, 3))
