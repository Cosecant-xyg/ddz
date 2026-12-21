extends RefCounted
## 中央牌桌轻量特效：管理 FxLayer、炸弹提示动画和每局发牌动画。
## 首帧不触发动画；headless 环境直接跳过视觉演出。

const TableGiftFx = preload("res://scripts/ui/table_gift_fx.gd")
const TableComboFx = preload("res://scripts/ui/table_combo_fx.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")

var gifts: TableGiftFx
var combo_fx: TableComboFx
var fx_layer: Control = null
var last_bomb_signature := ""
var dealt_round := -1
var has_rendered_state := false
var _deal_owner: Node = null
var _deal_table_area: Control = null
var _deal_seat_layer: Control = null


func build_fx_layer(table_area: Control) -> void:
	if table_area == null:
		return
	fx_layer = Control.new()
	fx_layer.name = "FxLayer"
	fx_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	fx_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table_area.add_child(fx_layer)
	gifts = TableGiftFx.new()
	gifts.name = "GiftFx"
	fx_layer.add_child(gifts)
	combo_fx = TableComboFx.new()
	combo_fx.name = "ComboFx"
	fx_layer.add_child(combo_fx)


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


func update_bomb_detection(room_state: Dictionary, owner: Node) -> void:
	var signature := bomb_signature_of(room_state)
	if signature == "":
		last_bomb_signature = ""
		return
	if not has_rendered_state or signature == last_bomb_signature:
		last_bomb_signature = signature
		return
	last_bomb_signature = signature
	var combo = room_state.get("currentCombo")
	_play_bomb_animation(combo if typeof(combo) == TYPE_DICTIONARY else {}, owner)


func _play_bomb_animation(combo: Dictionary, owner: Node) -> void:
	if fx_layer == null or DisplayServer.get_name() == "headless":
		return
	var is_king := str(combo.get("bombKind", "")) == "king"
	var core_text := str(combo.get("label", ""))
	if core_text == "":
		core_text = "王炸" if is_king else "炸弹"
	var duration := 1.1 if is_king else 0.92
	var flash := ColorRect.new()
	flash.color = Color(1.0, 0.66, 0.2, 0.34) if is_king else Color(1.0, 0.4, 0.32, 0.3)
	flash.size = fx_layer.size
	flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_layer.add_child(flash)
	var center := CenterContainer.new()
	center.set_anchors_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	fx_layer.add_child(center)
	var core := UiTheme.make_label(core_text, 44, UiTheme.TABLE_ACCENT if is_king else UiTheme.LANDLORD)
	core.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.55))
	core.add_theme_constant_override("outline_size", 6)
	core.modulate.a = 0.0
	center.add_child(core)
	var tween := owner.create_tween()
	tween.tween_property(core, "modulate:a", 1.0, 0.12)
	tween.parallel().tween_property(flash, "color:a", 0.0, duration * 0.6)
	tween.tween_interval(duration * 0.3)
	tween.tween_property(core, "modulate:a", 0.0, 0.25)
	tween.tween_callback(func() -> void:
		fx_layer.remove_child(flash)
		flash.queue_free()
		fx_layer.remove_child(center)
		center.queue_free())


func update_deal_animation(room_state: Dictionary, owner: Node, table_area: Control, seat_layer: Control) -> void:
	_deal_owner = owner
	_deal_table_area = table_area
	_deal_seat_layer = seat_layer
	var round_value := int(room_state.get("round", 0))
	var phase := str(room_state.get("phase", ""))
	var deal_phase := phase == "bidding" or phase == "landlordAssignment" \
		or phase == "landlordCardSelection" or phase == "postLandlordDecision" \
		or phase == "firstPlayerSelection" or phase == "playing"
	var should := has_rendered_state and round_value > 0 and round_value != dealt_round and deal_phase
	dealt_round = round_value
	if should:
		_play_deal_animation.call_deferred()


func _play_deal_animation() -> void:
	var owner := _deal_owner
	var table_area := _deal_table_area
	var seat_layer := _deal_seat_layer
	if fx_layer == null or owner == null or table_area == null or seat_layer == null \
			or DisplayServer.get_name() == "headless":
		return
	var area_size := table_area.size
	if area_size.x < 160.0 or area_size.y < 120.0:
		return
	var start := area_size * 0.5
	var targets: Array = []
	for panel in seat_layer.get_children():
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
		fx_layer.add_child(card)
		var jitter := Vector2((slot % 5 - 2) * 10.0, (int(slot / 5) - 1) * 6.0)
		var target_pos: Vector2 = target + jitter - card.size * 0.5
		var card_tween := owner.create_tween()
		card_tween.tween_interval(index * gap)
		card_tween.tween_property(card, "position", target_pos, duration) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		card_tween.parallel().tween_property(card, "modulate:a", 0.12, duration)
		card_tween.tween_callback(func() -> void:
			fx_layer.remove_child(card)
			card.queue_free())


func reset_combo_effects() -> void:
	if combo_fx != null:
		combo_fx.reset()


func update_combo_effects(
	room_state: Dictionary,
	table_area: Control,
	felt_panel: Control
) -> void:
	if combo_fx == null:
		return
	combo_fx.update_from_state(room_state, table_area, felt_panel)
