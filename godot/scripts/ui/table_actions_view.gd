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
	clear_selection: Callable,
	toggle_autoplay: Callable,
	experimental_ai: Array = []
) -> Button:
	for child in actions.get_children():
		actions.remove_child(child)
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var viewer_seat := int(state.get("viewerSeat", -1))
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == viewer_seat
	var play_button: Button = null
	if bool(state.get("isReplay", false)):
		actions.add_child(UiTheme.make_label("牌谱回放 · 使用控制条推进", 14, UiTheme.TABLE_MUTED))
		return null

	if bool(state.get("isSpectator", false)):
		return null

	var can_auto_play := bool(state.get("canAutoPlay", false))
	var can_keep := bool(state.get("canKeepAutoPlay", false))
	var auto_play := bool(state.get("yourAutoPlay", false))
	var keep_auto_play := bool(state.get("yourKeepAutoPlay", false))
	if can_auto_play:
		var auto_button: Button = toggle_autoplay.call("AI 托管", auto_play, "toggleAutoPlay")
		auto_button.tooltip_text = "由 AI 代打本局。关闭会同时取消跨局托管。"
		actions.add_child(auto_button)
	if can_keep and (auto_play or keep_auto_play or not can_auto_play):
		var keep_button: Button = toggle_autoplay.call("跨局托管", keep_auto_play, "toggleKeepAutoPlay")
		keep_button.tooltip_text = "下一局继续由 AI 代打。房主开启时也可自动开始下一局。"
		actions.add_child(keep_button)

	if phase == "landlordAssignment" \
			and state.get("pendingAssignmentSeat") != null \
			and int(state.get("pendingAssignmentSeat", -1)) == viewer_seat:
		var keep := UiTheme.make_table_button("自己保留全部名额", "primary")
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
			var assign := UiTheme.make_table_button("指定 %s" % str(player.get("name", "")))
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
			actions.add_child(UiTheme.make_label("决定谁先出牌：", 14, UiTheme.TABLE_MUTED))
			for candidate in state.get("firstPlayerCandidates", []):
				var first_seat := int(candidate)
				var first_btn := UiTheme.make_table_button(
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
				var bid_btn := UiTheme.make_table_button(str(item[0]), "primary" if score == 3 else "outline")
				bid_btn.pressed.connect(func() -> void:
					send_action.call({ "action": "bid", "score": score }))
				actions.add_child(bid_btn)

	if phase == "postLandlordDecision":
		actions.add_child(UiTheme.make_label("5 秒内选择，超时默认不加倍、不明牌", 13, UiTheme.TABLE_MUTED))
		var doubled := bool(state.get("yourDoubleCard", false))
		var double_btn := UiTheme.make_table_button("已加倍 ×2" if doubled else "加倍卡 ×2")
		double_btn.disabled = doubled or not bool(state.get("canUseDoubleCard", false))
		double_btn.tooltip_text = "本局总分与倍率各 ×2；可与明牌叠加"
		double_btn.pressed.connect(func() -> void:
			send_action.call({ "action": "useDoubleCard" }))
		actions.add_child(double_btn)
		var open_handed := bool(state.get("yourOpenHand", false))
		var open_btn := UiTheme.make_table_button("已明牌 ×2" if open_handed else "明牌 ×2")
		open_btn.disabled = open_handed or not bool(state.get("canDeclareOpenHand", false))
		open_btn.tooltip_text = "公开自己的手牌，本局总分与倍率各 ×2；可与加倍卡叠加"
		open_btn.pressed.connect(func() -> void:
			send_action.call({ "action": "declareOpenHand" }))
		actions.add_child(open_btn)

	if phase == "playing" and my_turn:
		play_button = UiTheme.make_table_button("出牌", "primary")
		play_button.disabled = selected_ids.is_empty()
		play_button.pressed.connect(func() -> void: send_play.call())
		actions.add_child(play_button)
		var pass_btn := UiTheme.make_table_button("不要")
		pass_btn.disabled = state.get("currentCombo") == null
		pass_btn.pressed.connect(func() -> void:
			clear_selection.call()
			send_action.call({ "action": "pass" }))
		actions.add_child(pass_btn)
		var hint_btn := UiTheme.make_table_button("提示", "soft")
		UiTheme.set_action_icon(hint_btn, [
			"    #####", "   ##   ##", "  ##     ##", "  ##     ##", "  ##     ##",
			"   ##   ##", "    ## ##", "    ## ##", "    #####", "     ###",
		])
		hint_btn.tooltip_text = "选择一组合法出牌；再次点击切换下一组"
		hint_btn.pressed.connect(func() -> void: send_hint.call())
		actions.add_child(hint_btn)
		var clear_btn := UiTheme.make_table_button("清空选择", "soft")
		UiTheme.set_action_icon(clear_btn, [
			"   ##   ##", "    ## ##", "     ###", "      #", "     ###", "    ## ##", "   ##   ##",
		])
		clear_btn.pressed.connect(func() -> void: clear_selection.call())
		actions.add_child(clear_btn)
	elif phase == "playing":
		var wait_name := str(seat_name.call(int(state.get("turnSeat", -1)))) \
			if state.get("turnSeat") != null else "其他玩家"
		actions.add_child(UiTheme.make_label(
			"等待 %s 出牌……" % wait_name,
			14,
			UiTheme.TABLE_MUTED
		))
	elif phase == "landlordCardSelection":
		actions.add_child(UiTheme.make_label(
			"等待地主选牌……",
			14,
			UiTheme.TABLE_MUTED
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
			UiTheme.TABLE_MUTED
		))

	if (phase == "waiting" or phase == "ended") and bool(state.get("canManageRoom", false)):
		var add_ai := UiTheme.make_table_button("添加经典AI")
		add_ai.tooltip_text = "用原始策略补齐空位"
		add_ai.pressed.connect(func() -> void:
			send_action.call({ "action": "addBots" }))
		actions.add_child(add_ai)
		var advanced := UiTheme.make_table_button("添加战术AI")
		advanced.tooltip_text = "用配合策略补齐空位，结合余牌推演、拦截和让牌"
		advanced.pressed.connect(func() -> void:
			send_action.call({ "action": "addBots", "aiLevel": "advanced" }))
		actions.add_child(advanced)
		for level in experimental_ai:
			var label := "添加 V3 AI" if level == "third" else "添加 V4 fix-1 AI"
			var button := UiTheme.make_table_button(label)
			button.pressed.connect(func() -> void:
				send_action.call({ "action": "addBots", "aiLevel": level }))
			actions.add_child(button)
		if phase == "waiting" and bool(state.get("canStart", false)):
			var ai_level := "fourth" if experimental_ai.has("fourth") else ("third" if experimental_ai.has("third") else "advanced")
			var ai_label := "V4 fix-1" if ai_level == "fourth" else ("V3" if ai_level == "third" else "战术")
			var ai_match := UiTheme.make_table_button("开启纯 AI 对局（%s）" % ai_label, "outline")
			ai_match.tooltip_text = "把房间内玩家转为对应 AI，当前玩家自动进入观战席"
			ai_match.pressed.connect(func() -> void:
				send_action.call({ "action": "enableAiMatch", "aiLevel": ai_level }))
			actions.add_child(ai_match)
	if phase == "waiting" or phase == "ended":
		var host_view := bool(state.get("canManageRoom", false))
		if not host_view and bool(state.get("canToggleReady", false)):
			var ready := bool(state.get("yourReady", false))
			var ready_button := UiTheme.make_table_button("取消准备" if ready else "准备", "outline" if ready else "primary")
			ready_button.tooltip_text = "准备后房主才能开始；点击可切换状态"
			ready_button.pressed.connect(func() -> void:
				send_action.call({ "action": "setReady", "ready": not ready }))
			actions.add_child(ready_button)
		elif phase == "ended":
			if bool(state.get("canRestart", false)):
				var restart := UiTheme.make_table_button("开始下一局", "primary")
				restart.pressed.connect(func() -> void:
					send_action.call({ "action": "restart" }))
				actions.add_child(restart)
			elif host_view:
				var mode: Dictionary = state.get("mode", {})
				var required := int(mode.get("playerCount", 0))
				var online := 0
				for player in state.get("players", []):
					if not bool(player.get("empty", false)):
						online += 1
				if online < required:
					actions.add_child(UiTheme.make_label(
						"等待玩家：%d / %d" % [online, required],
						14,
						UiTheme.TABLE_MUTED
					))
				else:
					actions.add_child(UiTheme.make_label(
						"等待其他玩家准备（%d/%d）" % [
							int(state.get("readyCount", 0)),
							int(state.get("readyRequired", maxi(0, required - 1))),
						],
						14,
						UiTheme.TABLE_MUTED
					))
			else:
				actions.add_child(UiTheme.make_label(
					"等待主机开始下一局……",
					14,
					UiTheme.TABLE_MUTED
				))
		elif bool(state.get("canStart", false)):
			var start := UiTheme.make_table_button("开始游戏", "primary")
			start.pressed.connect(func() -> void:
				send_action.call({ "action": "start" }))
			actions.add_child(start)
		elif host_view:
			var mode: Dictionary = state.get("mode", {})
			var required := int(mode.get("playerCount", 0))
			var online := 0
			for player in state.get("players", []):
				if not bool(player.get("empty", false)):
					online += 1
			if online < required:
				actions.add_child(UiTheme.make_label(
					"等待玩家：%d / %d" % [online, required],
					14,
					UiTheme.TABLE_MUTED
				))
			else:
				actions.add_child(UiTheme.make_label(
					"等待其他玩家准备（%d/%d）" % [
						int(state.get("readyCount", 0)),
						int(state.get("readyRequired", maxi(0, required - 1))),
					],
					14,
					UiTheme.TABLE_MUTED
				))
		else:
			actions.add_child(UiTheme.make_label(
				"等待房主开始游戏……",
				14,
				UiTheme.TABLE_MUTED
			))
	return play_button
