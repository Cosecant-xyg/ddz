extends Control
## 手牌区：横向排列可点击的牌，悬停/选中牌平滑上浮，牌多时自动重叠。
## 按住左键滑过手牌可连续选择或取消选择；滑得再快也会补齐经过的牌。

signal selection_changed(ids: Array)

const CardView = preload("res://scripts/ui/card_view.gd")
const Util = preload("res://scripts/core/util.gd")
const Store = preload("res://scripts/ui/art_asset_store.gd")

const HOVER_LIFT := 10.0
const SELECT_LIFT := 12.0
const LIFT_SPEED := 16.0

var _cards: Array = []
var _source_cards: Array = []
var _views: Array = []
var _selected: Dictionary = {}
var _selectable := true
var _hovered_id := ""
var _lift_values: Dictionary = {}
var _layout_step := 0.0
var _layout_origin_x := 12.0
var _layout_positions: Array[Vector2] = []
var _layout_active := false
var _signature := ""
var _drag_active := false
var _drag_selecting := false
var _drag_last_index := -1
var _drag_button := MOUSE_BUTTON_LEFT
var _drag_shift := false
var _drag_visited: Dictionary = {}
var _display_mode := "normal"


func _ready() -> void:
	set_process_input(false)


func set_display_mode(mode: String) -> void:
	if mode not in Store.HAND_DISPLAY_MODES:
		mode = "normal"
	if _display_mode == mode:
		return
	_display_mode = mode
	_signature = ""
	if not _source_cards.is_empty():
		set_cards(_source_cards, _selectable)


func set_cards(cards: Array, selectable: bool = true) -> void:
	end_drag_selection()
	_display_mode = Store.hand_display_mode()
	var signature_result := _make_signature(cards, selectable)
	var same_hand := signature_result == _signature
	_selectable = selectable
	_source_cards = cards.duplicate(true)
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
	if _display_mode == "grouped" and not _has_hidden_card(_cards):
		_cards = _group_cards(_cards)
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
		var group_ids: Array = card.get("group_ids", [card.get("id", "")])
		for id in group_ids:
			var value := str(id)
			if _selected.has(value):
				ids.append(value)
	return ids


func is_drag_active() -> bool:
	return _drag_active


func end_drag_selection() -> void:
	_drag_active = false
	_drag_selecting = false
	_drag_last_index = -1
	_drag_button = MOUSE_BUTTON_LEFT
	_drag_shift = false
	_drag_visited.clear()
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
		view.interaction_requested.connect(_on_card_interaction)
		view.mouse_entered.connect(_on_card_mouse_entered.bind(view))
		view.mouse_exited.connect(_on_card_mouse_exited.bind(view))
		add_child(view)
		_views.append(view)
		_lift_values[view.card_id()] = 0.0
		_sync_view(view)
	_layout()


func _sync_view(view) -> void:
	var ids: Array = view.selection_ids()
	var selected := false
	for selected_id in ids:
		if _selected.has(str(selected_id)):
			selected = true
			break
	view.set_selected(selected)
	view.set_selection_count(_group_selected_count(view))


func _group_selected_count(view: CardView) -> int:
	var count := 0
	for selected_id in view.selection_ids():
		if _selected.has(str(selected_id)):
			count += 1
	return count


func _increment_group(view: CardView, amount: int = 1) -> bool:
	var ids := view.selection_ids()
	var current := _group_selected_count(view)
	var target := clampi(current + amount, 0, ids.size())
	if target == current:
		return false
	if amount > 0:
		for index in range(current, target):
			_selected[str(ids[index])] = true
	else:
		for index in range(current - 1, target - 1, -1):
			_selected.erase(str(ids[index]))
	_sync_view(view)
	return true


