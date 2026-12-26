class_name PlannerCanvas extends Control
## Manages a single file / tab

@export var MOUSE_WARP_MARGIN: float = 40.0
@onready var connection_container: Control = %ConnectionContainer
@onready var object_container: Control = %ObjectContainer
@onready var selection_viewer: Panel = %SelectionViewer
@onready var connection_indicator: Panel = %ConnectionIndicator
@onready var background: CanvasBackground = %Background
@onready var drop_visual: Panel = %DropVisualIndicator

var priority_colors: Dictionary[Enums.Priority, Color]
var elements: Dictionary[int, CanvasElement]
var text_elements: Dictionary[int, TextElement]
var lists: Dictionary[int, ObjectList]
var connections: Dictionary[int, Connection]
var connections_p1: Dictionary[int, PackedInt32Array]	## CanvasElement ID key, Array of Connection ID value
var connections_p2: Dictionary[int, PackedInt32Array]	## CanvasElement ID key, Array of Connection ID value
var elements_to_connection: Dictionary[Vector2i, int]	## CanvasElement ID Vector2i(ID1, ID2) key, Connection ID value
var style_presets: Dictionary[String, PresetStyle]	## PRESET ID key (not option_selector like in style_settings.gd)
var preset_to_elements: Dictionary[PresetStyle, PackedInt32Array]
var swatches: Array[Color]
var drawing_manager: DrawingManager

var id: int			## Not consistent between sessions because it isn't saved (no good reason)
var tool_id: Enums.Tool
var opened_file_path: String = ""
var file_name_short: String = ""
var selected_control: Control
var selected_preset_style: String = "individual"
var element_id_counter: int = 0
var connection_id_counter: int = 0
var connection_candidate_1: int = -1
var connection_candidate_2: int = -1
var is_dragging: bool = false
var is_resizing: bool = false
var is_panning: bool = false
var is_adding_elements: bool = false		## For continuing to add when holding CTRL (not auto change tools)
var is_element_just_created: bool = false	## Cuts down on calling deselect_any() when creating an TextElement by not registering the click that created the element as a deselect
var is_drawing: bool = false
var is_color_picker_visible = false
var is_user_input: bool = true
var last_draw_event_position: Vector2 = Vector2.ZERO
var zoom_level: float = 1.0
var cycle_zoom_levels: Array[float]
var zoom_limits: Vector2
var zoom_speed: float
var last_pressure_event: float = 1.0

var save_state: SaveState
var settings: SettingsStates
var drawing_settings: DrawingSettings = DrawingSettings.new()
var undo_redo: UndoRedo

signal done_adding_elements
signal changed_zoom
signal changed_position
signal has_changed
signal has_selected_control
signal has_deselected_control
signal status_message_requested		# NOTE only for list copied to clipboard atm
signal single_style_setting_change_requested
signal request_style_font_change
signal individual_style_font_change_requested
signal request_open_link_element


func _init() -> void:
	save_state = SaveState.new()
	settings = SettingsStates.new()


func _process(_delta: float) -> void:
	if !visible:
		return
	if !Input.is_key_pressed(KEY_CTRL) and is_adding_elements:
		is_adding_elements = false
		done_adding_elements.emit()
	if Input.is_action_just_pressed("draw_straight"):
		drawing_settings.toggle_draw_straight(true)
	if Input.is_action_just_released("draw_straight"):
		drawing_settings.toggle_draw_straight(false)
	if selected_control and selected_control is CanvasElement:
		if Input.is_action_just_pressed("ui_copy", true) and selected_control is ObjectList and !selected_control.is_editing_text():
			selected_control.copy_list_text_to_clipboard()
		if Input.is_action_just_pressed("erase_selected", true):
			if selected_control is TextElement:
				remove_element(selected_control.id)
			if selected_control is ObjectList:
				if selected_control.is_editing_text(false):
					selected_control.remove_currently_selected_entry()
				else:
					remove_element(selected_control.id)
		for i in range(1, 6):
			if Input.is_action_just_pressed("assign_priority_%d" % [i], true):
				var new_priority: Enums.Priority = (i-1) as Enums.Priority	# Enum goes from 0 to 4
				if selected_control is TextElement:
					selected_control.set_priority_color(priority_colors[new_priority])
					selected_control.emit_changed_priority(new_priority)
				# If is editing an entry
				if selected_control is ObjectList and selected_control.is_editing_text(false):
					selected_control.signal_active_entry_priority(new_priority)


func _can_drop_data(at_position: Vector2, data: Variant) -> bool:
	if data is ListTextEntry:
		if (is_panning or is_resizing or is_adding_elements):	# is_dragging allowed
			return false
		else:
			drop_visual.visible = true
			drop_visual.size = data.size
			drop_visual.position = at_position - data.initial_grabber_event
			return true
	elif data is TextElement:
		return false
	else:
		drop_visual.visible = false
		return false


func _drop_data(at_position: Vector2, data: Variant) -> void:
	if data is ListTextEntry:
		var new_elem_id: int = add_text_element(at_position, -1, false)
		var new_text_element: TextElement = elements[new_elem_id] as TextElement
		var list_id: int = data.list_id
		if elements.has(list_id) and elements[list_id] is ObjectList:
			if elements[list_id].has_style_preset:
				new_text_element.change_style_preset(elements[list_id].style_preset)
				preset_to_elements[elements[list_id].style_preset].append(new_text_element.id)
			else:
				new_text_element.copy_style_preset(elements[list_id].individual_style)
		new_text_element.set_text(data.get_text())
		new_text_element.change_size(data.size)
		new_text_element.set_priority_id(data.priority_id)
		new_text_element.set_priority_color(priority_colors[data.priority_id])
		select_element(new_elem_id)
		drop_visual.visible = false
		undo_redo.create_action("Dragged entry to canvas|%d" % [new_text_element.id], UndoRedo.MERGE_ALL)
		undo_redo.add_do_method(rebuild_elements.bind({new_text_element.id : new_text_element.to_json()}))
		undo_redo.add_do_method(remove_list_entry_by_id.bind(list_id, data.id))
		undo_redo.add_undo_method(rebuild_list_entries_by_undo.bind(list_id, {data.order_id : data.to_json()}))
		undo_redo.add_undo_method(remove_element_by_undo_add.bind(new_elem_id))
		undo_redo.commit_action(false)
		data.remove_from_list.emit(true)


func new_canvas() -> void:
	deselect_any()
	if !get_viewport().size_changed.is_connected(_on_viewport_size_changed):
		get_viewport().size_changed.connect(_on_viewport_size_changed)
	opened_file_path = ""
	file_name_short = "New File"
	position = -size * 0.5 + get_viewport_rect().size * 0.5	# Start from the center on New File
	scale = Vector2(1.0, 1.0)
	if undo_redo:
		undo_redo.clear_history()
	settings = SettingsStates.new()
	drawing_settings = DrawingSettings.new()
	canvas_changed(true)
	#print("New canvas id %d" % [id])


func canvas_changed(reset: bool = false) -> void:
	#print("Is user input: %s" % str(is_user_input))
	#print("Is created: %s" % str(save_state.is_created))
	if !is_user_input or !save_state.is_created:
		return
	if reset:
		# NOTE Needs to change the state before emitting, but also check old value, so order of operations is correct here
		if save_state.has_changes:
			save_state.has_changes = false
			has_changed.emit()
		else:
			save_state.has_changes = false
	else:
		if !save_state.has_changes:
			save_state.has_changes = true
			has_changed.emit()
		else:
			save_state.has_changes = true


func drawings_changed(reset: bool = false) -> void:
	if !is_user_input or !save_state.is_created:
		return
	if reset:
		# NOTE Needs to change the state before emitting, but also check old value, so order of operations is correct here
		if save_state.needs_to_save_images:
			save_state.needs_to_save_images = false
			has_changed.emit()
		else:
			save_state.needs_to_save_images = false
	else:
		if !save_state.needs_to_save_images:
			save_state.needs_to_save_images = true
			has_changed.emit()


func has_changes() -> bool:
	return save_state.has_changes or save_state.needs_to_save_images


func has_requested_save_action() -> bool:
	return save_state.has_requested_action()


func get_requested_save_action() -> int:
	return save_state.action_type


func reset_requested_save_action() -> void:
	save_state.reset_requested_action()


func set_requested_save_action(act: int) -> void:
	save_state.set_requested_action(act)
	#print("Request action %d" % act)


func set_file_names(path: String) -> void:
	opened_file_path = path
	file_name_short = opened_file_path.get_file().get_slice(".", 0)


func get_file_name_short() -> String:
	if file_name_short == "" or file_name_short == "New File":
		return ""
	else:
		return file_name_short


func reset_save_state(is_already_created: bool = false) -> void:
	canvas_changed(true)
	drawings_changed(true)
	save_state = SaveState.new()
	if is_already_created:
		save_state.is_created = true
		save_state.is_loaded = true


