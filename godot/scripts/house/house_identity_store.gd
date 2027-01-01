extends RefCounted
## 牌室账号和设备身份的本地存储。密码从不写入文件，设备会生成独立身份。

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const CONFIG_PATH := "user://mfl_house_identity.cfg"


static func create_account(display_name: String, password: String) -> Dictionary:
	var account_id := HouseCrypto.random_id("acct")
	var device_id := HouseCrypto.random_id("device")
	var record := {
		"schemaVersion": 1,
		"accountId": account_id,
		"displayName": display_name.strip_edges().substr(0, 40),
		"password": HouseCrypto.password_record(password),
		"devices": [{"deviceId": device_id, "createdAt": Time.get_unix_time_from_system(), "revoked": false}],
	}
	return {"ok": true, "account": record, "deviceId": device_id}


static func save_account(account: Dictionary, path: String = CONFIG_PATH) -> Error:
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(account))
	file.close()
	FileAccess.set_unix_permissions(temporary, 384) # 0600
	return DirAccess.rename_absolute(temporary, path)


static func save_server_endpoint(account: Dictionary, host: String, port: int, path: String = CONFIG_PATH) -> Error:
	var copy := account.duplicate(true)
	copy["serverHost"] = host.strip_edges()
	copy["serverPort"] = port
	return save_account(copy, path)


static func load_account(path: String = CONFIG_PATH) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func verify_login(account: Dictionary, password: String, device_id: String = "") -> Dictionary:
	if account.is_empty() or not HouseCrypto.verify_password(password, account.get("password", {})):
		return {"ok": false, "error": "账号或密码错误。"}
	if device_id != "":
		for device in account.get("devices", []):
			if str(device.get("deviceId", "")) == device_id:
				if bool(device.get("revoked", false)):
					return {"ok": false, "error": "此设备已被撤销。"}
				return {"ok": true, "accountId": account.get("accountId", ""), "deviceId": device_id}
	return {"ok": true, "accountId": account.get("accountId", ""), "deviceId": ""}


static func revoke_device(account: Dictionary, device_id: String) -> bool:
	for device in account.get("devices", []):
		if str(device.get("deviceId", "")) == device_id:
			device["revoked"] = true
			return true
	return false
