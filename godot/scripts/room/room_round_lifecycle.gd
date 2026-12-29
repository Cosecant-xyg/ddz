extends RefCounted
## 回合生命周期：发牌重置、叫分落定、地主牌选择、胜利条件、加倍明牌询问与先手准备。
## 只编排阶段切换，具体发牌/规则/AI 决策由既有纯规划器提供。

const Cards = preload("res://scripts/core/cards.gd")
const Modes = preload("res://scripts/core/modes.gd")
const Seats = preload("res://scripts/core/seats.gd")
const Util = preload("res://scripts/core/util.gd")
const RoundSetup = preload("res://scripts/game/round_setup.gd")
const FirstPlayerPlanner = preload("res://scripts/game/first_player_planner.gd")
const VictoryConditionPlanner = preload("res://scripts/room/victory_condition_planner.gd")


static func begin_landlord_card_selection(room) -> void:
	room.phase = "landlordCardSelection"
	room.phaseDeadline = 0
	room.pendingAssignmentSeat = null
	room.landlordGroupPlan = room.build_ai_landlord_group_plan()
	var names: PackedStringArray = []
	for seat in room.landlordSeats:
		names.append(room.seat_player_name(seat))
	var joined := "、".join(names)
	room.push_history(
		"地主确定为 %s，全部地主牌已翻开，请地主按标记数量选牌" % joined
		if room.cards_visible()
		else "地主确定为 %s，地主牌保持隐藏，请地主盲选一组" % joined
	)


static func start_playing(room, first_seat: int) -> void:
	# 地主选组完成后再记录，包含底牌。
	room.roundInitialHands = []
	for hand in room.hands:
		room.roundInitialHands.append(Cards.cards_to_dicts(hand))
	room.phase = "playing"
	room.phaseDeadline = 0
	room.turnSeat = first_seat
	room.turnDeadline = 0
	room.firstPlayerCandidates = []
	room.currentCombo = null
	room.currentCards = []
	room.playedCards = []
	room.lastPlaySeat = null
	room.lastAction = {}
	room.passCount = 0
	room.log_round_setup()
	room.push_history("由 %s 首次出牌" % room.seat_player_name(first_seat))


static func begin_post_landlord_decision(room) -> void:
	room.phase = "postLandlordDecision"
	room.phaseDeadline = 0
	room.turnSeat = null
	room.turnDeadline = 0
	room.bidTurnSeat = null
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.passCount = 0
	room.firstPlayerCandidates = []
	setup_victory_conditions(room)
	room.push_history("请所有玩家在 5 秒内选择加倍卡或明牌，超时默认不加倍、不明牌")
	room.log_round_setup()


static func finish_post_landlord_decision(room, timed_out: bool = false) -> bool:
	if room.phase != "postLandlordDecision":
		return false
	room.phaseDeadline = 0
	if timed_out:
		room.push_history("加倍/明牌询问超时，未选择玩家默认不加倍、不明牌")
	prepare_first_player(room)
	return true


static func prepare_first_player(room) -> void:
	var decision := FirstPlayerPlanner.decide({
		"landlordSeats": room.landlordSeats,
		"seatCount": room.seats.size(),
		"hands": room.hands,
		"allLandlordsAreBots": room._all_landlords_are_bots(),
		"handFeatures": room.handFeatures,
	})
	room.firstPlayerCandidates = decision["candidates"]

	if decision["decision"] == "startPlaying":
		var first := int(decision["firstSeat"])
		if decision["source"] == "aiAdvantage":
			var detail_parts: PackedStringArray = []
			for item in decision["advantages"]:
				detail_parts.append("%s 优势 %d（%d 手，%d 炸，高牌 %d）" % [
					room.seat_player_name(int(item["seat"])),
					roundi(float(item["score"])),
					int(item["moves"]),
					int(item["bombs"]),
					int(item["highCards"]),
				])
			room.push_history("地主到下一地主的农民数相同，%d 名 AI 地主按各自手牌计算先手优势：%s；由 %s 先出" % [
				room.landlordSeats.size(),
				"；".join(detail_parts),
				room.seat_player_name(first),
			])
		start_playing(room, first)
		return

	room.phase = "firstPlayerSelection"
	room.turnSeat = null
	room.turnDeadline = 0
	var names: PackedStringArray = []
	for seat in room.firstPlayerCandidates:
		names.append(room.seat_player_name(seat))
	room.push_history("地主到下一地主之间的农民数相同，请地主决定由 %s 中的哪一位先出" % "、".join(names))