func update_all_style_presets(dict: Dictionary[String, PresetStyle]) -> void:
	style_presets.clear()
	style_presets = dict
	for style_id in style_presets:
		if !preset_to_elements.has(style_presets[style_id]):
			preset_to_elements[style_presets[style_id]] = PackedInt32Array()
		request_change_style_font(style_presets[style_id])


func update_single_style_preset(style_preset: PresetStyle) -> void:
	if !preset_to_elements.has(style_preset):
		preset_to_elements[style_preset] = PackedInt32Array()
	style_presets[style_preset.id] = style_preset
	request_change_style_font(style_preset)


func update_connection_color_by_preset(preset_id: String) -> void:
	for elem_id in elements:
		if elements[elem_id].has_style_preset and elements[elem_id].style_preset.id == preset_id and style_presets.has(preset_id):
			update_connection_color(elem_id, style_presets[preset_id].background_color)


func remove_style_preset(style_id: String) -> void:
	if style_presets.has(style_id):
		if preset_to_elements.has(style_presets[style_id]):
			preset_to_elements.erase(style_presets[style_id])
		style_presets.erase(style_id)
		for elem_id in elements:
			if elements[elem_id].has_style_preset and elements[elem_id].style_preset.id == style_id:
				elements[elem_id].unassign_style_preset()
				update_connection_color(elem_id, elements[elem_id].get_bg_color())


func pan_limits(pos: Vector2) -> Vector2:
	var screen_size: Vector2 = get_viewport_rect().size
	if pos.x > 0.0:
		pos.x = 0.0
	if pos.y > 0.0:
		pos.y = 0.0
	if pos.x < -size.x * scale.x + screen_size.x:
		pos.x = -size.x * scale.x + screen_size.x
	if pos.y < -size.y * scale.y + screen_size.y:
		pos.y = -size.y * scale.y + screen_size.y
	return pos


func add_object_list(at_position: Vector2, id_from_file: int = -1) -> int:
	canvas_changed()
	var new_list: ObjectList = load(GlobalScenes.object_list_scene).instantiate()
	var list_id: int
	if id_from_file < 0 or elements.has(id_from_file):
		list_id = element_id_counter
		element_id_counter += 1
	else:
		list_id = id_from_file
		if id_from_file >= element_id_counter:
			element_id_counter = id_from_file + 1
	lists[list_id] = new_list
	elements[list_id] = new_list
	object_container.add_child(new_list)
	new_list.id = list_id
	new_list.name = "ObjectList"
	new_list.position = at_position
	new_list.canvas_scale = scale.x
	new_list.individual_style.element_id = list_id
	new_list.set_priority_visible(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES])
	new_list.set_priority_tool_enabled(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL])
	connect_object_list_signals(new_list)
	# If loading from file, skip default style change & auto select
	if id_from_file < 0:
		var has_preset: bool = false
		if style_presets.has(selected_preset_style):
			new_list.change_style_preset(style_presets[selected_preset_style])
			preset_to_elements[style_presets[selected_preset_style]].append(new_list.id)
			has_preset = true
		else:
			new_list.unassign_style_preset()
		select_element(list_id)
		is_element_just_created = true
		undo_redo.create_action("Added List", UndoRedo.MERGE_DISABLE)
		undo_redo.add_do_method(add_object_list.bind(at_position, new_list.id))
		if has_preset:
			undo_redo.add_do_method(change_element_preset_by_undo_redo.bind(new_list.id, style_presets[selected_preset_style]))
		undo_redo.add_undo_method(remove_element_by_undo_add.bind(new_list.id))
		undo_redo.commit_action(false)
	return new_list.id


func add_text_element(at_position: Vector2, id_from_file: int = -1, add_undo_redo: bool = true) -> int:
	canvas_changed()
	var new_element: TextElement = load(GlobalScenes.text_element_scene).instantiate()
	var elem_id: int
	if id_from_file < 0 or elements.has(id_from_file):
		elem_id = element_id_counter
		element_id_counter += 1
	else:
		elem_id = id_from_file
		if id_from_file >= element_id_counter:
			element_id_counter = id_from_file + 1
	new_element.id = elem_id
	text_elements[elem_id] = new_element
	elements[elem_id] = new_element
	object_container.add_child(new_element)
	connect_text_element_signals(new_element)
	new_element.name = "TextElement"
	new_element.position = at_position
	new_element.set_priority_id(Enums.Priority.NONE)
	new_element.set_priority_color(priority_colors[Enums.Priority.NONE])
	new_element.set_priority_visible(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES])
	new_element.set_priority_tool_enabled(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL])
	new_element.z_index = 1
	new_element.individual_style.element_id = elem_id
	# If loading from file, skip default style change
	if id_from_file < 0:
		var has_preset: bool = false
		if style_presets.has(selected_preset_style):
			new_element.change_style_preset(style_presets[selected_preset_style])
			preset_to_elements[style_presets[selected_preset_style]].append(new_element.id)
			has_preset = true
		else:
			new_element.unassign_style_preset()
		# Auto select created element, and start editing text
		select_element(elem_id)
		new_element.enter_text_edit()
		is_element_just_created = true
		if add_undo_redo:
			undo_redo.create_action("Added Text", UndoRedo.MERGE_DISABLE)
			undo_redo.add_do_method(add_text_element.bind(at_position, new_element.id))
			if has_preset:
				undo_redo.add_do_method(change_element_preset_by_undo_redo.bind(new_element.id, style_presets[selected_preset_style]))
			undo_redo.add_undo_method(remove_element_by_undo_add.bind(new_element.id))
			undo_redo.commit_action(false)
	return new_element.id


func add_link_element(at_position: Vector2, id_from_file: int = -1, add_undo_redo: bool = true) -> int:
	canvas_changed()
	var new_element: LinkElement = load(GlobalScenes.link_element_scene).instantiate() as LinkElement
	var elem_id: int
	if id_from_file < 0 or elements.has(id_from_file):
		elem_id = element_id_counter
		element_id_counter += 1
	else:
		elem_id = id_from_file
		if id_from_file >= element_id_counter:
			element_id_counter = id_from_file + 1
	new_element.id = elem_id
	text_elements[elem_id] = new_element
	elements[elem_id] = new_element
	object_container.add_child(new_element)
	connect_text_element_signals(new_element)
	new_element.link_changed.connect(_on_link_element_link_changed)
	new_element.request_open_link.connect(_on_link_element_open_requested)
	new_element.name = "TextElement"
	new_element.position = at_position
	new_element.set_priority_id(Enums.Priority.NONE)
	new_element.set_priority_color(priority_colors[Enums.Priority.NONE])
	new_element.set_priority_visible(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES])
	new_element.set_priority_tool_enabled(settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL])
	new_element.z_index = 1
	new_element.individual_style.element_id = elem_id
	# If loading from file, skip default style change
	if id_from_file < 0:
		var has_preset: bool = false
		if style_presets.has(selected_preset_style):
			new_element.change_style_preset(style_presets[selected_preset_style])
			preset_to_elements[style_presets[selected_preset_style]].append(new_element.id)
			has_preset = true
		else:
			new_element.unassign_style_preset()
		# Auto select created element, and start editing text
		select_element(elem_id)
		new_element.enter_text_edit()
		is_element_just_created = true
		if add_undo_redo:
			undo_redo.create_action("Added Text", UndoRedo.MERGE_DISABLE)
			undo_redo.add_do_method(add_text_element.bind(at_position, new_element.id))
			if has_preset:
				undo_redo.add_do_method(change_element_preset_by_undo_redo.bind(new_element.id, style_presets[selected_preset_style]))
			undo_redo.add_undo_method(remove_element_by_undo_add.bind(new_element.id))
			undo_redo.commit_action(false)
	return new_element.id


