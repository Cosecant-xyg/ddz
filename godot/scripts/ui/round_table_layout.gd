extends RefCounted
## 圆桌纯布局计算：只处理尺寸、半径、席位位置与椭圆采样，不依赖场景节点。


static func calculate(table_size: Vector2, total: int, viewer_seat: int = -1) -> Dictionary:
	if total <= 0:
		return {
			"center": Vector2.ZERO,
			"radius": Vector2.ZERO,
			"cardSize": Vector2.ZERO,
			"feltSize": Vector2.ZERO,
			"seatPositions": [],
			"seatAngles": [],
			"ringIndices": [],
		}
	var card_size := seat_card_size(total)
	# 牌桌优先铺满中央可用区域；再用席位尺寸限制半径，避免卡片被裁切。
	var max_rx := maxf(72.0, table_size.x * 0.5 - card_size.x * 0.5 - 12.0)
	var max_ry := maxf(62.0, table_size.y * 0.5 - card_size.y * 0.5 - 10.0)
	# 0.48 在常规窗口下会命中 max_rx/max_ry，同时保留极窄窗口的缩放余量。
	var radius := Vector2(
		clampf(table_size.x * 0.48, minf(120.0, max_rx), max_rx),
		clampf(table_size.y * 0.48, minf(85.0, max_ry), max_ry)
	)
	var center := table_size * 0.5
	var seat_positions: Array = []
	var seat_angles: Array = []
	var ring_indices: Array = []
	for seat in total:
		var order_index := seat
		if viewer_seat >= 0:
			order_index = posmod(seat - viewer_seat, total)
		var angle := PI * 0.5 + TAU * float(order_index) / float(total)
		seat_positions.append(center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y))
		seat_angles.append(angle)
		ring_indices.append(order_index)
	var felt_size := Vector2(
		clampf(radius.x * 1.12, 230.0, 420.0),
		clampf(radius.y * 1.18, 112.0, 176.0)
	)
	return {
		"center": center,
		"radius": radius,
		"cardSize": card_size,
		"feltSize": felt_size,
		"seatPositions": seat_positions,
		"seatAngles": seat_angles,
		"ringIndices": ring_indices,
	}


static func seat_card_size(total: int) -> Vector2:
	if total <= 4:
		return Vector2(148, 78)
	if total <= 6:
		return Vector2(136, 72)
	if total <= 8:
		return Vector2(126, 66)
	if total <= 10:
		return Vector2(116, 62)
	return Vector2(104, 58)


static func ellipse_points(
	center: Vector2,
	radius_x: float,
	radius_y: float,
	segments: int = 96
) -> PackedVector2Array:
	var points := PackedVector2Array()
	if segments <= 0:
		return points
	for index in segments:
		var angle := TAU * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * radius_x, sin(angle) * radius_y))
	return points