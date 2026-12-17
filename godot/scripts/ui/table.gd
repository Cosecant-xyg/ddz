extends Control
## 牌桌主场景组合根：装配子场景、处理状态路由、弹窗、导出与兼容接口。
## 具体视图由 components/table/*.tscn 子场景负责，避免在代码里堆积节点创建逻辑。

signal action_requested(body: Dictionary)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableBoard = preload("res://scripts/ui/components/table_board.gd")
const TableHintController = preload("res://scripts/ui/table_hint_controller.gd")
const Util = preload("res://scripts/core/util.gd")

var state: Dictionary = {}
var _selected_ids: Array = []
var _pending_play_ids: Array = []
var _hint_controller := TableHintController.new()

var _modal_layer: Control = null
var _modal_panel: PanelContainer = null
var _modal_title: Label = null
var _modal_body: VBoxContainer = null
var _modal_mode := ""
var _archives: Array = []
var _archives_loaded := false
var _archives_count := -1
var _export_dialog: FileDialog = null
var _auto_hint_sent_key := ""

@onready var _top_bar = %TopBar
@onready var _table_board = %TableBoard
@onready var _left_rail = %LeftRail
@onready var _right_rail = %RightRail
@onready var _hand_panel = %HandPanel


func _ready() -> void:
	_top_bar.rules_requested.connect(_open_rules)
	_top_bar.scoreboard_requested.connect(_open_scoreboard)
	_top_bar.export_requested.connect(_open_export_dialog)
	_top_bar.leave_requested.connect(func() -> void: leave_requested.emit())

	_left_rail.test_config_submitted.connect(func(config: Dictionary) -> void:
		_send({ "action": "setTestConfig", "config": config }))

	_right_rail.chat_message_submitted.connect(_on_chat_message_submitted)

	_hand_panel.selection_changed.connect(_on_selection_changed)
	_hand_panel.auto_hint_toggled.connect(_on_auto_hint_toggled)
	_hand_panel.preview_cancel_requested.connect(
		func() -> void: _send({ "action": "toggleAutoPlay", "enabled": false })
	)

	_table_board.action_requested.connect(_send)
	_table_board.group_claim_requested.connect(func(group_id: String) -> void:
		_send({ "action": "claimLandlordGroup", "groupId": group_id }))
	_table_board.combo_choice_requested.connect(_send_play_with_key)

	_build_modal()
	set_process(true)


# ---------------------------------------------------------------------------
# 状态刷新与动作路由
# ---------------------------------------------------------------------------

func update_state(new_state: Dictionary) -> void:
	state = new_state
	_table_board.hide_open_hand()
	if bool(state.get("historyReset", false)):
		_right_rail.reset_history()
	_right_rail.append_history(state.get("history", []))

	_refresh_topbar()
	_refresh_counter()
	_table_board.render_state(state, _seat_name, _player_name_by_id, _format_score)
	_refresh_hand()
	_refresh_chat()
	_refresh_hand_inspect()
	_refresh_test_panel()
	_refresh_preview()
	_refresh_actions()
	_refresh_export_button()
	_maybe_auto_hint()


func set_latency(ms: int) -> void:
	_top_bar.set_latency(ms)


func set_status_line(text: String, is_error: bool = false) -> void:
	_hand_panel.set_tip(text, is_error)


func handle_result(action: String, data: Dictionary) -> void:
	if action == "recommend":
		_apply_hint(data.get("recommendation"))
	elif action == "addBots":
		set_status_line("已添加 %d 个 AI" % int(data.get("added", 0)))
	elif action == "setTestConfig":
		set_status_line("测试配置已更新")
		_left_rail.invalidate_test_panel()
	elif action == "archives":
		var received = data.get("archives")
		_archives = received if typeof(received) == TYPE_ARRAY else []
		_archives_loaded = true
		_archives_count = int(state.get("archiveCount", _archives.size()))
		if _modal_layer != null and _modal_layer.visible and _modal_mode == "scoreboard":
			_render_scoreboard()


func handle_error(action: String, message: String, details: Dictionary) -> void:
	set_status_line(message, true)
	if action == "play" and details.has("combos"):
		_pending_play_ids = _selected_ids.duplicate()
		_show_combo_choices(details["combos"])


func _send(body: Dictionary) -> void:
	action_requested.emit(body)


func _send_hint() -> void:
	_hint_controller.reset_if_context_changed(state)
	_send({ "action": "recommend", "hintIndex": _hint_controller.next_index })


## 返回已应用的提示序号；非出牌提示返回 -1。保留包装供现有 UI 测试调用。
func _apply_hint(hint) -> int:
	var result := _hint_controller.apply(hint)
	match str(result.get("selection", "none")):
		"select":
			_hand_panel.set_selection(result.get("cardIds", []))
		"clear":
			_hand_panel.clear_selection()
	set_status_line(str(result.get("message", "")), bool(result.get("isError", false)))
	return int(result.get("appliedIndex", -1))


