extends RefCounted
## 3~12 人公开模式的端到端发牌与开局流程测试。
## 不验证具体胜负策略，只保证每个模板都能完整走完地主分配、选组、先手和状态快照。

const Room = preload("res://scripts/room/room.gd")
const Modes = preload("res://scripts/core/modes.gd")
const State = preload("res://scripts/room/state.gd")
const LandlordPhaseActions = preload("res://scripts/server/landlord_phase_actions.gd")
const RoundTableLayout = preload("res://scripts/ui/round_table_layout.gd")


static func title() -> String:
	return "3~12 人公开模式端到端"


static func run(t) -> bool:
	var mode_ids := Modes.public_mode_ids()
	t.eq(mode_ids.size(), 10, "公开模式数量")
	for mode_id in mode_ids:
		_run_mode(t, str(mode_id))
	return true


static func _run_mode(t, mode_id: String) -> void:
	var mode := Modes.get_mode_config(mode_id)
	var player_count := int(mode["playerCount"])
	var group_sizes := Modes.landlord_group_sizes_for(mode)
	t.eq(Modes.validation_errors(mode), [], "%s 模式配置合法" % mode_id)

	var room := _make_room(mode_id, player_count)
	room.make_round()

	t.eq(room.hands.size(), player_count, "%s 每人都有手牌槽" % mode_id)
	t.eq(room.landlordEntitlements.size(), player_count, "%s 地主名额槽完整" % mode_id)
	t.eq(room.markerCounts.size(), player_count, "%s 标记槽完整" % mode_id)
	for hand in room.hands:
		t.eq(hand.size(), int(mode["farmerHandCount"]), "%s 初始农民手牌数" % mode_id)
	t.eq(room.landlordGroups.size(), group_sizes.size(), "%s 地主牌组数量" % mode_id)
	t.eq(room.bottomCards.size(), _sum(group_sizes), "%s 地主牌池张数" % mode_id)
	for index in group_sizes.size():
		t.eq(room.landlordGroups[index]["cards"].size(), int(group_sizes[index]),
			"%s 第 %d 组地主牌张数" % [mode_id, index + 1])

	_assert_unique_deck(t, room, int(mode["deckCount"]), mode_id)

	if mode_id == "classic3":
		var bid_seat := int(room.bidTurnSeat)
		for seat in player_count:
			room.bids[seat] = 1 if seat == bid_seat else 0
		room.resolve_bidding()
	else:
		_finish_marker_setup(t, room, mode_id)

	t.eq(room.phase, "postLandlordDecision", "%s 选完地主牌后进入加倍/明牌询问" % mode_id)
	t.eq(room.phaseDeadline, 0, "%s 询问阶段初始截止时间为 0（由服务端计时器建立）" % mode_id)
	t.ok(room.finish_post_landlord_decision(), "%s 结束询问阶段" % mode_id)
	if room.phase == "firstPlayerSelection":
		var first_chooser := int(room.firstPlayerCandidates[0])
		var pick := LandlordPhaseActions.select_first_player(
			room,
			room.players[room.seats[first_chooser]],
			room.firstPlayerCandidates[0],
			false,
		)
		t.ok(bool(pick.get("ok", false)), "%s 询问后完成先手选择" % mode_id)
	t.eq(room.phase, "playing", "%s 询问后可进入出牌阶段" % mode_id)
	t.ok(room.turnSeat != null, "%s 有首位出牌座位" % mode_id)
	t.eq(_sum(room.landlordEntitlements), int(mode["landlordSlots"]), "%s 地主名额总数" % mode_id)
	if mode_id != "classic3":
		for index in group_sizes.size():
			t.ok(room.landlordGroups[index]["claimedBy"] != null, "%s 第 %d 组地主牌已被认领" % [mode_id, index + 1])
		_assert_final_hand_sizes(t, room, mode, mode_id)

	var snapshot := State.build_state(room, "p0", false)
	t.eq(snapshot["mode"]["landlordGroupSizes"], group_sizes, "%s 状态快照包含地主牌组配置" % mode_id)
	t.eq(snapshot["mode"]["playerCount"], player_count, "%s 状态快照人数" % mode_id)
	var layout := RoundTableLayout.calculate(Vector2(1280, 720), player_count, 0)
	t.eq(layout["seatPositions"].size(), player_count, "%s 圆桌生成全部席位" % mode_id)


