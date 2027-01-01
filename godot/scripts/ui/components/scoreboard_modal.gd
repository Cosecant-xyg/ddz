extends VBoxContainer
## 计分榜弹窗内容组件：固定容器来自 scoreboard_modal.tscn，渲染汇总卡和逐局分数矩阵。

const Util = preload("res://scripts/core/util.gd")
const ScoreboardModel = preload("res://scripts/ui/scoreboard_model.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ScoreFormat = preload("res://scripts/ui/table_number_format.gd")


func render_loading() -> void:
	_clear()
	add_child(UiTheme.make_label("正在读取历史对局……", 13, UiTheme.TABLE_MUTED))


func render(
		archives: Array,
		room_players: Array,
		favorite_handler: Callable = Callable(),
		replay_handler: Callable = Callable()
) -> void:
	_clear()
	var sorted: Array = archives.duplicate()
	sorted.sort_custom(func(a, b) -> bool:
		return int(a.get("round", 0) if typeof(a) == TYPE_DICTIONARY else 0) \
			< int(b.get("round", 0) if typeof(b) == TYPE_DICTIONARY else 0))
	add_child(UiTheme.make_label(
		"%d 局" % sorted.size() if not sorted.is_empty() else "暂无对局", 13, UiTheme.TABLE_MUTED))
	if sorted.is_empty():
		add_child(UiTheme.make_label("本房间还没有已结束的对局。", 14, UiTheme.TABLE_MUTED))
		return
	var players := ScoreboardModel.scoreboard_players(sorted, room_players)
	var summary := HFlowContainer.new()
	summary.add_theme_constant_override("h_separation", 8)
	summary.add_theme_constant_override("v_separation", 8)
	var by_score: Array = players.duplicate()
	by_score.sort_custom(func(a, b) -> bool: return float(a["total"]) > float(b["total"]))
	for player in by_score:
		summary.add_child(_scoreboard_card(player))
	add_child(summary)
	add_child(HSeparator.new())
	var grid := GridContainer.new()
	grid.columns = players.size() + 4
	grid.add_theme_constant_override("h_separation", 10)
	grid.add_theme_constant_override("v_separation", 5)
	grid.add_child(_grid_cell("局", UiTheme.TABLE_MUTED))
	var pool_heading := _grid_cell("本局总分", UiTheme.TABLE_MUTED)
	pool_heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	grid.add_child(pool_heading)
	for player in players:
		var head := _grid_cell(str(player["name"]), UiTheme.TABLE_TEXT)
		head.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		head.tooltip_text = "AI" if bool(player["isBot"]) else ("在房间" if bool(player["current"]) else "已离开")
		grid.add_child(head)
	grid.add_child(_grid_cell("牌谱", UiTheme.TABLE_MUTED))
	for archive in sorted:
		if typeof(archive) != TYPE_DICTIONARY:
			continue
		grid.add_child(_grid_cell("第 %d 局" % int(archive.get("round", 0)), UiTheme.TABLE_TEXT))
		var settlement = archive.get("settlement")
		var pool = settlement.get("poolScore") if typeof(settlement) == TYPE_DICTIONARY else null
		if not Util.is_number(pool) and typeof(settlement) == TYPE_DICTIONARY:
			pool = settlement.get("unitScore")
		grid.add_child(_score_cell(pool, UiTheme.TABLE_MUTED))
		for player in players:
			var delta = ScoreboardModel.archive_delta_for(archive, player)
			if Util.is_number(delta):
				var value := float(delta)
				var color: Color = UiTheme.TABLE_SUCCESS if value > 0 else (UiTheme.TABLE_DANGER if value < 0 else UiTheme.TABLE_MUTED)
				grid.add_child(_score_cell(delta, color, "+" if value >= 0 else ""))
			else:
				grid.add_child(_score_cell(null, UiTheme.TABLE_MUTED))
		var favorite_button := Button.new()
		favorite_button.text = "取消收藏" if bool(archive.get("favorite", false)) else "收藏"
		favorite_button.theme_type_variation = &"TableOutlineButton"
		favorite_button.pressed.connect(func() -> void:
			if favorite_handler.is_valid():
				favorite_handler.call(str(archive.get("archiveId", "")), not bool(archive.get("favorite", false))))
		grid.add_child(favorite_button)
		var replay_button := Button.new()
		replay_button.text = "回放"
		replay_button.theme_type_variation = &"TablePrimaryButton"
		replay_button.disabled = archive.get("events", []).is_empty()
		replay_button.tooltip_text = "按事件顺序查看这局牌谱" if not replay_button.disabled else "这局没有可回放的事件"
		replay_button.pressed.connect(func() -> void:
			if replay_handler.is_valid():
				replay_handler.call(archive.duplicate(true)))
		grid.add_child(replay_button)
	var round_scroll := ScrollContainer.new()
	round_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	round_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	grid.size_flags_horizontal = SIZE_EXPAND_FILL
	round_scroll.add_child(grid)
	add_child(round_scroll)


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()


func _scoreboard_card(player: Dictionary) -> Control:
	var panel := UiTheme.make_panel()
	panel.theme_type_variation = &"TableInfoPanel"
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	panel.add_child(box)
	var suffix := "（AI）" if bool(player["isBot"]) else ""
	if not bool(player["current"]):
		suffix += "（已离开）"
	box.add_child(UiTheme.make_label("%s%s" % [str(player["name"]), suffix], 13, UiTheme.TABLE_TEXT))
	var rounds := int(player["rounds"])
	var rate := roundf(float(player["wins"]) / float(rounds) * 1000.0) / 10.0 if rounds > 0 else 0.0
	box.add_child(UiTheme.make_label(
		"胜 %d / %d 局 · 胜率 %s%%" % [int(player["wins"]), rounds, ScoreFormat.format_full_score(rate)], 11, UiTheme.TABLE_MUTED))
	var total := float(player["total"])
	var total_color: Color = UiTheme.TABLE_SUCCESS if total > 0 else (UiTheme.TABLE_DANGER if total < 0 else UiTheme.TABLE_MUTED)
	var total_label := UiTheme.make_label("%s 分" % ScoreFormat.format_score(total), 16, total_color)
	total_label.theme_type_variation = &"TableScoreLabel"
	_set_score_tooltip(total_label, total)
	box.add_child(total_label)
	return panel


func _score_cell(value, color: Color, prefix: String = "") -> Label:
	var numeric := Util.is_number(value)
	var label := _grid_cell(prefix + ScoreFormat.format_score(value) if numeric else "—", color)
	label.theme_type_variation = &"TableScoreLabel"
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	if numeric:
		_set_score_tooltip(label, value, prefix)
	return label


func _set_score_tooltip(label: Label, value, prefix: String = "") -> void:
	var full_text := ScoreFormat.format_full_score(value)
	if full_text != ScoreFormat.format_score(value):
		label.mouse_filter = Control.MOUSE_FILTER_PASS
		label.tooltip_text = prefix + full_text


func _grid_cell(text: String, color: Color) -> Label:
	var label := UiTheme.make_label(text, 12, color)
	label.custom_minimum_size.x = 64
	return label
