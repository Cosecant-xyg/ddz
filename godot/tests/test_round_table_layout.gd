extends RefCounted
## 牌桌布局纯计算测试：覆盖人数分档、U 形席位路径、视角旋转和边界。

const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")
const SeatPanelFactory = preload("res://scripts/ui/seat_panel_factory.gd")


static func title() -> String:
	return "牌桌 U 形布局"


static func run(t) -> bool:
	_card_sizes(t)
	_compact_seat_content(t)
	_viewer_at_bottom(t)
	_u_shape_order(t)
	_seat_bounds(t)
	_no_seat_overlap(t)
	_felt_size_range(t)
	_insets_and_spacing(t)
	_shape_points(t)
	_empty_table(t)
	return true


static func _compact_seat_content(t) -> void:
	var panel := SeatPanelFactory.occupied(
		{"seat": 0, "name": "Player One", "cardCount": 26, "score": 1250, "isLandlord": true},
		0,
		null,
		false,
		false,
		"playing",
		true,
		1,
		[],
		false,
		Callable(),
		Callable()
	)
	var avatar: Control = panel.get_meta("avatar")
	var badge: Control = panel.get_meta("landlord_badge")
	var score_label: Label = panel.get_meta("score_label")
	t.eq(avatar.custom_minimum_size, Vector2(30, 30), "9 人以上席位头像缩小")
	t.eq(badge.custom_minimum_size, Vector2(16, 16), "9 人以上地主标记缩小")
	t.ok(not score_label.text.contains("\n"), "9 人以上积分使用单行文本")
	var info: VBoxContainer = panel.get_child(0).get_child(1)
	var stats: HBoxContainer = info.get_child(1)
	t.eq(stats.get_child_count(), 1, "紧凑席位合并身份和剩余牌数以节省宽度")
	panel.free()


static func _card_sizes(t) -> void:
	t.eq(RoundTableLayout.seat_card_size(3), Vector2(154, 88), "3~12 人统一席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(5), Vector2(154, 88), "5~6 人统一席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(8), Vector2(154, 88), "7~8 人统一席位尺寸")
	t.eq(RoundTableLayout.seat_card_size(10), Vector2(148, 76), "9~10 人使用矮型席位卡")
	t.eq(RoundTableLayout.seat_card_size(12), Vector2(148, 76), "12 人使用矮型席位卡")
	var layout := RoundTableLayout.calculate(Vector2(1600, 900), 12, 0)
	var positions: Array = layout["seatPositions"]
	var top_count := 0
	var left_count := 0
	var right_count := 0
	for index in range(1, positions.size()):
		var position: Vector2 = positions[index]
		if is_equal_approx(position.x, positions[1].x):
			left_count += 1
		elif is_equal_approx(position.x, positions[11].x):
			right_count += 1
		else:
			top_count += 1
	t.eq(top_count, 5, "12 人桌顶部有五个席位")
	t.eq(left_count, 3, "12 人桌左侧有三个席位")
	t.eq(right_count, 3, "12 人桌右侧有三个席位")


static func _viewer_at_bottom(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(1280, 720), 6, 2)
	var positions: Array = layout["seatPositions"]
	var center: Vector2 = layout["center"]
	var viewer_position: Vector2 = positions[2]
	t.eq(layout["ringIndices"][2], 0, "本家席位环序号为零")
	t.ok(viewer_position.x > center.x - 0.01 and viewer_position.x < center.x + 0.01,
		"本家位于牌桌底部中央")
	t.ok(viewer_position.y > center.y, "本家在牌桌中心下方")


static func _u_shape_order(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(1280, 720), 5, 1)
	var positions: Array = layout["seatPositions"]
	var center: Vector2 = layout["center"]
	t.eq(layout["ringIndices"], [4, 0, 1, 2, 3], "本家视角按座位顺序旋转")
	var next_left: Vector2 = positions[2]
	var top_seat: Vector2 = positions[3]
	var next_right: Vector2 = positions[4]
	t.ok(next_left.x < center.x and next_left.y < positions[1].y, "下家位于 U 形左侧且高于本家")
	t.ok(top_seat.y < center.y and top_seat.y < next_left.y, "顶部席位位于 U 形上方")
	t.ok(next_right.x > center.x and next_right.y < positions[1].y, "后续席位位于 U 形右侧且高于本家")


