extends Control
## 加入房间界面：节点结构位于 lobby.tscn，脚本只负责数据绑定与网络参数提交。

signal replay_requested(archive: Dictionary)
signal submitted(body: Dictionary, host_local: bool)
signal settings_requested
signal house_scope_changed(enabled: bool, house_id: String)
signal house_server_request(action: String, body: Dictionary)

const ArtAssetStore = preload("res://scripts/ui/art_asset_store.gd")
const UiMotion = preload("res://scripts/ui/ui_motion.gd")

const UiTheme = preload("res://scripts/ui/ui_theme.gd")
const ReplayArchiveStore = preload("res://scripts/ui/replay_archive_store.gd")
const OutOfMatchResourceStore = preload("res://scripts/ui/out_of_match_resource_store.gd")
const Modes = preload("res://scripts/core/modes.gd")
const MAX_FORM_WIDTH := 620.0
const FORM_SCROLL_MARGIN := 16.0

@onready var _wallpaper: TextureRect = $Background
@onready var _default_wallpaper: Texture2D = _wallpaper.texture
@onready var _name_input: LineEdit = %NameInput
@onready var _room_input: LineEdit = %RoomInput
@onready var _mode_select: OptionButton = %ModeSelect
@onready var _experimental_ai: Button = %ExperimentalAI
@onready var _debug_check: Button = %DebugCheck
@onready var _watch_ai: Button = %WatchAI
@onready var _host_input: LineEdit = %HostInput
@onready var _port_input: SpinBox = %PortInput
@onready var _mode_hint: Label = %ModeHint
@onready var _status: Label = %Status
@onready var _join_button: Button = %JoinButton
@onready var _host_button: Button = %HostButton
@onready var _house_button: Button = %HouseButton
@onready var _house_panel = %HousePanel
@onready var _resource_bar = %LobbyResourceBar
var _house_scope_enabled := false
var _house_id := ""
var _watch_mode := false
var _join_button_text := ""
var _resource_account := ""
var _house_view_open := false
var _reveal: Tween


func _ready() -> void:
	_join_button_text = _join_button.text
	_watch_ai.toggled.connect(set_watch_mode)
	_experimental_ai.toggled.connect(_on_experimental_ai_toggled)
	%PageScroll.resized.connect(_resize_form)
	_resize_form.call_deferred()
	_port_input.get_line_edit().add_theme_font_size_override("font_size", 16)
	%AdvancedButton.toggled.connect(_toggle_advanced)
	apply_art_assets()
	_mode_select.clear()
	for mode_id in Modes.public_mode_ids():
		var mode := Modes.get_mode_config(mode_id)
		_mode_select.add_item(_mode_option_text(mode))
	_mode_select.item_selected.connect(func(_index: int) -> void: _refresh_mode_hint())
	_join_button.pressed.connect(func() -> void: _submit(false))
	_host_button.pressed.connect(func() -> void: _submit(true))
	%SettingsButton.pressed.connect(settings_requested.emit)
	%ReplayButton.pressed.connect(_show_replay_browser)
	_house_button.pressed.connect(_toggle_house_panel)
	_house_panel.scope_changed.connect(_on_house_scope_changed)
	_house_panel.server_endpoint_changed.connect(func(host: String, port: int) -> void:
		_host_input.text = host
		_port_input.value = port
	)
	_house_panel.server_request.connect(func(action: String, body: Dictionary) -> void: house_server_request.emit(action, body))
	_refresh_mode_hint()
	set_watch_mode(false)
	var resources := OutOfMatchResourceStore.load_resources(
		OutOfMatchResourceStore.resource_path(_resource_account))
	_resource_bar.render(resources)


func _toggle_advanced(expanded: bool) -> void:
	%AdvancedOptions.visible = expanded
	%AdvancedButton.text = "连接与本机开服  ▾" if expanded else "连接与本机开服  ▸"