func add_connection(id_from_file: int = -1, arrow_1_enabled: bool = false, arrow_2_enabled: bool = false) -> void:
	canvas_changed()
	if connection_candidate_1 == connection_candidate_2:
		connection_candidate_1 = -1
		connection_candidate_2 = -1
		connection_indicator.visible = false
		return
	if (!elements_to_connection.has(Vector2i(connection_candidate_1, connection_candidate_2)) 
	and !elements_to_connection.has(Vector2i(connection_candidate_2, connection_candidate_1))):
		var new_connection = load(GlobalScenes.connection_scene).instantiate() as Connection
		var conn_id: int
		if id_from_file < 0:
			conn_id = connection_id_counter
			connection_id_counter += 1
		else:
			conn_id = id_from_file
			if id_from_file >= connection_id_counter:
				connection_id_counter = id_from_file + 1
		connections[conn_id] = new_connection
		connections[conn_id].id = conn_id
		new_connection.elem_id1 = connection_candidate_1
		new_connection.elem_id2 = connection_candidate_2
		if !connections_p1.has(connection_candidate_1):
			connections_p1[connection_candidate_1] = PackedInt32Array()
		if !connections_p2.has(connection_candidate_2):
			connections_p2[connection_candidate_2] = PackedInt32Array()
		connections_p1[connection_candidate_1].append(conn_id)
		connections_p2[connection_candidate_2].append(conn_id)
		elements_to_connection[Vector2i(connection_candidate_1, connection_candidate_2)] = conn_id
		connection_container.add_child(new_connection)
		new_connection.name = "LineConnection"
		new_connection.update_p1(elements[connection_candidate_1].position, elements[connection_candidate_1].size)
		new_connection.update_p2(elements[connection_candidate_2].position, elements[connection_candidate_2].size)
		new_connection.update_p1_color(elements[connection_candidate_1].get_bg_color())
		new_connection.update_p2_color(elements[connection_candidate_2].get_bg_color())
		if arrow_1_enabled:
			new_connection.toggle_arrow_1(arrow_1_enabled)
		if arrow_2_enabled:
			new_connection.toggle_arrow_2(arrow_2_enabled)
		new_connection.update_positions()
		new_connection.arrow_changed.connect(_on_connection_arrow_changed)
		if id_from_file < 0:
			undo_redo.create_action("Added Connection", UndoRedo.MERGE_DISABLE)
			undo_redo.add_undo_method(remove_connection_by_undo_add.bind(conn_id))
			undo_redo.add_do_property(self, "connection_candidate_1", connection_candidate_1)
			undo_redo.add_do_property(self, "connection_candidate_2", connection_candidate_2)
			undo_redo.add_do_method(add_connection.bind(conn_id))
			undo_redo.commit_action(false)
	else:
		push_error("Connection aready exists between %d and %d" % [connection_candidate_1, connection_candidate_2])
	connection_candidate_1 = -1
	connection_candidate_2 = -1
	connection_indicator.visible = false


func connect_object_list_signals(list: ObjectList) -> void:
	list.can_drop.connect(_on_object_list_can_drop)
	list.filtered_gui_input.connect(_on_object_list_mouse_input)
	list.resized.connect(_on_element_resized.bind(list.id))
	list.list_changed.connect(_on_list_changed)
	list.dragging.connect(_on_list_dragging_toggled)
	list.text_edit_active.connect(_on_list_text_edit_active)
	list.select_request.connect(_on_list_select_requested)
	list.entry_priority_changed.connect(_on_list_entry_changed_priority)
	list.entry_text_changed.connect(_on_list_entry_text_changed)
	list.title_text_changed.connect(_on_list_title_text_changed)
	list.copied_to_clipboard.connect(_on_list_copied_to_clipboard)
	list.drag_and_resize_input.drag_requested.connect(_on_control_dragged.bind(list))
	list.drag_and_resize_input.resize_requested.connect(_on_control_resized.bind(list))
	list.drag_and_resize_input.input_ended.connect(_on_control_input_ended.bind(list))
	list.entry_removed.connect(_on_list_entry_removed)
	list.entry_added.connect(_on_list_entry_added)
	list.order_changed.connect(_on_list_order_changed)
	list.dropped_entry_from_other_list.connect(_on_list_dropped_entry_from_other_list)
	list.dropped_element_from_canvas.connect(_on_list_dropped_element_from_canvas)


# NOTE element IDs can't change after creation because they are bound to their signals
# if fix needed, emit these signals from element script with current IDs
func connect_text_element_signals(text_element: TextElement) -> void:
	text_element.gui_input.connect(_on_text_element_gui_input.bind(text_element.id))
	text_element.resized.connect(_on_element_resized.bind(text_element.id))
	text_element.became_selected.connect(_on_element_text_box_active.bind(text_element.id))
	text_element.changed_priority.connect(_on_element_changed_priority.bind(text_element.id))
	text_element.text_changed.connect(_on_text_element_text_changed)
	text_element.drag_and_resize_input.drag_requested.connect(_on_control_dragged.bind(text_element))
	text_element.drag_and_resize_input.resize_requested.connect(_on_control_resized.bind(text_element))
	text_element.drag_and_resize_input.input_ended.connect(_on_control_input_ended.bind(text_element))


func remove_element(elem_id: int, add_undo_redo: bool = true) -> void:
	if !elements.has(elem_id):
		push_error("Element ID %d doesn't exist!" % [elem_id])
		return
	canvas_changed()
	select_element(-1)
	var element_data: Dictionary = {elem_id: elements[elem_id].to_json()}
	if lists.has(elem_id):
		if add_undo_redo:
			undo_redo.create_action("Deleted List", UndoRedo.MERGE_DISABLE)
			undo_redo.add_undo_method(rebuild_lists.bind(element_data))
			undo_redo.add_undo_method(rebuild_connections.bind(get_element_connection_data(elem_id)))
			undo_redo.add_do_method(remove_element_by_undo_add.bind(elem_id))
			undo_redo.add_do_method(remove_connections_from_element.bind(elem_id, false))
			undo_redo.commit_action(false)
		lists.erase(elem_id)
	elif text_elements.has(elem_id):
		if add_undo_redo:
			undo_redo.create_action("Deleted Text", UndoRedo.MERGE_DISABLE)
			undo_redo.add_undo_method(rebuild_elements.bind(element_data))
			undo_redo.add_undo_method(rebuild_connections.bind(get_element_connection_data(elem_id)))
			undo_redo.add_do_method(remove_element_by_undo_add.bind(elem_id))
			undo_redo.add_do_method(remove_connections_from_element.bind(elem_id, false))
			undo_redo.commit_action(false)
		text_elements.erase(elem_id)
	remove_connections_from_element(elem_id, false)
	elements[elem_id].queue_free()
	if elements.has(elem_id):
		elements.erase(elem_id)


func remove_element_by_undo_add(elem_id: int) -> void:
	if !elements.has(elem_id):
		push_error("Element ID %d doesn't exist!" % [elem_id])
		return
	canvas_changed()
	deselect_any()
	elements[elem_id].queue_free()
	if lists.has(elem_id):
		lists.erase(elem_id)
	elif text_elements.has(elem_id):
		text_elements.erase(elem_id)
	if elements.has(elem_id):
		elements.erase(elem_id)


func remove_element_by_reference(element: CanvasElement) -> void:
	if !elements.has(element.id):
		push_error("Element ID %d not in elements dictionary!" % [element.id])
		element.queue_free()
		return
	remove_element(element.id)


func remove_connection_by_undo_add(connection_id: int) -> void:
	if !connections.has(connection_id):
		push_error("Connection ID %d not in connections dictionary!" % [connection_id])
		return
	var elem_id1: int = connections[connection_id].elem_id1
	var elem_id2: int = connections[connection_id].elem_id2
	var pair1: Vector2i = Vector2i(elem_id1, elem_id2)
	if elements_to_connection.has(pair1):
		elements_to_connection.erase(pair1)
	if connections_p1.has(elem_id1):
		var at_index: int = connections_p1[elem_id1].find(connection_id)
		if at_index >= 0:
			connections_p1[elem_id1].remove_at(at_index)
	if connections_p2.has(elem_id2):
		var at_index: int = connections_p2[elem_id2].find(connection_id)
		if at_index >= 0:
			connections_p2[elem_id2].remove_at(at_index)
	canvas_changed()
	connections[connection_id].queue_free()
	connections.erase(connection_id)


# UndoRedo registered when the action was performed manually, not as a side-effect (removing a CanvasElement)
func remove_connections_from_element(elem_id: int, register_undo: bool = true) -> void:
	canvas_changed()
	var arr: Array[int] = []
	if connections_p1.has(elem_id):
		for connid in connections_p1[elem_id]:	# Remove reference if elem_id is point1
			if !arr.has(connid):
				arr.append(connid)
		for elem in connections_p2:				# Remove the point2 reference to that connection
			var i: int = 0
			while i < connections_p2[elem].size():
				if arr.has(connections_p2[elem][i]):
					connections_p2[elem].remove_at(i)
					i -= 1
				i += 1
		connections_p1.erase(elem_id)
	if connections_p2.has(elem_id):				# Remove reference if elem_id is point2
		for connid in connections_p2[elem_id]:
			if !arr.has(connid):
				arr.append(connid)
		for elem in connections_p1:				# Remove the point1 reference to that connection
			var i: int = 0
			while i < connections_p1[elem].size():
				if arr.has(connections_p1[elem][i]):
					connections_p1[elem].remove_at(i)
					i -= 1
				i += 1
		connections_p2.erase(elem_id)
	var to_erase: Array[Vector2i] = []
	for pair in elements_to_connection:
		if pair.x == elem_id or pair.y == elem_id:
			to_erase.append(pair)
	for pair in to_erase:
		elements_to_connection.erase(pair)
	var connection_data: Dictionary = {}
	for connid in arr:
		connection_data[connid] = connections[connid].to_json()
		connections[connid].queue_free()
		connections.erase(connid)
	if register_undo:
		undo_redo.create_action("Deleted Connections", UndoRedo.MERGE_DISABLE)
		undo_redo.add_do_method(remove_connections_from_element.bind(elem_id, false))
		undo_redo.add_undo_method(rebuild_connections.bind(connection_data))
		undo_redo.commit_action(false)


