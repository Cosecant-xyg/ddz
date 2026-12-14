extends RefCounted
## 胜利门槛的纯计算；代入模式和地主名额后返回完整门槛快照。

const Modes = preload("res://scripts/core/modes.gd")


static func calculate(mode: Dictionary, landlord_seats: Array, entitlements: Array,
		seat_count: int) -> Dictionary:
	var total_markers := 0
	for seat in landlord_seats:
		total_markers += int(entitlements[seat])
	var farmer_count := seat_count - landlord_seats.size()
	var needs := Modes.victory_needs(mode, total_markers, farmer_count)
	return {
		"landlordMarkerTotal": total_markers,
		"landlordWinNeed": int(needs["landlordWinNeed"]),
		"farmerWinNeed": int(needs["farmerWinNeed"]),
	}
