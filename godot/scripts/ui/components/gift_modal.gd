extends VBoxContainer
## 送礼弹窗内容组件：固定容器来自 gift_modal.tscn，只把礼物目录渲染为按钮。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


func render(items: Array, on_select: Callable) -> void:
	_clear()
	for item in items:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var item_id := str(item.get("id", ""))
		var price := str(item.get("price", 0))
		var button := UiTheme.make_button(
			"🏷 %s（%s 分）" % [str(item.get("name", "?")), price]
		)
		button.pressed.connect(func() -> void: on_select.call(item_id))
		add_child(button)
	add_child(UiTheme.make_label("点击赠送礼物", 13, UiTheme.MUTED))


func _clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()
