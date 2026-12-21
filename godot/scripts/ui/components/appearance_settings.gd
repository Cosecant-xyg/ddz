extends VBoxContainer
## 大厅和牌桌共用美术资产编辑器。

signal changed(refresh_assets: bool)

const Store = preload("res://scripts/ui/art_asset_store.gd")
const Manifest = preload("res://scripts/ui/art_manifest.gd")
const Highlight = preload("res://scripts/ui/manifest_highlighter.gd")
const Cards = preload("res://scripts/core/cards.gd")

@onready var _pack: OptionButton = %ArtPackOption
@onready var _status: Label = %ArtPackStatus
@onready var _font: OptionButton = %FontOption
@onready var _scale: OptionButton = %ScaleOption
@onready var _music: Button = %MusicToggle
@onready var _editor: CodeEdit = %ManifestEditor
@onready var _global: VBoxContainer = %GlobalPane
@onready var _advanced: VBoxContainer = %AdvancedRows

var _picker: FileDialog
var _pending_field := ""
var _manifest := {}
var _asset_labels := {}
var _palette_controls := {}
var _theme_name: LineEdit
var _theme_version: SpinBox
var _faces: OptionButton
var _face_value: Label
var _saved_text := ""
var _show_more := false


func _ready() -> void:
	_build_assets()
	_editor.syntax_highlighter = Highlight.new()
	_editor.text_changed.connect(_refresh_editor_actions)
	%GlobalButton.pressed.connect(_toggle_global)
	%MoreButton.pressed.connect(_toggle_more)
	%ApplyManifestButton.pressed.connect(func(): _apply_edit(Store.apply_manifest(_editor.text)))
	%ReloadManifestButton.pressed.connect(_reload_manifest)
	%RestoreThemeButton.pressed.connect(func(): _apply_edit(Store.restore_default_theme()))
	%ArtImportButton.pressed.connect(_open_picker.bind("zip", "导入完整主题"))
	%FontImportButton.pressed.connect(_open_picker.bind("font", "导入界面字体"))
	_pack.item_selected.connect(_on_pack_selected)
	_font.add_item("清晰字体（系统）", Store.FontMode.READABLE)
	_font.add_item("跟随主题", Store.FontMode.PACK)
	_font.add_item("原版书法字体", Store.FontMode.CLASSIC)
	_font.add_item("已导入的字体", Store.FontMode.CUSTOM)
	_font.item_selected.connect(_on_font_selected)
	for percent in Store.UI_SCALE_OPTIONS:
		_scale.add_item("%d%%" % percent, percent)
	_scale.select(_scale.get_item_index(Store.ui_scale_percent()))
	_scale.item_selected.connect(_on_scale_selected)
	_music.toggled.connect(_on_music_toggled)

	_picker = FileDialog.new()
	_picker.access = FileDialog.ACCESS_FILESYSTEM
	_picker.use_native_dialog = true
	_picker.mode_overrides_title = false
	_picker.exclusive = true
	_picker.file_selected.connect(_on_file_selected)
	_picker.dir_selected.connect(_on_file_selected)
	add_child(_picker)
	_refresh()
	_show_status(Store.theme_warning())


func _build_assets() -> void:
	var basic: VBoxContainer = %BasicAssets
	_add_asset(basic, "background", "背景壁纸")
	_add_asset(basic, "audio/music", "背景音乐（BGM）")
	var palette: VBoxContainer = %AppearancePalette
	_add_heading(palette, "牌桌配色与不透明度")
	_add_palette(palette, "surface", "常规控件")
	_add_palette(palette, "accent", "强调控件")

	_add_heading(_advanced, "牌面")
	_faces = OptionButton.new()
	_faces.theme_type_variation = &"AppearanceOption"
	_faces.fit_to_longest_item = false
	_faces.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_advanced.add_child(_faces)
	_faces.item_selected.connect(func(_index: int): _refresh_face_asset())
	_face_value = _add_asset(_advanced, "", "牌面图片")
	_add_heading(_advanced, "头像与主题字体")
	_add_asset(_advanced, "avatars/farmer", "默认头像")
	_add_asset(_advanced, "avatars/bot", "AI 头像")
	_add_asset(_advanced, "fonts/latin", "主题拉丁字体")
	_add_asset(_advanced, "fonts/cjk", "主题中文字体")
	_add_heading(_advanced, "语音与音效")
	_add_asset(_advanced, "audio/voice_dir", "语音目录")
	_add_asset(_advanced, "audio/effects_dir", "音效目录")

	_add_heading(_advanced, "主题信息")
	var row := _add_row(_advanced)
	_theme_name = LineEdit.new()
	_theme_name.theme_type_variation = &"TableLineEdit"
	_theme_name.placeholder_text = "主题名称"
	_theme_name.tooltip_text = "主题名称"
	_theme_name.max_length = 80
	_theme_name.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(_theme_name)
	_theme_version = SpinBox.new()
	_theme_version.min_value = 1
	_theme_version.max_value = 9007199254740991
	_theme_version.custom_minimum_size.x = 92
	_theme_version.tooltip_text = "主题版本"
	_theme_version.get_line_edit().theme_type_variation = &"TableLineEdit"
	row.add_child(_theme_version)
	_add_button(row, "保存", _save_metadata)


