extends RefCounted
## 服务器自动化边界：AI 托管座位与真人超时动作的纯决策。
##
## 本模块只读取显式快照，不修改 Room、不读写计时器、不广播、不触发随机数。
## ServerActionController / ServerTickController 负责把决策应用到牌局并维护真实计时器。

const Room = preload("res://scripts/room/room.gd")


## 找出当前阶段可以交给 AI 托管行动的真人座位。
## 选组阶段会跳过多名地主中尚未轮到的座位；首家选择阶段只由地主决定。
static func auto_play_seat(phase: String, turn_seat, pending_assignment_seat, landlord_seats: Array,
		pending_picks: Dictionary, auto_play_seats: Dictionary):
	match phase:
		"playing":
			if turn_seat != null and auto_play_seats.has(int(turn_seat)):
				return int(turn_seat)
			return null
		"landlordAssignment":
			if pending_assignment_seat != null and int(pending_assignment_seat) >= 0 \
					and auto_play_seats.has(int(pending_assignment_seat)):
				return int(pending_assignment_seat)
			return null
		"landlordCardSelection":
			for candidate in landlord_seats:
				if int(pending_picks.get(int(candidate), 0)) > 0 and auto_play_seats.has(int(candidate)):
					return int(candidate)
			return null
		"firstPlayerSelection":
			for candidate in landlord_seats:
				if auto_play_seats.has(int(candidate)):
					return int(candidate)
			return null
	return null


## 判断当前服务端权威计时器是否应当触发一次真人超时处理。
## runtime_turn_seat / deadline 来自服务器计时器；seat 是 Room 当前行动座位。
static func should_handle_timeout(phase: String, turn_seat, runtime_turn_seat, deadline: int, now: int) -> bool:
	if phase != "playing" or turn_seat == null:
		return false
	if int(runtime_turn_seat) != int(turn_seat):
		return false
	if deadline <= 0 or deadline > now:
		return false
	return true


## 超时动作：跟牌时必须不要；领出时必须尝试自动出牌。
static func timeout_action(current_combo, has_legal_move: bool) -> Dictionary:
	if current_combo != null and not current_combo.is_empty():
		return {
			"action": "pass",
			"reason": "出牌超时，自动不要",
		}
	if has_legal_move:
		return {
			"action": "play",
			"reason": "出牌超时，系统自动出牌",
		}
	return {
		"action": "none",
		"reason": "",
	}


## 托管预览动作到实际执行的归一化决策。
## 保留应用层原分支名称，避免历史文案与测试协议变化。
static func preview_action_plan(preview) -> Dictionary:
	if preview == null or typeof(preview) != TYPE_DICTIONARY:
		return { "action": "none", "seat": -1 }
	var action := str(preview.get("action", ""))
	if action == "keepLandlordAssignment":
		return { "action": "keepLandlordAssignment", "seat": int(preview.get("seat", -1)) }
	if action == "claimGroup":
		return {
			"action": "claimGroup",
			"seat": int(preview.get("seat", -1)),
			"groupId": str(preview.get("groupId", "")),
		}
	if action == "firstPlayer":
		return {
			"action": "firstPlayer",
			"seat": int(preview.get("seat", -1)),
			"firstSeat": int(preview.get("firstSeat", -1)),
		}
	if action == "play" or action == "pass":
		return { "action": action, "seat": int(preview.get("seat", -1)) }
	return { "action": "none", "seat": int(preview.get("seat", -1)) }