extends Control
## 牌桌界面：固定结构在 table.tscn 中编辑，脚本负责状态绑定、动态牌面与网络动作。

signal action_requested(body: Dictionary)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const CardView = preload("res://scripts/ui/card_view.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const Cards = preload("res://scripts/core/cards.gd")

const PHASE_TEXT: Dictionary = {
	"waiting": "等待开局",
	"landlordAssignment": "地主标记 · 指定地主",
	"landlordCardSelection": "地主标记 · 挑选地主牌",
	"firstPlayerSelection": "地主标记 · 决定先手",
	"bidding": "叫分",
	"playing": "出牌中",
	"ended": "本局结束",
}

var state: Dictionary = {}
var _last_seq := 0
var _selected_ids: Array = []
var _pending_play_ids: Array = []
var _play_button: Button = null
var _preview_deadline := 0
var _preview_server_deadline := 0
var _preview_base_text := ""

@onready var _room_label: Label = %RoomLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _latency_label: Label = %LatencyLabel
@onready var _opponents: GridContainer = %Opponents
@onready var _counter_grid: GridContainer = %CounterGrid
@onready var _status_lines: Array = [%StatusLine1, %StatusLine2, %StatusLine3]
@onready var _bottom_row: HBoxContainer = %BottomRow
@onready var _bottom_box: HBoxContainer = %BottomBox
@onready var _played_name: Label = %PlayedName
@onready var _played_row: HBoxContainer = %PlayedRow
@onready var _played_combo: Label = %PlayedCombo
@onready var _turn_prompt: Label = %TurnPrompt
@onready var _group_box: VBoxContainer = %GroupBox
@onready var _settlement_box: VBoxContainer = %SettlementBox
@onready var _combo_box: VBoxContainer = %ComboBox
@onready var _history_log: RichTextLabel = %HistoryLog
@onready var _chat_log: VBoxContainer = %ChatLog
@onready var _chat_input: LineEdit = %ChatInput
@onready var _chat_send_button: Button = %ChatSendButton
@onready var _hand_view: HandView = %HandView
@onready var _hand_hint: Label = %HandHint
@onready var _preview_bar: HBoxContainer = %PreviewBar
@onready var _preview_label: Label = %PreviewLabel
@onready var _cancel_preview_btn: Button = %CancelPreviewButton
@onready var _actions: HFlowContainer = %ActionRow
@onready var _tip_label: Label = %TipLabel
@onready var _test_box: VBoxContainer = %TestBox
@onready var _test_panel: PanelContainer = %TestPanel
@onready var _leave_button: Button = %LeaveButton

var _test_built := false
var _test_controls: Dictionary = {}
var _history_text := ""


func _ready() -> void:
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())
	_chat_send_button.pressed.connect(_send_chat)
	_chat_input.text_submitted.connect(func(_text: String) -> void: _send_chat())
	_cancel_preview_btn.pressed.connect(func() -> void: _send({ "action": "toggleAutoPlay", "enabled": false }))
	_hand_view.selection_changed.connect(_on_selection_changed)
	set_process(true)


# ---------------------------------------------------------------------------
# 状态刷新
# ---------------------------------------------------------------------------

func update_state(new_state: Dictionary) -> void:
	state = new_state
	if bool(state.get("historyReset", false)):
		_last_seq = 0
		_history_text = ""
		if _history_log != null:
			_history_log.text = ""
	_append_history(state.get("history", []))
	_refresh_topbar()
	_refresh_counter()
	_refresh_opponents()
	_refresh_status()
	_refresh_bottom_and_groups()
	_refresh_played()
	_refresh_settlement()
	_refresh_hand()
	_refresh_chat()
	_refresh_test_panel()
	_refresh_preview()
	_refresh_actions()


func set_latency(ms: int) -> void:
	if _latency_label != null:
		_latency_label.text = "延迟 %d ms" % ms if ms >= 0 else "延迟 --"


func set_status_line(text: String, is_error: bool = false) -> void:
	if _tip_label == null:
		return
	_tip_label.text = text
	_tip_label.add_theme_color_override("font_color", UiTheme.DANGER if is_error else UiTheme.MUTED)