static func _seat_bounds(t) -> void:
	for table_size in [Vector2(220, 140), Vector2(1280, 720), Vector2(1920, 1080)]:
		for total in [3, 6, 9, 12]:
			var layout := RoundTableLayout.calculate(table_size, total, 0)
			var card: Vector2 = layout["cardSize"]
			var half := card * 0.5
			var frame: Rect2 = layout["tableFrame"]
			t.ok(frame.size.x >= 0.0 and frame.size.y >= 0.0, "桌面边框尺寸有效")
			for position in layout["seatPositions"]:
				var point: Vector2 = position
				t.ok(point.x >= half.x - 0.01 and point.x <= table_size.x - half.x + 0.01,
					"席位水平方向留在牌桌内")
				t.ok(point.y >= half.y - 0.01 and point.y <= table_size.y - half.y + 0.01,
					"席位垂直方向留在牌桌内")


static func _no_seat_overlap(t) -> void:
	for table_size in [Vector2(640, 480), Vector2(800, 600), Vector2(1024, 640), Vector2(1280, 720), Vector2(1600, 900)]:
		for total in range(3, 13):
			for viewer_seat in [-1, 0, total / 2, total - 1]:
				var layout := RoundTableLayout.calculate(table_size, total, viewer_seat)
				var card: Vector2 = layout["cardSize"]
				var half := card * 0.5
				var rectangles: Array[Rect2] = []
				for position in layout["seatPositions"]:
					rectangles.append(Rect2(position - half, card))
				for first in rectangles.size():
					for second in range(first + 1, rectangles.size()):
						t.ok(not rectangles[first].intersects(rectangles[second]),
							"%d 人 %s 查看者 %d 席位卡片不重叠" % [total, str(table_size), viewer_seat])


static func _felt_size_range(t) -> void:
	var normal := RoundTableLayout.calculate(Vector2(1280, 720), 6, 0)
	var normal_felt: Vector2 = normal["feltSize"]
	t.ok(normal_felt.x >= 230.0 and normal_felt.x <= 420.0, "公共区宽度保持在紧凑范围")
	t.ok(normal_felt.y >= 112.0 and normal_felt.y <= 176.0, "公共区高度保持在紧凑范围")

	var tiny := RoundTableLayout.calculate(Vector2(100, 100), 12, 0)
	t.eq(tiny["feltSize"], Vector2(230, 112), "极窄窗口公共区使用最小尺寸")


static func _insets_and_spacing(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(1280, 600), 12, 0, 42, 340)
	var seats: Array = layout["seatPositions"]
	var card: Vector2 = layout["cardSize"]
	var center: Vector2 = layout["center"]
	t.ok(center.x < 640.0 and is_equal_approx(seats[0].x, center.x), "侧栏展开后本家仍居可用区域中央")
	for index in range(1, 6):
		var mirror := Vector2(2.0 * center.x - seats[index].x, seats[index].y)
		t.ok(mirror.is_equal_approx(seats[12 - index]), "12 人桌席位对称")
	for index in range(4, 8):
		t.ok(is_equal_approx(seats[index].y, seats[index + 1].y), "12 人桌保留顶部横排")
		t.ok(seats[index + 1].x - seats[index].x >= card.x + 11.99, "顶排席位保留间隙")


static func _shape_points(t) -> void:
	var u_points := RoundTableLayout.u_shape_points(Rect2(10, 20, 100, 80), 15, 4)
	t.ok(u_points.size() > 4, "U 形路径生成圆角采样点")
	t.eq(u_points[0], Vector2(10, 100), "U 形路径从左侧底部开始")
	t.eq(u_points[u_points.size() - 1], Vector2(110, 100), "U 形路径在右侧底部结束")
	var round_points := RoundTableLayout.rounded_rect_points(Rect2(0, 0, 100, 60), 10, 2)
	t.eq(round_points.size(), 12, "圆角矩形按四角采样")
	var line := PackedVector2Array([Vector2(0, 0), Vector2(10, 0)])
	t.eq(RoundTableLayout.point_on_polyline(line, 0.5), Vector2(5, 0), "折线采样中点正确")


static func _empty_table(t) -> void:
	var layout := RoundTableLayout.calculate(Vector2(800, 600), 0, 0)
	t.eq(layout["seatPositions"], [], "空桌不生成席位")
	t.eq(layout["cardSize"], Vector2.ZERO, "空桌无席位尺寸")
