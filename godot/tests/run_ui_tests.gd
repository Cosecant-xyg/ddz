extends SceneTree
## 界面层冒烟测试：把真实服务器产生的状态快照喂给牌桌界面，确认渲染不报错、按钮随阶段出现。

const GameServer = preload("res://scripts/server/game_server.gd")
const State = preload("res://scripts/room/state.gd")
const Actions = preload("res://scripts/room/actions.gd")
const TableScene = preload("res://scenes/table.tscn")
const Cards = preload("res://scripts/core/cards.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")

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
	await _test_bidding_flow()
	await _test_marker_flow()
	await _test_open_hand_flow()
	if failures.is_empty():
		print("ALL UI TESTS PASSED")
		quit(0)
	else:
		printerr("UI TESTS FAILED: %d" % failures.size())
		quit(1)


func _test_main_scene() -> void:
	_check(int(ProjectSettings.get_setting("display/window/size/mode", 0)) == DisplayServer.WINDOW_MODE_MAXIMIZED, "游戏默认以最大化窗口启动")
	_check(str(ProjectSettings.get_setting("display/window/stretch/aspect", "")) == "expand", "窗口缩放使用 expand 铺满可用区域")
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
	await process_frame
	_check(_child_count(table.get("_actions")) > 0, "叫分阶段有操作按钮")
	_check(_card_count(table) == 17, "手牌显示 17 张")
	_check(_array_size(table.get("_status_lines")) == 3, "状态行已渲染")
	_check(_status_lines_are_single_line(table), "对局概览状态行位于顶栏并保持单行")
	_check(str(table.get("_hand_hint").text).contains("手牌 17"), "手牌提示文字正确")
	_check(_hand_ranks_descending(table), "手牌按点数从大到小排列")
	_check_counter_remaining_explicit(table, 1, room)
	var json_state: Dictionary = JSON.parse_string(JSON.stringify({
		"mode": { "deckCount": 1 },
		"playedCounts": { "13": 2 },
	}))
	table.update_state(json_state)
	await process_frame
	_check_counter_json_keys(table)
	table.update_state(bid_state)
	await process_frame


	# 回归：两侧栏默认收起，把横向空间留给牌桌；仍可分别展开、恢复。
	var left_toggle: Button = table.get("_left_rail_collapse")
	var left_rail = table.get("_left_rail")
	var left_rail_wrapper = table.get("_left_rail_wrapper")
	var left_rail_body = table.get("_left_rail_body")
	var left_rail_title = table.get("_left_rail_title")
	var counter_toggle: Button = table.get("_counter_toggle")
	var counter_grid = table.get("_counter_grid")
	var counter_sub: Label = table.get("_counter_sub")
	var rail_toggle: Button = table.get("_rail_collapse")
	var right_rail = table.get("_right_rail")
	var right_rail_wrapper = table.get("_right_rail_wrapper")
	var info_tabs = table.get("_info_tabs")
	var rail_title = table.get("_rail_title")
	_check(left_toggle != null and left_rail != null and left_rail_wrapper != null \
			and left_rail_body != null and left_rail_title != null, "左侧栏折叠控件已绑定")
	_check(counter_toggle != null and counter_grid != null and counter_sub != null, "记牌器折叠控件已绑定")
	_check(rail_toggle != null and right_rail != null and right_rail_wrapper != null, "历史侧栏折叠控件已绑定")
	_check(info_tabs != null and rail_title != null, "历史侧栏标题和内容区已绑定")
	if left_toggle != null and left_rail != null and left_rail_wrapper != null \
			and left_rail_body != null and left_rail_title != null:
		_check(not left_rail_body.visible and not left_rail_title.visible, "左侧工具栏默认收起")
		_check(left_toggle.text == ">", "左侧栏收起时箭头指向右侧")
		_check(left_rail_wrapper.custom_minimum_size.x <= 40.0, "左侧栏默认只保留窄按钮")
		left_toggle.pressed.emit()
		_check(left_rail_body.visible and left_rail_title.visible, "左侧工具栏可展开")
		_check(left_rail.visible and left_toggle.is_visible_in_tree(), "左侧栏展开后按钮仍然可见")
		_check(left_toggle.text == "<", "左侧栏展开后箭头指向左侧")
		_check(left_rail_wrapper.custom_minimum_size.x > 100.0, "左侧栏展开后恢复完整宽度")
		left_toggle.pressed.emit()
		_check(not left_rail_body.visible and not left_rail_title.visible, "左侧工具栏可重新收起")
		_check(left_toggle.text == ">", "左侧栏重新收起后箭头再次指向右侧")
	if counter_toggle != null and counter_grid != null and counter_sub != null:
		_check(counter_grid.visible and counter_sub.visible, "记牌器默认展开")
		counter_toggle.pressed.emit()
		_check(not counter_grid.visible and not counter_sub.visible, "记牌器内容可折叠")
		_check(counter_toggle.text == "▸", "记牌器折叠后显示向右箭头")
		counter_toggle.pressed.emit()
		_check(counter_grid.visible and counter_sub.visible, "记牌器可重新展开")
		_check(counter_toggle.text == "▾", "记牌器展开后显示向下箭头")
	if rail_toggle != null and right_rail != null and right_rail_wrapper != null \
			and info_tabs != null and rail_title != null:
		_check(not info_tabs.visible and not rail_title.visible, "右侧信息栏默认收起")
		_check(rail_toggle.is_visible_in_tree(), "侧栏收起时折叠按钮可见")
		_check(rail_toggle.text == "<", "侧栏收起时箭头指向左侧")
		_check(right_rail_wrapper.custom_minimum_size.x <= 40.0, "侧栏默认只保留窄按钮")
		rail_toggle.pressed.emit()
		_check(info_tabs.visible and rail_title.visible, "右侧信息栏可展开")
		_check(right_rail.visible and rail_toggle.is_visible_in_tree(), "侧栏展开后按钮仍然可见")
		_check(rail_toggle.text == ">", "侧栏展开后箭头指向右侧")
		_check(right_rail_wrapper.custom_minimum_size.x > 100.0, "侧栏展开后恢复完整宽度")
		rail_toggle.pressed.emit()
		_check(not info_tabs.visible and not rail_title.visible, "右侧信息栏可重新收起")
		_check(rail_toggle.text == "<", "侧栏重新收起后箭头再次指向左侧")

	# 回归：地主底牌是紧凑入口，默认不铺开；牌局中可随时查看。
	var bottom_toggle: Button = table.get("_bottom_toggle")
	var bottom_box = table.get("_bottom_box")
	_check(bottom_toggle != null and bottom_box != null, "地主牌查看控件已绑定")
	if bottom_toggle != null and bottom_box != null:
		table.update_state(State.build_state(room, bid_player))
		await process_frame
		if not room.bottomCards.is_empty():
			_check(bottom_toggle.visible, "有底牌时显示地主牌入口")
			_check(not bottom_box.visible, "地主牌默认收起")
			_check(bottom_toggle.text.contains("▸"), "地主牌收起时显示展开箭头")
			bottom_toggle.pressed.emit()
			_check(bottom_box.visible, "点击地主牌入口可展开底牌")
			_check(bottom_toggle.text.contains("▴"), "地主牌展开时显示收起箭头")
			bottom_toggle.pressed.emit()
			_check(not bottom_box.visible, "再次点击地主牌入口可收起底牌")

	# 回归：圆桌座位包含全部玩家，本家位于下方，席位必须显示积分。
	var seat_layer = table.get("_seat_layer")
	_check(seat_layer != null and seat_layer.get_child_count() == 3, "三人圆桌渲染 3 个席位")
	var felt_panel = table.get("_felt_panel")
	_check(felt_panel != null and felt_panel.size.x <= 420.0, "中央公共出牌区保持紧凑宽度")
	if seat_layer != null and seat_layer.get_child_count() == 3:
		var viewer_seat := int(bid_state.get("viewerSeat", -1))
		var viewer_panel: Control = null
		var score_found := false
		for panel in seat_layer.get_children():
			_check(_node_text_contains(panel, "积分"), "席位卡片显示积分")
			if int(panel.get_meta("seat", -1)) == viewer_seat:
				viewer_panel = panel
		_check(viewer_panel != null, "圆桌包含本家席位")
		if viewer_panel != null:
			_check(viewer_panel.position.y > seat_layer.size.y * 0.65, "本家席位位于圆桌下方")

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
	_check(str(table.get("_hand_hint").text).contains("手牌"), "出牌阶段手牌信息正常")
	_check(_landlord_seat_is_highlighted(table), "地主席位使用橙色边框标记")
	var turn_prompt: Label = table.get("_turn_prompt")
	var turn_seconds: Label = table.get("_turn_seconds")
	var timer_panel: PanelContainer = table.get("_turn_timer_panel")
	var timer_bar: ProgressBar = table.get("_turn_timer_bar")
	_check(timer_panel != null and timer_panel.visible, "出牌阶段显示醒目的回合倒计时面板")
	_check(turn_seconds != null and turn_seconds.visible and str(turn_seconds.text).contains("剩余")
			and str(turn_seconds.text).contains("秒"),
		"倒计时明确写出剩余秒数")
	_check(timer_bar != null and timer_bar.visible and timer_bar.max_value > 0.0 \
			and timer_bar.value > 0.0, "倒计时进度条随剩余时间显示")
	_check(turn_prompt != null and turn_prompt.visible
			and (str(turn_prompt.text).contains("轮到你了") or str(turn_prompt.text).contains("等待")),
		"回合计时区分本家与其他玩家")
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
	# 回归：正常斗地主“提示”必须由服务端判断能否压制，并驱动选牌与状态文案。
	var hint_actions: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: hint_actions.append(body))
	var hint_button := _find_button(table.get("_actions"), "提示")
	_check(hint_button != null, "轮到自己时显示提示按钮")
	_check(_find_button(table.get("_actions"), "AI 建议") == null, "界面不再显示 AI 建议按钮")
	if hint_button != null:
		hint_button.pressed.emit()
		_check(hint_actions.size() == 1, "点击提示按钮会发送动作")
		if hint_actions.size() == 1:
			_check(str(hint_actions[0].get("action", "")) == "recommend", "提示沿用兼容动作 recommend")
			_check(int(hint_actions[0].get("hintIndex", -1)) == 0, "首次提示发送 hintIndex=0")

	var hint_hand: Array = room.hands[int(room.seat_of(bid_player))]
	if not hint_hand.is_empty():
		var first_hint := {
			"action": "play",
			"label": "单张",
			"hintIndex": 0,
			"hintCount": 2,
			"cards": [Cards.cards_to_dicts([hint_hand[0]])[0]],
		}
		table.call("_apply_hint", first_hint)
		_check(_array_size(table.get("_selected_ids")) == 1, "出牌提示会自动选中牌")
		_check(str(table.get("_tip_label").text).contains("1/2"), "提示文案显示候选序号")
		var hinted_play_button = table.get("_play_button")
		_check(hinted_play_button != null and not hinted_play_button.disabled, "提示选牌后出牌按钮可用")
		if hint_hand.size() > 1:
			var second_hint := first_hint.duplicate(true)
			second_hint["label"] = "对子"
			second_hint["hintIndex"] = 1
			second_hint["cards"] = Cards.cards_to_dicts(hint_hand.slice(0, 2))
			table.call("_apply_hint", second_hint)
			_check(str(table.get("_tip_label").text).contains("2/2"), "再次应用提示切换候选序号")
			_check(_array_size(table.get("_selected_ids")) == 2, "切换提示会改成另一组牌")

	table.call("_apply_hint", { "action": "pass", "cards": [], "label": "要不起" })
	_check(_array_size(table.get("_selected_ids")) == 0, "要不起提示会清空选牌")
	_check(str(table.get("_tip_label").text) == "提示：要不起", "要不起提示文案正确")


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
	_check_counter_remaining_explicit(table, 3, room)
	table.queue_free()