func handle_result(action: String, data: Dictionary) -> void:
	if action == "recommend":
		_apply_recommendation(data.get("recommendation"))
	elif action == "addBots":
		set_status_line("已添加 %d 个 AI" % int(data.get("added", 0)))
	elif action == "setTestConfig":
		set_status_line("测试配置已更新")
		_test_built = false


func handle_error(action: String, message: String, details: Dictionary) -> void:
	set_status_line(message, true)
	if action == "play" and details.has("combos"):
		_pending_play_ids = _selected_ids.duplicate()
		_show_combo_choices(details["combos"])


func _apply_recommendation(recommendation) -> void:
	if recommendation == null or typeof(recommendation) != TYPE_DICTIONARY:
		set_status_line("当前没有可用的 AI 建议")
		return
	var data: Dictionary = recommendation
	var label := str(data.get("label", ""))
	match str(data.get("action", "")):
		"play":
			var ids: Array = []
			for card in data.get("cards", []):
				if typeof(card) == TYPE_DICTIONARY:
					ids.append(str(card.get("id", "")))
			_hand_view.set_selection(ids)
			set_status_line("AI 建议出牌：%s" % label)
		"pass":
			_hand_view.clear_selection()
			set_status_line("AI 建议：不要")
		"claimGroup":
			set_status_line("AI 建议选第 %d 组地主牌" % (int(data.get("groupIndex", 0)) + 1))
		"firstPlayer":
			set_status_line("AI 建议：%s" % label)
		_:
			set_status_line("AI 建议：%s" % label)


func _refresh_topbar() -> void:
	var mode: Dictionary = state.get("mode", {})
	_room_label.text = "房间 %s" % str(state.get("roomCode", ""))
	var round_value := int(state.get("round", 0))
	_mode_label.text = "%s · 第 %d 局" % [str(mode.get("name", "")), maxi(1, round_value)]
	var phase := str(state.get("phase", "waiting"))
	_phase_label.text = str(PHASE_TEXT.get(phase, phase))


func _refresh_counter() -> void:
	if _counter_grid == null:
		return
	var counts: Dictionary = state.get("playedCounts", {})
	var decks := int((state.get("mode", {}) as Dictionary).get("deckCount", 1))
	var order: Array = [17, 16, 15, 14, 13, 12, 11, 10, 9, 8, 7, 6, 5, 4, 3]
	var cells: Array = []
	for rank in order:
		var total: int = decks if int(rank) >= 16 else decks * 4
		var played := int(counts.get(rank, 0))
		var left: int = maxi(0, total - played)
		cells.append([int(rank), total, played, left])
	if cells.size() == _counter_grid.get_child_count() and _counter_grid.get_meta("key", 0) == str(cells):
		return
	_counter_grid.set_meta("key", str(cells))
	for child in _counter_grid.get_children():
		child.queue_free()
	for cell in cells:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 0)
		var left: int = cell[3]
		var color: Color = UiTheme.ACCENT_2 if left == 0 else UiTheme.TEXT
		box.add_child(UiTheme.make_label(Cards.rank_label(cell[0]), 13, color))
		box.add_child(UiTheme.make_label("%d/%d" % [cell[2], left], 10,
			UiTheme.ACCENT_2 if left == 0 else UiTheme.MUTED))
		_counter_grid.add_child(box)


func _refresh_opponents() -> void:
	for child in _opponents.get_children():
		child.queue_free()
	var viewer_seat := int(state.get("viewerSeat", -1))
	var can_manage := bool(state.get("canManageRoom", false))
	var phase := str(state.get("phase", ""))
	var turn_seat = state.get("turnSeat")
	var bid_turn = state.get("bidTurnSeat")
	for player in state.get("players", []):
		if bool(player.get("empty", false)):
			_opponents.add_child(_empty_seat_panel(int(player.get("seat", 0)), can_manage))
			continue
		var seat := int(player.get("seat", 0))
		if seat == viewer_seat:
			continue
		_opponents.add_child(_opponent_panel(player, turn_seat, bid_turn, can_manage, phase))
	_opponents.columns = 4 if _opponents.get_child_count() > 3 else 3


