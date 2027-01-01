extends RefCounted
## 牌室服务器持久化层。
## 采用版本化 JSON 快照和追加式事件记录，后续可以替换为 PostgreSQL 而不改上层服务接口。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const AccountAvatar = preload("res://scripts/house/account_avatar.gd")
const HouseModel = preload("res://scripts/house/house_model.gd")
const HouseAudit = preload("res://scripts/server/house_audit.gd")

const SCHEMA_VERSION := 1
const DEFAULT_PATH := "user://mfl_house_server.json"
const DEFAULT_SERVER_HOUSE_NAME := "默认牌室"

var path := DEFAULT_PATH
var state: Dictionary = {}
var loaded := false
var auth_challenges: Dictionary = {}
var state_file_stamp := ""
var storage_load_error := ""


func configure(storage_path: String = DEFAULT_PATH) -> void:
	path = storage_path
	load_state()
	if (not state.get("serverHouseId", false) or not state.get("houses", {}).has(str(state.get("serverHouseId", "")))) and not state.get("houses", {}).is_empty():
		_ensure_server_house_reference()
		save()


func load_state() -> Dictionary:
	if not FileAccess.file_exists(path):
		state = _empty_state()
		state_file_stamp = ""
		storage_load_error = ""
		loaded = true
		return state
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		state = _empty_state()
		state_file_stamp = ""
		storage_load_error = "无法打开牌室数据文件。"
		loaded = true
		return state
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if parsed is Dictionary:
		state = parsed
		storage_load_error = ""
	else:
		state = _empty_state()
		storage_load_error = "牌室数据不是有效的 JSON 对象。"
	_migrate()
	_ensure_server_house_reference()
	state_file_stamp = _file_stamp()
	loaded = true
	return state


func refresh_external_state() -> void:
	## 管理员工具会原子替换 JSON 快照。服务进程在请求边界重载外部更新，
	## 这样新发行的邀请码无需重启服务就能生效。
	if not loaded:
		load_state()
		return
	if not FileAccess.file_exists(path):
		return
	var current_stamp := _file_stamp()
	if current_stamp != "" and current_stamp != state_file_stamp:
		load_state()


func save() -> Error:
	if not loaded:
		load_state()
	state["updatedAt"] = Time.get_unix_time_from_system()
	var target := ProjectSettings.globalize_path(path)
	var temporary := target + ".tmp"
	var parent := target.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		var mkdir_error := DirAccess.make_dir_recursive_absolute(parent)
		if mkdir_error != OK:
			return mkdir_error
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(state, "\t"))
	file.close()
	# 牌室数据包含密码派生记录和会话令牌，原子替换后仍保持仅服务用户可读。
	FileAccess.set_unix_permissions(temporary, 384) # 0600
	var result := DirAccess.rename_absolute(temporary, target)
	if result == OK:
		state_file_stamp = _file_stamp()
	return result


func register_account(display_name: String, password: String, public_key: String = "") -> Dictionary:
	refresh_external_state()
	if storage_load_error != "":
		return _error(storage_load_error + " 为避免覆盖原数据，已拒绝注册。")
	if password.length() < 8:
		return _error("密码至少需要 8 个字符。")
	var account_id := HouseCrypto.random_id("acct")
	var device_id := HouseCrypto.random_id("device")
	var account := {
		"accountId": account_id,
		"displayName": display_name.strip_edges().substr(0, 40),
		"password": HouseCrypto.password_record(password),
		"createdAt": Time.get_unix_time_from_system(),
		"revoked": false,
		"devices": [{"deviceId": device_id, "publicKey": public_key, "createdAt": Time.get_unix_time_from_system(), "revoked": false}],
	}
	state["accounts"][account_id] = account
	if state.get("houses", {}).is_empty():
		var server_house := HouseModel.create_house(DEFAULT_SERVER_HOUSE_NAME, account_id, str(account.displayName))
		state["houses"][server_house.houseId] = server_house
		state["serverHouseId"] = server_house.houseId
	_append_event("accountCreated", account_id, {"displayName": account.displayName})
	var error := save()
	if error != OK:
		state["accounts"].erase(account_id)
		return _error("账号保存失败。")
	return {"ok": true, "account": _public_account(account), "deviceId": device_id}


