extends RefCounted
## 回合与托管预览倒计时：只负责节点显示和本地时间换算，不提交动作。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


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
	var phase := str(state.get("phase", ""))
	var server_deadline := int(state.get("turnDeadline", 0))
	if (phase != "playing" and phase != "openHand") \
			or server_deadline <= 0:
		panel.visible = false
		return { "clientDeadline": 0, "serverDeadline": 0 }
	var next_client := client_deadline
	if next_client <= 0 or server_deadline != last_server_deadline:
		next_client = Time.get_ticks_msec() + maxi(0, int(state.get("turnRemainingMs", 0)))
	panel.visible = true
	update_turn(prompt, seconds_label, bar, timeout_ms, state, seat_name, next_client)
	return {
		"clientDeadline": next_client,
		"serverDeadline": server_deadline,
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
	var remaining := maxi(0, client_deadline - Time.get_ticks_msec())
	var seconds := int(ceil(float(remaining) / 1000.0))
	var phase := str(state.get("phase", ""))
	var total_ms := maxi(1, timeout_ms)
	if phase == "openHand":
		total_ms = 10000
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	bar.value = clampf(float(remaining) / float(total_ms), 0.0, 1.0) * 100.0
	if remaining <= 0:
		prompt.text = "超时处理中" if phase != "openHand" else "明牌阶段结束"
		seconds_label.text = "剩余 0 秒"
	elif phase == "openHand":
		prompt.text = "明牌阶段（×2 倍率）"
		seconds_label.text = "剩余 %d 秒" % seconds
	elif my_turn:
		prompt.text = "轮到你了"
		seconds_label.text = "剩余 %d 秒" % seconds
	else:
		var name := "其他玩家"
		if state.get("turnSeat") != null:
			name = str(seat_name.call(int(state["turnSeat"])))
		prompt.text = "等待 %s" % name
		seconds_label.text = "剩余 %d 秒" % seconds
	var color := UiTheme.DANGER if remaining <= 10000 else UiTheme.ACCENT
	prompt.add_theme_color_override("font_color", color)
	seconds_label.add_theme_color_override("font_color", color)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(99)
	bar.add_theme_stylebox_override("fill", fill)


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