func _opponent_panel(player: Dictionary, turn_seat, bid_turn, can_manage: bool, phase: String) -> Control:
	var seat := int(player.get("seat", 0))
	var is_turn: bool = turn_seat != null and int(turn_seat) == seat
	var border: Color = UiTheme.ACCENT if is_turn else UiTheme.LINE_SOFT
	var panel := UiTheme.make_panel(UiTheme.panel_style(
		UiTheme.PANEL_2 if not is_turn else UiTheme.PANEL_3, border, 10, 2 if is_turn else 1))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 6)
	head.add_child(UiTheme.make_label("%d · %s" % [seat + 1, str(player.get("name", "?"))], 14, UiTheme.TEXT))
	var role := "地主" if bool(player.get("isLandlord", false)) else "农民"
	var role_color: Color = UiTheme.ACCENT if bool(player.get("isLandlord", false)) else UiTheme.ACCENT_2
	head.add_child(UiTheme.make_label(role, 11, role_color))
	if bool(player.get("isBot", false)):
		head.add_child(UiTheme.make_label("AI", 11, UiTheme.MUTED))
	head.add_child(_spacer())
	if can_manage and not bool(player.get("isBot", false)) and (phase == "waiting" or phase == "ended"):
		var kick := UiTheme.make_button("移出")
		kick.theme_type_variation = &"GhostButton"
		kick.add_theme_font_size_override("font_size", 11)
		kick.pressed.connect(func() -> void: _send({ "action": "adminKick", "seat": seat }))
		head.add_child(kick)
	box.add_child(head)

	var info := "剩 %d 张 · %s 分" % [int(player.get("cardCount", 0)), _format_score(player.get("score", 0))]
	var info_label := UiTheme.make_label(info, 12, UiTheme.TEXT if bool(player.get("connected", true)) else UiTheme.DANGER)
	box.add_child(info_label)

	var extras: PackedStringArray = []
	var bids: Array = state.get("bids", [])
	var bid_value = bids[seat] if seat < bids.size() else null
	if bid_value != null:
		extras.append("叫 %s" % ("不叫" if int(bid_value) == 0 else "%d 分" % int(bid_value)))
	if bool(player.get("isLandlord", false)):
		extras.append("名额 %d" % int(player.get("landlordEntitlement", 0)))
	if int(player.get("markerCount", 0)) > 0:
		extras.append("标记 x%d" % int(player.get("markerCount", 0)))
	if player.get("finishedPosition") != null:
		extras.append("第 %d 名" % int(player["finishedPosition"]))
	if bid_turn != null and int(bid_turn) == seat and phase == "bidding":
		extras.append("等待叫分")
	if not extras.is_empty():
		box.add_child(UiTheme.make_label(" · ".join(extras), 11, UiTheme.MUTED))
	return panel


func _empty_seat_panel(seat: int, can_manage: bool) -> Control:
	var panel := UiTheme.make_panel(UiTheme.panel_style(UiTheme.BG_2, UiTheme.LINE_SOFT, 10))
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	box.add_child(UiTheme.make_label("%d · 空位" % [seat + 1], 14, UiTheme.MUTED))
	if can_manage:
		var add_bot := UiTheme.make_button("添加 AI")
		add_bot.theme_type_variation = &"GhostButton"
		add_bot.add_theme_font_size_override("font_size", 11)
		add_bot.pressed.connect(func() -> void: _send({ "action": "addBots" }))
		box.add_child(add_bot)
	return panel


func _refresh_status() -> void:
	var mode: Dictionary = state.get("mode", {})
	var landlord_names: PackedStringArray = []
	for player in state.get("players", []):
		if bool(player.get("isLandlord", false)):
			landlord_names.append(str(player.get("name", "")))
	var landlord_text := "、".join(landlord_names) if not landlord_names.is_empty() else "未确定"
	var turn = state.get("turnSeat")
	var bid_turn = state.get("bidTurnSeat")
	var pending = state.get("pendingAssignmentSeat")
	var current := "—"
	if turn != null:
		current = "%s 出牌" % _seat_name(int(turn))
	elif bid_turn != null:
		current = "%s 叫分" % _seat_name(int(bid_turn))
	elif pending != null:
		current = "%s 指定地主" % _seat_name(int(pending))
	_status_lines[0].text = "地主：%s\n地主名额：%s" % [landlord_text, str(mode.get("landlordSlots", 1))]
	_status_lines[1].text = "当前：%s\n地主 %s/%s  ·  农民 %s/%s" % [
		current,
		str(state.get("landlordFinishedMarkers", 0)),
		str(state.get("landlordWinNeed", "?")),
		str(state.get("farmerFinishedCount", 0)),
		str(state.get("farmerWinNeed", "?")),
	]
	_status_lines[2].text = "总分 %s  ·  倍率 x%s\n炸弹 %d  ·  胜者 %s" % [
		_format_score(state.get("baseScore", 0)),
		_format_score(state.get("multiplier", 1)),
		int(state.get("bombCount", 0)),
		_seat_name(int(state.get("winnerSeat", -1))) if state.get("winnerSeat") != null else "—",
	]


