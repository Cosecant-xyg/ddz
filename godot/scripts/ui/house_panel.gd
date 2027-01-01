extends PanelContainer
## 大厅中的牌室管理面板。第一阶段使用本地牌室文件，牌桌仍复用现有房间流程。

signal scope_changed(enabled: bool, house_id: String)
signal server_request(action: String, body: Dictionary)
signal server_endpoint_changed(host: String, port: int)

const AccountAvatar = preload("res://scripts/house/account_avatar.gd")
const HouseModel = preload("res://scripts/house/house_model.gd")
const HouseStore = preload("res://scripts/house/house_store.gd")
const IdentityStore = preload("res://scripts/house/house_identity_store.gd")
const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const UiTheme = preload("res://scripts/ui/ui_theme.gd")

@onready var _account_name_input: LineEdit = %HouseAccountNameInput
@onready var _password_input: LineEdit = %HousePasswordInput
@onready var _password_confirm_input: LineEdit = %HousePasswordConfirmInput
@onready var _account_heading: Label = %AccountHeading
@onready var _connected_house_label: Label = %ConnectedHouseLabel
@onready var _account_actions: HBoxContainer = %AccountActions
@onready var _status: Label = %HouseStatus
@onready var _members_heading: Label = %MembersHeading
@onready var _members: VBoxContainer = %HouseMembers
@onready var _members_button: Button = %MembersButton
@onready var _invite_label: Label = %HouseInviteLabel
@onready var _create_button: Button = %HouseCreateButton
@onready var _register_button: Button = %HouseRegisterButton
@onready var _logout_button: Button = %HouseLogoutButton
@onready var _connect_button: Button = %HouseConnectButton
@onready var _load_button: Button = %HouseLoadButton
@onready var _invite_button: Button = %HouseInviteButton
@onready var _use_button: Button = %HouseUseButton
@onready var _invite_input: LineEdit = %HouseInviteInput
@onready var _accept_invite_button: Button = %HouseAcceptInviteButton
@onready var _import_button: Button = %HouseImportButton
@onready var _export_button: Button = %HouseExportButton
@onready var _invite_row: HBoxContainer = %InviteRow

@onready var _avatar_actions: HBoxContainer = %AvatarActions
@onready var _avatar_preview: TextureRect = %AccountAvatarPreview
@onready var _avatar_upload: Button = %UploadAvatarButton
@onready var _avatar_clear: Button = %ClearAvatarButton
@onready var _avatar_picker: FileDialog = %AvatarPicker

var _avatar_data := ""
var _avatar_pending := false
var _profile_token := ""
var _profile_host := ""
var _profile_port := 0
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
var _server_house_id := ""
var _server_house_name := ""
var _register_mode := false


func _ready() -> void:
	_avatar_upload.pressed.connect(func() -> void: _avatar_picker.popup_centered_ratio(0.72))
	_avatar_clear.pressed.connect(func() -> void: _send_avatar(""))
	_avatar_picker.file_selected.connect(_upload_avatar)
	_create_button.pressed.connect(_create_or_login)
	_register_button.pressed.connect(_register_account)
	_connect_button.pressed.connect(_connect_server)
	_logout_button.pressed.connect(_logout)
	_load_button.pressed.connect(_load_house)
	_invite_button.pressed.connect(_create_invite)
	_use_button.pressed.connect(_toggle_use)
	_accept_invite_button.pressed.connect(_accept_invite)
	_import_button.pressed.connect(_open_import_dialog)
	_export_button.pressed.connect(_open_export_dialog)
	_members_button.pressed.connect(_show_members_window)
	visible = false
	_invite_button.visible = false
	_set_account_controls_visible(false)
	_set_registration_controls_visible(false)
	var picker := FileDialog.new()
	picker.name = "HouseFilePicker"
	picker.access = FileDialog.ACCESS_FILESYSTEM
	picker.use_native_dialog = true
	picker.file_selected.connect(_on_file_selected)
	add_child(picker)
	_account = IdentityStore.load_account()
	_account_name_input.text = str(_account.get("displayName", ""))
	var saved_host := str(_account.get("serverHost", ""))
	var saved_port := int(_account.get("serverPort", 0))
	if saved_host != "" and saved_port > 0:
		set_server_endpoint(saved_host, saved_port, true)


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


func profile_token_for(host: String, port: int) -> String:
	if host.nocasecmp_to(_profile_host) == 0 and port == _profile_port:
		return _profile_token
	return ""


func has_saved_login() -> bool:
	return not str(_account.get("serverHost", "")).is_empty()


func restore_saved_login() -> void:
	if has_saved_login() and not str(_account.get("sessionToken", "")).is_empty():
		_connect_server()


