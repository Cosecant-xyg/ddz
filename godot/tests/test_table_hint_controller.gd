extends RefCounted
## 牌桌提示交互状态机测试：游标、上下文重置、提示结果规范化。

const Controller = preload("res://scripts/ui/table_hint_controller.gd")


static func title() -> String:
	return "牌桌提示控制器"


static func run(t) -> bool:
	_context_reset(t)
	_apply_play(t)
	_apply_pass_and_special(t)
	return true


static func _context_reset(t) -> void:
	var controller = Controller.new()
	var state := { "phase": "playing", "turnSeat": 0, "yourHand": [{}, {}], "currentCombo": null }
	t.eq(controller.reset_if_context_changed(state), true, "首次局面会初始化提示游标")
	t.eq(controller.next_index, 0, "首次提示从 0 开始")
	controller.next_index = 2
	t.eq(controller.reset_if_context_changed(state), false, "相同局面保留提示游标")
	t.eq(controller.next_index, 2, "相同局面不重置候选")
	state["turnSeat"] = 1
	t.eq(controller.reset_if_context_changed(state), true, "轮到别人时重置提示游标")
	t.eq(controller.next_index, 0, "新局面候选回到 0")


static func _apply_play(t) -> void:
	var controller = Controller.new()
	var result: Dictionary = controller.apply({
		"action": "play", "label": "单张", "hintIndex": 0, "hintCount": 2,
		"cards": [{ "id": "c1" }, { "id": "c2" }],
	})
	t.eq(result["selection"], "select", "出牌提示选择牌")
	t.eq(result["cardIds"], ["c1", "c2"], "提示结果保留服务器返回的牌 ID 顺序")
	t.eq(result["message"], "提示 1/2：单张（再点提示切换）", "多候选提示显示序号")
	t.eq(result["appliedIndex"], 0, "返回已应用的提示序号")
	t.eq(controller.next_index, 1, "应用提示后推进游标")
	result = controller.apply({ "action": "play", "label": "对子", "hintIndex": 1, "hintCount": 2, "cards": [] })
	t.eq(controller.next_index, 0, "最后一个候选后循环回首个")
	t.eq(controller.apply({ "action": "play", "label": "", "hintIndex": 0, "hintCount": 1, "cards": [] })["message"], "提示：已选择可出的牌", "单候选提示使用简洁文案")


static func _apply_pass_and_special(t) -> void:
	var controller = Controller.new()
	var pass_result: Dictionary = controller.apply({ "action": "pass", "label": "要不起" })
	t.eq(pass_result["selection"], "clear", "要不起提示清空选牌")
	t.eq(pass_result["message"], "提示：要不起", "要不起文案正确")
	var claim_result: Dictionary = controller.apply({ "action": "claimGroup", "groupIndex": 2 })
	t.eq(claim_result["selection"], "none", "选地主组提示不改手牌选择")
	t.eq(claim_result["message"], "提示：选择第 3 组地主牌", "选地主组文案正确")
	var first_result: Dictionary = controller.apply({ "action": "firstPlayer", "label": "由 P0 先出" })
	t.eq(first_result["message"], "提示：由 P0 先出", "首家提示文案正确")
	t.eq(controller.apply(null)["message"], "提示：没有可出的牌", "空提示有明确文案")