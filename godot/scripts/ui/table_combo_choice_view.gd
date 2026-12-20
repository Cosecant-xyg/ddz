extends RefCounted
## 候选牌型视图：只构建“多种解释”选择按钮，具体出牌动作由调用方注入。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func clear(box: VBoxContainer) -> void:
	for child in box.get_children():
		child.queue_free()


static func render(box: VBoxContainer, combos: Array, choose: Callable) -> void:
	clear(box)
	if combos.is_empty():
		return
	box.add_child(UiTheme.make_label("这组牌有多种解释，请选择牌型：", 13, UiTheme.TABLE_ACCENT))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	for combo in combos:
		if typeof(combo) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = combo
		var text := str(item.get("label", item.get("type", "")))
		if not bool(item.get("beatsCurrent", true)):
			text += "（压不过）"
		var combo_btn := UiTheme.make_table_button(text)
		combo_btn.disabled = not bool(item.get("beatsCurrent", true))
		var key := str(item.get("key", ""))
		combo_btn.pressed.connect(func() -> void: choose.call(key))
		row.add_child(combo_btn)
	box.add_child(row)