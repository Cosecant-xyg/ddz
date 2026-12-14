extends RefCounted
## 席位卡片构建：只根据状态快照生成节点，不负责圆桌定位或发送网络请求。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func occupied(
	player: Dictionary,
	seat: int,
	active_seat,
	can_manage: bool,
	phase: String,
	compact: bool,
	viewer_seat: int,
	bids: Array,
	on_admin_kick: Callable
) -> Control:
	var is_active: bool = active_seat != null and int(active_seat) == seat
	var connected := bool(player.get("connected", true))
	var is_landlord := bool(player.get("isLandlord", false))
	var border: Color = UiTheme.DANGER if not connected else (
		UiTheme.LANDLORD if is_landlord else (
			UiTheme.ACCENT if is_active else UiTheme.LINE_SOFT
		)
	)
	var bg: Color = UiTheme.PANEL_3 if is_active else UiTheme.PANEL_2
	var style := UiTheme.panel_style(
		bg,
		border,
		10,
		2 if is_active or is_landlord or not connected else 1
	)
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
	if bool(player.get("isOpenHand", false)):
		head.add_child(UiTheme.make_label("明", 10, UiTheme.ACCENT))
	if can_manage and not bool(player.get("isBot", false)) \
			and (phase == "waiting" or phase == "ended"):
		var kick := UiTheme.make_button("×")
		kick.theme_type_variation = &"GhostButton"
		kick.custom_minimum_size = Vector2(20, 20)
		kick.tooltip_text = "移出 %s" % str(player.get("name", ""))
		kick.add_theme_font_size_override("font_size", 11)
		kick.pressed.connect(func() -> void: on_admin_kick.call(seat))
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
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	stats.add_child(spacer)
	stats.add_child(UiTheme.make_label(
		"积分 %s" % _format_score(player.get("score", 0)),
		11 if compact else 13,
		UiTheme.ACCENT
	))
	box.add_child(stats)

	var extras: PackedStringArray = []
	if not connected:
		extras.append("离线")
	var bid_value = bids[seat] if seat < bids.size() else null
	if bid_value != null:
		extras.append("叫 %s" % ("不叫" if int(bid_value) == 0 else "%d 分" % int(bid_value)))
	if int(player.get("markerCount", 0)) > 0:
		extras.append("标记 ×%d" % int(player.get("markerCount", 0)))
	if player.get("finishedPosition") != null:
		extras.append("第 %d 名" % int(player["finishedPosition"]))
	if bool(player.get("isOpenHand", false)):
		extras.append("已明牌")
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
	var tooltip := "%d · %s\n%s · 剩余 %d 张 · 积分 %s" % [
		seat + 1,
		str(player.get("name", "?")),
		role,
		int(player.get("cardCount", 0)),
		_format_score(player.get("score", 0)),
	]
	if bool(player.get("isOpenHand", false)) and seat != viewer_seat:
		tooltip += "\n已明牌 · 悬停查看手牌"
	panel.tooltip_text = tooltip
	return panel


static func empty(
	seat: int,
	can_manage: bool,
	compact: bool,
	on_add_bot: Callable
) -> Control:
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
	box.add_child(UiTheme.make_label(
		"%d · 空位" % [seat + 1],
		12 if compact else 14,
		UiTheme.MUTED
	))
	box.add_child(UiTheme.make_label(
		"等待玩家",
		9 if compact else 10,
		UiTheme.MUTED.darkened(0.12)
	))
	if can_manage:
		var add_bot := UiTheme.make_button("添加 AI")
		add_bot.theme_type_variation = &"GhostButton"
		add_bot.add_theme_font_size_override("font_size", 9 if compact else 10)
		add_bot.pressed.connect(func() -> void: on_add_bot.call())
		box.add_child(add_bot)
	panel.tooltip_text = "座位 %d 为空，可添加 AI" % (seat + 1)
	return panel


static func _format_score(value) -> String:
	var number := 0.0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		number = float(value)
	if absf(number - roundf(number)) < 0.0001:
		return str(int(roundf(number)))
	return "%.1f" % number