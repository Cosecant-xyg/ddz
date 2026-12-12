extends Control
## 加入房间界面：节点结构位于 lobby.tscn，脚本只负责数据绑定与网络参数提交。

signal submitted(body: Dictionary, host_local: bool)

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const Modes = preload("res://scripts/core/modes.gd")

const MODE_OPTIONS: Array = [
	{ "id": "classic3", "text": "3 人 · 1 副牌" },
	{ "id": "five2", "text": "5 人 · 2 副牌" },
	{ "id": "six3", "text": "6 人 · 3 副牌" },
	{ "id": "twelve6", "text": "12 人 · 6 副牌" },
]

@onready var _name_input: LineEdit = %NameInput
@onready var _room_input: LineEdit = %RoomInput
@onready var _mode_select: OptionButton = %ModeSelect
@onready var _test_check: CheckBox = %TestCheck
@onready var _debug_check: CheckBox = %DebugCheck
@onready var _host_input: LineEdit = %HostInput
@onready var _port_input: SpinBox = %PortInput
@onready var _mode_hint: Label = %ModeHint
@onready var _status: Label = %Status
@onready var _join_button: Button = %JoinButton
@onready var _host_button: Button = %HostButton


func _ready() -> void:
	_mode_select.clear()
	for option in MODE_OPTIONS:
		_mode_select.add_item(str(option["text"]))
	_mode_select.item_selected.connect(func(_index: int) -> void: _refresh_mode_hint())
	_join_button.pressed.connect(func() -> void: _submit(false))
	_host_button.pressed.connect(func() -> void: _submit(true))
	_apply_page_copy()
	_refresh_mode_hint()


func _apply_page_copy() -> void:
	var viewport_width := get_viewport_rect().size.x
	if viewport_width < 980:
		%Content.custom_minimum_size = Vector2(0, 720)
		%Title.add_theme_font_size_override("font_size", 36)
		%Description.add_theme_font_size_override("font_size", 16)


func prefill(name_text: String, room_code: String, host: String, port: int) -> void:
	if not is_node_ready():
		return
	if name_text != "":
		_name_input.text = name_text
	if room_code != "":
		_room_input.text = room_code
	if host != "":
		_host_input.text = host
	if port > 0:
		_port_input.value = port


func set_status(text: String, is_error: bool = false) -> void:
	if not is_node_ready():
		return
	_status.text = text
	_status.add_theme_color_override("font_color", UiTheme.DANGER if is_error else UiTheme.MUTED)


func _submit(host_local: bool) -> void:
	var name_text := _name_input.text.strip_edges()
	if name_text == "":
		name_text = "玩家"
	var port := int(_port_input.value)
	var body := {
		"host": _host_input.text.strip_edges() if _host_input.text.strip_edges() != "" else "127.0.0.1",
		"port": port,
		"name": name_text,
		"roomCode": _room_input.text.strip_edges(),
		"mode": str(MODE_OPTIONS[maxi(0, _mode_select.selected)]["id"]),
		"testMode": _test_check.button_pressed,
		"debug": _debug_check.button_pressed,
	}
	submitted.emit(body, host_local)


func _refresh_mode_hint() -> void:
	if _mode_hint == null:
		return
	var mode_id := str(MODE_OPTIONS[maxi(0, _mode_select.selected)]["id"])
	var mode := Modes.get_mode_config(mode_id)
	_mode_hint.text = "%s：%d 人 · %d 副牌 · %d 个地主名额 · 农民 %d 张 · 每组地主牌 %d 张" % [
		str(mode["name"]),
		int(mode["playerCount"]),
		int(mode["deckCount"]),
		int(mode["landlordSlots"]),
		int(mode["farmerHandCount"]),
		int(mode["landlordGroupSize"]),
	]