func get_element_connection_data(elem_id: int) -> Dictionary:
	var connection_data: Dictionary = {}
	var arr: Array[int] = []
	if connections_p1.has(elem_id):
		for connid in connections_p1[elem_id]:
			if !arr.has(connid):
				arr.append(connid)
	if connections_p2.has(elem_id):
		for connid in connections_p2[elem_id]:
			if !arr.has(connid):
				arr.append(connid)
	for connid in arr:
		connection_data[connid] = connections[connid].to_json()
	return connection_data


# Pass -1 to deselect elements and register it to UndoRedo
func select_element(elem_id: int, register_undo: bool = true) -> void:
	if selected_control and selected_control is CanvasElement and elem_id == selected_control.id:
		return			# Already selected
	var old_selection_elem_id: int = selected_control.id if selected_control else -1
	deselect_any()		# Deselect previous element
	var gui_focus_owner: Control = get_window().gui_get_focus_owner()
	if gui_focus_owner and gui_focus_owner is not TextEdit:	# Release focus, to not block input if editing Text / OptionButton
		gui_focus_owner.release_focus()
	if !elements.has(elem_id):
		if elem_id == -1 and old_selection_elem_id != -1 and register_undo:
			register_select_element_undo(old_selection_elem_id, elem_id)
		if elem_id != -1:
			push_error("elements Dictionary doesn't have ID %d" % [elem_id])
		return
	selected_control = elements[elem_id]
	# Selected CanvasElement needs to receive mouse inputs first (last in tree)
	object_container.move_child(selected_control, object_container.get_child_count() - 1)
	selected_control.select()
	selection_viewer.visible = true
	selection_viewer.size = selected_control.size
	selection_viewer.position = selected_control.position
	change_preset_to_active_control(selected_control)
	has_selected_control.emit()
	if register_undo:
		register_select_element_undo(old_selection_elem_id, elem_id)


