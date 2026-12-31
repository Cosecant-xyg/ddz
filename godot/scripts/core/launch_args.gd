extends RefCounted
## 解析启动脚本传入的命令行参数（`--` 之后的用户参数），转成大厅提交用的数据。
##
## 支持：--host[=端口]、--join=地址[:端口]、--port=端口、--room=房间码、
## --name=昵称、--mode=模式、--account=本机多开身份、--server[=端口]、--test、--debug。
## 后出现的同名参数覆盖先出现的；--server 与 --host/--join 互斥。

const Modes = preload("res://scripts/core/modes.gd")

const DEFAULT_PORT := 27960
const DEFAULT_HOST := "127.0.0.1"


static func parse(args: PackedStringArray) -> Dictionary:
	var result := {
		"auto": false,
		"host_local": false,
		"host": DEFAULT_HOST,
		"port": DEFAULT_PORT,
		"roomCode": "",
		"name": "",
		"mode": "",
		"testMode": false,
		"debug": false,
		"account": "",
		"server": false,
		"watch": false,
		"computeMode": "server",
		"serverData": "",
		"error": "",
	}
	var explicit_port := 0
	var join_port := 0
	var wants_room := false
	for raw in args:
		var token := str(raw).strip_edges()
		if not token.begins_with("--"):
			continue
		var key := token.trim_prefix("--")
		var value := ""
		var split := key.find("=")
		if split >= 0:
			value = key.substr(split + 1).strip_edges()
			key = key.substr(0, split)
		match key:
			"host":
				var port := _port_value(value)
				if value != "" and port == 0:
					return _fail(result, "--host 的端口无效：%s" % value)
				result["host_local"] = true
				result["host"] = DEFAULT_HOST
				wants_room = true
				if port > 0:
					explicit_port = port
			"join":
				if value == "":
					return _fail(result, "--join 需要地址，例如 --join=192.168.1.5:27960")
				var parts: Array = _split_host_port(value)
				if str(parts[0]) == "":
					return _fail(result, "--join 的地址无效：%s" % value)
				result["host_local"] = false
				result["host"] = str(parts[0])
				wants_room = true
				if int(parts[1]) > 0:
					join_port = int(parts[1])
			"port":
				explicit_port = _port_value(value)
				if explicit_port == 0:
					return _fail(result, "--port 的端口无效：%s" % value)
			"room":
				result["roomCode"] = _normalize_room_code(value)
			"account":
				result["account"] = _sanitize_account(value)
			"name":
				result["name"] = value.substr(0, 16)
			"mode":
				result["mode"] = value.to_lower()
			"test":
				result["testMode"] = _flag_value(value, true)
			"debug":
				result["debug"] = _flag_value(value, true)
			"watch":
				result["watch"] = _flag_value(value, true)
			"server":
				result["server"] = true
				if value != "":
					var server_port := _port_value(value)
					if server_port == 0:
						return _fail(result, "--server 的端口无效：%s" % value)
					explicit_port = server_port
			"compute":
				var compute_mode := value.to_lower()
				if compute_mode not in ["server", "assisted"]:
					return _fail(result, "--compute 只支持 server 或 assisted")
				result["computeMode"] = compute_mode
			"data":
				result["serverData"] = value.strip_edges()
			_:
				return _fail(result, "未识别的参数：--%s" % key)
	if result["error"] != "":
		return result
	if bool(result["watch"]):
		if bool(result["server"]):
			return _fail(result, "--watch 不能和 --server 同时使用")
		if bool(result["host_local"]):
			return _fail(result, "--watch 不能和 --host 同时使用")
		if not wants_room:
			return _fail(result, "--watch 需要搭配 --join 使用")
	if bool(result["server"]):
		if wants_room:
			return _fail(result, "--server 不能和 --host/--join 同时使用")
		if explicit_port > 0:
			result["port"] = explicit_port
		return result
	if not wants_room:
		if explicit_port > 0:
			result["port"] = explicit_port
		return result
	if explicit_port > 0:
		result["port"] = explicit_port
	elif join_port > 0:
		result["port"] = join_port
	var mode := str(result["mode"])
	if mode == "":
		mode = "classic3"
	var public_modes := Modes.public_mode_ids()
	if not public_modes.has(mode):
		return _fail(result, "未知游戏模式：%s（可选 %s）" % [mode, ", ".join(public_modes)])
	result["mode"] = mode
	result["auto"] = true
	if bool(result["watch"]):
		result["host_local"] = false
	return result


static func _sanitize_account(text: String) -> String:
	var cleaned := ""
	for index in text.strip_edges().length():
		var code := text.strip_edges().unicode_at(index)
		if code in [92, 47, 58, 42, 63, 34, 60, 62, 124] or code <= 32:
			cleaned += "_"
		else:
			cleaned += String.chr(code)
	return cleaned.substr(0, 24)


static func _fail(result: Dictionary, message: String) -> Dictionary:
	result["error"] = message
	result["auto"] = false
	return result


static func _flag_value(text: String, fallback: bool) -> bool:
	var value := text.strip_edges().to_lower()
	if value in ["0", "false", "no", "off"]:
		return false
	if value in ["1", "true", "yes", "on"]:
		return true
	return fallback


static func _split_host_port(text: String) -> Array:
	var value := text.strip_edges()
	var colon := value.rfind(":")
	if colon <= 0:
		return [value, 0]
	var port := _port_value(value.substr(colon + 1))
	if port == 0:
		return [value, 0]
	return [value.substr(0, colon), port]


static func _port_value(text: String) -> int:
	var value := text.strip_edges()
	if value == "" or value.length() > 5:
		return 0
	for index in value.length():
		var code := value.unicode_at(index)
		if code < 48 or code > 57:
			return 0
	var port := value.to_int()
	return port if port >= 1 and port <= 65535 else 0


static func _normalize_room_code(text: String) -> String:
	var upper := text.strip_edges().to_upper()
	var cleaned := ""
	for index in upper.length():
		var code := upper.unicode_at(index)
		if (code >= 48 and code <= 57) or (code >= 65 and code <= 90):
			cleaned += String.chr(code)
	return cleaned.substr(0, 8)