func open_panel(display_name: String) -> void:
	set_display_name(display_name)
	visible = true
	_refresh_buttons()
	if not _server_connected and not _connect_button.disabled and has_saved_login():
		_connect_server()


func close_panel() -> void:
	visible = false


func is_using_house() -> bool:
	return _using_house and not _house.is_empty()


func current_house_id() -> String:
	return str(_house.get("houseId", ""))


func _create_or_login() -> void:
	if not _server_connected:
		_set_status("请先输入服务器地址并点击“连接牌室服务器”。", true)
		return
	_register_mode = false
	_set_registration_controls_visible(false)
	var account_name := _account_name_input.text.strip_edges()
	var password := _password_input.text
	if account_name.is_empty():
		_set_status("请输入账号名称。", true)
		return
	if password.length() < 8:
		_set_status("密码至少需要 8 个字符。", true)
		return
	var same_endpoint := _server_host.nocasecmp_to(str(_account.get("serverHost", ""))) == 0 \
		and _server_port == int(_account.get("serverPort", 0))
	if not same_endpoint or str(_account.get("displayName", "")) != account_name:
		_account = {"displayName": account_name}
	_pending_password_record.clear()
	_request_challenge()


func _register_account() -> void:
	if not _server_connected:
		_set_status("请先输入服务器地址并点击“连接牌室服务器”。", true)
		return
	if not _register_mode:
		_register_mode = true
		_set_registration_controls_visible(true)
		_set_status("请输入确认密码和服务器发行的邀请码，然后再次点击“注册账号”。", false)
		return
	var account_name := _account_name_input.text.strip_edges()
	var password := _password_input.text
	if account_name.is_empty():
		_set_status("请输入账号名称。", true)
		return
	if password.length() < 8:
		_set_status("密码至少需要 8 个字符。", true)
		return
	if _password_confirm_input.text != password:
		_set_status("两次输入的密码不一致。", true)
		return
	if _invite_input.text.strip_edges().is_empty():
		_set_status("注册账号需要服务器发行的邀请码。", true)
		return
	_reset_profile_session()
	var created := IdentityStore.create_account(account_name, password)
	if not bool(created.get("ok", false)):
		_set_status("账号创建失败。", true)
		return
	_account = created.account
	_account["deviceId"] = str(created.get("deviceId", ""))
	_pending_password_record = _account.get("password", {}).duplicate(true)
	_set_status("正在向牌室服务器注册账号……", false)
	server_request.emit("register", {"displayName": account_name, "passwordRecord": _pending_password_record, "inviteCode": _invite_input.text.strip_edges()})


func _connect_server() -> void:
	var host := str(%HouseServerHostInput.text).strip_edges()
	var port := int(%HouseServerPortInput.value)
	set_server_endpoint(host, port, true)
	_reset_profile_session()
	_server_connected = false
	_set_account_controls_visible(false)
	_set_endpoint_editable(false)
	_connected_house_label.hide()
	_set_status("正在连接牌室服务器……", false)
	server_request.emit("info", {})


func _set_endpoint_editable(enabled: bool) -> void:
	%HouseServerHostInput.editable = enabled
	%HouseServerPortInput.editable = enabled
	_connect_button.disabled = not enabled


func _logout() -> void:
	var token := _profile_token
	_account = {"serverHost": _server_host, "serverPort": _server_port}
	var saved := IdentityStore.save_account(_account)
	_pending_password_record.clear()
	_account_name_input.clear()
	_password_input.clear()
	_password_confirm_input.clear()
	_register_mode = false
	_reset_profile_session()
	_set_account_controls_visible(_server_connected)
	_set_endpoint_editable(true)
	_set_status("已登出，可切换账号或服务器。" if saved == OK else "已退出当前登录，但无法清除本机保存的登录状态。", saved != OK)
	if not token.is_empty():
		server_request.emit("logout", {"sessionToken": token})


func _set_account_controls_visible(value: bool) -> void:
	_account_heading.visible = value
	_account_name_input.visible = value
	_password_input.visible = value
	_account_actions.visible = value
	_set_registration_controls_visible(value and _register_mode)


func _set_registration_controls_visible(value: bool) -> void:
	_password_confirm_input.visible = value
	_invite_row.visible = value
	_invite_input.visible = value
	_accept_invite_button.visible = false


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
	_reset_profile_session()
	_set_status("正在连接牌室服务器并验证账号……", false)
	var known_id := str(_account.get("accountId", "")) if bool(_account.get("serverRegistered", false)) else ""
	server_request.emit("challenge", {"accountId": known_id, "displayName": str(_account.get("displayName", ""))})


