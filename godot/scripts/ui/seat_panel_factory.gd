extends RefCounted
## 席位卡片构建：只根据状态快照生成节点，不负责圆桌定位或发送网络请求。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const AvatarView = preload("res://scripts/ui/avatar_view.gd")
const LANDLORD_BADGE_TEXTURE: Texture2D = preload("res://art/asset/Sign/dizhu.png")


static func occupied(
	player: Dictionary,
	seat: int,
	active_seat,
	can_manage: bool,
	can_switch: bool,
	phase: String,
	compact: bool,
	viewer_seat: int,
	bids: Array,
	on_swap_seat: Callable,
	on_admin_kick: Callable
) -> Control:
	var is_active: bool = active_seat != null and int(active_seat) == seat
	var connected := bool(player.get("connected", true))
	var is_landlord := bool(player.get("isLandlord", false))
	var border: Color = UiTheme.TABLE_DANGER if not connected else (
		UiTheme.LANDLORD if is_landlord else (
			UiTheme.TABLE_ACCENT if is_active else UiTheme.TABLE_LINE
		)
	)
	var bg: Color = UiTheme.TABLE_PANEL_ACTIVE if is_active else UiTheme.TABLE_PANEL_SOFT
	var style := UiTheme.panel_style(
		bg,
		border,
		10,
		2 if is_active or is_landlord or not connected else 1
	)
	style.content_margin_left = 5.0
	style.content_margin_right = 6.0
	style.content_margin_top = 4.0
	style.content_margin_bottom = 4.0
	var panel := UiTheme.make_panel(style)
	panel.clip_contents = true
	var layout := HBoxContainer.new()
	layout.add_theme_constant_override("separation", 5)
	panel.add_child(layout)

	var avatar_size := 32.0 if compact else 44.0
	var badge_size := 15.0 if compact else 22.0
	var identity := VBoxContainer.new()
	identity.custom_minimum_size.x = (
		avatar_size + badge_size + 1.0 if is_landlord else avatar_size
	)
	identity.size_flags_vertical = Control.SIZE_EXPAND_FILL
	identity.add_theme_constant_override("separation", 1)
	layout.add_child(identity)
	var avatar_row := HBoxContainer.new()
	avatar_row.name = "AvatarRow"
	avatar_row.alignment = BoxContainer.ALIGNMENT_CENTER
	avatar_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	avatar_row.add_theme_constant_override("separation", 1)
	identity.add_child(avatar_row)
	if is_landlord:
		var badge := TextureRect.new()
		badge.name = "LandlordBadge"
		badge.texture = LANDLORD_BADGE_TEXTURE
		badge.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		badge.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		badge.custom_minimum_size = Vector2(badge_size, badge_size)
		badge.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.tooltip_text = "地主"
		avatar_row.add_child(badge)
		panel.set_meta("landlord_badge", badge)
	var avatar := AvatarView.new()
	avatar.configure(player, avatar_size)
	avatar.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	avatar_row.add_child(avatar)
	var score_label := UiTheme.make_label("", 8 if compact else 9, UiTheme.TABLE_ACCENT)
	score_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	score_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	score_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	score_label.autowrap_mode = TextServer.AUTOWRAP_ARBITRARY
	identity.add_child(score_label)
	panel.set_meta("avatar", avatar)
	panel.set_meta("avatar_row", avatar_row)
	panel.set_meta("score_label", score_label)

	var info := VBoxContainer.new()
	info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	info.size_flags_vertical = Control.SIZE_EXPAND_FILL
	info.add_theme_constant_override("separation", 1)
	layout.add_child(info)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 3)
	var name_label := UiTheme.make_label(
		"%d · %s" % [seat + 1, str(player.get("name", "?"))],
		10 if compact else 12,
		UiTheme.TABLE_TEXT
	)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	head.add_child(name_label)
	if seat == viewer_seat:
		head.add_child(UiTheme.make_label("我", 8 if compact else 9, UiTheme.TABLE_ACCENT))
	if bool(player.get("isBot", false)):
		head.add_child(UiTheme.make_label("AI", 8 if compact else 9, UiTheme.TABLE_MUTED))
	if bool(player.get("isDoubleCard", false)):
		head.add_child(UiTheme.make_label("加", 8 if compact else 9, UiTheme.LANDLORD))
	if bool(player.get("isOpenHand", false)):
		head.add_child(UiTheme.make_label("明", 8 if compact else 9, UiTheme.TABLE_ACCENT))
	info.add_child(head)

	var stats := HBoxContainer.new()
	stats.add_theme_constant_override("separation", 3)
	var role := "地主" if is_landlord else "农民"
	var role_color: Color = UiTheme.LANDLORD if is_landlord else UiTheme.TABLE_SUCCESS
	stats.add_child(UiTheme.make_label(role, 8 if compact else 10, role_color))
	stats.add_child(UiTheme.make_label(
		"剩%d" % int(player.get("cardCount", 0)),
		8 if compact else 10,
		UiTheme.TABLE_TEXT if connected else UiTheme.TABLE_DANGER
	))
	info.add_child(stats)

	var can_edit := phase == "waiting" or phase == "ended"
	var manage_buttons: Array[Button] = []
	if seat != viewer_seat and can_edit:
		if can_switch:
			var swap := _make_seat_action("换", false, compact)
			swap.tooltip_text = "与 %s 交换座位" % str(player.get("name", "?"))
			swap.pressed.connect(func() -> void: on_swap_seat.call(seat))
			manage_buttons.append(swap)
		if can_manage:
			var kick := _make_seat_action("踢", true, compact)
			kick.tooltip_text = "将 %s 移出房间" % str(player.get("name", "?"))
			kick.pressed.connect(func() -> void: on_admin_kick.call(seat))
			manage_buttons.append(kick)
	if not manage_buttons.is_empty():
		var manage_row := HBoxContainer.new()
		manage_row.alignment = BoxContainer.ALIGNMENT_END
		manage_row.add_theme_constant_override("separation", 1)
		for button in manage_buttons:
			manage_row.add_child(button)
		info.add_child(manage_row)

	var extras: PackedStringArray = []
	if not connected:
		extras.append("离线")
	if (phase == "waiting" or phase == "ended") \
			and not bool(player.get("isHost", false)) \
			and bool(player.get("isReady", false)):
		extras.append("已准备")
	var bid_value = bids[seat] if seat < bids.size() else null
	if bid_value != null:
		extras.append("叫 %s" % ("不叫" if int(bid_value) == 0 else "%d 分" % int(bid_value)))
	if int(player.get("markerCount", 0)) > 0:
		extras.append("标记 ×%d" % int(player.get("markerCount", 0)))
	if player.get("finishedPosition") != null:
		extras.append("第 %d 名" % int(player["finishedPosition"]))
	if bool(player.get("isDoubleCard", false)):
		extras.append("已加倍")
	if bool(player.get("isOpenHand", false)):
		extras.append("已明牌")
	if is_active:
		extras.append("当前行动")
	if not extras.is_empty():
		var detail := UiTheme.make_label(
			" · ".join(extras),
			8 if compact else 9,
			UiTheme.TABLE_ACCENT if is_active else UiTheme.TABLE_MUTED
		)
		detail.clip_text = true
		detail.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		info.add_child(detail)
	update_score(panel, player, viewer_seat)
	_ignore_passive_mouse(panel)
	return panel


