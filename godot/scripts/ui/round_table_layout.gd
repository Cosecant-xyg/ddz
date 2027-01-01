extends RefCounted
## 牌桌纯布局计算：圆角矩形 U 形席位排列、背景框与公共区尺寸，不依赖场景节点。

const SIDE_ANCHOR_RATIO := 0.76
const SEAT_GAP := 12.0
const MIN_SEAT_SCALE := 0.20
## 折叠后的左右侧栏各占 34px，再留 8px 间距，避免最外侧席位卡被侧栏盖住。
const COLLAPSED_RAIL_INSET := 42.0


static func calculate(
	table_size: Vector2,
	total: int,
	viewer_seat: int = -1,
	left_inset: float = COLLAPSED_RAIL_INSET,
	right_inset: float = COLLAPSED_RAIL_INSET,
	experimental: bool = true
) -> Dictionary:
	if total <= 0:
		return {
			"center": Vector2.ZERO,
			"radius": Vector2.ZERO,
			"cardSize": Vector2.ZERO,
			"feltSize": Vector2.ZERO,
			"seatPositions": [],
			"seatAngles": [],
			"ringIndices": [],
			"tableFrame": Rect2(),
			"uPath": PackedVector2Array(),
		}
	var edge_padding := minf(table_size.x * 0.035, 42.0) if experimental else 0.0
	var safe_left_inset := minf(table_size.x * 0.4, maxf(0.0, left_inset) + edge_padding)
	var safe_right_inset := minf(table_size.x * 0.4, maxf(0.0, right_inset) + edge_padding)
	var card_size := seat_card_size_for_table(table_size, total, safe_left_inset, safe_right_inset)
	var half_card := card_size * 0.5
	var center_x := (safe_left_inset + table_size.x - safe_right_inset) * 0.5
	var others := total - int(viewer_seat >= 0)
	var side_count := _side_seat_count(others)
	var top_count := others - side_count * 2
	var minimum_span := card_size.x * float(top_count + 1) + SEAT_GAP * float(top_count + 1)
	var space := maxf(0.0, table_size.x - safe_left_inset - safe_right_inset - card_size.x)
	var preferred_span := table_size.x * (0.54 if total <= 4 else 0.71)
	var span := minf(space, maxf(minimum_span, preferred_span)) if experimental else space
	var left := center_x - span * 0.5
	var right := center_x + span * 0.5
	var top := minf(table_size.y * 0.5, half_card.y + (minf(20.0, table_size.y * 0.038) if experimental else 6.0))
	var bottom := maxf(top, table_size.y - half_card.y - (9.0 if experimental else 6.0))
	var center := Vector2(center_x, table_size.y * (0.55 if experimental and total <= 4 else 0.5))
	# 多人桌保留左右侧列与顶部横排，宽屏下限制两翼张开的距离。
	var side_bottom := lerpf(top, bottom, SIDE_ANCHOR_RATIO if experimental else 0.68)
	var gap := SEAT_GAP if experimental else 8.0
	var u_rect := Rect2(left, top, maxf(0.0, right - left), maxf(0.0, side_bottom - top))
	var corner := minf(minf(card_size.x * 0.38, u_rect.size.x * 0.24), maxf(8.0, u_rect.size.y * 0.45))
	var u_path := u_shape_points(u_rect, corner, 6)
	if viewer_seat >= 0 and total > 2 and u_path.size() > 1:
		# 本家固定在下方时，路径让出最右端底部位置，侧边席位严格落在左右两侧。
		u_path = _trimmed_u_path(u_rect, corner, 0.08)
	var bottom_center := Vector2(center.x, bottom)
	var seat_positions: Array = []
	var seat_angles: Array = []
	var ring_indices: Array = []
	for seat in total:
		var order_index := seat
		if viewer_seat >= 0:
			order_index = posmod(seat - viewer_seat, total)
		var position := bottom_center
		if viewer_seat < 0:
			position = _spectator_position(u_rect, order_index, total, card_size, gap)
		elif total > 1:
			if viewer_seat >= 0 and order_index == 0:
				position = bottom_center
			else:
				var t := 0.5
				if viewer_seat >= 0 and total > 2:
					position = _multi_side_position(u_rect, order_index, total, card_size, gap)
				else:
					t = float(order_index) / float(total - 1)
					position = point_on_polyline(u_path, t)
		seat_positions.append(position)
		seat_angles.append((position - center).angle())
		ring_indices.append(order_index)
	var table_frame := Rect2(6.0, 6.0, maxf(0.0, table_size.x - 12.0), maxf(0.0, table_size.y - 12.0))
	var available_width := maxf(0.0, right - left)
	var available_height := maxf(0.0, bottom - top)
	var felt_size := Vector2(
		clampf(available_width * 0.46, 230.0, 420.0),
		clampf(available_height * 0.48, 112.0, 176.0)
	)
	return {
		"center": center,
		"radius": Vector2(available_width * 0.5, available_height * 0.5),
		"cardSize": card_size,
		"feltSize": felt_size,
		"seatPositions": seat_positions,
		"seatAngles": seat_angles,
		"ringIndices": ring_indices,
		"tableFrame": table_frame,
		"uPath": u_path,
	}