func _refresh_bottom_and_groups() -> void:
	for child in _bottom_row.get_children():
		child.queue_free()
	var bottom_cards: Array = state.get("bottomCards", [])
	_bottom_box.visible = not bottom_cards.is_empty()
	for card in bottom_cards:
		_bottom_row.add_child(_mini_card(card))

	for child in _group_box.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var groups: Array = state.get("landlordGroups", [])
	var show_groups := phase == "landlordCardSelection" and not groups.is_empty()
	_group_box.visible = show_groups
	if not show_groups:
		return
	var my_picks := 0
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == int(state.get("viewerSeat", -1)):
			my_picks = int(player.get("pendingGroupPicks", 0))
	_group_box.add_child(UiTheme.make_label(
		"你的地主牌名额还剩 %d 个，请选择牌组" % my_picks, 13, UiTheme.ACCENT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for group in groups:
		row.add_child(_group_panel(group, my_picks))
	_group_box.add_child(row)


func _group_panel(group: Dictionary, my_picks: int) -> Control:
	var panel := UiTheme.make_panel(UiTheme.panel_style(UiTheme.BG_2, UiTheme.LINE_SOFT, 9))
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 2)
	for card in group.get("cards", []):
		cards_row.add_child(_mini_card(card))
	box.add_child(cards_row)
	var claimed = group.get("claimedBy")
	if claimed != null:
		box.add_child(UiTheme.make_label("已被 %s 选走" % _seat_name(int(claimed)), 11, UiTheme.MUTED))
	else:
		var claim := UiTheme.make_button("选这组")
		claim.add_theme_font_size_override("font_size", 12)
		claim.disabled = my_picks <= 0
		var group_id := str(group.get("id", ""))
		claim.pressed.connect(func() -> void: _send({ "action": "claimLandlordGroup", "groupId": group_id }))
		box.add_child(claim)
	return panel


func _refresh_played() -> void:
	for child in _played_row.get_children():
		child.queue_free()
	var cards: Array = state.get("currentCards", [])
	var last_seat = state.get("lastPlaySeat")
	if cards.is_empty():
		_played_name.text = "本轮未开牌"
		_played_combo.text = ""
	else:
		_played_name.text = "%s 出牌" % _seat_name(int(last_seat)) if last_seat != null else "出牌"
		for card in cards:
			_played_row.add_child(_mini_card(card))
		var combo: Dictionary = state.get("currentCombo", {}) if state.get("currentCombo") != null else {}
		_played_combo.text = str(combo.get("label", ""))
	var my_turn := state.get("turnSeat") != null and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	_turn_prompt.text = "轮到你了" if my_turn else ""
	_turn_prompt.visible = my_turn


func _refresh_settlement() -> void:
	for child in _settlement_box.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var settlement = state.get("settlement")
	var show: bool = phase == "ended" and settlement != null and typeof(settlement) == TYPE_DICTIONARY
	_settlement_box.visible = show
	if not show:
		return
	var data: Dictionary = settlement
	var landlord_won := bool(data.get("landlordWon", false))
	_settlement_box.add_child(UiTheme.make_label(
		"本局结束：%s阵营获胜 ｜ 总分 %s ｜ 倍率 x%s" % [
			"地主" if landlord_won else "农民",
			_format_score(data.get("poolScore", 0)),
			_format_score(data.get("multiplier", 1)),
		], 15, UiTheme.ACCENT))
	var player_ids: Array = data.get("playerIds", [])
	var deltas: Array = data.get("deltas", [])
	var scores: Array = data.get("endScores", [])
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)
	for index in player_ids.size():
		var name := _player_name_by_id(str(player_ids[index]))
		var delta := float(deltas[index]) if index < deltas.size() else 0.0
		var score := float(scores[index]) if index < scores.size() else 0.0
		row.add_child(UiTheme.make_label(
			"%s %s%s（%s）" % [name, "+" if delta >= 0 else "", _format_score(delta), _format_score(score)],
			13, UiTheme.ACCENT_2 if delta >= 0 else UiTheme.DANGER))
	_settlement_box.add_child(row)


