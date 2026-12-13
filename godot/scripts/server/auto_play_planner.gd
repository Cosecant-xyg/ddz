extends RefCounted
## AI 托管预览规划：把当前阶段转换为可展示、可执行的预览快照。
##
## 本模块只读取牌局并做决策，不修改 Room、不设置截止时间、不广播。
## 为避免与机器人策略重复，选组与出牌复用 BotActionPlanner；ServerTickController
## 负责把快照写入 room.autoPlayPreview 并交给 AutoPlayExecutor 执行。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Room = preload("res://scripts/room/room.gd")
const BotActionPlanner = preload("res://scripts/server/bot_action_planner.gd")
const BotTurnPlanner = preload("res://scripts/server/bot_turn_planner.gd")
const HintPlanner = preload("res://scripts/server/hint_planner.gd")


## 为指定托管座位生成当前阶段预览；无法决策时返回 null。
static func plan(room: Room, seat: int) -> Variant:
	if not Room.AUTO_PLAY_PHASES.has(room.phase):
		return null
	if seat < 0 or seat >= room.seats.size():
		return null
	var player: Variant = _seat_player(room, seat)
	if player == null:
		return null
	var action: Variant = BotActionPlanner.plan(room, player)
	if action == null:
		return null
	match str(action.get("action", "")):
		"keepLandlordAssignment":
			return {
				"seat": seat,
				"action": "keepLandlordAssignment",
				"cards": [],
				"label": "自己保留全部地主名额（独龙）",
			}
		"claimGroup":
			var group: Variant = action.get("group")
			if group == null:
				return null
			return {
				"seat": seat,
				"action": "claimGroup",
				"groupId": str(group["id"]),
				"groupIndex": HintPlanner.group_index(str(group["id"])),
				"cards": Cards.clone_cards(group["cards"]),
				"label": "第 %d 组地主牌" % HintPlanner.group_index(str(group["id"])),
			}
		"firstPlayer":
			var first_seat := int(action.get("firstSeat", -1))
			if first_seat < 0:
				return null
			return {
				"seat": seat,
				"action": "firstPlayer",
				"firstSeat": first_seat,
				"label": "由 %s 先出" % room.seat_player_name(first_seat),
				"cards": [],
			}
		"play":
			var cards: Array = action.get("cards", [])
			var combo = action.get("combo")
			if cards.is_empty() or combo == null:
				return null
			return {
				"seat": seat,
				"action": "play",
				"cards": Cards.clone_cards(cards),
				"combo": combo,
			}
		"pass":
			if room.currentCombo == null or room.currentCombo.is_empty():
				return null
			return { "seat": seat, "action": "pass", "cards": [], "combo": null }
	return null


static func _seat_player(room: Room, seat: int) -> Variant:
	var player_id = room.seats[seat] if seat >= 0 and seat < room.seats.size() else null
	if player_id == null or player_id == "":
		return null
	return room.players.get(player_id)
