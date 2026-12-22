extends RefCounted
## 中央公共牌区：构建地主底牌、地主牌组、当前出牌与结算摘要。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const CardView = preload("res://scripts/ui/card_view.gd")
const Store = preload("res://scripts/ui/art_asset_store.gd")


static func render_bottom_cards(
	box: ScrollContainer,
	toggle: Button,
	row: HBoxContainer,
	bottom_cards: Array,
	expanded: bool
) -> bool:
	for child in row.get_children():
		child.queue_free()
	toggle.visible = not bottom_cards.is_empty()
	if bottom_cards.is_empty():
		expanded = false
	set_bottom_expanded(box, toggle, expanded)
	for card in bottom_cards:
		row.add_child(bottom_card(card))
	return expanded


static func set_bottom_expanded(box: ScrollContainer, toggle: Button, expanded: bool) -> void:
	box.visible = expanded and toggle.visible
	toggle.text = "地主牌 ▴" if expanded else "地主牌 ▸"
	toggle.tooltip_text = "收起地主牌" if expanded else "查看地主牌"


static func bottom_card(card) -> Control:
	if typeof(card) != TYPE_DICTIONARY:
		return UiTheme.make_label("?", 11, UiTheme.TABLE_TEXT)
	var view := CardView.new()
	view.configure(card, false, Vector2(30, 44))
	return view


static func render_groups(
	box: VBoxContainer,
	state: Dictionary,
	seat_name: Callable,
	claim_group: Callable
) -> void:
	for child in box.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var groups: Array = state.get("landlordGroups", [])
	var show := phase == "landlordCardSelection" and not groups.is_empty()
	box.visible = show
	if not show:
		return
	var my_picks := 0
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == int(state.get("viewerSeat", -1)):
			my_picks = int(player.get("pendingGroupPicks", 0))
	box.add_child(UiTheme.make_label(
		"你的地主牌名额还剩 %d 个，请选择牌组" % my_picks,
		13,
		UiTheme.TABLE_ACCENT
	))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	for group in groups:
		row.add_child(_group_panel(group, my_picks, seat_name, claim_group))
	box.add_child(row)


static func _group_panel(
	group: Dictionary,
	my_picks: int,
	seat_name: Callable,
	claim_group: Callable
) -> Control:
	var panel := UiTheme.make_panel()
	panel.theme_type_variation = &"TableInfoPanel"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 4)
	panel.add_child(box)
	var cards_row := HBoxContainer.new()
	cards_row.add_theme_constant_override("separation", 2)
	for card in group.get("cards", []):
		cards_row.add_child(mini_card(card))
	box.add_child(cards_row)
	var claimed = group.get("claimedBy")
	if claimed != null:
		box.add_child(UiTheme.make_label(
			"已被 %s 选走" % str(seat_name.call(int(claimed))),
			11,
			UiTheme.TABLE_MUTED
		))
	else:
		var claim := UiTheme.make_table_button("选这组")
		claim.add_theme_font_size_override("font_size", 12)
		claim.disabled = my_picks <= 0
		var group_id := str(group.get("id", ""))
		claim.pressed.connect(func() -> void: claim_group.call(group_id))
		box.add_child(claim)
	return panel


static func render_played(
	name_label: Label,
	verb_label: Label,
	row: HBoxContainer,
	combo_label: Label,
	state: Dictionary,
	seat_name: Callable
) -> void:
	for child in row.get_children():
		child.queue_free()
	var cards: Array = state.get("currentCards", [])
	var last_seat = state.get("lastPlaySeat")
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	if cards.is_empty():
		name_label.text = "本轮未开牌"
		verb_label.visible = false
		combo_label.text = ""
		return
	name_label.text = str(seat_name.call(int(last_seat))) if last_seat != null else ""
	verb_label.text = "出牌"
	verb_label.visible = true
	var viewer_is_landlord := false
	var last_is_landlord := false
	for player in state.get("players", []):
		if int(player.get("seat", -1)) == int(state.get("viewerSeat", -1)):
			viewer_is_landlord = bool(player.get("isLandlord", false))
		if last_seat != null and int(player.get("seat", -1)) == int(last_seat):
			last_is_landlord = bool(player.get("isLandlord", false))
	var name_color := UiTheme.table_accent_color() 		if Store.should_emphasize_team(last_is_landlord, viewer_is_landlord) else Color.BLACK
	name_label.add_theme_color_override("font_color", name_color)
	verb_label.add_theme_color_override("font_color", Color.BLACK)
	for card in cards:
		row.add_child(mini_card(card))
	var combo: Dictionary = state.get("currentCombo", {}) 		if state.get("currentCombo") != null else {}
	combo_label.text = str(combo.get("label", ""))

static func mini_card(card) -> Control:
	if typeof(card) != TYPE_DICTIONARY:
		return UiTheme.make_label("?", 13, UiTheme.TABLE_TEXT)
	var view := CardView.new()
	# 中央公共牌与横向负间距配合，长顺子也不会把面板撑到满屏。
	view.configure(card, false, Vector2(34, 50))
	return view


static func render_settlement(
	box: VBoxContainer,
	state: Dictionary,
	player_name_by_id: Callable,
	format_score: Callable
) -> void:
	for child in box.get_children():
		child.queue_free()
	var phase := str(state.get("phase", ""))
	var settlement = state.get("settlement")
	var show: bool = phase == "ended" and settlement != null \
		and typeof(settlement) == TYPE_DICTIONARY
	box.visible = show
	if not show:
		return
	var data: Dictionary = settlement
	var landlord_won := bool(data.get("landlordWon", false))
	box.add_child(UiTheme.make_label(
		"%s阵营获胜" % ("地主" if landlord_won else "农民"),
		16,
		UiTheme.TABLE_ACCENT
	))
	box.add_child(UiTheme.make_label(
		"本局总分 %s ｜ 倍率 x%s" % [
			str(format_score.call(data.get("poolScore", 0))),
			str(format_score.call(data.get("multiplier", 1))),
		],
		13,
		UiTheme.TABLE_MUTED
	))
	var player_ids: Array = data.get("playerIds", [])
	var deltas: Array = data.get("deltas", [])
	var scores: Array = data.get("endScores", [])
	var grid_center := CenterContainer.new()
	grid_center.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var grid := GridContainer.new()
	grid.columns = player_ids.size() if player_ids.size() <= 4 else 3
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 6)
	for index in player_ids.size():
		var name := str(player_name_by_id.call(str(player_ids[index])))
		var delta := float(deltas[index]) if index < deltas.size() else 0.0
		var score := float(scores[index]) if index < scores.size() else 0.0
		var entry := UiTheme.make_label(
			"%s %s%s（%s）" % [
				name,
				"+" if delta >= 0 else "",
				str(format_score.call(delta)),
				str(format_score.call(score)),
			],
			13,
			UiTheme.TABLE_SUCCESS if delta >= 0 else UiTheme.TABLE_DANGER
		)
		entry.custom_minimum_size = Vector2(116, 0)
		entry.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		grid.add_child(entry)
	grid_center.add_child(grid)
	box.add_child(grid_center)