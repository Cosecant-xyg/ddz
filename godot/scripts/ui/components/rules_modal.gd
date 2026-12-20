extends VBoxContainer
## 规则弹窗内容组件：固定容器来自 rules_modal.tscn，只把规则模型渲染为文本。

const RulesModalModel = preload("res://scripts/ui/rules_modal_model.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")


func render(room_state: Dictionary) -> void:
	_clear()
	for section in RulesModalModel.build_sections(room_state):
		add_child(UiTheme.make_label(str(section["title"]), 16, UiTheme.TABLE_ACCENT))
		for item in section["items"]:
			var line := UiTheme.make_label("· " + str(item), 13, UiTheme.TABLE_MUTED)
			line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			add_child(line)


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