func _toggle_house_panel() -> void:
	_house_view_open = not _house_view_open
	_house_panel.visible = _house_view_open
	%Form.visible = not _house_view_open
	_reveal = UiMotion.reveal(_house_panel if _house_view_open else %Form, _reveal)
	%PageScroll.scroll_vertical = 0
	_update_house_button()
	if _house_view_open:
		_house_panel.set_display_name(_name_input.text.strip_edges())
		# 已保存的牌室登录端点优先保留。只有没有持久化登录资料时，
		# 才用大厅当前输入值初始化牌室面板。
		if not _house_panel.has_saved_login():
			_house_panel.set_server_endpoint(_host_input.text.strip_edges(), int(_port_input.value))


func _update_house_button() -> void:
	var endpoint := house_server_endpoint()
	var logged_in := not house_profile_token_for(str(endpoint.host), int(endpoint.port)).is_empty()
	_house_button.text = "返回大厅" if _house_view_open else ("牌室 · 已登录" if logged_in else "牌室")


func _on_house_scope_changed(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id
	house_scope_changed.emit(enabled, house_id)


func set_house_scope(enabled: bool, house_id: String) -> void:
	_house_scope_enabled = enabled
	_house_id = house_id


func handle_house_result(action: String, result: Dictionary) -> void:
	_house_panel.handle_server_result(action, result)
	_update_house_button()


func handle_house_error(action: String, message: String) -> void:
	_house_panel.handle_server_error(action, message)
	_update_house_button()


func house_server_endpoint() -> Dictionary:
	return {"host": _house_panel.server_host(), "port": _house_panel.server_port()}


func house_profile_token_for(host: String, port: int) -> String:
	return _house_panel.profile_token_for(host, port)


func restore_saved_house_login() -> void:
	if not _house_panel.has_saved_login():
		return
	_house_panel.restore_saved_login()
	_update_house_button()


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
	_status.visible = not text.is_empty()
	_status.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"


func set_resource_account(account: String) -> void:
	_resource_account = account.strip_edges()
	refresh_resources()


func refresh_resources() -> void:
	if _resource_bar == null:
		return
	var path := OutOfMatchResourceStore.resource_path(_resource_account)
	_resource_bar.render(OutOfMatchResourceStore.load_resources(path))


func get_resource_bar():
	return _resource_bar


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
		"watch": _watch_ai.button_pressed,
		"scope": "house" if _house_scope_enabled else "standalone",
		"houseId": _house_id if _house_scope_enabled else "",
	}
	submitted.emit(body, false if _watch_ai.button_pressed else host_local)


func set_watch_mode(enabled: bool) -> void:
	_watch_mode = enabled
	_watch_ai.set_pressed_no_signal(enabled)
	%ModeField.visible = not enabled
	_mode_hint.visible = not enabled
	_experimental_ai.visible = not enabled
	%ExperimentalOptions.visible = not enabled and _experimental_ai.button_pressed
	%DebugCheck.visible = not enabled
	_host_button.visible = not enabled
	_watch_ai.visible = true
	_join_button.text = "申请观战" if enabled else _join_button_text


func _on_experimental_ai_toggled(enabled: bool) -> void:
	%ExperimentalOptions.visible = enabled and not _watch_mode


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