func _reset_hint_cursor_if_needed() -> void:
	_hint_controller.reset_if_context_changed(state)


func _hint_key() -> String:
	return "%s|%s|%s|%s" % [
		str(state.get("phase", "")),
		str(state.get("turnSeat", "")),
		str(state.get("yourHand", []).size()),
		str(state.get("currentCombo", {}).get("key", "") if state.get("currentCombo") != null else ""),
	]


func _show_open_hand(seat: int, seat_panel: Control) -> void:
	_table_board.show_open_hand(seat, seat_panel)


func _hide_open_hand() -> void:
	_table_board.hide_open_hand()


func _refresh_topbar() -> void:
	_top_bar.render_state(state, _seat_name, _format_score)


func _refresh_counter() -> void:
	var decks := int((state.get("mode", {}) as Dictionary).get("deckCount", 1))
	_left_rail.render_counter(state.get("playedCounts", {}), decks)


func _refresh_hand() -> void:
	var hand: Array = state.get("yourHand", [])
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	_hand_panel.set_cards(
		hand,
		my_turn and str(state.get("phase", "")) == "playing"
	)
	_refresh_hand_hint()


func _refresh_hand_hint() -> void:
	_hand_panel.render_hint(state, _selected_ids.size(), _format_score)


func _refresh_chat() -> void:
	_right_rail.render_chat(state.get("chatMessages", []))


func _refresh_hand_inspect() -> void:
	_right_rail.render_hand_inspect(hand_inspect_entries(state))


func _refresh_test_panel() -> void:
	_left_rail.render_test_panel(state)


func _refresh_preview() -> void:
	_hand_panel.sync_preview(state)


func _refresh_actions() -> void:
	_hand_panel.render_actions(
		state,
		_selected_ids,
		_seat_name,
		_send,
		_send_hint,
		_send_play,
		func() -> void: _hand_panel.clear_selection(),
		_toggle_button
	)


func _show_combo_choices(combos: Array) -> void:
	_table_board.show_combo_choices(combos)


func _send_play() -> void:
	_pending_play_ids = _selected_ids.duplicate()
	_send({ "action": "play", "cardIds": _selected_ids })
	_combo_box_clear()


func _send_play_with_key(key: String) -> void:
	if _pending_play_ids.is_empty():
		return
	_send({ "action": "play", "cardIds": _pending_play_ids, "declaredKey": key })
	_combo_box_clear()


func _combo_box_clear() -> void:
	_table_board.clear_combo_choices()


func _on_chat_message_submitted(text: String) -> void:
	_send({ "action": "chat", "text": text })


func _on_selection_changed(ids: Array) -> void:
	_selected_ids = ids
	if state.has("yourHand"):
		_refresh_hand_hint()
	_hand_panel.refresh_play_button(_selected_ids)


func _process(_delta: float) -> void:
	if _hand_panel != null:
		_hand_panel.update_preview_countdown()
	if _table_board != null:
		_table_board.update_countdowns()


func _toggle_button(title: String, is_on: bool, action: String) -> Button:
	var button := UiTheme.make_button("%s：%s" % [title, "开" if is_on else "关"], is_on)
	button.pressed.connect(func() -> void: _send({ "action": action, "enabled": not is_on }))
	return button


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


static func _format_score(value) -> String:
	var number := float(value) if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT else 0.0
	if absf(number - roundf(number)) < 0.0001:
		return str(int(roundf(number)))
	return "%.1f" % number


func _spacer() -> Control:
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	return spacer


# ---------------------------------------------------------------------------
# 兼容接口（测试与旧调用方）
# ---------------------------------------------------------------------------

func get_top_bar():
	return _top_bar


func get_table_board():
	return _table_board


func get_left_rail():
	return _left_rail


func get_right_rail():
	return _right_rail


func get_hand_panel():
	return _hand_panel


static func bomb_signature_of(room_state: Dictionary) -> String:
	return TableBoard.bomb_signature_of(room_state)


func _build_modal() -> void:
	_modal_layer = Control.new()
	_modal_layer.name = "ModalLayer"
	_modal_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_modal_layer.visible = false
	add_child(_modal_layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.56)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_STOP
	dim.gui_input.connect(_on_modal_dim_input)
	_modal_layer.add_child(dim)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_modal_layer.add_child(center)
	_modal_panel = UiTheme.make_panel(UiTheme.panel_style(UiTheme.PANEL, UiTheme.LINE, 14))
	_modal_panel.custom_minimum_size = Vector2(640, 460)
	_modal_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	center.add_child(_modal_panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_modal_panel.add_child(box)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 8)
	_modal_title = UiTheme.make_label("", 18, UiTheme.TEXT)
	_modal_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(_modal_title)
	var close := UiTheme.make_button("关闭")
	close.theme_type_variation = &"GhostButton"
	close.pressed.connect(_close_modal)
	head.add_child(close)
	box.add_child(head)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	_modal_body = VBoxContainer.new()
	_modal_body.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_modal_body.add_theme_constant_override("separation", 8)
	scroll.add_child(_modal_body)


