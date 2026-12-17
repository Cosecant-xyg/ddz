extends RefCounted
## 房间状态机：对应网页版 server.js 的 createRoom / makeRound / commitPlay / commitPass /
## finishPlayer / applySettlement / archiveRound 等纯状态逻辑（不含 HTTP/SSE 与机器人调度）。
## 字段名沿用网页版的 camelCase，方便 build_state 与前端字段一一对应。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Scoring = preload("res://scripts/core/scoring.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const Modes = preload("res://scripts/core/modes.gd")
const Seats = preload("res://scripts/core/seats.gd")
const Util = preload("res://scripts/core/util.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const Planner = preload("res://scripts/game/landlord_group_planner.gd")
const RoundSetup = preload("res://scripts/game/round_setup.gd")
const FirstPlayerPlanner = preload("res://scripts/game/first_player_planner.gd")
const TurnFlowPlanner = preload("res://scripts/game/turn_flow_planner.gd")
const RoundSettlement = preload("res://scripts/game/round_settlement.gd")
const RoundArchive = preload("res://scripts/game/round_archive.gd")
const RoomHistory = preload("res://scripts/room/room_history.gd")
const RoomChatStore = preload("res://scripts/room/room_chat_store.gd")
const LandlordPublicView = preload("res://scripts/room/landlord_public_view.gd")
const RoomLowCardLog = preload("res://scripts/room/room_low_card_log.gd")
const VictoryConditionPlanner = preload("res://scripts/room/victory_condition_planner.gd")
const RoomPlayerQueries = preload("res://scripts/room/room_player_queries.gd")
const RoomSetupLog = preload("res://scripts/room/room_setup_log.gd")
const RoomLandlordFlow = preload("res://scripts/room/room_landlord_flow.gd")

const INITIAL_SCORE := 100
const MAX_CHAT_MESSAGES := 500
const MAX_CHAT_LENGTH := 80
const HISTORY_LIMIT := 300
const LANDLORD_CARD_SELECTION_TIMEOUT_MS := 20000
const POST_LANDLORD_DECISION_TIMEOUT_MS := 5000
const AUTO_PLAY_PHASES: Array = [
	"landlordAssignment",
	"landlordCardSelection",
	"firstPlayerSelection",
	"playing",
]

var code := ""
var modeId := ""
var testMode := false
var testConfig = null
var roundMode = null
var phase := "waiting"
var round := 0
var seats: Array = []
var players: Dictionary = {}
var connections: Dictionary = {}
var hands: Array = []
var bottomCards: Array = []
var landlordGroups: Array = []
var landlordGroupPlan = null
var landlordGroupPreferences = null
var landlordSeat = null
var landlordSeats: Array = []
var landlordEntitlements: Array = []
var markerCounts: Array = []
var pendingAssignmentSeat = null
var firstPlayerCandidates: Array = []
var finishedSeats: Array = []
var finishedOrder: Array = []
var turnSeat = null
var turnDeadline := 0
var bidTurnSeat = null
var bids: Array = []
var currentCombo = null
var currentCards: Array = []
var playedCards: Array = []
var lastPlaySeat = null
var lastActionSeq := 0
var lastAction: Dictionary = {}
var passCount := 0
var winnerSeat = null
var baseScore := Scoring.BASE_SCORE
var scoreState: Dictionary = {}
var roundScore := Scoring.BASE_SCORE
var roundStartScores: Array = []
var cardsPlayed: Array = []
var bombsPlayed: Array = []
var multiplier := 1
var bombCount := 0
var giftSeq := 0
var giftEvents: Array = []
var landlordMarkerTotal := 0
var landlordWinNeed := 0
var farmerWinNeed := 0
var landlordFinishedMarkers := 0
var farmerFinishedCount := 0
var settlement = null
var chatMessages: Array = []
var history: Array = []
var historySeq := 0
var historyCursors: Dictionary = {}
var openHandSeats: Dictionary = {}
var doubleCardSeats: Dictionary = {}
var phaseDeadline := 0
var roundArchives: Array = []
var roundArchived := 0
var hostId = null
var kickedIds: Dictionary = {}
var botSerial := 0
var autoPlaySeats: Dictionary = {}
var keepAutoPlaySeats: Dictionary = {}
var autoPlayPreview = null
var autoRestartAt := 0
var setupLoggedRound := 0
var lowCardCounts: Array = []
var createdAt := 0

## AI 手牌特征（ai/evaluate.gd 的 hand_features）；置空时相关 AI 决策直接跳过。
var handFeatures: Callable = Evaluate.hand_features

var _chatSeq := 0


func _init(p_code: String = "", p_mode_id: String = "classic3") -> void:
	var mode := Modes.get_mode_config(p_mode_id)
	code = p_code
	modeId = mode["id"]
	testMode = bool(mode.get("testMode", false))
	testConfig = Modes.DEFAULT_TEST_CONFIG.duplicate() if testMode else null
	var seat_count := int(mode["playerCount"])
	seats = Util.filled(seat_count, null)
	hands = []
	for _seat in seat_count:
		hands.append([])
	landlordEntitlements = Util.filled(seat_count, 0)
	markerCounts = Util.filled(seat_count, 0)
	bids = Util.filled(seat_count, null)
	scoreState = Scoring.create_round_score(Scoring.BASE_SCORE)
	roundStartScores = Util.filled(seat_count, INITIAL_SCORE)
	cardsPlayed = Util.filled(seat_count, 0)
	bombsPlayed = Util.filled(seat_count, 0)
	lowCardCounts = Util.filled(seat_count, null)
	createdAt = now_ms()


static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


static func phase_timeout_ms(current_phase: String) -> int:
	if current_phase == "landlordCardSelection":
		return LANDLORD_CARD_SELECTION_TIMEOUT_MS
	if current_phase == "postLandlordDecision":
		return POST_LANDLORD_DECISION_TIMEOUT_MS
	return 0


static func format_score(value) -> String:
	if typeof(value) == TYPE_INT:
		return str(value)
	var number := float(value)
	if is_equal_approx(number, roundf(number)):
		return str(int(number))
	return str(snappedf(number, 0.01))


func mode_of() -> Dictionary:
	# 测试模式每局会生成一个带覆盖值的 roundMode；其它模式直接读静态配置。
	if roundMode != null:
		return roundMode
	return Modes.get_mode_config(modeId)


func resolve_round_mode() -> Dictionary:
	var base := Modes.get_mode_config(modeId)
	if not base.get("testMode", false):
		return base
	var result := Modes.normalize_test_config(testConfig if testConfig != null else Modes.DEFAULT_TEST_CONFIG, base)
	var config: Dictionary = result["config"]
	var merged := base.duplicate()
	merged["farmerHandCount"] = config["farmerHandCount"]
	merged["landlordGroupSize"] = Modes.landlord_group_size_for(base, int(config["farmerHandCount"]))
	merged["landlordWinNeed"] = config["landlordWinNeed"]
	merged["farmerWinNeed"] = null if config["farmerWinNeed"] == "auto" else config["farmerWinNeed"]
	merged["landlordCardsVisible"] = config["landlordCardsVisible"]
	merged["testConfig"] = config
	return merged


## 成员查询代理到只读模块，Room 继续作为座位表的唯一持有者。
func seat_of(player_id) -> int:
	return RoomPlayerQueries.seat_of(players, player_id)


func player_count() -> int:
	return RoomPlayerQueries.player_count(seats)


func connected_count() -> int:
	return RoomPlayerQueries.connected_count(players)


func seat_player_name(seat) -> String:
	return RoomPlayerQueries.seat_player_name(seats, players, seat)


func is_landlord_seat(seat: int) -> bool:
	return RoomPlayerQueries.is_landlord_seat(landlordSeats, seat)


func farmer_seats() -> Array:
	return RoomPlayerQueries.farmer_seats(seats, landlordSeats)


## 以下两个查询代理到纯轮转模块，保留 Room 既有调用接口。
func unfinished_seats() -> Array:
	return TurnFlowPlanner.unfinished_seats(hands)


func next_unfinished_seat(from_seat: int):
	return TurnFlowPlanner.next_unfinished_seat(hands, from_seat)


func set_landlord_seats(new_seats: Array) -> void:
	var unique: Array = []
	for seat in new_seats:
		if not unique.has(seat):
			unique.append(seat)
	unique.sort()
	landlordSeats = unique
	landlordSeat = unique[0] if unique.size() > 0 else null


func push_history(text: String, event = null) -> void:
	var result := RoomHistory.append(history, historySeq, now_ms(), round, text, event, HISTORY_LIMIT)
	history = result["entries"]
	historySeq = int(result["seq"])


func add_simulated_users() -> int:
	var added := 0
	var seat := 0
	while seat < seats.size() and player_count() < int(mode_of()["playerCount"]):
		if seats[seat] == null or seats[seat] == "":
			botSerial += 1
			# 统一为“模拟用户 1/2/...”，序列只增不减，避免同名。
			var name := "模拟用户 %d" % botSerial
			var id := "bot-%s-%d" % [code, botSerial]
			seats[seat] = id
			players[id] = {
				"id": id,
				"name": name,
				"seat": seat,
				"connected": true,
				"isBot": true,
				"score": INITIAL_SCORE,
				"joinedAt": now_ms(),
			}
			push_history("%s 加入了房间" % name)
			added += 1
		seat += 1
	return added


func prune_chat_messages() -> void:
	# 兼容旧调用：聊天保留至退出房间，不再按时间清理。
	chatMessages = RoomChatStore.prune(chatMessages)


func push_chat_message(player: Dictionary, text: String) -> void:
	var result := RoomChatStore.append(
		chatMessages, _chatSeq, player, text, now_ms(), 0, MAX_CHAT_MESSAGES
	)
	chatMessages = result["entries"]
	_chatSeq = int(result["seq"])


func reset_round_scoring() -> void:
	openHandSeats = {}
	doubleCardSeats = {}
	phaseDeadline = 0
	baseScore = Scoring.BASE_SCORE
	scoreState = Scoring.create_round_score(Scoring.BASE_SCORE)
	roundScore = Scoring.BASE_SCORE
	multiplier = 1
	bombCount = 0
	landlordMarkerTotal = 0
	landlordWinNeed = 0
	farmerWinNeed = 0
	landlordFinishedMarkers = 0
	farmerFinishedCount = 0
	settlement = null


func apply_settlement(p_winner_seat: int):
	if landlordSeats.is_empty():
		return null
	var remaining_cards: Array = []
	for seat in seats.size():
		remaining_cards.append(hands[seat].size())
	var current_scores: Array = []
	var has_players: Array = []
	var seat_names: Array = []
	for seat in seats.size():
		var player = Seats.player_at(self, seat)
		current_scores.append(player["score"] if player != null else INITIAL_SCORE)
		has_players.append(player != null)
		seat_names.append(seat_player_name(seat))
	var built := RoundSettlement.build({
		"winnerSeat": p_winner_seat,
		"landlordSeats": landlordSeats,
		"playerIds": seats,
		"seatNames": seat_names,
		"poolScore": scoreState["total"],
		"finishedOrder": finishedOrder,
		"cardsPlayed": cardsPlayed,
		"remainingCards": remaining_cards,
		"baseScore": baseScore,
		"multiplier": multiplier,
		"bombCount": bombCount,
		"startScores": roundStartScores,
		"currentScores": current_scores,
		"hasPlayers": has_players,
	})
	if built.is_empty():
		return null
	var settlement_snapshot: Dictionary = built["settlement"]
	var deltas: Array = settlement_snapshot["deltas"]
	for seat in seats.size():
		var player = Seats.player_at(self, seat)
		if player != null:
			var current = player["score"] if Util.is_number(player["score"]) else INITIAL_SCORE
			player["score"] = float(current) + float(deltas[seat])
	settlement = settlement_snapshot
	push_history(built["historyText"], built["historyEvent"])
	return settlement


func remaining_hands_snapshot() -> Array:
	return RoundArchive.build_remaining_hands(seats, hands, players, landlordSeats)


## 每局结束时保存一份完整快照，供“历史对局”逐页查看；只保存已结束的对局。
func archive_round():
	if phase != "ended" or round == 0:
		return null
	if roundArchived == round:
		return null
	var archive := RoundArchive.build({
		"round": round,
		"archivedAt": now_ms(),
		"mode": mode_of(),
		"winnerSeat": winnerSeat,
		"settlement": settlement,
		"seats": seats,
		"hands": hands,
		"players": players,
		"landlordSeats": landlordSeats,
		"landlordEntitlements": landlordEntitlements,
		"cardsPlayed": cardsPlayed,
		"bombsPlayed": bombsPlayed,
		"finishedOrder": finishedOrder,
		"history": history,
		"historyLimit": HISTORY_LIMIT,
		"initialScore": INITIAL_SCORE,
	})
	roundArchives.append(archive)
	roundArchived = round
	return archive


func pending_group_picks(seat: int) -> int:
	var claimed := 0
	for group in landlordGroups:
		if group["claimedBy"] == seat:
			claimed += 1
	return maxi(0, int(landlordEntitlements[seat]) - claimed)


func cards_visible() -> bool:
	return roundMode == null or roundMode.get("landlordCardsVisible") != false


func begin_landlord_card_selection() -> void:
	phase = "landlordCardSelection"
	phaseDeadline = 0
	pendingAssignmentSeat = null
	landlordGroupPlan = build_ai_landlord_group_plan()
	var names: PackedStringArray = []
	for seat in landlordSeats:
		names.append(seat_player_name(seat))
	var joined := "、".join(names)
	push_history(
		"地主确定为 %s，全部地主牌已翻开，请地主按标记数量选牌" % joined
		if cards_visible()
		else "地主确定为 %s，地主牌保持隐藏，请地主盲选一组" % joined
	)


## 开局结束（进入 playing 前）记录所有玩家身份与地主选组牌面，用于完整复盘。
func log_round_setup() -> void:
	if setupLoggedRound == round:
		return
	setupLoggedRound = round
	var result := RoomSetupLog.build({
		"seats": seats,
		"players": players,
		"landlordSeats": landlordSeats,
		"landlordEntitlements": landlordEntitlements,
		"landlordGroups": landlordGroups,
		"cardsVisible": cards_visible(),
		"nameFor": Callable(self, "seat_player_name"),
	})
	push_history(result["text"], result["event"])

## 玩家剩余牌首次进入/变化到 1~2 张时记录一次，避免每次过牌重复刷屏。
func record_low_card_changes() -> void:
	var names: Array = []
	var roles: Array = []
	for seat in seats.size():
		var player = players.get(seats[seat]) if seats[seat] != null and seats[seat] != "" else null
		names.append(str(player["name"]) if player != null else seat_player_name(seat))
		roles.append("地主" if is_landlord_seat(seat) else "农民")
	var result := RoomLowCardLog.collect_changes(seats, hands, lowCardCounts, names, roles)
	lowCardCounts = result["counts"]
	for event in result["events"]:
		push_history("%s（%s）剩余 %d 张牌" % [
			event["name"], event["role"], int(event["count"]),
		], {
			"type": "lowCards",
			"seat": event["seat"],
			"name": event["name"],
			"role": event["role"],
			"count": event["count"],
		})


## 地主 AI 查询代理到只读流程模块。
func _landlord_bots() -> Array:
	return RoomLandlordFlow.landlord_bots(self)


func _all_landlords_are_bots() -> bool:
	return RoomLandlordFlow.all_landlords_are_bots(self)


## 具体计算在 game/landlord_group_planner.gd；这里保留聚合根上下文接口。
func _landlord_planner_context() -> Dictionary:
	return RoomLandlordFlow.planner_context(self)


func _apply_landlord_plan(result: Dictionary):
	if result.get("plan") == null:
		return null
	landlordGroupPreferences = result["preferences"]
	record_ai_landlord_preferences(
		result["preferences"],
		result["assignment"],
		str(result["reason"]),
	)
	return result["plan"]


func build_multi_ai_landlord_group_plan():
	return _apply_landlord_plan(Planner.build_multi_group_plan(_landlord_planner_context()))


func build_ai_landlord_group_plan():
	return _apply_landlord_plan(Planner.build_plan(_landlord_planner_context()))


## 与 prepare_first_player 共用“地主到下一地主之间农民数最多”的判定。
func landlord_gap_info() -> Dictionary:
	return Planner.landlord_gap_info(landlordSeats, seats.size())


func choose_by_first_player_priority(first_candidate: int, second_candidate: int) -> int:
	return Planner.choose_by_first_player_priority(landlord_gap_info(), first_candidate, second_candidate)


func record_ai_landlord_preferences(preferences: Array, assignment: Array, reason: String) -> void:
	var formatted := Planner.format_preference_history(preferences, assignment, reason)
	push_history(formatted["text"], formatted["event"])



func start_playing(first_seat: int) -> void:
	phase = "playing"
	phaseDeadline = 0
	turnSeat = first_seat
	turnDeadline = 0
	firstPlayerCandidates = []
	currentCombo = null
	currentCards = []
	playedCards = []
	lastPlaySeat = null
	lastAction = {}
	passCount = 0
	log_round_setup()
	push_history("由 %s 首次出牌" % seat_player_name(first_seat))


func landlord_first_player_advantage(seat: int) -> Dictionary:
	return Planner.landlord_first_player_advantage(handFeatures, hands[seat], seat)


func begin_post_landlord_decision() -> void:
	phase = "postLandlordDecision"
	phaseDeadline = 0
	turnSeat = null
	turnDeadline = 0
	bidTurnSeat = null
	currentCombo = null
	currentCards = []
	lastPlaySeat = null
	passCount = 0
	firstPlayerCandidates = []
	setup_victory_conditions()
	push_history("请所有玩家在 5 秒内选择加倍卡或明牌，超时默认不加倍、不明牌")
	log_round_setup()


func finish_post_landlord_decision(timed_out: bool = false) -> bool:
	if phase != "postLandlordDecision":
		return false
	phaseDeadline = 0
	if timed_out:
		push_history("加倍/明牌询问超时，未选择玩家默认不加倍、不明牌")
	prepare_first_player()
	return true


func prepare_first_player() -> void:
	var decision := FirstPlayerPlanner.decide({
		"landlordSeats": landlordSeats,
		"seatCount": seats.size(),
		"hands": hands,
		"allLandlordsAreBots": _all_landlords_are_bots(),
		"handFeatures": handFeatures,
	})
	firstPlayerCandidates = decision["candidates"]

	if decision["decision"] == "startPlaying":
		var first := int(decision["firstSeat"])
		if decision["source"] == "aiAdvantage":
			var detail_parts: PackedStringArray = []
			for item in decision["advantages"]:
				detail_parts.append("%s 优势 %d（%d 手，%d 炸，高牌 %d）" % [
					seat_player_name(int(item["seat"])),
					roundi(float(item["score"])),
					int(item["moves"]),
					int(item["bombs"]),
					int(item["highCards"]),
				])
			push_history("地主到下一地主的农民数相同，%d 名 AI 地主按各自手牌计算先手优势：%s；由 %s 先出" % [
				landlordSeats.size(),
				"；".join(detail_parts),
				seat_player_name(first),
			])
		start_playing(first)
		return

	phase = "firstPlayerSelection"
	turnSeat = null
	turnDeadline = 0
	var names: PackedStringArray = []
	for seat in firstPlayerCandidates:
		names.append(seat_player_name(seat))
	push_history("地主到下一地主之间的农民数相同，请地主决定由 %s 中的哪一位先出" % "、".join(names))

func make_round() -> void:
	openHandSeats = {}
	doubleCardSeats = {}
	phaseDeadline = 0
	if phase == "ended":
		archive_round()
	var base_mode := Modes.get_mode_config(modeId)
	var mode := resolve_round_mode()
	roundMode = mode if base_mode.get("testMode", false) else null
	var seat_count := int(mode["playerCount"])
	# “保持 AI 托管”跨局保留：新一局重新挂回托管名单（仅在线真人）。
	for seat in keepAutoPlaySeats.keys():
		var player = Seats.player_at(self, seat)
		if player != null and player.get("connected", false) and not player.get("isBot", false):
			autoPlaySeats[seat] = true
		else:
			keepAutoPlaySeats.erase(seat)
	winnerSeat = null
	turnDeadline = 0
	set_landlord_seats([])
	reset_round_scoring()
	roundStartScores = []
	for player_id in seats:
		var player = players.get(player_id) if (player_id != null and player_id != "") else null
		roundStartScores.append(player["score"] if (player != null and Util.is_number(player["score"])) else INITIAL_SCORE)
	cardsPlayed = Util.filled(seat_count, 0)
	bombsPlayed = Util.filled(seat_count, 0)
	currentCombo = null
	currentCards = []
	playedCards = []
	lastPlaySeat = null
	lastAction = {}
	passCount = 0
	bids = Util.filled(seat_count, null)
	bottomCards = []
	landlordGroups = []
	landlordGroupPlan = null
	landlordGroupPreferences = null
	landlordEntitlements = Util.filled(seat_count, 0)
	markerCounts = Util.filled(seat_count, 0)
	pendingAssignmentSeat = null
	firstPlayerCandidates = []
	finishedSeats = []
	finishedOrder = []
	setupLoggedRound = 0
	lowCardCounts = Util.filled(seat_count, null)
	round += 1
	roundArchived = 0

	var setup := RoundSetup.create_round(mode, seat_count)
	phase = str(setup["phaseHint"])
	hands = setup["hands"]
	bottomCards = setup["bottomCards"]
	landlordGroups = setup["landlordGroups"]
	markerCounts = setup["markerCounts"]
	landlordEntitlements = setup["landlordEntitlements"]
	set_landlord_seats(setup["landlordSeats"])
	bidTurnSeat = setup["bidTurnSeat"]
	turnSeat = setup["turnSeat"]
	pendingAssignmentSeat = setup["pendingAssignmentSeat"]

	if not bool(setup["markerFlow"]):
		push_history("第 %d 局开始，%s 先叫分" % [round, seat_player_name(bidTurnSeat)])
		return

	push_history("第 %d 局开始，%s，每人先发 %d 张，地主标记牌已亮明" % [round, str(mode["name"]), int(mode["farmerHandCount"])])
	turnDeadline = 0
	if phase == "landlordAssignment":
		push_history("%s 获得 %d 张地主标记牌，可指定无标记玩家成为地主，或自己保留全部地主名额" % [
			seat_player_name(pendingAssignmentSeat),
			int(markerCounts[pendingAssignmentSeat]),
		])
	else:
		begin_landlord_card_selection()

func reset_to_waiting() -> void:
	openHandSeats = {}
	doubleCardSeats = {}
	phaseDeadline = 0
	roundMode = null
	var seat_count := int(mode_of()["playerCount"])
	phase = "waiting"
	hands = []
	for _seat in seat_count:
		hands.append([])
	bottomCards = []
	landlordGroups = []
	roundMode = null
	landlordGroupPlan = null
	landlordGroupPreferences = null
	set_landlord_seats([])
	landlordEntitlements = Util.filled(seat_count, 0)
	markerCounts = Util.filled(seat_count, 0)
	pendingAssignmentSeat = null
	firstPlayerCandidates = []
	finishedSeats = []
	finishedOrder = []
	setupLoggedRound = 0
	lowCardCounts = Util.filled(seat_count, null)
	reset_round_scoring()
	turnSeat = null
	turnDeadline = 0
	bidTurnSeat = null
	bids = Util.filled(seat_count, null)
	currentCombo = null
	currentCards = []
	playedCards = []
	cardsPlayed = Util.filled(seat_count, 0)
	bombsPlayed = Util.filled(seat_count, 0)
	roundStartScores = []
	for player_id in seats:
		var player = players.get(player_id) if (player_id != null and player_id != "") else null
		roundStartScores.append(player["score"] if (player != null and Util.is_number(player["score"])) else INITIAL_SCORE)
	lastPlaySeat = null
	lastAction = {}
	passCount = 0
	winnerSeat = null


func resolve_bidding() -> void:
	var max_bid := 0
	for bid in bids:
		max_bid = maxi(max_bid, 0 if bid == null else int(bid))
	if max_bid == 0:
		push_history("无人叫分，重新发牌")
		make_round()
		return

	var landlord_seat := 0
	for seat in bids.size():
		if bids[seat] != null and int(bids[seat]) == max_bid:
			landlord_seat = seat
			break
	set_landlord_seats([landlord_seat])
	landlordEntitlements[landlord_seat] = 1
	landlordGroups[0]["claimedBy"] = landlord_seat
	hands[landlord_seat].append_array(bottomCards)
	Cards.sort_cards(hands[landlord_seat])
	push_history("%s 叫到 %d 分，成为地主，拿到底牌" % [seat_player_name(landlord_seat), max_bid])
	begin_post_landlord_decision()


func setup_victory_conditions() -> void:
	var mode := mode_of()
	var needs := VictoryConditionPlanner.calculate(mode, landlordSeats, landlordEntitlements, seats.size())
	landlordMarkerTotal = int(needs["landlordMarkerTotal"])
	landlordWinNeed = int(needs["landlordWinNeed"])
	farmerWinNeed = int(needs["farmerWinNeed"])
	landlordFinishedMarkers = 0
	farmerFinishedCount = 0
	push_history("胜利条件：地主需 %d 个名额，农民需 %d 人出完%s" % [
		landlordWinNeed,
		farmerWinNeed,
		"（测试模式）" if mode.get("testMode", false) else "",
	])


func finish_player(seat: int) -> void:
	var decision := TurnFlowPlanner.plan_finish({
		"hands": hands,
		"seat": seat,
		"finishedSeats": finishedSeats,
		"finishedOrder": finishedOrder,
		"landlordSeats": landlordSeats,
		"landlordEntitlements": landlordEntitlements,
		"landlordFinishedMarkers": landlordFinishedMarkers,
		"farmerFinishedCount": farmerFinishedCount,
		"landlordWinNeed": landlordWinNeed,
		"farmerWinNeed": farmerWinNeed,
		"landlordMarkerTotal": landlordMarkerTotal,
		"modeId": modeId,
		"roundMode": roundMode,
		"keepLastPlay": FinishTrick.FINISH_TRICK_POLICY["keepLastPlay"],
	})
	finishedSeats = decision["finishedSeats"]
	finishedOrder = decision["finishedOrder"]
	landlordFinishedMarkers = decision["landlordFinishedMarkers"]
	farmerFinishedCount = decision["farmerFinishedCount"]
	landlordWinNeed = decision["landlordWinNeed"]
	farmerWinNeed = decision["farmerWinNeed"]
	landlordMarkerTotal = decision["landlordMarkerTotal"]

	var name := seat_player_name(seat)
	push_history("%s 已出完手牌，成为第 %d 名出完玩家" % [name, decision["position"]], {
		"type": "finish",
		"seat": seat,
		"name": name,
		"role": "地主" if decision["role"] == "landlord" else "农民",
		"position": decision["position"],
	})

	if decision["roundWon"]:
		phase = "ended"
		winnerSeat = seat
		turnSeat = null
		turnDeadline = 0
		push_history("%s 达到胜利条件，%s 本局获胜" % [
			"地主阵营" if decision["landlordWon"] else "农民阵营",
			name,
		])
		apply_settlement(seat)
		archive_round()
		return

	turnDeadline = 0
	var next_seat = decision["nextSeat"]
	if decision["clearTable"]:
		currentCombo = null
		currentCards = []
		lastPlaySeat = null
		passCount = 0
		turnSeat = next_seat
		push_history("对局尚未结束，由 %s 重新领出任意合法牌型" % seat_player_name(next_seat))
		return
	# 保留最后一手：其他玩家仍可按正常规则接牌；一圈都不要时由下家领出。
	passCount = 0
	turnSeat = next_seat
	push_history("%s 已出完，最后一手保留在桌面；其余玩家可继续接牌，全部不要时由 %s 领出" % [
		name,
		seat_player_name(next_seat),
	])


func use_double_card(player: Dictionary) -> void:
	var seat := int(player["seat"])
	doubleCardSeats[seat] = true
	record_last_action("doubleCard", seat)
	var score_effect := Scoring.apply_double_card_multiplier(scoreState)
	roundScore = scoreState["total"]
	multiplier = scoreState["multiplier"]
	push_history("%s 使用加倍卡，倍率 ×2，当前倍率 x%s，本局总分 %s" % [
		str(player["name"]),
		format_score(multiplier),
		format_score(roundScore),
	], {
		"type": "doubleCard",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if is_landlord_seat(seat) else "农民",
		"factor": score_effect["factor"],
		"multiplier": multiplier,
		"roundScore": roundScore,
	})


func declare_open_hand(player: Dictionary) -> void:
	var seat := int(player["seat"])
	openHandSeats[seat] = true
	record_last_action("openHand", seat)
	var score_effect := Scoring.apply_open_hand_multiplier(scoreState)
	roundScore = scoreState["total"]
	multiplier = scoreState["multiplier"]
	push_history("%s 选择明牌，倍率 ×2，当前倍率 x%s，本局总分 %s" % [
		str(player["name"]),
		format_score(multiplier),
		format_score(roundScore),
	], {
		"type": "openHand",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if is_landlord_seat(seat) else "农民",
		"factor": score_effect["factor"],
		"multiplier": multiplier,
		"roundScore": roundScore,
	})


func record_last_action(action_type: String, seat: int, extra: Dictionary = {}) -> void:
	lastActionSeq += 1
	lastAction = {
		"seq": lastActionSeq,
		"type": action_type,
		"seat": seat,
		"round": round,
	}
	for key in extra.keys():
		lastAction[key] = extra[key]


func commit_play(player: Dictionary, cards: Array, combo: Dictionary) -> void:
	turnDeadline = 0
	var seat := int(player["seat"])
	var play_plan := TurnFlowPlanner.plan_play(hands, seat, cards)
	hands[seat] = play_plan["keptHand"]
	currentCombo = combo
	currentCards = Cards.clone_cards(cards)
	playedCards.append_array(Cards.clone_cards(cards))
	cardsPlayed[seat] = int(cardsPlayed[seat]) + cards.size()
	lastPlaySeat = seat
	record_last_action("play", seat)
	passCount = 0
	var score_effect := Scoring.apply_play_score(scoreState, combo)
	roundScore = scoreState["total"]
	multiplier = scoreState["multiplier"]
	push_history("%s 出了 %s：%s" % [str(player["name"]), str(combo["label"]), Cards.format_cards(cards)], {
		"type": "play",
		"seat": seat,
		"name": player["name"],
		"role": "地主" if is_landlord_seat(seat) else "农民",
		"comboLabel": combo["label"],
		"cardText": Cards.format_cards(cards),
	})
	if combo["type"] == "bomb":
		bombCount += 1
		bombsPlayed[seat] = int(bombsPlayed[seat]) + 1
		push_history("%s 触发 ×%s，当前倍率 x%s，本局总分 %s" % [
			str(combo["label"]),
			format_score(score_effect["factor"]),
			format_score(multiplier),
			format_score(roundScore),
		])
	elif score_effect["added"]:
		push_history("%s +%s 分，本局总分 %s" % [
			str(combo["label"]),
			format_score(score_effect["added"]),
			format_score(roundScore),
		])
	record_low_card_changes()

	if play_plan["finished"]:
		finish_player(seat)
	else:
		turnSeat = play_plan["nextSeat"]


func commit_pass(player: Dictionary, reason: String = "") -> void:
	turnDeadline = 0
	var seat := int(player["seat"])
	record_last_action("pass", seat)
	var pass_plan := TurnFlowPlanner.plan_pass(hands, seat, passCount, lastPlaySeat)
	passCount = pass_plan["nextPassCount"]
	push_history("%s %s" % [
		str(player["name"]),
		reason if not reason.is_empty() else "选择不要",
	])
	if pass_plan["trickEnded"]:
		currentCombo = null
		currentCards = []
		turnSeat = pass_plan["leader"]
		push_history("其余 %d 家都不要，轮到 %s 重新出牌" % [
			pass_plan["requiredPasses"],
			seat_player_name(pass_plan["leader"]),
		])
	else:
		turnSeat = pass_plan["nextSeat"]


func claim_landlord_group(seat: int, group: Dictionary) -> void:
	group["claimedBy"] = seat
	hands[seat].append_array(group["cards"])
	Cards.sort_cards(hands[seat])
	push_history("%s 选择了第 %d 组地主牌" % [seat_player_name(seat), int(str(group["id"]).split("-")[1])])
	var all_claimed := true
	for item in landlordGroups:
		if item["claimedBy"] == null:
			all_claimed = false
			break
	if all_claimed:
		begin_post_landlord_decision()


func can_beat_current(combo) -> bool:
	# 一圈都不要后牌权已清空，此时任何合法牌型都可以自由领出。
	if currentCombo == null or currentCombo.is_empty():
		return true
	if lastPlaySeat != null and finishedSeats.has(lastPlaySeat):
		return FinishTrick.can_beat_finished_play(combo, currentCombo, Combo.can_beat)
	return Combo.can_beat(combo, currentCombo)


func public_landlord_groups(viewer_seat: int = -1) -> Array:
	return LandlordPublicView.public_groups(phase, landlordGroups, cards_visible(), viewer_seat)


func public_bottom_cards(viewer_seat: int = -1) -> Array:
	return LandlordPublicView.public_bottom_cards(public_landlord_groups(viewer_seat))


## consume=false 只预览历史增量，不推进游标；仅真正发给客户端时消费。
func history_delta(viewer_id, consume: bool = true) -> Dictionary:
	var result := RoomHistory.delta(history, historySeq, historyCursors, viewer_id, round)
	if consume:
		historyCursors = result["cursors"]
		historyCursors[viewer_id] = historySeq
	return { "entries": result["entries"], "reset": result["reset"] }
