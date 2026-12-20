extends Control
## 手牌区：横向排列可点击的牌，悬停/选中牌平滑上浮，牌多时自动重叠。
## 按住左键滑过手牌可连续选择或取消选择；滑得再快也会补齐经过的牌。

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
var _layout_origin_x := 12.0
var _layout_active := false
var _signature := ""
var _drag_active := false
var _drag_selecting := false
var _drag_last_index := -1


func _ready() -> void:
	set_process_input(false)


func set_cards(cards: Array, selectable: bool = true) -> void:
	end_drag_selection()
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
	end_drag_selection()
	_selected.clear()
	for view in _views:
		_sync_view(view)
	_layout()
	selection_changed.emit([])


func set_selection(ids: Array) -> void:
	end_drag_selection()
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


func is_drag_active() -> bool:
	return _drag_active


func end_drag_selection() -> void:
	_drag_active = false
	_drag_selecting = false
	_drag_last_index = -1
	set_process_input(false)


func _rebuild() -> void:
	end_drag_selection()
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


func _on_card_clicked(id: String) -> void:
	if not _selectable:
		return
	# CardView 已经在按下时切换自身状态；这里把结果同步为整副手牌的唯一真值。
	_selected.clear()
	var clicked_index := -1
	for index in _views.size():
		var view = _views[index]
		if view.selected:
			_selected[view.card_id()] = true
		if str(view.card_id()) == id:
			clicked_index = index
	_drag_selecting = false
	if clicked_index >= 0:
		_drag_selecting = bool(_views[clicked_index].selected)
		_drag_active = true
		_drag_last_index = clicked_index
		_hovered_id = ""
		set_process_input(true)
		_apply_layout_positions()
	_layout()
	selection_changed.emit(selected_ids())


func _input(event: InputEvent) -> void:
	if not _drag_active:
		return
	if event is InputEventMouseButton \
			and event.button_index == MOUSE_BUTTON_LEFT and not event.pressed:
		end_drag_selection()
		return
	if not (event is InputEventMouseMotion):
		return
	if (event.button_mask & MOUSE_BUTTON_MASK_LEFT) == 0:
		return
	var local_point := _event_local_position(event)
	var index := _drag_index_at(local_point)
	if index < 0:
		return
	_drag_to_index(index)


func _drag_to_index(index: int) -> void:
	if index < 0 or _views.is_empty():
		return
	if _drag_last_index < 0:
		_drag_last_index = index
	var from_index := mini(_drag_last_index, index)
	var to_index := maxi(_drag_last_index, index)
	var changed := false
	for view_index in range(from_index, to_index + 1):
		var view = _views[view_index]
		var id: String = str(view.card_id())
		if _drag_selecting:
			if not _selected.has(id):
				_selected[id] = true
				changed = true
		elif _selected.has(id):
			_selected.erase(id)
			changed = true
		_sync_view(view)
	_drag_last_index = index
	if changed:
		_layout()
		selection_changed.emit(selected_ids())


func _event_local_position(event: InputEvent) -> Vector2:
	return get_global_transform().affine_inverse() * event.position


func _drag_index_at(local_point: Vector2) -> int:
	# 手牌从左到右叠放，后加入的牌位于更上层，因此倒序命中。
	for index in range(_views.size() - 1, -1, -1):
		if _card_hit_rect(_views[index]).has_point(local_point):
			return index
	return -1


func _on_card_mouse_entered(view) -> void:
	if _drag_active:
		return
	# 悬停上浮只负责视觉反馈，不依赖当前是否能点击选牌。
	_hovered_id = view.card_id()
	_apply_layout_positions()


func _on_card_mouse_exited(view) -> void:
	if _drag_active:
		return
	# 牌上浮时 Control 的矩形会移动；鼠标仍在“原位 + 上浮位”并集内时不算移开，避免底边抖动。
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
		Vector2(_layout_origin_x + index * step, size.y - card_size.y - lift),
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
	if count == 1:
		_layout_origin_x = maxf(12.0, (size.x - card_w) * 0.5)
	else:
		step = clampf((size.x - card_w - 24.0) / float(count - 1), 16.0, card_w + 6.0)
		var total_width := card_w + float(count - 1) * step
		_layout_origin_x = maxf(12.0, (size.x - total_width) * 0.5)
	_layout_step = step
	_layout_active = true
	_apply_layout_positions()
	set_process(true)


func _apply_layout_positions() -> void:
	var count: int = _views.size()
	if count == 0:
		return
	var card_h: float = CardView.CARD_SIZE.y
	var step: float = _layout_step if _layout_step > 0.0 else CardView.CARD_SIZE.x + 6.0
	for index in count:
		var view: CardView = _views[index]
		var lift := float(_lift_values.get(view.card_id(), 0.0))
		view.position = Vector2(_layout_origin_x + index * step, size.y - card_h - lift)
		view.size = CardView.CARD_SIZE
		# 悬停牌置顶，其余牌保持左到右的原始叠放顺序。
		view.z_index = (1000 + index) if view.card_id() == _hovered_id else index


func _target_lift(view) -> float:
	var target := SELECT_LIFT if view.selected else 0.0
	if not _drag_active and view.card_id() == _hovered_id:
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
