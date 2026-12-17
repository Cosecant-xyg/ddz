extends MarginContainer
## 聊天面板：只处理输入、清空与提交信号，不直接发送网络动作。

signal message_submitted(text: String)

const TableChatView = preload("res://scripts/ui/table_chat_view.gd")

@onready var _chat_log: VBoxContainer = %ChatLog
@onready var _chat_input: LineEdit = %ChatInput
@onready var _chat_send_button: Button = %ChatSendButton


func _ready() -> void:
	_chat_send_button.pressed.connect(_submit)
	_chat_input.text_submitted.connect(_on_text_submitted)


func render_messages(messages: Array) -> void:
	TableChatView.render(_chat_log, messages)


func _on_text_submitted(_text: String) -> void:
	_submit()


func _submit() -> void:
	if _chat_input == null:
		return
	var text := _chat_input.text.strip_edges()
	if text == "":
		return
	_chat_input.text = ""
	message_submitted.emit(text)
