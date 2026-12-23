extends RefCounted

const HouseCrypto = preload("res://scripts/house/house_crypto.gd")
const HouseModel = preload("res://scripts/house/house_model.gd")
const IdentityStore = preload("res://scripts/house/house_identity_store.gd")
const MatchRecord = preload("res://scripts/house/house_match_record.gd")
const HouseScope = preload("res://scripts/house/house_scope.gd")
const HouseStore = preload("res://scripts/house/house_store.gd")

static func title() -> String:
	return "牌室账号与同步基础"


static func run(t) -> bool:
	var identity := IdentityStore.create_account("成员A", "correct horse battery staple")
	t.ok(bool(identity.get("ok", false)), "创建账号身份")
	t.ok(not str(identity.account.password.get("digest", "")).is_empty(), "只保存密码派生结果")
	t.ok(HouseCrypto.verify_password("correct horse battery staple", identity.account.password), "正确密码可以验证")
	t.ok(not HouseCrypto.verify_password("wrong", identity.account.password), "错误密码不能验证")
	var house := HouseModel.create_house("冬日牌室", identity.account.accountId, "成员A")
	var invite_result := HouseModel.create_invite(house, identity.account.accountId, 2)
	t.ok(bool(invite_result.get("ok", false)), "所有者可以创建多次邀请")
	var invite_code := str(invite_result.invite.code)
	var accepted := HouseModel.accept_invite(house, invite_code, "acct-b", "成员B", "pub-b")
	t.ok(bool(accepted.get("ok", false)) and HouseModel.members(house).size() == 2, "成员可以使用邀请加入牌室")
	var second := HouseModel.accept_invite(house, invite_code, "acct-c", "成员C", "pub-c")
	t.ok(bool(second.get("ok", false)) and HouseModel.members(house).size() == 3, "牌室成员数量不受七人固定上限限制")
	var third := HouseModel.accept_invite(house, invite_code, "acct-d", "成员D", "pub-d")
	t.ok(not bool(third.get("ok", false)), "邀请次数耗尽后拒绝新成员")
	var record := MatchRecord.create("match-1", house.houseId, ["acct-b", "acct-c"], [{"type": "play", "seat": 0}], {"acct-b": "sig-b", "acct-c": "sig-c"}, HouseScope.HOUSE)
	t.ok(MatchRecord.is_multiplayer(record), "多人对局会进入牌室记录模型")
	t.ok(MatchRecord.can_enter_house(record) and MatchRecord.has_participant_signatures(record), "牌室对局需要多人和参与者签名")
	var anonymous := MatchRecord.create("anon-1", "", ["acct-b", "acct-c"], [], {}, HouseScope.ANONYMOUS)
	t.ok(not MatchRecord.can_enter_house(anonymous), "匿名房间不会进入牌室数据")
	HouseModel.add_pending_match(house, record)
	t.ok(house.pendingMatches.size() == 1, "对局先进入待确认列表")
	t.ok(HouseModel.confirm_match(house, "match-1", identity.account.accountId), "所有者可以确认对局")
	t.ok(house.confirmedMatches.size() == 1 and house.pendingMatches.is_empty(), "确认后移动到正式记录")
	var same := record.duplicate(true)
	t.ok(MatchRecord.has_matching_digest([record, same]), "参与者记录摘要一致")
	var path := "user://mfl_house_test.json"
	t.ok(HouseStore.save_house(house, path) == OK, "牌室可以原子保存到本地文件")
	var loaded := HouseStore.load_house(path)
	t.ok(str(loaded.get("houseId", "")) == str(house.get("houseId", "")), "牌室文件可以重新读取")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	return true