static func _make_room(mode_id: String, player_count: int) -> Room:
	var room := Room.new("ALL-MODES-%s" % mode_id, mode_id)
	room.hostId = "p0"
	for seat in player_count:
		var player_id := "p%d" % seat
		room.seats[seat] = player_id
		room.players[player_id] = {
			"id": player_id,
			"name": "P%d" % seat,
			"seat": seat,
			"connected": true,
			"isBot": false,
			"score": 100,
			"joinedAt": 0,
		}
	return room


static func _finish_marker_setup(t, room, mode_id: String) -> void:
	var guard := 0
	while room.phase == "landlordAssignment" and guard < room.seats.size() * 2:
		guard += 1
		var assigner := int(room.pendingAssignmentSeat)
		var target := -1
		for seat in room.seats.size():
			if seat != assigner and int(room.markerCounts[seat]) == 0 and not room.is_landlord_seat(seat):
				target = seat
				break
		var player: Dictionary = room.players[room.seats[assigner]]
		var result: Dictionary
		if target >= 0:
			result = LandlordPhaseActions.assign_landlord(room, player, { "targetSeat": target })
		else:
			result = LandlordPhaseActions.keep_landlord_assignment(room, player)
		t.ok(bool(result.get("ok", false)), "%s 地主名额分配动作成功" % mode_id)

	guard = 0
	while room.phase == "landlordCardSelection" and guard < room.landlordGroups.size() * 2:
		guard += 1
		var chooser := -1
		for seat in room.landlordSeats:
			if room.pending_group_picks(int(seat)) > 0:
				chooser = int(seat)
				break
		t.ok(chooser >= 0, "%s 仍有地主可以领取牌组" % mode_id)
		if chooser < 0:
			break
		var group_id := ""
		for group in room.landlordGroups:
			if group["claimedBy"] == null:
				group_id = str(group["id"])
				break
		t.ok(group_id != "", "%s 存在待领取地主牌组" % mode_id)
		if group_id == "":
			break
		var result := LandlordPhaseActions.claim_landlord_group(room, room.players[room.seats[chooser]], group_id)
		t.ok(bool(result.get("ok", false)), "%s 地主领取牌组动作成功" % mode_id)

	if room.phase == "firstPlayerSelection":
		t.ok(not room.firstPlayerCandidates.is_empty(), "%s 先手候选不为空" % mode_id)
		if not room.firstPlayerCandidates.is_empty():
			var chooser := int(room.firstPlayerCandidates[0])
			var result := LandlordPhaseActions.select_first_player(
				room,
				room.players[room.seats[chooser]],
				room.firstPlayerCandidates[0],
				false,
			)
			t.ok(bool(result.get("ok", false)), "%s 先手选择动作成功" % mode_id)


static func _assert_unique_deck(t, room, deck_count: int, mode_id: String) -> void:
	var all_cards: Array = []
	for hand in room.hands:
		all_cards.append_array(hand)
	all_cards.append_array(room.bottomCards)
	t.eq(all_cards.size(), deck_count * 54, "%s 发牌覆盖完整牌堆" % mode_id)
	var ids: Dictionary = {}
	for card in all_cards:
		ids[str(card.id)] = true
	t.eq(ids.size(), all_cards.size(), "%s 牌 id 无重复" % mode_id)


static func _assert_final_hand_sizes(t, room, mode: Dictionary, mode_id: String) -> void:
	var claimed_sizes := {}
	for group in room.landlordGroups:
		var claimed_by = group["claimedBy"]
		if claimed_by == null:
			continue
		claimed_sizes[int(claimed_by)] = int(claimed_sizes.get(int(claimed_by), 0)) + group["cards"].size()
	for seat in room.seats.size():
		var expected := int(mode["farmerHandCount"]) + int(claimed_sizes.get(seat, 0))
		t.eq(room.hands[seat].size(), expected, "%s 座位 %d 最终手牌数" % [mode_id, seat])


static func _sum(values: Array) -> int:
	var result := 0
	for value in values:
		result += int(value)
	return result
