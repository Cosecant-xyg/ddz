extends RefCounted
## 外部余牌 = 全部牌 - 全桌已出 - 当前手牌。自己出牌时后两项一增一减，重连也无需回放。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const Cards = preload("res://scripts/core/cards.gd")

const RANK_ORDER: Array = [17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3]


static func render(grid: GridContainer, played_counts, decks: int, hand: Array = []) -> void:
	if grid == null:
		return
	var cells := build_cells(played_counts, decks, hand)
	for index in cells.size():
		var cell: Array = cells[index]
		var rank := Cards.rank_label(cell[0])
		var left: int = cell[3]
		if index >= grid.get_child_count():
			var box := VBoxContainer.new()
			box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			box.add_theme_constant_override("separation", 0)
			var label := UiTheme.make_label(rank, 12, UiTheme.TABLE_MUTED)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(label)
			var number := UiTheme.make_label("", 15, UiTheme.TABLE_TEXT)
			number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
			box.add_child(number)
			grid.add_child(box)
		var value := grid.get_child(index).get_child(1) as Label
		if value.text != str(left):
			value.text = str(left)
			value.tooltip_text = "%s：外面还剩 %d 张" % [rank, left]
			value.theme_type_variation = &"TableMutedLabel" if left == 0 else &"TableLabel"


static func build_cells(played_counts, decks: int, hand: Array = []) -> Array:
	var held := {}
	for card in hand:
		var rank := 0
		if typeof(card) == TYPE_DICTIONARY:
			if bool(card.get("hidden", false)) or not card.has("rank"):
				continue
			rank = int(card.get("rank", 0))
		elif card != null and "rank" in card:
			rank = int(card.rank)
		if rank > 0:
			held[rank] = int(held.get(rank, 0)) + 1
	var counts: Dictionary = played_counts if typeof(played_counts) == TYPE_DICTIONARY else {}
	var cells: Array = []
	for rank in RANK_ORDER:
		var total: int = decks if int(rank) >= 16 else decks * 4
		var played := int(counts.get(str(rank), counts.get(rank, 0)))
		var left: int = clampi(total - played - int(held.get(rank, 0)), 0, total)
		cells.append([int(rank), total, played, left])
	return cells
