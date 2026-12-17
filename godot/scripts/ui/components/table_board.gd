extends VBoxContainer
## 中央圆桌牌区子场景根脚本：管理席位布局、底牌、出牌区、结算、倒计时与轻量动画。

signal action_requested(body: Dictionary)
signal group_claim_requested(group_id: String)
signal combo_choice_requested(key: String)
signal seat_right_clicked(seat: int, anchor: Vector2)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const TableRoundView = preload("res://scripts/ui/table_round_view.gd")
const TableCenterView = preload("res://scripts/ui/table_center_view.gd")
const TableCountdownView = preload("res://scripts/ui/table_countdown_view.gd")
const TableOpenHandView = preload("res://scripts/ui/table_open_hand_view.gd")
const TableComboChoiceView = preload("res://scripts/ui/table_combo_choice_view.gd")

const TURN_TIMEOUT_MS := 30000

@onready var _table_area: Control = %TableArea
@onready var _table_ring: Control = %TableRing
@onready var _seat_layer: Control = %SeatLayer
@onready var _felt_panel: PanelContainer = %FeltPanel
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
@onready var _settlement_overlay: Control = %SettlementOverlay
@onready var _settlement_panel: PanelContainer = %SettlementPanel
@onready var _settlement_close_button: Button = %SettlementCloseButton
@onready var _settlement_box: VBoxContainer = %SettlementBox
@onready var _combo_box: VBoxContainer = %ComboBox
@onready var _open_hand_popup: PanelContainer = %OpenHandPopup
@onready var _open_hand_title: Label = %OpenHandTitle
@onready var _open_hand_cards: HBoxContainer = %OpenHandCards

var _state: Dictionary = {}
var _bottom_expanded := false
var _turn_client_deadline := 0
var _turn_server_deadline := 0
var _fx_layer: Control = null
var _last_bomb_signature := ""
var _dealt_round := -1
var _has_rendered_state := false
var _settlement_dismissed_key := ""


func _ready() -> void:
	_bottom_toggle.pressed.connect(toggle_bottom_cards)
	_settlement_close_button.pressed.connect(_dismiss_settlement)
	_table_area.resized.connect(_layout_round_seats)
	_table_ring.draw.connect(_draw_table_ring)
	_set_bottom_cards_expanded(false)
	_build_fx_layer()
	_layout_round_seats.call_deferred()


func render_state(
	state: Dictionary,
	seat_name: Callable,
	player_name_by_id: Callable,
	format_score: Callable
) -> void:
	_state = state
	_hide_open_hand()
	TableRoundView.render(
		_seat_layer,
		_table_area,
		_felt_panel,
		_state,
		_emit_action,
		_show_open_hand,
		_hide_open_hand,
		_emit_seat_right_clicked
	)
	_refresh_bottom_and_groups(seat_name)
	_refresh_played(seat_name)
	_refresh_settlement(player_name_by_id, format_score)
	_update_bomb_detection()
	_update_deal_animation()
	_has_rendered_state = true
	_layout_round_seats.call_deferred()


func update_countdowns() -> void:
	_update_turn_countdown()


func show_open_hand(seat: int, seat_panel: Control) -> void:
	_show_open_hand(seat, seat_panel)


func hide_open_hand() -> void:
	_hide_open_hand()


func show_combo_choices(combos: Array) -> void:
	TableComboChoiceView.render(_combo_box, combos, _emit_combo_choice)


func clear_combo_choices() -> void:
	TableComboChoiceView.clear(_combo_box)


func toggle_bottom_cards() -> void:
	_set_bottom_cards_expanded(not _bottom_expanded)


func _emit_action(body: Dictionary) -> void:
	action_requested.emit(body)


func _emit_combo_choice(key: String) -> void:
	combo_choice_requested.emit(key)


func _emit_seat_right_clicked(seat: int, anchor: Vector2) -> void:
	seat_right_clicked.emit(seat, anchor)


func _refresh_bottom_and_groups(seat_name: Callable) -> void:
	_bottom_expanded = TableCenterView.render_bottom_cards(
		_bottom_box,
		_bottom_toggle,
		_bottom_row,
		_state.get("bottomCards", []),
		_bottom_expanded
	)
	TableCenterView.render_groups(
		_group_box,
		_state,
		seat_name,
		func(group_id: String) -> void: group_claim_requested.emit(group_id)
	)


func _refresh_played(seat_name: Callable) -> void:
	TableCenterView.render_played(
		_played_name,
		_played_row,
		_played_combo,
		_state,
		seat_name
	)
	_sync_turn_countdown(seat_name)


func _refresh_settlement(player_name_by_id: Callable, format_score: Callable) -> void:
	var settlement_key := _current_settlement_key()
	if settlement_key == "":
		_settlement_dismissed_key = ""
		_settlement_overlay.visible = false
		TableCenterView.render_settlement(
			_settlement_box,
			_state,
			player_name_by_id,
			format_score
		)
		return
	if settlement_key == _settlement_dismissed_key:
		_settlement_overlay.visible = false
		return
	TableCenterView.render_settlement(
		_settlement_box,
		_state,
		player_name_by_id,
		format_score
	)
	_settlement_overlay.visible = true


func _current_settlement_key() -> String:
	if str(_state.get("phase", "")) != "ended":
		return ""
	var settlement = _state.get("settlement")
	if typeof(settlement) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = settlement
	return "%s:%s:%s:%s" % [
		str(_state.get("round", "")),
		str(data.get("poolScore", "")),
		str(data.get("multiplier", "")),
		str(data.get("winnerSeat", "")),
	]