func _on_modal_dim_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_close_modal()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE \
			and _modal_layer != null and _modal_layer.visible:
		_close_modal()


func _open_modal(title: String, mode: String) -> VBoxContainer:
	_modal_mode = mode
	_modal_title.text = title
	_clear_container(_modal_body)
	_modal_layer.visible = true
	return _modal_body


func _close_modal() -> void:
	if _modal_layer != null:
		_modal_layer.visible = false
	_modal_mode = ""


# ---------------------------------------------------------------------------
# 规则说明（对齐网页版 rules-history.js 文案）
# ---------------------------------------------------------------------------

func _open_rules() -> void:
	var body := _open_modal("规则说明", "rules")
	for section in rules_sections(state):
		body.add_child(UiTheme.make_label(str(section["title"]), 15, UiTheme.ACCENT))
		for item in section["items"]:
			var line := UiTheme.make_label("· " + str(item), 13, UiTheme.MUTED)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			body.add_child(line)


static func rules_sections(room_state: Dictionary) -> Array:
	var mode: Dictionary = room_state.get("mode", {}) if typeof(room_state.get("mode")) == TYPE_DICTIONARY else {}
	var test_mode := bool(mode.get("testMode", false))
	var test_config = room_state.get("testConfig")
	if typeof(test_config) != TYPE_DICTIONARY:
		test_config = null
	var player_count := int(mode.get("playerCount", 0))
	var deck_count := int(mode.get("deckCount", 0))
	var landlord_slots := int(mode.get("landlordSlots", 0))
	var farmer_hand := int(mode.get("farmerHandCount", 0))
	if test_mode and test_config != null:
		farmer_hand = int(test_config.get("farmerHandCount", farmer_hand))
	var group_size: Variant = mode.get("landlordGroupSize", 0)
	var group_sizes: Array = mode.get("landlordGroupSizes", [])
	if group_sizes.is_empty():
		for _index in landlord_slots:
			group_sizes.append(group_size)
	if test_mode and test_config != null and deck_count > 0 and landlord_slots > 0:
		group_size = (54.0 * deck_count - player_count * farmer_hand) / float(landlord_slots)
		group_sizes.clear()
		for _index in landlord_slots:
			group_sizes.append(group_size)
	var config_lines: Array = []
	if mode.is_empty():
		config_lines.append("等待加入房间")
	else:
		config_lines.append("人数：%d 人" % player_count)
		config_lines.append("牌副数：%d 副（%d 张）" % [deck_count, deck_count * 54])
		config_lines.append("地主标记：%d 个" % landlord_slots)
		config_lines.append("农民手牌：%d 张" % farmer_hand)
		if _all_same_number(group_sizes):
			config_lines.append("每组地主牌：%s 张" % _format_score(group_sizes[0]))
		else:
			config_lines.append("地主牌组：%s 张" % " / ".join(group_sizes.map(func(size): return _format_score(size))))
		config_lines.append("地主手牌 = 农民手牌 + 拿到的地主牌")
		config_lines.append("当前模式：%s" % str(mode.get("name", "等待加入房间")))
	if test_mode and test_config != null:
		var farmer_win = test_config.get("farmerWinNeed", "auto")
		var farmer_win_text := "自动（普通 2 / 独龙 3）" if str(farmer_win) == "auto" else "固定 %s 人" % str(farmer_win)
		config_lines.append("测试模式当前设置：地主需 %s 个名额；农民需 %s；地主牌%s。" % [
			str(test_config.get("landlordWinNeed", 1)),
			farmer_win_text,
			"可见" if test_config.get("landlordCardsVisible", true) != false else "隐藏（盲选）",
		])
	var marker_flow := bool(mode.get("markerFlow", false))
	var deal_lines: Array = []
	if marker_flow:
		deal_lines.append("每名玩家先发相同数量的农民手牌。")
		deal_lines.append("剩余牌中随机放置地主标记牌；拿到标记的玩家成为地主。")
		deal_lines.append("一名玩家拿到多个标记时成为“独龙”，按名额领取多组地主牌；标记分开时，各地主按名额分别领牌。")
		deal_lines.append("地主牌组内按牌面从大到小排列，地主选择自己的一组。")
		deal_lines.append("地主到下一个地主之间农民数最多者先出；并列时由地主决定（所有地主都是 AI 时，AI 按各自手牌计算先手优势）。")
	else:
		deal_lines.append("经典 3 人模式：每人 17 张，叫分决定地主。")
		deal_lines.append("地主获得 3 张底牌，底牌公开。")
		deal_lines.append("地主先出牌。")
	var play_lines: Array = [
		"牌型：单张、对子、顺子（≥5 张，3~A）、连对（≥3 对）、三带、四带、飞机、星炸、王炸。",
		"N 带 M：带单/带对形态必须相同；先比较主牌张数，张数相同再比较主牌点数，带单与带对不能互压。",
		"飞机：连续三张，可带单/带对；不允许只带一部分。",
		"星炸：4 张及以上同点；王炸：2 张及以上王。",
		"跨序列按“1 王 ≈ 2 星”比较：n 王 > 2n 星；对 2n+1 星看大王数；< 2n+2 星。",
		"同一手牌有多种解释时必须先声明牌型；压不过的牌型不能出。",
		"其余玩家都不要时，上一手出牌者重新领出。",
	]
	var victory_lines: Array = []
	if test_mode and test_config != null:
		var landlord_need: Variant = test_config.get("landlordWinNeed")
		var farmer_need = test_config.get("farmerWinNeed")
		victory_lines.append("地主：已出完地主的名额和达到 %s。" % (
			str(landlord_need) if landlord_need != null else "总名额一半（向上取整）"))
		victory_lines.append("农民：已出完的农民人数达到 %s。" % (
			str(farmer_need) if farmer_need != null and str(farmer_need) != "auto" else "局内实际农民数的一半（向上取整）"))
	else:
		victory_lines.append("地主：已出完地主的名额和 ≥ 总名额的一半（向上取整）。")
		victory_lines.append("农民：已出完的农民人数 ≥ 局内实际农民数的一半（向上取整）。")
	var landlord_win_default := ceili(float(landlord_slots) / 2.0)
	var landlord_win_state = room_state.get("landlordWinNeed")
	var landlord_win_need := int(landlord_win_state) if landlord_win_state is float or landlord_win_state is int else landlord_win_default
	if landlord_win_need <= 0:
		landlord_win_need = landlord_win_default
	var farmer_win_default := ceili(float(maxi(0, player_count - landlord_slots)) / 2.0)
	var farmer_win_state = room_state.get("farmerWinNeed")
	var farmer_win_need := int(farmer_win_state) if farmer_win_state is float or farmer_win_state is int else farmer_win_default
	if farmer_win_need <= 0:
		farmer_win_need = farmer_win_default
	victory_lines.append("当前模式共有 %d 个地主名额；地主阵营累计出完 %d 个名额即获胜。" % [
		landlord_slots,
		landlord_win_need,
	])
	victory_lines.append("农民阵营累计有 %d 人出完即获胜。" % farmer_win_need)
	victory_lines.append("先达到本阵营胜利条件的一方获胜。")
	victory_lines.append("底分 10；n 星炸使倍率 ×n，n 王炸使倍率 ×(2×n)；按实际地主/农民人数分摊分数。")
	return [
		{ "title": "当前配置", "items": config_lines },
		{ "title": "发牌 · 首次出牌", "items": deal_lines },
		{ "title": "出牌 · 压牌", "items": play_lines },
		{ "title": "胜利规则", "items": victory_lines },
	]