func register_account_record(display_name: String, password_record: Dictionary, public_key: String = "", invite_code: String = "") -> Dictionary:
	refresh_external_state()
	if storage_load_error != "":
		return _error(storage_load_error + " 为避免覆盖原数据，已拒绝注册。")
	if not state.get("houses", {}).is_empty() and str(state.get("serverHouseId", "")) == "":
		_ensure_server_house_reference()
	if invite_code.strip_edges() != "" and state.get("houses", {}).is_empty():
		return _error("服务器牌室尚未初始化，无法使用邀请码注册。")
	if state.get("houses", {}).is_empty() and FileAccess.file_exists(path):
		return _error("服务器牌室数据为空或尚未初始化，已拒绝创建默认牌室。")
	if str(password_record.get("algorithm", "")) != "pbkdf2-hmac-sha256" or str(password_record.get("digest", "")).length() != 64:
		return _error("密码派生记录无效。")
	var account_id := HouseCrypto.random_id("acct")
	var device_id := HouseCrypto.random_id("device")
	var account := {
		"accountId": account_id,
		"displayName": display_name.strip_edges().substr(0, 40),
		"password": password_record.duplicate(true),
		"createdAt": Time.get_unix_time_from_system(),
		"revoked": false,
		"devices": [{"deviceId": device_id, "publicKey": public_key, "createdAt": Time.get_unix_time_from_system(), "revoked": false}],
	}
	state["accounts"][account_id] = account
	var created_house_id := ""
	if state.get("houses", {}).is_empty():
		var server_house := HouseModel.create_house(DEFAULT_SERVER_HOUSE_NAME, account_id, str(account.displayName))
		state["houses"][server_house.houseId] = server_house
		state["serverHouseId"] = server_house.houseId
		created_house_id = str(server_house.houseId)
	_append_event("accountCreated", account_id, {"displayName": account.displayName})
	var error := save()
	if error != OK:
		state["accounts"].erase(account_id)
		return _error("账号保存失败。")
	if invite_code != "":
		var joined := accept_invite(invite_code, account_id)
		if not bool(joined.get("ok", false)):
			state["accounts"].erase(account_id)
			if created_house_id != "":
				state["houses"].erase(created_house_id)
				state["serverHouseId"] = ""
			save()
			return _error(str(joined.get("error", "邀请码无效。")))
	return {"ok": true, "account": _public_account(account), "deviceId": device_id}


func server_info() -> Dictionary:
	refresh_external_state()
	_ensure_server_house_reference()
	var house_id := str(state.get("serverHouseId", ""))
	var house: Dictionary = state.get("houses", {}).get(house_id, {})
	if house.is_empty():
		for fallback_id in state.get("houses", {}):
			house_id = str(fallback_id)
			house = state.houses[fallback_id]
			break
	return {"ok": true, "houseId": house_id, "name": str(house.get("name", DEFAULT_SERVER_HOUSE_NAME))}


func issue_auth_challenge(account_id: String, display_name: String = "") -> Dictionary:
	refresh_external_state()
	var selected_id := account_id
	if not state.get("accounts", {}).has(selected_id):
		selected_id = _find_account_id_by_name(display_name)
	if selected_id == "" or bool(state.accounts[selected_id].get("revoked", false)):
		return _error("账号不存在。")
	var nonce := HouseCrypto.random_id("nonce", 24)
	auth_challenges[nonce] = {"accountId": selected_id, "expiresAt": Time.get_unix_time_from_system() + 60}
	return {"ok": true, "nonce": nonce, "accountId": selected_id,
		"salt": str(state.accounts[selected_id].get("password", {}).get("salt", ""))}


