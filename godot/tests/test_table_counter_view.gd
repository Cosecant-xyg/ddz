extends RefCounted
## 记牌器纯计算测试：覆盖点数顺序、副数总量、已出/剩余和 JSON 键。

const TableCounterView = preload("res://scripts/ui/table_counter_view.gd")


static func title() -> String:
	return "记牌器视图"


static func run(t) -> bool:
	_rank_order_and_totals(t)
	_played_and_remaining(t)
	_json_string_keys(t)
	_invalid_counts(t)
	var before := TableCounterView.build_cells({}, 1, [{ "rank": 3 }, { "rank": 3 }, { "rank": 17 }])
	t.eq(before[14][3], 2, "扣除本家两张 3")
	t.eq(before[0][3], 0, "大王在本家时外面没有大王")
	var own := TableCounterView.build_cells({ 3: 1 }, 1, [{ "rank": 3 }, { "rank": 17 }])
	t.eq(own[14][3], before[14][3], "自己出牌不重复扣减")
	var other := TableCounterView.build_cells({ "3": 3 }, 1, [{ "rank": 3 }, { "rank": 17 }])
	t.eq(other[14][3], 0, "他人出一对 3 后外面归零")
	return true


static func _rank_order_and_totals(t) -> void:
	var cells := TableCounterView.build_cells({}, 1)
	t.eq(cells.size(), 15, "记牌器包含 15 个点数")
	t.eq(cells[0][0], 17, "首项为大王")
	t.eq(cells[1][0], 16, "次项为小王")
	t.eq(cells[14][0], 3, "末项为 3")
	for index in [0, 1]:
		t.eq(cells[index][1], 1, "单副牌王总数为 1")
		t.eq(cells[index][3], 1, "单副牌王初始剩余为 1")
	for cell in cells.slice(2):
		t.eq(cell[1], 4, "单副牌普通点数总数为 4")
		t.eq(cell[3], 4, "单副牌普通点数初始剩余为 4")

	var double_cells := TableCounterView.build_cells({}, 2)
	t.eq(double_cells[0][1], 2, "双副牌大王总数为 2")
	t.eq(double_cells[1][1], 2, "双副牌小王总数为 2")
	t.eq(double_cells[2][1], 8, "双副牌普通点数总数为 8")


static func _played_and_remaining(t) -> void:
	var cells := TableCounterView.build_cells({ "17": 1, "12": 3, "3": 2 }, 1)
	t.eq(cells[0][2], 1, "已出大王数量读取正确")
	t.eq(cells[0][3], 0, "大王全部出完后剩余为零")
	t.eq(cells[5][2], 3, "已出 Q 数量读取正确")
	t.eq(cells[5][3], 1, "Q 剩余数量计算正确")
	t.eq(cells[14][2], 2, "已出 3 数量读取正确")
	t.eq(cells[14][3], 2, "3 剩余数量计算正确")


static func _json_string_keys(t) -> void:
	var json = JSON.parse_string('{"playedCounts":{"13":2,"16":1}}')
	var cells := TableCounterView.build_cells(json["playedCounts"], 1)
	t.eq(cells[4][2], 2, "JSON 字符串键 K 能正确读取")
	t.eq(cells[4][3], 2, "JSON 字符串键 K 的剩余数量正确")
	t.eq(cells[1][2], 1, "JSON 字符串键小王能正确读取")


static func _invalid_counts(t) -> void:
	var cells := TableCounterView.build_cells({ 3: 99, 4: 0 }, 1)
	t.eq(cells[14][3], 0, "已出超过总数时剩余不小于零")
	t.eq(cells[13][3], 4, "未出点数保持完整剩余数量")
	var fallback := TableCounterView.build_cells(null, 1)
	t.eq(fallback.size(), 15, "空计数仍生成完整记牌器")
