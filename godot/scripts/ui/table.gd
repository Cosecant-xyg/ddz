extends Control
## 牌桌界面：固定结构在 table.tscn 中编辑，脚本只负责状态绑定、节点接线、动作转发与组合视图。

signal action_requested(body: Dictionary)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")
const TableActionsView = preload("res://scripts/ui/table_actions_view.gd")
const TableChatView = preload("res://scripts/ui/table_chat_view.gd")
const TableComboChoiceView = preload("res://scripts/ui/table_combo_choice_view.gd")
const TableTestConfigView = preload("res://scripts/ui/table_test_config_view.gd")
const TableCounterView = preload("res://scripts/ui/table_counter_view.gd")
const TableStatusView = preload("res://scripts/ui/table_status_view.gd")
const TableCountdownView = preload("res://scripts/ui/table_countdown_view.gd")
const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
const TableHandInfoView = preload("res://scripts/ui/table_hand_info_view.gd")
const TableHistoryView = preload("res://scripts/ui/table_history_view.gd")
const TableRailView = preload("res://scripts/ui/table_rail_view.gd")
const TableRoundView = preload("res://scripts/ui/table_round_view.gd")
const TableOpenHandView = preload("res://scripts/ui/table_open_hand_view.gd")
const TableHintController = preload("res://scripts/ui/table_hint_controller.gd")
const Util = preload("res://scripts/core/util.gd")

const TURN_TIMEOUT_MS := 30000

var state: Dictionary = {}
var _last_seq := 0
var _selected_ids: Array = []
var _pending_play_ids: Array = []
var _play_button: Button = null
var _preview_deadline := 0
var _preview_server_deadline := 0
var _preview_base_text := ""
var _turn_client_deadline := 0
var _turn_server_deadline := 0
var _hint_controller := TableHintController.new()

@onready var _room_label: Label = %RoomLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _latency_label: Label = %LatencyLabel
@onready var _table_area: Control = %TableArea
@onready var _table_ring: Control = %TableRing
@onready var _seat_layer: Control = %SeatLayer
@onready var _felt_panel: PanelContainer = %FeltPanel
@onready var _open_hand_popup: PanelContainer = %OpenHandPopup
@onready var _open_hand_title: Label = %OpenHandTitle
@onready var _open_hand_cards: HBoxContainer = %OpenHandCards
@onready var _counter_grid: GridContainer = %CounterGrid
@onready var _counter_sub: Label = %CounterSub
@onready var _counter_toggle: Button = %CounterToggleButton
@onready var _left_rail_wrapper: HBoxContainer = %LeftRailWrapper
@onready var _left_rail: VBoxContainer = %LeftRail
@onready var _left_rail_body: VBoxContainer = %LeftBody
@onready var _left_rail_title: Label = %LeftRailTitle
@onready var _left_rail_collapse: Button = %LeftRailCollapseButton
@onready var _right_rail_wrapper: HBoxContainer = %RightRailWrapper
@onready var _right_rail: VBoxContainer = %RightRail
@onready var _info_tabs: TabContainer = %InfoTabs
@onready var _rail_title: Label = %RailTitle
@onready var _rail_collapse: Button = %RailCollapseButton
@onready var _status_lines: Array = [%StatusLine1, %StatusLine2, %StatusLine3]
@onready var _bottom_row: HBoxContainer = %BottomRow
@onready var _bottom_box: ScrollContainer = %BottomBox
@onready var _bottom_toggle: Button = %BottomToggleButton
@onready var _played_name: Label = %PlayedName
@onready var _played_row: HBoxContainer = %PlayedRow
@onready var _played_combo: Label = %PlayedCombo
@onready var _turn_timer_panel: PanelContainer = %TurnTimerPanel
@onready var _turn_prompt: Label = %TurnPrompt
@onready var _turn_seconds: Label = %TurnSeconds
@onready var _turn_timer_bar: ProgressBar = %TurnTimerBar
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
@onready var _rules_button: Button = %RulesButton
@onready var _scoreboard_button: Button = %ScoreboardButton
@onready var _export_button: Button = %ExportButton
@onready var _auto_hint_check: CheckBox = %AutoHintCheck
@onready var _hand_inspect_box: VBoxContainer = %HandInspectBox