static func update_score(panel: Control, player: Dictionary, viewer_seat: int) -> void:
	var seat := int(player["seat"])
	var role := "地主" if player.get("isLandlord", false) else "农民"
	var label: Label = panel.get_meta("score_label")
	label.text = "积分\n%s" % _format_score(player.get("score", 0))
	var tooltip := "%d · %s\n%s · 剩余 %d 张 · 积分 %s" % [
		seat + 1,
		str(player.get("name", "?")),
		role,
		int(player.get("cardCount", 0)),
		_format_score(player.get("score", 0)),
	]
	if bool(player.get("isDoubleCard", false)):
		tooltip += "\n已加倍 · 本局倍率 ×2"
	if bool(player.get("isOpenHand", false)) and seat != viewer_seat:
		tooltip += "\n已明牌 · 悬停查看手牌"
	tooltip += "\n右键头像查看信息与送礼"
	var avatar: Control = panel.get_meta("avatar", null)
	if avatar != null:
		avatar.tooltip_text = tooltip
	panel.tooltip_text = tooltip


static func _make_seat_action(text: String, danger: bool, compact: bool) -> Button:
	var button := UiTheme.make_table_button(text, "danger" if danger else "text")
	button.custom_minimum_size = Vector2(18, 16) if compact else Vector2(24, 19)
	button.add_theme_font_size_override("font_size", 8 if compact else 9)
	button.focus_mode = Control.FOCUS_NONE
	var normal_border: Color = Color(UiTheme.TABLE_DANGER, 0.72) if danger else Color(0, 0, 0, 0)
	var normal_font: Color = UiTheme.TABLE_DANGER if danger else UiTheme.TABLE_TEXT
	var hover_bg: Color = Color(UiTheme.TABLE_DANGER, 0.16) if danger else Color(UiTheme.TABLE_ACCENT, 0.10)
	var hover_border: Color = UiTheme.TABLE_DANGER if danger else Color(0, 0, 0, 0)
	var pressed_bg: Color = Color(UiTheme.TABLE_DANGER, 0.25) if danger else Color(UiTheme.TABLE_ACCENT, 0.18)
	var pressed_border: Color = UiTheme.TABLE_DANGER if danger else Color(0, 0, 0, 0)
	var states := {
		"normal": [Color(0, 0, 0, 0), normal_border, normal_font],
		"hover": [hover_bg, hover_border, UiTheme.TABLE_DANGER if danger else UiTheme.TABLE_ACCENT],
		"pressed": [pressed_bg, pressed_border, UiTheme.TABLE_DANGER.darkened(0.12) if danger else UiTheme.TABLE_ACCENT.darkened(0.12)],
		"focus": [Color(0, 0, 0, 0), Color(UiTheme.TABLE_LINE, 0.72), normal_font],
		"disabled": [Color(0, 0, 0, 0), Color(0, 0, 0, 0), Color(UiTheme.TABLE_MUTED, 0.46)],
	}
	for state_name in states.keys():
		var values: Array = states[state_name]
		var style := UiTheme.panel_style(values[0], values[1], 6, 1)
		style.content_margin_left = 2.0
		style.content_margin_right = 2.0
		style.content_margin_top = 1.0
		style.content_margin_bottom = 1.0
		button.add_theme_stylebox_override(state_name, style)
		button.add_theme_color_override("font_%s_color" % state_name, values[2])
	return button