static func seat_card_size(_total: int) -> Vector2:
	if _total >= 9:
		return Vector2(148, 76)
	return Vector2(154, 88)


static func seat_card_size_for_table(
	table_size: Vector2,
	total: int,
	left_inset: float = COLLAPSED_RAIL_INSET,
	right_inset: float = COLLAPSED_RAIL_INSET
) -> Vector2:
	var base := seat_card_size(total)
	if total <= 3:
		return base * minf(1.0, minf(table_size.x / 300.0, table_size.y / 220.0))
	var side_count := _side_seat_count(total)
	var spectator_top_count := total - side_count * 2
	var other_seats := total - 1
	var viewer_side_count := _side_seat_count(other_seats)
	var viewer_top_count := other_seats - viewer_side_count * 2
	var top_count := maxi(1, maxi(spectator_top_count, viewer_top_count))
	var vertical_limit := (
		table_size.y * SIDE_ANCHOR_RATIO - 20.0 - float(side_count) * SEAT_GAP
	) / (float(side_count) + SIDE_ANCHOR_RATIO)
	var horizontal_limit := (
		table_size.x - maxf(0.0, left_inset) - maxf(0.0, right_inset)
			- float(top_count + 1) * SEAT_GAP
	) / float(top_count + 2)
	var scale := minf(1.0, minf(vertical_limit / base.y, horizontal_limit / base.x))
	scale = clampf(scale, MIN_SEAT_SCALE, 1.0)
	return base * scale


static func _side_seat_count(total: int) -> int:
	return mini(3, maxi(1, roundi(float(total) * 0.34)))


static func _spectator_position(
	rect: Rect2,
	order_index: int,
	total: int,
	card_size: Vector2,
	gap: float
) -> Vector2:
	var side_count := _side_seat_count(total)
	var top_count := total - side_count * 2
	var side_top := rect.position.y + card_size.y + gap
	var side_bottom := rect.end.y
	if order_index < side_count:
		if side_count == 1:
			return Vector2(rect.position.x, rect.position.y + rect.size.y * 0.52)
		var fraction := float(order_index) / float(maxi(1, side_count - 1))
		return Vector2(rect.position.x, lerpf(side_bottom, side_top, fraction))
	if order_index < side_count + top_count:
		var top_index := order_index - side_count
		var fraction := float(top_index) / float(maxi(1, top_count - 1))
		var left := rect.position.x + card_size.x + gap
		var right := rect.end.x - card_size.x - gap
		return Vector2(rect.get_center().x if top_count == 1 else lerpf(left, right, fraction), rect.position.y)
	var right_index := order_index - side_count - top_count
	if side_count == 1:
		return Vector2(rect.end.x, rect.position.y + rect.size.y * 0.52)
	var fraction := float(right_index) / float(maxi(1, side_count - 1))
	return Vector2(rect.end.x, lerpf(side_top, side_bottom, fraction))


static func _multi_side_position(
	rect: Rect2,
	order_index: int,
	total: int,
	card_size: Vector2,
	gap: float
) -> Vector2:
	var others := total - 1
	var side_count := _side_seat_count(others)
	var top_count := others - side_count * 2
	var side_top := rect.position.y + card_size.y + gap
	if order_index <= side_count:
		if side_count == 1:
			return Vector2(rect.position.x, rect.position.y + rect.size.y * 0.52)
		var fraction := float(order_index - 1) / float(maxi(1, side_count - 1))
		return Vector2(rect.position.x, lerpf(rect.end.y, side_top, fraction))
	if order_index <= side_count + top_count:
		var top_index := order_index - side_count - 1
		var fraction := float(top_index) / float(maxi(1, top_count - 1))
		var left := rect.position.x + card_size.x + gap
		var right := rect.end.x - card_size.x - gap
		return Vector2(rect.get_center().x if top_count == 1 else lerpf(left, right, fraction), rect.position.y)
	var right_index := order_index - side_count - top_count - 1
	if side_count == 1:
		return Vector2(rect.end.x, rect.position.y + rect.size.y * 0.52)
	var fraction := float(right_index) / float(maxi(1, side_count - 1))
	return Vector2(rect.end.x, lerpf(side_top, rect.end.y, fraction))

