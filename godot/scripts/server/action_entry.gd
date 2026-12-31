extends RefCounted
## 动作入口纯路由：只归一化并分类客户端动作，不读取 Room、不修改状态。
##
## ServerActionController 继续负责房间/玩家校验、业务执行、计时器同步与广播。
## 未识别的动作仍归入 room_action，由 Actions.handle() 返回统一的“未知操作”。

const ROUTE_ROOM_EVENT := "room_event"
const ROUTE_AUTO_PLAY := "auto_play"
const ROUTE_KEEP_AUTO_PLAY := "keep_auto_play"
const ROUTE_HINT := "hint"
const ROUTE_ARCHIVES := "archives"
const ROUTE_ARCHIVE_FAVORITE := "archive_favorite"
const ROUTE_SPECTATOR_REQUEST := "spectator_request"
const ROUTE_SPECTATOR_DECISION := "spectator_decision"
const ROUTE_ENABLE_AI_MATCH := "enable_ai_match"
const ROUTE_SPECTATOR_VIEW := "spectator_view"
const ROUTE_SPECTATOR_POLICY := "spectator_policy"
const ROUTE_LEAVE_SEAT_TO_SPECTATE := "leave_seat_to_spectate"
const ROUTE_ROOM_ACTION := "room_action"


static func normalize(action) -> String:
	return str(action if action != null else "").strip_edges()


static func route(action) -> String:
	match normalize(action):
		"escapeClose":
			return ROUTE_ROOM_EVENT
		"toggleAutoPlay":
			return ROUTE_AUTO_PLAY
		"toggleKeepAutoPlay":
			return ROUTE_KEEP_AUTO_PLAY
		"recommend":
			return ROUTE_HINT
		"archives":
			return ROUTE_ARCHIVES
		"favoriteArchive", "unfavoriteArchive", "toggleArchiveFavorite":
			return ROUTE_ARCHIVE_FAVORITE
		"requestSpectate":
			return ROUTE_SPECTATOR_REQUEST
		"approveSpectate", "denySpectate":
			return ROUTE_SPECTATOR_DECISION
		"enableAiMatch":
			return ROUTE_ENABLE_AI_MATCH
		"setSpectatorView":
			return ROUTE_SPECTATOR_VIEW
		"setSpectatorPolicy":
			return ROUTE_SPECTATOR_POLICY
		"leaveSeatToSpectate":
			return ROUTE_LEAVE_SEAT_TO_SPECTATE
		_:
			return ROUTE_ROOM_ACTION
