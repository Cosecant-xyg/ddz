extends Control
## 牌桌界面：固定结构在 table.tscn 中编辑，脚本负责状态绑定、动态牌面与网络动作。

signal action_requested(body: Dictionary)
signal leave_requested

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const CardView = preload("res://scripts/ui/card_view.gd")
const HandView = preload("res://scripts/ui/hand_view.gd")
const Cards = preload("res://scripts/core/cards.gd")
const Util = preload("res://scripts/core/util.gd")
const TURN_TIMEOUT_MS := 30000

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
var _turn_client_deadline := 0
var _turn_server_deadline := 0
var _hint_index := 0
var _hint_cursor_key := ""

@onready var _room_label: Label = %RoomLabel
@onready var _mode_label: Label = %ModeLabel
@onready var _phase_label: Label = %PhaseLabel
@onready var _latency_label: Label = %LatencyLabel
@onready var _table_area: Control = %TableArea
@onready var _table_ring: Control = %TableRing
@onready var _seat_layer: Control = %SeatLayer
@onready var _felt_panel: PanelContainer = %FeltPanel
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
		var recommendation = data.get("recommendation")
		var applied_index := _apply_hint(recommendation)
		if applied_index >= 0:
			var hint_count := 0
			if recommendation != null and typeof(recommendation) == TYPE_DICTIONARY:
				hint_count = int(recommendation.get("hintCount", 0))
			_hint_index = (applied_index + 1) % maxi(1, hint_count)
		_reset_hint_cursor_if_needed()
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
	_reset_hint_cursor_if_needed()
	_send({ "action": "recommend", "hintIndex": _hint_index })


## 返回已应用的提示序号；非出牌提示返回 -1。
func _apply_hint(hint) -> int:
	if hint == null or typeof(hint) != TYPE_DICTIONARY:
		set_status_line("提示：没有可出的牌")
		return -1
	var data: Dictionary = hint
	var label := str(data.get("label", ""))
	var index := int(data.get("hintIndex", 0))
	var count := int(data.get("hintCount", 0))
	match str(data.get("action", "")):
		"play":
			var ids: Array = []
			for card in data.get("cards", []):
				if typeof(card) == TYPE_DICTIONARY:
					ids.append(str(card.get("id", "")))
			_hand_view.set_selection(ids)
			if count > 1:
				var prefix := "提示 %d/%d：" % [index + 1, count]
				set_status_line("%s%s（再点提示切换）" % [prefix, label])
			else:
				set_status_line("提示：%s" % (label if label != "" else "已选择可出的牌"))
			return index
		"pass":
			_hand_view.clear_selection()
			set_status_line("提示：要不起")
			return 0
		"claimGroup":
			set_status_line("提示：选择第 %d 组地主牌" % (int(data.get("groupIndex", 0)) + 1))
		"firstPlayer":
			set_status_line("提示：%s" % label)
		_:
			set_status_line("提示：%s" % label if label != "" else "提示：暂无可用操作")
	return -1


func _reset_hint_cursor_if_needed() -> void:
	var key := _hint_key()
	if key != _hint_cursor_key:
		_hint_cursor_key = key
		_hint_index = 0


func _hint_key() -> String:
	return "%s|%s|%s|%s" % [
		str(state.get("phase", "")),
		str(state.get("turnSeat", "")),
		str(state.get("yourHand", []).size()),
		str(state.get("currentCombo", {}).get("key", "") if state.get("currentCombo") != null else ""),
	]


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
		var played := int(counts.get(str(rank), counts.get(rank, 0)))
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
		var total: int = cell[1]
		var played: int = cell[2]
		var left: int = cell[3]
		var color: Color = UiTheme.ACCENT_2 if left == 0 else UiTheme.TEXT
		box.add_child(UiTheme.make_label(Cards.rank_label(cell[0]), 12, UiTheme.MUTED))
		var value := UiTheme.make_label("%d /\n%d" % [played, left], 12, color)
		value.tooltip_text = "%s：已出 %d 张，剩余 %d 张" % [Cards.rank_label(cell[0]), played, left]
		box.add_child(value)
		_counter_grid.add_child(box)