## 生成从左侧底部上行、经过顶部、再沿右侧下行的 U 形折线，供席位采样与测试。
static func u_shape_points(rect: Rect2, corner_radius: float, segments_per_corner: int = 8) -> PackedVector2Array:
	var points := PackedVector2Array()
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.end.x
	var bottom := rect.end.y
	var radius := clampf(corner_radius, 0.0, minf(rect.size.x, rect.size.y) * 0.5)
	points.append(Vector2(left, bottom))
	if segments_per_corner <= 0 or radius <= 0.01:
		points.append(Vector2(left, top))
		points.append(Vector2(right, top))
		points.append(Vector2(right, bottom))
		return points
	points.append(Vector2(left, top + radius))
	var top_left := Vector2(left + radius, top + radius)
	for index in range(1, segments_per_corner + 1):
		var angle := PI + PI * 0.5 * float(index) / float(segments_per_corner)
		points.append(top_left + Vector2(cos(angle), sin(angle)) * radius)
	var top_right := Vector2(right - radius, top + radius)
	for index in range(1, segments_per_corner + 1):
		var angle := -PI * 0.5 + PI * 0.5 * float(index) / float(segments_per_corner)
		points.append(top_right + Vector2(cos(angle), sin(angle)) * radius)
	points.append(Vector2(right, bottom))
	return points


## 生成完整圆角矩形周长点，用于绘制与粉色桌布协调的柔和桌面边框。
static func rounded_rect_points(rect: Rect2, corner_radius: float, segments_per_corner: int = 8) -> PackedVector2Array:
	var points := PackedVector2Array()
	if rect.size.x <= 0.0 or rect.size.y <= 0.0 or segments_per_corner <= 0:
		return points
	var left := rect.position.x
	var top := rect.position.y
	var right := rect.end.x
	var bottom := rect.end.y
	var radius := clampf(corner_radius, 0.0, minf(rect.size.x, rect.size.y) * 0.5)
	if radius <= 0.01:
		points.append(Vector2(left, top))
		points.append(Vector2(right, top))
		points.append(Vector2(right, bottom))
		points.append(Vector2(left, bottom))
		return points
	var centers := [
		Vector2(left + radius, top + radius),
		Vector2(right - radius, top + radius),
		Vector2(right - radius, bottom - radius),
		Vector2(left + radius, bottom - radius),
	]
	var starts := [PI, -PI * 0.5, 0.0, PI * 0.5]
	for corner in 4:
		var corner_center: Vector2 = centers[corner]
		var start_angle: float = starts[corner]
		for index in range(segments_per_corner + 1):
			var angle := start_angle + PI * 0.5 * float(index) / float(segments_per_corner)
			points.append(corner_center + Vector2(cos(angle), sin(angle)) * radius)
	return points


## 为本家固定下方留出路径端部余量，避免侧边席位与底部中央席位重叠。
static func _trimmed_u_path(rect: Rect2, corner_radius: float, inset_ratio: float) -> PackedVector2Array:
	var full := u_shape_points(rect, corner_radius, 6)
	if full.size() < 2:
		return full
	var total_length := 0.0
	for index in full.size() - 1:
		total_length += full[index].distance_to(full[index + 1])
	if total_length <= 0.0001:
		return full
	var trim := clampf(inset_ratio, 0.0, 0.45) * total_length
	var points := PackedVector2Array()
	var walked := 0.0
	for index in full.size() - 1:
		var start := full[index]
		var finish := full[index + 1]
		var segment := start.distance_to(finish)
		if segment <= 0.0001:
			continue
		var seg_start := walked
		var seg_end := walked + segment
		if seg_end <= trim or seg_start >= total_length - trim:
			walked = seg_end
			continue
		var a := start.lerp(finish, clampf((trim - seg_start) / segment, 0.0, 1.0))
		var b := start.lerp(finish, clampf((total_length - trim - seg_start) / segment, 0.0, 1.0))
		if points.is_empty() or points[points.size() - 1].distance_to(a) > 0.01:
			points.append(a)
		if b.distance_to(a) > 0.01:
			points.append(b)
		walked = seg_end
	return points


static func point_on_polyline(points: PackedVector2Array, t: float) -> Vector2:
	if points.is_empty():
		return Vector2.ZERO
	if points.size() == 1 or t <= 0.0:
		return points[0]
	if t >= 1.0:
		return points[points.size() - 1]
	var total_length := 0.0
	for index in points.size() - 1:
		total_length += points[index].distance_to(points[index + 1])
	if total_length <= 0.0001:
		return points[0]
	var target := clampf(t, 0.0, 1.0) * total_length
	var walked := 0.0
	for index in points.size() - 1:
		var start := points[index]
		var finish := points[index + 1]
		var segment := start.distance_to(finish)
		if walked + segment >= target:
			if segment <= 0.0001:
				return start
			return start.lerp(finish, (target - walked) / segment)
		walked += segment
	return points[points.size() - 1]


## 保留旧接口，避免外部脚本仍引用椭圆采样时解析失败；新牌桌不再使用该形状。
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
