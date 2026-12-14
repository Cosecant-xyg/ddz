extends RefCounted
## 模式配置测试，移植自网页版 test/mode-config.test.js。

const Modes = preload("res://scripts/core/modes.gd")


static func title() -> String:
	return "模式配置"


static func run(t) -> bool:
	print("=== 发牌总数 ===")
	# 每个模式：所有人先发的牌 + 地主牌池 = 整副牌，不能多也不能少
	for mode in Modes.GAME_MODES.values():
		var group_total := 0
		for size in Modes.landlord_group_sizes_for(mode):
			group_total += int(size)
		var dealt := int(mode["playerCount"]) * int(mode["farmerHandCount"]) + group_total
		t.eq(dealt, 54 * int(mode["deckCount"]), "%s 发牌总数" % mode["id"])

	print("=== 公开模式覆盖 3~12 人 ===")
	var public_ids := Modes.public_mode_ids()
	t.eq(public_ids.size(), 10, "公开模式共 10 个")
	var counts: Array = []
	for mode_id in public_ids:
		counts.append(int(Modes.get_mode_config(mode_id)["playerCount"]))
	t.eq(counts, [3, 4, 5, 6, 7, 8, 9, 10, 11, 12], "公开模式连续覆盖 3~12 人")
	t.eq(Modes.landlord_group_sizes_for(Modes.get_mode_config("seven3")), [3, 3, 2], "7 人地主牌组")
	t.eq(Modes.landlord_group_sizes_for(Modes.get_mode_config("eleven5")), [5, 4, 4, 4], "11 人地主牌组")

	print("=== 6 人正式标准局面 ===")
	var six3 := Modes.get_mode_config("six3")
	t.eq(six3["playerCount"], 6, "6 人")
	t.eq(six3["deckCount"], 3, "3 副")
	t.eq(six3["landlordSlots"], 2, "2 地主")
	t.eq(six3["farmerHandCount"], 26, "农民 26 张")
	t.eq(six3["landlordGroupSize"], 3, "地主组 3 张")
	t.eq(Modes.landlord_group_size_for(six3, 26), 3, "landlordGroupSizeFor")
	t.eq(Modes.victory_needs(six3, 2, 4), { "landlordWinNeed": 1, "farmerWinNeed": 2 }, "2 标记 / 4 农民")
	t.eq(Modes.victory_needs(six3, 2, 5), { "landlordWinNeed": 1, "farmerWinNeed": 3 }, "2 标记 / 5 农民")

	print("=== 12 人局 ===")
	var twelve6 := Modes.get_mode_config("twelve6")
	t.eq(twelve6["playerCount"], 12, "12 人")
	t.eq(twelve6["deckCount"], 6, "6 副")
	t.eq(twelve6["landlordSlots"], 4, "4 地主")
	t.eq(twelve6["farmerHandCount"], 26, "农民 26 张")
	t.eq(twelve6["landlordGroupSize"], 3, "地主组 3 张")
	t.eq(Modes.landlord_group_size_for(twelve6, 26), 3, "landlordGroupSizeFor")
	t.eq(Modes.victory_needs(twelve6, 4, 8), { "landlordWinNeed": 2, "farmerWinNeed": 4 }, "4 标记 / 8 农民")

	print("=== 未知模式回退 ===")
	t.eq(Modes.get_mode_config("no-such-mode")["id"], "classic3", "未知模式仍回退经典 3 人")

	print("=== 测试模式 ===")
	var test_mode := Modes.get_mode_config("six3test")
	t.eq(test_mode.get("testMode"), true, "测试模式标记")
	t.eq(test_mode["playerCount"], 6, "6 人")
	t.eq(test_mode["deckCount"], 3, "3 副")
	t.eq(test_mode["landlordSlots"], 2, "2 地主")
	for pair in [[23, 12], [24, 9], [25, 6], [26, 3]]:
		var hand: int = pair[0]
		var group_size: int = pair[1]
		t.eq(Modes.landlord_group_size_for(test_mode, hand), group_size, "农民 %d 张对应地主组 %d" % [hand, group_size])
		var result := Modes.normalize_test_config({
			"farmerHandCount": hand,
			"landlordWinNeed": 1,
			"farmerWinNeed": "auto",
			"landlordCardsVisible": true,
		}, test_mode)
		t.eq(result["error"], null, "农民 %d 张配置合法" % hand)
		t.eq(result["config"]["farmerHandCount"], hand, "配置手牌数")

	t.ok(Modes.normalize_test_config({ "farmerHandCount": 27 }, test_mode)["error"] != null, "27 张应被拒绝")
	t.ok(Modes.normalize_test_config({ "farmerHandCount": 25, "landlordWinNeed": 3 }, test_mode)["error"] != null, "地主胜场 3 应被拒绝")
	var custom := Modes.normalize_test_config({
		"farmerHandCount": 26,
		"landlordWinNeed": 2,
		"farmerWinNeed": 3,
		"landlordCardsVisible": false,
	}, test_mode)
	t.eq(custom["config"], {
		"farmerHandCount": 26,
		"landlordWinNeed": 2,
		"farmerWinNeed": 3,
		"landlordCardsVisible": false,
	}, "自定义测试配置")

	print("=== 显式胜场条件覆盖默认值 ===")
	var overridden := test_mode.duplicate()
	overridden["landlordWinNeed"] = 2
	overridden["farmerWinNeed"] = 3
	t.eq(Modes.victory_needs(overridden, 2, 4), { "landlordWinNeed": 2, "farmerWinNeed": 3 }, "显式胜场优先")
	return true