static func set_non_host_ready(room, ready: bool) -> void:
	for player_id in room.seats:
		if player_id == null or player_id == "":
			continue
		if room.hostId != null and room.hostId == player_id:
			continue
		var player = room.players.get(player_id)
		if player == null or bool(player.get("isBot", false)):
			continue
		player["ready"] = ready


static func make_round(room) -> void:
	room.openHandSeats = {}
	room.doubleCardSeats = {}
	room.phaseDeadline = 0
	if room.phase == "ended":
		room.archive_round()
	var base_mode := Modes.get_mode_config(room.modeId)
	var mode: Dictionary = room.resolve_round_mode()
	room.roundMode = mode if base_mode.get("testMode", false) else null
	var seat_count := int(mode["playerCount"])
	# “保持 AI 托管”跨局保留：新一局重新挂回托管名单（仅在线真人）。
	for seat in room.keepAutoPlaySeats.keys():
		var player = Seats.player_at(room, seat)
		if player != null and player.get("connected", false) and not player.get("isBot", false):
			room.autoPlaySeats[seat] = true
		else:
			room.keepAutoPlaySeats.erase(seat)
	room.winnerSeat = null
	set_non_host_ready(room, false)
	room.turnDeadline = 0
	room.set_landlord_seats([])
	room.reset_round_scoring()
	room.roundStartScores = []
	for player_id in room.seats:
		var player = room.players.get(player_id) if (player_id != null and player_id != "") else null
		room.roundStartScores.append(player["score"] if (player != null and Util.is_number(player["score"])) else room.INITIAL_SCORE)
	room.cardsPlayed = Util.filled(seat_count, 0)
	room.bombsPlayed = Util.filled(seat_count, 0)
	room.currentCombo = null
	room.currentCards = []
	room.playedCards = []
	room.lastPlaySeat = null
	room.lastAction = {}
	room.passCount = 0
	room.bids = Util.filled(seat_count, null)
	room.bottomCards = []
	room.landlordGroups = []
	room.landlordGroupPlan = null
	room.landlordGroupPreferences = null
	room.landlordEntitlements = Util.filled(seat_count, 0)
	room.markerCounts = Util.filled(seat_count, 0)
	room.pendingAssignmentSeat = null
	room.firstPlayerCandidates = []
	room.finishedSeats = []
	room.finishedOrder = []
	room.setupLoggedRound = 0
	room.lowCardCounts = Util.filled(seat_count, null)
	room.round += 1
	room.roundArchived = 0

	var setup := RoundSetup.create_round(mode, seat_count)
	room.phase = str(setup["phaseHint"])
	room.hands = setup["hands"]
	room.roundInitialHands = []
	room.bottomCards = setup["bottomCards"]
	room.landlordGroups = setup["landlordGroups"]
	room.markerCounts = setup["markerCounts"]
	room.landlordEntitlements = setup["landlordEntitlements"]
	room.set_landlord_seats(setup["landlordSeats"])
	room.bidTurnSeat = setup["bidTurnSeat"]
	room.turnSeat = setup["turnSeat"]
	room.pendingAssignmentSeat = setup["pendingAssignmentSeat"]

	if not bool(setup["markerFlow"]):
		room.push_history("第 %d 局开始，%s 先叫分" % [room.round, room.seat_player_name(room.bidTurnSeat)])
		return

	room.push_history("第 %d 局开始，%s，每人先发 %d 张，地主标记牌已亮明" % [room.round, str(mode["name"]), int(mode["farmerHandCount"])])
	room.turnDeadline = 0
	if room.phase == "landlordAssignment":
		room.push_history("%s 获得 %d 张地主标记牌，可指定无标记玩家成为地主，或自己保留全部地主名额" % [
			room.seat_player_name(room.pendingAssignmentSeat),
			int(room.markerCounts[room.pendingAssignmentSeat]),
		])
	else:
		begin_landlord_card_selection(room)