func _dismiss_settlement() -> void:
	var settlement_key := _current_settlement_key()
	if settlement_key == "":
		_settlement_overlay.visible = false
		return
	_settlement_dismissed_key = settlement_key
	_settlement_overlay.visible = false


func _sync_turn_countdown(seat_name: Callable) -> void:
	var result := TableCountdownView.sync_turn(
		_turn_timer_panel,
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		int(_state.get("phaseTimeoutMs", 0)) if int(_state.get("phaseTimeoutMs", 0)) > 0 else TURN_TIMEOUT_MS,
		_state,
		seat_name,
		_turn_client_deadline,
		_turn_server_deadline
	)
	_turn_client_deadline = int(result["clientDeadline"])
	_turn_server_deadline = int(result["serverDeadline"])


func _update_turn_countdown() -> void:
	if _state.is_empty():
		return
	var phase_timeout := int(_state.get("phaseTimeoutMs", 0))
	TableCountdownView.update_turn(
		_turn_prompt,
		_turn_seconds,
		_turn_timer_bar,
		phase_timeout if phase_timeout > 0 else TURN_TIMEOUT_MS,
		_state,
		func(seat: int) -> String: return _seat_name_from_state(seat),
		_turn_client_deadline
	)


func _seat_name_from_state(seat: int) -> String:
	for player in _state.get("players", []):
		if int(player.get("seat", -1)) == seat:
			return str(player.get("name", "座位 %d" % (seat + 1)))
	return "座位 %d" % (seat + 1)


func _show_open_hand(seat: int, seat_panel: Control) -> void:
	TableOpenHandView.show_for_seat(
		_open_hand_popup,
		_open_hand_title,
		_open_hand_cards,
		_table_area,
		seat_panel,
		seat,
		_state
	)


func _hide_open_hand() -> void:
	TableOpenHandView.hide(_open_hand_popup, _open_hand_cards)


func _layout_round_seats() -> void:
	TableRoundView.layout(_seat_layer, _table_area, _felt_panel, _state)
	_queue_table_ring_redraw()


func _queue_table_ring_redraw() -> void:
	if _table_ring != null:
		_table_ring.queue_redraw()


func _draw_table_ring() -> void:
	TableRoundView.draw(_table_ring, _seat_layer, _table_area, _state)


func _set_bottom_cards_expanded(expanded: bool) -> void:
	_bottom_expanded = expanded
	TableCenterView.set_bottom_expanded(_bottom_box, _bottom_toggle, expanded)


# ---------------------------------------------------------------------------
# 炸弹 / 发牌动画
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
	var signature := bomb_signature_of(_state)
	if signature == "":
		_last_bomb_signature = ""
		return
	if not _has_rendered_state or signature == _last_bomb_signature:
		_last_bomb_signature = signature
		return
	_last_bomb_signature = signature
	var combo = _state.get("currentCombo")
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
	var round_value := int(_state.get("round", 0))
	var phase := str(_state.get("phase", ""))
	var deal_phase := phase == "bidding" or phase == "landlordAssignment" \
		or phase == "landlordCardSelection" or phase == "postLandlordDecision" \
		or phase == "firstPlayerSelection" or phase == "playing"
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


# ---------------------------------------------------------------------------
# 测试与组合根 getter
# ---------------------------------------------------------------------------

func get_seat_layer() -> Control:
	return _seat_layer


func seat_at_global_point(global_point: Vector2) -> int:
	if _seat_layer == null:
		return -1
	for panel in _seat_layer.get_children():
		var control := panel as Control
		if control != null and control.get_global_rect().has_point(global_point):
			return int(control.get_meta("seat", -1))
	return -1


func get_seat_panel(seat: int) -> Control:
	if _seat_layer == null:
		return null
	for panel in _seat_layer.get_children():
		var control := panel as Control
		if control != null and int(control.get_meta("seat", -1)) == seat:
			return control
	return null


func get_felt_panel() -> PanelContainer:
	return _felt_panel


func get_table_area() -> Control:
	return _table_area


func get_table_ring() -> Control:
	return _table_ring


func get_bottom_toggle() -> Button:
	return _bottom_toggle


func get_bottom_box() -> ScrollContainer:
	return _bottom_box


func get_group_box() -> VBoxContainer:
	return _group_box


func get_played_name() -> Label:
	return _played_name


func get_played_row() -> HBoxContainer:
	return _played_row


func get_played_combo() -> Label:
	return _played_combo


func get_turn_timer_panel() -> PanelContainer:
	return _turn_timer_panel


func get_turn_prompt() -> Label:
	return _turn_prompt


func get_turn_seconds() -> Label:
	return _turn_seconds


func get_turn_timer_bar() -> ProgressBar:
	return _turn_timer_bar


func get_combo_box() -> VBoxContainer:
	return _combo_box


func get_settlement_box() -> VBoxContainer:
	return _settlement_box


func get_settlement_overlay() -> Control:
	return _settlement_overlay


func get_settlement_panel() -> PanelContainer:
	return _settlement_panel


func get_settlement_close_button() -> Button:
	return _settlement_close_button


func is_settlement_visible() -> bool:
	return _settlement_overlay != null and _settlement_overlay.visible


func get_open_hand_popup() -> PanelContainer:
	return _open_hand_popup


func get_open_hand_title() -> Label:
	return _open_hand_title


func get_open_hand_cards() -> HBoxContainer:
	return _open_hand_cards