func _add_heading(parent: Control, title: String) -> void:
	parent.add_child(HSeparator.new())
	var heading := Label.new()
	heading.text = title
	heading.theme_type_variation = &"AppearanceHeading"
	parent.add_child(heading)


func _add_row(parent: Control) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	return row


func _add_asset(parent: Control, field: String, title: String) -> Label:
	var row := _add_row(parent)
	var copy := VBoxContainer.new()
	copy.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	copy.add_theme_constant_override("separation", 2)
	row.add_child(copy)
	var heading := Label.new()
	heading.theme_type_variation = &"AppearanceLabel"
	heading.text = title
	copy.add_child(heading)
	var value := Label.new()
	value.theme_type_variation = &"AppearanceHint"
	value.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	copy.add_child(value)
	if not field.is_empty():
		_asset_labels[field] = value
	var caption := "选择目录…" if field.ends_with("_dir") else "选择文件…"
	_add_button(row, caption, func(): _open_picker(_asset_field(field), title))
	_add_button(row, "恢复", func(): _apply_edit(Store.reset_manifest_value(_asset_field(field))), "恢复主题包原有资源")
	return value


func _add_palette(parent: Control, key: String, title: String) -> void:
	var row := _add_row(parent)
	var label := Label.new()
	label.text = title
	label.theme_type_variation = &"AppearanceLabel"
	label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(label)
	var color := ColorPickerButton.new()
	color.edit_alpha = false
	color.theme_type_variation = &"AppearanceColor"
	color.custom_minimum_size = Vector2(56, 34)
	color.tooltip_text = title + "颜色"
	row.add_child(color)
	var opacity := SpinBox.new()
	opacity.min_value = 0
	opacity.max_value = 100
	opacity.suffix = "%"
	opacity.custom_minimum_size.x = 88
	opacity.tooltip_text = title + "不透明度，0% 为全透明"
	opacity.get_line_edit().theme_type_variation = &"TableLineEdit"
	row.add_child(opacity)
	_palette_controls[key] = {"color": color, "opacity": opacity}
	var apply := func():
		opacity.apply()
		_apply_edit(Store.set_palette(key, Color(color.color, opacity.value / 100.0)))
	_add_button(row, "应用", apply)


func _add_button(parent: Control, title: String, action: Callable, hint: String = "") -> void:
	var button := Button.new()
	button.text = title
	button.tooltip_text = hint
	button.theme_type_variation = &"AppearanceAction"
	button.custom_minimum_size.y = 34
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.pressed.connect(action)
	parent.add_child(button)


func _refresh() -> void:
	_manifest = Store.manifest_data()
	_pack.clear()
	for pack in Store.available_packs():
		var selected: bool = pack.id == Store.current_pack_id()
		_pack.add_item(_manifest.get("name", pack.name) if selected else pack.name)
		var index := _pack.item_count - 1
		_pack.set_item_metadata(index, pack.id)
		if selected:
			_pack.select(index)
	_refresh_font_option()
	_refresh_music()
	for field in _asset_labels:
		_refresh_asset_label(_asset_labels[field], field)
	for key in _palette_controls:
		var color := Manifest.palette_color(_manifest, key)
		_palette_controls[key].color.color = Color(color, 1.0)
		_palette_controls[key].opacity.set_value_no_signal(color.a * 100.0)
	_theme_name.text = str(_manifest.get("name", _manifest.id))
	_theme_version.set_value_no_signal(float(_manifest.get("version", 1)))
	_refresh_faces()
	if _global.visible:
		_set_editor_text()
	elif not _saved_text.is_empty():
		_saved_text = ""
		_editor.clear()


func _refresh_faces() -> void:
	var old_key := _face_key()
	var entries := {"default": "通用牌面", "SJ": "小王", "BJ": "大王"}
	for suit in Cards.SUITS:
		entries[suit.key] = "整个花色 " + suit.symbol
	for rank in range(3, 16):
		for suit in Cards.SUITS:
			entries[str(rank) + suit.key] = Cards.rank_label(rank) + " " + suit.symbol
	for key in _manifest.get("card_faces", {}):
		if not entries.has(key):
			entries[key] = key
	_faces.clear()
	for key in entries:
		_faces.add_item(entries[key])
		var index := _faces.item_count - 1
		_faces.set_item_metadata(index, key)
		if key == old_key:
			_faces.select(index)
	_refresh_face_asset()


func _face_key() -> String:
	return str(_faces.get_item_metadata(_faces.selected)) if _faces.selected >= 0 else "default"


