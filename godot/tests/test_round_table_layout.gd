extends RefCounted
## 圆桌布局纯计算测试：覆盖人数分档、视角旋转、半径限制和椭圆采样。

const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")


static func title() -> String:
	return "圆桌布局"


static func run(t) -> bool:
	_card_sizes(t)
	_viewer_at_bottom(t)
	_clockwise_order(t)
	_radius_limits(t)
	_felt_size_range(t)
	_ellipse_points(t)
	_empty_table(t)
	return true


static func _card_sizes(t) -> void:
	t.eq(RoundTableLayout.seat_card_size(3), Vector2(148, 78), "3~4 人席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(5), Vector2(136, 72), "5~6 人席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(8), Vector2(126, 66), "7~8 人席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(10), Vector2(116, 62), "9~10 人席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(12), Vector2(104, 58), "12 人席位尺寸")


static func _viewer_at_bottom(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(1280, 720), 6, 2)
	var positions: Array = layout["seatPositions"]
	var center: Vector2 = layout["center"]
	var viewer_position: Vector2 = positions[2]
	t.eq(layout["ringIndices"][2], 0, "本家席位环序号为零")
	t.ok(viewer_position.x > center.x - 0.01 and viewer_position.x < center.x + 0.01,
		"本家位于圆桌底部中央")
	t.ok(viewer_position.y > center.y, "本家在圆心下方")


static func _clockwise_order(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(1280, 720), 5, 1)
	var positions: Array = layout["seatPositions"]
	var center: Vector2 = layout["center"]
	var first: Vector2 = positions[2]
	var second: Vector2 = positions[3]
	t.eq(layout["ringIndices"], [4, 0, 1, 2, 3], "本家视角按座位顺序旋转")
	t.ok(first.x < center.x and second.x < center.x and second.y < first.y,
		"后续席位沿圆桌顺时针排列")


static func _radius_limits(t) -> void:
	var small := RoundTableLayout.calculate(Vector2(220, 140), 12, 0)
	var small_radius: Vector2 = small["radius"]
	var small_card: Vector2 = small["cardSize"]
	t.ok(small_radius.x >= 72.0, "极窄窗口横向半径保留最小值")
	t.ok(small_radius.y >= 62.0, "极窄窗口纵向半径保留最小值")
	t.ok(small_radius.x <= small_card.x, "极窄窗口半径仍受席位宽度约束")

	var large := RoundTableLayout.calculate(Vector2(1920, 1080), 12, 0)
	var large_radius: Vector2 = large["radius"]
	var large_card: Vector2 = large["cardSize"]
	t.near(large_radius.x, 1920.0 * 0.5 - large_card.x * 0.5 - 12.0, "大窗口横向半径命中可用上限")
	t.ok(large_radius.x <= 1920.0 * 0.5 - large_card.x * 0.5 - 12.0 + 0.01,
		"大窗口横向半径避开席位卡片")
	t.ok(large_radius.y <= 1080.0 * 0.5 - large_card.y * 0.5 - 10.0 + 0.01,
		"大窗口纵向半径避开席位卡片")


static func _felt_size_range(t) -> void:
	var normal := RoundTableLayout.calculate(Vector2(1280, 720), 6, 0)
	var normal_felt: Vector2 = normal["feltSize"]
	t.ok(normal_felt.x >= 230.0 and normal_felt.x <= 420.0, "公共区宽度保持在紧凑范围")
	t.ok(normal_felt.y >= 112.0 and normal_felt.y <= 176.0, "公共区高度保持在紧凑范围")

	var tiny := RoundTableLayout.calculate(Vector2(100, 100), 12, 0)
	t.eq(tiny["feltSize"], Vector2(230, 112), "极窄窗口公共区使用最小尺寸")


static func _ellipse_points(t) -> void:
	var points := RoundTableLayout.ellipse_points(Vector2(10, 20), 30, 15, 4)
	t.eq(points.size(), 4, "椭圆按指定段数采样")
	t.eq(points[0], Vector2(40, 20), "椭圆零点位于右侧")
	t.eq(points[1], Vector2(10, 35), "椭圆四分之一处位于下方")
	t.eq(RoundTableLayout.ellipse_points(Vector2.ZERO, 1, 1, 0).size(), 0,
		"零段数不生成点")


static func _empty_table(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(800, 600), 0, 0)
	t.eq(layout["seatPositions"], [], "空桌不生成席位")
	t.eq(layout["cardSize"], Vector2.ZERO, "空桌无席位尺寸")