var _test_built := false
var _test_controls: Dictionary = {}
var _history_text := ""
var _history_entries: Array = []
var _bottom_expanded := false
var _modal_layer: Control = null
var _modal_panel: PanelContainer = null
var _modal_title: Label = null
var _modal_body: VBoxContainer = null
var _modal_mode := ""
var _archives: Array = []
var _archives_loaded := false
var _archives_count := -1
var _export_dialog: FileDialog = null
var _fx_layer: Control = null
var _last_bomb_signature := ""
var _dealt_round := -1
var _has_rendered_state := false
var _auto_hint_sent_key := ""


func _ready() -> void:
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())
	_rules_button.pressed.connect(_open_rules)
	_scoreboard_button.pressed.connect(_open_scoreboard)
	_export_button.pressed.connect(_open_export_dialog)
	_auto_hint_check.toggled.connect(_on_auto_hint_toggled)
	_left_rail_collapse.pressed.connect(_toggle_left_rail)
	_rail_collapse.pressed.connect(_toggle_info_rail)
	_bottom_toggle.pressed.connect(_toggle_bottom_cards)
	_counter_toggle.pressed.connect(_toggle_counter)
	_chat_send_button.pressed.connect(_send_chat)
	_chat_input.text_submitted.connect(func(_text: String) -> void: _send_chat())
	_cancel_preview_btn.pressed.connect(func() -> void: _send({ "action": "toggleAutoPlay", "enabled": false }))
	_hand_view.selection_changed.connect(_on_selection_changed)
	_table_area.resized.connect(_layout_round_seats)
	_table_ring.draw.connect(_draw_table_ring)
	# 开局只保留两条窄折叠把手，把横向空间还给牌桌。
	_set_left_rail_expanded(false)
	_set_info_rail_expanded(false)
	_set_bottom_cards_expanded(false)
	_build_fx_layer()
	_build_modal()
	_layout_round_seats.call_deferred()
	set_process(true)


# ---------------------------------------------------------------------------
# 状态刷新
# ---------------------------------------------------------------------------

func update_state(new_state: Dictionary) -> void:
	state = new_state
	_hide_open_hand()
	if bool(state.get("historyReset", false)):
		_last_seq = 0
		_history_text = ""
		_history_entries = []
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
	_refresh_export_button()
	_refresh_hand_inspect()
	_update_bomb_detection()
	_update_deal_animation()
	_maybe_auto_hint()
	_has_rendered_state = true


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
		_apply_hint(data.get("recommendation"))
	elif action == "addBots":
		set_status_line("已添加 %d 个 AI" % int(data.get("added", 0)))
	elif action == "setTestConfig":
		set_status_line("测试配置已更新")
		_test_built = false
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


func _send_hint() -> void:
	_hint_controller.reset_if_context_changed(state)
	_send({ "action": "recommend", "hintIndex": _hint_controller.next_index })


## 返回已应用的提示序号；非出牌提示返回 -1。保留包装供现有 UI 测试调用。
func _apply_hint(hint) -> int:
	var result := _hint_controller.apply(hint)
	match str(result.get("selection", "none")):
		"select":
			_hand_view.set_selection(result.get("cardIds", []))
		"clear":
			_hand_view.clear_selection()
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


func _refresh_opponents() -> void:
	TableRoundView.render(_seat_layer, _table_area, _felt_panel, state, _send, _show_open_hand, _hide_open_hand)


func _show_open_hand(seat: int, seat_panel: Control) -> void:
	TableOpenHandView.show_for_seat(
		_open_hand_popup,
		_open_hand_title,
		_open_hand_cards,
		_table_area,
		seat_panel,
		seat,
		state
	)