func _refresh_opponents() -> void:
	_clear_container(_seat_layer)
	var can_manage := bool(state.get("canManageRoom", false))
	var phase := str(state.get("phase", ""))
	var active_seat = _active_action_seat()
	var players: Array = state.get("players", [])
	var compact := players.size() >= 9
	for player in players:
		var seat := int(player.get("seat", 0))
		var panel: Control
		if bool(player.get("empty", false)):
			panel = _empty_seat_panel(seat, can_manage, compact)
		else:
			panel = _seat_panel(player, seat, active_seat, can_manage, phase, compact)
		panel.set_meta("seat", seat)
		_seat_layer.add_child(panel)
	_layout_round_seats()


func _active_action_seat():
	var phase := str(state.get("phase", ""))
	match phase:
		"bidding":
			return state.get("bidTurnSeat")
		"landlordAssignment":
			return state.get("pendingAssignmentSeat")
		"playing":
			return state.get("turnSeat")
	return null


func _seat_panel(
	player: Dictionary,
	seat: int,
	active_seat,
	can_manage: bool,
	phase: String,
	compact: bool
) -> Control:
	var viewer_seat := int(state.get("viewerSeat", -1))
	var is_active: bool = active_seat != null and int(active_seat) == seat
	var connected := bool(player.get("connected", true))
	var is_landlord := bool(player.get("isLandlord", false))
	var border: Color = UiTheme.DANGER if not connected else (UiTheme.LANDLORD if is_landlord else (UiTheme.ACCENT if is_active else UiTheme.LINE_SOFT))
	var bg: Color = UiTheme.PANEL_3 if is_active else UiTheme.PANEL_2
	var style := UiTheme.panel_style(bg, border, 10, 2 if is_active or is_landlord or not connected else 1)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	var panel := UiTheme.make_panel(style)
	panel.clip_contents = true
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 4)
	var name_label := UiTheme.make_label(
		"%d · %s" % [seat + 1, str(player.get("name", "?"))],
		12 if compact else 13,
		UiTheme.TEXT
	)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(name_label)
	if seat == viewer_seat:
		head.add_child(UiTheme.make_label("我", 10, UiTheme.ACCENT))
	if bool(player.get("isBot", false)):
		head.add_child(UiTheme.make_label("AI", 10, UiTheme.MUTED))
	if can_manage and not bool(player.get("isBot", false)) and (phase == "waiting" or phase == "ended"):
		var kick := UiTheme.make_button("×")
		kick.theme_type_variation = &"GhostButton"
		kick.custom_minimum_size = Vector2(20, 20)
		kick.tooltip_text = "移出 %s" % str(player.get("name", ""))
		kick.add_theme_font_size_override("font_size", 11)
		kick.pressed.connect(func() -> void: _send({ "action": "adminKick", "seat": seat }))
		head.add_child(kick)
	box.add_child(head)

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 4)
	var role := "地主" if is_landlord else "农民"
	var role_color: Color = UiTheme.LANDLORD if is_landlord else UiTheme.ACCENT_2
	stats.add_child(UiTheme.make_label(role, 10 if compact else 11, role_color))
	stats.add_child(UiTheme.make_label(
		"剩 %d" % int(player.get("cardCount", 0)),
		10 if compact else 11,
		UiTheme.TEXT if connected else UiTheme.DANGER
	))
	stats.add_child(_spacer())
	stats.add_child(UiTheme.make_label(
		"积分 %s" % _format_score(player.get("score", 0)),
		11 if compact else 13,
		UiTheme.ACCENT
	))
	box.add_child(stats)

	var extras: PackedStringArray = []
	if not connected:
		extras.append("离线")
	var bids: Array = state.get("bids", [])
	var bid_value = bids[seat] if seat < bids.size() else null
	if bid_value != null:
		extras.append("叫 %s" % ("不叫" if int(bid_value) == 0 else "%d 分" % int(bid_value)))
	if int(player.get("markerCount", 0)) > 0:
		extras.append("标记 ×%d" % int(player.get("markerCount", 0)))
	if player.get("finishedPosition") != null:
		extras.append("第 %d 名" % int(player["finishedPosition"]))
	if is_active:
		extras.append("当前行动")
	if not extras.is_empty():
		var detail := UiTheme.make_label(
			" · ".join(extras),
			9 if compact else 10,
			UiTheme.ACCENT if is_active else UiTheme.MUTED
		)
		detail.clip_text = true
		detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		box.add_child(detail)
	panel.tooltip_text = "%d · %s\n%s · 剩余 %d 张 · 积分 %s" % [
		seat + 1,
		str(player.get("name", "?")),
		role,
		int(player.get("cardCount", 0)),
		_format_score(player.get("score", 0)),
	]
	return panel


