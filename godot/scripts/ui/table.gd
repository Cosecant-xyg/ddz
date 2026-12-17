extends Control
## 牌桌主场景组合根：装配子场景、处理状态路由、弹窗、导出与兼容接口。
## 具体视图由 components/table/*.tscn 子场景负责，避免在代码里堆积节点创建逻辑。

signal action_requested(body: Dictionary)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableBoard = preload("res://scripts/ui/components/table_board.gd")
const TableHintController = preload("res://scripts/ui/table_hint_controller.gd")
const TableNumberFormat = preload("res://scripts/ui/table_number_format.gd")
const RulesModel = preload("res://scripts/ui/rules_modal_model.gd")
const ScoreboardModel = preload("res://scripts/ui/scoreboard_model.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")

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
var _auto_hint_sent_key := ""
var _gift_target_seat := -1
var _gift_target_player_id := ""
var _gift_viewer_id := ""

@onready var _top_bar = %TopBar
@onready var _table_board = %TableBoard
@onready var _left_rail = %LeftRail
@onready var _right_rail = %RightRail
@onready var _hand_panel = %HandPanel
@onready var _modal_component = %ModalLayer
@onready var _export_dialog = %ExportDialog
@onready var _gift_popup = %GiftPopup
@onready var _play_voice = %PlayVoice


func _ready() -> void:
	_top_bar.rules_requested.connect(_open_rules)
	_top_bar.scoreboard_requested.connect(_open_scoreboard)
	_top_bar.export_requested.connect(_open_export_dialog)
	_top_bar.settings_requested.connect(_open_settings)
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
	_table_board.seat_right_clicked.connect(_on_seat_right_clicked)
	_gift_popup.gift_selected.connect(_on_gift_selected)

	_modal_layer = _modal_component.get_layer()
	_modal_panel = _modal_component.get_panel()
	_modal_title = _modal_component.get_title_label()
	_modal_body = _modal_component.get_body()
	_export_dialog.file_selected.connect(_save_export)
	set_process(true)


# ---------------------------------------------------------------------------
# 状态刷新与动作路由
# ---------------------------------------------------------------------------

func update_state(new_state: Dictionary) -> void:
	state = new_state
	_table_board.hide_open_hand()
	_close_gift_if_invalid()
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
	_play_voice.sync_state(state)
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
		if _modal_component != null and _modal_component.is_open() and _modal_component.get_mode() == "scoreboard":
			_modal_component.show_scoreboard(_archives, state.get("players", []))


func handle_error(action: String, message: String, details: Dictionary) -> void:
	set_status_line(message, true)
	if action == "play" and details.has("combos"):
		if _selected_ids.is_empty() and not _pending_play_ids.is_empty():
			_hand_panel.set_selection(_pending_play_ids)
		if not _selected_ids.is_empty():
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
	var play_ids := _selected_ids.duplicate()
	_pending_play_ids = play_ids.duplicate()
	_send({ "action": "play", "cardIds": play_ids })
	_combo_box_clear()
	_hand_panel.clear_selection()


func _send_play_with_key(key: String) -> void:
	if _pending_play_ids.is_empty():
		return
	var play_ids := _pending_play_ids.duplicate()
	_send({ "action": "play", "cardIds": play_ids, "declaredKey": key })
	_combo_box_clear()
	_hand_panel.clear_selection()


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


## 右键其他玩家席位：打开紧凑送礼浮层，不占用底部操作区。
func _on_seat_right_clicked(target_seat: int, anchor: Vector2) -> void:
	var items: Array = state.get("socialGiftItems", [])
	if items.is_empty():
		set_status_line("暂无可用礼物")
		return
	var viewer_seat := int(state.get("viewerSeat", -1))
	if target_seat < 0 or target_seat == viewer_seat:
		return
	var target_player: Dictionary = {}
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == target_seat:
			target_player = player
			break
	if target_player.is_empty() or bool(target_player.get("empty", false)):
		return
	var viewer_id := str(state.get("viewerId", ""))
	var target_player_id := str(target_player.get("id", ""))
	if target_player_id == "" or target_player_id == viewer_id:
		return
	_gift_target_seat = target_seat
	_gift_target_player_id = target_player_id
	_gift_viewer_id = viewer_id
	_gift_popup.show_for(
		target_seat,
		str(target_player.get("name", "座位 %d" % (target_seat + 1))),
		items,
		anchor
	)


func _close_gift_if_invalid() -> void:
	if _gift_popup == null or not _gift_popup.is_open():
		return
	var viewer_id := str(state.get("viewerId", ""))
	if state.is_empty() or viewer_id != _gift_viewer_id \
			or _gift_popup.get_target_seat() != _gift_target_seat:
		_gift_popup.hide_popup()
		return
	for player in state.get("players", []):
		if int(player.get("seat", -1)) != _gift_target_seat:
			continue
		var player_id := str(player.get("id", ""))
		if bool(player.get("empty", false)) or player_id == "" \
				or player_id != _gift_target_player_id or player_id == viewer_id:
			_gift_popup.hide_popup()
		return
	_gift_popup.hide_popup()