func _hide_open_hand() -> void:
	TableOpenHandView.hide(_open_hand_popup, _open_hand_cards)


func _active_action_seat():
	return TableRoundView.active_action_seat(state)


func _layout_round_seats() -> void:
	TableRoundView.layout(_seat_layer, _table_area, _felt_panel, state)
	_queue_table_ring_redraw()


func _queue_table_ring_redraw() -> void:
	if _table_ring != null:
		_table_ring.queue_redraw()


func _draw_table_ring() -> void:
	TableRoundView.draw(_table_ring, _seat_layer, _table_area, state)

func _refresh_topbar() -> void:
	TableStatusView.render_topbar(_room_label, _mode_label, _phase_label, state)


func _refresh_counter() -> void:
	if _counter_grid == null:
		return
	var decks := int((state.get("mode", {}) as Dictionary).get("deckCount", 1))
	TableCounterView.render(_counter_grid, state.get("playedCounts", {}), decks)


func _refresh_status() -> void:
	TableStatusView.render_overview(_status_lines, state, _seat_name, _format_score)

func _refresh_bottom_and_groups() -> void:
	_bottom_expanded = TableCenterView.render_bottom_cards(
		_bottom_box,
		_bottom_toggle,
		_bottom_row,
		state.get("bottomCards", []),
		_bottom_expanded
	)
	TableCenterView.render_groups(
		_group_box,
		state,
		_seat_name,
		func(group_id: String) -> void:
			_send({ "action": "claimLandlordGroup", "groupId": group_id })
	)

func _refresh_played() -> void:
	TableCenterView.render_played(
		_played_name,
		_played_row,
		_played_combo,
		state,
		_seat_name
	)
	_sync_turn_countdown()

func _sync_turn_countdown() -> void:
	var result := TableCountdownView.sync_turn(
		_turn_timer_panel,
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		TURN_TIMEOUT_MS,
		state,
		_seat_name,
		_turn_client_deadline,
		_turn_server_deadline
	)
	_turn_client_deadline = int(result["clientDeadline"])
	_turn_server_deadline = int(result["serverDeadline"])

func _update_turn_countdown() -> void:
	TableCountdownView.update_turn(
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		TURN_TIMEOUT_MS,
		state,
		_seat_name,
		_turn_client_deadline
	)

func _refresh_settlement() -> void:
	TableCenterView.render_settlement(
		_settlement_box,
		state,
		_player_name_by_id,
		_format_score
	)

func _refresh_hand() -> void:
	var hand: Array = state.get("yourHand", [])
	var my_turn: bool = state.get("turnSeat") != null and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	_hand_view.set_cards(hand, my_turn and str(state.get("phase", "")) == "playing")
	_refresh_hand_hint()


func _refresh_hand_hint() -> void:
	TableHandInfoView.render(_hand_hint, state, _selected_ids.size(), _format_score)

func _refresh_chat() -> void:
	TableChatView.render(_chat_log, state.get("chatMessages", []))

func _refresh_test_panel() -> void:
	var editable := bool(state.get("canEditTestConfig", false))
	_test_panel.visible = editable
	if not editable or _test_built:
		return
	_test_built = true
	TableTestConfigView.render(
		_test_panel,
		_test_box,
		state,
		_test_controls,
		_apply_test_config
	)

func _apply_test_config() -> void:
	_send({
		"action": "setTestConfig",
		"config": TableTestConfigView.payload(_test_controls),
	})

func _refresh_preview() -> void:
	var result := TableCountdownView.sync_preview(
		_preview_bar,
		_preview_label,
		state,
		_preview_server_deadline,
		_preview_deadline
	)
	_preview_deadline = int(result["clientDeadline"])
	_preview_server_deadline = int(result["serverDeadline"])
	_preview_base_text = str(result["baseText"])

