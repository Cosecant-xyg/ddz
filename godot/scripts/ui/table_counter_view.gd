extends RefCounted
## 记牌器视图：按牌副数计算每个点数的已出/剩余数量，并构建紧凑网格。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const Cards = preload("res://scripts/core/cards.gd")

const RANK_ORDER: Array = [17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3]


static func render(grid: GridContainer, played_counts, decks: int) -> void:
	if grid == null:
		return
	var cells := build_cells(played_counts, decks)
	if cells.size() == grid.get_child_count() and grid.get_meta("key", 0) == str(cells):
		return
	grid.set_meta("key", str(cells))
	for child in grid.get_children():
		child.queue_free()
	for cell in cells:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		var total: int = cell[1]
		var played: int = cell[2]
		var left: int = cell[3]
		var color: Color = UiTheme.ACCENT_2 if left == 0 else UiTheme.TEXT
		var rank_label := UiTheme.make_label(Cards.rank_label(cell[0]), 12, UiTheme.MUTED)
		box.add_child(rank_label)
		var value := UiTheme.make_label("%d /\n%d" % [played, left], 12, color)
		value.tooltip_text = "%s：已出 %d 张，剩余 %d 张" % [
			Cards.rank_label(cell[0]),
			played,
			left,
		]
		box.add_child(value)
		grid.add_child(box)


static func build_cells(played_counts, decks: int) -> Array:
	var counts: Dictionary = played_counts if typeof(played_counts) == TYPE_DICTIONARY else {}
	var cells: Array = []
	for rank in RANK_ORDER:
		var total: int = decks if int(rank) >= 16 else decks * 4
		var played := int(counts.get(str(rank), counts.get(rank, 0)))
		var left: int = maxi(0, total - played)
		cells.append([int(rank), total, played, left])
	return cells