func _refresh_hand() -> void:
	var hand: Array = state.get("yourHand", [])
	var my_turn: bool = state.get("turnSeat") != null and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	_hand_view.set_cards(hand, my_turn and str(state.get("phase", "")) == "playing")
	_refresh_hand_hint()


func _refresh_hand_hint() -> void:
	var selected_count := _selected_ids.size()
	var viewer_seat := int(state.get("viewerSeat", -1))
	var role := "观战中"
	var name_text := ""
	var score_text := ""
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == viewer_seat:
			role = "地主" if bool(player.get("isLandlord", false)) else "农民"
			name_text = str(player.get("name", ""))
			score_text = _format_score(player.get("score", 0))
	var parts: PackedStringArray = []
	if name_text != "":
		parts.append("我：%s（%s）" % [name_text, role])
	var hand: Array = state.get("yourHand", [])
	parts.append("手牌 %d 张" % hand.size())
	if score_text != "":
		parts.append("积分 %s" % score_text)
	if bool(state.get("yourAutoPlay", false)):
		parts.append("AI 托管中")
	if selected_count > 0:
		parts.append("已选 %d 张" % selected_count)
	_hand_hint.text = " ｜ ".join(parts)


func _refresh_chat() -> void:
	for child in _chat_log.get_children():
		child.queue_free()
	var messages: Array = state.get("chatMessages", [])
	var start := maxi(0, messages.size() - 5)
	for index in range(start, messages.size()):
		var message: Dictionary = messages[index]
		var bubble := UiTheme.make_label("%s：%s" % [str(message.get("name", "")), str(message.get("text", ""))], 13, UiTheme.TEXT)
		bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		_chat_log.add_child(bubble)


func _refresh_test_panel() -> void:
	var editable := bool(state.get("canEditTestConfig", false))
	_test_panel.visible = editable
	if not editable:
		return
	if _test_built:
		return
	_test_built = true
	for child in _test_box.get_children():
		child.queue_free()
	_test_box.add_child(UiTheme.make_label("测试配置", 14, UiTheme.ACCENT))
	var config: Dictionary = state.get("testConfig", {}) if state.get("testConfig") != null else {}
	_test_controls["farmerHandCount"] = _make_option(["23", "24", "25", "26"], int(config.get("farmerHandCount", 25)) - 23)
	_test_controls["landlordWinNeed"] = _make_option(["地主需 1 名额", "地主需 2 名额"], int(config.get("landlordWinNeed", 1)) - 1)
	var farmer_need = config.get("farmerWinNeed")
	var farmer_index := 0
	if farmer_need != null and str(farmer_need) != "auto":
		farmer_index = maxi(0, int(farmer_need) - 2)
	_test_controls["farmerWinNeed"] = _make_option(["农民自动", "农民需 2 人", "农民需 3 人"], farmer_index)
	var visible_check := CheckBox.new()
	visible_check.text = "地主牌可见"
	visible_check.button_pressed = config.get("landlordCardsVisible", true) != false
	_test_controls["landlordCardsVisible"] = visible_check
	_test_box.add_child(_row_with_label("农民手牌", _test_controls["farmerHandCount"]))
	_test_box.add_child(_row_with_label("地主胜利", _test_controls["landlordWinNeed"]))
	_test_box.add_child(_row_with_label("农民胜利", _test_controls["farmerWinNeed"]))
	_test_box.add_child(visible_check)
	var apply := UiTheme.make_button("应用测试配置")
	apply.add_theme_font_size_override("font_size", 13)
	apply.pressed.connect(_apply_test_config)
	_test_box.add_child(apply)


