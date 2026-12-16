extends RefCounted
## 牌桌操作区构建：把状态快照映射为按钮或等待文案，不发送网络动作。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func build(
	actions: HFlowContainer,
	state: Dictionary,
	selected_ids: Array,
	seat_name: Callable,
	send_action: Callable,
	send_hint: Callable,
	send_play: Callable,
	send_move_seat: Callable,
	clear_selection: Callable,
	toggle_autoplay: Callable,
	send_gift: Callable = func(_seat: int) -> void: pass
) -> Button:
	for child in actions.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var viewer_seat := int(state.get("viewerSeat", -1))
	var viewer_id := str(state.get("viewerId", ""))
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == viewer_seat
	var play_button: Button = null

	if bool(state.get("canAutoPlay", false)):
		actions.add_child(toggle_autoplay.call(
			"AI 托管",
			bool(state.get("yourAutoPlay", false)),
			"toggleAutoPlay"
		))
	if bool(state.get("canKeepAutoPlay", false)):
		actions.add_child(toggle_autoplay.call(
			"保持托管",
			bool(state.get("yourKeepAutoPlay", false)),
			"toggleKeepAutoPlay"
		))

	if phase == "landlordAssignment" \
			and state.get("pendingAssignmentSeat") != null \
			and int(state.get("pendingAssignmentSeat", -1)) == viewer_seat:
		var keep := UiTheme.make_button("自己保留全部名额", true)
		keep.pressed.connect(func() -> void:
			send_action.call({ "action": "assignLandlord" }))
		actions.add_child(keep)
		for player in state.get("players", []):
			if bool(player.get("empty", false)):
				continue
			var seat := int(player.get("seat", 0))
			if seat == viewer_seat \
					or bool(player.get("isLandlord", false)) \
					or int(player.get("markerCount", 0)) > 0:
				continue
			var assign := UiTheme.make_button("指定 %s" % str(player.get("name", "")))
			assign.pressed.connect(func() -> void:
				send_action.call({ "action": "assignLandlord", "targetSeat": seat }))
			actions.add_child(assign)

	if phase == "firstPlayerSelection":
		var is_landlord := false
		for player in state.get("players", []):
			if int(player.get("seat", -1)) == viewer_seat \
					and bool(player.get("isLandlord", false)):
				is_landlord = true
		if is_landlord:
			actions.add_child(UiTheme.make_label("决定谁先出牌：", 14, UiTheme.MUTED))
			for candidate in state.get("firstPlayerCandidates", []):
				var first_seat := int(candidate)
				var first_btn := UiTheme.make_button(
					"由 %s 先出" % str(seat_name.call(first_seat))
				)
				first_btn.pressed.connect(func() -> void:
					send_action.call({ "action": "selectFirstPlayer", "firstSeat": first_seat }))
				actions.add_child(first_btn)

	if phase == "bidding" \
			and state.get("bidTurnSeat") != null \
			and int(state.get("bidTurnSeat", -1)) == viewer_seat:
		var bids: Array = state.get("bids", [])
		var already: bool = viewer_seat >= 0 \
			and viewer_seat < bids.size() \
			and bids[viewer_seat] != null
		if not already:
			var labels := [["不叫", 0], ["1 分", 1], ["2 分", 2], ["3 分", 3]]
			for item in labels:
				var score := int(item[1])
				var bid_btn := UiTheme.make_button(str(item[0]), score == 3)
				bid_btn.pressed.connect(func() -> void:
					send_action.call({ "action": "bid", "score": score }))
				actions.add_child(bid_btn)

	if bool(state.get("canDeclareOpenHand", false)):
		var open_btn := UiTheme.make_button("明牌 ×2")
		open_btn.theme_type_variation = &"GhostButton"
		open_btn.tooltip_text = "公开自己的当前手牌，本局总分与倍率各 ×2；仅限本局首次出牌前"
		open_btn.pressed.connect(func() -> void:
			send_action.call({ "action": "declareOpenHand" }))
		actions.add_child(open_btn)

	if phase == "playing" and my_turn:
		play_button = UiTheme.make_button("出牌", true)
		play_button.disabled = selected_ids.is_empty()
		play_button.pressed.connect(func() -> void: send_play.call())
		actions.add_child(play_button)
		var pass_btn := UiTheme.make_button("不要")
		pass_btn.disabled = state.get("currentCombo") == null
		pass_btn.pressed.connect(func() -> void:
			send_action.call({ "action": "pass" }))
		actions.add_child(pass_btn)
		var hint_btn := UiTheme.make_button("提示")
		hint_btn.theme_type_variation = &"GhostButton"
		hint_btn.tooltip_text = "选择一组合法出牌；再次点击切换下一组"
		hint_btn.pressed.connect(func() -> void: send_hint.call())
		actions.add_child(hint_btn)
		var clear_btn := UiTheme.make_button("清空选择")
		clear_btn.theme_type_variation = &"GhostButton"
		clear_btn.pressed.connect(func() -> void: clear_selection.call())
		actions.add_child(clear_btn)
	elif phase == "playing":
		var wait_name := str(seat_name.call(int(state.get("turnSeat", -1)))) \
			if state.get("turnSeat") != null else "其他玩家"
		actions.add_child(UiTheme.make_label(
			"等待 %s 出牌……" % wait_name,
			14,
			UiTheme.MUTED
		))
	elif phase == "bidding" or phase == "landlordAssignment" or phase == "firstPlayerSelection":
		var waiting_name := "其他玩家"
		if phase == "bidding" and state.get("bidTurnSeat") != null:
			waiting_name = str(seat_name.call(int(state.get("bidTurnSeat", -1))))
		elif phase == "landlordAssignment" and state.get("pendingAssignmentSeat") != null:
			waiting_name = str(seat_name.call(int(state.get("pendingAssignmentSeat", -1))))
		elif phase == "firstPlayerSelection":
			var landlords := 0
			for player in state.get("players", []):
				if bool(player.get("isLandlord", false)):
					landlords += 1
			waiting_name = "地主" if landlords > 0 else "其他玩家"
		var action_wait := {
			"bidding": "叫分",
			"landlordAssignment": "指定地主",
			"firstPlayerSelection": "决定先手",
		}
		actions.add_child(UiTheme.make_label(
			"等待 %s %s……" % [waiting_name, str(action_wait.get(phase, ""))],
			14,
			UiTheme.MUTED
		))

	if (phase == "waiting" or phase == "ended") and bool(state.get("canManageRoom", false)):
		var add_ai := UiTheme.make_button("添加 AI")
		add_ai.theme_type_variation = &"GhostButton"
		add_ai.pressed.connect(func() -> void:
			send_action.call({ "action": "addBots" }))
		actions.add_child(add_ai)
	if bool(state.get("canSwitchSeat", false)):
		var switch_btn := UiTheme.make_button("换座位")
		switch_btn.theme_type_variation = &"GhostButton"
		switch_btn.pressed.connect(func() -> void: send_move_seat.call())
		actions.add_child(switch_btn)

	# 送礼按钮：在对局中进行时且不为空
	var gift_items: Array = state.get("socialGiftItems", [])
	if not gift_items.is_empty() and viewer_id != "":
		for player in state.get("players", []):
			if bool(player.get("empty", false)):
				continue
			var seat := int(player.get("seat", -1))
			if seat < 0 or seat == viewer_seat:
				continue
			if str(player.get("id", "")) == viewer_id:
				continue
			var gift_btn := UiTheme.make_button("🎁 送 %s" % str(player.get("name", "?")))
			gift_btn.theme_type_variation = &"GhostButton"
			var target := seat
			gift_btn.pressed.connect(func() -> void: send_gift.call(target))
			actions.add_child(gift_btn)

	if phase == "ended":
		if bool(state.get("canRestart", false)):
			var restart := UiTheme.make_button("开始下一局", true)
			restart.pressed.connect(func() -> void:
				send_action.call({ "action": "restart" }))
			actions.add_child(restart)
		else:
			actions.add_child(UiTheme.make_label(
				"等待主机开始下一局……",
				14,
				UiTheme.MUTED
			))
	elif phase == "waiting" and bool(state.get("canStart", false)):
		var start := UiTheme.make_button("开始游戏", true)
		start.pressed.connect(func() -> void:
			send_action.call({ "action": "start" }))
		actions.add_child(start)
	elif phase == "waiting":
		var mode: Dictionary = state.get("mode", {})
		var online := 0
		for player in state.get("players", []):
			if not bool(player.get("empty", false)):
				online += 1
		actions.add_child(UiTheme.make_label(
			"等待玩家：%d / %d" % [online, int(mode.get("playerCount", 0))],
			14,
			UiTheme.MUTED
		))
	return play_button