extends RefCounted
## 机器人回合控制：串联行动者判定、动作规划和执行。
##
## 本模块不持有服务器计时器、不广播、不推动 tick。ServerTickController 负责把
## schedule_deadline() 的返回值写入 runtime，并在 execute_step() 后刷新状态。

const Room = preload("res://scripts/room/room.gd")
const BotTurnPlanner = preload("res://scripts/server/bot_turn_planner.gd")
const BotActionPlanner = preload("res://scripts/server/bot_action_planner.gd")
const BotActionExecutor = preload("res://scripts/server/bot_action_executor.gd")
const TurnTimerPlanner = preload("res://scripts/server/turn_timer_planner.gd")


## 返回当前阶段应行动的机器人；真人需要优先决策时返回 null。
static func current_player(room: Room) -> Variant:
	return BotTurnPlanner.current_bot_turn_player(room)


## 机器人兜底选牌；完整决策仍由 BotActionPlanner 负责。
static func choose_card(room: Room, seat: int) -> Variant:
	return BotTurnPlanner.choose_bot_card(room, seat)


## 计算下一次机器人动作截止时间。已有排程、没有机器人行动者或阶段不匹配时返回 0。
static func schedule_deadline(room: Room, runtime: Dictionary, now_ms: int, delay_ms: int) -> int:
	var has_bot := current_player(room) != null
	if not TurnTimerPlanner.should_schedule_bot(room, runtime, has_bot):
		return 0
	return TurnTimerPlanner.bot_deadline(now_ms, delay_ms)


## 执行一个机器人动作。返回 { handled, seat }，不广播也不修改 runtime。
static func execute_step(room: Room, job = null) -> Dictionary:
	var player: Variant = current_player(room)
	if player == null:
		return { "handled": false, "seat": -1 }
	var seat := int(player.get("seat", -1))
	var prepared: Dictionary = job.result(room, player) if job != null else {}
	var plan: Variant = BotActionPlanner.plan(room, player, prepared)
	if plan == null:
		return { "handled": false, "seat": seat }
	var result: Dictionary = BotActionExecutor.execute(room, player, plan)
	return {
		"handled": bool(result.get("handled", false)),
		"seat": seat,
	}
