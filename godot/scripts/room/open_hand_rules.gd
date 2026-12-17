extends RefCounted
## 明牌规则：只判定玩家能否在发完地主牌后的 postLandlordDecision 阶段限时公开手牌。

const StateAbilities = preload("res://scripts/room/state_abilities.gd")


static func can_declare(room, player) -> bool:
	return StateAbilities.can_declare_open_hand(room, player)
