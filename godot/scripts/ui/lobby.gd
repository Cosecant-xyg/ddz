extends Control
## 加入房间界面：节点结构位于 lobby.tscn，脚本只负责数据绑定与网络参数提交。

signal submitted(body: Dictionary, host_local: bool)
signal settings_requested
signal house_scope_changed(enabled: bool, house_id: String)
signal house_server_request(action: String, body: Dictionary)

const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const Modes = preload("res://scripts/core/modes.gd")
const MAX_FORM_WIDTH := 760.0
const FORM_SCROLL_MARGIN := 20.0

@onready var _wallpaper: TextureRect = $Background
@onready var _default_wallpaper: Texture2D = _wallpaper.texture
@onready var _name_input: LineEdit = %NameInput
@onready var _room_input: LineEdit = %RoomInput
@onready var _mode_select: OptionButton = %ModeSelect
@onready var _experimental_ai: Button = %ExperimentalAI
@onready var _debug_check: Button = %DebugCheck
@onready var _host_input: LineEdit = %HostInput
@onready var _port_input: SpinBox = %PortInput
@onready var _mode_hint: Label = %ModeHint
@onready var _status: Label = %Status
@onready var _join_button: Button = %JoinButton
@onready var _host_button: Button = %HostButton
@onready var _house_button: Button = %HouseButton
@onready var _house_panel = %HousePanel
var _house_scope_enabled := false
var _house_id := ""


func _ready() -> void:
	_experimental_ai.toggled.connect(%ExperimentalOptions.set_visible)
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
	_house_button.pressed.connect(_toggle_house_panel)
	_house_panel.scope_changed.connect(_on_house_scope_changed)
	_house_panel.server_endpoint_changed.connect(func(host: String, port: int) -> void:
		_host_input.text = host
		_port_input.value = port
	)
	_house_panel.server_request.connect(func(action: String, body: Dictionary) -> void: house_server_request.emit(action, body))
	_refresh_mode_hint()


func _toggle_house_panel() -> void:
	_house_panel.visible = not _house_panel.visible
	if _house_panel.visible:
		_house_panel.set_display_name(_name_input.text.strip_edges())
		# 已保存的牌室登录端点优先保留。只有没有持久化登录资料时，
		# 才用大厅当前输入值初始化牌室面板。
		if not _house_panel.has_saved_login():
			_house_panel.set_server_endpoint(_host_input.text.strip_edges(), int(_port_input.value))


func _on_house_scope_changed(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id
	house_scope_changed.emit(enabled, house_id)


func set_house_scope(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id


func handle_house_result(action: String, result: Dictionary) -> void:
	_house_panel.handle_server_result(action, result)


func handle_house_error(action: String, message: String) -> void:
	_house_panel.handle_server_error(action, message)


func house_server_endpoint() -> Dictionary:
	return {"host": _house_panel.server_host(), "port": _house_panel.server_port()}


func restore_saved_house_login() -> void:
	if not _house_panel.has_saved_login():
		return
	if not _house_panel.visible:
		_toggle_house_panel()


func _resize_form() -> void:
	var scroll: ScrollContainer = %PageScroll
	var form: PanelContainer = %Form
	form.custom_minimum_size.x = clampf(scroll.size.x - FORM_SCROLL_MARGIN, 0.0, MAX_FORM_WIDTH)


func apply_art_assets() -> void:
	theme = UiTheme.make_theme()
	get_window().content_scale_factor = ArtAssetStore.ui_scale_percent() / 100.0
	_wallpaper.texture = ArtAssetStore.get_texture("background", _default_wallpaper)
	var warning: Label = %ThemeWarning
	warning.text = ArtAssetStore.theme_warning()
	warning.visible = not warning.text.is_empty()
	var house_panel = get_node_or_null("%HousePanel")
	if house_panel != null:
		_refresh_child_theme(house_panel)


func _refresh_child_theme(root: Node) -> void:
	for node in root.get_children():
		if node is CanvasItem:
			node.theme = theme
		if node.get_child_count() > 0 and not node.has_method("apply_art_assets"):
			_refresh_child_theme(node)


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


func _selected_experimental_ai() -> Array:
	var levels := []
	if _experimental_ai.button_pressed:
		if %V3.button_pressed:
			levels.append("third")
		if %V4.button_pressed:
			levels.append("fourth")
	return levels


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
		"experimentalAI": _selected_experimental_ai(),
		"debug": _debug_check.button_pressed,
		"scope": "house" if _house_scope_enabled else "standalone",
		"houseId": _house_id if _house_scope_enabled else "",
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
