extends RefCounted
## 面向单个玩家的状态快照。
## 牌一律序列化成 Dictionary，方便直接经 ENet 发送给客户端。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Room = preload("res://scripts/room/room.gd")
const StatePlayers = preload("res://scripts/room/state_players.gd")
const StateHands = preload("res://scripts/room/state_hands.gd")
const StateRoomMeta = preload("res://scripts/room/state_room_meta.gd")
const StateAbilities = preload("res://scripts/room/state_abilities.gd")
const RoomSocial = preload("res://scripts/server/room_social.gd")
const SpectatorState = preload("res://scripts/room/spectator_state.gd")

const INITIAL_SCORE := 100


static func auto_play_phase_allowed(room: Room, player) -> bool:
	return StateAbilities.auto_play_phase_allowed(room, player)


## consume_history=false 用于动作回执/预览，避免提前消费真正广播所需的历史增量。
static func build_state(
	room: Room,
	viewer_id,
	consume_history: bool = true,
	explicit_role: String = "",
) -> Dictionary:
	var viewer_role := SpectatorState.resolve_role(room, viewer_id, explicit_role)
	if not SpectatorState.is_player_role(viewer_role) and not SpectatorState.is_approved_spectator(viewer_role):
		return SpectatorState.pending_snapshot(room, viewer_id, viewer_role)
	var is_player := SpectatorState.is_player_role(viewer_role)
	var is_spectator := SpectatorState.is_approved_spectator(viewer_role)
	var viewer_seat := room.seat_of(viewer_id) if is_player else room.spectator_view_seat(str(viewer_id))
	var mode: Dictionary = room.mode_of()
	var settlement = room.settlement
	var players: Array = StatePlayers.build(room, viewer_id)
	var player_avatars := StatePlayers.avatars(room)
	var spectator_presence := SpectatorState.presence(room, is_spectator)

	room.prune_chat_messages()
	var played_counts: Dictionary = {}
	for card in room.playedCards:
		played_counts[card.rank] = int(played_counts.get(card.rank, 0)) + 1

	var viewer_player = room.players.get(viewer_id) if is_player and viewer_id != null else null
	var is_debug_viewer := is_player and bool(viewer_player != null and viewer_player.get("isDebug", false))

	var remaining_hands: Array = StateHands.remaining(room, viewer_seat, is_spectator)
	var debug_hands: Array = StateHands.debug(room, viewer_seat, is_debug_viewer) if is_player else []
	var preview = StateHands.preview(room, viewer_seat, is_player)
	var spectator_hands: Array = StateHands.spectator_hands(room, viewer_seat) if is_spectator else []
	var viewer_hand: Array = StateHands.viewer_hand(room, viewer_seat, is_player, is_spectator)
	var can_set_show_hand := is_player \
		and viewer_id != null \
		and viewer_player != null \
		and not bool(viewer_player.get("isBot", false))
	var your_show_hand := is_player \
		and viewer_player != null \
		and bool(viewer_player.get("showHandToSpectators", false))

	var history: Dictionary = room.history_delta(viewer_id, consume_history)
	var can_chat := is_player
	var can_send_gift := is_player
	var can_change_avatar := is_player \
		and viewer_id != null \
		and viewer_player != null \
		and not bool(viewer_player.get("isBot", false))
	var can_leave_seat := SpectatorState.can_leave_seat_to_spectate(room, viewer_id) if is_player else false
	var can_set_policy := SpectatorState.can_set_spectator_policy(room, viewer_id) if is_player else false
	var landlord_view_seat := viewer_seat if is_player else -1

	return {
		"roomCode": room.code,
		"roomScope": room.scope,
		"houseId": room.houseId,
		"hostId": room.hostId,
		"isHost": is_player and viewer_id != null and room.hostId == viewer_id,
		"mode": StateRoomMeta.mode(mode),
		"testMode": room.testMode if is_player else false,
		"testConfig": room.testConfig.duplicate() if is_player and room.testMode and room.testConfig != null else null,
		"canEditTestConfig": is_player and StateAbilities.can_edit_test_config(room, viewer_id),
		"roundSettings": StateRoomMeta.round_settings(room, mode),
		"phase": room.phase,
		"round": room.round,
		"viewerId": viewer_id,
		"viewerSeat": viewer_seat,
		"viewerRole": viewer_role,
		"isSpectator": is_spectator,
		"spectatorPending": false,
		"spectatorCount": spectator_presence["count"],
		"spectatorProfiles": spectator_presence["profiles"],
		"spectatorViewSeats": spectator_presence["seats"],
		"spectatorPolicy": SpectatorState.normalize_policy(room.spectatorPolicy),
		"spectatorViewSeat": viewer_seat if is_spectator else -1,
		"canStart": is_player and StateAbilities.can_start(room, viewer_id),
		"canRestart": is_player and StateAbilities.can_restart(room, viewer_id),
		"canManageRoom": is_player and StateAbilities.can_manage_room(room, viewer_id),
		"canToggleReady": is_player and StateAbilities.can_toggle_ready(room, viewer_player),
		"yourReady": StateAbilities.player_is_ready(room, viewer_id) if is_player and viewer_player != null else false,
		"allReady": StateAbilities.all_non_host_ready(room),
		"readyCount": _ready_count(room),
		"readyRequired": maxi(0, int(mode.get("playerCount", 0)) - 1),
		"canSwitchSeat": is_player and StateAbilities.can_switch_seat(room, viewer_player),
		"canChat": can_chat,
		"canSendGift": can_send_gift,
		"canChangeAvatar": can_change_avatar,
		"canSetShowHandToSpectators": can_set_show_hand,
		"yourShowHandToSpectators": your_show_hand,
		"canLeaveSeatToSpectate": can_leave_seat,
		"canSetSpectatorPolicy": can_set_policy,
		"turnSeat": room.turnSeat,
		"turnDeadline": room.turnDeadline,
		"turnRemainingMs": maxi(0, room.turnDeadline - room.now_ms()) if room.turnDeadline > 0 else 0,
		"turnTimeoutMs": 30000,
		"phaseDeadline": room.phaseDeadline,
		"phaseRemainingMs": maxi(0, room.phaseDeadline - room.now_ms()) if room.phaseDeadline > 0 else 0,
		"phaseTimeoutMs": Room.phase_timeout_ms(room.phase),
		"bidTurnSeat": room.bidTurnSeat,
		"landlordSeat": room.landlordSeat,
		"landlordSeats": room.landlordSeats.duplicate(),
		"landlordEntitlements": room.landlordEntitlements.duplicate(),
		"markerCounts": room.markerCounts.duplicate(),
		"pendingAssignmentSeat": room.pendingAssignmentSeat,
		"firstPlayerCandidates": room.firstPlayerCandidates.duplicate(),
		"finishedSeats": room.finishedSeats.duplicate(),
		"finishedOrder": room.finishedOrder.duplicate(),
		"winnerSeat": room.winnerSeat,
		"baseScore": room.baseScore,
		"roundScore": room.roundScore,
		"multiplier": room.multiplier,
		"bombCount": room.bombCount,
		"landlordMarkerTotal": room.landlordMarkerTotal,
		"landlordWinNeed": room.landlordWinNeed,
		"farmerWinNeed": room.farmerWinNeed,
		"landlordFinishedMarkers": room.landlordFinishedMarkers,
		"farmerFinishedCount": room.farmerFinishedCount,
		"settlement": settlement,
		"passCount": room.passCount,
		"canDeclareOpenHand": is_player and StateAbilities.can_declare_open_hand(room, viewer_player),
		"canUseDoubleCard": is_player and StateAbilities.can_use_double_card(room, viewer_player),
		"doubleCardSeats": _sorted_double_card_seats(room),
		"yourDoubleCard": is_player and viewer_seat >= 0 and room.doubleCardSeats.has(viewer_seat),
		"yourOpenHand": is_player and viewer_seat >= 0 and room.openHandSeats.has(viewer_seat),
		"openHandSeats": _sorted_open_hand_seats(room),
		"openHands": StateHands.open_hands(room, viewer_seat),
		"spectatorHands": spectator_hands,
		"canAutoPlay": is_player and StateAbilities.auto_play_phase_allowed(room, viewer_player),
		"canKeepAutoPlay": is_player and StateAbilities.can_keep_auto_play(room, viewer_player),
		"yourAutoPlay": is_player and viewer_seat >= 0 and room.autoPlaySeats.has(viewer_seat),
		"yourKeepAutoPlay": is_player and viewer_seat >= 0 and room.keepAutoPlaySeats.has(viewer_seat),
		"autoPlayPreview": preview if is_player else null,
		"autoRestartAt": room.autoRestartAt,
		"bids": room.bids.duplicate(),
		"players": players,
		"playerAvatars": player_avatars,
		"yourHand": viewer_hand,
		"bottomCards": _cards_to_public(room.public_bottom_cards(landlord_view_seat)),
		"landlordGroups": _groups_to_public(room.public_landlord_groups(landlord_view_seat)),
		"currentCombo": Combo.public_combo(room.currentCombo),
		"currentCards": Cards.cards_to_dicts(room.currentCards),
		"playedCounts": played_counts,
		"remainingHands": remaining_hands,
		"debugHands": debug_hands,
		"lastPlaySeat": room.lastPlaySeat,
		"lastActionSeq": room.lastActionSeq,
		"lastAction": room.lastAction.duplicate(true),
		"chatMessages": room.chatMessages.duplicate(),
		"socialGiftItems": RoomSocial.gift_items_public(),
		"history": history["entries"],
		"historyReset": history["reset"],
		"historySeq": room.historySeq,
		"archiveCount": room.roundArchives.size(),
		"replayLimit": room.replayLimit,
		"archiveRevision": room.replayRevision,
		"isPureAiMatch": room.is_pure_ai_match(),
		"aiOnlyMode": room.aiOnlyMode,
	}


static func _ready_count(room: Room) -> int:
	var count := 0
	for player_id in room.seats:
		if player_id == null or player_id == "":
			continue
		if room.hostId != null and room.hostId == player_id:
			continue
		if StateAbilities.player_is_ready(room, player_id):
			count += 1
	return count


static func _sorted_double_card_seats(room: Room) -> Array:
	var seats: Array = room.doubleCardSeats.keys()
	seats.sort()
	return seats


static func _sorted_open_hand_seats(room: Room) -> Array:
	var seats: Array = room.openHandSeats.keys()
	seats.sort()
	return seats


static func _cards_to_public(cards: Array) -> Array:
	var result: Array = []
	for card in cards:
		result.append(card if typeof(card) == TYPE_DICTIONARY else card.to_dict())
	return result


static func _groups_to_public(groups: Array) -> Array:
	var result: Array = []
	for group in groups:
		result.append({
			"id": group["id"],
			"claimedBy": group["claimedBy"],
			"cards": _cards_to_public(group["cards"]),
		})
	return result
