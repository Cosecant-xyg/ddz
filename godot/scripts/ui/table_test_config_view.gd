extends RefCounted
## 测试配置视图：构建调试选项并把控件状态整理为动作载荷。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func render(
	panel: PanelContainer,
	box: VBoxContainer,
	state: Dictionary,
	controls: Dictionary,
	apply: Callable
) -> void:
	var editable := bool(state.get("canEditTestConfig", false))
	panel.visible = editable
	if not editable:
		return
	for child in box.get_children():
		child.queue_free()
	box.add_child(UiTheme.make_label("测试配置", 14, UiTheme.TABLE_ACCENT))
	var config: Dictionary = state.get("testConfig", {}) \
		if state.get("testConfig") != null else {}
	controls["farmerHandCount"] = make_option(
		["23", "24", "25", "26"],
		int(config.get("farmerHandCount", 25)) - 23
	)
	controls["landlordWinNeed"] = make_option(
		["地主需 1 名额", "地主需 2 名额"],
		int(config.get("landlordWinNeed", 1)) - 1
	)
	var farmer_need = config.get("farmerWinNeed")
	var farmer_index := 0
	if farmer_need != null and str(farmer_need) != "auto":
		farmer_index = clampi(int(farmer_need) - 1, 1, 2)
	controls["farmerWinNeed"] = make_option(
		["农民自动", "农民需 2 人", "农民需 3 人"],
		farmer_index
	)
	var visible_check := Button.new()
	visible_check.toggle_mode = true
	visible_check.theme_type_variation = &"TableToggleButton"
	visible_check.text = "地主牌可见"
	visible_check.button_pressed = config.get("landlordCardsVisible", true) != false
	controls["landlordCardsVisible"] = visible_check
	box.add_child(row_with_label("农民手牌", controls["farmerHandCount"]))
	box.add_child(row_with_label("地主胜利", controls["landlordWinNeed"]))
	box.add_child(row_with_label("农民胜利", controls["farmerWinNeed"]))
	box.add_child(visible_check)
	var apply_button := UiTheme.make_table_button("应用测试配置")
	apply_button.add_theme_font_size_override("font_size", 13)
	apply_button.pressed.connect(func() -> void: apply.call())
	box.add_child(apply_button)


static func payload(controls: Dictionary) -> Dictionary:
	var farmer_opt: OptionButton = controls.get("farmerHandCount")
	var landlord_opt: OptionButton = controls.get("landlordWinNeed")
	var farmer_win_opt: OptionButton = controls.get("farmerWinNeed")
	var visible_check: Button = controls.get("landlordCardsVisible")
	var farmer_win: Variant = "auto"
	if farmer_win_opt != null and farmer_win_opt.selected == 1:
		farmer_win = 2
	elif farmer_win_opt != null and farmer_win_opt.selected == 2:
		farmer_win = 3
	return {
		"farmerHandCount": 23 + (farmer_opt.selected if farmer_opt != null else 0),
		"landlordWinNeed": 1 + (landlord_opt.selected if landlord_opt != null else 0),
		"farmerWinNeed": farmer_win,
		"landlordCardsVisible": visible_check.button_pressed if visible_check != null else true,
	}


static func make_option(items: Array, selected: int) -> OptionButton:
	var option := OptionButton.new()
	option.theme_type_variation = &"TableOptionButton"
	for text in items:
		option.add_item(str(text))
	option.selected = clampi(selected, 0, items.size() - 1)
	option.add_theme_font_size_override("font_size", 12)
	return option


static func row_with_label(title: String, control: Control) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	row.add_child(UiTheme.make_label(title, 12, UiTheme.TABLE_MUTED))
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row