# ---------------------------------------------------------------------------
# 计分榜（对齐网页版 scoreboard.js）
# ---------------------------------------------------------------------------

func _open_scoreboard() -> void:
	var body := _open_modal("计分榜", "scoreboard")
	if not _archives_loaded or _archives_count != int(state.get("archiveCount", -1)):
		_archives_loaded = false
		body.add_child(UiTheme.make_label("正在读取历史对局……", 13, UiTheme.MUTED))
		_send({ "action": "archives" })
		return
	_render_scoreboard()


func _render_scoreboard() -> void:
	_clear_container(_modal_body)
	var archives: Array = _archives.duplicate()
	archives.sort_custom(func(a, b) -> bool:
		return int(a.get("round", 0) if typeof(a) == TYPE_DICTIONARY else 0) \
			< int(b.get("round", 0) if typeof(b) == TYPE_DICTIONARY else 0))
	_modal_body.add_child(UiTheme.make_label(
		"%d 局" % archives.size() if not archives.is_empty() else "暂无对局", 13, UiTheme.MUTED))
	if archives.is_empty():
		_modal_body.add_child(UiTheme.make_label("本房间还没有已结束的对局。", 14, UiTheme.MUTED))
		return
	var players := scoreboard_players(archives, state.get("players", []))
	var summary := HFlowContainer.new()
	summary.add_theme_constant_override("h_separation", 8)
	summary.add_theme_constant_override("v_separation", 8)
	var by_score: Array = players.duplicate()
	by_score.sort_custom(func(a, b) -> bool: return float(a["total"]) > float(b["total"]))
	for player in by_score:
		summary.add_child(_scoreboard_card(player))
	_modal_body.add_child(summary)
	_modal_body.add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = players.size() + 2
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 5)
	grid.add_child(_grid_cell("局", UiTheme.MUTED))
	grid.add_child(_grid_cell("本局总分", UiTheme.MUTED))
	for player in players:
		var head := _grid_cell(str(player["name"]), UiTheme.TEXT)
		head.tooltip_text = "AI" if bool(player["isBot"]) else ("在房间" if bool(player["current"]) else "已离开")
		grid.add_child(head)
	for archive in archives:
		if typeof(archive) != TYPE_DICTIONARY:
			continue
		grid.add_child(_grid_cell("第 %d 局" % int(archive.get("round", 0)), UiTheme.TEXT))
		var settlement = archive.get("settlement")
		var pool = settlement.get("poolScore") if typeof(settlement) == TYPE_DICTIONARY else null
		if not Util.is_number(pool) and typeof(settlement) == TYPE_DICTIONARY:
			pool = settlement.get("unitScore")
		grid.add_child(_grid_cell(_format_score(pool) if Util.is_number(pool) else "—", UiTheme.MUTED))
		for player in players:
			var delta = archive_delta_for(archive, player)
			if Util.is_number(delta):
				var value := float(delta)
				var color: Color = UiTheme.ACCENT_2 if value > 0 else (UiTheme.DANGER if value < 0 else UiTheme.MUTED)
				grid.add_child(_grid_cell("%s%s" % ["+" if value >= 0 else "", _format_score(value)], color))
			else:
				grid.add_child(_grid_cell("—", UiTheme.MUTED.darkened(0.25)))
	_modal_body.add_child(grid)


