extends PanelContainer
## 大厅中的牌室管理面板。第一阶段使用本地牌室文件，牌桌仍复用现有房间流程。

signal scope_changed(enabled: bool, house_id: String)
signal server_request(action: String, body: Dictionary)

const HouseModel = preload("res://scripts/house/house_model.gd")
const HouseStore = preload("res://scripts/house/house_store.gd")
const IdentityStore = preload("res://scripts/house/house_identity_store.gd")
const HouseCrypto = preload("res://scripts/house/house_crypto.gd")

@onready var _account_name_input: LineEdit = %HouseAccountNameInput
@onready var _password_input: LineEdit = %HousePasswordInput
@onready var _password_confirm_input: LineEdit = %HousePasswordConfirmInput
@onready var _status: Label = %HouseStatus
@onready var _members: VBoxContainer = %HouseMembers
@onready var _invite_label: Label = %HouseInviteLabel
@onready var _create_button: Button = %HouseCreateButton
@onready var _connect_button: Button = %HouseConnectButton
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
var _server_host := "127.0.0.1"
var _server_port := 27960
var _server_mode := false
var _pending_password_record: Dictionary = {}
var _pending_house_name := ""
var _pending_house_id := ""
var _server_connected := false


func _ready() -> void:
	_create_button.pressed.connect(_create_or_login)
	_connect_button.pressed.connect(_connect_server)
	_load_button.pressed.connect(_load_house)
	_invite_button.pressed.connect(_create_invite)
	_use_button.pressed.connect(_toggle_use)
	_accept_invite_button.pressed.connect(_accept_invite)
	_import_button.pressed.connect(_open_import_dialog)
	_export_button.pressed.connect(_open_export_dialog)
	visible = false
	_invite_button.visible = false
	_set_account_controls_visible(false)
	var picker := FileDialog.new()
	picker.name = "HouseFilePicker"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.file_selected.connect(_on_file_selected)
	add_child(picker)


func set_display_name(value: String) -> void:
	if _account_name_input.text.strip_edges().is_empty():
		_account_name_input.text = value


func set_server_endpoint(host: String, port: int, force_server: bool = false) -> void:
	_server_host = host if host != "" else "127.0.0.1"
	_server_port = port if port > 0 else 27960
	_server_mode = force_server or _server_host not in ["127.0.0.1", "localhost"]
	%HouseServerHostInput.text = _server_host
	%HouseServerPortInput.value = _server_port


func server_host() -> String:
	return _server_host


func server_port() -> int:
	return _server_port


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
	if not _server_connected and _has_server_bridge():
		_set_status("请先连接牌室服务器。", true)
		return
	var password := _password_input.text
	if password.length() < 8:
		_set_status("密码至少需要 8 个字符。", true)
		return
	var existing := IdentityStore.load_account()
	if existing.is_empty():
		if _password_confirm_input.text != password:
			_set_status("两次输入的密码不一致。", true)
			return
		if _invite_input.text.strip_edges().is_empty():
			_set_status("注册账号需要邀请码。", true)
			return
		var account_name := _account_name_input.text.strip_edges()
		if account_name.is_empty():
			account_name = "牌室成员"
		var created := IdentityStore.create_account(account_name, password)
		if not bool(created.get("ok", false)):
			_set_status("账号创建失败。", true)
			return
		_account = created.account
		_pending_password_record = _account.get("password", {}).duplicate(true)
		if not _has_server_bridge():
			IdentityStore.save_account(_account)
			_refresh_buttons()
			_set_status("账号已创建。请输入服务器邀请码连接牌室。", false)
			return
		_set_status("正在向牌室服务器注册账号……", false)
		server_request.emit("register", {"displayName": account_name, "passwordRecord": _pending_password_record, "inviteCode": _invite_input.text.strip_edges()})
	else:
		var login := IdentityStore.verify_login(existing, password)
		if not bool(login.get("ok", false)):
			_set_status(str(login.get("error", "登录失败。")), true)
			return
		_account = existing
		_pending_password_record = _account.get("password", {}).duplicate(true)
		if not _has_server_bridge():
			_refresh_buttons()
			_set_status("牌室账号登录成功（本地模式）。请读取或导入牌室。", false)
			return
		_request_challenge()


func _connect_server() -> void:
	set_server_endpoint(str(%HouseServerHostInput.text).strip_edges(), int(%HouseServerPortInput.value), true)
	_server_connected = false
	_connect_button.disabled = true
	_set_status("正在连接牌室服务器……", false)
	server_request.emit("info", {})