func handle_server_result(action: String, result: Dictionary) -> void:
	if not bool(result.get("ok", false)):
		handle_server_error(action, str(result.get("error", "牌室服务器操作失败。")))
		return
	match action:
		"info":
			_server_connected = true
			server_endpoint_changed.emit(_server_host, _server_port)
			_server_house_id = str(result.get("houseId", ""))
			_server_house_name = str(result.get("name", "默认牌室"))
			_connect_button.disabled = false
			_connected_house_label.text = "已连接牌室：%s" % _server_house_name
			_connected_house_label.visible = true
			_set_account_controls_visible(true)
			var token := str(_account.get("sessionToken", ""))
			if not token.is_empty() and _server_host.nocasecmp_to(str(_account.get("serverHost", ""))) == 0 \
					and _server_port == int(_account.get("serverPort", 0)):
				_set_account_controls_visible(false)
				_set_endpoint_editable(false)
				server_request.emit("resume", {"sessionToken": token})
			else:
				_set_endpoint_editable(true)
				_set_status("已连接牌室「%s」，请选择登录或注册。" % _server_house_name, false)
		"register":
			var public_account: Dictionary = result.get("account", {})
			_account["accountId"] = str(public_account.get("accountId", ""))
			_account["deviceId"] = str(result.get("deviceId", ""))
			_account["serverRegistered"] = true
			_request_challenge()
		"challenge":
			if str(result.get("accountId", "")) != "":
				_account["accountId"] = str(result.get("accountId", ""))
			var nonce := str(result.get("nonce", ""))
			var salt := HouseCrypto.decode_hex(str(result.get("salt", "")))
			var password := _password_input.text
			if not salt.is_empty() and not password.is_empty():
				_pending_password_record = HouseCrypto.password_record(password, salt)
			elif _pending_password_record.is_empty() and bool(IdentityStore.verify_login(_account, password).get("ok", false)):
				_pending_password_record = _account.get("password", {}).duplicate(true)
			var digest := HouseCrypto.decode_hex(str(_pending_password_record.get("digest", "")))
			if digest.is_empty():
				handle_server_error("login", "无法验证账号，请检查密码或更新牌室服务器。")
				return
			var proof := HouseCrypto.hmac_sha256(digest, nonce.to_utf8_buffer()).hex_encode()
			server_request.emit("login", {"accountId": str(_account.get("accountId", "")), "nonce": nonce, "proof": proof, "deviceId": str(_account.get("deviceId", ""))})
		"logout":
			pass
		"login", "resume":
			_profile_token = str(result.get("sessionToken", ""))
			_profile_host = _server_host
			_profile_port = _server_port
			_avatar_data = str(result.get("account", {}).get("avatar", ""))
			_refresh_avatar_controls()
			_set_account_controls_visible(false)
			_set_endpoint_editable(false)
			_logout_button.show()
			_password_input.clear()
			_pending_password_record.clear()
			var account_info: Dictionary = result.get("account", {})
			_account["displayName"] = str(account_info.get("displayName", _account.get("displayName", "")))
			_account["accountId"] = str(account_info.get("accountId", _account.get("accountId", "")))
			_account_name_input.text = _account["displayName"]
			_account["sessionToken"] = _profile_token
			_account["serverRegistered"] = true
			_account.erase("password")
			_account["deviceId"] = str(result.get("deviceId", _account.get("deviceId", "")))
			_account["serverHost"] = _server_host
			_account["serverPort"] = _server_port
			var save_error := IdentityStore.save_account(_account)
			_set_status("已登录：%s" % str(_account.get("displayName", "")) if save_error == OK else "已登录，但无法保存下次登录状态。", save_error != OK)
			if _server_house_id != "":
				_request_get_house(_server_house_id)
		"setAvatar":
			_avatar_pending = false
			_avatar_data = str(result.get("avatar", ""))
			_refresh_avatar_controls()
			_set_status("已恢复默认头像。" if _avatar_data.is_empty() else "头像已保存。", false)
		"createHouse", "getHouse":
			if _profile_token.is_empty():
				return
			var server_house: Dictionary = result.get("house", {})
			if server_house.is_empty():
				_set_status("账号已登录，但尚未加入牌室「%s」。请使用服务器发行的邀请码注册或加入。" % _server_house_name, true)
				return
			_house = server_house
			_house["name"] = _server_house_name if _server_house_name != "" else str(_house.get("name", "未命名"))
			HouseStore.save_house(_house)
			_refresh()
			_set_status("已登录：%s" % str(_account.get("displayName", "")), false)
		"createInvite":
			_invite_label.text = "邀请代码：%s" % str(result.get("invite", {}).get("code", ""))
			_set_status("服务器邀请已生成。", false)
		"acceptInvite":
			_house = result.get("house", _house)
			HouseStore.save_house(_house)
			_refresh()
			_set_status("已加入服务器牌室。", false)


