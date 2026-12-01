extends RefCounted
## One-based cells transcribed from Spawning Logic for Tanks and Ice Blocks.jpeg.
const Grid = preload("res://tank_world.gd")

static func cells(destructions: int) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var stage := destructions % 3
	if stage == 0:
		for at in Grid.ice_centers():
			var offset: Vector2 = (at - Grid.GRID_ORIGIN) / Grid.CELL_SIZE
			result.append(Vector2i(roundi(offset.x) + 1, roundi(offset.y) + 1))
	elif stage == 1:
		add_rectangle(result, 11, 3, 4, 2)
		add_rectangle(result, 5, 4, 2, 4)
		add_rectangle(result, 17, 6, 2, 4)
		add_rectangle(result, 9, 9, 4, 2)
	elif stage == 2:
		add_rectangle(result, 5, 3, 4, 2)
		add_rectangle(result, 5, 5, 2, 1)
		add_rectangle(result, 9, 6, 6, 2)
		add_rectangle(result, 17, 8, 2, 1)
		add_rectangle(result, 15, 9, 4, 2)
	return result

static func add_rectangle(result: Array[Vector2i], column: int, row: int, width: int, height: int) -> void:
	for x in range(column, column + width):
		for y in range(row, row + height):
			result.append(Vector2i(x, y))

static func locations(destructions: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for cell in cells(destructions):
		result.append(Grid.cell_center(cell))
	return result
