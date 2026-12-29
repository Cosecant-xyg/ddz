extends RefCounted
## 回合动作事务：出牌、不要、出完收尾与地主选组。
## 负责一次性写回 Room 状态；牌型比较与回合规划仍委托纯 TurnFlowPlanner / FinishTrick。

const Cards = preload("res://scripts/core/cards.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const TurnFlowPlanner = preload("res://scripts/game/turn_flow_planner.gd")
const RoomScoringFlow = preload("res://scripts/room/room_scoring_flow.gd")
const RoomRoundLifecycle = preload("res://scripts/room/room_round_lifecycle.gd")


static func finish_player(room, seat: int) -> void:
	var decision := TurnFlowPlanner.plan_finish({
		"hands": room.hands,
		"seat": seat,
		"finishedSeats": room.finishedSeats,
		"finishedOrder": room.finishedOrder,
		"landlordSeats": room.landlordSeats,
		"landlordEntitlements": room.landlordEntitlements,
		"landlordFinishedMarkers": room.landlordFinishedMarkers,
		"farmerFinishedCount": room.farmerFinishedCount,
		"landlordWinNeed": room.landlordWinNeed,
		"farmerWinNeed": room.farmerWinNeed,
		"landlordMarkerTotal": room.landlordMarkerTotal,
		"modeId": room.modeId,
		"roundMode": room.roundMode,
		"keepLastPlay": FinishTrick.FINISH_TRICK_POLICY["keepLastPlay"],
	})
	room.finishedSeats = decision["finishedSeats"]
	room.finishedOrder = decision["finishedOrder"]
	room.landlordFinishedMarkers = decision["landlordFinishedMarkers"]
	room.farmerFinishedCount = decision["farmerFinishedCount"]
	room.landlordWinNeed = decision["landlordWinNeed"]
	room.farmerWinNeed = decision["farmerWinNeed"]
	room.landlordMarkerTotal = decision["landlordMarkerTotal"]

	var name: String = room.seat_player_name(seat)
	room.push_history("%s 已出完手牌，成为第 %d 名出完玩家" % [name, decision["position"]], {
		"type": "finish",
		"seat": seat,
		"name": name,
		"role": "地主" if decision["role"] == "landlord" else "农民",
		"position": decision["position"],
	})

	if decision["roundWon"]:
		room.phase = "ended"
		room.winnerSeat = seat
		room.turnSeat = null
		room.turnDeadline = 0
		room.push_history("%s 达到胜利条件，%s 本局获胜" % [
			"地主阵营" if decision["landlordWon"] else "农民阵营",
			name,
		])
		room.apply_settlement(seat)
		room.archive_round()
		RoomRoundLifecycle.set_non_host_ready(room, true)
		return

	room.turnDeadline = 0
	var next_seat = decision["nextSeat"]
	if decision["clearTable"]:
		room.currentCombo = null
		room.currentCards = []
		room.lastPlaySeat = null
		room.passCount = 0
		room.turnSeat = next_seat
		room.push_history("对局尚未结束，由 %s 重新领出任意合法牌型" % room.seat_player_name(next_seat))
		return
	# 保留最后一手：其他玩家仍可按正常规则接牌；一圈都不要时由下家领出。
	room.passCount = 0
	room.turnSeat = next_seat
	room.push_history("%s 已出完，最后一手保留在桌面；其余玩家可继续接牌，全部不要时由 %s 领出" % [
		name,
		room.seat_player_name(next_seat),
	])


static func commit_play(room, player: Dictionary, cards: Array, combo: Dictionary) -> void:
	room.turnDeadline = 0
	var seat := int(player["seat"])
	var play_plan := TurnFlowPlanner.plan_play(room.hands, seat, cards)
	room.hands[seat] = play_plan["keptHand"]
	room.currentCombo = combo
	room.currentCards = Cards.clone_cards(cards)
	room.playedCards.append_array(Cards.clone_cards(cards))
	room.cardsPlayed[seat] = int(room.cardsPlayed[seat]) + cards.size()
	room.lastPlaySeat = seat
	room.record_last_action("play", seat)
	room.passCount = 0
	var score_effect := RoomScoringFlow.apply_play_score(room, combo)
	room.push_history("%s 出了 %s：%s" % [str(player["name"]), str(combo["label"]), Cards.format_cards(cards)], {
		"type": "play",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if room.is_landlord_seat(seat) else "农民",
		"comboLabel": combo["label"],
		"cardText": Cards.format_cards(cards),
		"cards": Cards.cards_to_dicts(cards),
	})
	if combo["type"] == "bomb":
		room.bombCount += 1
		room.bombsPlayed[seat] = int(room.bombsPlayed[seat]) + 1
		room.push_history("%s 触发 ×%s，当前倍率 x%s，本局总分 %s" % [
			str(combo["label"]),
			room.format_score(score_effect["factor"]),
			room.format_score(room.multiplier),
			room.format_score(room.roundScore),
		])
	elif score_effect["added"]:
		room.push_history("%s +%s 分，本局总分 %s" % [
			str(combo["label"]),
			room.format_score(score_effect["added"]),
			room.format_score(room.roundScore),
		])
	room.record_low_card_changes()

	if play_plan["finished"]:
		finish_player(room, seat)
	else:
		room.turnSeat = play_plan["nextSeat"]


static func commit_pass(room, player: Dictionary, reason: String = "") -> void:
	room.turnDeadline = 0
	var seat := int(player["seat"])
	room.record_last_action("pass", seat)
	var pass_plan := TurnFlowPlanner.plan_pass(room.hands, seat, room.passCount, room.lastPlaySeat)
	room.passCount = pass_plan["nextPassCount"]
	room.push_history("%s %s" % [
		str(player["name"]),
		reason if not reason.is_empty() else "选择不要",
	], {
		"type": "pass",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if room.is_landlord_seat(seat) else "农民",
	})
	if pass_plan["trickEnded"]:
		room.currentCombo = null
		room.currentCards = []
		room.turnSeat = pass_plan["leader"]
		room.push_history("其余 %d 家都不要，轮到 %s 重新出牌" % [
			pass_plan["requiredPasses"],
			room.seat_player_name(pass_plan["leader"]),
		])
	else:
		room.turnSeat = pass_plan["nextSeat"]


static func claim_landlord_group(room, seat: int, group: Dictionary) -> void:
	group["claimedBy"] = seat
	room.hands[seat].append_array(group["cards"])
	Cards.sort_cards(room.hands[seat])
	room.push_history("%s 选择了第 %d 组地主牌" % [room.seat_player_name(seat), int(str(group["id"]).split("-")[1])])
	var all_claimed := true
	for item in room.landlordGroups:
		if item["claimedBy"] == null:
			all_claimed = false
			break
	if all_claimed:
		room.begin_post_landlord_decision()
