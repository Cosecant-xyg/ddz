extends SceneTree
## 界面层冒烟测试：把真实服务器产生的状态快照喂给牌桌界面，确认渲染不报错、按钮随阶段出现。

const GameServer = preload("res://scripts/server/game_server.gd")
const State = preload("res://scripts/room/state.gd")
const Actions = preload("res://scripts/room/actions.gd")
const TableScene = preload("res://scenes/table.tscn")

var failures: Array = []


func _check(condition: bool, message: String) -> void:
	if condition:
		print("OK: " + message)
	else:
		failures.append(message)
		printerr("FAIL: " + message)


func _initialize() -> void:
	# SceneTree 的 root 要等第一帧才真正进入场景树，节点只在树上才会触发 _ready。
	await process_frame
	_test_main_scene()
	_test_bidding_flow()
	_test_marker_flow()
	if failures.is_empty():
		print("ALL UI TESTS PASSED")
		quit(0)
	else:
		printerr("UI TESTS FAILED: %d" % failures.size())
		quit(1)


func _test_main_scene() -> void:
	var scene: PackedScene = load("res://scenes/main.tscn")
	_check(scene != null, "主场景可加载")
	if scene == null:
		return
	var main = scene.instantiate()
	root.add_child(main)
	_check(main.get("lobby") != null, "主场景创建了大厅")
	_check(main.get("table_screen") != null, "主场景创建了牌桌")
	main.queue_free()


func _test_bidding_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "u1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "三名玩家建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "乙", "playerId": "u2" })
	server.join({ "roomCode": code, "name": "丙", "playerId": "u3" })

	var start = server.handle_action({ "roomCode": code, "playerId": "u1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "开始对局（%s）" % str(start.get("error", "")))
		return

	var table = TableScene.instantiate()
	root.add_child(table)
	var room = server.rooms[code]
	_check(str(room.phase) == "bidding", "3 人局进入叫分阶段")

	# 叫分从随机座位开始：以该玩家的视角渲染，然后按顺序叫分。
	var bid_seat := int(room.bidTurnSeat)
	var bid_player := str(room.seats[bid_seat])
	var bid_state: Dictionary = State.build_state(room, bid_player)
	table.update_state(bid_state)
	_check(_child_count(table.get("_actions")) > 0, "叫分阶段有操作按钮")
	_check(_card_count(table) == 17, "手牌显示 17 张")
	_check(_array_size(table.get("_status_lines")) == 3, "状态行已渲染")
	_check(str(table.get("_hand_hint").text).contains("手牌 17"), "手牌提示文字正确")

	var guard := 0
	while str(room.phase) == "bidding" and guard < 10:
		guard += 1
		var seat := int(room.bidTurnSeat)
		var player_id := str(room.seats[seat])
		var score := 3 if guard == 1 else 0
		var bid_result: Dictionary = server.handle_action({
			"roomCode": code, "playerId": player_id, "action": "bid", "score": score,
		})
		if not bool(bid_result.get("ok", false)):
			_check(false, "叫分（%s）" % str(bid_result.get("error", "")))
			return
		table.update_state(bid_result["state"])
	_check(str(room.phase) == "playing", "叫分结束进入出牌")
	table.update_state(State.build_state(room, bid_player))
	_check(_card_count(table) == 20, "地主手牌 20 张")
	_check(str(table.get("_hand_hint").text).contains("手牌"), "出牌阶段手牌提示正常")
	_check(not str(table.get("_history_log").text).is_empty(), "历史记录已渲染")

	# 回归：选牌后“出牌”按钮必须立即从禁用变为可用，并能发送当前选牌。
	var play_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: play_actions.append(body))
	var hand_view = table.get("_hand_view")
	var first_card = hand_view.get("_views")[0]
	var first_card_id: String = first_card.card_id()
	first_card.set_selected(true)
	first_card.clicked.emit(first_card_id)
	_check(_array_size(table.get("_selected_ids")) == 1, "点击手牌后记录 1 张选牌")
	var play_button = table.get("_play_button")
	_check(play_button != null, "轮到自己时显示出牌按钮")
	if play_button != null:
		_check(not play_button.disabled, "选牌后出牌按钮立即启用")
		play_button.pressed.emit()
		_check(play_actions.size() == 1, "点击出牌按钮会发送动作")
		if play_actions.size() == 1:
			var play_body: Dictionary = play_actions[0]
			_check(str(play_body.get("action", "")) == "play", "出牌动作名正确")
			var sent_ids: Array = play_body.get("cardIds", [])
			_check(sent_ids == [first_card_id], "出牌动作携带当前选中的牌")

	# 回归：叫分按钮必须把 action/score 送到服务器，并推进叫分状态。
	var bid_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: bid_actions.append(body))
	room.make_round()
	var click_seat := int(room.bidTurnSeat)
	table.update_state(State.build_state(room, str(room.seats[click_seat])))
	var three_button := _find_button(table.get("_actions"), "3 分")
	_check(three_button != null, "轮到叫分时显示 3 分按钮")
	if three_button != null:
		three_button.pressed.emit()
		_check(bid_actions.size() == 1, "点击叫分按钮会发送动作")
		if bid_actions.size() == 1:
			var click_body: Dictionary = bid_actions[0]
			_check(str(click_body.get("action", "")) == "bid", "叫分动作名正确")
			_check(int(click_body.get("score", -1)) == 3, "点击 3 分会发送 score=3")
			var click_result: Dictionary = server.handle_action({
				"roomCode": code,
				"playerId": str(room.seats[click_seat]),
				"action": click_body.get("action", ""),
				"score": click_body.get("score", -1),
			})
			_check(bool(click_result.get("ok", false)), "叫分动作被服务器接受")
			_check(room.bids[click_seat] == 3, "服务器记录 3 分")
			_check(int(room.bidTurnSeat) == (click_seat + 1) % room.seats.size(), "叫分后轮到下一位")
	# 回归：托管按钮必须发送目标状态，不能只发动作名。
	var emitted_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: emitted_actions.append(body))
	table.update_state(State.build_state(room, bid_player))
	var autoplay_button := _find_button(table.get("_actions"), "AI 托管：关")
	_check(autoplay_button != null, "托管关闭时显示可开启按钮")
	if autoplay_button != null:
		autoplay_button.pressed.emit()
		_check(emitted_actions.size() == 1, "点击托管按钮会发送动作")
		if emitted_actions.size() == 1:
			var body: Dictionary = emitted_actions[0]
			_check(str(body.get("action", "")) == "toggleAutoPlay", "托管动作名正确")
			_check(body.get("enabled", false) == true, "开启托管会发送 enabled=true")

	var preview_state := State.build_state(room, bid_player)
	preview_state["autoPlayPreview"] = {
		"seat": 0,
		"action": "pass",
		"label": "不要",
		"cards": [],
		"deadline": 1,
		"remainingMs": 2500,
	}
	table.update_state(preview_state)
	_check(bool(table.get("_preview_bar").visible), "托管预览条可见")
	table.queue_free()