static func reset_to_waiting(room) -> void:
	room.openHandSeats = {}
	room.doubleCardSeats = {}
	room.phaseDeadline = 0
	room.roundMode = null
	var seat_count := int(room.mode_of()["playerCount"])
	room.phase = "waiting"
	room.hands = []
	for _seat in seat_count:
		room.hands.append([])
	room.bottomCards = []
	room.landlordGroups = []
	room.roundMode = null
	room.landlordGroupPlan = null
	room.landlordGroupPreferences = null
	room.set_landlord_seats([])
	room.landlordEntitlements = Util.filled(seat_count, 0)
	room.markerCounts = Util.filled(seat_count, 0)
	room.pendingAssignmentSeat = null
	room.firstPlayerCandidates = []
	room.finishedSeats = []
	room.finishedOrder = []
	room.setupLoggedRound = 0
	room.lowCardCounts = Util.filled(seat_count, null)
	room.reset_round_scoring()
	room.turnSeat = null
	room.turnDeadline = 0
	room.bidTurnSeat = null
	room.bids = Util.filled(seat_count, null)
	room.currentCombo = null
	room.currentCards = []
	room.playedCards = []
	room.cardsPlayed = Util.filled(seat_count, 0)
	room.bombsPlayed = Util.filled(seat_count, 0)
	room.roundStartScores = []
	for player_id in room.seats:
		var player = room.players.get(player_id) if (player_id != null and player_id != "") else null
		room.roundStartScores.append(player["score"] if (player != null and Util.is_number(player["score"])) else room.INITIAL_SCORE)
	room.lastPlaySeat = null
	room.lastAction = {}
	room.passCount = 0
	room.winnerSeat = null
	set_non_host_ready(room, true)


static func resolve_bidding(room) -> void:
	var max_bid := 0
	for bid in room.bids:
		max_bid = maxi(max_bid, 0 if bid == null else int(bid))
	if max_bid == 0:
		room.push_history("无人叫分，重新发牌")
		make_round(room)
		return

	var landlord_seat := 0
	for seat in room.bids.size():
		if room.bids[seat] != null and int(room.bids[seat]) == max_bid:
			landlord_seat = seat
			break
	room.set_landlord_seats([landlord_seat])
	room.landlordEntitlements[landlord_seat] = 1
	room.landlordGroups[0]["claimedBy"] = landlord_seat
	room.hands[landlord_seat].append_array(room.bottomCards)
	Cards.sort_cards(room.hands[landlord_seat])
	room.push_history("%s 叫到 %d 分，成为地主，拿到底牌" % [room.seat_player_name(landlord_seat), max_bid])
	begin_post_landlord_decision(room)


static func setup_victory_conditions(room) -> void:
	var mode: Dictionary = room.mode_of()
	var needs := VictoryConditionPlanner.calculate(mode, room.landlordSeats, room.landlordEntitlements, room.seats.size())
	room.landlordMarkerTotal = int(needs["landlordMarkerTotal"])
	room.landlordWinNeed = int(needs["landlordWinNeed"])
	room.farmerWinNeed = int(needs["farmerWinNeed"])
	room.landlordFinishedMarkers = 0
	room.farmerFinishedCount = 0
	room.push_history("胜利条件：地主需 %d 个名额，农民需 %d 人出完%s" % [
		room.landlordWinNeed,
		room.farmerWinNeed,
		"（测试模式）" if mode.get("testMode", false) else "",
	])