func _input(event: InputEvent) -> void:
	# 席位卡片内可能有“换位/踢出”等按钮，右键不依赖子控件冒泡，统一由牌桌命中。
	if not (event is InputEventMouseButton) or not event.pressed \
			or event.button_index != MOUSE_BUTTON_RIGHT:
		return
	if not is_visible_in_tree() or _table_board == null or _gift_popup == null:
		return
	if _modal_layer != null and _modal_layer.visible:
		return
	var point: Vector2 = (event as InputEventMouseButton).position
	if _gift_popup.is_open() \
			and _gift_popup.get_panel().get_global_rect().has_point(point):
		return
	var seat: int = int(_table_board.seat_at_global_point(point))
	if seat < 0:
		if _gift_popup.is_open():
			_gift_popup.hide_popup()
		return
	var anchor: Vector2 = point
	var seat_panel: Control = _table_board.get_seat_panel(seat)
	if seat_panel != null:
		anchor = seat_panel.global_position + Vector2(seat_panel.size.x, seat_panel.size.y * 0.5)
	_on_seat_right_clicked(seat, anchor)
	get_viewport().set_input_as_handled()


func _on_gift_selected(target_seat: int, item_id: String) -> void:
	_send({ "action": "gift", "targetSeat": target_seat, "itemId": item_id })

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
	return TableNumberFormat.format_score(value)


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


func get_gift_popup():
	return _gift_popup


func get_play_voice():
	return _play_voice


static func bomb_signature_of(room_state: Dictionary) -> String:
	return TableBoard.bomb_signature_of(room_state)


func _open_modal(title_text: String, mode: String) -> VBoxContainer:
	_modal_mode = mode
	return _modal_component.open(title_text, mode)


func _close_modal() -> void:
	_modal_mode = ""
	_modal_component.close()

# ---------------------------------------------------------------------------
# 规则说明（对齐网页版 rules-history.js 文案）
# ---------------------------------------------------------------------------

func _open_rules() -> void:
	_modal_mode = "rules"
	_modal_component.show_rules(state)


static func rules_sections(room_state: Dictionary) -> Array:
	return RulesModel.build_sections(room_state)

# ---------------------------------------------------------------------------
# 计分榜（对齐网页版 scoreboard.js）
# ---------------------------------------------------------------------------

func _open_scoreboard() -> void:
	_modal_mode = "scoreboard"
	if not _archives_loaded or _archives_count != int(state.get("archiveCount", -1)):
		_archives_loaded = false
		_modal_component.show_scoreboard_loading()
		_send({ "action": "archives" })
		return
	_modal_component.show_scoreboard(_archives, state.get("players", []))


func _render_scoreboard() -> void:
	_modal_component.show_scoreboard(_archives, state.get("players", []))


static func archive_player_key(player: Dictionary) -> String:
	return ScoreboardModel.archive_player_key(player)


static func scoreboard_players(archives: Array, room_players: Array) -> Array:
	return ScoreboardModel.scoreboard_players(archives, room_players)


static func archive_delta_for(archive: Dictionary, player: Dictionary) -> Variant:
	return ScoreboardModel.archive_delta_for(archive, player)

# ---------------------------------------------------------------------------
# 对局记录导出（对齐网页版 saveHistory）
# ---------------------------------------------------------------------------

func _open_settings() -> void:
	_modal_mode = "settings"
	var settings = _modal_component.show_settings(_play_voice.get_volume_percent())
	if settings != null and settings.has_signal("volume_changed"):
		settings.connect("volume_changed", Callable(_play_voice, "set_volume_percent"))

func _open_export_dialog() -> void:
	if str(state.get("phase", "")) != "ended" or typeof(state.get("settlement")) != TYPE_DICTIONARY:
		set_status_line("本局结束后才能导出对局记录", true)
		return
	_export_dialog.open_for_room(state)


func _save_export(path: String) -> void:
	var message: String = _export_dialog.write_text(path, build_export_text())
	set_status_line(message, message.begins_with("导出失败"))


func build_export_text() -> String:
	return TableExportModel.build_export_text(state, _current_export_events())


func export_filename() -> String:
	return TableExportModel.export_filename(state)


static func export_timestamp() -> String:
	return TableExportModel.export_timestamp()


static func export_mode_text(room_state: Dictionary) -> String:
	return TableExportModel.export_mode_text(room_state)


static func export_round_events(room_state: Dictionary) -> Array:
	return TableExportModel.export_round_events(room_state)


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
	return TableExportModel.history_event_text(entry)


static func setup_event_lines(event: Dictionary) -> PackedStringArray:
	return TableExportModel.setup_event_lines(event)


static func ai_preference_event_text(event: Dictionary) -> String:
	return TableExportModel.ai_preference_event_text(event)


static func cards_display_text(cards) -> String:
	return TableExportModel.cards_display_text(cards)


static func _suit_order_of(card) -> int:
	return TableExportModel.suit_order_of(card)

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


static func _all_same_number(values: Array) -> bool:
	return RulesModel.all_same_number(values)