func handle_server_error(action: String, message: String) -> void:
	if action == "logout":
		if _profile_token.is_empty():
			_set_status("已在本机登出。%s" % message, true)
		return
	if action == "resume":
		_account.erase("sessionToken")
		IdentityStore.save_account(_account)
		_set_endpoint_editable(true)
		_set_account_controls_visible(true)
		_set_status("无法恢复登录，请重新登录。", true)
		return
	if action in ["login", "challenge", "register", "getHouse", "acceptInvite"]:
		_set_endpoint_editable(_profile_token.is_empty())
		_set_account_controls_visible(_profile_token.is_empty() and _server_connected)
		_set_status(message, true)
		return
	if action == "setAvatar":
		_avatar_pending = false
		_refresh_avatar_controls()
		_set_status(message, true)
		return
	_server_connected = false
	_reset_profile_session()
	_set_endpoint_editable(true)
	_connected_house_label.hide()
	_set_account_controls_visible(false)
	_set_status(message, true)


func _reset_profile_session() -> void:
	_profile_token = ""
	_logout_button.hide()
	if _using_house:
		_using_house = false
		scope_changed.emit(false, "")
	_house.clear()
	_refresh()
	_avatar_data = ""
	_avatar_pending = false
	_refresh_avatar_controls()


func _refresh_avatar_controls() -> void:
	_avatar_actions.visible = not _profile_token.is_empty()
	_avatar_preview.texture = AccountAvatar.texture(_avatar_data)
	_avatar_preview.visible = _avatar_preview.texture != null
	_avatar_upload.disabled = _avatar_pending
	_avatar_clear.disabled = _avatar_pending or _avatar_data.is_empty()


func _upload_avatar(path: String) -> void:
	var avatar := AccountAvatar.from_file(path)
	if avatar.is_empty():
		_set_status("无法读取图片。请选择不超过 8 MB、边长不超过 4096 像素的 PNG、JPEG 或 WebP。", true)
		return
	_send_avatar(avatar)


func _send_avatar(avatar: String) -> void:
	var token := profile_token_for(_server_host, _server_port)
	if token.is_empty() or _avatar_pending:
		return
	_avatar_pending = true
	_refresh_avatar_controls()
	_set_status("正在保存头像……", false)
	server_request.emit("setAvatar", {"sessionToken": token, "avatar": avatar})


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
	_members_heading.visible = not _house.is_empty()
	_members_button.visible = not _house.is_empty()
	_members.visible = false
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


func _show_members_window() -> void:
	if _house.is_empty():
		return
	var popup := PopupPanel.new()
	popup.name = "HouseMembersPopup"
	var viewport_size := get_viewport_rect().size
	var popup_size := Vector2(minf(viewport_size.x * 0.72, 760.0), minf(viewport_size.y * 0.76, 560.0))
	popup.size = popup_size
	popup.custom_minimum_size = popup_size
	popup.theme = UiTheme.make_theme()
	popup.add_theme_stylebox_override("panel", popup.theme.get_stylebox("panel", "TableModalPanel"))
	var margin := MarginContainer.new()
	margin.add_theme_constant_override("margin_left", 18)
	margin.add_theme_constant_override("margin_top", 16)
	margin.add_theme_constant_override("margin_right", 18)
	margin.add_theme_constant_override("margin_bottom", 16)
	popup.add_child(margin)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	margin.add_child(box)
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	box.add_child(header)
	var heading := UiTheme.make_label("♙  %s · %d 名成员" % [str(_house.get("name", "牌室")), _house.get("members", []).size()], 16, UiTheme.TABLE_TEXT)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(heading)
	var close_button := UiTheme.make_table_button("×", "text")
	close_button.tooltip_text = "关闭成员列表"
	close_button.pressed.connect(popup.hide)
	header.add_child(close_button)
	box.add_child(HSeparator.new())
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	box.add_child(scroll)
	var member_box := VBoxContainer.new()
	member_box.add_theme_constant_override("separation", 6)
	scroll.add_child(member_box)
	for member in _house.get("members", []):
		var label := UiTheme.make_label("♟  %s · %s" % [str(member.get("displayName", "成员")), str(member.get("role", "member"))], 14, UiTheme.TABLE_TEXT)
		member_box.add_child(label)
	add_child(popup)
	popup.popup_centered()


func _refresh_buttons() -> void:
	_load_button.disabled = not FileAccess.file_exists(HouseStore.DEFAULT_PATH)
	_invite_button.disabled = _house.is_empty() or _account.is_empty()
	_invite_button.visible = false
	_use_button.disabled = _house.is_empty()
	_register_button.disabled = not _server_connected
	_create_button.disabled = not _server_connected
	_use_button.text = "退出牌室房间模式" if _using_house else "使用牌室房间模式"


func _set_status(text: String, is_error: bool) -> void:
	_status.text = text
	_status.theme_type_variation = &"TableAccentTag" if is_error else &"TableTag"
