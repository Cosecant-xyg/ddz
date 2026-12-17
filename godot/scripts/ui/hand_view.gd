extends Control
## 手牌区：横向排列可点击的牌，悬停/选中牌平滑上浮，牌多时自动重叠。

signal selection_changed(ids: Array)

const CardView = preload("res://scripts/ui/card_view.gd")
const Util = preload("res://scripts/core/util.gd")

const HOVER_LIFT := 10.0
const SELECT_LIFT := 12.0
const LIFT_SPEED := 16.0

var _cards: Array = []
var _views: Array = []
var _selected: Dictionary = {}
var _selectable := true
var _hovered_id := ""
var _lift_values: Dictionary = {}
var _layout_step := 0.0
var _layout_active := false
var _signature := ""


func set_cards(cards: Array, selectable: bool = true) -> void:
	var signature_result := _make_signature(cards, selectable)
	var same_hand := signature_result == _signature
	_selectable = selectable
	_layout_active = true
	if same_hand:
		_layout()
		set_process(true)
		return
	_signature = signature_result
	var keep: Dictionary = {}
	if selectable:
		for card in cards:
			var id := str(card.get("id", ""))
			if _selected.has(id):
				keep[id] = true
	_selected = keep
	_cards = cards.duplicate()
	Util.stable_sort(_cards, func(first: Dictionary, second: Dictionary) -> int:
		return int(second.get("rank", 0)) - int(first.get("rank", 0))
	)
	_rebuild()
	selection_changed.emit(selected_ids())


func clear_selection() -> void:
	_selected.clear()
	for view in _views:
		_sync_view(view)
	_layout()
	selection_changed.emit([])


func set_selection(ids: Array) -> void:
	_selected.clear()
	for id in ids:
		_selected[str(id)] = true
	for view in _views:
		_sync_view(view)
	_layout()
	selection_changed.emit(selected_ids())


func selected_ids() -> Array:
	var ids: Array = []
	for card in _cards:
		var id := str(card.get("id", ""))
		if _selected.has(id):
			ids.append(id)
	return ids


func _rebuild() -> void:
	for view in _views:
		view.queue_free()
	_views.clear()
	_hovered_id = ""
	_lift_values.clear()
	for card in _cards:
		var view = CardView.new()
		view.configure(card, _selectable)
		view.clicked.connect(_on_card_clicked)
		view.mouse_entered.connect(_on_card_mouse_entered.bind(view))
		view.mouse_exited.connect(_on_card_mouse_exited.bind(view))
		add_child(view)
		_views.append(view)
		_lift_values[view.card_id()] = 0.0
		_sync_view(view)
	_layout()


func _sync_view(view) -> void:
	view.set_selected(_selected.has(view.card_id()))


func _on_card_clicked(_id: String) -> void:
	_selected.clear()
	for view in _views:
		if view.selected:
			_selected[view.card_id()] = true
	_layout()
	selection_changed.emit(selected_ids())


func _on_card_mouse_entered(view) -> void:
	# 悬停上浮只负责视觉反馈，不依赖当前是否能点击选牌。
	_hovered_id = view.card_id()
	_apply_layout_positions()


func _on_card_mouse_exited(view) -> void:
	# 牌上浮时 Control 的矩形会移动；鼠标仍在“原位 + 上浮位”的并集内时不算移开，避免底边抖动。
	if _card_hit_rect(view).has_point(_pointer_local_position()):
		return
	if _hovered_id == view.card_id():
		_hovered_id = ""
	_apply_layout_positions()


func _pointer_local_position() -> Vector2:
	return get_global_transform().affine_inverse() * get_global_mouse_position()


func _card_hit_rect(view) -> Rect2:
	var index: int = _views.find(view)
	if index < 0:
		return Rect2()
	var card_size: Vector2 = CardView.CARD_SIZE
	var step := _layout_step if _layout_step > 0.0 else card_size.x + 6.0
	var lift := float(_lift_values.get(view.card_id(), 0.0))
	return Rect2(
		Vector2(12.0 + index * step, size.y - card_size.y - lift),
		Vector2(card_size.x, card_size.y + lift)
	)


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


func _layout() -> void:
	var count: int = _views.size()
	if count == 0:
		return
	var card_w: float = CardView.CARD_SIZE.x
	var step := card_w + 6.0
	if count > 1:
		step = clampf((size.x - card_w - 12.0) / float(count - 1), 16.0, card_w + 6.0)
	_layout_step = step
	_layout_active = true
	_apply_layout_positions()
	set_process(true)


func _apply_layout_positions() -> void:
	var count: int = _views.size()
	if count == 0:
		return
	var card_h: float = CardView.CARD_SIZE.y
	var step := _layout_step if _layout_step > 0.0 else CardView.CARD_SIZE.x + 6.0
	for index in count:
		var view: CardView = _views[index]
		var lift := float(_lift_values.get(view.card_id(), 0.0))
		view.position = Vector2(12.0 + index * step, size.y - card_h - lift)
		view.size = CardView.CARD_SIZE
		# 悬停牌置顶，其余牌保持左到右的原始叠放顺序。
		view.z_index = (1000 + index) if view.card_id() == _hovered_id else index


func _target_lift(view) -> float:
	var target := SELECT_LIFT if view.selected else 0.0
	if view.card_id() == _hovered_id:
		target = maxf(target, HOVER_LIFT)
	return target


func _make_signature(cards: Array, selectable: bool) -> String:
	var parts: Array = ["1" if selectable else "0"]
	for card in cards:
		if typeof(card) != TYPE_DICTIONARY:
			parts.append("?")
			continue
		parts.append("%s:%s" % [str(card.get("id", "")), str(card.get("rank", 0))])
	return "|".join(parts)


func _process(delta: float) -> void:
	if not _layout_active or _views.is_empty():
		set_process(false)
		return
	var weight := 1.0 - exp(-LIFT_SPEED * delta)
	var moved := false
	for view in _views:
		if not is_instance_valid(view):
			continue
		var id: String = str(view.card_id())
		var current := float(_lift_values.get(id, 0.0))
		var target := _target_lift(view)
		if absf(target - current) > 0.05:
			current = lerpf(current, target, weight)
			_lift_values[id] = current
			moved = true
		elif current != target:
			_lift_values[id] = target
			moved = true
	if moved:
		_apply_layout_positions()
