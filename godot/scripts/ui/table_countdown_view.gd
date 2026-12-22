extends RefCounted
## 回合与托管预览倒计时：只负责节点显示和本地时间换算，不提交动作。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const Store = preload("res://scripts/ui/art_asset_store.gd")


static func _active_deadline(state: Dictionary) -> Dictionary:
	var phase := str(state.get("phase", ""))
	if phase == "playing":
		var deadline := int(state.get("turnDeadline", 0))
		if state.get("turnSeat") == null or deadline <= 0:
			return {}
		return {
			"deadline": deadline,
			"remainingMs": int(state.get("turnRemainingMs", 0)),
			"timeoutMs": maxi(1, int(state.get("turnTimeoutMs", 30000))),
			"phase": phase,
		}
	if phase == "landlordCardSelection" or phase == "postLandlordDecision":
		var deadline := int(state.get("phaseDeadline", 0))
		if deadline <= 0:
			return {}
		return {
			"deadline": deadline,
			"remainingMs": int(state.get("phaseRemainingMs", 0)),
			"timeoutMs": maxi(1, int(state.get("phaseTimeoutMs", 20000 if phase == "landlordCardSelection" else 5000))),
			"phase": phase,
		}
	return {}


static func sync_turn(
	panel: PanelContainer,
	prompt: Label,
	seconds_label: Label,
	bar: ProgressBar,
	timeout_ms: int,
	state: Dictionary,
	seat_name: Callable,
	client_deadline: int,
	last_server_deadline: int
) -> Dictionary:
	var active := _active_deadline(state)
	if active.is_empty():
		panel.visible = false
		return { "clientDeadline": 0, "serverDeadline": 0, "timeoutMs": 0 }
	var server_deadline := int(active["deadline"])
	var next_client := client_deadline
	if next_client <= 0 or server_deadline != last_server_deadline:
		next_client = Time.get_ticks_msec() + maxi(0, int(active["remainingMs"]))
	var effective_timeout := int(active["timeoutMs"])
	panel.visible = true
	update_turn(prompt, seconds_label, bar, effective_timeout, state, seat_name, next_client)
	return {
		"clientDeadline": next_client,
		"serverDeadline": server_deadline,
		"timeoutMs": effective_timeout,
	}


static func update_turn(
	prompt: Label,
	seconds_label: Label,
	bar: ProgressBar,
	timeout_ms: int,
	state: Dictionary,
	seat_name: Callable,
	client_deadline: int
) -> void:
	if client_deadline <= 0 or prompt == null or seconds_label == null or bar == null:
		return
	var active := _active_deadline(state)
	var effective_timeout := int(active.get("timeoutMs", timeout_ms)) if not active.is_empty() else timeout_ms
	var phase := str(active.get("phase", state.get("phase", "")))
	var remaining := maxi(0, client_deadline - Time.get_ticks_msec())
	var seconds := int(ceil(float(remaining) / 1000.0))
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	bar.value = clampf(float(remaining) / float(maxi(1, effective_timeout)), 0.0, 1.0) * 100.0
	if remaining <= 0:
		prompt.text = "超时处理中"
		seconds_label.text = "剩余 0 秒"
	elif phase == "landlordCardSelection":
		var viewer_seat := int(state.get("viewerSeat", -1))
		var pending := 0
		for player in state.get("players", []):
			if int(player.get("seat", -1)) == viewer_seat:
				pending = int(player.get("pendingGroupPicks", 0))
				break
		prompt.text = "请选择地主牌" if pending > 0 else "等待地主选牌"
		seconds_label.text = "剩余 %d 秒" % seconds
	elif phase == "postLandlordDecision":
		prompt.text = "请选择加倍 / 明牌"
		seconds_label.text = "剩余 %d 秒" % seconds
	elif my_turn:
		prompt.text = "轮到你了"
		seconds_label.text = "剩余 %d 秒" % seconds
	else:
		var name := "其他玩家"
		if state.get("turnSeat") != null:
			name = str(seat_name.call(int(state["turnSeat"])))
		prompt.text = "等待 %s" % name
		var viewer_is_landlord := false
		var active_is_landlord := false
		for player in state.get("players", []):
			if int(player.get("seat", -1)) == int(state.get("viewerSeat", -1)):
				viewer_is_landlord = bool(player.get("isLandlord", false))
			if state.get("turnSeat") != null and int(player.get("seat", -1)) == int(state.get("turnSeat", -1)):
				active_is_landlord = bool(player.get("isLandlord", false))
		prompt.add_theme_color_override("font_color",
			UiTheme.TABLE_ACCENT if Store.should_emphasize_team(active_is_landlord, viewer_is_landlord) else UiTheme.TABLE_TEXT)
		seconds_label.text = "剩余 %d 秒" % seconds
	if remaining > 0 and remaining <= int(effective_timeout / 3):
		seconds_label.text = "即将超时 · %d 秒" % seconds


static func sync_preview(
	bar: HBoxContainer,
	label: Label,
	state: Dictionary,
	server_deadline: int,
	client_deadline: int
) -> Dictionary:
	var preview = state.get("autoPlayPreview")
	if preview == null or typeof(preview) != TYPE_DICTIONARY:
		bar.visible = false
		return { "clientDeadline": 0, "serverDeadline": 0, "baseText": "" }
	var data: Dictionary = preview
	bar.visible = true
	var cards_text := ""
	for card in data.get("cards", []):
		if typeof(card) == TYPE_DICTIONARY:
			cards_text += str(card.get("display", "")) + " "
	var value := str(data.get("label", ""))
	if value == "":
		value = "不要" if str(data.get("action", "")) == "pass" else cards_text.strip_edges()
	else:
		value = "%s %s" % [value, cards_text.strip_edges()]
	var base_text := "AI 已选牌：%s" % value.strip_edges()
	var next_client := client_deadline
	var next_server := int(data.get("deadline", 0))
	if next_server != server_deadline or next_client <= 0:
		next_client = Time.get_ticks_msec() + int(data.get("remainingMs", 0))
	update_preview(label, bar, base_text, next_client)
	return {
		"clientDeadline": next_client,
		"serverDeadline": next_server,
		"baseText": base_text,
	}


static func update_preview(
	label: Label,
	bar: HBoxContainer,
	base_text: String,
	client_deadline: int
) -> void:
	if label == null or not bar.visible:
		return
	if client_deadline <= 0:
		label.text = base_text
		return
	var remaining := client_deadline - Time.get_ticks_msec()
	if remaining <= 0:
		label.text = "%s ｜ 即将自动出牌……" % base_text
		return
	label.text = "%s ｜ %.1f 秒后自动出牌" % [base_text, float(remaining) / 1000.0]