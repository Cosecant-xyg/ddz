extends RefCounted
## 圆桌视图：负责席位节点、圆桌布局和桌面环绘制，复用纯布局与席位工厂模块。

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
	seat_right_clicked: Callable = func(_seat: int, _anchor: Vector2) -> void: pass
) -> void:
	clear(seat_layer)
	var can_manage := bool(state.get("canManageRoom", false))
	var can_switch := bool(state.get("canSwitchSeat", false))
	var phase := str(state.get("phase", ""))
	var active_seat = active_action_seat(state)
	var players: Array = state.get("players", [])
	var compact := players.size() >= 9
	var viewer_seat := int(state.get("viewerSeat", -1))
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
				func(target_seat: int) -> void:
					send_action.call({ "action": "moveSeat", "targetSeat": target_seat }),
				func(target_seat: int) -> void:
					send_action.call({ "action": "adminKick", "seat": target_seat })
			)
		panel.set_meta("seat", seat)
		var context_panel := panel
		var context_seat := seat
		panel.gui_input.connect(func(event: InputEvent) -> void:
			if event is InputEventMouseButton and event.pressed \
					and event.button_index == MOUSE_BUTTON_RIGHT:
				context_panel.accept_event()
				var anchor := context_panel.global_position \
					+ Vector2(context_panel.size.x, context_panel.size.y * 0.5)
				seat_right_clicked.call(context_seat, anchor)
		)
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
	layout(seat_layer, table_area, felt_panel, state)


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
	state: Dictionary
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
	var viewer_seat := int(state.get("viewerSeat", -1))
	var metrics := RoundTableLayout.calculate(table_size, total, viewer_seat)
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
	felt_panel.position = center - felt_size * 0.5
	felt_panel.size = felt_size


static func draw(
	table_ring: Control,
	seat_layer: Control,
	table_area: Control,
	state: Dictionary
) -> void:
	if table_ring == null or seat_layer == null or seat_layer.get_child_count() == 0:
		return
	var metrics := RoundTableLayout.calculate(
		table_area.size,
		seat_layer.get_child_count(),
		int(state.get("viewerSeat", -1))
	)
	var center: Vector2 = metrics["center"]
	var radius: Vector2 = metrics["radius"]
	var outer := RoundTableLayout.ellipse_points(center, radius.x + 10.0, radius.y + 10.0)
	table_ring.draw_colored_polygon(outer, Color("#071a13"))
	var rim := RoundTableLayout.ellipse_points(center, radius.x + 4.0, radius.y + 4.0)
	table_ring.draw_colored_polygon(rim, Color("#2b5d48"))
	var felt := RoundTableLayout.ellipse_points(center, radius.x - 2.0, radius.y - 2.0)
	table_ring.draw_colored_polygon(felt, Color("#153b2b"))
	var accent := RoundTableLayout.ellipse_points(center, radius.x + 4.0, radius.y + 4.0)
	accent.append(accent[0])
	table_ring.draw_polyline(accent, Color(0.55, 0.82, 0.66, 0.22), 1.5, true)
	var inner := RoundTableLayout.ellipse_points(center, radius.x * 0.69, radius.y * 0.69)
	inner.append(inner[0])
	table_ring.draw_polyline(inner, Color(0.48, 0.75, 0.59, 0.12), 1.0, true)


static func clear(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()