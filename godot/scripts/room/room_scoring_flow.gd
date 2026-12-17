extends RefCounted
## 计分与询问阶段倍率：统一处理重置、出牌计分、加倍卡与明牌。
## 基础计分公式仍由 core/scoring.gd 提供，本模块只负责 Room 状态一致性。

const Scoring = preload("res://scripts/core/scoring.gd")


static func reset_round_scoring(room) -> void:
	room.openHandSeats = {}
	room.doubleCardSeats = {}
	room.phaseDeadline = 0
	room.baseScore = Scoring.BASE_SCORE
	room.scoreState = Scoring.create_round_score(Scoring.BASE_SCORE)
	room.roundScore = Scoring.BASE_SCORE
	room.multiplier = 1
	room.bombCount = 0
	room.landlordMarkerTotal = 0
	room.landlordWinNeed = 0
	room.farmerWinNeed = 0
	room.landlordFinishedMarkers = 0
	room.farmerFinishedCount = 0
	room.settlement = null


static func apply_play_score(room, combo: Dictionary) -> Dictionary:
	var effect := Scoring.apply_play_score(room.scoreState, combo)
	room.roundScore = room.scoreState["total"]
	room.multiplier = room.scoreState["multiplier"]
	return effect


static func use_double_card(room, player: Dictionary) -> void:
	var seat := int(player["seat"])
	room.doubleCardSeats[seat] = true
	room.record_last_action("doubleCard", seat)
	var score_effect := Scoring.apply_double_card_multiplier(room.scoreState)
	room.roundScore = room.scoreState["total"]
	room.multiplier = room.scoreState["multiplier"]
	room.push_history("%s 使用加倍卡，倍率 ×2，当前倍率 x%s，本局总分 %s" % [
		str(player["name"]),
		format_score(room.multiplier),
		format_score(room.roundScore),
	], {
		"type": "doubleCard",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if room.is_landlord_seat(seat) else "农民",
		"factor": score_effect["factor"],
		"multiplier": room.multiplier,
		"roundScore": room.roundScore,
	})


static func declare_open_hand(room, player: Dictionary) -> void:
	var seat := int(player["seat"])
	room.openHandSeats[seat] = true
	room.record_last_action("openHand", seat)
	var score_effect := Scoring.apply_open_hand_multiplier(room.scoreState)
	room.roundScore = room.scoreState["total"]
	room.multiplier = room.scoreState["multiplier"]
	room.push_history("%s 选择明牌，倍率 ×2，当前倍率 x%s，本局总分 %s" % [
		str(player["name"]),
		format_score(room.multiplier),
		format_score(room.roundScore),
	], {
		"type": "openHand",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if room.is_landlord_seat(seat) else "农民",
		"factor": score_effect["factor"],
		"multiplier": room.multiplier,
		"roundScore": room.roundScore,
	})


static func format_score(value) -> String:
	if typeof(value) == TYPE_INT:
		return str(value)
	var number := float(value)
	if is_equal_approx(number, roundf(number)):
		return str(int(number))
	return str(snappedf(number, 0.01))