func _test_marker_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "m1", "mode": "six3" })
	if not bool(first.get("ok", false)):
		_check(false, "六人局建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	for index in range(2, 7):
		server.join({ "roomCode": code, "name": "玩家%d" % index, "playerId": "m%d" % index })

	var start = server.handle_action({ "roomCode": code, "playerId": "m1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "六人局开始（%s）" % str(start.get("error", "")))
		return
	var room = server.rooms[code]
	_check(str(room.phase) == "landlordAssignment" or str(room.phase) == "landlordCardSelection",
		"标记流程开局阶段正确（实际 %s）" % str(room.phase))

	# 两名地主标记可能落在同一人（先指定）或两人身上（直接选牌）。
	var pending_id := ""
	if str(room.phase) == "landlordAssignment":
		var pending_seat := int(room.pendingAssignmentSeat)
		pending_id = str(room.seats[pending_seat])
	else:
		pending_id = str(room.seats[int(room.landlordSeats[0])])
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, pending_id))
	_check(_child_count(table.get("_actions")) > 0, "地主阶段有操作按钮")

	if str(room.phase) == "landlordAssignment":
		var assign = server.handle_action({ "roomCode": code, "playerId": pending_id, "action": "assignLandlord" })
		if not bool(assign.get("ok", false)):
			_check(false, "主机保留全部名额（%s）" % str(assign.get("error", "")))
			return
		table.update_state(State.build_state(room, pending_id))
	_check(str(room.phase) == "landlordCardSelection", "进入挑选地主牌阶段（实际 %s）" % str(room.phase))
	_check(bool(table.get("_group_box").visible), "地主牌组面板可见")

	var guard := 0
	while str(room.phase) == "landlordCardSelection" and guard < 20:
		guard += 1
		var progressed := false
		for seat in room.landlordSeats:
			if room.pending_group_picks(int(seat)) <= 0:
				continue
			var group_id := ""
			for group in room.landlordGroups:
				if group["claimedBy"] == null:
					group_id = str(group["id"])
					break
			if group_id == "":
				break
			var result: Dictionary = Actions.handle(room, room.seats[int(seat)], {
				"action": "claimLandlordGroup", "groupId": group_id,
			})
			if not bool(result.get("ok", false)):
				_check(false, "认领地主牌组（%s）" % str(result.get("error", "")))
				return
			progressed = true
		if not progressed:
			break
	var landlord_id := str(room.seats[int(room.landlordSeats[0])])
	if str(room.phase) == "firstPlayerSelection":
		var first_seat := int(room.firstPlayerCandidates[0]) if not room.firstPlayerCandidates.is_empty() else int(room.landlordSeats[0])
		var pick = server.handle_action({
			"roomCode": code, "playerId": landlord_id,
			"action": "selectFirstPlayer", "firstSeat": first_seat,
		})
		if not bool(pick.get("ok", false)):
			_check(false, "决定先手（%s）" % str(pick.get("error", "")))
			return
	table.update_state(State.build_state(room, landlord_id))
	_check(str(room.phase) == "playing", "标记流程进入出牌阶段（实际 %s）" % str(room.phase))
	var viewer_seat: int = room.seat_of(landlord_id)
	_check(_card_count(table) == room.hands[viewer_seat].size(),
		"地主手牌全部渲染（%d 张）" % room.hands[viewer_seat].size())
	table.queue_free()


func _child_count(node) -> int:
	if node == null:
		return 0
	return node.get_child_count()


func _card_count(table) -> int:
	var hand = table.get("_hand_view")
	if hand == null:
		return 0
	return _array_size(hand.get("_views"))


func _array_size(value) -> int:
	if typeof(value) != TYPE_ARRAY:
		return 0
	return value.size()

func _find_button(node, prefix: String) -> Button:
	if node == null:
		return null
	for child in node.get_children():
		if child is Button and str(child.text).begins_with(prefix):
			return child
		var nested := _find_button(child, prefix)
		if nested != null:
			return nested
	return null