static func empty(
	seat: int,
	can_manage: bool,
	can_switch: bool,
	compact: bool,
	on_add_bot: Callable,
	on_switch_seat: Callable
) -> Control:
	var style := UiTheme.panel_style(UiTheme.TABLE_PANEL_SOFT, UiTheme.TABLE_LINE, 10)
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
		UiTheme.TABLE_MUTED
	))
	box.add_child(UiTheme.make_label(
		"等待玩家",
		9 if compact else 10,
		UiTheme.TABLE_MUTED.darkened(0.12)
	))
	if can_switch:
		var switch_seat := _make_seat_action("去" if compact else "去此座", false, compact)
		switch_seat.tooltip_text = "移动到第 %d 号空位" % (seat + 1)
		switch_seat.pressed.connect(func() -> void: on_switch_seat.call(seat))
		box.add_child(switch_seat)
	if can_manage:
		var add_bot := UiTheme.make_table_button("添加经典AI", "text")
		add_bot.add_theme_font_size_override("font_size", 9 if compact else 10)
		add_bot.pressed.connect(func() -> void: on_add_bot.call())
		box.add_child(add_bot)
	panel.tooltip_text = "座位 %d 为空，可移动到此座位或添加经典AI" % (seat + 1)
	_ignore_passive_mouse(panel)
	return panel


static func _format_score(value) -> String:
	var number := 0.0
	if typeof(value) == TYPE_INT or typeof(value) == TYPE_FLOAT:
		number = float(value)
	if absf(number - roundf(number)) < 0.0001:
		return str(int(roundf(number)))
	return "%.1f" % number

static func _ignore_passive_mouse(root: Control) -> void:
	for child in root.get_children():
		if child is BaseButton:
			continue
		if child is Control:
			if child.has_meta("avatar") or child.name == "AvatarView":
				continue
			child.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_ignore_passive_mouse(child)
