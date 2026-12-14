extends RefCounted
## 明牌悬停浮层：只把快照中已公开的手牌渲染成小牌，不参与牌局状态和网络动作。

const CardView = preload("res://scripts/ui/card_view.gd")
const Cards = preload("res://scripts/core/cards.gd")

const CARD_SIZE := Vector2(32, 46)
const CARD_STEP := 17.0
const CARD_OVERLAP := -15
const POPUP_GAP := 10.0
const TABLE_MARGIN := 12.0
const POPUP_HEIGHT := 92.0
const MIN_POPUP_WIDTH := 190.0


static func show_for_seat(
	popup: PanelContainer,
	title: Label,
	cards_box: HBoxContainer,
	table_area: Control,
	seat_panel: Control,
	seat: int,
	state: Dictionary
) -> bool:
	if popup == null or title == null or cards_box == null \
			or table_area == null or seat_panel == null:
		return false
	var entry := _find_open_hand(state, seat)
	if entry.is_empty():
		hide(popup, cards_box)
		return false
	var cards: Array = entry.get("cards", []).duplicate()
	if cards.is_empty():
		hide(popup, cards_box)
		return false
	_clear_cards(cards_box)

	title.text = "%d号 %s · %s · %d 张" % [
		seat + 1,
		str(entry.get("name", "玩家")),
		str(entry.get("role", "农民")),
		cards.size(),
	]
	cards.sort_custom(_sort_card_dict_desc)
	var cards_width := 0.0
	cards_box.add_theme_constant_override("separation", CARD_OVERLAP)
	var card_views: Array[Control] = []
	for card_data in cards:
		if typeof(card_data) != TYPE_DICTIONARY:
			continue
		var card_view = CardView.new()
		card_view.configure(card_data, false, CARD_SIZE)
		cards_box.add_child(card_view)
		# 先挂树再改过滤，避免 _ready() 把 IGNORE 覆盖回 STOP。
		card_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card_views.append(card_view)
	if card_views.is_empty():
		hide(popup, cards_box)
		return false
	cards_width = CARD_SIZE.x + float(card_views.size() - 1) * CARD_STEP
	cards_box.custom_minimum_size = Vector2(cards_width, CARD_SIZE.y)
	popup.mouse_filter = Control.MOUSE_FILTER_IGNORE
	popup.visible = true
	popup.z_index = maxi(popup.z_index, 20)
	_layout_popup(popup, table_area, seat_panel, cards_width)
	return true


static func hide(popup: PanelContainer, cards_box: HBoxContainer) -> void:
	if popup != null:
		popup.visible = false
	if cards_box != null:
		_clear_cards(cards_box)


static func _find_open_hand(state: Dictionary, seat: int) -> Dictionary:
	for item in state.get("openHands", []):
		if typeof(item) == TYPE_DICTIONARY and int(item.get("seat", -1)) == seat:
			return item
	return {}


static func _sort_card_dict_desc(a: Dictionary, b: Dictionary) -> bool:
	var rank_a := int(a.get("rank", 0))
	var rank_b := int(b.get("rank", 0))
	if rank_a != rank_b:
		return rank_a > rank_b
	return Cards.suit_order(str(a.get("suit", ""))) < Cards.suit_order(str(b.get("suit", "")))


static func _layout_popup(
	popup: PanelContainer,
	table_area: Control,
	seat_panel: Control,
	cards_width: float
) -> void:
	var table_size := table_area.size
	if table_size.x <= 1.0 or table_size.y <= 1.0:
		table_size = Vector2(800.0, 520.0)
	var popup_width := minf(
		maxf(MIN_POPUP_WIDTH, cards_width + 24.0),
		maxf(MIN_POPUP_WIDTH, table_size.x - TABLE_MARGIN * 2.0)
	)
	popup.size = Vector2(popup_width, POPUP_HEIGHT)

	var table_origin := table_area.global_position
	var seat_rect := seat_panel.get_global_rect()
	var seat_local := Rect2(seat_rect.position - table_origin, seat_rect.size)
	var seat_center := seat_local.position + seat_local.size * 0.5
	var below := seat_center.y < table_size.y * 0.5
	var target_y := seat_local.position.y + seat_local.size.y + POPUP_GAP if below else \
		seat_local.position.y - POPUP_HEIGHT - POPUP_GAP
	var max_x := maxf(TABLE_MARGIN, table_size.x - popup.size.x - TABLE_MARGIN)
	var max_y := maxf(TABLE_MARGIN, table_size.y - popup.size.y - TABLE_MARGIN)
	popup.position = Vector2(
		clampf(seat_center.x - popup.size.x * 0.5, TABLE_MARGIN, max_x),
		clampf(target_y, TABLE_MARGIN, max_y)
	)


static func _clear_cards(cards_box: HBoxContainer) -> void:
	for child in cards_box.get_children():
		cards_box.remove_child(child)
		child.queue_free()