extends Control
## 加入房间界面：节点结构位于 lobby.tscn，脚本只负责数据绑定与网络参数提交。

signal submitted(body: Dictionary, host_local: bool)
signal settings_requested

const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const Modes = preload("res://scripts/core/modes.gd")
const MAX_FORM_WIDTH := 760.0
const FORM_SCROLL_MARGIN := 20.0

@onready var _wallpaper: TextureRect = $Background
@onready var _default_wallpaper: Texture2D = _wallpaper.texture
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
	%PageScroll.resized.connect(_resize_form)
	_resize_form.call_deferred()
	_port_input.get_line_edit().add_theme_font_size_override("font_size", 20)
	apply_art_assets()
	_mode_select.clear()
	for mode_id in Modes.public_mode_ids():
		var mode := Modes.get_mode_config(mode_id)
		_mode_select.add_item(_mode_option_text(mode))
	_mode_select.item_selected.connect(func(_index: int) -> void: _refresh_mode_hint())
	_join_button.pressed.connect(func() -> void: _submit(false))
	_host_button.pressed.connect(func() -> void: _submit(true))
	%SettingsButton.pressed.connect(settings_requested.emit)
	_refresh_mode_hint()


func _resize_form() -> void:
	var scroll: ScrollContainer = %PageScroll
	var form: PanelContainer = %Form
	form.custom_minimum_size.x = clampf(scroll.size.x - FORM_SCROLL_MARGIN, 0.0, MAX_FORM_WIDTH)


func apply_art_assets() -> void:
	_wallpaper.texture = ArtAssetStore.get_texture("background", _default_wallpaper)
	var warning: Label = %ThemeWarning
	warning.text = ArtAssetStore.theme_warning()
	warning.visible = not warning.text.is_empty()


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
	_status.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"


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
		"mode": str(Modes.public_mode_ids()[maxi(0, _mode_select.selected)]),
		"testMode": _test_check.button_pressed,
		"debug": _debug_check.button_pressed,
	}
	submitted.emit(body, host_local)


func _refresh_mode_hint() -> void:
	if _mode_hint == null:
		return
	var mode_id := str(Modes.public_mode_ids()[maxi(0, _mode_select.selected)])
	var mode := Modes.get_mode_config(mode_id)
	var group_sizes := Modes.landlord_group_sizes_for(mode)
	var group_text := "每组地主牌 %d 张" % int(group_sizes[0])
	if not _all_same_int(group_sizes):
		group_text = "地主牌组 %s 张" % " / ".join(group_sizes.map(func(size): return str(size)))
	_mode_hint.text = "%s：%d 人 · %d 副牌 · %d 个地主名额 · 农民 %d 张 · %s" % [
		str(mode["name"]),
		int(mode["playerCount"]),
		int(mode["deckCount"]),
		int(mode["landlordSlots"]),
		int(mode["farmerHandCount"]),
		group_text,
	]


func _mode_option_text(mode: Dictionary) -> String:
	return "%d 人 · %d 副牌 · %d 地主" % [
		int(mode["playerCount"]),
		int(mode["deckCount"]),
		int(mode["landlordSlots"]),
	]


static func _all_same_int(values: Array) -> bool:
	if values.is_empty():
		return false
	for value in values:
		if int(value) != int(values[0]):
			return false
	return true