func _empty_seat_panel(seat: int, can_manage: bool, compact: bool = false) -> Control:
	var style := UiTheme.panel_style(UiTheme.BG_2, UiTheme.LINE_SOFT, 10)
	style.content_margin_left = 7.0
	style.content_margin_right = 7.0
	style.content_margin_top = 6.0
	style.content_margin_bottom = 6.0
	var panel := UiTheme.make_panel(style)
	panel.clip_contents = true
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	box.add_child(UiTheme.make_label("%d · 空位" % [seat + 1], 12 if compact else 14, UiTheme.MUTED))
	box.add_child(UiTheme.make_label("等待玩家", 9 if compact else 10, UiTheme.MUTED.darkened(0.12)))
	if can_manage:
		var add_bot := UiTheme.make_button("添加 AI")
		add_bot.theme_type_variation = &"GhostButton"
		add_bot.add_theme_font_size_override("font_size", 9 if compact else 10)
		add_bot.pressed.connect(func() -> void: _send({ "action": "addBots" }))
		box.add_child(add_bot)
	panel.tooltip_text = "座位 %d 为空，可添加 AI" % (seat + 1)
	return panel


func _layout_round_seats() -> void:
	if _seat_layer == null or _table_area == null or _felt_panel == null:
		return
	var panels: Array = _seat_layer.get_children()
	var total := panels.size()
	if total == 0:
		return
	var table_size := _table_area.size
	if table_size.x <= 1.0 or table_size.y <= 1.0:
		return
	var metrics := _round_table_metrics(total)
	var center: Vector2 = metrics["center"]
	var radius: Vector2 = metrics["radius"]
	var card_size: Vector2 = metrics["cardSize"]
	var viewer_seat := int(state.get("viewerSeat", -1))
	for index in total:
		var panel := panels[index] as Control
		if panel == null:
			continue
		var seat := int(panel.get_meta("seat", index))
		var order_index := index
		if viewer_seat >= 0:
			order_index = posmod(seat - viewer_seat, total)
		var angle := PI * 0.5 + TAU * float(order_index) / float(total)
		var point := center + Vector2(cos(angle) * radius.x, sin(angle) * radius.y)
		panel.size = card_size
		panel.position = point - card_size * 0.5
		panel.set_meta("ringIndex", order_index)
	var felt_size := Vector2(
		clampf(radius.x * 1.12, 230.0, 420.0),
		clampf(radius.y * 1.18, 112.0, 176.0)
	)
	_felt_panel.position = center - felt_size * 0.5
	_felt_panel.size = felt_size
	_queue_table_ring_redraw()


func _queue_table_ring_redraw() -> void:
	if _table_ring != null:
		_table_ring.queue_redraw()


