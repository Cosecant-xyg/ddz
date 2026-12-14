extends RefCounted
## 模式、测试配置和房间权限等静态/半静态状态投影。


static func mode(mode: Dictionary) -> Dictionary:
	return {
		"id": mode["id"],
		"name": mode["name"],
		"playerCount": mode["playerCount"],
		"deckCount": mode["deckCount"],
		"landlordSlots": mode["landlordSlots"],
		"farmerHandCount": mode["farmerHandCount"],
		"landlordGroupSize": mode["landlordGroupSize"],
		"landlordWinNeed": mode.get("landlordWinNeed") if mode.get("landlordWinNeed") else null,
		"balance": bool(mode.get("balance", false)),
		"testMode": bool(mode.get("testMode", false)),
		"markerFlow": mode["markerFlow"],
	}


static func round_settings(room, mode: Dictionary):
	if not room.testMode:
		return null
	return {
		"farmerHandCount": mode["farmerHandCount"],
		"landlordGroupSize": mode["landlordGroupSize"],
		"landlordWinNeed": room.landlordWinNeed if room.landlordWinNeed else (mode.get("landlordWinNeed") if mode.get("landlordWinNeed") else null),
		"farmerWinNeed": room.farmerWinNeed if room.farmerWinNeed else (mode.get("farmerWinNeed") if mode.get("farmerWinNeed") else null),
		"landlordCardsVisible": mode.get("landlordCardsVisible") != false,
	}
