extends RefCounted
## 本地客户端身份存储：统一管理玩家 ID、昵称和最近连接地址。
##
## 默认仍使用 user://mfl_identity.cfg，保持已有身份不变；传入 account 时
## 使用独立存档，支持同一台机器多开测试而不互相覆盖身份。

const IDENTITY_PREFIX := "user://mfl_identity"


static func identity_path(account: String = "") -> String:
	var cleaned := account.strip_edges()
	if cleaned == "":
		return IDENTITY_PREFIX + ".cfg"
	return "%s_%s.cfg" % [IDENTITY_PREFIX, cleaned]


static func load_identity(account: String = "") -> Dictionary:
	var player_id := ""
	var session_token := ""
	var player_name := ""
	var config := ConfigFile.new()
	if config.load(identity_path(account)) == OK:
		player_id = str(config.get_value("identity", "playerId", ""))
		session_token = str(config.get_value("identity", "sessionToken", ""))
		player_name = str(config.get_value("identity", "name", ""))
		if player_id == "":
			player_id = make_player_id()
	return { "playerId": player_id, "sessionToken": session_token, "name": player_name }


static func save_identity(
	player_id: String,
	player_name: String,
	host: String,
	port: int,
	account: String = "",
	session_token: String = ""
) -> String:
	var saved_id := player_id
	if saved_id == "":
		saved_id = make_player_id()
	var config := ConfigFile.new()
	config.set_value("identity", "playerId", saved_id)
	config.set_value("identity", "sessionToken", session_token)
	config.set_value("identity", "name", player_name)
	config.set_value("identity", "host", host)
	config.set_value("identity", "port", port)
	config.save(identity_path(account))
	return saved_id


static func make_player_id() -> String:
	var value := ""
	for _index in 12:
		value += "0123456789abcdef"[randi() % 16]
	return "p-" + value