func _apply_test_config() -> void:
	var farmer_opt: OptionButton = _test_controls["farmerHandCount"]
	var landlord_opt: OptionButton = _test_controls["landlordWinNeed"]
	var farmer_win_opt: OptionButton = _test_controls["farmerWinNeed"]
	var visible_check: CheckBox = _test_controls["landlordCardsVisible"]
	var farmer_win: Variant = "auto"
	if farmer_win_opt.selected == 1:
		farmer_win = 2
	elif farmer_win_opt.selected == 2:
		farmer_win = 3
	_send({
		"action": "setTestConfig",
		"config": {
			"farmerHandCount": 23 + farmer_opt.selected,
			"landlordWinNeed": 1 + landlord_opt.selected,
			"farmerWinNeed": farmer_win,
			"landlordCardsVisible": visible_check.button_pressed,
		},
	})


func _refresh_preview() -> void:
	var preview = state.get("autoPlayPreview")
	if preview == null or typeof(preview) != TYPE_DICTIONARY:
		_preview_bar.visible = false
		_preview_deadline = 0
		_preview_server_deadline = 0
		return
	var data: Dictionary = preview
	_preview_bar.visible = true
	var cards_text := ""
	for card in data.get("cards", []):
		if typeof(card) == TYPE_DICTIONARY:
			cards_text += str(card.get("display", "")) + " "
	var label := str(data.get("label", ""))
	if label == "":
		label = "不要" if str(data.get("action", "")) == "pass" else cards_text.strip_edges()
	else:
		label = "%s %s" % [label, cards_text.strip_edges()]
	_preview_base_text = "AI 已选牌：%s" % label.strip_edges()
	var server_deadline := int(data.get("deadline", 0))
	if server_deadline != _preview_server_deadline:
		_preview_server_deadline = server_deadline
		_preview_deadline = Time.get_ticks_msec() + int(data.get("remainingMs", 0))
	_update_preview_countdown()


func _update_preview_countdown() -> void:
	if _preview_label == null or not _preview_bar.visible:
		return
	if _preview_deadline <= 0:
		_preview_label.text = _preview_base_text
		return
	var remaining := _preview_deadline - Time.get_ticks_msec()
	if remaining <= 0:
		_preview_label.text = "%s ｜ 即将自动出牌……" % _preview_base_text
		return
	_preview_label.text = "%s ｜ %.1f 秒后自动出牌" % [_preview_base_text, float(remaining) / 1000.0]