func _round_table_metrics(total: int) -> Dictionary:
	var table_size := _table_area.size
	var card_size := _seat_card_size(total)
	# 牌桌优先铺满中央可用区域；再用席位尺寸限制半径，避免卡片被裁切。
	var max_rx := maxf(72.0, table_size.x * 0.5 - card_size.x * 0.5 - 12.0)
	var max_ry := maxf(62.0, table_size.y * 0.5 - card_size.y * 0.5 - 10.0)
	# 0.48 在常规窗口下会命中 max_rx/max_ry，同时保留极窄窗口的缩放余量。
	var horizontal_share := 0.48
	var vertical_share := 0.48
	var radius := Vector2(
		clampf(table_size.x * horizontal_share, minf(120.0, max_rx), max_rx),
		clampf(table_size.y * vertical_share, minf(85.0, max_ry), max_ry)
	)
	# 上下等距，圆桌不再被压成一条偏上的扁椭圆。
	var center := table_size * 0.5
	return {
		"center": center,
		"radius": radius,
		"cardSize": card_size,
	}


func _seat_card_size(total: int) -> Vector2:
	if total <= 4:
		return Vector2(148, 78)
	if total <= 6:
		return Vector2(136, 72)
	if total <= 8:
		return Vector2(126, 66)
	if total <= 10:
		return Vector2(116, 62)
	return Vector2(104, 58)


func _draw_table_ring() -> void:
	if _table_ring == null or _seat_layer == null or _seat_layer.get_child_count() == 0:
		return
	var metrics := _round_table_metrics(_seat_layer.get_child_count())
	var center: Vector2 = metrics["center"]
	var radius: Vector2 = metrics["radius"]
	var outer := _ellipse_points(center, radius.x + 10.0, radius.y + 10.0)
	_table_ring.draw_colored_polygon(outer, Color("#071a13"))
	var rim := _ellipse_points(center, radius.x + 4.0, radius.y + 4.0)
	_table_ring.draw_colored_polygon(rim, Color("#2b5d48"))
	var felt := _ellipse_points(center, radius.x - 2.0, radius.y - 2.0)
	_table_ring.draw_colored_polygon(felt, Color("#153b2b"))
	var accent := _ellipse_points(center, radius.x + 4.0, radius.y + 4.0)
	accent.append(accent[0])
	_table_ring.draw_polyline(accent, Color(0.55, 0.82, 0.66, 0.22), 1.5, true)
	var inner := _ellipse_points(center, radius.x * 0.69, radius.y * 0.69)
	inner.append(inner[0])
	_table_ring.draw_polyline(inner, Color(0.48, 0.75, 0.59, 0.12), 1.0, true)


func _ellipse_points(center: Vector2, radius_x: float, radius_y: float, segments: int = 96) -> PackedVector2Array:
	var points := PackedVector2Array()
	for index in segments:
		var angle := TAU * float(index) / float(segments)
		points.append(center + Vector2(cos(angle) * radius_x, sin(angle) * radius_y))
	return points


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
	_status_lines[0].text = "地主：%s · 名额 %s" % [landlord_text, str(mode.get("landlordSlots", 1))]
	_status_lines[1].text = "当前：%s · 地主 %s/%s · 农民 %s/%s" % [
		current,
		str(state.get("landlordFinishedMarkers", 0)),
		str(state.get("landlordWinNeed", "?")),
		str(state.get("farmerFinishedCount", 0)),
		str(state.get("farmerWinNeed", "?")),
	]
	_status_lines[2].text = "总分 %s · 倍率 x%s · 炸弹 %d · 胜者 %s" % [
		_format_score(state.get("baseScore", 0)),
		_format_score(state.get("multiplier", 1)),
		int(state.get("bombCount", 0)),
		_seat_name(int(state.get("winnerSeat", -1))) if state.get("winnerSeat") != null else "—",
	]


func _refresh_bottom_and_groups() -> void:
	for child in _bottom_row.get_children():
		child.queue_free()
	var bottom_cards: Array = state.get("bottomCards", [])
	_bottom_toggle.visible = not bottom_cards.is_empty()
	if bottom_cards.is_empty():
		_bottom_expanded = false
	_set_bottom_cards_expanded(_bottom_expanded)
	for card in bottom_cards:
		_bottom_row.add_child(_bottom_card(card))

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
	_played_row.alignment = BoxContainer.ALIGNMENT_CENTER
	if cards.is_empty():
		_played_name.text = "本轮未开牌"
		_played_combo.text = ""
	else:
		_played_name.text = "%s 出牌" % _seat_name(int(last_seat)) if last_seat != null else "出牌"
		for card in cards:
			_played_row.add_child(_mini_card(card))
		var combo: Dictionary = state.get("currentCombo", {}) if state.get("currentCombo") != null else {}
		_played_combo.text = str(combo.get("label", ""))
	_sync_turn_countdown()


