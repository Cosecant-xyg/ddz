extends RefCounted
## 机器人回合规划：只判断当前机器人行动者并选择兜底牌。
##
## 本模块只读取 Room 快照，不修改牌局、计时器、历史或广播。
## ServerTickController 负责真实调度、业务执行和信号发送。

const Cards = preload("res://scripts/core/cards.gd")
const Util = preload("res://scripts/core/util.gd")
const Room = preload("res://scripts/room/room.gd")


static func _seat_player(room: Room, seat: int) -> Variant:
	var player_id = room.seats[seat] if seat >= 0 and seat < room.seats.size() else null
	if player_id == null or player_id == "":
		return null
	return room.players.get(player_id)


## 返回当前阶段应行动的机器人玩家；真人拥有决策优先权时返回 null。
static func current_bot_turn_player(room: Room) -> Variant:
	var candidate_seats: Array = []
	match room.phase:
		"landlordAssignment":
			candidate_seats = [room.pendingAssignmentSeat]
		"landlordCardSelection":
			# 1 真人 + 1 AI：真人优先，AI 必须等所有真人地主选完。
			var human_pending := false
			for seat in room.landlordSeats:
				if room.pending_group_picks(int(seat)) <= 0:
					continue
				var candidate: Variant = _seat_player(room, int(seat))
				if candidate != null and not bool(candidate.get("isBot", false)):
					human_pending = true
					break
			if human_pending:
				return null
			for seat in room.landlordSeats:
				if room.pending_group_picks(int(seat)) > 0:
					candidate_seats.append(int(seat))
		"firstPlayerSelection":
			# 只要地主里有真人，就由真人决定首家；AI 不抢答。
			for seat in room.landlordSeats:
				var landlord: Variant = _seat_player(room, int(seat))
				if landlord != null and not bool(landlord.get("isBot", false)):
					return null
			for seat in room.landlordSeats:
				candidate_seats.append(int(seat))
		"bidding":
			candidate_seats = [room.bidTurnSeat]
		"playing":
			candidate_seats = [room.turnSeat]

	for seat in candidate_seats:
		if seat == null or int(seat) < 0:
			continue
		var player: Variant = _seat_player(room, int(seat))
		if player != null and bool(player.get("isBot", false)):
			return player
	return null


## 兜底出牌：领出最小单张，或压过当前单张的最小单张。
static func choose_bot_card(room: Room, seat: int) -> Variant:
	var hand: Array = room.hands[seat] if seat >= 0 and seat < room.hands.size() else []
	if room.currentCombo == null or room.currentCombo.is_empty():
		return _lowest_single_above(hand, -1)
	if room.currentCombo.get("type") != "single":
		return null
	return _lowest_single_above(hand, int(Util.default(room.currentCombo.get("mainRank"), 0)))


static func _lowest_single_above(cards: Array, min_rank: int) -> Variant:
	var best = null
	var best_weight := 999999
	for card in cards:
		if int(card.rank) <= min_rank:
			continue
		var weight := int(card.rank) * 10 + Cards.suit_order(card.suit)
		if weight < best_weight:
			best_weight = weight
			best = card
	return best