func _asset_field(field: String) -> String:
	return "card_faces/" + _face_key() if field.is_empty() else field


func _refresh_face_asset() -> void:
	_refresh_asset_label(_face_value, _asset_field(""))


func _refresh_asset_label(label: Label, field: String) -> void:
	var path := str(Manifest.get_value(_manifest, field, ""))
	var display_name := path.get_file()
	if not field.ends_with("_dir"):
		display_name = display_name.get_basename()
	label.text = "使用内置资源" if display_name.is_empty() else display_name
	if field == "audio/music":
		label.text = Store.music_title()
	label.tooltip_text = path


func _refresh_font_option() -> void:
	_font.set_item_disabled(_font.get_item_index(Store.FontMode.CUSTOM), Store.custom_font() == null)
	_font.select(_font.get_item_index(Store.font_mode()))


func _on_pack_selected(index: int) -> void:
	var applied := Store.select_pack(_pack.get_item_metadata(index))
	_apply_edit("" if applied else "无法保存主题选择。")
	if not applied:
		_refresh()


func _on_font_selected(index: int) -> void:
	Store.set_font_mode(_font.get_item_id(index))
	changed.emit(false)


func _on_scale_selected(index: int) -> void:
	Store.set_ui_scale_percent(_scale.get_item_id(index))
	changed.emit(false)


func _on_music_toggled(enabled: bool) -> void:
	Store.set_music_enabled(enabled)
	_refresh_music()
	changed.emit(false)


func _refresh_music() -> void:
	var enabled := Store.music_enabled()
	_music.set_pressed_no_signal(enabled)
	_music.text = "开启" if enabled else "关闭"
	%MusicHint.text = "大厅和牌桌" if enabled else "已静音，下次启动仍保持关闭"


func _toggle_more() -> void:
	_show_more = not _show_more
	_advanced.visible = _show_more
	%PrimaryRows.visible = not _show_more
	%MoreButton.text = "返回常用设置" if _show_more else "更多"


func _toggle_global() -> void:
	_global.visible = not _global.visible
	%PrimaryRows.visible = not _global.visible and not _show_more
	_advanced.visible = not _global.visible and _show_more
	%MoreButton.visible = not _global.visible
	%GlobalButton.text = "返回美术资产" if _global.visible else "全局设置"
	if _global.visible and _editor.text == _saved_text:
		_reload_manifest()


func _set_editor_text() -> void:
	_saved_text = Store.manifest_text()
	_editor.text = _saved_text
	_refresh_editor_actions()


func _refresh_editor_actions() -> void:
	%ApplyManifestButton.disabled = _editor.text == _saved_text


func _reload_manifest() -> void:
	Store.reload_selection()
	_apply_edit("")


func _save_metadata() -> void:
	_theme_version.apply()
	_apply_edit(Store.set_manifest_metadata(_theme_name.text.strip_edges(), int(_theme_version.value)))


func _open_picker(field: String, title: String) -> void:
	_pending_field = field
	_picker.title = title
	_picker.file_mode = FileDialog.FILE_MODE_OPEN_DIR if field.ends_with("_dir") else FileDialog.FILE_MODE_OPEN_FILE
	var formats := Manifest.extensions(field)
	if field == "zip":
		formats = ["zip"]
	elif field == "font":
		formats = Manifest.FONTS
	var patterns := PackedStringArray()
	for extension in formats:
		patterns.append("*." + extension)
		patterns.append("*." + extension.to_upper())
	_picker.filters = PackedStringArray([",".join(patterns) + " ; " + title]) if not field.ends_with("_dir") else PackedStringArray()
	_picker.popup_centered_ratio(0.75)


func _on_file_selected(path: String) -> void:
	if _pending_field == "font":
		var problem := Store.import_font(path)
		if problem.is_empty():
			_refresh_font_option()
			changed.emit(false)
		_show_status(problem, not problem.is_empty())
		return
	if _pending_field == "zip":
		var result := Store.import_zip(path)
		var problem := str(result.get("error", ""))
		if result.get("ok", false) and not Store.select_pack(result.pack.id):
			problem = "主题已安装，无法设为当前主题。"
		_apply_edit(problem)
		return
	var error := Store.install_asset(_pending_field, path)
	if error.is_empty() and _pending_field.begins_with("fonts/"):
		Store.set_font_mode(Store.FontMode.PACK)
	_apply_edit(error)


func _apply_edit(error: String) -> void:
	if not error.is_empty():
		_show_status(error, true)
		return
	_refresh()
	_show_status(Store.theme_warning(), not Store.theme_warning().is_empty())
	changed.emit(true)


func _show_status(message: String, reveal: bool = false) -> void:
	_status.text = message
	_status.visible = not message.is_empty()
	if reveal:
		var parent := get_parent()
		while parent != null:
			if parent is ScrollContainer:
				parent.ensure_control_visible.call_deferred(_status)
				return
			parent = parent.get_parent()