func login_proof(account_id: String, nonce: String, proof: String, device_id: String = "", public_key: String = "") -> Dictionary:
	refresh_external_state()
	var challenge: Dictionary = auth_challenges.get(nonce, {})
	if challenge.is_empty() or str(challenge.get("accountId", "")) != account_id:
		return _error("登录挑战无效。")
	auth_challenges.erase(nonce)
	if int(challenge.get("expiresAt", 0)) < Time.get_unix_time_from_system():
		return _error("登录挑战已过期。")
	var account: Dictionary = state.get("accounts", {}).get(account_id, {})
	if account.is_empty() or bool(account.get("revoked", false)):
		return _error("账号不存在或已撤销。")
	var digest := HouseCrypto.decode_hex(str(account.get("password", {}).get("digest", "")))
	var expected := HouseCrypto.hmac_sha256(digest, nonce.to_utf8_buffer()).hex_encode()
	if expected != proof.to_lower():
		return _error("账号或密码错误。")
	return _finish_login(account, device_id, public_key)


func login(account_id: String, password: String, device_id: String = "", public_key: String = "") -> Dictionary:
	refresh_external_state()
	var account: Dictionary = state.get("accounts", {}).get(account_id, {})
	if account.is_empty() or bool(account.get("revoked", false)):
		return _error("账号或密码错误。")
	if not HouseCrypto.verify_password(password, account.get("password", {})):
		return _error("账号或密码错误。")
	return _finish_login(account, device_id, public_key)


func _finish_login(account: Dictionary, device_id: String, public_key: String) -> Dictionary:
	var account_id := str(account.get("accountId", ""))
	var selected_device := device_id
	if selected_device == "":
		selected_device = HouseCrypto.random_id("device")
		account["devices"].append({"deviceId": selected_device, "publicKey": public_key, "createdAt": Time.get_unix_time_from_system(), "revoked": false})
	else:
		var found := false
		for device in account.get("devices", []):
			if str(device.get("deviceId", "")) == selected_device:
				found = true
				if bool(device.get("revoked", false)):
					return _error("此设备已被撤销。")
				break
		if not found:
			return _error("设备未登记。")
	state["accounts"][account_id] = account
	var token := HouseCrypto.random_id("session", 24)
	state["sessions"][token] = {"accountId": account_id, "deviceId": selected_device, "createdAt": Time.get_unix_time_from_system()}
	save()
	return {"ok": true, "sessionToken": token, "account": _public_account(account), "deviceId": selected_device}


func validate_session(token: String) -> Dictionary:
	refresh_external_state()
	var session: Dictionary = state.get("sessions", {}).get(token, {})
	if session.is_empty():
		return {}
	var account: Dictionary = state.get("accounts", {}).get(str(session.get("accountId", "")), {})
	if account.is_empty() or bool(account.get("revoked", false)):
		return {}
	for device in account.get("devices", []):
		if device.get("deviceId") == session.deviceId and not bool(device.get("revoked", false)):
			return {"accountId": session.accountId, "deviceId": session.deviceId, "account": account}
	return {}


func resume_session(token: String) -> Dictionary:
	var session := validate_session(token)
	if session.is_empty():
		return _error("登录状态已失效，请重新登录。")
	return {"ok": true, "sessionToken": token, "account": _public_account(session.account),
		"deviceId": session.deviceId}


func logout_session(token: String) -> Dictionary:
	if not state["sessions"].has(token):
		return {"ok": true}
	var previous: Dictionary = state["sessions"][token]
	state["sessions"].erase(token)
	if save() != OK:
		state["sessions"][token] = previous
		return _error("服务器暂时无法注销会话。")
	return {"ok": true}


