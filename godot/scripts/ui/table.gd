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

var _test_built := false
var _test_controls: Dictionary = {}
var _history_text := ""
var _bottom_expanded := false


func _ready() -> void:
	_leave_button.pressed.connect(func() -> void: leave_requested.emit())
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
		_apply_hint(data.get("recommendation"))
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
		_toggle_button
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
	for player in state.get("players", []):
		if bool(player.get("empty", false)):
			_send({ "action": "moveSeat", "targetSeat": int(player.get("seat", 0)) })
			return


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


func _append_history(entries: Array) -> void:
	var result := TableHistoryView.append(_history_log, entries, _last_seq, _history_text)
	_last_seq = int(result["lastSeq"])
	_history_text = str(result["text"])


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
