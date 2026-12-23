extends PanelContainer
## 大厅中的牌室管理面板。第一阶段使用本地牌室文件，牌桌仍复用现有房间流程。

signal scope_changed(enabled: bool, house_id: String)

const HouseModel = preload("res://scripts/house/house_model.gd")
const HouseStore = preload("res://scripts/house/house_store.gd")
const IdentityStore = preload("res://scripts/house/house_identity_store.gd")

@onready var _name_input: LineEdit = %HouseNameInput
@onready var _account_name_input: LineEdit = %HouseAccountNameInput
@onready var _password_input: LineEdit = %HousePasswordInput
@onready var _status: Label = %HouseStatus
@onready var _members: VBoxContainer = %HouseMembers
@onready var _invite_label: Label = %HouseInviteLabel
@onready var _create_button: Button = %HouseCreateButton
@onready var _load_button: Button = %HouseLoadButton
@onready var _invite_button: Button = %HouseInviteButton
@onready var _use_button: Button = %HouseUseButton
@onready var _invite_input: LineEdit = %HouseInviteInput
@onready var _accept_invite_button: Button = %HouseAcceptInviteButton
@onready var _import_button: Button = %HouseImportButton
@onready var _export_button: Button = %HouseExportButton

var _account: Dictionary = {}
var _house: Dictionary = {}
var _using_house := false


func _ready() -> void:
	_create_button.pressed.connect(_create_or_login)
	_load_button.pressed.connect(_load_house)
	_invite_button.pressed.connect(_create_invite)
	_use_button.pressed.connect(_toggle_use)
	_accept_invite_button.pressed.connect(_accept_invite)
	_import_button.pressed.connect(_open_import_dialog)
	_export_button.pressed.connect(_open_export_dialog)
	visible = false
	var picker := FileDialog.new()
	picker.name = "HouseFilePicker"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.file_selected.connect(_on_file_selected)
	add_child(picker)


func set_display_name(value: String) -> void:
	if _account_name_input.text.strip_edges().is_empty():
		_account_name_input.text = value


func open_panel(display_name: String) -> void:
	set_display_name(display_name)
	visible = true
	_refresh_buttons()


func close_panel() -> void:
	visible = false


func is_using_house() -> bool:
	return _using_house and not _house.is_empty()


func current_house_id() -> String:
	return str(_house.get("houseId", ""))


func _create_or_login() -> void:
	var password := _password_input.text
	if password.length() < 8:
		_set_status("密码至少需要 8 个字符。", true)
		return
	var existing := IdentityStore.load_account()
	if existing.is_empty():
		var account_name := _account_name_input.text.strip_edges()
		if account_name.is_empty():
			account_name = "牌室成员"
		var created := IdentityStore.create_account(account_name, password)
		if not bool(created.get("ok", false)):
			_set_status("账号创建失败。", true)
			return
		_account = created.account
		IdentityStore.save_account(_account)
		var house_name := _name_input.text.strip_edges()
		if house_name.is_empty():
			house_name = "我的牌室"
		_house = HouseModel.create_house(house_name, str(_account.accountId), account_name)
		if HouseStore.save_house(_house) != OK:
			_set_status("牌室文件保存失败。", true)
			return
		_set_status("牌室已创建，当前设备已登录。", false)
	else:
		var login := IdentityStore.verify_login(existing, password)
		if not bool(login.get("ok", false)):
			_set_status(str(login.get("error", "登录失败。")), true)
			return
		_account = existing
		_load_house()
		_set_status("牌室账号登录成功。", false)
	_refresh()


func _load_house() -> void:
	var loaded := HouseStore.load_house()
	if loaded.is_empty():
		_set_status("没有找到本地牌室文件。", true)
		return
	_house = loaded
	_refresh()
	_set_status("已读取牌室「%s」。" % str(_house.get("name", "未命名")), false)


func _create_invite() -> void:
	if _house.is_empty() or _account.is_empty():
		_set_status("请先登录并加载牌室。", true)
		return
	var result := HouseModel.create_invite(_house, str(_account.get("accountId", "")), 1)
	if not bool(result.get("ok", false)):
		_set_status(str(result.get("error", "无法创建邀请。")), true)
		return
	HouseStore.save_house(_house)
	_invite_label.text = "邀请代码：%s" % str(result.invite.get("code", ""))
	_set_status("邀请已生成，可以复制给成员。", false)


func _toggle_use() -> void:
	if _house.is_empty():
		_set_status("请先创建或加载牌室。", true)
		return
	_using_house = not _using_house
	_use_button.text = "退出牌室房间模式" if _using_house else "使用牌室房间模式"
	scope_changed.emit(_using_house, current_house_id())
	_set_status("已切换到牌室房间模式。" if _using_house else "已切回普通房间模式。", false)


func _accept_invite() -> void:
	if _house.is_empty() or _account.is_empty():
		_set_status("请先登录并导入或读取牌室。", true)
		return
	var result := HouseModel.accept_invite(
		_house,
		_invite_input.text,
		str(_account.get("accountId", "")),
		str(_account.get("displayName", "牌室成员")),
	)
	if not bool(result.get("ok", false)):
		_set_status(str(result.get("error", "无法接受邀请。")), true)
		return
	HouseStore.save_house(_house)
	_refresh()
	_set_status("已加入牌室。", false)


func _open_import_dialog() -> void:
	var picker: FileDialog = get_node("HouseFilePicker")
	picker.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	picker.title = "导入牌室文件"
	picker.filters = PackedStringArray(["*.json ; 牌室文件"])
	picker.popup_centered_ratio(0.72)


func _open_export_dialog() -> void:
	if _house.is_empty():
		_set_status("请先读取牌室。", true)
		return
	var picker: FileDialog = get_node("HouseFilePicker")
	picker.file_mode = FileDialog.FILE_MODE_SAVE_FILE
	picker.title = "导出牌室文件"
	picker.current_file = "%s.json" % str(_house.get("name", "牌室"))
	picker.filters = PackedStringArray(["*.json ; 牌室文件"])
	picker.popup_centered_ratio(0.72)


func _on_file_selected(path: String) -> void:
	var picker: FileDialog = get_node("HouseFilePicker")
	if picker.file_mode == FileDialog.FILE_MODE_SAVE_FILE:
		var error := HouseStore.export_house(_house, path)
		_set_status("牌室已导出。" if error == OK else "牌室导出失败。", error != OK)
		return
	var result := HouseStore.import_house(path)
	if not bool(result.get("ok", false)):
		_set_status(str(result.get("error", "牌室导入失败。")), true)
		return
	_house = result.house
	HouseStore.save_house(_house)
	_refresh()
	_set_status("牌室已导入。", false)


func _refresh() -> void:
	_members.get_children().map(func(child): child.queue_free())
	_invite_label.text = "暂无邀请代码"
	if _house.is_empty():
		return
	for member in _house.get("members", []):
		var label := Label.new()
		label.theme_type_variation = &"TableLabel"
		label.text = "%s · %s" % [str(member.get("displayName", "成员")), str(member.get("role", "member"))]
		_members.add_child(label)
	_refresh_buttons()


func _refresh_buttons() -> void:
	_load_button.disabled = not FileAccess.file_exists(HouseStore.DEFAULT_PATH)
	_invite_button.disabled = _house.is_empty() or _account.is_empty()
	_use_button.disabled = _house.is_empty()
	_use_button.text = "退出牌室房间模式" if _using_house else "使用牌室房间模式"


func _set_status(text: String, is_error: bool) -> void:
	_status.text = text
	_status.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"
