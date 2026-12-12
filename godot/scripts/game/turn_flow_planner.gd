extends RefCounted
## 出牌阶段的纯轮转规划：座位轮转、不要后的牌权、出完后的终手策略与胜负计数。
##
## 本模块只读取显式输入并返回决策快照，不修改 Room、不写历史、不触发随机数。
## Room 负责应用快照、计分、结算、归档和广播。

const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const Modes = preload("res://scripts/core/modes.gd")


static func unfinished_seats(hands: Array) -> Array:
	var result: Array = []
	for seat in hands.size():
		if not hands[seat].is_empty():
			result.append(seat)
	return result


static func next_unfinished_seat(hands: Array, from_seat: int):
	var count := hands.size()
	for offset in range(1, count + 1):
		var seat := (from_seat + offset) % count
		if not hands[seat].is_empty():
			return seat
	return null


## 去掉本次打出的牌，并给出出完判定与下一家座位。
## 输入 hands 不会被修改；Room 只需应用 keptHand 与后续轮转结果。
static func plan_play(hands: Array, seat: int, cards: Array) -> Dictionary:
	var chosen: Dictionary = {}
	for card in cards:
		chosen[card.id] = true
	var kept: Array = []
	for card in hands[seat]:
		if not chosen.has(card.id):
			kept.append(card)
	var remaining_hands := hands.duplicate()
	remaining_hands[seat] = kept
	return {
		"keptHand": kept,
		"finished": kept.is_empty(),
		"nextSeat": next_unfinished_seat(remaining_hands, seat),
	}


## 处理一次“不要”。requiredPasses 达到后清空桌面牌权，并由最后出牌者
## （若已出完则由其下家）重新领出。
static func plan_pass(hands: Array, seat: int, pass_count: int, last_play_seat) -> Dictionary:
	var next_pass_count := int(pass_count) + 1
	var active_seats := unfinished_seats(hands)
	var required := FinishTrick.required_passes(active_seats, last_play_seat)
	if next_pass_count >= required:
		var leader = FinishTrick.leader_after_pass(
			active_seats,
			last_play_seat,
			func(from_seat): return next_unfinished_seat(hands, from_seat),
		)
		return {
			"activeSeats": active_seats,
			"requiredPasses": required,
			"trickEnded": true,
			"nextPassCount": 0,
			"leader": leader,
			"nextSeat": leader,
		}
	return {
		"activeSeats": active_seats,
		"requiredPasses": required,
		"trickEnded": false,
		"nextPassCount": next_pass_count,
		"leader": null,
		"nextSeat": next_unfinished_seat(hands, seat),
	}


## 出完一手后的纯决策：更新出完顺序和阵营进度，决定本局是否结束、
## 是否保留终手，以及未结束时下一家是谁。
static func plan_finish(context: Dictionary) -> Dictionary:
	var hands: Array = context.get("hands", [])
	var seat := int(context.get("seat", -1))
	var finished_seats: Array = context.get("finishedSeats", []).duplicate()
	var finished_order: Array = context.get("finishedOrder", []).duplicate()
	if not finished_seats.has(seat):
		finished_seats.append(seat)
		finished_order.append(seat)

	var landlord_seats: Array = context.get("landlordSeats", [])
	var landlord_entitlements: Array = context.get("landlordEntitlements", [])
	var is_landlord := landlord_seats.has(seat)
	var landlord_finished := int(context.get("landlordFinishedMarkers", 0))
	var farmer_finished := int(context.get("farmerFinishedCount", 0))
	var landlord_win_need := int(context.get("landlordWinNeed", 0))
	var farmer_win_need := int(context.get("farmerWinNeed", 0))
	var landlord_marker_total := int(context.get("landlordMarkerTotal", 0))

	# 与 Room 原兜底一致：门槛未在开局前算好时，只在缺少项上补齐。
	if landlord_win_need == 0 or farmer_win_need == 0:
		var total_markers := 0
		for landlord_seat in landlord_seats:
			total_markers += int(landlord_entitlements[landlord_seat])
		var farmer_count := hands.size() - landlord_seats.size()
		var mode = context.get("roundMode")
		if mode == null:
			mode = Modes.get_mode_config(context.get("modeId", "classic3"))
		var needs: Dictionary = Modes.victory_needs(mode, total_markers, farmer_count)
		landlord_marker_total = total_markers
		if landlord_win_need == 0:
			landlord_win_need = int(needs["landlordWinNeed"])
		if farmer_win_need == 0:
			farmer_win_need = int(needs["farmerWinNeed"])

	var landlord_won := false
	var farmer_won := false
	if is_landlord:
		landlord_finished += int(landlord_entitlements[seat])
		landlord_won = landlord_finished >= landlord_win_need
	else:
		farmer_finished += 1
		farmer_won = farmer_finished >= farmer_win_need

	var round_won := landlord_won or farmer_won
	var keep_last_play := bool(context.get("keepLastPlay", FinishTrick.FINISH_TRICK_POLICY["keepLastPlay"]))
	var next_seat = next_unfinished_seat(hands, seat)
	var plan: Dictionary = {
		"finishedSeats": finished_seats,
		"finishedOrder": finished_order,
		"position": finished_order.size(),
		"role": "landlord" if is_landlord else "farmer",
		"landlordFinishedMarkers": landlord_finished,
		"farmerFinishedCount": farmer_finished,
		"landlordWinNeed": landlord_win_need,
		"farmerWinNeed": farmer_win_need,
		"landlordMarkerTotal": landlord_marker_total,
		"landlordWon": landlord_won,
		"farmerWon": farmer_won,
		"roundWon": round_won,
		"winnerCamp": "landlord" if landlord_won else ("farmer" if farmer_won else null),
		"keepLastPlay": keep_last_play,
		"clearTable": not keep_last_play,
		"nextSeat": next_seat,
		"turnSeat": null if round_won else next_seat,
	}
	return plan