func _scoreboard_card(player: Dictionary) -> Control:
	var style := UiTheme.panel_style(
		UiTheme.PANEL_2,
		UiTheme.ACCENT if bool(player["current"]) else UiTheme.LINE_SOFT,
		10
	)
	style.content_margin_left = 10.0
	style.content_margin_right = 10.0
	style.content_margin_top = 7.0
	style.content_margin_bottom = 7.0
	var panel := UiTheme.make_panel(style)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var suffix := "（AI）" if bool(player["isBot"]) else ""
	if not bool(player["current"]):
		suffix += "（已离开）"
	box.add_child(UiTheme.make_label("%s%s" % [str(player["name"]), suffix], 13, UiTheme.TEXT))
	var rounds := int(player["rounds"])
	var rate := roundf(float(player["wins"]) / float(rounds) * 1000.0) / 10.0 if rounds > 0 else 0.0
	box.add_child(UiTheme.make_label(
		"胜 %d / %d 局 · 胜率 %s%%" % [int(player["wins"]), rounds, _format_score(rate)], 11, UiTheme.MUTED))
	var total := float(player["total"])
	var total_color: Color = UiTheme.ACCENT_2 if total > 0 else (UiTheme.DANGER if total < 0 else UiTheme.MUTED)
	box.add_child(UiTheme.make_label("%s 分" % _format_score(total), 14, total_color))
	return panel


func _grid_cell(text: String, color: Color) -> Label:
	var label := UiTheme.make_label(text, 12, color)
	label.custom_minimum_size.x = 64
	return label


static func archive_player_key(player: Dictionary) -> String:
	var player_id := str(player.get("id", ""))
	if player_id != "":
		return player_id
	var name := str(player.get("name", ""))
	if name != "":
		return "name:" + name
	return "seat:%s" % str(player.get("seat", -1))


static func scoreboard_players(archives: Array, room_players: Array) -> Array:
	var map: Dictionary = {}
	var order: Array = []
	for archive in archives:
		if typeof(archive) != TYPE_DICTIONARY:
			continue
		for player in archive.get("players", []):
			if typeof(player) != TYPE_DICTIONARY:
				continue
			var key := archive_player_key(player)
			if not map.has(key):
				order.append(key)
				map[key] = {
					"key": key, "id": player.get("id"), "name": str(player.get("name", "")),
					"seat": int(player.get("seat", 99)), "isBot": bool(player.get("isBot", false)),
					"wins": 0, "rounds": 0, "total": 0.0, "current": false,
				}
			var item: Dictionary = map[key]
			if str(player.get("name", "")) != "":
				item["name"] = str(player["name"])
			item["seat"] = int(player.get("seat", item["seat"]))
			item["isBot"] = bool(player.get("isBot", false))
			if Util.is_number(player.get("score")):
				item["total"] = float(player["score"])
	for player in room_players:
		if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
			continue
		var key := archive_player_key(player)
		if not map.has(key):
			order.append(key)
			map[key] = {
				"key": key, "id": player.get("id"), "name": str(player.get("name", "")),
				"seat": int(player.get("seat", 99)), "isBot": bool(player.get("isBot", false)),
				"wins": 0, "rounds": 0, "total": 0.0, "current": false,
			}
		var item: Dictionary = map[key]
		item["current"] = true
		item["seat"] = int(player.get("seat", item["seat"]))
		if Util.is_number(player.get("score")):
			item["total"] = float(player["score"])
	var result: Array = []
	for key in order:
		var item: Dictionary = map[key]
		for archive in archives:
			if typeof(archive) != TYPE_DICTIONARY:
				continue
			var entry = null
			for candidate in archive.get("players", []):
				if typeof(candidate) == TYPE_DICTIONARY and archive_player_key(candidate) == key:
					entry = candidate
					break
			if entry == null:
				continue
			item["rounds"] = int(item["rounds"]) + 1
			var camp := str(archive.get("winnerCamp", ""))
			var role := str(entry.get("role", ""))
			if (camp == "landlord" and role == "地主") or (camp == "farmer" and role == "农民"):
				item["wins"] = int(item["wins"]) + 1
		result.append(item)
	result.sort_custom(func(a, b) -> bool:
		if int(a["seat"]) != int(b["seat"]):
			return int(a["seat"]) < int(b["seat"])
		return str(a["name"]) < str(b["name"]))
	return result


