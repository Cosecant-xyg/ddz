extends RefCounted
## 按观看席位显示观众头像和昵称，席位上限以外的名字可从提示查看。

const AvatarView = preload("res://scripts/ui/avatar_view.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")

const VISIBLE_LIMIT := 2
const AVATAR_SIZE := 15.0
const GAP := 4.0


static func render(layer: Control, state: Dictionary) -> void:
	var groups := _group_by_seat(state)
	if groups == layer.get_meta("groups", {}):
		return
	layer.set_meta("groups", groups)
	for badge in layer.get_children():
		layer.remove_child(badge)
		badge.queue_free()
	for seat in groups:
		var badge := _make_badge(groups[seat])
		badge.set_meta("seat", seat)
		layer.add_child(badge)


static func _group_by_seat(state: Dictionary) -> Dictionary:
	var groups := {}
	if not bool(state.get("isSpectator", false)) or bool(state.get("isReplay", false)):
		return groups
	var profiles: Array = state.get("spectatorProfiles", [])
	var seats: Array = state.get("spectatorViewSeats", [])
	for index in mini(profiles.size(), seats.size()):
		var seat := int(seats[index])
		if seat < 0:
			continue
		if not groups.has(seat):
			groups[seat] = []
		groups[seat].append(profiles[index])
	return groups


static func _make_badge(profiles: Array) -> PanelContainer:
	var badge := UiTheme.make_panel()
	badge.theme_type_variation = &"TableSeatPanel"
	badge.set_meta("preferredWidth", 88.0 if profiles.size() == 1 else 144.0)
	badge.mouse_filter = Control.MOUSE_FILTER_PASS
	var row := HBoxContainer.new()
	row.name = "Spectators"
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 4)
	badge.add_child(row)
	var names := PackedStringArray()
	for index in profiles.size():
		var profile: Dictionary = profiles[index]
		var nickname := str(profile.get("name", "观众"))
		names.append(nickname)
		if index >= VISIBLE_LIMIT:
			continue
		var entry := HBoxContainer.new()
		entry.mouse_filter = Control.MOUSE_FILTER_IGNORE
		entry.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_theme_constant_override("separation", 2)
		row.add_child(entry)
		var avatar := AvatarView.new()
		avatar.configure(profile, AVATAR_SIZE)
		avatar.ready.connect(func() -> void: avatar.mouse_filter = Control.MOUSE_FILTER_IGNORE, CONNECT_ONE_SHOT)
		entry.add_child(avatar)
		var label := UiTheme.make_label(nickname, 11, UiTheme.TABLE_TEXT)
		label.clip_text = true
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		entry.add_child(label)
	var extra := profiles.size() - VISIBLE_LIMIT
	if extra > 0:
		var more := UiTheme.make_label("+%d" % extra, 11, UiTheme.TABLE_TEXT)
		more.name = "MoreSpectators"
		row.add_child(more)
	badge.tooltip_text = "正在观看此视角\n%s" % "\n".join(names)
	return badge


static func layout(layer: Control, seat_layer: Control, felt: Control, left_inset: float, right_inset: float) -> void:
	if layer.get_child_count() == 0 or layer.size.x <= 1.0 or layer.size.y <= 1.0:
		return
	var cards := {}
	var occupied: Array[Rect2] = [felt.get_rect()]
	for child in seat_layer.get_children():
		var card: Control = child
		var rect := card.get_rect()
		cards[int(card.get_meta("seat", -1))] = rect
		occupied.append(rect)
	var bounds := Rect2(left_inset, 0.0, maxf(0.0, layer.size.x - left_inset - right_inset), layer.size.y)
	for child in layer.get_children():
		var badge: Control = child
		var seat := int(badge.get_meta("seat", -1))
		badge.visible = cards.has(seat)
		if not badge.visible:
			continue
		var card_rect: Rect2 = cards[seat]
		var minimum := badge.get_combined_minimum_size()
		var preferred := float(badge.get_meta("preferredWidth"))
		var placement := _place(card_rect, minimum, preferred, bounds, occupied)
		badge.size = placement.size
		badge.position = placement.position
		occupied.append(badge.get_rect())


static func _place(card: Rect2, minimum: Vector2, preferred: float, bounds: Rect2, occupied: Array[Rect2]) -> Rect2:
	# 多人桌的桌侧间隙较窄时，先缩短昵称显示区，保留头像和折叠人数。
	var widths := range(ceili(preferred), ceili(minimum.x), -12)
	widths.append(ceili(minimum.x))
	for width in widths:
		var extent := Vector2(width, minimum.y)
		for point in _anchors(card, extent, bounds):
			var trial := Rect2(point, extent)
			if bounds.encloses(trial) and not occupied.any(func(rect: Rect2) -> bool: return rect.intersects(trial)):
				return trial
	var anchors := _anchors(card, minimum, bounds)
	var fallback: Vector2 = anchors.front()
	return Rect2(fallback.clamp(bounds.position, (bounds.end - minimum).max(bounds.position)), minimum)


static func _anchors(card: Rect2, extent: Vector2, bounds: Rect2) -> Array:
	var center := card.get_center()
	var below := Vector2(center.x - extent.x * 0.5, card.end.y + GAP)
	var above := Vector2(below.x, card.position.y - extent.y - GAP)
	var left := Vector2(card.position.x - extent.x - GAP, center.y - extent.y * 0.5)
	var right := Vector2(card.end.x + GAP, left.y)
	var sides := [right, left] if center.x < bounds.get_center().x else [left, right]
	# 顶排标签放在卡片下方，桌侧优先朝桌心，当前视角的下方卡片优先放在上边。
	if center.y <= bounds.position.y + bounds.size.y * 0.27:
		return [below] + sides + [above]
	if card.end.y >= bounds.end.y - 12.0:
		return [above] + sides + [below]
	return sides + [below, above]
