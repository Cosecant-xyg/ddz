extends RefCounted
## 出牌语音纯逻辑模型：把牌局快照转换成有序语音片段，并生成去重签名。
## 不依赖场景节点，供出牌语音组件与无头测试共用。

const Cards = preload("res://scripts/core/cards.gd")

const RANK_SPOKEN: Dictionary = {
	3: "三",
	4: "四",
	5: "五",
	6: "六",
	7: "七",
	8: "八",
	9: "九",
	10: "十",
	11: "J",
	12: "Q",
	13: "K",
	14: "A",
	15: "二",
	16: "小王",
	17: "大王",
}

const NUMBER_SPOKEN: Dictionary = {
	2: "二",
	3: "三",
	4: "四",
	5: "五",
	6: "六",
	7: "七",
	8: "八",
	9: "九",
	10: "十",
	11: "十一",
	12: "十二",
	13: "十三",
	14: "十四",
	15: "十五",
	16: "十六",
	17: "十七",
	18: "十八",
	19: "十九",
	20: "二十",
	21: "二十一",
	22: "二十二",
	23: "二十三",
	24: "二十四",
}

const FIXED_CLIPS: Dictionary = {
	"single": "single",
	"pair": "pair",
	"straight": "straight",
	"pairStraight": "pair_straight",
}


## 不同牌局/不同出牌动作的唯一签名；相同状态重复广播不会重播。
static func play_signature(state: Dictionary) -> String:
	var action = state.get("lastAction")
	if typeof(action) == TYPE_DICTIONARY:
		var action_data: Dictionary = action
		var action_type := str(action_data.get("type", ""))
		if action_type == "pass" or action_type == "bid" or action_type == "doubleCard" or action_type == "openHand":
			var action_seq := int(action_data.get("seq", state.get("lastActionSeq", 0)))
			if action_type == "bid":
				return "bid:%s:%s:%s" % [
					str(state.get("round", "")),
					str(action_seq),
					str(action_data.get("score", "")),
				]
			return "%s:%s:%s" % [action_type, str(state.get("round", "")), str(action_seq)]
	var combo = state.get("currentCombo")
	if typeof(combo) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = combo
	var cards = state.get("currentCards")
	if str(data.get("key", "")) == "" and str(data.get("type", "")) == "":
		return ""
	var card_key := ""
	if typeof(cards) == TYPE_ARRAY:
		var card_ids: PackedStringArray = []
		for card in cards:
			if typeof(card) == TYPE_DICTIONARY:
				card_ids.append(str(card.get("id", "")))
		card_ids.sort()
		card_key = "|".join(card_ids)
	return "%s:%s:%s:%s:%s" % [
		str(state.get("round", "")),
		str(state.get("lastPlaySeat", "")),
		str(data.get("key", "")),
		str(data.get("type", "")),
		card_key,
	]