static func archive_delta_for(archive: Dictionary, player: Dictionary) -> Variant:
	var direct = null
	for entry in archive.get("players", []):
		if typeof(entry) == TYPE_DICTIONARY and archive_player_key(entry) == str(player["key"]):
			direct = entry
			break
	if direct != null and Util.is_number(direct.get("roundDelta")):
		return direct["roundDelta"]
	var settlement = archive.get("settlement")
	if typeof(settlement) == TYPE_DICTIONARY:
		var player_ids: Array = settlement.get("playerIds", [])
		var deltas: Array = settlement.get("deltas", [])
		var player_id = player.get("id")
		if player_id != null:
			var index := player_ids.find(player_id)
			if index >= 0 and index < deltas.size():
				return deltas[index]
		if direct != null:
			var seat := int(direct.get("seat", -1))
			if seat >= 0 and seat < deltas.size() and Util.is_number(deltas[seat]):
				return deltas[seat]
	return null


# ---------------------------------------------------------------------------
# 对局记录导出（对齐网页版 saveHistory）
# ---------------------------------------------------------------------------

func _open_export_dialog() -> void:
	if str(state.get("phase", "")) != "ended" or typeof(state.get("settlement")) != TYPE_DICTIONARY:
		set_status_line("本局结束后才能导出对局记录", true)
		return
	if _export_dialog == null:
		_export_dialog = FileDialog.new()
		_export_dialog.file_mode = FileDialog.FILE_MODE_SAVE_FILE
		_export_dialog.access = FileDialog.ACCESS_FILESYSTEM
		_export_dialog.use_native_dialog = true
		_export_dialog.title = "导出对局记录"
		_export_dialog.filters = PackedStringArray(["*.txt ; 文本文件"])
		_export_dialog.file_selected.connect(_save_export)
		add_child(_export_dialog)
	_export_dialog.current_file = export_filename()
	_export_dialog.popup_centered(Vector2i(760, 520))