func _update_preview_countdown() -> void:
	TableCountdownView.update_preview(
		_preview_label,
		_preview_bar,
		_preview_base_text,
		_preview_deadline
	)

func _refresh_actions() -> void:
	_play_button = TableActionsView.build(
		_actions,
		state,
		_selected_ids,
		_seat_name,
		_send,
		_send_hint,
		_send_play,
		_send_move_seat,
		func() -> void: _hand_view.clear_selection(),
		_toggle_button,
		_send_gift,
	)

func _show_combo_choices(combos: Array) -> void:
	TableComboChoiceView.render(_combo_box, combos, _send_play_with_key)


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
	var empty_seats: Array = []
	for player in state.get("players", []):
		if bool(player.get("empty", false)):
			empty_seats.append(int(player.get("seat", 0)))
	if empty_seats.is_empty():
		set_status_line("没有空余座位")
		return
	var body := _open_modal("选择目标座位", "move_seat")
	for target in empty_seats:
		var btn := UiTheme.make_button("座位 %d" % (target + 1))
		btn.pressed.connect(func() -> void:
			_send({ "action": "moveSeat", "targetSeat": target })
			_close_modal())
		body.add_child(btn)
	body.add_child(UiTheme.make_label("点击空座位移入", 13, UiTheme.MUTED))


func _combo_box_clear() -> void:
	TableComboChoiceView.clear(_combo_box)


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
	_update_turn_countdown()


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

func _send(body: Dictionary) -> void:
	action_requested.emit(body)


func _toggle_left_rail() -> void:
	_set_left_rail_expanded(not _left_rail_body.visible)


func _set_left_rail_expanded(expanded: bool) -> void:
	TableRailView.set_left_expanded(
		_left_rail_wrapper,
		_left_rail_body,
		_left_rail_title,
		_left_rail_collapse,
		expanded
	)
	_layout_round_seats.call_deferred()


func _toggle_info_rail() -> void:
	_set_info_rail_expanded(not _info_tabs.visible)


func _set_info_rail_expanded(expanded: bool) -> void:
	TableRailView.set_info_expanded(
		_right_rail_wrapper,
		_info_tabs,
		_rail_title,
		_rail_collapse,
		expanded
	)
	_layout_round_seats.call_deferred()


func _toggle_bottom_cards() -> void:
	_set_bottom_cards_expanded(not _bottom_expanded)


func _set_bottom_cards_expanded(expanded: bool) -> void:
	_bottom_expanded = expanded
	TableCenterView.set_bottom_expanded(_bottom_box, _bottom_toggle, expanded)
	_layout_round_seats.call_deferred()


func _toggle_counter() -> void:
	TableRailView.set_counter_expanded(
		_counter_grid,
		_counter_sub,
		_counter_toggle,
		not _counter_grid.visible
	)


func _toggle_button(title: String, is_on: bool, action: String) -> Button:
	var button := UiTheme.make_button("%s：%s" % [title, "开" if is_on else "关"], is_on)
	button.pressed.connect(func() -> void: _send({ "action": action, "enabled": not is_on }))
	return button


## 打开送礼弹窗供玩家选择礼物和对象。
func _send_gift(target_seat: int) -> void:
	var items: Array = state.get("socialGiftItems", [])
	if items.is_empty():
		set_status_line("暂无可用礼物")
		return
	var target_name := _seat_name(target_seat)
	var body := _open_modal("送给 %s" % target_name, "gift")
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var item_id := str(item.get("id", ""))
		var price := str(item.get("price", 0))
		var btn := UiTheme.make_button("🏷 %s（%s 分）" % [str(item.get("name", "?")), price])
		var button_seat := target_seat
		btn.pressed.connect(func() -> void:
			_send({ "action": "gift", "targetSeat": button_seat, "itemId": item_id })
			_close_modal())
		body.add_child(btn)
	body.add_child(UiTheme.make_label("点击赠送礼物", 13, UiTheme.MUTED))


