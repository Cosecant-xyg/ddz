extends RefCounted
## 聊天视图：只把聊天消息渲染为气泡，不负责输入、发送或网络动作。
## limit <= 0 表示全量渲染，供聊天面板保留完整房间聊天记录。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")


static func render(log: VBoxContainer, messages: Array, limit: int = 5) -> void:
	for child in log.get_children():
		child.queue_free()
	var start := 0
	if limit > 0:
		start = maxi(0, messages.size() - limit)
	for index in range(start, messages.size()):
		var message = messages[index]
		if typeof(message) != TYPE_DICTIONARY:
			continue
		var bubble := UiTheme.make_label(
			"%s：%s" % [str(message.get("name", "")), str(message.get("text", ""))],
			13,
			UiTheme.TABLE_TEXT
		)
		bubble.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		log.add_child(bubble)
