extends RefCounted
## 地主阶段用例：叫分、地主指定、地主选组和首家选择的共享校验/推进。
## 真人动作、机器人执行器和 AI 托管执行器共用本模块，避免各自维护一套阶段规则。
## 本模块只写入 Room 的阶段字段，状态快照由 Actions 与应用控制器负责。

const Room = preload("res://scripts/room/room.gd")
const Util = preload("res://scripts/core/util.gd")


static func _ok() -> Dictionary:
	return { "ok": true, "statusCode": 200 }


static func _error(message: String, status_code: int = 400) -> Dictionary:
	return { "ok": false, "statusCode": status_code, "error": message }


static func _is_blank(value) -> bool:
	return value == null or (typeof(value) == TYPE_STRING and value == "")


static func _int_or(value, fallback: int = -1) -> int:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	if typeof(value) == TYPE_STRING and value.is_valid_int():
		return int(value)
	return fallback


## 当前指定者自己保留名额。source="auto" 时保留原 AI 托管历史文案。
static func keep_landlord_assignment(room: Room, player: Dictionary, source: String = "default") -> Dictionary:
	var seat := int(player["seat"])
	if room.phase != "landlordAssignment" or room.pendingAssignmentSeat != seat:
		return _error("当前不由你指定地主", 409)
	if source == "auto":
		room.push_history("%s 通过 AI 托管自己保留全部地主名额（独龙）" % str(player["name"]))
	else:
		room.push_history("%s 自己保留全部地主名额" % str(player["name"]))
	room.begin_landlord_card_selection()
	return _ok()


## 当前指定者决定把名额交给其他无标记玩家，或自己全部保留。
static func assign_landlord(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	var seat := int(player["seat"])
	var raw_target = body.get("targetSeat")
	if _is_blank(raw_target):
		return keep_landlord_assignment(room, player)
	if room.phase != "landlordAssignment" or room.pendingAssignmentSeat != seat:
		return _error("当前不由你指定地主", 409)
	var target_seat := _int_or(raw_target)
	if not Util.is_int(raw_target) or target_seat < 0 or target_seat >= room.seats.size():
		return _error("指定的座位不存在")
	if target_seat == seat or int(room.markerCounts[target_seat]) > 0 or room.is_landlord_seat(target_seat):
		return _error("只能指定没有地主标记牌的玩家")
	room.landlordEntitlements[seat] = int(room.landlordEntitlements[seat]) - 1
	room.landlordEntitlements[target_seat] = int(room.landlordEntitlements[target_seat]) + 1
	room.set_landlord_seats(room.landlordSeats + [target_seat])
	room.push_history("%s 指定 %s 成为地主" % [
		str(player["name"]),
		room.seat_player_name(target_seat),
	])
	if int(room.landlordEntitlements[seat]) > 1:
		room.push_history("%s 还可以继续指定地主" % str(player["name"]))
	else:
		room.begin_landlord_card_selection()
	return _ok()


static func claim_landlord_group(room: Room, player: Dictionary, group_id: String) -> Dictionary:
	var seat := int(player["seat"])
	if room.phase != "landlordCardSelection":
		return _error("当前不是选择地主牌阶段", 409)
	if not room.is_landlord_seat(seat) or room.pending_group_picks(seat) <= 0:
		return _error("你没有待选择的地主牌组", 409)
	var group: Variant = null
	for item in room.landlordGroups:
		if str(item["id"]) == group_id:
			group = item
			break
	if group == null:
		return _error("地主牌组不存在", 404)
	if group["claimedBy"] != null:
		return _error("第 %d 组地主牌已被 %s 选走，请选择另一组" % [
			int(str(group_id).split("-")[1]),
			room.seat_player_name(int(group["claimedBy"])),
		], 409)
	room.claim_landlord_group(seat, group)
	return _ok()


## log_decision=false 供机器人和托管使用，避免改变既有历史节奏。
static func select_first_player(room: Room, player: Dictionary, raw_first, log_decision: bool = true) -> Dictionary:
	var seat := int(player["seat"])
	if room.phase != "firstPlayerSelection" or not room.is_landlord_seat(seat):
		return _error("当前不由你决定首次出牌玩家", 409)
	var first_seat := _int_or(raw_first)
	if not Util.is_int(raw_first) or not room.firstPlayerCandidates.has(first_seat):
		return _error("只能从并列候选地主中选择")
	if log_decision:
		room.push_history("%s 决定了首次出牌玩家" % str(player["name"]))
	room.start_playing(first_seat)
	return _ok()


static func bid(room: Room, player: Dictionary, raw_score) -> Dictionary:
	var seat := int(player["seat"])
	if room.phase != "bidding":
		return _error("当前不是叫分阶段", 409)
	if room.bidTurnSeat != seat:
		return _error("还没轮到你叫分", 409)
	var score := _int_or(raw_score)
	if not Util.is_int(raw_score) or score < 0 or score > 3:
		return _error("叫分必须是 0 到 3")
	if room.bids[seat] != null:
		return _error("你已经叫过分了", 409)
	room.bids[seat] = score
	room.record_last_action("bid", seat, { "score": score })
	room.push_history("%s 选择了 %s" % [str(player["name"]), "不叫" if score == 0 else "%d 分" % score])
	room.bidTurnSeat = (seat + 1) % room.seats.size()
	var all_bid := true
	for item in room.bids:
		if item == null:
			all_bid = false
			break
	if all_bid:
		room.resolve_bidding()
	return _ok()
