extends VBoxContainer

signal submitted(body: Dictionary)
signal cancelled

@onready var _input_name: LineEdit = %BotNameInput
@onready var _save: Button = %SaveName
var target_id := ""


func render(player: Dictionary) -> void:
	target_id = player.id
	_input_name.text = player.name
	_input_name.text_changed.connect(func(value: String) -> void:
		_save.disabled = value.strip_edges().is_empty())
	_input_name.text_submitted.connect(func(_value: String) -> void: _submit())
	_save.pressed.connect(_submit)
	%Cancel.pressed.connect(cancelled.emit)
	_input_name.grab_focus()
	_input_name.select_all()


func _submit() -> void:
	var value := _input_name.text.strip_edges()
	if value.is_empty() or _save.disabled:
		return
	_save.disabled = true
	_input_name.editable = false
	submitted.emit({ "action": "renameBot", "targetId": target_id, "name": value })


func show_error(message: String) -> void:
	%NameHint.text = message
	_input_name.editable = true
	_save.disabled = false
	_input_name.grab_focus()