func _test_open_hand_flow() -> void:
	var server = GameServer.new()
	var first = server.join({ "roomCode": "", "name": "甲", "playerId": "o1", "mode": "classic3" })
	if not bool(first.get("ok", false)):
		_check(false, "明牌 UI 建房（%s）" % str(first.get("error", "")))
		return
	var code := str(first["roomCode"])
	server.join({ "roomCode": code, "name": "乙", "playerId": "o2" })
	server.join({ "roomCode": code, "name": "丙", "playerId": "o3" })
	var start = server.handle_action({ "roomCode": code, "playerId": "o1", "action": "start" })
	if not bool(start.get("ok", false)):
		_check(false, "明牌 UI 开局（%s）" % str(start.get("error", "")))
		return
	var room = server.rooms[code]
	var guard := 0
	while str(room.phase) == "bidding" and guard < 10:
		guard += 1
		var bid_seat := int(room.bidTurnSeat)
		var result: Dictionary = server.handle_action({
			"roomCode": code,
			"playerId": str(room.seats[bid_seat]),
			"action": "bid",
			"score": 3 if guard == 1 else 0,
		})
		if not bool(result.get("ok", false)):
			_check(false, "明牌 UI 叫分（%s）" % str(result.get("error", "")))
			return
	var landlord_id := str(room.seats[int(room.landlordSeats[0])])
	var table = TableScene.instantiate()
	root.add_child(table)
	table.update_state(State.build_state(room, landlord_id))
	await process_frame

	var open_button := _find_button(table.get("_actions"), "明牌 ×2")
	_check(open_button != null, "首手前显示“明牌 ×2”按钮")
	var emitted: Array = []
	table.action_requested.connect(func(body: Dictionary) -> void: emitted.append(body))
	if open_button != null:
		open_button.pressed.emit()
		_check(emitted.size() == 1, "点击明牌会发送动作")
		if emitted.size() == 1:
			_check(emitted[0] == { "action": "declareOpenHand" }, "明牌动作体只包含 declareOpenHand")

	var declare_result: Dictionary = server.handle_action({
		"roomCode": code,
		"playerId": landlord_id,
		"action": "declareOpenHand",
	})
	_check(bool(declare_result.get("ok", false)), "服务器接受明牌请求")
	_check(int(room.multiplier) == 2 and room.roundScore == 20, "明牌后倍率与总分各翻倍")
	table.update_state(State.build_state(room, landlord_id))
	await process_frame
	_check(_find_button(table.get("_actions"), "明牌 ×2") == null, "已明牌后隐藏明牌按钮")

	var observer_id := ""
	for player_id in room.players:
		if str(player_id) != landlord_id and not bool(room.players[player_id].get("isBot", false)):
			observer_id = str(player_id)
			break
	table.update_state(State.build_state(room, observer_id))
	await process_frame
	var open_panel: Control = null
	for panel in table.get("_seat_layer").get_children():
		if int(panel.get_meta("seat", -1)) == int(room.seat_of(landlord_id)):
			open_panel = panel
			break
	_check(open_panel != null, "观察者能看到明牌者席位")
	if open_panel != null:
		_check(_node_text_contains(open_panel, "明"), "明牌者席位显示明牌标记")
		_check(_node_text_contains(open_panel, "积分"), "明牌者席位仍显示积分")
		table.call("_show_open_hand", int(room.seat_of(landlord_id)), open_panel)
		var popup: PanelContainer = table.get("_open_hand_popup")
		var cards_box: HBoxContainer = table.get("_open_hand_cards")
		_check(popup.visible, "悬停明牌席位时浮层可见")
		_check(cards_box.get_child_count() == room.hands[int(room.seat_of(landlord_id))].size(),
			"浮层渲染明牌者全部手牌")
		_check(popup.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层不截获鼠标事件")
		_check(cards_box.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层牌区不截获鼠标事件")
		for card_view in cards_box.get_children():
			_check(card_view.mouse_filter == Control.MOUSE_FILTER_IGNORE, "浮层卡牌不截获鼠标事件")
		table.call("_hide_open_hand")
		_check(not popup.visible, "离开席位后浮层隐藏")

	# 地主底色/边框必须保持地主橙色，不被明牌状态覆盖。
	var landlord_panel: Control = null
	for panel in table.get("_seat_layer").get_children():
		if int(panel.get_meta("seat", -1)) == int(room.seat_of(landlord_id)):
			landlord_panel = panel
			break
	if landlord_panel != null:
		var style = landlord_panel.get_theme_stylebox("panel")
		_check(style is StyleBoxFlat and style.border_color == UiTheme.LANDLORD,
			"地主明牌后仍使用橙色边框")
	table.queue_free()

	# 第一手打出后，按钮彻底消失。
	var actor_id := str(room.seats[int(room.turnSeat)])
	var hand: Array = room.hands[int(room.turnSeat)]
	if not hand.is_empty():
		var play_result: Dictionary = server.handle_action({
			"roomCode": code,
			"playerId": actor_id,
			"action": "play",
			"cardIds": [hand[hand.size() - 1].id],
		})
		if bool(play_result.get("ok", false)):
			var second_table = TableScene.instantiate()
			root.add_child(second_table)
			second_table.update_state(State.build_state(room, actor_id))
			await process_frame
			_check(_find_button(second_table.get("_actions"), "明牌 ×2") == null,
				"本局首手打出后不再显示明牌按钮")
			second_table.queue_free()

func _child_count(node) -> int:
	if node == null:
		return 0
	return node.get_child_count()


func _card_count(table) -> int:
	var hand = table.get("_hand_view")
	if hand == null:
		return 0
	return _array_size(hand.get("_views"))


func _landlord_seat_is_highlighted(table) -> bool:
	var seat_layer = table.get("_seat_layer")
	if seat_layer == null:
		return false
	var saw_landlord := false
	for panel in seat_layer.get_children():
		var style = panel.get_theme_stylebox("panel")
		if style is StyleBoxFlat and style.border_color == UiTheme.LANDLORD:
			saw_landlord = true
	return saw_landlord


func _hand_ranks_descending(table) -> bool:
	var hand = table.get("_hand_view")
	if hand == null:
		return false
	var views: Array = hand.get("_views")
	for index in range(1, views.size()):
		if int(views[index - 1].card.get("rank", 0)) < int(views[index].card.get("rank", 0)):
			return false
	return true


func _array_size(value) -> int:
	if typeof(value) != TYPE_ARRAY:
		return 0
	return value.size()

func _node_text_contains(node, needle: String) -> bool:
	if node is Label and str(node.text).contains(needle):
		return true
	for child in node.get_children():
		if _node_text_contains(child, needle):
			return true
	return false


func _status_lines_are_single_line(table) -> bool:
	var lines = table.get("_status_lines")
	if typeof(lines) != TYPE_ARRAY or lines.size() != 3:
		return false
	for line in lines:
		if line is Label and str(line.text).contains("\n"):
			return false
	return true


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


func _check_counter_remaining_explicit(table, deck_count: int, room) -> void:
	var counter_grid = table.get("_counter_grid")
	if counter_grid == null or counter_grid.get_child_count() != 15:
		_check(false, "记牌器包含 15 个点数")
		return
	var big_text := "%s " % Cards.rank_label(17) + _join_label_text(counter_grid.get_child(0))
	var normal_text := "%s " % Cards.rank_label(3) + _join_label_text(counter_grid.get_child(14))
	var expected_big := deck_count
	var expected_normal := deck_count * 4
	_check(big_text.contains("0 /") and big_text.contains(str(expected_big)),
		"记牌器按已出 / 剩余显示（大王 0 / %d）" % expected_big)
	_check(normal_text.contains("0 /") and normal_text.contains(str(expected_normal)),
		"记牌器按已出 / 剩余显示（3：0 / %d）" % expected_normal)


func _check_counter_json_keys(table) -> void:
	var counter_grid = table.get("_counter_grid")
	if counter_grid == null or counter_grid.get_child_count() != 15:
		_check(false, "JSON 记牌器回归：记牌器包含 15 个点数")
		return
	var k_text := _join_label_text(counter_grid.get_child(4))
	_check(k_text.contains("2 /\n2"), "JSON 字符串键能正确显示 K：已出 2 / 剩余 2")


func _join_label_text(node) -> String:
	var parts: Array = []
	for child in node.get_children():
		if child is Label:
			parts.append(str(child.text))
	return " ".join(parts)