func _save_export(path: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		set_status_line("导出失败：%s" % error_string(FileAccess.get_open_error()), true)
		return
	file.store_string(build_export_text())
	file.close()
	set_status_line("对局记录已导出：%s" % path)


func build_export_text() -> String:
	var lines: PackedStringArray = []
	lines.append("斗地主对局记录")
	lines.append("房间：%s" % str(state.get("roomCode", "")))
	lines.append("模式：%s" % export_mode_text(state))
	lines.append("局数：第 %d 局" % int(state.get("round", 0)))
	lines.append("导出时间：%s" % export_timestamp())
	lines.append("")
	var events := _current_export_events()
	if not events.is_empty():
		for entry in events:
			lines.append(history_event_text(entry))
	else:
		for entry in state.get("history", []):
			if typeof(entry) == TYPE_DICTIONARY and int(entry.get("round", -1)) == int(state.get("round", -1)):
				lines.append(str(entry.get("text", "")))
	lines.append("")
	var settlement = state.get("settlement")
	if typeof(settlement) == TYPE_DICTIONARY:
		var pool = settlement.get("poolScore")
		if not Util.is_number(pool):
			pool = settlement.get("unitScore")
		if not Util.is_number(pool):
			pool = 0
		lines.append("结算：本局总分 %s，倍率 x%s，%s" % [
			_format_score(pool),
			_format_score(settlement.get("multiplier", 1)),
			"地主阵营获胜" if bool(settlement.get("landlordWon", false)) else "农民阵营获胜",
		])
		for player in state.get("players", []):
			if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
				continue
			if not Util.is_number(player.get("roundDelta")):
				continue
			var delta := float(player["roundDelta"])
			lines.append("%s：%s %s%s = %s（打出 %d 张，出完奖励 %s）" % [
				str(player.get("name", "")),
				_format_score(player.get("roundStartScore", 0)),
				"+" if delta >= 0 else "",
				_format_score(delta),
				_format_score(player.get("score", 0)),
				int(player.get("cardsPlayed", 0)),
				_format_score(player.get("finishBonus", 0)),
			])
	var remaining: Array = state.get("remainingHands", [])
	if not remaining.is_empty():
		lines.append("")
		lines.append("终局剩余手牌：")
		for hand in remaining:
			if typeof(hand) != TYPE_DICTIONARY:
				continue
			var cards: Array = hand.get("cards", [])
			lines.append("%s-%s-剩余 %d 张：%s" % [
				str(hand.get("role", "")), str(hand.get("name", "")), cards.size(),
				cards_display_text(cards),
			])
	return "\r\n".join(lines)


func export_filename() -> String:
	var now := Time.get_datetime_dict_from_system()
	return "斗地主-%s-第%d局-%04d%02d%02d-%02d%02d.txt" % [
		str(state.get("roomCode", "")), int(state.get("round", 0)),
		int(now["year"]), int(now["month"]), int(now["day"]), int(now["hour"]), int(now["minute"]),
	]


static func export_timestamp() -> String:
	var now := Time.get_datetime_dict_from_system()
	return "%04d/%02d/%02d %02d:%02d:%02d" % [
		int(now["year"]), int(now["month"]), int(now["day"]),
		int(now["hour"]), int(now["minute"]), int(now["second"]),
	]


static func export_mode_text(room_state: Dictionary) -> String:
	var mode = room_state.get("mode")
	if typeof(mode) != TYPE_DICTIONARY:
		return "-"
	var text := "%d 人 · %d 副 · %d 地主" % [
		int(mode.get("playerCount", 0)), int(mode.get("deckCount", 0)), int(mode.get("landlordSlots", 0)),
	]
	if not bool(mode.get("testMode", false)):
		return text
	var settings = room_state.get("roundSettings")
	var config = room_state.get("testConfig")
	if typeof(settings) != TYPE_DICTIONARY:
		settings = {}
	if typeof(config) != TYPE_DICTIONARY:
		config = {}
	var landlord_need = 1
	if settings.get("landlordWinNeed") != null:
		landlord_need = settings["landlordWinNeed"]
	elif config.get("landlordWinNeed") != null:
		landlord_need = config["landlordWinNeed"]
	var farmer_need: Variant = "auto"
	if room_state.get("farmerWinNeed") != null:
		farmer_need = room_state["farmerWinNeed"]
	elif config.get("farmerWinNeed") != null:
		farmer_need = config["farmerWinNeed"]
	var visible := true
	if settings.has("landlordCardsVisible"):
		visible = settings.get("landlordCardsVisible") != false
	elif config.has("landlordCardsVisible"):
		visible = config.get("landlordCardsVisible") != false
	text += "（测试模式：手牌%d/地主%s/农民%s/地主牌%s）" % [
		int(mode.get("farmerHandCount", 0)), str(landlord_need), str(farmer_need),
		"可见" if visible else "隐藏",
	]
	return text


static func export_round_events(room_state: Dictionary) -> Array:
	var result: Array = []
	for entry in room_state.get("history", []):
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int(entry.get("round", -1)) != int(room_state.get("round", -1)):
			continue
		if entry.get("event") != null:
			result.append(entry)
	return result


## state.history 只是增量游标，导出必须使用界面自己累积的完整事件流。
func _current_export_events() -> Array:
	var entries: Array = _right_rail.get_history_entries()
	if entries.is_empty():
		entries = state.get("history", [])
	var result: Array = []
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		if int(entry.get("round", -1)) != int(state.get("round", -1)):
			continue
		if entry.get("event") != null:
			result.append(entry)
	return result


static func history_event_text(entry: Dictionary) -> String:
	var event = entry.get("event")
	if typeof(event) != TYPE_DICTIONARY:
		return str(entry.get("text", ""))
	var data: Dictionary = event
	match str(data.get("type", "")):
		"setup":
			return "\r\n".join(setup_event_lines(data))
		"aiPreference":
			return ai_preference_event_text(data)
		"play":
			return "%s（%s）——%s：%s" % [
				str(data.get("name", "")), str(data.get("role", "")),
				str(data.get("comboLabel", "")), str(data.get("cardText", "")),
			]
		"lowCards":
			return "%s（%s）剩余 %d 张牌" % [
				str(data.get("name", "")), str(data.get("role", "")), int(data.get("count", 0)),
			]
		"finish":
			return "%s-%s-已出完牌" % [str(data.get("role", "")), str(data.get("name", ""))]
		"victory":
			return "%s阵营胜利" % str(data.get("camp", ""))
	return str(entry.get("text", ""))


static func setup_event_lines(event: Dictionary) -> PackedStringArray:
	var player_parts: PackedStringArray = []
	for player in event.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var entitlement := int(player.get("entitlement", 1))
		player_parts.append("%s（%s%s）" % [
			str(player.get("name", "")), str(player.get("role", "")),
			"×%d" % entitlement if entitlement > 1 else "",
		])
	var group_parts: PackedStringArray = []
	for group in event.get("landlordGroups", []):
		if typeof(group) != TYPE_DICTIONARY:
			continue
		var name := str(group.get("name", "")) if group.get("name") != null else "未选择"
		var role := "（%s）" % str(group["role"]) if group.get("role") != null else ""
		group_parts.append("%s%s 第%d组：%s" % [
			name, role, int(group.get("index", 0)), cards_display_text(group.get("cards", [])),
		])
	return PackedStringArray([
		"开局身份：%s" % "、".join(player_parts),
		"地主牌：%s" % "；".join(group_parts),
	])


static func ai_preference_event_text(event: Dictionary) -> String:
	var preference_parts: PackedStringArray = []
	for player in event.get("preferences", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var score_parts: PackedStringArray = []
		for group in player.get("groups", []):
			if typeof(group) == TYPE_DICTIONARY:
				score_parts.append("第%d组 %s" % [int(group.get("index", 0)), str(group.get("score", 0))])
		var preferred := "偏好第%d组" % int(player.get("preferredGroupIndex", 0)) \
			if player.get("preferredGroupId") != null else "无明确偏好"
		preference_parts.append("%s：%s，%s" % [
			str(player.get("name", "")), " / ".join(score_parts), preferred,
		])
	var assignment_parts: PackedStringArray = []
	for item in event.get("assignment", []):
		if typeof(item) == TYPE_DICTIONARY:
			assignment_parts.append("%s 第%d组" % [str(item.get("name", "")), int(item.get("index", 0))])
	return "AI地主偏好：%s；分配：%s" % ["；".join(preference_parts), "；".join(assignment_parts)]


static func cards_display_text(cards) -> String:
	if typeof(cards) != TYPE_ARRAY:
		return ""
	var sorted: Array = (cards as Array).duplicate()
	sorted.sort_custom(func(a, b) -> bool:
		var rank_a := int(a.get("rank", 0)) if typeof(a) == TYPE_DICTIONARY else 0
		var rank_b := int(b.get("rank", 0)) if typeof(b) == TYPE_DICTIONARY else 0
		if rank_a != rank_b:
			return rank_a > rank_b
		return _suit_order_of(a) < _suit_order_of(b))
	var parts: PackedStringArray = []
	for card in sorted:
		if typeof(card) == TYPE_DICTIONARY:
			parts.append(str(card.get("display", card.get("label", "?"))))
		else:
			parts.append(str(card))
	return " ".join(parts)


static func _suit_order_of(card) -> int:
	if typeof(card) != TYPE_DICTIONARY:
		return 99
	match str(card.get("suit", "")):
		"S":
			return 0
		"H":
			return 1
		"C":
			return 2
		"D":
			return 3
		"SJ":
			return 4
		"BJ":
			return 5
	return 99


static func hand_inspect_entries(room_state: Dictionary) -> Array:
	var viewer_seat := int(room_state.get("viewerSeat", -1))
	var by_seat: Dictionary = {}
	for hand in room_state.get("debugHands", []):
		if typeof(hand) == TYPE_DICTIONARY:
			by_seat[int(hand.get("seat", -1))] = hand
	for hand in room_state.get("remainingHands", []):
		if typeof(hand) == TYPE_DICTIONARY and not by_seat.has(int(hand.get("seat", -1))):
			by_seat[int(hand.get("seat", -1))] = hand
	var result: Array = []
	for player in room_state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
			continue
		var seat := int(player.get("seat", 0))
		var entry := {
			"seat": seat,
			"name": str(player.get("name", "")),
			"role": "地主" if bool(player.get("isLandlord", false)) else "农民",
			"count": int(player.get("cardCount", 0)),
			"cards": null,
			"cards_text": "",
		}
		var cards = null
		if seat == viewer_seat:
			cards = room_state.get("yourHand", [])
		elif by_seat.has(seat):
			cards = by_seat[seat].get("cards", [])
		if cards != null:
			entry["cards"] = cards
			entry["count"] = (cards as Array).size()
			entry["cards_text"] = cards_display_text(cards) if not (cards as Array).is_empty() else "（无手牌）"
		result.append(entry)
	return result


func _on_auto_hint_toggled(pressed: bool) -> void:
	if pressed:
		_maybe_auto_hint()


func _maybe_auto_hint() -> void:
	if _hand_panel == null or not _hand_panel.is_auto_hint_enabled():
		return
	if str(state.get("phase", "")) != "playing":
		return
	if bool(state.get("yourAutoPlay", false)):
		return
	if state.get("turnSeat") == null or int(state.get("turnSeat", -2)) != int(state.get("viewerSeat", -3)):
		return
	var key := _hint_key()
	if key == _auto_hint_sent_key:
		return
	_auto_hint_sent_key = key
	_send_hint()


func _refresh_export_button() -> void:
	var ended := str(state.get("phase", "")) == "ended" \
		and typeof(state.get("settlement")) == TYPE_DICTIONARY
	_top_bar.set_export_enabled(ended)


func _clear_container(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


static func _all_same_number(values: Array) -> bool:
	if values.is_empty():
		return false
	for value in values:
		if not is_equal_approx(float(value), float(values[0])):
			return false
	return true