func set_account_avatar(token: String, avatar: String) -> Dictionary:
	var session := validate_session(token)
	if session.is_empty():
		return _error("请重新登录牌室后上传头像。")
	if storage_load_error != "":
		return _error(storage_load_error)
	if not avatar.is_empty() and AccountAvatar.pixels(avatar).is_empty():
		return _error("头像数据无效。")
	var account: Dictionary = session["account"]
	var previous := str(account.get("avatar", ""))
	if previous == avatar:
		return {"ok": true, "avatar": avatar}
	if avatar.is_empty():
		account.erase("avatar")
	else:
		account["avatar"] = avatar
	if save() != OK:
		if previous.is_empty():
			account.erase("avatar")
		else:
			account["avatar"] = previous
		return _error("服务器暂时无法保存头像。")
	return {"ok": true, "avatar": avatar}


func revoke_device(account_id: String, device_id: String) -> bool:
	var account: Dictionary = state.get("accounts", {}).get(account_id, {})
	for device in account.get("devices", []):
		if str(device.get("deviceId", "")) == device_id:
			device["revoked"] = true
			_append_event("deviceRevoked", account_id, {"deviceId": device_id})
			save()
			return true
	return false


func create_house(account_id: String, name: String) -> Dictionary:
	return _error("服务器本身就是固定牌室，客户端不能创建新的服务器牌室。")


func get_house(house_id: String, account_id: String = "") -> Dictionary:
	refresh_external_state()
	_ensure_server_house_reference()
	var selected_id := house_id if house_id != "" else str(state.get("serverHouseId", ""))
	if selected_id == "" and not state.get("houses", {}).is_empty():
		for fallback_id in state.get("houses", {}):
			selected_id = str(fallback_id)
			break
	var house: Dictionary = state.get("houses", {}).get(selected_id, {})
	if house.is_empty():
		return {}
	if account_id != "" and HouseModel.member(house, account_id) == null:
		return {}
	return house.duplicate(true)


func create_invite(house_id: String, account_id: String, uses: int = 1, expires_at: int = 0) -> Dictionary:
	return _error("邀请码只能由服务器管理员发行。")


func accept_invite(code: String, account_id: String) -> Dictionary:
	refresh_external_state()
	var house_id := str(state.get("serverHouseId", ""))
	var house: Dictionary = state.get("houses", {}).get(house_id, {})
	var account: Dictionary = state.get("accounts", {}).get(account_id, {})
	if account.is_empty():
		return _error("账号不存在。")
	var result := HouseModel.accept_invite(house, code, account_id, str(account.get("displayName", "成员")))
	if bool(result.get("ok", false)):
		state["houses"][house_id] = house
		_append_event("memberJoined", account_id, {"houseId": house_id})
		save()
		result["house"] = house.duplicate(true)
		return result
	return _error("邀请无效。")


func _ensure_server_house_reference() -> void:
	if str(state.get("serverHouseId", "")) != "" and state.get("houses", {}).has(str(state.serverHouseId)):
		return
	for house_id in state.get("houses", {}):
		state["serverHouseId"] = str(house_id)
		return
	state["serverHouseId"] = ""


func _find_account_id_by_name(display_name: String) -> String:
	var wanted := display_name.strip_edges()
	if wanted == "":
		return ""
	for account_id in state.get("accounts", {}):
		var account: Dictionary = state.accounts[account_id]
		if not bool(account.get("revoked", false)) and str(account.get("displayName", "")) == wanted:
			return str(account_id)
	return ""


func append_match(house_id: String, record: Dictionary, actor_id: String) -> Dictionary:
	var house: Dictionary = state.get("houses", {}).get(house_id, {})
	if house.is_empty() or not HouseModel.is_owner(house, actor_id):
		return _error("没有牌室写入权限。")
	var report := HouseAudit.verify_record(record)
	record["auditStatus"] = report.status
	record["auditReport"] = report
	record["receivedAt"] = Time.get_unix_time_from_system()
	state["matches"][str(record.get("matchId", HouseCrypto.random_id("match")))] = record
	_append_event("matchReceived", actor_id, {"houseId": house_id, "matchId": record.get("matchId", ""), "auditStatus": report.status})
	save()
	return {"ok": true, "report": report, "match": record.duplicate(true)}