func _sync_turn_countdown() -> void:
	var phase := str(state.get("phase", ""))
	var server_deadline := int(state.get("turnDeadline", 0))
	if phase != "playing" or state.get("turnSeat") == null or server_deadline <= 0:
		_turn_client_deadline = 0
		_turn_server_deadline = 0
		_turn_timer_panel.visible = false
		return
	if server_deadline != _turn_server_deadline or _turn_client_deadline <= 0:
		var remaining := maxi(0, int(state.get("turnRemainingMs", 0)))
		_turn_client_deadline = Time.get_ticks_msec() + remaining
		_turn_server_deadline = server_deadline
	_turn_timer_panel.visible = true
	_update_turn_countdown()


func _update_turn_countdown() -> void:
	if _turn_client_deadline <= 0:
		return
	var remaining := maxi(0, _turn_client_deadline - Time.get_ticks_msec())
	var seconds := int(ceil(float(remaining) / 1000.0))
	var my_turn: bool = state.get("turnSeat") != null \
		and int(state.get("turnSeat", -1)) == int(state.get("viewerSeat", -1))
	var ratio := clampf(float(remaining) / float(TURN_TIMEOUT_MS), 0.0, 1.0)
	_turn_timer_bar.value = ratio * 100.0
	if remaining <= 0:
		_turn_prompt.text = "超时处理中"
		_turn_seconds.text = "剩余 0 秒"
	elif my_turn:
		_turn_prompt.text = "轮到你了"
		_turn_seconds.text = "剩余 %d 秒" % seconds
	else:
		_turn_prompt.text = "等待 %s" % _seat_name(int(state.get("turnSeat", -1)))
		_turn_seconds.text = "剩余 %d 秒" % seconds
	var warning := remaining <= 10000
	var color := UiTheme.DANGER if warning else UiTheme.ACCENT
	_turn_prompt.add_theme_color_override("font_color", color)
	_turn_seconds.add_theme_color_override("font_color", color)
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	fill.set_corner_radius_all(99)
	_turn_timer_bar.add_theme_stylebox_override("fill", fill)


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
		var hint_btn := UiTheme.make_button("提示")
		hint_btn.theme_type_variation = &"GhostButton"
		hint_btn.tooltip_text = "选择一组合法出牌；再次点击切换下一组"
		hint_btn.pressed.connect(_send_hint)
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
	_update_turn_countdown()


# ---------------------------------------------------------------------------
# 小工具
# ---------------------------------------------------------------------------

func _send(body: Dictionary) -> void:
	action_requested.emit(body)


func _toggle_left_rail() -> void:
	_set_left_rail_expanded(not _left_rail_body.visible)


func _set_left_rail_expanded(expanded: bool) -> void:
	_left_rail_body.visible = expanded
	_left_rail_title.visible = expanded
	_left_rail_wrapper.custom_minimum_size.x = 230.0 if expanded else 34.0
	_left_rail_collapse.text = "<" if expanded else ">"
	_left_rail_collapse.tooltip_text = "收起左侧工具栏" if expanded else "展开左侧工具栏"
	_layout_round_seats.call_deferred()


func _toggle_info_rail() -> void:
	_set_info_rail_expanded(not _info_tabs.visible)


func _set_info_rail_expanded(expanded: bool) -> void:
	_info_tabs.visible = expanded
	_rail_title.visible = expanded
	_right_rail_wrapper.custom_minimum_size.x = 332.0 if expanded else 34.0
	_rail_collapse.text = ">" if expanded else "<"
	_rail_collapse.tooltip_text = "收起历史记录和聊天" if expanded else "展开历史记录和聊天"
	_layout_round_seats.call_deferred()


