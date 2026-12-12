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

const INITIAL_SCORE := 100
const CHAT_VISIBLE_MS := 10000
const MAX_CHAT_MESSAGES := 24
const MAX_CHAT_LENGTH := 80
const HISTORY_LIMIT := 300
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


func seat_of(player_id) -> int:
	var player = players.get(player_id)
	return int(player["seat"]) if player != null else -1


func player_count() -> int:
	var total := 0
	for player_id in seats:
		if player_id != null and player_id != "":
			total += 1
	return total


func connected_count() -> int:
	var total := 0
	for player in players.values():
		if player.get("connected", false):
			total += 1
	return total


func seat_player_name(seat) -> String:
	if seat == null or typeof(seat) != TYPE_INT or seat < 0 or seat >= seats.size():
		return "空位"
	var player_id = seats[seat]
	if player_id == null or player_id == "":
		return "空位"
	var player = players.get(player_id)
	return str(player["name"]) if player != null else "空位"


func is_landlord_seat(seat: int) -> bool:
	return landlordSeats.has(seat)


func farmer_seats() -> Array:
	var result: Array = []
	for seat in seats.size():
		if not is_landlord_seat(seat):
			result.append(seat)
	return result


func unfinished_seats() -> Array:
	var result: Array = []
	for seat in seats.size():
		if hands[seat].size() > 0:
			result.append(seat)
	return result


func next_unfinished_seat(from_seat: int):
	var count := seats.size()
	for offset in range(1, count + 1):
		var seat := (from_seat + offset) % count
		if hands[seat].size() > 0:
			return seat
	return null


func set_landlord_seats(new_seats: Array) -> void:
	var unique: Array = []
	for seat in new_seats:
		if not unique.has(seat):
			unique.append(seat)
	unique.sort()
	landlordSeats = unique
	landlordSeat = unique[0] if unique.size() > 0 else null


func push_history(text: String, event = null) -> void:
	historySeq += 1
	var entry := {
		"seq": historySeq,
		"ts": now_ms(),
		"round": round,
		"text": text,
	}
	if event != null:
		entry["event"] = event
	history.append(entry)
	if history.size() > HISTORY_LIMIT:
		history = history.slice(history.size() - HISTORY_LIMIT)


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
	var now := now_ms()
	var kept: Array = []
	for message in chatMessages:
		if int(message["expiresAt"]) > now:
			kept.append(message)
	chatMessages = kept


func push_chat_message(player: Dictionary, text: String) -> void:
	var now := now_ms()
	prune_chat_messages()
	_chatSeq += 1
	chatMessages.append({
		"id": "chat-%d-%d" % [now, _chatSeq],
		"ts": now,
		"expiresAt": now + CHAT_VISIBLE_MS,
		"seat": player["seat"],
		"playerId": player["id"],
		"name": player["name"],
		"text": text,
	})
	if chatMessages.size() > MAX_CHAT_MESSAGES:
		chatMessages = chatMessages.slice(chatMessages.size() - MAX_CHAT_MESSAGES)


func reset_round_scoring() -> void:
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
	var landlord_won := is_landlord_seat(p_winner_seat)
	var landlords := landlordSeats.duplicate()
	var farmers := farmer_seats()
	var winner_seats := landlords if landlord_won else farmers
	var loser_seats := farmers if landlord_won else landlords
	var remaining_cards: Array = []
	for seat in seats.size():
		remaining_cards.append(hands[seat].size())
	var result := Scoring.compute_settlement({
		"poolScore": scoreState["total"],
		"seatCount": seats.size(),
		"winnerSeats": winner_seats,
		"loserSeats": loser_seats,
		"finishedOrder": finishedOrder,
		"cardsPlayed": cardsPlayed,
		"remainingCards": remaining_cards,
	})
	var deltas: Array = result["deltas"]
	var start_scores := roundStartScores.duplicate()
	var player_ids := seats.duplicate()
	var end_scores: Array = []
	for seat in seats.size():
		var player = Seats.player_at(self, seat)
		end_scores.append(player["score"] if player != null else INITIAL_SCORE)
	for seat in seats.size():
		var player = Seats.player_at(self, seat)
		if player != null:
			var current = player["score"] if Util.is_number(player["score"]) else INITIAL_SCORE
			player["score"] = float(current) + float(deltas[seat])
			end_scores[seat] = player["score"]

	settlement = {
		"winnerSeat": p_winner_seat,
		"landlordWon": landlord_won,
		"baseScore": baseScore,
		"multiplier": multiplier,
		"bombCount": bombCount,
		"unitScore": result["poolScore"],
		"poolScore": result["poolScore"],
		"deltas": deltas,
		"winnerWeights": result["winnerWeights"],
		"loserWeights": result["loserWeights"],
		"finishBonus": result["finishBonus"],
		"cardsPlayed": cardsPlayed.duplicate(),
		"finishedOrder": finishedOrder.duplicate(),
		"playerIds": player_ids,
		"startScores": start_scores,
		"endScores": end_scores,
	}

	var summary_parts: PackedStringArray = []
	for seat in deltas.size():
		var delta: float = float(deltas[seat])
		summary_parts.append("%s %s%s" % [
			seat_player_name(seat),
			"+" if delta >= 0 else "",
			format_score(delta),
		])
	push_history(
		"本局结算：本局总分 %s，倍率 x%s，%s，%s" % [
			format_score(result["poolScore"]),
			format_score(multiplier),
			"地主阵营获胜" if landlord_won else "农民阵营获胜",
			"，".join(summary_parts),
		],
		{
			"type": "victory",
			"camp": "地主" if landlord_won else "农民",
			"winnerSeat": p_winner_seat,
			"name": seat_player_name(p_winner_seat),
			"unitScore": result["poolScore"],
		}
	)
	return settlement