func _refresh_actions() -> void:
	_play_button = null
	for child in _actions.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var viewer_seat := int(state.get("viewerSeat", -1))
	var my_turn: bool = state.get("turnSeat") != null and int(state.get("turnSeat", -1)) == viewer_seat

	if bool(state.get("canAutoPlay", false)):
		_actions.add_child(_toggle_button("AI 托管", bool(state.get("yourAutoPlay", false)), "toggleAutoPlay"))
	if bool(state.get("canKeepAutoPlay", false)):
		_actions.add_child(_toggle_button("保持托管", bool(state.get("yourKeepAutoPlay", false)), "toggleKeepAutoPlay"))

	if phase == "landlordAssignment" and state.get("pendingAssignmentSeat") != null \
			and int(state.get("pendingAssignmentSeat", -1)) == viewer_seat:
		var keep := UiTheme.make_button("自己保留全部名额", true)
		keep.pressed.connect(func() -> void: _send({ "action": "assignLandlord" }))
		_actions.add_child(keep)
		for player in state.get("players", []):
			if bool(player.get("empty", false)):
				continue
			var seat := int(player.get("seat", 0))
			if seat == viewer_seat or bool(player.get("isLandlord", false)) or int(player.get("markerCount", 0)) > 0:
				continue
			var assign := UiTheme.make_button("指定 %s" % str(player.get("name", "")))
			assign.pressed.connect(func() -> void:
				_send({ "action": "assignLandlord", "targetSeat": seat }))
			_actions.add_child(assign)

	if phase == "firstPlayerSelection":
		var is_landlord := false
		for player in state.get("players", []):
			if int(player.get("seat", -1)) == viewer_seat and bool(player.get("isLandlord", false)):
				is_landlord = true
		if is_landlord:
			_actions.add_child(UiTheme.make_label("决定谁先出牌：", 14, UiTheme.MUTED))
			for candidate in state.get("firstPlayerCandidates", []):
				var first_seat := int(candidate)
				var first_btn := UiTheme.make_button("由 %s 先出" % _seat_name(first_seat))
				first_btn.pressed.connect(func() -> void:
					_send({ "action": "selectFirstPlayer", "firstSeat": first_seat }))
				_actions.add_child(first_btn)

	if phase == "bidding" and state.get("bidTurnSeat") != null and int(state.get("bidTurnSeat", -1)) == viewer_seat:
		var bids: Array = state.get("bids", [])
		var already: bool = viewer_seat >= 0 and viewer_seat < bids.size() and bids[viewer_seat] != null
		if not already:
			var labels := [["不叫", 0], ["1 分", 1], ["2 分", 2], ["3 分", 3]]
			for item in labels:
				var score := int(item[1])
				var bid_btn := UiTheme.make_button(str(item[0]), score == 3)
				bid_btn.pressed.connect(func() -> void:
					_send({ "action": "bid", "score": score }))
				_actions.add_child(bid_btn)

	if phase == "playing" and my_turn:
		var play_btn := UiTheme.make_button("出牌", true)
		_play_button = play_btn
		play_btn.disabled = _selected_ids.is_empty()
		play_btn.pressed.connect(_send_play)
		_actions.add_child(play_btn)
		var pass_btn := UiTheme.make_button("不要")
		pass_btn.disabled = state.get("currentCombo") == null
		pass_btn.pressed.connect(func() -> void: _send({ "action": "pass" }))
		_actions.add_child(pass_btn)
		var hint_btn := UiTheme.make_button("AI 建议")
		hint_btn.theme_type_variation = &"GhostButton"
		hint_btn.pressed.connect(func() -> void: _send({ "action": "recommend" }))
		_actions.add_child(hint_btn)
		var clear_btn := UiTheme.make_button("清空选择")
		clear_btn.theme_type_variation = &"GhostButton"
		clear_btn.pressed.connect(func() -> void: _hand_view.clear_selection())
		_actions.add_child(clear_btn)
	elif phase == "playing":
		var wait_name := _seat_name(int(state.get("turnSeat", -1))) if state.get("turnSeat") != null else "其他玩家"
		_actions.add_child(UiTheme.make_label("等待 %s 出牌……" % wait_name, 14, UiTheme.MUTED))
	elif phase == "bidding" or phase == "landlordAssignment" or phase == "firstPlayerSelection":
		var waiting_name := "其他玩家"
		if phase == "bidding" and state.get("bidTurnSeat") != null:
			waiting_name = _seat_name(int(state.get("bidTurnSeat", -1)))
		elif phase == "landlordAssignment" and state.get("pendingAssignmentSeat") != null:
			waiting_name = _seat_name(int(state.get("pendingAssignmentSeat", -1)))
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
		_actions.add_child(UiTheme.make_label(
			"等待 %s %s……" % [waiting_name, str(action_wait.get(phase, ""))], 14, UiTheme.MUTED))

	if (phase == "waiting" or phase == "ended") and bool(state.get("canManageRoom", false)):
		var add_ai := UiTheme.make_button("添加 AI")
		add_ai.theme_type_variation = &"GhostButton"
		add_ai.pressed.connect(func() -> void: _send({ "action": "addBots" }))
		_actions.add_child(add_ai)
	if bool(state.get("canSwitchSeat", false)):
		var switch_btn := UiTheme.make_button("换到空位")
		switch_btn.theme_type_variation = &"GhostButton"
		switch_btn.pressed.connect(_send_move_seat)
		_actions.add_child(switch_btn)

	if phase == "ended":
		if bool(state.get("canRestart", false)):
			var restart := UiTheme.make_button("开始下一局", true)
			restart.pressed.connect(func() -> void: _send({ "action": "restart" }))
			_actions.add_child(restart)
		else:
			_actions.add_child(UiTheme.make_label("等待主机开始下一局……", 14, UiTheme.MUTED))
	elif phase == "waiting" and bool(state.get("canStart", false)):
		var start := UiTheme.make_button("开始游戏", true)
		start.pressed.connect(func() -> void: _send({ "action": "start" }))
		_actions.add_child(start)
	elif phase == "waiting":
		var mode: Dictionary = state.get("mode", {})
		var online := 0
		for player in state.get("players", []):
			if not bool(player.get("empty", false)):
				online += 1
		_actions.add_child(UiTheme.make_label(
			"等待玩家：%d / %d" % [online, int(mode.get("playerCount", 0))], 14, UiTheme.MUTED))


