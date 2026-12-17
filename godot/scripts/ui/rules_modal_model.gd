extends RefCounted
## 规则说明纯模型：把房间模式与状态映射为可展示的规则分组，不依赖场景节点。

const ScoreFormat = preload("res://scripts/ui/table_number_format.gd")


static func build_sections(room_state: Dictionary) -> Array:
	var mode: Dictionary = room_state.get("mode", {}) if typeof(room_state.get("mode")) == TYPE_DICTIONARY else {}
	var test_mode := bool(mode.get("testMode", false))
	var test_config = room_state.get("testConfig")
	if typeof(test_config) != TYPE_DICTIONARY:
		test_config = null
	var player_count := int(mode.get("playerCount", 0))
	var deck_count := int(mode.get("deckCount", 0))
	var landlord_slots := int(mode.get("landlordSlots", 0))
	var farmer_hand := int(mode.get("farmerHandCount", 0))
	if test_mode and test_config != null:
		farmer_hand = int(test_config.get("farmerHandCount", farmer_hand))
	var group_size: Variant = mode.get("landlordGroupSize", 0)
	var group_sizes: Array = mode.get("landlordGroupSizes", [])
	if group_sizes.is_empty():
		for _index in landlord_slots:
			group_sizes.append(group_size)
	if test_mode and test_config != null and deck_count > 0 and landlord_slots > 0:
		group_size = (54.0 * deck_count - player_count * farmer_hand) / float(landlord_slots)
		group_sizes.clear()
		for _index in landlord_slots:
			group_sizes.append(group_size)
	var config_lines: Array = []
	if mode.is_empty():
		config_lines.append("等待加入房间")
	else:
		config_lines.append("人数：%d 人" % player_count)
		config_lines.append("牌副数：%d 副（%d 张）" % [deck_count, deck_count * 54])
		config_lines.append("地主标记：%d 个" % landlord_slots)
		config_lines.append("农民手牌：%d 张" % farmer_hand)
		if all_same_number(group_sizes):
			config_lines.append("每组地主牌：%s 张" % ScoreFormat.format_score(group_sizes[0]))
		else:
			config_lines.append("地主牌组：%s 张" % " / ".join(group_sizes.map(func(size): return ScoreFormat.format_score(size))))
		config_lines.append("地主手牌 = 农民手牌 + 拿到的地主牌")
		config_lines.append("当前模式：%s" % str(mode.get("name", "等待加入房间")))
	if test_mode and test_config != null:
		var farmer_win = test_config.get("farmerWinNeed", "auto")
		var farmer_win_text := "自动（普通 2 / 独龙 3）" if str(farmer_win) == "auto" else "固定 %s 人" % str(farmer_win)
		config_lines.append("测试模式当前设置：地主需 %s 个名额；农民需 %s；地主牌%s。" % [
			str(test_config.get("landlordWinNeed", 1)),
			farmer_win_text,
			"可见" if test_config.get("landlordCardsVisible", true) != false else "隐藏（盲选）",
		])
	var marker_flow := bool(mode.get("markerFlow", false))
	var deal_lines: Array = []
	if marker_flow:
		deal_lines.append("每名玩家先发相同数量的农民手牌。")
		deal_lines.append("剩余牌中随机放置地主标记牌；拿到标记的玩家成为地主。")
		deal_lines.append("一名玩家拿到多个标记时成为“独龙”，按名额领取多组地主牌；标记分开时，各地主按名额分别领牌。")
		deal_lines.append("地主牌组内按牌面从大到小排列，地主选择自己的一组。")
		deal_lines.append("地主到下一个地主之间农民数最多者先出；并列时由地主决定（所有地主都是 AI 时，AI 按各自手牌计算先手优势）。")
	else:
		deal_lines.append("经典 3 人模式：每人 17 张，叫分决定地主。")
		deal_lines.append("地主获得 3 张底牌，底牌公开。")
		deal_lines.append("地主先出牌。")
	var play_lines: Array = [
		"牌型：单张、对子、顺子（≥5 张，3~A）、连对（≥3 对）、三带、四带、飞机、星炸、王炸。",
		"N 带 M：带单/带对形态必须相同；先比较主牌张数，张数相同再比较主牌点数，带单与带对不能互压。",
		"飞机：连续三张，可带单/带对；不允许只带一部分。",
		"星炸：4 张及以上同点；王炸：2 张及以上王。",
		"跨序列按“1 王 ≈ 2 星”比较：n 王 > 2n 星；对 2n+1 星看大王数；< 2n+2 星。",
		"同一手牌有多种解释时必须先声明牌型；压不过的牌型不能出。",
		"其余玩家都不要时，上一手出牌者重新领出。",
	]
	var victory_lines: Array = []
	if test_mode and test_config != null:
		var landlord_need: Variant = test_config.get("landlordWinNeed")
		var farmer_need = test_config.get("farmerWinNeed")
		victory_lines.append("地主：已出完地主的名额和达到 %s。" % (
			str(landlord_need) if landlord_need != null else "总名额一半（向上取整）"))
		victory_lines.append("农民：已出完的农民人数达到 %s。" % (
			str(farmer_need) if farmer_need != null and str(farmer_need) != "auto" else "局内实际农民数的一半（向上取整）"))
	else:
		victory_lines.append("地主：已出完地主的名额和 ≥ 总名额的一半（向上取整）。")
		victory_lines.append("农民：已出完的农民人数 ≥ 局内实际农民数的一半（向上取整）。")
	var landlord_win_default := ceili(float(landlord_slots) / 2.0)
	var landlord_win_state = room_state.get("landlordWinNeed")
	var landlord_win_need := int(landlord_win_state) if landlord_win_state is float or landlord_win_state is int else landlord_win_default
	if landlord_win_need <= 0:
		landlord_win_need = landlord_win_default
	var farmer_win_default := ceili(float(maxi(0, player_count - landlord_slots)) / 2.0)
	var farmer_win_state = room_state.get("farmerWinNeed")
	var farmer_win_need := int(farmer_win_state) if farmer_win_state is float or farmer_win_state is int else farmer_win_default
	if farmer_win_need <= 0:
		farmer_win_need = farmer_win_default
	victory_lines.append("当前模式共有 %d 个地主名额；地主阵营累计出完 %d 个名额即获胜。" % [
		landlord_slots,
		landlord_win_need,
	])
	victory_lines.append("农民阵营累计有 %d 人出完即获胜。" % farmer_win_need)
	victory_lines.append("先达到本阵营胜利条件的一方获胜。")
	victory_lines.append("底分 10；n 星炸使倍率 ×n，n 王炸使倍率 ×(2×n)；按实际地主/农民人数分摊分数。")
	return [
		{ "title": "当前配置", "items": config_lines },
		{ "title": "发牌 · 首次出牌", "items": deal_lines },
		{ "title": "出牌 · 压牌", "items": play_lines },
		{ "title": "胜利规则", "items": victory_lines },
	]

static func all_same_number(values: Array) -> bool:
	if values.is_empty():
		return false
	for value in values:
		if not is_equal_approx(float(value), float(values[0])):
			return false
	return true
