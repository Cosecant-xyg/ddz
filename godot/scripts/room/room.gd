extends RefCounted
## 房间状态机：开局、叫分、出牌、结算与归档等状态逻辑（不含网络传输与机器人调度）。
## 状态字段采用 camelCase，与 build_state 快照及客户端字段一一对应。

const Combo = preload("res://scripts/core/combo.gd")
const Scoring = preload("res://scripts/core/scoring.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const Modes = preload("res://scripts/core/modes.gd")
const Seats = preload("res://scripts/core/seats.gd")
const Util = preload("res://scripts/core/util.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const Planner = preload("res://scripts/game/landlord_group_planner.gd")
const TurnFlowPlanner = preload("res://scripts/game/turn_flow_planner.gd")
const RoomEventLog = preload("res://scripts/room/room_event_log.gd")
const LandlordPublicView = preload("res://scripts/room/landlord_public_view.gd")
const RoomMembership = preload("res://scripts/room/room_membership.gd")
const RoomSettlementFlow = preload("res://scripts/room/room_settlement_flow.gd")
const RoomScoringFlow = preload("res://scripts/room/room_scoring_flow.gd")
const RoomRoundLifecycle = preload("res://scripts/room/room_round_lifecycle.gd")
const RoomTurnTransaction = preload("res://scripts/room/room_turn_transaction.gd")
const RoomLandlordFlow = preload("res://scripts/room/room_landlord_flow.gd")

const INITIAL_SCORE := 100
const MAX_CHAT_MESSAGES := 500
const MAX_CHAT_LENGTH := 80
const HISTORY_LIMIT := 300
const DEFAULT_SERVER_REPLAY_LIMIT := 2000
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
var replayLimit := DEFAULT_SERVER_REPLAY_LIMIT
var replayFavorites: Dictionary = {}
var replayRevision := 0
var aiOnlyMode := false
var spectatorIds: Dictionary = {}
var spectatorViews: Dictionary = {}
var spectatorRequests: Dictionary = {}
var spectatorDeniedUntil: Dictionary = {}
var hostId = null
var kickedIds: Dictionary = {}
var botSerial := 0
var autoPlaySeats: Dictionary = {}
var keepAutoPlaySeats: Dictionary = {}
var autoPlayPreview = null
var autoRestartAt := 0
var setupLoggedRound := 0
var roundInitialHands: Array = []
var lowCardCounts: Array = []
var createdAt := 0
var lastActivityAt := 0
var scope := "standalone"
var houseId := ""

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
	lastActivityAt = createdAt


static func now_ms() -> int:
	return int(Time.get_unix_time_from_system() * 1000.0)


static func phase_timeout_ms(current_phase: String) -> int:
	if current_phase == "landlordCardSelection":
		return LANDLORD_CARD_SELECTION_TIMEOUT_MS
	if current_phase == "postLandlordDecision":
		return POST_LANDLORD_DECISION_TIMEOUT_MS
	return 0


static func format_score(value) -> String:
	return RoomScoringFlow.format_score(value)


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
	return RoomMembership.seat_of(self, player_id)


func player_count() -> int:
	return RoomMembership.player_count(self)


func connected_count() -> int:
	return RoomMembership.connected_count(self)


func seat_player_name(seat) -> String:
	return RoomMembership.seat_player_name(self, seat)


func is_landlord_seat(seat: int) -> bool:
	return RoomMembership.is_landlord_seat(self, seat)


func farmer_seats() -> Array:
	return RoomMembership.farmer_seats(self)


## 以下两个查询代理到纯轮转模块，保留 Room 既有调用接口。
func unfinished_seats() -> Array:
	return TurnFlowPlanner.unfinished_seats(hands)


func next_unfinished_seat(from_seat: int):
	return TurnFlowPlanner.next_unfinished_seat(hands, from_seat)


func set_landlord_seats(new_seats: Array) -> void:
	RoomMembership.set_landlord_seats(self, new_seats)


func push_history(text: String, event = null) -> void:
	RoomEventLog.push_history(self, text, event)


func add_simulated_users(level: String = "classic") -> int:
	return RoomMembership.add_simulated_users(self, level)


func prune_chat_messages() -> void:
	# 兼容旧调用：聊天保留至退出房间，不再按时间清理。
	RoomEventLog.prune_chat_messages(self)


func push_chat_message(player: Dictionary, text: String) -> void:
	RoomEventLog.push_chat_message(self, player, text)


func reset_round_scoring() -> void:
	RoomScoringFlow.reset_round_scoring(self)


func apply_settlement(p_winner_seat: int):
	return RoomSettlementFlow.apply_settlement(self, p_winner_seat)


func remaining_hands_snapshot() -> Array:
	return RoomSettlementFlow.remaining_hands_snapshot(self)


func archive_round():
	return RoomSettlementFlow.archive_round(self)


func append_round_archive(archive: Dictionary) -> void:
	if archive.is_empty():
		return
	roundArchives.append(archive)
	_trim_round_archives()
	replayRevision += 1


func toggle_archive_favorite(archive_id: String, favorite: bool) -> bool:
	if archive_id.is_empty():
		return false
	for archive in roundArchives:
		if typeof(archive) == TYPE_DICTIONARY and str(archive.get("archiveId", "")) == archive_id:
			archive["favorite"] = favorite
			if favorite:
				replayFavorites[archive_id] = true
			else:
				replayFavorites.erase(archive_id)
			replayRevision += 1
			return true
	return false


func _trim_round_archives() -> void:
	var retained: Array = []
	var ordinary: Array = []
	for archive in roundArchives:
		if typeof(archive) != TYPE_DICTIONARY:
			continue
		var archive_id := str(archive.get("archiveId", ""))
		var favorite := bool(archive.get("favorite", false)) or replayFavorites.has(archive_id)
		archive["favorite"] = favorite
		if favorite:
			retained.append(archive)
		else:
			ordinary.append(archive)
	var keep_count := maxi(0, replayLimit - retained.size())
	if ordinary.size() > keep_count:
		ordinary = ordinary.slice(ordinary.size() - keep_count)
	retained.append_array(ordinary)
	retained.sort_custom(func(a, b) -> bool:
		return int(a.get("round", 0)) < int(b.get("round", 0))
	)
	roundArchives = retained


func is_pure_ai_match() -> bool:
	var mode := mode_of()
	if not aiOnlyMode or phase == "waiting" or player_count() < int(mode.get("playerCount", seats.size())):
		return false
	for player in players.values():
		if typeof(player) != TYPE_DICTIONARY or not bool(player.get("isBot", false)):
			return false
	return true


func create_spectator_request(spectator_id: String) -> Dictionary:
	var denied_until := int(spectatorDeniedUntil.get(spectator_id, 0))
	if denied_until > now_ms():
		return {"ok": false, "statusCode": 429, "retryAfterMs": denied_until - now_ms()}
	var request_id := "watch-%d-%d" % [now_ms(), int(floor(randf() * 1000000.0))]
	var approvals: Dictionary = {}
	for player_id in players.keys():
		var player = players[player_id]
		if typeof(player) == TYPE_DICTIONARY and not bool(player.get("isBot", false)):
			approvals[str(player_id)] = null
	spectatorRequests[request_id] = {
			"spectatorId": spectator_id,
			"approvals": approvals,
			"createdAt": now_ms(),
			"expiresAt": now_ms() + 120000,
		}
	return {"ok": true, "requestId": request_id, "approvals": approvals.keys()}


func resolve_spectator_request(request_id: String, player_id: String, approved: bool) -> Dictionary:
	var request: Dictionary = spectatorRequests.get(request_id, {})
	if request.is_empty() or int(request.get("expiresAt", 0)) < now_ms():
		return {"ok": false, "statusCode": 404, "error": "观战申请已失效"}
	var approvals: Dictionary = request.get("approvals", {})
	if not approvals.has(player_id):
		return {"ok": false, "statusCode": 403, "error": "你不是该观战申请的审批人"}
	approvals[player_id] = approved
	request["approvals"] = approvals
	spectatorRequests[request_id] = request
	if not approved:
		var spectator_id := str(request.get("spectatorId", ""))
		spectatorDeniedUntil[spectator_id] = now_ms() + 5 * 60 * 1000
		spectatorRequests.erase(request_id)
		return {"ok": true, "denied": true, "spectatorId": spectator_id}
	for value in approvals.values():
		if value != true:
			return {"ok": true, "pending": true}
	var accepted_id := str(request.get("spectatorId", ""))
	spectatorIds[accepted_id] = true
	spectatorViews[accepted_id] = _default_spectator_seat()
	spectatorRequests.erase(request_id)
	return {"ok": true, "approved": true, "spectatorId": accepted_id}


func set_spectator_view(spectator_id: String, seat: int) -> Dictionary:
	if not spectatorIds.has(spectator_id):
		return {"ok": false, "statusCode": 403, "error": "只有观众可以切换观看视角"}
	if seat < 0 or seat >= seats.size() or seats[seat] == null or seats[seat] == "":
		return {"ok": false, "statusCode": 400, "error": "观看席位不存在"}
	spectatorViews[spectator_id] = seat
	return {"ok": true, "spectatorId": spectator_id, "spectatorViewSeat": seat}


func spectator_view_seat(spectator_id: String) -> int:
	var selected := int(spectatorViews.get(spectator_id, -1))
	if selected >= 0 and selected < seats.size() and seats[selected] != null and seats[selected] != "":
		return selected
	return _default_spectator_seat()


func _default_spectator_seat() -> int:
	if hostId != null:
		var host_seat := seat_of(hostId)
		if host_seat >= 0:
			return host_seat
	for seat in seats.size():
		if seats[seat] != null and seats[seat] != "":
			return seat
	return -1


func enable_ai_match(level: String) -> Dictionary:
	if level not in ["classic", "advanced", "third", "fourth", "fourthSharp", "fourthSharpLead", "fourthTeamFollow"]:
		return {"ok": false, "statusCode": 400, "error": "未知 AI 策略"}
	if phase != "waiting" and phase != "ended":
		return {"ok": false, "statusCode": 409, "error": "只能在开局前开启纯 AI 对局"}
	if player_count() != int(mode_of().get("playerCount", seats.size())):
		return {"ok": false, "statusCode": 409, "error": "请先补齐全部 AI 座位"}
	for player_id in players.keys():
		var player: Dictionary = players[player_id]
		player["isBot"] = true
		player["aiLevel"] = level
		player["ready"] = true
		spectatorIds[str(player_id)] = true
		spectatorViews[str(player_id)] = _default_spectator_seat()
	aiOnlyMode = true
	return {"ok": true, "aiLevel": level}


func pending_group_picks(seat: int) -> int:
	var claimed := 0
	for group in landlordGroups:
		if group["claimedBy"] == seat:
			claimed += 1
	return maxi(0, int(landlordEntitlements[seat]) - claimed)


func cards_visible() -> bool:
	return roundMode == null or roundMode.get("landlordCardsVisible") != false


func begin_landlord_card_selection() -> void:
	RoomRoundLifecycle.begin_landlord_card_selection(self)


func log_round_setup() -> void:
	RoomEventLog.log_round_setup(self)

## 玩家剩余牌首次进入/变化到 1~2 张时记录一次，避免每次过牌重复刷屏。
func record_low_card_changes() -> void:
	RoomEventLog.record_low_card_changes(self)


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
	RoomRoundLifecycle.start_playing(self, first_seat)


func landlord_first_player_advantage(seat: int) -> Dictionary:
	return Planner.landlord_first_player_advantage(handFeatures, hands[seat], seat)


func begin_post_landlord_decision() -> void:
	RoomRoundLifecycle.begin_post_landlord_decision(self)


func finish_post_landlord_decision(timed_out: bool = false) -> bool:
	return RoomRoundLifecycle.finish_post_landlord_decision(self, timed_out)


func prepare_first_player() -> void:
	RoomRoundLifecycle.prepare_first_player(self)


func make_round() -> void:
	RoomRoundLifecycle.make_round(self)


func reset_to_waiting() -> void:
	RoomRoundLifecycle.reset_to_waiting(self)


func resolve_bidding() -> void:
	RoomRoundLifecycle.resolve_bidding(self)


func setup_victory_conditions() -> void:
	RoomRoundLifecycle.setup_victory_conditions(self)


func finish_player(seat: int) -> void:
	RoomTurnTransaction.finish_player(self, seat)


func use_double_card(player: Dictionary) -> void:
	RoomScoringFlow.use_double_card(self, player)


func declare_open_hand(player: Dictionary) -> void:
	RoomScoringFlow.declare_open_hand(self, player)


func record_last_action(action_type: String, seat: int, extra: Dictionary = {}) -> void:
	RoomEventLog.record_last_action(self, action_type, seat, extra)


func commit_play(player: Dictionary, cards: Array, combo: Dictionary) -> void:
	RoomTurnTransaction.commit_play(self, player, cards, combo)


func commit_pass(player: Dictionary, reason: String = "") -> void:
	RoomTurnTransaction.commit_pass(self, player, reason)


func claim_landlord_group(seat: int, group: Dictionary) -> void:
	RoomTurnTransaction.claim_landlord_group(self, seat, group)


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
	return RoomEventLog.history_delta(self, viewer_id, consume)