func _toggle_bottom_cards() -> void:
	_set_bottom_cards_expanded(not _bottom_expanded)


func _set_bottom_cards_expanded(expanded: bool) -> void:
	_bottom_expanded = expanded
	_bottom_box.visible = expanded and _bottom_toggle.visible
	_bottom_toggle.text = "地主牌 ▴" if expanded else "地主牌 ▸"
	_bottom_toggle.tooltip_text = "收起地主牌" if expanded else "查看地主牌"
	_layout_round_seats.call_deferred()


func _bottom_card(card) -> Control:
	if typeof(card) != TYPE_DICTIONARY:
		return UiTheme.make_label("?", 11, UiTheme.TEXT)
	var view := CardView.new()
	view.configure(card, false, Vector2(30, 44))
	return view


func _toggle_counter() -> void:
	var expanded := not _counter_grid.visible
	_counter_grid.visible = expanded
	_counter_sub.visible = expanded
	_counter_toggle.text = "▾" if expanded else "▸"
	_counter_toggle.tooltip_text = "收起记牌器" if expanded else "展开记牌器"


func _clear_container(container: Node) -> void:
	for child in container.get_children():
		container.remove_child(child)
		child.queue_free()


func _toggle_button(title: String, is_on: bool, action: String) -> Button:
	var button := UiTheme.make_button("%s：%s" % [title, "开" if is_on else "关"], is_on)
	button.pressed.connect(func() -> void: _send({ "action": action, "enabled": not is_on }))
	return button


func _mini_card(card) -> Control:
	if typeof(card) != TYPE_DICTIONARY:
		return UiTheme.make_label("?", 13, UiTheme.TEXT)
	var view := CardView.new()
	# 中央公共牌与 PlayedRow 的负间距配合，长顺子也不会把面板撑到满屏。
	view.configure(card, false, Vector2(34, 50))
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
		_history_entries.append(data)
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
	if test_mode and test_config != null and deck_count > 0 and landlord_slots > 0:
		group_size = (54.0 * deck_count - player_count * farmer_hand) / float(landlord_slots)
	var config_lines: Array = []
	if mode.is_empty():
		config_lines.append("等待加入房间")
	else:
		config_lines.append("人数：%d 人" % player_count)
		config_lines.append("牌副数：%d 副（%d 张）" % [deck_count, deck_count * 54])
		config_lines.append("地主标记：%d 个" % landlord_slots)
		config_lines.append("农民手牌：%d 张" % farmer_hand)
		config_lines.append("每组地主牌：%s 张" % _format_score(group_size))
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
		deal_lines.append("一名玩家拿到两个标记时成为“独龙”，会拿走两组地主牌；两个标记分开时，两名地主各拿一组。")
		deal_lines.append("地主牌组内按牌面从大到小排列，地主选择自己的一组。")
		deal_lines.append("地主到下一个地主之间农民数最多者先出；并列时由地主决定（两名地主都是 AI 时，AI 按各自手牌计算先手优势）。")
	else:
		deal_lines.append("经典 3 人模式：每人 17 张，叫分决定地主。")
		deal_lines.append("地主获得 3 张底牌，底牌公开。")
		deal_lines.append("地主先出牌。")
	var play_lines: Array = [
		"牌型：单张、对子、顺子（≥5 张，3~A）、连对（≥3 对）、三带、四带、飞机、星炸、王炸。",
		"N 带 M：带单/带对数量为 floor(N/2) 组，必须同 N、同类型且主牌更大才能压。",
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
	victory_lines.append("独龙局：一名玩家拿两个名额，农民人数为 5；普通双地主局农民人数为 4。")
	victory_lines.append("先达到本阵营胜利条件的一方获胜。")
	victory_lines.append("底分 10；炸弹/王炸使倍率翻倍；按实际地主/农民人数分摊分数。")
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