## 把当前牌型映射为按顺序播放的语音片段；空数组表示没有可播内容。
static func clip_plan(state: Dictionary) -> Array[String]:
	var plan: Array[String] = []
	var action = state.get("lastAction")
	if typeof(action) == TYPE_DICTIONARY:
		var action_data: Dictionary = action
		var action_type := str(action_data.get("type", ""))
		if action_type == "pass":
			plan.append("pass")
			return plan
		if action_type == "bid":
			var score := int(action_data.get("score", -1))
			if score == 0:
				plan.append("bid_pass")
			elif score >= 1 and score <= 3:
				plan.append("bid_%d" % score)
			return plan
		if action_type == "doubleCard":
			plan.append("double_card")
			return plan
		if action_type == "openHand":
			plan.append("open_hand")
			return plan
	var combo = state.get("currentCombo")
	if typeof(combo) != TYPE_DICTIONARY:
		return plan
	var data: Dictionary = combo
	var combo_type := str(data.get("type", ""))
	if combo_type == "":
		return plan
	if combo_type == "single":
		var single_rank := int(data.get("mainRank", 0))
		if single_rank >= 3 and single_rank <= 17:
			plan.append("single_rank_%d" % single_rank)
		else:
			plan.append("single")
		return plan
	if combo_type == "pair":
		var pair_rank := int(data.get("mainRank", 0))
		if pair_rank >= 3 and pair_rank <= 15:
			plan.append("pair_rank_%d" % pair_rank)
		else:
			plan.append("pair")
		return plan
	if combo_type == "straight" or combo_type == "pairStraight":
		plan.append(str(FIXED_CLIPS.get(combo_type, combo_type)))
		return plan
	if combo_type == "bomb":
		if str(data.get("bombKind", "")) == "king":
			var king_count := clampi(int(data.get("m", data.get("cardCount", 0))), 2, 12)
			plan.append("king_bomb_%d" % king_count)
			return plan
		var star_count := clampi(int(data.get("n", data.get("cardCount", 0))), 4, 24)
		var main_rank := int(data.get("mainRank", 0))
		plan.append("number_%d" % star_count)
		if RANK_SPOKEN.has(main_rank):
			plan.append("rank_%d" % main_rank)
		plan.append("bomb_cry")
		return plan
	if combo_type == "plane":
		# 所有飞机（不带、带单、带对）统一播报“飞机”。
		plan.append("plane")
		return plan
	if combo_type == "attachment":
		var n := int(data.get("n", 0))
		var attach := str(data.get("attachType", "none"))
		if n == 3:
			if attach == "pair":
				plan.append("attach_3_pair")
			elif attach == "single":
				plan.append("attach_3_single")
			else:
				plan.append("attach_3_none")
			return plan
		if n == 4:
			if attach == "pair":
				plan.append("attach_4_pair")
			elif attach == "single":
				plan.append("attach_4_single")
			else:
				plan.append("attach_4_none")
			return plan
		if n >= 5 and n <= 24:
			plan.append("number_%d" % n)
		if attach == "single":
			plan.append("attach_multi_single")
		elif attach == "pair":
			plan.append("attach_multi_pair")
		else:
			plan.append("attach_multi_none")
		return plan
	return plan


static func announcement_text(state: Dictionary) -> String:
	var action = state.get("lastAction")
	if typeof(action) == TYPE_DICTIONARY:
		var action_data: Dictionary = action
		var action_type := str(action_data.get("type", ""))
		if action_type == "pass":
			return "不要"
		if action_type == "bid":
			var score := int(action_data.get("score", -1))
			if score == 0:
				return "不叫"
			if score >= 1 and score <= 3:
				return "%d分" % score
			return ""
		if action_type == "doubleCard":
			return "加倍"
		if action_type == "openHand":
			return "明牌"
	var combo = state.get("currentCombo")
	if typeof(combo) != TYPE_DICTIONARY:
		return ""
	var data: Dictionary = combo
	var combo_type := str(data.get("type", ""))
	if combo_type == "bomb":
		if str(data.get("bombKind", "")) == "king":
			var king_count := clampi(int(data.get("m", data.get("cardCount", 0))), 2, 12)
			return "%s王炸" % str(NUMBER_SPOKEN.get(king_count, str(king_count)))
		var star_count := clampi(int(data.get("n", data.get("cardCount", 0))), 4, 24)
		var rank_name := str(RANK_SPOKEN.get(int(data.get("mainRank", 0)), ""))
		return "%s个%s，炸弹！" % [
			str(NUMBER_SPOKEN.get(star_count, str(star_count))),
			rank_name,
		]
	if combo_type == "attachment":
		var n := int(data.get("n", 0))
		var attach := str(data.get("attachType", "none"))
		if n == 3:
			if attach == "pair":
				return "三带二"
			if attach == "single":
				return "三带一"
			return "三张"
		if n == 4:
			if attach == "pair":
				return "四带二对"
			if attach == "single":
				return "四带二单"
			return "四张"
		if n >= 5:
			var count_name := str(NUMBER_SPOKEN.get(n, str(n)))
			if attach == "pair":
				return "%s带二对" % count_name
			if attach == "single":
				return "%s带二单" % count_name
			return "%s张" % count_name
	if combo_type == "plane":
		return "飞机"
	if combo_type == "single":
		var single_rank := int(data.get("mainRank", 0))
		if RANK_SPOKEN.has(single_rank):
			return Cards.rank_label(single_rank)
		return "单张"
	if combo_type == "pair":
		var pair_name := str(RANK_SPOKEN.get(int(data.get("mainRank", 0)), ""))
		if pair_name != "":
			return "对%s" % pair_name
		return "对子"
	if combo_type == "straight":
		return "顺子"
	if combo_type == "pairStraight":
		return "连对"
	return str(data.get("label", ""))


static func rank_spoken(rank: int) -> String:
	return str(RANK_SPOKEN.get(rank, Cards.rank_text(rank)))