func remaining_hands_snapshot() -> Array:
	var result: Array = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "" or hands[seat].is_empty():
			continue
		var player = players.get(player_id)
		result.append({
			"seat": seat,
			"name": str(player["name"]) if player != null else seat_player_name(seat),
			"role": "地主" if is_landlord_seat(seat) else "农民",
			"isBot": bool(player != null and player.get("isBot", false)),
			"cards": Cards.clone_cards(hands[seat]),
		})
	return result


## 每局结束时保存一份完整快照，供“历史对局”逐页查看；只保存已结束的对局。
func archive_round():
	if phase != "ended" or round == 0:
		return null
	if roundArchived == round:
		return null
	var events: Array = []
	for entry in history:
		if int(entry["round"]) == round:
			events.append({
				"ts": entry["ts"],
				"round": entry["round"],
				"text": entry["text"],
				"event": entry.get("event", null),
			})
	if events.size() > HISTORY_LIMIT:
		events = events.slice(events.size() - HISTORY_LIMIT)
	var mode := mode_of()
	var archived_players: Array = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var player = players.get(player_id)
		var participated := false
		if settlement != null and settlement.get("playerIds") != null:
			participated = settlement["playerIds"][seat] == player_id
		archived_players.append({
			"id": player_id,
			"seat": seat,
			"name": str(player["name"]) if player != null else seat_player_name(seat),
			"role": "地主" if is_landlord_seat(seat) else "农民",
			"entitlement": int(landlordEntitlements[seat]) if landlordEntitlements[seat] != null else 0,
			"isBot": bool(player != null and player.get("isBot", false)),
			"score": player["score"] if (player != null and Util.is_number(player["score"])) else INITIAL_SCORE,
			"roundStartScore": settlement["startScores"][seat] if participated else (player["score"] if player != null else INITIAL_SCORE),
			"roundDelta": settlement["deltas"][seat] if participated else null,
			"cardsPlayed": settlement["cardsPlayed"][seat] if participated else int(cardsPlayed[seat]),
			"bombsPlayed": int(bombsPlayed[seat]),
			"finishBonus": settlement["finishBonus"][seat] if participated else 0,
			"remainingCards": hands[seat].size(),
			"finishedPosition": finishedOrder.find(seat) + 1 if finishedOrder.has(seat) else null,
		})
	var archive := {
		"round": round,
		"archivedAt": now_ms(),
		"mode": {
			"id": mode["id"],
			"name": mode["name"],
			"playerCount": mode["playerCount"],
			"deckCount": mode["deckCount"],
			"landlordSlots": mode["landlordSlots"],
			"farmerHandCount": mode["farmerHandCount"],
			"landlordGroupSize": mode["landlordGroupSize"],
		},
		"winnerSeat": winnerSeat,
		"winnerCamp": ("landlord" if settlement["landlordWon"] else "farmer") if settlement != null else null,
		"settlement": settlement.duplicate(true) if settlement != null else null,
		"players": archived_players,
		"events": events,
		"remainingHands": remaining_hands_snapshot(),
		"historyText": events.map(func(entry): return str(entry["text"])),
	}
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
	var setup_players: Array = []
	var player_parts: PackedStringArray = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var player = players.get(player_id)
		var entitlement := int(landlordEntitlements[seat])
		setup_players.append({
			"seat": seat,
			"name": str(player["name"]) if player != null else seat_player_name(seat),
			"role": "地主" if is_landlord_seat(seat) else "农民",
			"entitlement": entitlement,
		})
		player_parts.append("%s（%s%s）" % [
			str(player["name"]) if player != null else seat_player_name(seat),
			"地主" if is_landlord_seat(seat) else "农民",
			("×%d" % entitlement) if entitlement > 1 else "",
		])
	var visible := cards_visible()
	var group_items: Array = []
	var group_parts: PackedStringArray = []
	for index in landlordGroups.size():
		var group: Dictionary = landlordGroups[index]
		var seat = group["claimedBy"]
		var name = null if seat == null else seat_player_name(seat)
		group_items.append({
			"groupId": group["id"],
			"index": index + 1,
			"seat": seat,
			"name": name,
			"role": null if seat == null else ("地主" if is_landlord_seat(seat) else "农民"),
			"cards": Cards.clone_cards(group["cards"]) if visible else [],
		})
		group_parts.append("%s 第%d组：%s" % [
			name if name != null else "未选择",
			index + 1,
			Cards.format_cards(group["cards"]) if visible else "已隐藏",
		])
	push_history("开局身份：%s；地主牌：%s" % ["、".join(player_parts), "；".join(group_parts)], {
		"type": "setup",
		"players": setup_players,
		"landlordGroups": group_items,
	})