func _show_combo_choices(combos: Array) -> void:
	for child in _combo_box.get_children():
		child.queue_free()
	if combos.is_empty():
		return
	_combo_box.add_child(UiTheme.make_label("这组牌有多种解释，请选择牌型：", 13, UiTheme.ACCENT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for combo in combos:
		if typeof(combo) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = combo
		var text := str(item.get("label", item.get("type", "")))
		if not bool(item.get("beatsCurrent", true)):
			text += "（压不过）"
		var combo_btn := UiTheme.make_button(text)
		combo_btn.disabled = not bool(item.get("beatsCurrent", true))
		var key := str(item.get("key", ""))
		combo_btn.pressed.connect(func() -> void: _send_play_with_key(key))
		row.add_child(combo_btn)
	_combo_box.add_child(row)


func _send_play() -> void:
	_pending_play_ids = _selected_ids.duplicate()
	_send({ "action": "play", "cardIds": _selected_ids })
	_combo_box_clear()


func _send_play_with_key(key: String) -> void:
	if _pending_play_ids.is_empty():
		return
	_send({ "action": "play", "cardIds": _pending_play_ids, "declaredKey": key })
	_combo_box_clear()


func _send_move_seat() -> void:
	for player in state.get("players", []):
		if bool(player.get("empty", false)):
			_send({ "action": "moveSeat", "targetSeat": int(player.get("seat", 0)) })
			return


func _combo_box_clear() -> void:
	for child in _combo_box.get_children():
		child.queue_free()


func _send_chat() -> void:
	if _chat_input == null:
		return
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	_chat_input.text = ""
	_send({ "action": "chat", "text": text })


func _on_selection_changed(ids: Array) -> void:
	_selected_ids = ids
	if state.has("yourHand"):
		_refresh_hand_hint()
	_refresh_play_button()


func _refresh_play_button() -> void:
	if is_instance_valid(_play_button):
		_play_button.disabled = _selected_ids.is_empty()


func _process(_delta: float) -> void:
	_update_preview_countdown()


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

func _send(body: Dictionary) -> void:
	action_requested.emit(body)


func _toggle_button(title: String, is_on: bool, action: String) -> Button:
	var button := UiTheme.make_button("%s：%s" % [title, "开" if is_on else "关"], is_on)
	button.pressed.connect(func() -> void: _send({ "action": action, "enabled": not is_on }))
	return button


func _mini_card(card) -> Control:
	if typeof(card) != TYPE_DICTIONARY:
		return UiTheme.make_label("?", 13, UiTheme.TEXT)
	var view := CardView.new()
	view.configure(card, false, Vector2(42, 62))
	return view


func _make_option(items: Array, selected: int) -> OptionButton:
	var option := OptionButton.new()
	for text in items:
		option.add_item(str(text))
	option.selected = clampi(selected, 0, items.size() - 1)
	option.add_theme_font_size_override("font_size", 12)
	return option


func _row_with_label(title: String, control: Control) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(UiTheme.make_label(title, 12, UiTheme.MUTED))
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


func _append_history(entries: Array) -> void:
	if _history_log == null:
		return
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = entry
		var seq := int(data.get("seq", 0))
		if seq <= _last_seq:
			continue
		_last_seq = seq
		_history_text += str(data.get("text", "")) + "\n"
	_history_log.text = _history_text if not _history_text.is_empty() else "等待开局……"


func _seat_name(seat: int) -> String:
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == seat:
			return str(player.get("name", "座位 %d" % (seat + 1)))
	return "座位 %d" % (seat + 1)


func _player_name_by_id(player_id: String) -> String:
	for player in state.get("players", []):
		if str(player.get("id", "")) == player_id:
			return str(player.get("name", player_id))
	return player_id


func _format_score(value) -> String:
	var number := float(value) if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT else 0.0
	if absf(number - roundf(number)) < 0.0001:
		return str(int(roundf(number)))
	return "%.1f" % number


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer
