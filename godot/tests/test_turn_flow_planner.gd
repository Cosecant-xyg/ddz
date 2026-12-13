extends RefCounted
## 出牌轮转规划器：座位轮转、不要后的牌权、终手策略与阵营进度测试。

const TurnFlowPlanner = preload("res://scripts/game/turn_flow_planner.gd")


static func title() -> String:
	return "出牌轮转规划器"


static func run(t) -> bool:
	_unfinished_seats_and_rotation(t)
	_plan_play(t)
	_plan_pass(t)
	_plan_finish_progress(t)
	_plan_finish_round_end(t)
	_plan_finish_fallback_needs(t)
	return true


static func _unfinished_seats_and_rotation(t) -> void:
	var hands := [
		[t.card(3)],
		[],
		[t.card(4)],
		[],
		[t.card(5)],
	]
	t.eq(TurnFlowPlanner.unfinished_seats(hands), [0, 2, 4], "未出完座位按原顺序过滤")
	t.eq(TurnFlowPlanner.next_unfinished_seat(hands, 0), 2, "轮转跳过空手牌座位")
	t.eq(TurnFlowPlanner.next_unfinished_seat(hands, 2), 4, "轮转返回下一名未出完玩家")
	t.eq(TurnFlowPlanner.next_unfinished_seat(hands, 4), 0, "轮转越过末尾后回到开头")
	t.eq(TurnFlowPlanner.next_unfinished_seat([[], []], 0), null, "无人持牌时轮转返回空")


static func _plan_play(t) -> void:
	var play_card = t.card(8)
	var other_card = t.card(9)
	var hands := [
		[play_card, t.card(7)],
		[t.card(10)],
	]
	var plan := TurnFlowPlanner.plan_play(hands, 0, [play_card])
	t.eq(_ranks(plan["keptHand"]), [7], "出牌快照移除所选实体牌")
	t.eq(plan["finished"], false, "仍有手牌时未出完")
	t.eq(plan["nextSeat"], 1, "未出完时轮到下一家")
	t.eq(hands[0].size(), 2, "出牌规划不直接修改输入手牌")

	var finish_card = hands[1][0]
	var finish_plan := TurnFlowPlanner.plan_play(hands, 1, [finish_card])
	t.eq(finish_plan["keptHand"], [], "打完最后一张后剩余手牌为空")
	t.eq(finish_plan["finished"], true, "打完最后一张标记为出完")
	t.eq(finish_plan["nextSeat"], 0, "出完玩家被后续轮转跳过")
	t.eq(plan["keptHand"][0] == hands[0][1], true, "未选择的牌保持原实例")


static func _plan_pass(t) -> void:
	var hands := [
		[t.card(3)],
		[t.card(4)],
		[t.card(5)],
	]
	var following := TurnFlowPlanner.plan_pass(hands, 1, 0, 0)
	t.eq(following["requiredPasses"], 2, "最后出牌者在场时需要其余两家表态")
	t.eq(following["trickEnded"], false, "尚未凑齐不要次数")
	t.eq(following["nextPassCount"], 1, "不要次数递增")
	t.eq(following["nextSeat"], 2, "不要后轮到下一家")

	var reset := TurnFlowPlanner.plan_pass(hands, 2, 1, 0)
	t.eq(reset["trickEnded"], true, "其余玩家全部不要后结束一轮")
	t.eq(reset["nextPassCount"], 0, "一轮结束后不要次数清零")
	t.eq(reset["leader"], 0, "最后出牌者仍在场时由其重新领出")
	t.eq(reset["nextSeat"], 0, "牌权返回最后出牌者")

	var finished_last := [[], [t.card(6)], [t.card(7)]]
	var after_finished := TurnFlowPlanner.plan_pass(finished_last, 2, 1, 0)
	t.eq(after_finished["requiredPasses"], 2, "最后出牌者已出完时所有剩余玩家都要表态")
	t.eq(after_finished["leader"], 1, "最后出牌者已出完时由其下家领出")
	t.eq(after_finished["nextSeat"], 1, "领出座位跳过已出完玩家")