## 玩家剩余牌首次进入/变化到 1~2 张时记录一次，避免每次过牌重复刷屏。
func record_low_card_changes() -> void:
	if lowCardCounts.size() != seats.size():
		lowCardCounts = Util.filled(seats.size(), null)
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var count: int = hands[seat].size()
		if count > 0 and count <= 2:
			if lowCardCounts[seat] != count:
				lowCardCounts[seat] = count
				var player = players.get(player_id)
				var name := str(player["name"]) if player != null else seat_player_name(seat)
				var role := "地主" if is_landlord_seat(seat) else "农民"
				push_history("%s（%s）剩余 %d 张牌" % [name, role, count], {
					"type": "lowCards",
					"seat": seat,
					"name": name,
					"role": role,
					"count": count,
				})
		elif count > 2:
			lowCardCounts[seat] = null


func _landlord_bots() -> Array:
	var result: Array = []
	for seat in landlordSeats:
		var player = Seats.player_at(self, seat)
		result.append(player)
	return result


func _all_landlords_are_bots() -> bool:
	for player in _landlord_bots():
		if player == null or not player.get("isBot", false):
			return false
	return true


## 4 地主 / 4 组（以及未来不等组）的通用 AI 选组。
## 具体计算已移到 scripts/game/landlord_group_planner.gd；这里只负责提供快照和写入历史。
func _landlord_planner_context() -> Dictionary:
	var names: Array = []
	for seat in seats.size():
		names.append(seat_player_name(seat))
	return {
		"landlordSeats": landlordSeats,
		"landlordGroups": landlordGroups,
		"landlordEntitlements": landlordEntitlements,
		"hands": hands,
		"cardsVisible": cards_visible(),
		"allLandlordsAreBots": _all_landlords_are_bots(),
		"handFeatures": handFeatures,
		"seatNames": names,
		"gapInfo": landlord_gap_info(),
	}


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
	turnSeat = first_seat
	turnDeadline = 0
	firstPlayerCandidates = []
	currentCombo = null
	currentCards = []
	playedCards = []
	lastPlaySeat = null
	passCount = 0
	log_round_setup()
	push_history("由 %s 首次出牌" % seat_player_name(first_seat))


func landlord_first_player_advantage(seat: int) -> Dictionary:
	return Planner.landlord_first_player_advantage(handFeatures, hands[seat], seat)


