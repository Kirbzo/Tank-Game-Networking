extends RefCounted
## Diagram coordinates are (column, row), one-based. Original world art is retained.
static func tile(column: int, row: int) -> Vector2:
	return Vector2(136 + (column - 1) * 48, 172 + (row - 1) * 40)

static func spawns(count: int) -> Array[Vector2]:
	if count <= 2:
		return [tile(3, 6), tile(20, 6)]
	if count == 3:
		return [tile(9, 2), tile(4, 10), tile(17, 12)]
	return [tile(9, 2), tile(20, 6), tile(4, 9), tile(13, 11)]

static func respawn_tiles(destructions: int) -> Array[Vector2]:
	var cells: Array[Vector2] = []
	var rectangles: Array
	if destructions == 1:
		rectangles = [Rect2i(5, 4, 2, 4), Rect2i(11, 3, 4, 2), Rect2i(9, 9, 4, 2), Rect2i(17, 6, 2, 4)]
	elif destructions == 2:
		rectangles = [Rect2i(5, 3, 4, 2), Rect2i(5, 5, 2, 1), Rect2i(9, 6, 6, 2), Rect2i(17, 8, 2, 1), Rect2i(15, 9, 4, 2)]
	else:
		return cells
	for rect in rectangles:
		for column in range(rect.position.x, rect.end.x):
			for row in range(rect.position.y, rect.end.y):
				cells.append(tile(column, row))
	return cells