static func _plan_finish_progress(t) -> void:
	var hands := [
		[],
		[t.card(3)],
		[t.card(4)],
	]
	var landlord_plan := TurnFlowPlanner.plan_finish({
		"hands": hands,
		"seat": 0,
		"finishedSeats": [],
		"finishedOrder": [],
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 0,
		"landlordWinNeed": 1,
		"farmerWinNeed": 2,
		"landlordMarkerTotal": 1,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(landlord_plan["finishedOrder"], [0], "首个出完玩家记录名次")
	t.eq(landlord_plan["position"], 1, "出完名次从 1 开始")
	t.eq(landlord_plan["role"], "landlord", "地主席位标记正确")
	t.eq(landlord_plan["landlordFinishedMarkers"], 1, "地主按名额累计胜利进度")
	t.eq(landlord_plan["nextSeat"], 1, "终手保留时下一家为本局下家")
	t.eq(landlord_plan["clearTable"], false, "默认终手策略保留最后一手")

	var farmer_plan := TurnFlowPlanner.plan_finish({
		"hands": [[t.card(3)], [], [t.card(4)]],
		"seat": 1,
		"finishedSeats": [],
		"finishedOrder": [],
		"landlordSeats": [0, 2],
		"landlordEntitlements": [1, 0, 2],
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 0,
		"landlordWinNeed": 3,
		"farmerWinNeed": 2,
		"landlordMarkerTotal": 3,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(farmer_plan["farmerFinishedCount"], 1, "农民按出完人数累计进度")
	t.eq(farmer_plan["roundWon"], false, "未达到农民胜利条件时牌局继续")
	t.eq(farmer_plan["nextSeat"], 2, "继续时跳过已出完玩家")
	t.eq(farmer_plan["turnSeat"], 2, "继续时明确下一行动座位")

	var repeated := TurnFlowPlanner.plan_finish({
		"hands": hands,
		"seat": 0,
		"finishedSeats": [0],
		"finishedOrder": [0],
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"landlordFinishedMarkers": 1,
		"farmerFinishedCount": 0,
		"landlordWinNeed": 3,
		"farmerWinNeed": 2,
		"landlordMarkerTotal": 1,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(repeated["finishedOrder"], [0], "重复完成不会重复记录名次")
	t.eq(repeated["position"], 1, "重复完成保持原名次")


static func _plan_finish_round_end(t) -> void:
	var hands := [[t.card(3)], [], [t.card(4)]]
	var farmer_win := TurnFlowPlanner.plan_finish({
		"hands": hands,
		"seat": 1,
		"finishedSeats": [],
		"finishedOrder": [],
		"landlordSeats": [0],
		"landlordEntitlements": [2, 0, 0],
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 1,
		"landlordWinNeed": 2,
		"farmerWinNeed": 2,
		"landlordMarkerTotal": 2,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(farmer_win["roundWon"], true, "农民达到人数条件时结束牌局")
	t.eq(farmer_win["winnerCamp"], "farmer", "农民胜利阵营稳定")
	t.eq(farmer_win["turnSeat"], null, "牌局结束后没有下一行动座位")

	var multi_landlord := TurnFlowPlanner.plan_finish({
		"hands": [[t.card(3)], [t.card(4)], []],
		"seat": 2,
		"finishedSeats": [],
		"finishedOrder": [],
		"landlordSeats": [0, 2],
		"landlordEntitlements": [1, 0, 2],
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 0,
		"landlordWinNeed": 3,
		"farmerWinNeed": 2,
		"landlordMarkerTotal": 3,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(multi_landlord["landlordFinishedMarkers"], 2, "多名额地主按自己的名额累计")
	t.eq(multi_landlord["roundWon"], false, "地主名额未达标时牌局继续")


static func _plan_finish_fallback_needs(t) -> void:
	var plan := TurnFlowPlanner.plan_finish({
		"hands": [[], [t.card(3)], [t.card(4)]],
		"seat": 0,
		"finishedSeats": [],
		"finishedOrder": [],
		"landlordSeats": [0],
		"landlordEntitlements": [1, 0, 0],
		"landlordFinishedMarkers": 0,
		"farmerFinishedCount": 0,
		"landlordWinNeed": 0,
		"farmerWinNeed": 0,
		"landlordMarkerTotal": 0,
		"roundMode": null,
		"modeId": "classic3",
	})
	t.eq(plan["landlordMarkerTotal"], 1, "缺失胜利门槛时补齐地主名额总数")
	t.eq(plan["landlordWinNeed"], 1, "缺失时按模式计算地主胜利门槛")
	t.eq(plan["farmerWinNeed"], 1, "缺失时按模式计算农民胜利门槛")
	t.eq(plan["roundWon"], true, "补齐门槛后正常判定地主胜利")


static func _ranks(cards: Array) -> Array:
	var result: Array = []
	for card in cards:
		result.append(int(card.rank))
	return result