func register_select_element_undo(old_elem_id: int, new_elem_id: int) -> void:
	var action_name: String = ("Deselected|%d" % [old_elem_id]) if new_elem_id == -1 else "Selected|%d" % [new_elem_id]
	undo_redo.create_action(action_name, UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(select_element.bind(new_elem_id, false))
	undo_redo.add_undo_method(select_element.bind(old_elem_id, false))
	undo_redo.commit_action(false)


func deselect_any() -> void:
	if selected_control:
		selected_control.deselect()
	selected_control = null
	selection_viewer.visible = false
	has_deselected_control.emit()


func reset_adding_connection() -> void:
	connection_candidate_1 = -1
	connection_candidate_2 = -1
	connection_indicator.visible = false


# Called from select_element(), which also emits a signal after this telling main.gd to handle the style change
# From main.gd:_on_style_settings_preset_selected() passes the selected preset from the style settings panel
func change_preset_to_active_control(control: Control) -> void:
	if control is not CanvasElement:
		return
	if !control.has_style_preset:
		selected_preset_style = "individual"
	elif selected_preset_style != control.style_preset.id:
		selected_preset_style = control.style_preset.id


# From main.gd:switch_main_canvas()
func unassign_selected_preset_style() -> void:
	selected_preset_style = "individual"


func change_selected_preset_style_by_id(preset_id: String) -> void:
	if preset_id == "individual" or !style_presets.has(preset_id):
		selected_preset_style = "individual"
	elif selected_preset_style != preset_id:
		selected_preset_style = preset_id


# Also changes selected preset to this
func change_selected_control_preset(preset: PresetStyle) -> void:
	if selected_preset_style == preset.id:
		return
	change_selected_preset_style_by_id(preset.id)
	if !selected_control or (selected_control is not CanvasElement):
		return
	undo_redo.create_action("Changed Style|%d" % [selected_control.id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(change_element_preset_by_undo_redo.bind(selected_control.id, preset))
	undo_redo.add_do_method(update_connection_color.bind(selected_control.id, preset.background_color))
	if selected_control.has_style_preset:
		undo_redo.add_undo_method(change_element_preset_by_undo_redo.bind(selected_control.id, selected_control.style_preset))
		undo_redo.add_undo_method(update_connection_color.bind(selected_control.id, selected_control.style_preset.background_color))
	else:
		undo_redo.add_undo_method(unassign_element_preset_by_undo_redo.bind(selected_control.id))
		undo_redo.add_undo_method(update_connection_color.bind(selected_control.id, selected_control.individual_style.background_color))
	undo_redo.commit_action(false)
	canvas_changed()
	if selected_control.has_style_preset and preset_to_elements.has(selected_control.style_preset):
		preset_to_elements[selected_control.style_preset].erase(selected_control.id)
	selected_control.change_style_preset(preset)
	preset_to_elements[preset].append(selected_control.id)
	update_connection_color(selected_control.id, preset.background_color)


func add_undo_for_individual_preset(setting: Enums.StyleSetting, preset: PresetStyle, old_value: Variant, new_value: Variant) -> void:
	undo_redo.create_action("Set %s|%d" % [Enums.style_setting_names[setting], preset.element_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(request_individual_style_setting_change.bind(preset.element_id, setting, new_value))
	undo_redo.add_undo_method(request_individual_style_setting_change.bind(preset.element_id, setting, old_value))
	undo_redo.commit_action(false)


func add_undo_for_individual_preset_changed_font(preset: PresetStyle, which_font: Enums.FontEditMode, old_slots: Array[Enums.PresetStyleFontSlot], new_slot: Enums.PresetStyleFontSlot) -> void:
	undo_redo.create_action("Changed Font|%d" % [preset.element_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(request_individual_style_font_change.bind(preset.element_id, which_font, new_slot))
	if which_font == Enums.FontEditMode.TEXT or which_font == Enums.FontEditMode.ALL:
		undo_redo.add_undo_method(request_individual_style_font_change.bind(preset.element_id, Enums.FontEditMode.TEXT, old_slots[0]))
	if which_font == Enums.FontEditMode.TITLE or which_font == Enums.FontEditMode.ALL:
		undo_redo.add_undo_method(request_individual_style_font_change.bind(preset.element_id, Enums.FontEditMode.TITLE, old_slots[1]))
	undo_redo.commit_action(false)


func request_individual_style_setting_change(element_id: int, setting: Enums.StyleSetting, value: Variant) -> void:
	if !elements.has(element_id):
		push_error("elements Dictionary doesn't have ID %d" % [element_id])
		return
	single_style_setting_change_requested.emit(setting, value, elements[element_id].individual_style)


func request_individual_style_font_change(element_id: int, which_font: Enums.FontEditMode, new_slot: Enums.PresetStyleFontSlot) -> void:
	if !elements.has(element_id):
		push_error("elements Dictionary doesn't have ID %d" % [element_id])
		return
	individual_style_font_change_requested.emit(elements[element_id].individual_style, which_font, new_slot)


func change_element_preset_by_undo_redo(elem_id: int, preset: PresetStyle) -> void:
	if !elements.has(elem_id):
		push_error("elements dictionary doesn't have ID %d" % [elem_id])
		return
	if elements[elem_id].has_style_preset and preset_to_elements.has(elements[elem_id].style_preset):
		preset_to_elements[elements[elem_id].style_preset].erase(elem_id)
	elements[elem_id].change_style_preset(preset)
	if preset_to_elements.has(preset):
		preset_to_elements[preset].append(elem_id)


func bulk_assign_preset(preset: PresetStyle, elements_assigned: PackedInt32Array) -> void:
	for elem_id in elements_assigned:
		if elements.has(elem_id):
			if elements[elem_id].has_style_preset and preset_to_elements.has(elements[elem_id].style_preset):
				preset_to_elements[elements[elem_id].style_preset].erase(elem_id)
			elements[elem_id].change_style_preset(preset)
			update_connection_color(elem_id, preset.background_color)
		else:
			push_error("elements dictionary doesn't have ID %d" % [elem_id])
	preset_to_elements[preset] = elements_assigned


func unassign_element_preset_by_undo_redo(elem_id: int) -> void:
	if !elements.has(elem_id):
		push_error("elements Dictionary doesn't have ID %d" % [elem_id])
		return
	if elements[elem_id].has_style_preset and elements[elem_id].style_preset:
		preset_to_elements[elements[elem_id].style_preset].erase(elem_id)
	elements[elem_id].unassign_style_preset()


func unassign_selected_control_preset() -> void:
	if !selected_control or (selected_control is not CanvasElement) or !selected_control.has_style_preset:
		return
	var old_preset: PresetStyle = selected_control.style_preset
	preset_to_elements[old_preset].erase(selected_control.id)
	canvas_changed()
	selected_control.unassign_style_preset()
	update_connection_color(selected_control.id, selected_control.get_bg_color())
	undo_redo.create_action("Unassigned Style", UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(unassign_element_preset_by_undo_redo.bind(selected_control.id))
	undo_redo.add_do_method(update_connection_color.bind(selected_control.id, selected_control.get_bg_color()))
	undo_redo.add_undo_method(change_element_preset_by_undo_redo.bind(selected_control.id, old_preset))
	undo_redo.add_undo_method(update_connection_color.bind(selected_control.id, old_preset.background_color))
	undo_redo.commit_action(false)


func get_elements_assigned_to_preset(preset_id: String) -> PackedInt32Array:
	if style_presets.has(preset_id):
		if preset_to_elements.has(style_presets[preset_id]):
			return preset_to_elements[style_presets[preset_id]]
	return PackedInt32Array()


func update_connections(elem_id: int) -> void:
	if connections_p1.has(elem_id):
		for conn_id in connections_p1[elem_id]:
			connections[conn_id].update_p1(elements[elem_id].position, elements[elem_id].size)
			connections[conn_id].update_positions()
	if connections_p2.has(elem_id):
		for conn_id in connections_p2[elem_id]:
			connections[conn_id].update_p2(elements[elem_id].position, elements[elem_id].size)
			connections[conn_id].update_positions()


func all_elements_to_Json() -> Dictionary:
	var dict: Dictionary = {}
	for elem_id in text_elements:
		if elements[elem_id]:
			dict[elem_id] = elements[elem_id].to_json()
	return dict


func all_lists_to_json() -> Dictionary:
	var dict: Dictionary = {}
	for list_id in lists:
		if elements[list_id]:
			dict[list_id] = elements[list_id].to_json()
	return dict


func all_presets_to_json() -> Dictionary:
	var dict: Dictionary = {}
	for key in style_presets:
		var order_id: int = style_presets[key].order_id
		if order_id < 0 or dict.has(order_id):	# Assign random order_id if invalid
			order_id = Time.get_ticks_usec() + randi()
		dict[order_id] = style_presets[key].to_json()
	return dict


func all_swatches_to_json() -> Dictionary:
	var dict: Dictionary = {}
	for c in swatches:
		var c_idx: String = c.to_html()
		var c_dict: Dictionary
		c_dict["r"] = c.r
		c_dict["g"] = c.g
		c_dict["b"] = c.b
		dict[c_idx] = c_dict
	return dict


func all_connection_pairs_to_json() -> Dictionary:
	var dict: Dictionary = {}
	for pair in elements_to_connection:
		var connid = elements_to_connection[pair]
		dict[connid] = connections[connid].to_json()
	return dict


func canvas_state_to_json() -> Dictionary:
	return {
		"position.x": position.x,
		"position.y": position.y,
		"scale.x": scale.x,
		"scale.y": scale.y,
		"zoom_level": zoom_level,
		"show_priorities": settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES],
		"show_priority_tool": settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL],
		"priority_filter_value": settings.priority_filter_value,
		"app_mode": settings.app_mode,
	}


func rebuild_canvas_state(state: Dictionary) -> void:
	canvas_changed(true)
	position = pan_limits(Vector2(state["position.x"], state["position.y"]))
	scale.x = state["scale.x"]
	scale.y = state["scale.y"]
	if state.has("zoom_level"):
		zoom_level = state["zoom_level"]
	if state.has("show_priorities"):
		settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES] = bool(state["show_priorities"])
	if state.has("show_priority_tool"):
		settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL] = bool(state["show_priority_tool"])
	if state.has("priority_filter_value"):
		settings.priority_filter_value = int(state["priority_filter_value"])
	if state.has("app_mode"):
		settings.app_mode = int(state["app_mode"]) as Enums.AppMode
	changed_position.emit()


func rebuild_elements(json_elems: Dictionary) -> void:
	is_user_input = false
	for i in json_elems:
		if !json_elems[i].is_empty():
			var elem_id: int = int(json_elems[i]["id"])
			var pos: Vector2 = Vector2(json_elems[i]["pos.x"], json_elems[i]["pos.y"])
			if json_elems[i].has("link"):
				add_link_element(pos, elem_id)
			else:
				add_text_element(pos, elem_id)
			var style_id: String = "individual"
			var has_style: bool = false
			var priority_id: int = Enums.Priority.NONE
			if json_elems[i].has("priority_id"):
				priority_id = int(json_elems[i]["priority_id"])
			if json_elems[i].has("priority_id"):
				priority_id = int(json_elems[i]["priority_id"])
			if json_elems[i].has("has_style_preset"):
				has_style = bool(json_elems[i]["has_style_preset"])
			if json_elems[i].has("style_preset_id"):
				style_id = str(json_elems[i]["style_preset_id"])
			elements[elem_id].set_priority_id(priority_id as Enums.Priority)
			elements[elem_id].set_priority_color(priority_colors[priority_id])
			elements[elem_id].manual_resize = false
			elements[elem_id].set_text(json_elems[i]["text"])
			elements[elem_id].change_size(Vector2(json_elems[i]["size.x"], json_elems[i]["size.y"]))
			if has_style and style_presets.has(style_id):
				elements[elem_id].change_style_preset(style_presets[style_id])
				preset_to_elements[style_presets[style_id]].append(elem_id)
			elif json_elems[i].has("individual_style") and !has_style:
				elements[elem_id].individual_style.rebuild_from_json_dict(json_elems[i]["individual_style"])
				request_change_style_font(elements[elem_id].individual_style)
				elements[elem_id].unassign_style_preset()
			if json_elems[i].has("link"):
				elements[elem_id].set_link(json_elems[i]["link"])
			if json_elems[i].has("trusted_link"):
				elements[elem_id].set_link_trusted(bool(json_elems[i]["trusted_link"]))
			# "completed" field only exists at or above v0.1.3 and below v0.6.0
			if json_elems[i].has("completed") and bool(json_elems[i]["completed"]):
				elements[elem_id].toggle_completed()
	is_user_input = true


func rebuild_lists(json_lists: Dictionary) -> void:
	is_user_input = false
	for i in json_lists:
		var list_id = add_object_list(Vector2.ZERO, int(i))
		elements[list_id].rebuild_from_dict(json_lists[i], priority_colors)
		if json_lists[i].has("has_style_preset") and json_lists[i].has("style_preset_id"):
			var has_style: bool = bool(json_lists[i]["has_style_preset"])
			var style_id: String = str(json_lists[i]["style_preset_id"])
			if has_style and style_presets.has(style_id):
				elements[list_id].change_style_preset(style_presets[style_id])
				preset_to_elements[style_presets[style_id]].append(list_id)
			elif !has_style and json_lists[i].has("individual_style"):
				elements[list_id].individual_style.rebuild_from_json_dict(json_lists[i]["individual_style"])
				request_change_style_font(elements[list_id].individual_style)
				elements[list_id].unassign_style_preset()
	is_user_input = true


func rebuild_connections(json_conns: Dictionary) -> void:
	is_user_input = false
	for i in json_conns:
		var conn_id = int(i)
		connection_candidate_1 = int(json_conns[i]["id1"])
		connection_candidate_2 = int(json_conns[i]["id2"])
		var arrow_1: bool = false
		var arrow_2: bool = false
		if json_conns[i].has("arrow_1") and json_conns[i]["arrow_1"]:
			arrow_1 = true
		if json_conns[i].has("arrow_2") and json_conns[i]["arrow_2"]:
			arrow_2 = true
		add_connection(conn_id, arrow_1, arrow_2)
	is_user_input = true


func rebuild_swatches(dict: Dictionary) -> void:
	for c in dict:
		swatches.append(Color(float(dict[c]["r"]), float(dict[c]["g"]), float(dict[c]["b"])))


func request_change_style_font(preset: PresetStyle) -> void:
	match preset.text_theme_font_slot:
		Enums.PresetStyleFontSlot.DEFAULT, Enums.PresetStyleFontSlot.UI:
			request_style_font_change.emit(preset, preset.text_theme_font_slot, false)
	match preset.title_theme_font_slot:
		Enums.PresetStyleFontSlot.DEFAULT, Enums.PresetStyleFontSlot.UI:
			request_style_font_change.emit(preset, preset.title_theme_font_slot, true)


func add_swatch(color: Color) -> void:
	if !swatches.has(color):
		swatches.append(color)


func remove_swatch(color: Color) -> void:
	if swatches.has(color):
		swatches.erase(color)


func erase_everything() -> void:
	canvas_changed(true)
	opened_file_path = ""
	file_name_short = "New File"
	selection_viewer.visible = false
	deselect_any()
	zoom_level = 1.0
	connections_p1 = {}
	connections_p2 = {}
	elements_to_connection = {}
	for i in elements:
		if elements[i] != null:
			elements[i].queue_free()
	elements = {}
	text_elements = {}
	lists = {}
	for i in connections:
		if connections[i] != null:
			connections[i].queue_free()
	connections = {}
	element_id_counter = 0
	connection_id_counter = 0
	connection_candidate_1 = -1
	connection_candidate_2 = -1
	settings = SettingsStates.new()
	undo_redo.clear_history()
	is_dragging = false
	is_resizing = false


func toggle_element(elem_id: int, state: bool) -> void:
	if selected_control and selected_control is CanvasElement and selected_control.id == elem_id:
		deselect_any()
	elements[elem_id].visible = state


func toggle_connections(elem_id: int) -> void:
	var toggles: Dictionary[int, bool] = {}
	for pair in elements_to_connection:
		if pair.x == elem_id or pair.y == elem_id:
			if !elements[pair.x].visible or !elements[pair.y].visible:
				toggles[elements_to_connection[pair]] = false
			else:
				toggles[elements_to_connection[pair]] = true
	for conn_id in toggles:
		connections[conn_id].visible = toggles[conn_id]


func update_connection_color(elem_id: int, color: Color) -> void:
	if !elements.has(elem_id):
		push_error("Element id %d not in elements dictionary" % [elem_id])
		return
	for pair in elements_to_connection:
		if pair.x == elem_id:
			connections[elements_to_connection[pair]].update_p1_color(color)
		if pair.y == elem_id:
			connections[elements_to_connection[pair]].update_p2_color(color)


func handle_zoom(old_zoom: float, target: Vector2) -> void:
	if abs(1.0 - zoom_level) < (zoom_speed - 1.0 + 0.005):
		scale = Vector2(1.0, 1.0)
	else:
		scale = Vector2(zoom_level, zoom_level)
	if abs(1.0 - old_zoom) < (zoom_speed - 1.0 + 0.005):
		old_zoom = 1.0
	
	# Keeps the top-left of the screen consistent while scaling the canvas
	var delta_screen_tl: Vector2 = position - (position * scale) / old_zoom
	# Gives you how much to move to go to a screen location after zooming
	var delta_scale = 1.0 - scale.x / old_zoom
	#printt("postion", position, "delta_tl", delta_screen_tl, "Target", target, "delta_scale", delta_scale, "ScreenMiddle:", get_viewport_rect().size * 0.5, "Mouse:", get_window().get_mouse_position())
	position = pan_limits(position - delta_screen_tl + target * delta_scale)
	update_lists_canvas_scale()
	changed_position.emit()
	changed_zoom.emit()


func update_lists_canvas_scale() -> void:
	for list_id in lists:
		elements[list_id].canvas_scale = scale.x


func toggle_show_priorities(toggled_on: bool) -> void:
	settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITIES] = toggled_on
	for elem_id in elements:
		elements[elem_id].set_priority_visible(toggled_on)


func toggle_show_priority_tool(toggled_on: bool, update_state: bool = true) -> void:
	if update_state:
		settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL] = toggled_on
	for elem_id in elements:
		elements[elem_id].set_priority_tool_enabled(toggled_on)


func change_priority_filter(value: int) -> void:
	settings.priority_filter_value = value
	for i in text_elements:
		toggle_element(i, true)
	for elem_id in elements:
		toggle_connections(elem_id)
		if elements[elem_id] is ObjectList:
			elements[elem_id].filter_entries(value)


func toggle_element_mouse_inputs(toggled_on: bool) -> void:
	object_container.mouse_behavior_recursive = Control.MOUSE_BEHAVIOR_ENABLED if toggled_on else Control.MOUSE_BEHAVIOR_DISABLED
	for list_id in lists:
		elements[list_id].toggle_mouse_input(toggled_on)


func warp_mouse_to_other_side() -> void:
	var mouse_pos: Vector2 = get_viewport().get_mouse_position()
	var window_size: Vector2 = get_viewport_rect().size
	if mouse_pos.x < MOUSE_WARP_MARGIN:
		get_viewport().warp_mouse( Vector2(window_size.x - MOUSE_WARP_MARGIN, mouse_pos.y) )
	elif mouse_pos.x > (window_size.x - MOUSE_WARP_MARGIN):
		get_viewport().warp_mouse( Vector2(MOUSE_WARP_MARGIN, mouse_pos.y) )
	if mouse_pos.y < MOUSE_WARP_MARGIN:
		get_viewport().warp_mouse( Vector2(mouse_pos.x, window_size.y - MOUSE_WARP_MARGIN) )
	elif mouse_pos.y > (window_size.y - MOUSE_WARP_MARGIN):
		get_viewport().warp_mouse( Vector2(mouse_pos.x, MOUSE_WARP_MARGIN) )


func change_control_position(control: Control, old_position: Vector2, new_position: Vector2) -> void:
	control.position = new_position
	selection_viewer.position = new_position
	if control is CanvasElement:
		update_connections(control.id)
	canvas_changed()
	undo_redo.create_action("Moved|%d" % [control.id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(change_control_position_by_id.bind(control.id, new_position))
	undo_redo.add_undo_method(change_control_position_by_id.bind(control.id, old_position))
	undo_redo.commit_action(false)


func change_control_position_by_id(elem_id: int, new_position: Vector2) -> void:
	if !elements.has(elem_id):
		push_error("elements Dictionary doesn't have ID %d" % [elem_id])
		return
	elements[elem_id].position = new_position
	selection_viewer.position = new_position
	update_connections(elem_id)
	canvas_changed()


func change_control_size(control: Control, new_size: Vector2, register_undo: bool = true) -> void:
	var old_size: Vector2 = control.size
	if control is CanvasElement:
		control.change_size(new_size)
		update_connections(control.id)
	else:
		control.change_size(new_size)
		return
	selection_viewer.size = new_size
	canvas_changed()
	if register_undo:
		undo_redo.create_action("Resized|%d" % [control.id], UndoRedo.MERGE_ENDS)
		undo_redo.add_do_method(change_control_size_by_id.bind(control.id, new_size))
		undo_redo.add_undo_method(change_control_size_by_id.bind(control.id, old_size))
		undo_redo.commit_action(false)


func change_control_size_by_id(elem_id: int, new_size: Vector2) -> void:
	if !elements.has(elem_id):
		push_error("elements Dictionary doesn't have ID %d" % [elem_id])
		return
	change_control_size(elements[elem_id], new_size, false)


func set_text_element_text_by_id(elem_id: int, text: String) -> void:
	if !elements.has(elem_id):
		return
	elements[elem_id].set_text(text)


func set_link_element_link_by_id(elem_id: int, new_link: String) -> void:
	if !elements.has(elem_id) or elements[elem_id] is not LinkElement:
		return
	elements[elem_id].set_link(new_link)


func set_text_element_priority_by_id(elem_id: int, p: Enums.Priority) -> void:
	if !elements.has(elem_id):
		return
	elements[elem_id].set_priority_id(p)
	elements[elem_id].set_priority_color(priority_colors[p])


func set_list_entry_text_by_id(list_id: int, entry_id: int, new_text: String) -> void:
	if !elements.has(list_id):
		pass
	elements[list_id].set_entry_text(entry_id, new_text)


func set_list_title_text_by_id(list_id: int, new_text: String) -> void:
	if !elements.has(list_id):
		pass
	elements[list_id].set_title_text(new_text)


func change_list_entry_priority_by_id(list_id: int, entry_id: int, priority: Enums.Priority) -> void:
	if !elements.has(list_id) or !lists.has(list_id):
		push_error("Entry list_id invalid, list not in elements Dictionary")
		return
	elements[list_id].set_entry_priority(entry_id, priority, priority_colors[priority])


func remove_list_entry_by_id(list_id: int, entry_id: int) -> void:
	if !elements.has(list_id) or !lists.has(list_id):
		push_error("Entry list_id invalid, list not in elements Dictionary")
		return
	elements[list_id].remove_entry_by_id(entry_id)


func rebuild_list_entries_by_undo(list_id: int, entry_dict: Dictionary) -> void:
	if !elements.has(list_id) or !lists.has(list_id):
		push_error("Entry list_id invalid, list not in elements Dictionary")
		return
	elements[list_id].rebuild_entries_from_dict(entry_dict, priority_colors)


func change_list_order_by_id(list_id: int, new_order: Array[int]) -> void:
	if !elements.has(list_id) or !lists.has(list_id):
		push_error("Entry list_id invalid, list not in elements Dictionary")
		return
	elements[list_id].set_new_order_array(new_order)
	elements[list_id].sort_list_by_order_array()


func toggle_connection_arrow(conn_id: int, arrow_id: int, toggled_on: bool) -> void:
	if !connections.has(conn_id):
		return
	if arrow_id == 0:
		connections[conn_id].toggle_arrow_1(toggled_on)
	elif arrow_id == 1:
		connections[conn_id].toggle_arrow_2(toggled_on)


func _on_control_input_ended(control: Control) -> void:
	if !control:
		return
	if control.has_method("end_input"):
		control.end_input()
	# Selected CanvasElement needs to receive mouse inputs first (last in tree)
	object_container.move_child(control, object_container.get_child_count() - 1)
	control = null
	is_dragging = false
	is_resizing = false


func _on_control_dragged(event_relative: Vector2, control: Control) -> void:
	if !control or !is_dragging:
		return
	if tool_id == Enums.Tool.SELECT or tool_id == Enums.Tool.STYLE_SETTINGS:
		change_control_position(control, control.position, control.position + event_relative / scale)


func _on_control_resized(event_relative: Vector2, control: Control) -> void:
	if !control or !is_resizing:
		return
	if tool_id == Enums.Tool.SELECT or tool_id == Enums.Tool.STYLE_SETTINGS:
		change_control_size(control, control.size + event_relative / scale)


func _on_background_gui_input(event: InputEvent) -> void:
	if is_dragging or is_resizing:
		return
	if drawing_manager.is_taking_screenshots:
		return
	if event is InputEventMouseMotion and event.pressure > 0.0:
		last_pressure_event = event.pressure
	
	# Deselect any element on left click on background
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		if is_element_just_created:	# Don't deselect if this event is the one that created an element
			is_element_just_created = false
		else:
			select_element(-1)
		# Release focus, to not block input if editing Text / OptionButton
		var gui_focus_owner: Control = get_window().gui_get_focus_owner()
		if gui_focus_owner and gui_focus_owner is not TextEdit:
			gui_focus_owner.release_focus()
	
	# Begin mouse pan
	if event.is_action("pan") and event.is_pressed() and !is_drawing and !is_panning:
		is_panning = true
		set_default_cursor_shape(Control.CURSOR_DRAG)
	
	# End mouse pan
	if event.is_action("pan") and event.is_released():
		if is_panning:
			is_panning = false
			if settings.app_mode == Enums.AppMode.PLANNING:
				set_default_cursor_shape(Control.CURSOR_ARROW)
			elif settings.app_mode == Enums.AppMode.DRAWING:
				set_default_cursor_shape(Control.CURSOR_HELP)
	
	# Panning action mouse
	if event is InputEventMouseMotion and is_panning:
		# Attempts to not include warp_mouse input events by excluding very large movements
		var viewport_size: Vector2 = get_viewport_rect().size
		if abs(event.screen_relative.x) < viewport_size.x * 0.5 and abs(event.screen_relative.y) < viewport_size.y * 0.5:
			warp_mouse_to_other_side()
			position = pan_limits(position + event.relative * scale)
			changed_position.emit()
	
	# Panning action touch gesture
	if event is InputEventPanGesture:
		var move = event.delta * scale.x * 10.0
		position = pan_limits(position + move)
		changed_position.emit()
	
	# Touch input pinch zoom
	if event is InputEventMagnifyGesture:
		var old_zoom: float = zoom_level
		zoom_level = clampf(zoom_level * event.factor, zoom_limits.x, zoom_limits.y)
		handle_zoom(old_zoom, get_window().get_mouse_position())
	
	if event.is_action("zoom_in") and !is_drawing and event.is_released():
		var old_zoom: float = zoom_level
		zoom_level = clampf(zoom_level * zoom_speed, zoom_limits.x, zoom_limits.y)
		handle_zoom(old_zoom, get_window().get_mouse_position())
	
	if event.is_action("zoom_out") and !is_drawing and event.is_released():
		var old_zoom: float = zoom_level
		zoom_level = clampf(zoom_level * (2.0 - zoom_speed), zoom_limits.x, zoom_limits.y)
		handle_zoom(old_zoom, get_viewport_rect().size * 0.5)
	
	if event.is_action("zoom_cycle") and !is_drawing and event.is_released():
		var old_zoom: float = zoom_level
		var next_zoom_level: float = 0.0
		for val in cycle_zoom_levels:
			if val > zoom_level:
				next_zoom_level = val
				break
		if next_zoom_level == 0.0:
			next_zoom_level = cycle_zoom_levels[0]
		zoom_level = clampf(next_zoom_level, zoom_limits.x, zoom_limits.y)
		handle_zoom(old_zoom, get_window().get_mouse_position())
	
	if settings.app_mode == Enums.AppMode.PLANNING and event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
			match tool_id:
				Enums.Tool.ADD_TEXT_ELEMENT:
					add_text_element(event.position)
					is_adding_elements = true
				Enums.Tool.ADD_LINK_ELEMENT:
					add_link_element(event.position)
					is_adding_elements = true
				Enums.Tool.ADD_LIST:
					add_object_list(event.position)
					is_adding_elements = true
	
	if settings.app_mode == Enums.AppMode.DRAWING:
		# Start drawing
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed() and !is_color_picker_visible:
			if drawing_settings.selected_tool == Enums.DrawingTool.MOVE:
				return
			drawings_changed()
			is_drawing = true
			last_draw_event_position = event.position * scale + position
			drawing_manager.resize_to_window()
			drawing_manager.update_drawing_position_and_scale(-position, scale)
			drawing_manager.draw_stroke(last_draw_event_position, last_draw_event_position, drawing_settings, last_pressure_event)
		# End drawing
		elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_released() and is_drawing:
			is_drawing = false
			last_draw_event_position = Vector2.ZERO
			if drawing_settings.drawing_straight:
				drawing_settings.direction = drawing_settings.Direction.NONE
			drawing_manager.end_stroke()
		# Continue drawing
		if event is InputEventMouseMotion and is_drawing:
			var currrent_draw_event_position: Vector2 = event.position * scale + position
			if drawing_settings.drawing_straight:
				if drawing_settings.direction == drawing_settings.Direction.NONE:
					drawing_settings.find_direction(last_draw_event_position, currrent_draw_event_position)
				currrent_draw_event_position = drawing_settings.get_next_straight_point(currrent_draw_event_position)
			drawing_manager.draw_stroke(last_draw_event_position, currrent_draw_event_position, drawing_settings, last_pressure_event)
			last_draw_event_position = currrent_draw_event_position


func _on_text_element_gui_input(event: InputEvent, elem_id: int) -> void:
	if settings.app_mode == Enums.AppMode.DRAWING or drawing_manager.is_taking_screenshots:
		return
	if event is not InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		if tool_id == Enums.Tool.ADD_CONNECTION:
			if connection_candidate_1 == -1:
				connection_candidate_1 = elem_id
				select_element(elem_id)
				if selected_control:
					connection_indicator.visible = true
					connection_indicator.position = selected_control.position - Vector2(20.0, 20.0)
				#print("FIRST ID CONFIRMED")
			else:
				connection_candidate_2 = elem_id
				add_connection()
		if tool_id == Enums.Tool.REMOVE_CONNECTIONS:
			remove_connections_from_element(elem_id)
		if (tool_id == Enums.Tool.SELECT or tool_id == Enums.Tool.STYLE_SETTINGS):
			select_element(elem_id)
			# Distance to bottom-right corner, start resizing
			if event.position.distance_to(elements[elem_id].size) < 18.0:
				is_resizing = true
				is_panning = false
				elements[elem_id].start_resizing()
			# Start drag
			if !is_dragging and !is_resizing:
				is_dragging = true
				is_panning = false
				object_container.move_child(elements[elem_id], 0) # Needs to receive mouse input last (first in tree)
				elements[elem_id].cached_old_position = elements[elem_id].position
				elements[elem_id].start_dragging()
		if tool_id == Enums.Tool.STYLE_SETTINGS:
			select_element(elem_id)
	elif tool_id == Enums.Tool.REMOVE_ELEMENT and event.button_index == MOUSE_BUTTON_LEFT and event.is_released():
		remove_element(elem_id)


func _on_object_list_mouse_input(event: InputEvent, list_id: int) -> void:
	if settings.app_mode == Enums.AppMode.DRAWING or drawing_manager.is_taking_screenshots:
		return
	if event is not InputEventMouseButton:
		return
	if event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		if tool_id == Enums.Tool.ADD_CONNECTION:
			if connection_candidate_1 == -1:
				connection_candidate_1 = list_id
				select_element(list_id)
				if selected_control:
					connection_indicator.visible = true
					connection_indicator.position = selected_control.position - Vector2(20.0, 20.0)
				#print("FIRST ID CONFIRMED")
			else:
				connection_candidate_2 = list_id
				add_connection()
		if tool_id == Enums.Tool.REMOVE_CONNECTIONS:
			remove_connections_from_element(list_id)
		if (tool_id == Enums.Tool.SELECT or tool_id == Enums.Tool.STYLE_SETTINGS):
			select_element(list_id)
			# Distance to bottom-right corner, start resizing
			if event.position.distance_to(elements[list_id].size) < 18.0:
				is_resizing = true
				is_panning = false
				elements[list_id].start_resizing()
			# Start dragging
			if !is_dragging and !is_resizing:
				is_dragging = true
				is_panning = false
				object_container.move_child(elements[list_id], 0) # Needs to receive mouse input last (first in tree)
				elements[list_id].start_dragging()
	elif tool_id == Enums.Tool.REMOVE_ELEMENT and event.button_index == MOUSE_BUTTON_LEFT and event.is_released():
		remove_element(list_id)


func _on_object_list_can_drop() -> void:
	drop_visual.visible = false


func _on_element_text_box_active(elem_id: int) -> void:
	if !elements.has(elem_id):
		return
	select_element(elem_id)
	if tool_id == Enums.Tool.ADD_CONNECTION:
		if connection_candidate_1 == -1:
			connection_candidate_1 = elem_id
			select_element(elem_id)
			if selected_control:
				connection_indicator.visible = true
				connection_indicator.position = selected_control.position - Vector2(20.0, 20.0)
			#print("FIRST ID CONFIRMED")
		else:
			connection_candidate_2 = elem_id
			add_connection()
	if tool_id == Enums.Tool.REMOVE_ELEMENT:
		remove_element(elem_id)
	if tool_id == Enums.Tool.REMOVE_CONNECTIONS:
		remove_connections_from_element(elem_id)


func _on_text_element_text_changed(elem_id: int, old_text: String, new_text: String, old_size: Vector2, new_size: Vector2) -> void:
	if !elements.has(elem_id):
		return
	canvas_changed()
	undo_redo.create_action("Text changed|%d" % [elem_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(set_text_element_text_by_id.bind(elem_id, new_text))
	undo_redo.add_do_method(change_control_size_by_id.bind(elem_id, new_size))
	undo_redo.add_undo_method(set_text_element_text_by_id.bind(elem_id, old_text))
	undo_redo.add_undo_method(change_control_size_by_id.bind(elem_id, old_size))
	undo_redo.commit_action(false)


func _on_link_element_link_changed(elem_id: int, old_link: String, new_link: String) -> void:
	if !elements.has(elem_id) or elements[elem_id] is not LinkElement:
		return
	canvas_changed()
	undo_redo.create_action("Link changed|%d" % [elem_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(set_link_element_link_by_id.bind(elem_id, new_link))
	undo_redo.add_undo_method(set_link_element_link_by_id.bind(elem_id, old_link))
	undo_redo.commit_action(false)


func _on_link_element_open_requested(link_element: LinkElement) -> void:
	if !link_element:
		return
	request_open_link_element.emit(link_element)


func _on_list_entry_text_changed(list_id: int, entry_id: int, old_text: String, new_text: String) -> void:
	if !elements.has(list_id):
		return
	canvas_changed()
	undo_redo.create_action("Text changed|%d %d" % [list_id, entry_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(set_list_entry_text_by_id.bind(list_id, entry_id, new_text))
	undo_redo.add_undo_method(set_list_entry_text_by_id.bind(list_id, entry_id, old_text))
	undo_redo.commit_action(false)


func _on_list_title_text_changed(list_id: int, old_text: String, new_text: String) -> void:
	if !elements.has(list_id):
		return
	canvas_changed()
	undo_redo.create_action("Text changed|%d" % [list_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(set_list_title_text_by_id.bind(list_id, new_text))
	undo_redo.add_undo_method(set_list_title_text_by_id.bind(list_id, old_text))
	undo_redo.commit_action(false)


func _on_list_changed() -> void:
	canvas_changed()


func _on_list_dragging_toggled(drag_on: bool) -> void:
	is_dragging = drag_on
	if !drag_on:
		drop_visual.visible = false


func _on_list_text_edit_active(list_id: int) -> void:
	if elements.has(list_id):
		select_element(list_id)


func _on_list_select_requested(list_id: int) -> void:
	if elements.has(list_id):
		select_element(list_id)



# For anything that automatically resizes the CanvasElement
func _on_element_resized(elem_id: int) -> void:
	if selected_control and elements.has(elem_id) and selected_control == elements[elem_id]:
		selection_viewer.size = elements[elem_id].size


func _on_element_changed_priority(old_priority: Enums.Priority, elem_id: int) -> void:
	if !elements.has(elem_id):
		return
	canvas_changed()
	var new_priority: Enums.Priority = elements[elem_id].priority_id
	undo_redo.create_action("Changed Priority", UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(set_text_element_priority_by_id.bind(elem_id, new_priority))
	undo_redo.add_undo_method(set_text_element_priority_by_id.bind(elem_id, old_priority))
	undo_redo.commit_action(true)


func _on_list_entry_changed_priority(entry: ListTextEntry, new_priority: Enums.Priority, add_undo_redo: bool = true) -> void:
	canvas_changed()
	var old_priority: Enums.Priority = entry.priority_id
	if old_priority == new_priority:
		return
	if !elements.has(entry.list_id) or (elements[entry.list_id] is not ObjectList):
		push_error("Entry list_id invalid, list not in elements Dictionary")
		return
	if add_undo_redo:
		undo_redo.create_action("Changed Entry Priority", UndoRedo.MERGE_DISABLE)
		undo_redo.add_do_method(change_list_entry_priority_by_id.bind(entry.list_id, entry.id, new_priority))
		undo_redo.add_undo_method(change_list_entry_priority_by_id.bind(entry.list_id, entry.id, old_priority))
		undo_redo.commit_action(true)
	else:
		change_list_entry_priority_by_id(entry.list_id, entry.id, new_priority)


func _on_list_copied_to_clipboard() -> void:
	status_message_requested.emit("List copied to clipboard as text", GlobalColors.ui_green)


func _on_list_entry_removed(list_id: int, entry_id: int, entry_dict: Dictionary) -> void:
	if !elements.has(list_id):
		push_error("List ID %d not found in elements Dictionary!" % [list_id])
		return
	undo_redo.create_action("List Entry Erased", UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(remove_list_entry_by_id.bind(list_id, entry_id))
	undo_redo.add_undo_method(rebuild_list_entries_by_undo.bind(list_id, entry_dict))
	undo_redo.commit_action(false)


func _on_list_entry_added(list_id: int, entry_id: int, entry_dict: Dictionary) -> void:
	if !elements.has(list_id):
		push_error("List ID %d not found in elements Dictionary!" % [list_id])
		return
	undo_redo.create_action("List Entry Added", UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(rebuild_list_entries_by_undo.bind(list_id, entry_dict))
	undo_redo.add_undo_method(remove_list_entry_by_id.bind(list_id, entry_id))
	undo_redo.commit_action(false)


func _on_list_order_changed(list_id: int, old_order: Array[int], new_order: Array[int], merge_ends: bool = false) -> void:
	if !elements.has(list_id):
		push_error("List ID %d not found in elements Dictionary!" % [list_id])
		return
	canvas_changed()
	undo_redo.create_action("Reordered List|%d" % [list_id], UndoRedo.MERGE_ENDS if merge_ends else UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(change_list_order_by_id.bind(list_id, new_order))
	undo_redo.add_undo_method(change_list_order_by_id.bind(list_id, old_order))
	undo_redo.commit_action(false)


func _on_list_dropped_entry_from_other_list(old_list_id: int, new_list_id: int, old_entry: Dictionary, new_entry: Dictionary) -> void:
	if !elements.has(old_list_id):
		push_error("List ID %d not found in elements Dictionary!" % [old_list_id])
		return
	if !elements.has(new_list_id):
		push_error("List ID %d not found in elements Dictionary!" % [old_list_id])
		return
	var old_entry_id: int = old_entry[old_entry.keys()[0]]["id"]
	var new_entry_id: int = new_entry[new_entry.keys()[0]]["id"]
	undo_redo.create_action("Dragged Between Lists", UndoRedo.MERGE_DISABLE)
	undo_redo.add_do_method(rebuild_list_entries_by_undo.bind(new_list_id, new_entry))
	undo_redo.add_do_method(remove_list_entry_by_id.bind(old_list_id, old_entry_id))
	undo_redo.add_undo_method(rebuild_list_entries_by_undo.bind(old_list_id, old_entry))
	undo_redo.add_undo_method(remove_list_entry_by_id.bind(new_list_id, new_entry_id))
	undo_redo.commit_action(false)


func _on_list_dropped_element_from_canvas(list_id: int, new_entry_dict: Dictionary, old_element_dict: Dictionary) -> void:
	if !elements.has(list_id):
		push_error("List ID %d not found in elements Dictionary!" % [list_id])
		return
	var new_entry_id: int = new_entry_dict[new_entry_dict.keys()[0]]["id"]
	var elem_id: int = int(old_element_dict.keys()[0])
	if !elements.has(elem_id):
		push_error("Wrong element id %d" % [elem_id])
		return
	if undo_redo.get_current_action_name() == ("Move CanvasElement|%d" % [elem_id]):
		undo_redo.undo()
	undo_redo.create_action("Dragged Into List|%d" % [elem_id], UndoRedo.MERGE_ALL)
	undo_redo.add_do_method(rebuild_list_entries_by_undo.bind(list_id, new_entry_dict))
	undo_redo.add_do_method(remove_connections_from_element.bind(elem_id, false))
	undo_redo.add_do_method(remove_element_by_undo_add.bind(elem_id))
	undo_redo.add_undo_method(rebuild_elements.bind(old_element_dict))
	undo_redo.add_undo_method(rebuild_connections.bind(get_element_connection_data(elem_id)))
	undo_redo.add_undo_method(remove_list_entry_by_id.bind(list_id, new_entry_id))
	undo_redo.commit_action(false)
	remove_element(elem_id, false)
	is_dragging = false
	is_resizing = false


func _on_connection_arrow_changed(conn_id: int, arrow_id: int, toggled_on: bool) -> void:
	canvas_changed()
	undo_redo.create_action("Toggled Arrow|%d%d" % [conn_id, arrow_id], UndoRedo.MERGE_ENDS)
	undo_redo.add_do_method(toggle_connection_arrow.bind(conn_id, arrow_id, toggled_on))
	undo_redo.add_undo_method(toggle_connection_arrow.bind(conn_id, arrow_id, !toggled_on))
	undo_redo.commit_action(false)


func _on_viewport_size_changed() -> void:
	position = pan_limits(position)
	changed_position.emit()
