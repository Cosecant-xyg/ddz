extends RefCounted
## 牌桌视图：负责席位节点、U 形布局和圆角桌面边框绘制，复用纯布局与席位工厂模块。

const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")
const SeatPanelFactory = preload("res://scripts/ui/seat_panel_factory.gd")


static func render(
	seat_layer: Control,
	table_area: Control,
	felt_panel: PanelContainer,
	state: Dictionary,
	send_action: Callable,
	show_open_hand: Callable,
	hide_open_hand: Callable,
	seat_right_clicked: Callable = func(_seat: int, _anchor: Vector2) -> void: pass,
	left_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET,
	right_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET
) -> void:
	clear(seat_layer)
	var can_manage := bool(state.get("canManageRoom", false))
	var can_switch := bool(state.get("canSwitchSeat", false))
	var phase := str(state.get("phase", ""))
	var active_seat = active_action_seat(state)
	var players: Array = state.get("players", [])
	var compact := players.size() >= 9
	var viewer_seat := int(state.get("viewerSeat", -1))
	var live_spectator := bool(state.get("isSpectator", false)) \
		and not bool(state.get("isReplay", false))
	var viewer_is_landlord := false
	for candidate in players:
		if int(candidate.get("seat", -1)) == viewer_seat:
			viewer_is_landlord = bool(candidate.get("isLandlord", false))
			break
	var bids: Array = state.get("bids", [])
	for player in players:
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = player
		var seat := int(data.get("seat", 0))
		var panel: Control
		if bool(data.get("empty", false)):
			panel = SeatPanelFactory.empty(
				seat,
				can_manage,
				can_switch,
				compact,
				func() -> void: send_action.call({ "action": "addBots" }),
				func(target_seat: int) -> void:
					send_action.call({ "action": "moveSeat", "targetSeat": target_seat })
			)
		else:
			panel = SeatPanelFactory.occupied(
				data,
				seat,
				active_seat,
				can_manage,
				can_switch,
				phase,
				compact,
				viewer_seat,
				bids,
				viewer_is_landlord,
				func(target_seat: int) -> void:
					send_action.call({ "action": "moveSeat", "targetSeat": target_seat }),
				func(target_seat: int) -> void:
					send_action.call({ "action": "adminKick", "seat": target_seat })
			)
		panel.set_meta("seat", seat)
		seat_layer.add_child(panel)
		var card_count := int(data.get("cardCount", 0))
		if bool(data.get("isOpenHand", false)) \
				and seat != viewer_seat \
				and card_count > 0:
			var open_panel := panel
			var open_seat := seat
			panel.mouse_entered.connect(func() -> void:
				show_open_hand.call(open_seat, open_panel)
			)
			panel.mouse_exited.connect(func() -> void:
				hide_open_hand.call()
			)
		if live_spectator and not bool(data.get("empty", false)) and card_count > 0:
			var avatar = panel.get_meta("avatar", null)
			if avatar is Control:
				var spectator_seat := seat
				var spectator_panel := panel
				avatar.mouse_entered.connect(func() -> void:
					show_open_hand.call(spectator_seat, spectator_panel)
				)
				avatar.mouse_exited.connect(func() -> void:
					hide_open_hand.call()
				)
	layout(seat_layer, table_area, felt_panel, state, left_inset, right_inset)


static func active_action_seat(state: Dictionary):
	match str(state.get("phase", "")):
		"bidding":
			return state.get("bidTurnSeat")
		"landlordAssignment":
			return state.get("pendingAssignmentSeat")
		"playing":
			return state.get("turnSeat")
	return null


static func layout(
	seat_layer: Control,
	table_area: Control,
	felt_panel: PanelContainer,
	state: Dictionary,
	left_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET,
	right_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET
) -> void:
	if seat_layer == null or table_area == null or felt_panel == null:
		return
	var panels: Array = seat_layer.get_children()
	var total := panels.size()
	if total == 0:
		return
	var table_size := table_area.size
	if table_size.x <= 1.0 or table_size.y <= 1.0:
		return
	# 牌桌会在 VBoxContainer 完成布局后一帧才得到最终尺寸。
	# 延迟布局期间保留上一帧位置，避免把所有席位暂时压到同一点。
	var viewer_seat := int(state.get("viewerSeat", -1))
	var metrics := RoundTableLayout.calculate(
		table_size, total, viewer_seat, left_inset, right_inset
	)
	var card_size: Vector2 = metrics["cardSize"]
	var seat_positions: Array = metrics["seatPositions"]
	var ring_indices: Array = metrics["ringIndices"]
	for index in total:
		var panel := panels[index] as Control
		if panel == null:
			continue
		var point: Vector2 = seat_positions[index]
		panel.size = card_size
		panel.position = point - card_size * 0.5
		panel.set_meta("ringIndex", int(ring_indices[index]))
	var center: Vector2 = metrics["center"]
	var felt_size: Vector2 = metrics["feltSize"]
	if state.get("phase", "waiting") == "waiting":
		felt_size = felt_panel.get_combined_minimum_size()
	felt_panel.position = center - felt_size * 0.5
	felt_panel.size = felt_size


static func draw(
	table_ring: Control,
	seat_layer: Control,
	table_area: Control,
	state: Dictionary,
	left_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET,
	right_inset: float = RoundTableLayout.COLLAPSED_RAIL_INSET
) -> void:
	if table_ring == null or seat_layer == null or table_area == null or seat_layer.get_child_count() == 0:
		return
	var metrics := RoundTableLayout.calculate(
		table_area.size,
		seat_layer.get_child_count(),
		int(state.get("viewerSeat", -1)),
		left_inset,
		right_inset
	)
	var frame: Rect2 = metrics["tableFrame"]
	if frame.size.x <= 0.0 or frame.size.y <= 0.0:
		return
	var outer := RoundTableLayout.rounded_rect_points(frame, 30.0, 8)
	if outer.size() >= 2:
		outer.append(outer[0])
		table_ring.draw_polyline(outer, Color(0.56, 0.27, 0.27, 0.30), 2.2, true)
	var inner := RoundTableLayout.rounded_rect_points(frame.grow(-7.0), 24.0, 8)
	if inner.size() >= 2:
		inner.append(inner[0])
		table_ring.draw_polyline(inner, Color(1.0, 0.94, 0.89, 0.48), 1.4, true)

static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()
