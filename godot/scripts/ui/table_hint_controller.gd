extends RefCounted
## 牌桌提示交互状态机：负责候选游标、上下文重置与提示结果规范化。
## 不访问 UI 节点、不发送网络动作；table.gd 只应用返回的选牌与文案。

var next_index := 0
var _context_key := ""


## 局面、操作者、手牌数量或桌面牌型变化时，从第一个候选重新开始。
func reset_if_context_changed(state: Dictionary) -> bool:
	var context_key := "%s|%s|%s|%s" % [
		str(state.get("phase", "")),
		str(state.get("turnSeat", "")),
		str(state.get("yourHand", []).size()),
		str(state.get("currentCombo", {}).get("key", "") if state.get("currentCombo") != null else ""),
	]
	if context_key == _context_key:
		return false
	_context_key = context_key
	next_index = 0
	return true


## 把服务端提示解释为纯数据：
## { selection: select|clear|none, cardIds, message, isError, appliedIndex, nextIndex }。
func apply(hint) -> Dictionary:
	if hint == null or typeof(hint) != TYPE_DICTIONARY:
		return _result("none", [], "提示：没有可出的牌", false, -1)
	var data: Dictionary = hint
	var label := str(data.get("label", ""))
	next_index = int(data.get("hintIndex", 0))
	var count := int(data.get("hintCount", 0))
	match str(data.get("action", "")):
		"play":
			var ids: Array = []
			for card in data.get("cards", []):
				if typeof(card) == TYPE_DICTIONARY:
					ids.append(str(card.get("id", "")))
			var index := next_index
			var message := ""
			if count > 1:
				message = "提示 %d/%d：%s（再点提示切换）" % [index + 1, count, label]
			else:
				message = "提示：%s" % (label if label != "" else "已选择可出的牌")
			next_index = (index + 1) % maxi(1, count)
			return _result("select", ids, message, false, index)
		"pass":
			next_index = 0
			return _result("clear", [], "提示：要不起", false, 0)
		"claimGroup":
			return _result("none", [], "提示：选择第 %d 组地主牌" % (int(data.get("groupIndex", 0)) + 1), false, -1)
		"firstPlayer":
			return _result("none", [], "提示：%s" % label, false, -1)
		_:
			return _result("none", [], "提示：%s" % label if label != "" else "提示：暂无可用操作", false, -1)


func _result(selection: String, card_ids: Array, message: String, is_error: bool, applied_index: int) -> Dictionary:
	return {
		"selection": selection,
		"cardIds": card_ids,
		"message": message,
		"isError": is_error,
		"appliedIndex": applied_index,
		"nextIndex": next_index,
	}