func _append_history(entries: Array) -> void:
	var old_last_seq := _last_seq
	var result := TableHistoryView.append(_history_log, entries, _last_seq, _history_text)
	_last_seq = int(result["lastSeq"])
	_history_text = str(result["text"])
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = entry
		if int(data.get("seq", 0)) > old_last_seq:
			_history_entries.append(data)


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
# 弹窗骨架（规则 / 计分榜）
# ---------------------------------------------------------------------------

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
	var entries: Array = _history_entries if not _history_entries.is_empty() else state.get("history", [])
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


# ---------------------------------------------------------------------------
# 手牌一览（第三人称剩余手牌）
# ---------------------------------------------------------------------------

func _refresh_hand_inspect() -> void:
	if _hand_inspect_box == null:
		return
	_clear_container(_hand_inspect_box)
	var entries := hand_inspect_entries(state)
	if entries.is_empty():
		_hand_inspect_box.add_child(UiTheme.make_label("暂无玩家信息", 13, UiTheme.MUTED))
		return
	_hand_inspect_box.add_child(UiTheme.make_label("各玩家手牌一览", 13, UiTheme.ACCENT))
	for entry in entries:
		var box := VBoxContainer.new()
		box.add_theme_constant_override("separation", 2)
		var head := HBoxContainer.new()
		head.add_theme_constant_override("separation", 6)
		head.add_child(UiTheme.make_label(
			"%d · %s（%s）" % [int(entry["seat"]) + 1, str(entry["name"]), str(entry["role"])],
			13,
			UiTheme.LANDLORD if str(entry["role"]) == "地主" else UiTheme.TEXT
		))
		head.add_child(_spacer())
		head.add_child(UiTheme.make_label(
			"剩 %d 张" % int(entry["count"]), 12,
			UiTheme.ACCENT_2 if entry["cards"] != null else UiTheme.MUTED
		))
		box.add_child(head)
		if entry["cards"] != null:
			var cards_label := UiTheme.make_label(str(entry["cards_text"]), 11, UiTheme.MUTED)
			cards_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(cards_label)
		else:
			var hidden := UiTheme.make_label("牌面不可见（调试身份可查看 AI 手牌）", 10, UiTheme.MUTED.darkened(0.2))
			hidden.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			box.add_child(hidden)
		_hand_inspect_box.add_child(box)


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


# ---------------------------------------------------------------------------
# 自动提示
# ---------------------------------------------------------------------------

func _on_auto_hint_toggled(pressed: bool) -> void:
	if pressed:
		_maybe_auto_hint()


func _maybe_auto_hint() -> void:
	if _auto_hint_check == null or not _auto_hint_check.button_pressed:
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


# ---------------------------------------------------------------------------
# 炸弹 / 发牌动画（对齐网页版 app.js）
# ---------------------------------------------------------------------------

func _build_fx_layer() -> void:
	_fx_layer = Control.new()
	_fx_layer.name = "FxLayer"
	_fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_table_area.add_child(_fx_layer)


static func bomb_signature_of(room_state: Dictionary) -> String:
	var combo = room_state.get("currentCombo")
	if typeof(combo) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = combo
	if str(data.get("type", "")) != "bomb":
		return ""
	return "%s:%s:%s:%s:%s:%s:%s:%s:%s" % [
		str(room_state.get("round", "")),
		str(room_state.get("lastPlaySeat", "")),
		str(data.get("key", "")),
		str(data.get("bombKind", "")),
		str(data.get("n", "")),
		str(data.get("m", "")),
		str(data.get("mainRank", "")),
		str(data.get("cardCount", "")),
		str(data.get("bigCount", "")),
	]