func prepare_first_player() -> void:
	setup_victory_conditions()
	firstPlayerCandidates = landlord_gap_info()["candidates"]

	if firstPlayerCandidates.size() == 1:
		start_playing(firstPlayerCandidates[0])
		return

	# 全部地主都是 AI：各自按自己手牌计算先手优势，优势大的一方先出。
	if landlordSeats.size() > 1 and _all_landlords_are_bots() and handFeatures.is_valid():
		var advantages: Array = Planner.rank_first_player_advantages(
			landlordSeats,
			hands,
			handFeatures,
		)
		var first := int(advantages[0]["seat"])
		var detail_parts: PackedStringArray = []
		for item in advantages:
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

	if not mode["markerFlow"]:
		var deck := Cards.shuffle(Cards.create_deck(int(mode["deckCount"])))
		phase = "bidding"
		bottomCards = deck.slice(51)
		landlordGroups = [{ "id": "group-1", "cards": bottomCards, "claimedBy": null }]
		hands = [
			Cards.sort_cards(deck.slice(0, 17)),
			Cards.sort_cards(deck.slice(17, 34)),
			Cards.sort_cards(deck.slice(34, 51)),
		]
		bidTurnSeat = Cards.random_int(seat_count)
		turnSeat = bidTurnSeat
		push_history("第 %d 局开始，%s 先叫分" % [round, seat_player_name(bidTurnSeat)])
		return

	var full_deck := Cards.shuffle(Cards.create_deck(int(mode["deckCount"])))
	var group_size := int(mode["landlordGroupSize"])
	var landlord_card_count := int(mode["landlordSlots"]) * group_size
	var landlord_cards := full_deck.slice(0, landlord_card_count)
	var remaining := full_deck.slice(landlord_card_count)
	landlordGroups = []
	for index in int(mode["landlordSlots"]):
		landlordGroups.append({
			"id": "group-%d" % (index + 1),
			"cards": Cards.sort_cards_desc(landlord_cards.slice(index * group_size, (index + 1) * group_size)),
			"claimedBy": null,
		})
	bottomCards = []
	for group in landlordGroups:
		bottomCards.append_array(group["cards"])

	var marker_ids: Dictionary = {}
	for card in Cards.shuffle(remaining).slice(0, int(mode["landlordSlots"])):
		marker_ids[card.id] = true
	for card in remaining:
		if marker_ids.has(card.id):
			card.isLandlordMarker = true
	var dealt := Cards.shuffle(remaining)
	var farmer_hand_count := int(mode["farmerHandCount"])
	hands = []
	for seat in seat_count:
		hands.append(Cards.sort_cards(dealt.slice(seat * farmer_hand_count, (seat + 1) * farmer_hand_count)))
	markerCounts = []
	for hand in hands:
		var count := 0
		for card in hand:
			if card.isLandlordMarker:
				count += 1
		markerCounts.append(count)
	landlordEntitlements = markerCounts.duplicate()
	var marked_seats: Array = []
	for seat in seat_count:
		if int(markerCounts[seat]) > 0:
			marked_seats.append(seat)
	set_landlord_seats(marked_seats)
	bidTurnSeat = null
	turnSeat = null
	push_history("第 %d 局开始，%s，每人先发 %d 张，地主标记牌已亮明" % [round, str(mode["name"]), farmer_hand_count])

	turnDeadline = 0
	if marked_seats.size() == 1 and int(markerCounts[marked_seats[0]]) > 1:
		pendingAssignmentSeat = marked_seats[0]
		phase = "landlordAssignment"
		push_history("%s 获得 %d 张地主标记牌，可指定无标记玩家成为地主，或自己保留全部地主名额" % [
			seat_player_name(marked_seats[0]),
			int(markerCounts[marked_seats[0]]),
		])
	else:
		begin_landlord_card_selection()


func reset_to_waiting() -> void:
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
	setup_victory_conditions()
	phase = "playing"
	turnSeat = landlord_seat
	turnDeadline = 0
	currentCombo = null
	currentCards = []
	lastPlaySeat = null
	passCount = 0
	push_history("%s 叫到 %d 分，成为地主，拿到底牌" % [seat_player_name(landlord_seat), max_bid])
	log_round_setup()


func setup_victory_conditions() -> void:
	var total_markers := 0
	for seat in landlordSeats:
		total_markers += int(landlordEntitlements[seat])
	var farmer_count := seats.size() - landlordSeats.size()
	var mode := mode_of()
	var needs := Modes.victory_needs(mode, total_markers, farmer_count)
	landlordMarkerTotal = total_markers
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
	if not finishedSeats.has(seat):
		finishedSeats.append(seat)
		finishedOrder.append(seat)
	var name := seat_player_name(seat)
	var role := "地主" if is_landlord_seat(seat) else "农民"
	push_history("%s 已出完手牌，成为第 %d 名出完玩家" % [name, finishedOrder.size()], {
		"type": "finish",
		"seat": seat,
		"name": name,
		"role": role,
		"position": finishedOrder.size(),
	})

	# 胜利阈值应在进入 playing 前算好；这里只做兜底，不重置已累计的进度。
	if landlordWinNeed == 0 or farmerWinNeed == 0:
		var total_markers := 0
		for landlord_seat in landlordSeats:
			total_markers += int(landlordEntitlements[landlord_seat])
		var needs := Modes.victory_needs(mode_of(), total_markers, seats.size() - landlordSeats.size())
		landlordMarkerTotal = total_markers
		if landlordWinNeed == 0:
			landlordWinNeed = int(needs["landlordWinNeed"])
		if farmerWinNeed == 0:
			farmerWinNeed = int(needs["farmerWinNeed"])

	var landlord_won := false
	var farmer_won := false
	if is_landlord_seat(seat):
		landlordFinishedMarkers += int(landlordEntitlements[seat])
		landlord_won = landlordFinishedMarkers >= landlordWinNeed
	else:
		farmerFinishedCount += 1
		farmer_won = farmerFinishedCount >= farmerWinNeed

	if landlord_won or farmer_won:
		phase = "ended"
		winnerSeat = seat
		turnSeat = null
		turnDeadline = 0
		push_history("%s 达到胜利条件，%s 本局获胜" % [
			"地主阵营" if landlord_won else "农民阵营",
			name,
		])
		apply_settlement(seat)
		archive_round()
		return

	var next_seat = next_unfinished_seat(seat)
	turnDeadline = 0
	if not FinishTrick.FINISH_TRICK_POLICY["keepLastPlay"]:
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