func _on_card_interaction(id: String, button: int, shift: bool) -> void:
	if _display_mode != "grouped" or not _selectable:
		return
	var view: CardView = null
	for candidate in _views:
		if candidate.card_id() == id:
			view = candidate
			break
	if view == null:
		return
	var changed := false
	if button == MOUSE_BUTTON_LEFT:
		if shift:
			for selected_id in view.selection_ids():
				_selected[str(selected_id)] = true
			changed = true
		else:
			changed = _increment_group(view, 1)
		_drag_active = true
		_drag_button = MOUSE_BUTTON_LEFT
		_drag_shift = shift
		_drag_selecting = true
		_drag_last_index = _views.find(view)
		_drag_visited.clear()
		_drag_visited[_drag_last_index] = true
		_hovered_id = ""
		set_process_input(true)
	elif button == MOUSE_BUTTON_RIGHT:
		if shift:
			for selected_id in view.selection_ids():
				if _selected.has(str(selected_id)):
					_selected.erase(str(selected_id))
					changed = true
		else:
			changed = _increment_group(view, -1)
		_drag_active = true
		_drag_button = MOUSE_BUTTON_RIGHT
		_drag_shift = shift
		_drag_selecting = false
		_drag_last_index = _views.find(view)
		_drag_visited.clear()
		_drag_visited[_drag_last_index] = true
		_hovered_id = ""
		set_process_input(true)
	if changed:
		_sync_view(view)
		_layout()
		selection_changed.emit(selected_ids())


func _on_card_clicked(id: String) -> void:
	if not _selectable:
		return
	# CardView 已经在按下时切换自身状态；这里把结果同步为整副手牌的唯一真值。
	var clicked_index := -1
	for index in _views.size():
		var view: CardView = _views[index]
		if str(view.card_id()) == id:
			clicked_index = index
		if view.selected:
			for selected_id in view.selection_ids():
				_selected[str(selected_id)] = true
	if clicked_index >= 0:
		var clicked_view: CardView = _views[clicked_index]
		if clicked_view.selected:
			for selected_id in clicked_view.selection_ids():
				_selected[str(selected_id)] = true
		else:
			for selected_id in clicked_view.selection_ids():
				_selected.erase(str(selected_id))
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
	if event is InputEventMouseButton and not event.pressed:
		if event.button_index == _drag_button:
			end_drag_selection()
		return
	if not (event is InputEventMouseMotion):
		return
	var required_mask := MOUSE_BUTTON_MASK_RIGHT if _drag_button == MOUSE_BUTTON_RIGHT else MOUSE_BUTTON_MASK_LEFT
	if (event.button_mask & required_mask) == 0:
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
	if _display_mode == "grouped":
		for view_index in range(from_index, to_index + 1):
			if _drag_visited.has(view_index):
				continue
			_drag_visited[view_index] = true
			var grouped_view: CardView = _views[view_index]
			if _drag_button == MOUSE_BUTTON_RIGHT:
				if _drag_shift:
					for selected_id in grouped_view.selection_ids():
						if _selected.has(str(selected_id)):
							_selected.erase(str(selected_id))
							changed = true
					_sync_view(grouped_view)
				else:
					changed = _increment_group(grouped_view, -1) or changed
			elif _drag_shift:
				for selected_id in grouped_view.selection_ids():
					if not _selected.has(str(selected_id)):
						_selected[str(selected_id)] = true
						changed = true
				_sync_view(grouped_view)
			else:
				changed = _increment_group(grouped_view, 1) or changed
		_drag_last_index = index
		if changed:
			_layout()
			selection_changed.emit(selected_ids())
		return
	for view_index in range(from_index, to_index + 1):
		var view: CardView = _views[view_index]
		var ids: Array = view.selection_ids()
		if _drag_selecting:
			for selected_id in ids:
				var id := str(selected_id)
				if not _selected.has(id):
					_selected[id] = true
					changed = true
		else:
			for selected_id in ids:
				var id := str(selected_id)
				if _selected.has(id):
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
	var position := _layout_positions[index] if index < _layout_positions.size() else Vector2(_layout_origin_x + index * _layout_step, size.y - card_size.y)
	var lift := float(_lift_values.get(view.card_id(), 0.0))
	return Rect2(position - Vector2(0, lift), Vector2(card_size.x, card_size.y + lift))

func _notification(what: int) -> void:
	if what == NOTIFICATION_RESIZED:
		_layout()


