extends MarginContainer
## 聊天面板：只处理输入、清空与提交信号，不直接发送网络动作。
## 聊天完整保留至退出房间；消息变化时全量渲染并自动滚到底部。

signal message_submitted(text: String)

const TableChatView = preload("res://scripts/ui/table_chat_view.gd")

var _last_signature := ""
var _has_rendered := false
var _input_enabled := true

@onready var _chat_scroll: ScrollContainer = %ChatScroll
@onready var _chat_log: VBoxContainer = %ChatLog
@onready var _chat_input: LineEdit = %ChatInput
@onready var _chat_send_button: Button = %ChatSendButton


func _ready() -> void:
	_chat_send_button.pressed.connect(_submit)
	_chat_input.text_submitted.connect(_on_text_submitted)


func set_input_enabled(enabled: bool) -> void:
	_input_enabled = enabled
	if _chat_input != null:
		_chat_input.editable = enabled
		_chat_input.focus_mode = Control.FOCUS_ALL if enabled else Control.FOCUS_NONE
		_chat_input.placeholder_text = "" if enabled else "观战模式下不能聊天"
	if _chat_send_button != null:
		_chat_send_button.disabled = not enabled


func render_messages(messages: Array) -> void:
	var signature := _messages_signature(messages)
	if _has_rendered and signature == _last_signature:
		return
	_has_rendered = true
	_last_signature = signature
	TableChatView.render(_chat_log, messages, 0)
	call_deferred("_scroll_to_bottom")


static func _messages_signature(messages: Array) -> String:
	var parts: PackedStringArray = []
	for message in messages:
		if typeof(message) != TYPE_DICTIONARY:
			continue
		parts.append("%s|%s|%s|%s" % [
			str(message.get("id", "")),
			str(message.get("name", "")),
			str(message.get("text", "")),
			str(message.get("ts", "")),
		])
	return "\n".join(parts)


func _scroll_to_bottom() -> void:
	if _chat_scroll == null or not is_inside_tree():
		return
	# 等容器完成一次布局，再滚到最新消息。
	await get_tree().process_frame
	if not is_inside_tree() or _chat_scroll == null:
		return
	var bar := _chat_scroll.get_v_scroll_bar()
	if bar != null:
		_chat_scroll.scroll_vertical = int(bar.max_value)
		bar.value = bar.max_value


func _on_text_submitted(_text: String) -> void:
	_submit()


func _submit() -> void:
	if _chat_input == null or not _input_enabled:
		return
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	_chat_input.text = ""
	message_submitted.emit(text)