func _set_account_controls_visible(value: bool) -> void:
	_account_name_input.visible = value
	_password_input.visible = value
	_password_confirm_input.visible = value
	_create_button.visible = value
	_invite_input.visible = value


func _has_server_bridge() -> bool:
	return _server_mode and not get_signal_connection_list(&"server_request").is_empty()


func _create_local_house(account_name: String) -> void:
	IdentityStore.save_account(_account)
	_house = HouseModel.create_house(_pending_house_name, str(_account.accountId), account_name)
	if HouseStore.save_house(_house) != OK:
		_set_status("牌室文件保存失败。", true)
		return
	_set_status("牌室已创建，当前设备已登录。", false)
	_refresh()


func _request_challenge() -> void:
	_set_status("正在连接牌室服务器并验证账号……", false)
	server_request.emit("challenge", {"accountId": str(_account.get("accountId", ""))})


func handle_server_result(action: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		handle_server_error(action, str(result.get("error", "牌室服务器操作失败。")))
		return
	match action:
		"info":
			_server_connected = true
			_connect_button.disabled = false
			_set_account_controls_visible(true)
			_set_status("已连接牌室「%s」，请选择登录或注册。" % str(result.get("name", "默认牌室")), false)
		"register":
			var public_account: Dictionary = result.get("account", {})
			_account["accountId"] = str(public_account.get("accountId", ""))
			_account["deviceId"] = str(result.get("deviceId", ""))
			_account["serverRegistered"] = true
			IdentityStore.save_account(_account)
			_request_challenge()
		"challenge":
			var nonce := str(result.get("nonce", ""))
			var digest := HouseCrypto.decode_hex(str(_pending_password_record.get("digest", "")))
			var proof := HouseCrypto.hmac_sha256(digest, nonce.to_utf8_buffer()).hex_encode()
			server_request.emit("login", {"accountId": str(_account.get("accountId", "")), "nonce": nonce, "proof": proof, "deviceId": str(_account.get("deviceId", ""))})
		"login":
			_account["sessionToken"] = str(result.get("sessionToken", ""))
			_account["deviceId"] = str(result.get("deviceId", _account.get("deviceId", "")))
			IdentityStore.save_account(_account)
			_set_status("已登录服务器牌室。", false)
			if _pending_house_id != "":
				_request_get_house(_pending_house_id)
			elif not _house.is_empty() and str(_house.get("houseId", "")) != "":
				_request_get_house(str(_house.get("houseId", "")))
		"createHouse", "getHouse":
			_house = result.get("house", {})
			HouseStore.save_house(_house)
			_refresh()
			_set_status("已连接服务器牌室「%s」。" % str(_house.get("name", "未命名")), false)
		"createInvite":
			_invite_label.text = "邀请代码：%s" % str(result.get("invite", {}).get("code", ""))
			_set_status("服务器邀请已生成。", false)
		"acceptInvite":
			_house = result.get("house", _house)
			HouseStore.save_house(_house)
			_refresh()
			_set_status("已加入服务器牌室。", false)


func handle_server_error(_action: String, message: String) -> void:
	_set_status(message, true)


func _request_get_house(house_id: String) -> void:
	server_request.emit("getHouse", {"sessionToken": str(_account.get("sessionToken", "")), "houseId": house_id})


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
	if str(_account.get("sessionToken", "")) != "":
		server_request.emit("createInvite", {"sessionToken": str(_account.get("sessionToken", "")), "houseId": current_house_id(), "uses": 1})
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
	if _account.is_empty():
		_set_status("请先注册或登录账号。", true)
		return
	if str(_account.get("sessionToken", "")) != "":
		if _invite_input.text.strip_edges().is_empty():
			_set_status("请输入邀请码。", true)
			return
		server_request.emit("acceptInvite", {"sessionToken": str(_account.get("sessionToken", "")), "code": _invite_input.text.strip_edges()})
		return
	if _house.is_empty():
		_set_status("本地模式需要先读取牌室文件。", true)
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
		_refresh_buttons()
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
	_invite_button.visible = false
	_use_button.disabled = _house.is_empty()
	_connect_button.disabled = false
	_use_button.text = "退出牌室房间模式" if _using_house else "使用牌室房间模式"


func _set_status(text: String, is_error: bool) -> void:
	_status.text = text
	_status.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"
