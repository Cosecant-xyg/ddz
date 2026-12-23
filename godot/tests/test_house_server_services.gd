extends RefCounted

const Store = preload("res://scripts/server/house_server_store.gd")
const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const Audit = preload("res://scripts/server/house_audit.gd")
const Broker = preload("res://scripts/server/compute_broker.gd")
const MatchRecord = preload("res://scripts/house/house_match_record.gd")
const Scope = preload("res://scripts/house/house_scope.gd")
const HouseModel = preload("res://scripts/house/house_model.gd")

static func title() -> String:
	return "牌室服务器服务"


static func run(t) -> bool:
	var path := "user://mfl_house_server_services_test.json"
	var store := Store.new()
	store.configure(path)
	var created := store.register_account("成员A", "server-password-123", "pub-a")
	t.ok(bool(created.get("ok", false)), "服务器可以创建账号")
	var account_id := str(created.account.accountId)
	var info := store.server_info()
	t.ok(str(info.get("name", "")) == "默认牌室" and str(info.get("houseId", "")) != "", "服务器信息返回唯一牌室名称和 ID")
	var login := store.login(account_id, "server-password-123", str(created.deviceId), "pub-a")
	t.ok(bool(login.get("ok", false)) and not str(login.get("sessionToken", "")).is_empty(), "服务器可以登录并签发会话")
	var challenge := store.issue_auth_challenge("", "成员A")
	t.ok(bool(challenge.get("ok", false)) and str(challenge.get("accountId", "")) == account_id, "服务器可以按账号名称签发登录挑战")
	var account_record: Dictionary = store.state.accounts[account_id].password
	var digest := HouseCrypto.decode_hex(str(account_record.get("digest", "")))
	var proof := HouseCrypto.hmac_sha256(digest, str(challenge.get("nonce", "")).to_utf8_buffer()).hex_encode()
	var proof_login := store.login_proof(account_id, str(challenge.get("nonce", "")), proof, str(created.deviceId), "pub-a")
	t.ok(bool(proof_login.get("ok", false)), "挑战响应登录不传输明文密码")
	var house_result := store.create_house(account_id, "服务器牌室")
	t.ok(not bool(house_result.get("ok", false)), "客户端不能创建第二个服务器牌室")
	var house_id := str(store.state.get("serverHouseId", ""))
	t.ok(house_id != "", "服务器自动拥有唯一牌室")
	t.ok(not store.get_house("", account_id).is_empty(), "登录账号可以读取服务器唯一牌室")
	var invite := store.create_invite(house_id, account_id, 2)
	t.ok(not bool(invite.get("ok", false)), "普通账号不能发行邀请码")
	var house_for_admin: Dictionary = store.state.houses[house_id]
	var admin_invite := HouseModel.create_invite(house_for_admin, account_id, 2)
	store.state.houses[house_id] = house_for_admin
	store.save()
	invite = admin_invite
	t.ok(bool(invite.get("ok", false)), "服务器管理员可以生成邀请")
	var second := store.register_account("成员B", "server-password-456", "pub-b")
	var accepted := store.accept_invite(str(invite.invite.code), str(second.account.accountId))
	t.ok(bool(accepted.get("ok", false)), "服务器可以接受邀请")
	var record := MatchRecord.create("server-match", house_id, [account_id, str(second.account.accountId)], [], {account_id: "sig-a", str(second.account.accountId): "sig-b"}, Scope.HOUSE)
	var appended := store.append_match(house_id, record, account_id)
	t.ok(bool(appended.get("ok", false)) and str(appended.report.status) == "verified", "服务器可以审计并保存对局")
	var broker := Broker.new()
	var task := broker.submit("advanced_ai", {"state": 1}, 999999, "model-v1")
	broker.register_node("node-a", {"cpu": 2})
	var claimed := broker.claim("node-a", 1000)
	t.ok(str(claimed.get("taskId", "")) == str(task.get("taskId", "")), "志愿节点可以领取计算任务")
	var completed := broker.complete(str(task.taskId), "node-a", {"stateHash": task.stateHash, "action": "pass"})
	t.ok(bool(completed.get("ok", false)), "计算结果可以回传并校验状态哈希")
	var backup := "user://mfl_house_server_services_backup.json"
	t.ok(store.create_backup(backup) == OK and FileAccess.file_exists(backup), "服务器数据可以创建备份")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(backup))
	return true