func _show_replay_browser() -> void:
	var popup := PopupPanel.new()
	popup.name = "ReplayBrowserPopup"
	var viewport_size := get_viewport_rect().size
	var popup_size := Vector2(minf(viewport_size.x * 0.92, 1180.0), minf(viewport_size.y * 0.88, 780.0))
	popup.size = popup_size
	popup.min_size = Vector2i(popup_size)
	popup.popup_hide.connect(popup.queue_free)
	popup.theme = UiTheme.make_theme()
	popup.add_theme_stylebox_override("panel", popup.theme.get_stylebox("panel", "TableModalPanel"))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	popup.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	var header := HBoxContainer.new()
	box.add_child(header)
	var title := UiTheme.make_label("牌谱", 22, UiTheme.TABLE_TEXT)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var close := UiTheme.make_table_button("×", "text")
	close.tooltip_text = "关闭牌谱"
	close.pressed.connect(popup.hide)
	header.add_child(close)
	var tabs_margin := MarginContainer.new()
	tabs_margin.size_flags_vertical = Control.SIZE_EXPAND_FILL
	for side in ["left", "top", "right", "bottom"]:
		tabs_margin.add_theme_constant_override("margin_" + side, 14)
	box.add_child(tabs_margin)
	var tabs := TabContainer.new()
	tabs.size_flags_vertical = Control.SIZE_EXPAND_FILL
	tabs.theme_type_variation = &"TableTabs"
	tabs_margin.add_child(tabs)
	var recent := _make_replay_archive_page(ReplayArchiveStore.load_all().filter(func(item): return not bool(item.get("favorite", false))), popup)
	recent.name = "Recent"
	recent.set_meta("tab_title", "近期牌谱")
	tabs.add_child(recent)
	var favorites := _make_replay_archive_page(ReplayArchiveStore.load_all().filter(func(item): return bool(item.get("favorite", false))), popup)
	favorites.name = "Favorites"
	favorites.set_meta("tab_title", "收藏牌谱")
	tabs.add_child(favorites)
	add_child(popup)
	popup.popup_centered()
	tabs.set_tab_title(0, "近期牌谱")
	tabs.set_tab_title(1, "收藏牌谱")


func _make_replay_archive_page(archives: Array, popup: PopupPanel) -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	page.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 8)
	scroll.add_child(list)
	if archives.is_empty():
		list.add_child(UiTheme.make_label("暂无牌谱", 14, UiTheme.TABLE_MUTED))
		return page
	for archive in archives:
		var row := PanelContainer.new()
		row.theme_type_variation = &"TableInfoPanel"
		var row_box := HBoxContainer.new()
		row_box.add_theme_constant_override("separation", 8)
		row.add_child(row_box)
		var info := UiTheme.make_label("第 %d 局 · %s" % [int(archive.get("round", 0)), str(archive.get("mode", {}).get("name", "牌局"))], 14, UiTheme.TABLE_TEXT)
		info.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row_box.add_child(info)
		var replay := UiTheme.make_table_button("▶", "primary")
		replay.tooltip_text = "打开牌谱回放"
		replay.pressed.connect(func() -> void: _show_archive_replay(archive, popup))
		row_box.add_child(replay)
		var favorite := UiTheme.make_table_button("☆" if not bool(archive.get("favorite", false)) else "★", "outline")
		favorite.tooltip_text = "收藏牌谱" if not bool(archive.get("favorite", false)) else "取消收藏"
		favorite.pressed.connect(func() -> void:
			ReplayArchiveStore.update_archive(str(archive.get("archiveId", "")), func(item): item["favorite"] = not bool(item.get("favorite", false)))
			popup.hide()
			_show_replay_browser()
		)
		row_box.add_child(favorite)
		var remove := UiTheme.make_table_button("×", "text")
		remove.tooltip_text = "删除牌谱"
		remove.pressed.connect(func() -> void: _confirm_delete_archive(archive, popup))
		row_box.add_child(remove)
		list.add_child(row)
	return page


func _show_archive_replay(archive: Dictionary, popup: PopupPanel) -> void:
	popup.hide()
	replay_requested.emit(archive)


func _confirm_delete_archive(archive: Dictionary, popup: PopupPanel) -> void:
	var dialog := ConfirmationDialog.new()
	dialog.title = "删除牌谱"
	dialog.dialog_text = "确定删除第 %d 局牌谱吗？删除后无法从本地牌谱列表恢复。" % int(archive.get("round", 0))
	dialog.confirmed.connect(func() -> void:
		ReplayArchiveStore.delete_archive(str(archive.get("archiveId", "")))
		dialog.queue_free()
		popup.hide()
		_show_replay_browser()
	)
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered()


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