func commit_play(player: Dictionary, cards: Array, combo: Dictionary) -> void:
	turnDeadline = 0
	var seat := int(player["seat"])
	var chosen: Dictionary = {}
	for card in cards:
		chosen[card.id] = true
	var kept: Array = []
	for card in hands[seat]:
		if not chosen.has(card.id):
			kept.append(card)
	hands[seat] = kept
	currentCombo = combo
	currentCards = Cards.clone_cards(cards)
	playedCards.append_array(Cards.clone_cards(cards))
	cardsPlayed[seat] = int(cardsPlayed[seat]) + cards.size()
	lastPlaySeat = seat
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

	if hands[seat].is_empty():
		finish_player(seat)
	else:
		turnSeat = next_unfinished_seat(seat)


func commit_pass(player: Dictionary, reason: String = "") -> void:
	turnDeadline = 0
	passCount += 1
	push_history("%s %s" % [
		str(player["name"]),
		reason if not reason.is_empty() else "选择不要",
	])
	var active_seats := unfinished_seats()
	var required := FinishTrick.required_passes(active_seats, lastPlaySeat)
	if passCount >= required:
		var leader = FinishTrick.leader_after_pass(active_seats, lastPlaySeat, func(seat): return next_unfinished_seat(seat))
		currentCombo = null
		currentCards = []
		passCount = 0
		turnSeat = leader
		push_history("其余 %d 家都不要，轮到 %s 重新出牌" % [required, seat_player_name(leader)])
	else:
		turnSeat = next_unfinished_seat(int(player["seat"]))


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
		prepare_first_player()


func can_beat_current(combo) -> bool:
	# 一圈都不要后牌权已清空，此时任何合法牌型都可以自由领出。
	if currentCombo == null or currentCombo.is_empty():
		return true
	if lastPlaySeat != null and finishedSeats.has(lastPlaySeat):
		return FinishTrick.can_beat_finished_play(combo, currentCombo, Combo.can_beat)
	return Combo.can_beat(combo, currentCombo)


func public_landlord_groups(viewer_seat: int = -1) -> Array:
	if phase == "waiting" or landlordGroups.is_empty():
		return []
	var visible := cards_visible()
	var selection_phase := phase == "landlordCardSelection" or phase == "firstPlayerSelection"
	var after_claim := phase == "playing" or phase == "ended"
	var result: Array = []
	for group in landlordGroups:
		# 可见模式下，选组前就公开各组牌；隐藏模式下，只有认领者在本局开始后能看到自己那组。
		var revealed := (selection_phase or after_claim) if visible \
			else (after_claim and group["claimedBy"] != null and int(group["claimedBy"]) == viewer_seat)
		var cards: Array = []
		if revealed:
			cards = Cards.clone_cards(group["cards"])
		else:
			for index in group["cards"].size():
				cards.append({ "id": "hidden-%s-%d" % [str(group["id"]), index], "hidden": true })
		result.append({
			"id": group["id"],
			"claimedBy": group["claimedBy"],
			"cards": cards,
		})
	return result


func public_bottom_cards(viewer_seat: int = -1) -> Array:
	var result: Array = []
	for group in public_landlord_groups(viewer_seat):
		result.append_array(group["cards"])
	return result


func history_delta(viewer_id) -> Dictionary:
	var cursor = historyCursors.get(viewer_id)
	var oldest := int(history[0]["seq"]) if history.size() > 0 else historySeq + 1
	var reset: bool = cursor == null or int(cursor) < oldest - 1
	historyCursors[viewer_id] = historySeq
	var entries: Array = []
	for entry in history:
		if int(entry["round"]) != round:
			continue
		if reset or int(entry["seq"]) > int(cursor):
			entries.append(entry)
	return { "entries": entries, "reset": reset }