func _layout() -> void:
	var count: int = _views.size()
	if count == 0:
		return
	var card_w: float = CardView.CARD_SIZE.x
	var step := card_w + 6.0
	_layout_positions.clear()
	if count == 1:
		_layout_origin_x = maxf(12.0, (size.x - card_w) * 0.5)
		_layout_positions.append(Vector2(_layout_origin_x, size.y - CardView.CARD_SIZE.y))
	elif _display_mode == "overlap":
		var offsets: Array[float] = [0.0]
		var width := card_w
		for index in range(1, count):
			var previous_rank := str(_cards[index - 1].get("rank", ""))
			var current_rank := str(_cards[index].get("rank", ""))
			var distance := 27.0 if previous_rank == current_rank else 58.0
			offsets.append(width - card_w + distance)
			width = offsets[index] + card_w
		_layout_origin_x = maxf(12.0, (size.x - width) * 0.5)
		for offset in offsets:
			_layout_positions.append(Vector2(_layout_origin_x + offset, size.y - CardView.CARD_SIZE.y))
		step = 27.0
	else:
		var minimum_step := 28.0 if _display_mode == "fan" else 16.0
		var maximum_step := 40.0 if _display_mode == "fan" else card_w + 6.0
		step = clampf((size.x - card_w - 24.0) / float(count - 1), minimum_step, maximum_step)
		var total_width := card_w + float(count - 1) * step
		_layout_origin_x = maxf(12.0, (size.x - total_width) * 0.5)
		for index in count:
			_layout_positions.append(Vector2(
				_layout_origin_x + index * step,
				size.y - CardView.CARD_SIZE.y
			))
	_layout_step = step
	_layout_active = true
	_apply_layout_positions()
	set_process(true)

func _apply_layout_positions() -> void:
	var count: int = _views.size()
	if count == 0:
		return
	var card_h: float = CardView.CARD_SIZE.y
	for index in count:
		var view: CardView = _views[index]
		var lift := float(_lift_values.get(view.card_id(), 0.0))
		var position := _layout_positions[index] if index < _layout_positions.size() else Vector2(_layout_origin_x + index * _layout_step, size.y - card_h)
		view.position = position - Vector2(0, lift)
		view.size = CardView.CARD_SIZE
		view.pivot_offset = CardView.CARD_SIZE * 0.5
		view.rotation = 0.0
		if _display_mode == "fan":
			var spread := clampf(float(count - 1) * 0.095, 0.18, 0.68)
			var normalized := 0.0 if count <= 1 else float(index) / float(count - 1) - 0.5
			view.rotation = normalized * spread
			view.position.y -= maxf(0.0, 22.0 - absf(normalized) * 44.0)
		view.z_index = (1000 + index) if view.card_id() == _hovered_id else index

func _target_lift(view) -> float:
	var target := SELECT_LIFT if view.selected else 0.0
	if not _drag_active and view.card_id() == _hovered_id:
		target = maxf(target, HOVER_LIFT)
	return target


func _group_cards(cards: Array) -> Array:
	var groups: Dictionary = {}
	var order: Array = []
	for card in cards:
		var key := str(card.get("rank", ""))
		if not groups.has(key):
			groups[key] = card.duplicate(true)
			groups[key]["group_ids"] = []
			groups[key]["displayCount"] = 0
			groups[key]["manual_group"] = true
			order.append(key)
		groups[key]["group_ids"].append(str(card.get("id", "")))
		groups[key]["displayCount"] = int(groups[key]["displayCount"]) + 1
	return groups.values()


func _has_hidden_card(cards: Array) -> bool:
	for card in cards:
		if typeof(card) == TYPE_DICTIONARY and bool(card.get("hidden", false)):
			return true
	return false


func _make_signature(cards: Array, selectable: bool) -> String:
	var parts: Array = ["1" if selectable else "0", _display_mode]
	for card in cards:
		if typeof(card) != TYPE_DICTIONARY:
			parts.append("?")
			continue
		parts.append("%s:%s:%s" % [
			str(card.get("id", "")),
			str(card.get("rank", 0)),
			"hidden" if bool(card.get("hidden", false)) else "face",
		])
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