func _update_bomb_detection() -> void:
	var signature := bomb_signature_of(state)
	if signature == "":
		_last_bomb_signature = ""
		return
	if not _has_rendered_state or signature == _last_bomb_signature:
		_last_bomb_signature = signature
		return
	_last_bomb_signature = signature
	var combo = state.get("currentCombo")
	_play_bomb_animation(combo if typeof(combo) == TYPE_DICTIONARY else {})


func _play_bomb_animation(combo: Dictionary) -> void:
	if _fx_layer == null or DisplayServer.get_name() == "headless":
		return
	var is_king := str(combo.get("bombKind", "")) == "king"
	var core_text := str(combo.get("label", ""))
	if core_text == "":
		core_text = "王炸" if is_king else "炸弹"
	var duration := 1.1 if is_king else 0.92
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.66, 0.2, 0.34) if is_king else Color(1.0, 0.4, 0.32, 0.3)
	flash.size = _fx_layer.size
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(flash)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fx_layer.add_child(center)
	var core := UiTheme.make_label(core_text, 44, UiTheme.ACCENT if is_king else UiTheme.LANDLORD)
	core.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	core.add_theme_constant_override("outline_size", 6)
	core.modulate.a = 0.0
	center.add_child(core)
	var tween := create_tween()
	tween.tween_property(core, "modulate:a", 1.0, 0.12)
	tween.parallel().tween_property(flash, "color:a", 0.0, duration * 0.6)
	tween.tween_interval(duration * 0.3)
	tween.tween_property(core, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func() -> void:
		_fx_layer.remove_child(flash)
		flash.queue_free()
		_fx_layer.remove_child(center)
		center.queue_free())


func _update_deal_animation() -> void:
	var round_value := int(state.get("round", 0))
	var phase := str(state.get("phase", ""))
	var deal_phase := phase == "bidding" or phase == "landlordAssignment" \
		or phase == "landlordCardSelection" or phase == "firstPlayerSelection" or phase == "playing"
	var should := _has_rendered_state and round_value > 0 and round_value != _dealt_round and deal_phase
	_dealt_round = round_value
	if should:
		_play_deal_animation.call_deferred()


func _play_deal_animation() -> void:
	if _fx_layer == null or DisplayServer.get_name() == "headless":
		return
	var area_size := _table_area.size
	if area_size.x < 160.0 or area_size.y < 120.0:
		return
	var start := area_size * 0.5
	var targets: Array = []
	for panel in _seat_layer.get_children():
		var control := panel as Control
		if control == null or control.size.x < 1.0:
			continue
		targets.append(control.position + control.size * 0.5)
	targets.append(Vector2(area_size.x * 0.5, area_size.y - 12.0))
	if targets.is_empty():
		return
	var total_cards := maxi(42, targets.size() * 10)
	var duration := 0.62
	var gap := 0.032
	var dealt: Array = []
	dealt.resize(targets.size())
	dealt.fill(0)
	for index in total_cards:
		var target_index := index % targets.size()
		var target: Vector2 = targets[target_index]
		var slot := int(dealt[target_index])
		dealt[target_index] = slot + 1
		var card := ColorRect.new()
		card.color = Color(0.96, 0.92, 0.84, 0.92)
		card.size = Vector2(22, 30)
		card.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.position = start - card.size * 0.5
		_fx_layer.add_child(card)
		var jitter := Vector2((slot % 5 - 2) * 10.0, (int(slot / 5) - 1) * 6.0)
		var target_pos: Vector2 = target + jitter - card.size * 0.5
		var card_tween := create_tween()
		card_tween.tween_interval(index * gap)
		card_tween.tween_property(card, "position", target_pos, duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		card_tween.parallel().tween_property(card, "modulate:a", 0.12, duration)
		card_tween.tween_callback(func() -> void:
			_fx_layer.remove_child(card)
			card.queue_free())


func _refresh_export_button() -> void:
	if _export_button == null:
		return
	var ended := str(state.get("phase", "")) == "ended" and typeof(state.get("settlement")) == TYPE_DICTIONARY
	_export_button.disabled = not ended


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