func queue_compute_task(task: Dictionary) -> Dictionary:
	var copy := task.duplicate(true)
	copy["taskId"] = str(copy.get("taskId", HouseCrypto.random_id("task")))
	copy["status"] = "queued"
	copy["createdAt"] = Time.get_unix_time_from_system()
	copy["leaseUntil"] = 0
	state["computeTasks"][copy.taskId] = copy
	save()
	return copy


func append_ledger_entry(entry: Dictionary) -> Dictionary:
	var copy := entry.duplicate(true)
	copy["entryId"] = str(copy.get("entryId", HouseCrypto.random_id("ledger")))
	copy["createdAt"] = Time.get_unix_time_from_system()
	copy["status"] = "recorded"
	state["ledgerEntries"].append(copy)
	_append_event("ledgerEntryRecorded", str(copy.get("actorId", "system")), {"entryId": copy.entryId, "kind": copy.get("kind", "")})
	save()
	return copy


func claim_compute_task(node_id: String, now: int = -1) -> Dictionary:
	var current: int = int(Time.get_unix_time_from_system()) if now < 0 else now
	for task_id in state.get("computeTasks", {}):
		var task: Dictionary = state.computeTasks[task_id]
		var status := str(task.get("status", ""))
		if status == "queued" or (status == "leased" and int(task.get("leaseUntil", 0)) <= current):
			task["status"] = "leased"
			task["nodeId"] = node_id
			task["leaseUntil"] = current + 15000
			save()
			return task.duplicate(true)
	return {}


func complete_compute_task(task_id: String, node_id: String, result: Dictionary) -> Dictionary:
	var task: Dictionary = state.get("computeTasks", {}).get(task_id, {})
	if task.is_empty() or str(task.get("nodeId", "")) != node_id:
		return _error("计算任务不存在或租约无效。")
	task["status"] = "completed"
	task["result"] = result.duplicate(true)
	task["completedAt"] = Time.get_unix_time_from_system()
	save()
	return {"ok": true, "task": task.duplicate(true)}


func create_backup(path: String) -> Error:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(state, "\t"))
	file.close()
	return OK


func _append_event(event_type: String, actor_id: String, payload: Dictionary) -> void:
	var previous := str(state.get("eventRoot", ""))
	var event := {
		"sequence": state["events"].size() + 1,
		"type": event_type,
		"actorId": actor_id,
		"payload": payload,
		"previousHash": previous,
		"createdAt": Time.get_unix_time_from_system(),
	}
	event["hash"] = HouseCrypto.canonical_digest(event)
	state["events"].append(event)
	state["eventRoot"] = event.hash


func _migrate() -> void:
	var defaults := _empty_state()
	for key in defaults:
		if not state.has(key):
			state[key] = defaults[key]
	state["schemaVersion"] = SCHEMA_VERSION


func _empty_state() -> Dictionary:
	return {
		"schemaVersion": SCHEMA_VERSION,
		"createdAt": Time.get_unix_time_from_system(),
		"updatedAt": Time.get_unix_time_from_system(),
		"eventRoot": "",
		"serverHouseId": "",
		"accounts": {},
		"sessions": {},
		"houses": {},
		"matches": {},
		"events": [],
		"computeTasks": {},
		"ledgerEntries": [],
		"auditLogs": [],
	}


func _public_account(account: Dictionary) -> Dictionary:
	return {
		"accountId": account.get("accountId", ""),
		"displayName": account.get("displayName", ""),
		"createdAt": account.get("createdAt", 0),
		"revoked": account.get("revoked", false),
		"devices": account.get("devices", []).duplicate(true),
		"avatar": str(account.get("avatar", "")),
	}


func _error(message: String) -> Dictionary:
	return {"ok": false, "error": message}


func _file_stamp() -> String:
	if not FileAccess.file_exists(path):
		return ""
	return FileAccess.get_sha256(path)
