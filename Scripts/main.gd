extends Control

@onready var file_buttons: HBoxContainer = %FileButtons
@onready var toggle_mode_button: CheckButton = %ToggleMode
@onready var tool_box: ItemList = %PlannerToolBox
@onready var drawing_tool_box: ItemList = %DrawingToolBox
@onready var drawing_tool_bar: DrawingToolBar = %DrawingToolBar
@onready var settings_drawer: SettingsDrawer = %SettingsDrawer
@onready var style_settings: StyleSettings = %StyleSettings
@onready var shortcut_info: ShortcutInfo = %ShortcutInfo
@onready var zoom_indicator: ZoomIndicator = %ZoomIndicator
@onready var pan_indicator_camera: PanIndicatorCamera = %PanIndicatorCamera
@onready var status_bar: StatusBar = %StatusBar
@onready var margin_container: MarginContainer = %MarginContainer
@onready var file_dialog_save: FileDialog = %FileDialogSave
@onready var file_dialog_load: FileDialog = %FileDialogLoad
@onready var new_file_confirmation: AcceptDialog = %NewFileConfirmation
@onready var load_file_confirmation: AcceptDialog = %LoadFileConfirmation
@onready var close_tab_confirmation: AcceptDialog = %CloseTabConfirmation
@onready var exit_tab_confirmation: AcceptDialog = %ExitTabConfirmation
@onready var open_link_confirmation: AcceptDialog = %OpenLinkConfirmation
@onready var confirm_link_label: Label = %ConfirmLinkLabel
@onready var trust_link_checkbox: CheckBox = %TrustLinkCheckbox
@onready var bottom_bar: ScrollContainer = %BottomBar
@onready var file_tab_h_box: HBoxContainer = %FileTabHBox
@onready var file_tab_bar: TabBar = %FileTabBar
@onready var drawing_manager: DrawingManager = %DrawingManager
@onready var input_repeat_timer: Timer = %InputRepeatTimer
@onready var cursor_big_brush: TextureRect = %CursorBigBrush

@export var android_build: bool = false
@export var auto_ui_scale: bool = true
@export var ui_scale: float = 1.0
@export_category("Themes")
@export var default_font: SystemFont
@export var ui_font: SystemFont
@export_color_no_alpha var accent_color_planning
@export_color_no_alpha var accent_color_drawing
@export var drag_cursor_icon: CompressedTexture2D
@export var drop_cursor_icon: CompressedTexture2D
@export var button_theme: Theme
@export var popup_dialog_theme: Theme
@export var priority_colors: Dictionary[Enums.Priority, Color]
@export var priority_styleboxes: Array[StyleBoxFlat]
@export var text_edit_theme: Theme
@export var text_edit_element_theme: Theme
@export_category("Settings")
@export var max_undo_steps: int = 500
@export var zoom_limits: Vector2 = Vector2(0.2, 2.0)
@export_range(1.01, 1.2, 0.01) var zoom_speed: float = 1.02
@export var cycle_zoom_levels: Array[float] = [0.2, 0.5, 1.0, 1.5, 2.0]
@export var opened_files_file_name: String
@export var pencil_cursor: Texture2D
@export var eraser_pencil_cursor: Texture2D
@export var hand_cursor: Texture2D

var draw_tool_keybinds: Dictionary[int, String] = {}
var tool_keybinds: Dictionary[int, String] = {}
var is_saving_images: bool = false
var app_version: String = ""
var canvases: Dictionary[int, PlannerCanvas]
var tab_to_canvas: Dictionary[int, int]		## KEY tab ID, VALUE PlannerCanvas ID
var cc: int = -1		## Current Canvas ID
var max_canvas_id: int = 0
var last_tab_before_exit: int = -1
var show_load_dialog: bool = false
var close_this_tab: bool = false
var exiting_app: bool = false
var need_to_save_images_on_tool_change = false
var first_input_repeat: bool = true
var using_cursor_image: bool = false
var is_at_startup: bool = true
var last_window_mode: Window.Mode = Window.Mode.MODE_WINDOWED		## When going to borderless fullscreen, remember the last Window.Mode
var saved_window_mode: Window.Mode = Window.Mode.MODE_WINDOWED
var saved_borderless_mode: bool = false
var opening_link_element: LinkElement = null
#var opening_link_entry: ListLinkEntry


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)		# Don't automatically quit
	app_version = ProjectSettings.get_setting("application/config/version")
	for i in priority_styleboxes.size():
		priority_styleboxes[i].bg_color = priority_colors[i]
	create_tool_keybinds()
	create_drawing_tool_keybinds()
	zoom_indicator.set_zoom_limits(zoom_limits)
	init_pan_indicator_camera()
	init_style_settings()
	connect_signals()
	# File close confirmation popups don't have these buttons by default / can't add in the editor
	new_file_confirmation.add_button("     No     ", true, "no_save")
	new_file_confirmation.add_cancel_button(" Cancel ")
	load_file_confirmation.add_button("     No     ", true, "no_save")
	load_file_confirmation.add_cancel_button(" Cancel ")
	close_tab_confirmation.add_button("     No     ", true, "no_save")
	close_tab_confirmation.add_cancel_button(" Cancel ")
	exit_tab_confirmation.add_button("     No     ", true, "no_save")
	exit_tab_confirmation.add_cancel_button(" Cancel ")
	open_link_confirmation.add_cancel_button(" Cancel ")
	# Custom mouse cursors, except drawing tools
	if drag_cursor_icon:
		Input.set_custom_mouse_cursor(drag_cursor_icon, Input.CURSOR_DRAG, drag_cursor_icon.get_size() * 0.5)
		Input.set_custom_mouse_cursor(drag_cursor_icon, Input.CURSOR_FORBIDDEN, drag_cursor_icon.get_size() * 0.5)
	if drop_cursor_icon:
		Input.set_custom_mouse_cursor(drop_cursor_icon, Input.CURSOR_CAN_DROP)
	# Before reading files, ask for read / write permissions
	if android_build:
		OS.request_permissions()
	if auto_ui_scale:
		auto_scale_ui()
	else:
		scale_ui(ui_scale)
	# Load files
	var active_id: int = load_opened_file_paths(opened_files_file_name)
	is_at_startup = false
	if canvases.size() == 0:
		_on_add_file_button_pressed()
	post_load_select_active_canvas(active_id)
	position_tab_bar_scroll()


func position_tab_bar_scroll() -> void:
	bottom_bar.get_h_scroll_bar().set_deferred("custom_minimum_size", Vector2(0.0, 8.0))
	bottom_bar.get_h_scroll_bar().offset_transform_enabled = true
	bottom_bar.get_h_scroll_bar().offset_transform_visual_only = false
	bottom_bar.get_h_scroll_bar().offset_transform_position = Vector2(0.0, -27.0)


func auto_scale_ui() -> void:
	var dpi: int = DisplayServer.screen_get_dpi(DisplayServer.SCREEN_OF_MAIN_WINDOW)
	var default: int = 96
	var percent_bigger = float(dpi - default) / float(default)
	var auto_scale: float = clampf(1.0 + percent_bigger * 0.5, 0.5, 2.0)
	scale_ui(auto_scale)
	print("Auto UI Scale: %0.0f%%" % [auto_scale * 100.0])


func scale_ui(factor: float) -> void:
	var new_scale: Vector2 = Vector2.ONE * factor
	margin_container.scale = new_scale
	margin_container.anchor_right = 1.0 / factor
	margin_container.anchor_bottom = 1.0 / factor
	pan_indicator_camera.offset_transform_scale = Vector2.ONE / new_scale
	margin_container.theme.set_constant("margin_bottom", "MarginContainer", int(28.0 + 10.0 * factor))
	margin_container.theme.set_constant("margin_left", "MarginContainer", int(10.0 + 10.0 * factor))
	margin_container.theme.set_constant("margin_right", "MarginContainer", int(10.0 + 10.0 * factor))
	margin_container.theme.set_constant("margin_top", "MarginContainer", int(10.0 + 10.0 * factor))
	status_bar.scale = new_scale
	settings_drawer.scale = new_scale
	settings_drawer.pivot_offset.y = (factor - 1.0) * 150.0 if factor >= 1.0 else 0.0
	bottom_bar.scale = new_scale
	bottom_bar.pivot_offset.y = bottom_bar.size.y
	var old_factor: float = file_dialog_save.content_scale_factor
	file_dialog_save.content_scale_factor = factor
	file_dialog_load.content_scale_factor = factor
	new_file_confirmation.content_scale_factor = factor
	load_file_confirmation.content_scale_factor = factor
	close_tab_confirmation.content_scale_factor = factor
	exit_tab_confirmation.content_scale_factor = factor
	# Same Theme for all 6 popups
	file_dialog_save.theme.set_font_size("title_font_size", "FileDialog", int(16.0 * factor))
	file_dialog_save.theme.set_font_size("title_font_size", "AcceptDialog", int(16.0 * factor))
	file_dialog_save.size *= (factor / old_factor)
	file_dialog_load.size *= (factor / old_factor)
	new_file_confirmation.size *= (factor / old_factor)
	load_file_confirmation.size *= (factor / old_factor)
	close_tab_confirmation.size *= (factor / old_factor)
	exit_tab_confirmation.size *= (factor / old_factor)


func init_pan_indicator_camera() -> void:
	var window_size: Vector2 = get_viewport_rect().size
	pan_indicator_camera.set_world_2d(get_world_2d())
	pan_indicator_camera.set_window_size(window_size)


# Need to create new SystemFonts with settings from the default ones to avoid errors when setting font_names
func init_style_settings() -> void:
	style_settings.set_default_font(default_font)
	style_settings.set_ui_font(ui_font)
	var ui_system_font: SystemFont = style_settings.get_ui_system_font()
	theme.default_font = ui_system_font
	var text_edit_font: SystemFont = style_settings.get_default_system_font()
	text_edit_theme.default_font = text_edit_font
	text_edit_element_theme.default_font = text_edit_font
	text_edit_theme.set_font("font", "TextEdit", text_edit_font)
	text_edit_element_theme.set_font("font", "TextEdit", text_edit_font)


func _process(_delta):
	if settings_drawer.performance_info_label.visible:
		settings_drawer.set_performance_info_text("FPS: %d   Files: %d   RAM: %.0fMB   VRAM: %.0fMB   Nodes: %d" % [
			Performance.get_monitor(Performance.TIME_FPS),
			count_loaded_files(),
			Formatter.bytes_to_megabytes(Performance.get_monitor(Performance.MEMORY_STATIC)),
			Formatter.bytes_to_megabytes(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
			Performance.get_monitor(Performance.OBJECT_NODE_COUNT),
			])
	var input_enabled: bool = !disable_input()
	if use_mouse_cursor_big_brush():
		cursor_big_brush.position = get_local_mouse_position() - cursor_big_brush.size * 0.5
	if Input.is_action_just_pressed("fullscreen_borderless", true) and !is_saving_images:
		toggle_borderless_window()
	if Input.is_action_just_pressed("exit_fullscreen_borderless", true) and get_window().mode == Window.MODE_FULLSCREEN and !is_saving_images:
		toggle_borderless_window()
	if Input.is_action_just_pressed("save_file", true) and input_enabled:
		_on_save_button_pressed()
	if Input.is_action_just_pressed("toggle_shortcut_info", true) and input_enabled:
		toggle_shortcut_info_panel()
	if Input.is_action_just_pressed("edit_element", true) and input_enabled:
		if selected_control_exists():
			var selected: CanvasElement = get_selected_control()
			if selected is LinkElement:
				selected.toggle_link_input(false)
			selected.enter_text_edit()
	if Input.is_action_just_pressed("open_link", true) and input_enabled:
		if selected_control_exists():
			var selected: CanvasElement = get_selected_control()
			if selected is LinkElement:
				selected._on_open_link_button_pressed()	# TODO change to main.gd - open_link() function
	if Input.is_action_just_pressed("edit_link_text", true) and input_enabled:
		if selected_control_exists():
			var selected: CanvasElement = get_selected_control()
			if selected is LinkElement:
				selected.toggle_link_input(true)
				selected.enter_text_edit()
	if Input.is_action_pressed("ui_undo", true) and input_enabled and (input_repeat_timer.is_stopped() or first_input_repeat):
		if canvases.has(cc) and canvases[cc].undo_redo.has_undo():
			undo_action(canvases[cc].undo_redo)
	if Input.is_action_pressed("ui_redo", true) and input_enabled and (input_repeat_timer.is_stopped() or first_input_repeat):
		if canvases.has(cc) and canvases[cc].undo_redo.has_redo():
			redo_action(canvases[cc].undo_redo)
	if Input.is_action_just_released("ui_undo") or Input.is_action_just_released("ui_redo"):
		first_input_repeat = true
	
	drawing_tool_bar.inputs_enabled = (input_enabled and canvases[cc].settings.app_mode == Enums.AppMode.DRAWING)
	if !input_enabled:
		return
	if canvases[cc].settings.app_mode == Enums.AppMode.DRAWING:
		if Input.is_action_just_pressed(draw_tool_keybinds[Enums.DrawingTool.PENCIL], true):
			drawing_tool_box.select(Enums.DrawingTool.PENCIL)
			_on_drawing_tool_box_item_selected(Enums.DrawingTool.PENCIL)
		if Input.is_action_just_pressed(draw_tool_keybinds[Enums.DrawingTool.BRUSH], true):
			drawing_tool_box.select(Enums.DrawingTool.BRUSH)
			_on_drawing_tool_box_item_selected(Enums.DrawingTool.BRUSH)
		if Input.is_action_just_pressed(draw_tool_keybinds[Enums.DrawingTool.ERASER_PENCIL], true):
			drawing_tool_box.select(Enums.DrawingTool.ERASER_PENCIL)
			_on_drawing_tool_box_item_selected(Enums.DrawingTool.ERASER_PENCIL)
		if Input.is_action_just_pressed(draw_tool_keybinds[Enums.DrawingTool.ERASER_BRUSH], true):
			drawing_tool_box.select(Enums.DrawingTool.ERASER_BRUSH)
			_on_drawing_tool_box_item_selected(Enums.DrawingTool.ERASER_BRUSH)
		if Input.is_action_just_pressed(draw_tool_keybinds[Enums.DrawingTool.MOVE], true):
			drawing_tool_box.select(Enums.DrawingTool.MOVE)
			_on_drawing_tool_box_item_selected(Enums.DrawingTool.MOVE)
	
	if canvases[cc].settings.app_mode == Enums.AppMode.PLANNING:
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.SELECT], true):
			tool_box.select(Enums.Tool.SELECT)
			_on_tool_box_item_selected(Enums.Tool.SELECT)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.ADD_TEXT_ELEMENT], true):
			tool_box.select(Enums.Tool.ADD_TEXT_ELEMENT)
			_on_tool_box_item_selected(Enums.Tool.ADD_TEXT_ELEMENT)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.ADD_LINK_ELEMENT], true):
			tool_box.select(Enums.Tool.ADD_LINK_ELEMENT)
			_on_tool_box_item_selected(Enums.Tool.ADD_LINK_ELEMENT)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.ADD_LIST], true):
			tool_box.select(Enums.Tool.ADD_LIST)
			_on_tool_box_item_selected(Enums.Tool.ADD_LIST)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.REMOVE_ELEMENT], true):
			tool_box.select(Enums.Tool.REMOVE_ELEMENT)
			_on_tool_box_item_selected(Enums.Tool.REMOVE_ELEMENT)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.STYLE_SETTINGS], true):
			tool_box.select(Enums.Tool.STYLE_SETTINGS)
			_on_tool_box_item_selected(Enums.Tool.STYLE_SETTINGS)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.ADD_CONNECTION], true):
			tool_box.select(Enums.Tool.ADD_CONNECTION)
			_on_tool_box_item_selected(Enums.Tool.ADD_CONNECTION)
		if Input.is_action_just_pressed(tool_keybinds[Enums.Tool.REMOVE_CONNECTIONS], true):
			tool_box.select(Enums.Tool.REMOVE_CONNECTIONS)
			_on_tool_box_item_selected(Enums.Tool.REMOVE_CONNECTIONS)


func _notification(what):
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if is_saving_images:
			return
		exiting_app = true
		last_tab_before_exit = find_tab_index(cc) if (canvases.has(cc) and canvases[cc].opened_file_path != "") else 0
		confirmation_tab_save(0)
		#get_tree().quit() # Default behavior


func connect_signals() -> void:
	settings_drawer.show_shortcut_info_button.pressed.connect(toggle_shortcut_info_panel)
	settings_drawer.show_priorities.toggled.connect(_on_show_priorities_toggled)
	settings_drawer.show_priority_tool.toggled.connect(_on_show_priority_tool_toggled)
	settings_drawer.priority_filter.value_changed.connect(_on_priority_filter_value_changed)
	settings_drawer.open_user_folder_button.pressed.connect(_on_open_user_folder_requested)
	settings_drawer.open_file_location_button.pressed.connect(_on_open_file_location_requested)
	
	drawing_manager.requested_status_message.connect(_on_drawing_manager_status_message)
	drawing_manager.added_clipboard_image.connect(_on_drawing_manager_added_clipboard_image)
	drawing_manager.clipboard_images_changed.connect(_on_drawing_manager_clipboard_images_changed)
	
	drawing_tool_bar.color_picker_toggled.connect(_on_drawing_tool_bar_color_picker_toggled)
	drawing_tool_bar.brush_size_changed.connect(change_drawing_tool_cursor)
	drawing_tool_bar.brush_color_changed.connect(change_drawing_tool_cursor)
	drawing_tool_bar.swatch_added.connect(_on_drawing_tool_bar_swatch_added)
	drawing_tool_bar.swatch_removed.connect(_on_drawing_tooL_bar_swatch_removed)
	
	style_settings.preset_added.connect(_on_style_settings_preset_added)
	style_settings.preset_added_undo.connect(_on_style_settings_preset_added_undo)
	style_settings.preset_changed.connect(_on_style_settings_preset_changed)
	style_settings.preset_font_changed.connect(_on_style_settings_preset_font_changed)
	style_settings.preset_name_changed.connect(_on_style_settings_preset_name_changed)
	style_settings.individual_preset_changed.connect(_on_style_settings_individual_preset_changed)
	style_settings.preset_color_changed.connect(_on_style_settings_preset_color_changed)
	style_settings.preset_removed.connect(_on_style_settings_preset_removed)
	style_settings.preset_removed_undo.connect(_on_style_settings_preset_removed_undo)
	style_settings.request_single_preset_update.connect(_on_style_settings_request_update_single_preset)
	style_settings.preset_selected.connect(_on_style_settings_preset_selected)
	style_settings.order_changed.connect(_on_style_settings_order_changed)
	style_settings.preset_font_selected.connect(_on_style_settings_preset_font_selected)
	style_settings.individual_preset_font_selected.connect(_on_style_settings_individual_preset_font_selected)


func create_tool_keybinds() -> void:
	tool_keybinds[Enums.Tool.SELECT] = "select_element_tool"
	tool_keybinds[Enums.Tool.ADD_TEXT_ELEMENT] = "add_text_element_tool"
	tool_keybinds[Enums.Tool.ADD_LINK_ELEMENT] = "add_link_element_tool"
	tool_keybinds[Enums.Tool.ADD_LIST] = "add_list_tool"
	tool_keybinds[Enums.Tool.REMOVE_ELEMENT] = "remove_tool"
	tool_keybinds[Enums.Tool.STYLE_SETTINGS] = "style_settings_tool"
	tool_keybinds[Enums.Tool.ADD_CONNECTION] = "add_connection_tool"
	tool_keybinds[Enums.Tool.REMOVE_CONNECTIONS] = "remove_connection_tool"
	for tool in tool_keybinds:
		for event in InputMap.action_get_events(tool_keybinds[tool]):
			tool_box.set_item_text(tool, ("%s (%s)") % [tool_box.get_item_text(tool), event.as_text().split(" ")[0]])


func create_drawing_tool_keybinds() -> void:
	draw_tool_keybinds[Enums.DrawingTool.PENCIL] = "pencil_tool"
	draw_tool_keybinds[Enums.DrawingTool.BRUSH] = "brush_tool"
	draw_tool_keybinds[Enums.DrawingTool.ERASER_PENCIL] = "eraser_pencil_tool"
	draw_tool_keybinds[Enums.DrawingTool.ERASER_BRUSH] = "eraser_brush_tool"
	draw_tool_keybinds[Enums.DrawingTool.MOVE] = "drawing_move_tool"
	#draw_tool_keybinds[Enums.DrawingTool.BOX_SELECT] = "drawing_box_select_tool"
	
	for tool in draw_tool_keybinds:
		for event in InputMap.action_get_events(draw_tool_keybinds[tool]):
			drawing_tool_box.set_item_text(tool, ("%s (%s)") % [drawing_tool_box.get_item_text(tool), event.as_text().split(" ")[0]])
	set_toggle_mode_button_tooltip("Change to Drawing Mode")


func set_toggle_mode_button_tooltip(tooltip: String) -> void:
	toggle_mode_button.tooltip_text = tooltip
	for event in InputMap.action_get_events("switch_app_mode"):
		toggle_mode_button.tooltip_text = "%s (%s)" % [toggle_mode_button.tooltip_text, event.as_text().split(" ")[0]]
	toggle_mode_button.shortcut = Shortcut.new()
	toggle_mode_button.shortcut.events = InputMap.action_get_events("switch_app_mode")


func toggle_borderless_window() -> void:
	if get_window().mode == Window.Mode.MODE_WINDOWED or get_window().mode == Window.Mode.MODE_MAXIMIZED:
		last_window_mode = get_window().mode
		get_window().mode = Window.MODE_FULLSCREEN
		get_window().borderless = true
	elif get_window().mode == Window.MODE_FULLSCREEN:
		get_window().mode = last_window_mode
		get_window().borderless = false


func count_loaded_files() -> int:
	var count: int = 0
	for c_id in canvases:
		if canvases[c_id].save_state.is_loaded:
			count += 1
	return count


func get_selected_control() -> Control:
	if selected_control_exists():
		return canvases[cc].selected_control
	else:
		return null


func selected_control_exists() -> bool:
	return canvases.has(cc) and canvases[cc].selected_control


func undo_action(undo_redo: UndoRedo) -> void:
	var action_name: String = undo_redo.get_current_action_name().split("|")[0]
	# Skip over Select & Deselect Elements
	while action_name == "Selected" or action_name == "Deselected":
		undo_redo.undo()
		if !undo_redo.has_undo():
			return
		action_name = undo_redo.get_current_action_name().split("|")[0]
	undo_redo.undo()
	status_bar.add_status_message("Undo: %s" % [action_name])
	input_repeat_timer.start(0.5 if first_input_repeat else 0.1)
	first_input_repeat = false


func redo_action(undo_redo: UndoRedo) -> void:
	var last_action_id: int = undo_redo.get_current_action() + 1
	var action_name: String = undo_redo.get_action_name(last_action_id).split("|")[0]
	# Skip over Select & Deselect Elements
	while action_name == "Selected" or action_name == "Deselected":
		undo_redo.redo()
		if !undo_redo.has_redo():
			return
		last_action_id = undo_redo.get_current_action() + 1
		action_name = undo_redo.get_action_name(last_action_id).split("|")[0]
	undo_redo.redo()
	status_bar.add_status_message("Redo: %s" % action_name)
	input_repeat_timer.start(0.5 if first_input_repeat else 0.1)
	first_input_repeat = false


func toggle_shortcut_info_panel() -> void:
	shortcut_info.visible = !shortcut_info.visible


func switch_main_canvas(id: int, force_load_same: bool = false) -> void:
	if is_saving_images:
		return
	if cc == id and !force_load_same:
		return
	if canvases.has(cc):	# Disable old canvas visibility
		canvases[cc].visible = false
	if canvases.has(id):
		canvases[id].visible = true
	cc = id
	if is_at_startup:
		return
	if file_tab_bar.tab_count == 0:
		file_tab_bar.add_tab("")
	if !canvases[cc].save_state.is_loaded and canvases[cc].opened_file_path != "":
		load_file(canvases[cc].opened_file_path)
	elif canvases[cc].save_state.is_loaded:
		set_tab_name_and_title_from_canvas(cc)
	drawing_manager.change_active_canvas_drawing_group(cc)
	pan_indicator_camera.set_canvas_size(canvases[cc].size)
	pan_indicator_camera.force_update_subviewport()
	canvases[cc].deselect_any()
	canvases[cc].unassign_selected_preset_style()
	style_settings.erase_everything()
	style_settings.rebuild_options_and_dictionary_from_canvas(canvases[cc].style_presets)
	settings_drawer.toggle_open_file_location_button(canvases[cc].opened_file_path != "")
	drawing_tool_bar.change_settings(canvases[cc].drawing_settings)
	drawing_tool_box.select(canvases[cc].drawing_settings.selected_tool)
	drawing_tool_bar.delete_color_picker_swatches()
	drawing_tool_bar.add_color_picker_swatches_from_array(canvases[cc].swatches)
	_on_drawing_tool_box_item_selected(canvases[cc].drawing_settings.selected_tool)
	call_deferred("_on_canvas_changed_zoom")
	call_deferred("_on_canvas_changed_position")
	if canvases[cc].save_state.is_created:
		settings_drawer.update_data(canvases[cc].settings)
	if canvases[cc].settings.app_mode == Enums.AppMode.DRAWING:
		_on_toggle_mode_toggled(true)
		toggle_mode_button.set_pressed_no_signal(true)
	else:
		_on_toggle_mode_toggled(false)
		toggle_mode_button.set_pressed_no_signal(false)


func set_current_tab_title(title: String, tooltip: String, token: String) -> void:
	file_tab_bar.set_tab_title(file_tab_bar.current_tab, "%s%s" % [title, token])
	file_tab_bar.set_tab_tooltip(file_tab_bar.current_tab, "%s%s" % [token, tooltip])
	#DisplayServer.window_set_title("GPlanner %s: %s" % [app_version, tooltip])
	get_tree().root.title = ("GPlanner %s: %s%s" % [app_version, tooltip, token])


func set_tab_name_and_title_from_canvas(c_id: int) -> void:
	var token: String = "(*)" if canvases[c_id].has_changes() else ""
	if canvases[c_id].opened_file_path == "":
		set_current_tab_title("New File", "New File", token)
	else:
		set_current_tab_title(canvases[c_id].file_name_short, canvases[c_id].opened_file_path, token)


func new_file(add_canvas: bool, show_status: bool = true) -> int:
	var new_canvas: PlannerCanvas
	if add_canvas:
		new_canvas = load(GlobalScenes.planner_canvas_scene).instantiate()
		add_child(new_canvas)
		new_canvas.name = "PlanningCanvas"
		drawing_manager.move_to_front()
		margin_container.move_to_front()
		style_settings.move_to_front()
		settings_drawer.move_to_front()
		bottom_bar.move_to_front()
		status_bar.move_to_front()
		new_canvas.id = max_canvas_id
		max_canvas_id += 1
		canvases[new_canvas.id] = new_canvas
		connect_planner_canvas_signals(new_canvas)
		new_canvas.priority_colors = priority_colors
		new_canvas.zoom_limits = zoom_limits
		new_canvas.zoom_speed = zoom_speed
		new_canvas.cycle_zoom_levels = cycle_zoom_levels
		new_canvas.undo_redo = UndoRedo.new()
		new_canvas.undo_redo.max_steps = max_undo_steps
		drawing_manager.add_canvas_drawing_group(new_canvas.id, new_canvas.undo_redo)
		new_canvas.drawing_manager = drawing_manager
		new_canvas.save_state.is_created = true
	elif canvases.has(cc):
		new_canvas = canvases[cc]
		new_canvas.erase_everything()
		drawing_manager.clear_canvas_drawing_group(cc)
		_on_toggle_mode_toggled(false)
		toggle_mode_button.set_pressed_no_signal(false)
	else:
		return -1
	
	new_canvas.new_canvas()
	if show_status:
		#DisplayServer.window_set_title("GPlanner %s: New File" % [app_version])
		get_tree().root.title = ("GPlanner %s: New File" % [app_version])
		status_bar.update_status_file("New File")
	tool_box.select(Enums.Tool.SELECT)
	settings_drawer.toggle_open_file_location_button(false)
	if canvases[new_canvas.id].save_state.is_created:
		settings_drawer.update_data(canvases[new_canvas.id].settings)
	_on_tool_box_item_selected(Enums.Tool.SELECT)
	_on_canvas_changed_position()
	_on_canvas_changed_zoom()
	return new_canvas.id


func connect_planner_canvas_signals(new_canvas: PlannerCanvas) -> void:
	new_canvas.done_adding_elements.connect(_on_canvas_done_adding_elements)
	new_canvas.changed_zoom.connect(_on_canvas_changed_zoom)
	new_canvas.changed_position.connect(_on_canvas_changed_position)
	new_canvas.has_changed.connect(_on_canvas_has_changed.bind(new_canvas.id))
	new_canvas.has_selected_control.connect(_on_canvas_has_selected_control)
	new_canvas.has_deselected_control.connect(_on_canvas_has_deselected_control)
	new_canvas.status_message_requested.connect(_on_canvas_status_message_requested)
	new_canvas.single_style_setting_change_requested.connect(_on_canvas_single_style_setting_change_requested)
	new_canvas.request_style_font_change.connect(_on_canvas_requested_style_font_change)
	new_canvas.individual_style_font_change_requested.connect(_on_canvas_individual_style_font_change_requested)
	new_canvas.request_open_link_element.connect(_on_request_open_link_element)


func _on_request_open_link_element(element: LinkElement) -> void:
	if element.trusted_link:
		var link: String = element.get_link()
		OS.shell_open(link)
	else:
		opening_link_element = element
		var link: String = element.get_link()
		open_link_confirmation.popup()
		confirm_link_label.text = link
		trust_link_checkbox.set_pressed_no_signal(false)


# DrawingManager screenshots & saves the images & sends a signal when it's done
func save_images() -> void:
	drawing_manager.finished_saving.connect(_on_drawing_manager_finished_saving.bind(cc), CONNECT_ONE_SHOT)
	if drawing_manager.save_if_canvas_drawing_group_has_changes(cc):
		prepare_to_save_images_lock_UI()


# is_saving_images & the DrawingManager Curtain block most of the user input that interfere with image screenshotting
func prepare_to_save_images_lock_UI() -> void:
	saved_window_mode = get_window().mode
	saved_borderless_mode = get_window().borderless
	is_saving_images = true
	file_tab_bar.visible = false
	get_window().unresizable = true


func finish_saving_images_unlock_UI() -> void:
	is_saving_images = false
	file_tab_bar.visible = true
	get_window().unresizable = false
	get_window().mode = saved_window_mode
	get_window().borderless = saved_borderless_mode


func save_file(path: String) -> void:
	if !canvases.has(cc):
		return
	if is_saving_images:
		return
	
	canvases[cc].set_file_names(path)
	var file = FileAccess.open(path, FileAccess.WRITE)
	var save_data: Dictionary
	if file == null:
		var error = error_string(FileAccess.get_open_error())
		push_error("FileAcces error: %s", error)
		status_bar.update_status_file_stay_visible("Error %s when saving file to path: %s" % [error, path], GlobalColors.ui_red)
		return
	
	save_data = {
		"AppVersion": app_version,
		"State": canvases[cc].canvas_state_to_json(),
		"StylePresets": canvases[cc].all_presets_to_json(),
		"Elements": canvases[cc].all_elements_to_Json(),
		"Lists": canvases[cc].all_lists_to_json(),
		"Connections": canvases[cc].all_connection_pairs_to_json(),
		"DrawingRegions": drawing_manager.drawing_region_data_to_json(),
		"DrawingSettings": canvases[cc].drawing_settings.to_json(),
		"Swatches": canvases[cc].all_swatches_to_json(),
	}
	
	var success: bool = file.store_string(JSON.stringify(save_data, "\t"))
	if success:
		get_tree().root.title = ("GPlanner %s: %s" % [app_version, path])
		# If drawing in the time between saving the images and saving the file
		if !drawing_manager.canvas_drawing_group_has_changes(cc):
			canvases[cc].reset_save_state(true)
		canvases[cc].undo_redo.clear_history()
		status_bar.add_status_message("Undo history cleared")
		status_bar.update_status_file("File saved to path: %s" % path, GlobalColors.ui_green)
		settings_drawer.toggle_open_file_location_button(true)
		set_tab_name_and_title_from_canvas(cc)
		print("Saved %s" % path)
	else:
		status_bar.update_status_file_stay_visible("Error when saving file to path: %s" % path, GlobalColors.ui_red)
	file.close()


func load_file(path: String, app_startup: bool = false) -> void:
	if is_saving_images:
		return
	var file
	if FileAccess.file_exists(path):
		file = FileAccess.open(path, FileAccess.READ)
		if file == null:
			push_error("FileAcces open error: ", FileAccess.get_open_error())
			return
	else:
		push_error("File doesn't exist: %s" % [path])
		status_bar.update_status_file_stay_visible("File not found: %s" % [path], GlobalColors.ui_red)
		set_current_tab_title("New File", "New File", "")
		return
	
	var content = file.get_as_text()
	file.close()
	var data = JSON.parse_string(content)
	
	if data == null:
		status_bar.update_status_file_stay_visible("Can't load file / Can't parse JSON string: %s" % path, GlobalColors.ui_red)
		push_error("Can't parse JSON string @ main.gd:load_file()")
		return
	
	if data.has("State"):
		var state = data["State"]
		canvases[cc].opened_file_path = path
		canvases[cc].file_name_short = path.get_file().get_slice(".", 0)	# For tab name or referring to the file in general
		canvases[cc].rebuild_canvas_state(state)
		if data.has("StylePresets"):
			canvases[cc].update_all_style_presets(style_settings.get_presets_dictionary_from_json(data["StylePresets"]))
			if !app_startup:		# Not triggering this if not switching tab / canvas, which does happen at app start
				style_settings.erase_everything()
				style_settings.rebuild_options_and_dictionary_from_canvas(canvases[cc].style_presets)
	
	drawing_manager.clear_canvas_drawing_group(cc)
	if data.has("Elements"):
		canvases[cc].rebuild_elements(data["Elements"])
	if data.has("Lists"):
		canvases[cc].rebuild_lists(data["Lists"])
	if data.has("Connections"):
		canvases[cc].rebuild_connections(data["Connections"])
	if data.has("DrawingSettings"):
		canvases[cc].drawing_settings.rebuild_from_json(data["DrawingSettings"])
	if data.has("Swatches"):
		canvases[cc].rebuild_swatches(data["Swatches"])
	if data.has("DrawingRegions"):
		#print("Load drawing %d %s" % [cc, "at app startup" if app_startup else ""])
		drawing_manager.rebuild_paths_from_json(cc, data["DrawingRegions"])
		if !app_startup:
			drawing_manager.change_active_canvas_drawing_group(cc)
		else:
			drawing_tool_bar.add_color_picker_swatches_from_array(canvases[cc].swatches)
	if data.has("AppVersion"):
		var file_version: String = data["AppVersion"]
		if file_version != app_version:
			compare_app_versions(file_version)
	else:
		compare_app_versions("")
	
	status_bar.update_status_file("File loaded: %s" % path, GlobalColors.ui_green)
	canvases[cc].canvas_changed(true)
	canvases[cc].save_state.is_created = true
	canvases[cc].save_state.is_loaded = true
	settings_drawer.update_data(canvases[cc].settings)
	if tab_to_canvas[file_tab_bar.current_tab] == cc:
		drawing_manager.change_active_canvas_drawing_group(cc, true)
	set_tab_name_and_title_from_canvas(cc)
	_on_canvas_changed_position()
	_on_canvas_changed_zoom()


# NOTE Also saves window state + Default & UI fonts + Swap Pan & Zoom keybinds
# Will eventually save more global settings (independent of files) and get renamed
func save_opened_file_paths_and_quit(path: String) -> void:
	var file = FileAccess.open("user://" + path, FileAccess.WRITE)
	var save_data: Dictionary
	var opened_files: Dictionary
	if file == null:
		push_error("FileAcces open error: ", FileAccess.get_open_error())
		return
	# Save opened file paths in tab order, when re-opened canvases will inherit their tab IDs
	for tab_id in tab_to_canvas:
		var c_id: int = tab_to_canvas[tab_id]
		if canvases[c_id].opened_file_path != "":
			opened_files[tab_id] = canvases[c_id].opened_file_path
			print("Saving tab %d canvas %d file location: %s" % [tab_id, c_id, canvases[c_id].opened_file_path])
	save_data["OpenedFiles"] = opened_files
	# Canvas IDs will change at startup, aren't consistent between sessions because they aren't saved
	# Tabs will be in the range [0 ~ tabs-1] and so will canvas IDs corresponding 1:1 with tabs (until a tab gets closed or moved, but tab_to_canvas dictionary will be accurate)
	save_data["CurrentID"] = last_tab_before_exit
	save_data["WindowState"] = get_window_state_json()
	save_data["DefaultFont"] = style_settings.get_default_font_to_json()
	save_data["UIFont"] = style_settings.get_ui_font_to_json()
	save_data["SwapPanZoom"] = shortcut_info.get_swap_pan_zoom_value()
	file.store_string(JSON.stringify(save_data, "\t"))
	file.close()
	get_tree().quit()


func load_opened_file_paths(path: String) -> int:
	if FileAccess.file_exists("user://" + path):
		var file = FileAccess.open("user://" + path, FileAccess.READ)
		if file == null:
			push_error("FileAcces open error: ", FileAccess.get_open_error())
			return 0
		
		var content = file.get_as_text()
		file.close()
		var data = JSON.parse_string(content)
		if data == null:
			status_bar.update_status_file_stay_visible("Can't load file / Can't parse JSON string: %s" % path, GlobalColors.ui_red)
			push_error("Can't parse JSON string @ main.gd:load_file()")
			return 0
		else:
			if !data.has("OpenedFiles"):
				push_error("No files found!")
				return 0
			var files = data["OpenedFiles"]
			var current = int(data["CurrentID"])
			if data.has("WindowState"):
				restore_window_state(data["WindowState"])
			if data.has("DefaultFont") and data["DefaultFont"].size() > 0:
				style_settings.set_default_font_settings_from_dict(data["DefaultFont"])
			if data.has("UIFont") and data["UIFont"].size() > 0:
				style_settings.set_ui_font_settings_from_dict(data["UIFont"])
			if data.has("SwapPanZoom") and bool(data["SwapPanZoom"]):
				shortcut_info.swap_pan_and_cycle_zoom_shortcuts(true)
				shortcut_info.set_swap_pan_zoom_checkbox_no_signal(true)
			for f in files:
				if files[f] != "":
					var tab_name: String = files[f].get_file().get_slice(".", 0)	# For tab name or referring to the file in general
					_on_add_file_button_pressed(tab_name)	# new_file(), new tab, switch tab -> switch_main_canvas()
					if cc == current:	# Load file that was opened last session
						load_file(files[f], true)
					else:			# Store file path for all other files, for future load
						canvases[cc].opened_file_path = files[f]
						canvases[cc].save_state.is_loaded = false
			if files.size() == 0:	# No files
				_on_add_file_button_pressed()
			return current
	else:
		# Create empty file on first time load
		var file = FileAccess.open("user://" + path, FileAccess.WRITE)
		var save_data: Dictionary = { 0: "" }
		file.store_string(JSON.stringify(save_data, "\t"))
		file.close()
		return 0


# After loading all files, go to the active file that was in use when the last session ended
func post_load_select_active_canvas(canvas_id: int) -> void:
	if canvases.has(canvas_id):
		if file_tab_bar.current_tab == canvas_id:
			switch_main_canvas(canvas_id, true)
		else:
			file_tab_bar.current_tab = canvas_id
		if canvases[canvas_id].settings.app_mode == Enums.AppMode.DRAWING:
			_on_toggle_mode_toggled(true)
			toggle_mode_button.set_pressed_no_signal(true)
		else:
			_on_toggle_mode_toggled(false)
			toggle_mode_button.set_pressed_no_signal(false)
	else:	# Select last tab (if any exist, it will be valid)
		push_error("Tab indicated at startup doesn't exist / have a planner canvas file corresponding to it.")
		file_tab_bar.current_tab = file_tab_bar.tab_count - 1


func get_window_state_json() -> Dictionary:
	var dict: Dictionary
	var win_position: Vector2i = DisplayServer.window_get_position()
	var win_size: Vector2i = DisplayServer.window_get_size()
	dict["current_screen"] = DisplayServer.window_get_current_screen()
	dict["window_position_x"] = win_position.x
	dict["window_position_y"] = win_position.y
	dict["window_size_x"] = win_size.x
	dict["window_size_y"] = win_size.y
	dict["window_mode"] = get_window().mode
	return dict


func restore_window_state(dict: Dictionary) -> void:
	if Engine.is_embedded_in_editor():
		return
	var screen: int = dict["current_screen"]
	var win: Window = get_window()
	var win_mode: Window.Mode = dict["window_mode"] as Window.Mode
	DisplayServer.window_set_current_screen(screen)
	if win_mode == Window.MODE_MAXIMIZED:
		win.mode = Window.MODE_MAXIMIZED
	elif win_mode == Window.MODE_FULLSCREEN:
		win.mode = Window.MODE_FULLSCREEN
	elif win_mode == Window.MODE_WINDOWED:
		var win_position: Vector2i = Vector2i(dict["window_position_x"], dict["window_position_y"])
		var win_size: Vector2i = Vector2i(dict["window_size_x"], dict["window_size_y"])
		win.mode = Window.MODE_WINDOWED
		win.position = win_position
		win.size = win_size


func close_tab(tab: int) -> void:
	if is_saving_images:
		return
	
	if file_tab_bar.tab_count >= 1:
		canvases[tab_to_canvas[tab]].queue_free()
		canvases.erase(tab_to_canvas[tab])
		drawing_manager.erase_canvas_drawing_group(tab_to_canvas[tab])
		var tab_id = tab
		while tab_id < file_tab_bar.tab_count - 1:
			tab_to_canvas[tab_id] = tab_to_canvas[tab_id + 1]
			tab_id += 1
		tab_to_canvas.erase(file_tab_bar.tab_count - 1)
		file_tab_bar.remove_tab(tab)
	if file_tab_bar.tab_count <= 0:
		_on_add_file_button_pressed()


# Increments the tab from 0 to tab_count, checking if the file in the tab has changes 
# And showing a dialog box "exit_tab_confirmation" to confirm the save
# exit_tab_confirmation dialog or _on_drawing_manager_finished_saving also calls confirmation_tab_save(current_tab + 1) after
# either on file save / no save or after saving images + file (as the canvas.save_state.set_requested_action() to be executed later in execute_file_action(), because saving images is asynchronous)
func confirmation_tab_save(tab: int) -> void:
	if is_saving_images:
		return
	
	if tab == file_tab_bar.tab_count:	# If past the last tab, finish cycling and quit app / return
		if exiting_app:
			save_opened_file_paths_and_quit(opened_files_file_name)
		return
	if !tab_to_canvas.has(tab):
		push_error("Tab %d not found!" % [tab])
		return
	if canvases[tab_to_canvas[tab]].has_changes():
		file_tab_bar.current_tab = tab		# Also calls switch_main_canvas()
		exit_tab_confirmation.dialog_text = ("Save %s?" % [canvases[tab_to_canvas[tab]].file_name_short])
		exit_tab_confirmation.visible = true
	else:
		confirmation_tab_save(tab + 1)


func execute_file_action(act: Enums.RequestedActionType) -> void:
	match act:
		Enums.RequestedActionType.NEW_BUTTON:
			canvases[cc].reset_save_state(true)
			_on_new_button_pressed()
		Enums.RequestedActionType.LOAD_BUTTON:
			_on_load_button_pressed()
		Enums.RequestedActionType.CLOSE_TAB_BUTTON:
			var tab: int = tab_from_canvas_id(cc)
			if tab >= 0:
				_on_file_tab_bar_tab_close_pressed(tab)
		Enums.RequestedActionType.CONFIRMATION_TAB:
			var tab: int = tab_from_canvas_id(cc)
			if tab >= 0:
				confirmation_tab_save(tab)


func tab_from_canvas_id(c_id: int) -> int:
	if !canvases.has(c_id):
		return -1
	for tab in tab_to_canvas:
		if tab_to_canvas[tab] == c_id:
			return tab
	return -1


func disable_input() -> bool:
	var popup_visible: bool = file_dialog_load.visible or file_dialog_save.visible or new_file_confirmation.visible or load_file_confirmation.visible or close_tab_confirmation.visible or exit_tab_confirmation.visible
	var gui_focus_owner: Control = get_window().gui_get_focus_owner()
	var text_edit_focused: bool = false
	if gui_focus_owner:
		text_edit_focused = (gui_focus_owner is LineEdit) or (gui_focus_owner is TextEdit) or (gui_focus_owner is OptionButton)
	return text_edit_focused or is_saving_images or popup_visible


# Cursor size limit 256x256, on web 128x128; Switching to a TextureRect based cursor beyond that
func change_drawing_tool_cursor() -> void:
	if !canvases.has(cc):
		return
	var tool: Enums.DrawingTool = drawing_tool_bar.settings.selected_tool as Enums.DrawingTool
	if canvases[cc].settings.app_mode == Enums.AppMode.PLANNING:
		#Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
		using_cursor_image = false
	else:
		match tool:
			Enums.DrawingTool.PENCIL:
				Input.set_custom_mouse_cursor(pencil_cursor, Input.CURSOR_HELP, Vector2(2.0, 26.0))
				using_cursor_image = false
			Enums.DrawingTool.ERASER_PENCIL:
				Input.set_custom_mouse_cursor(eraser_pencil_cursor, Input.CURSOR_HELP, Vector2(4.5, 26.0))
				using_cursor_image = false
			Enums.DrawingTool.MOVE:#, Enums.DrawingTool.BOX_SELECT:
				Input.set_custom_mouse_cursor(hand_cursor, Input.CURSOR_HELP, Vector2(9.0, 0.0))
				using_cursor_image = false
			Enums.DrawingTool.BRUSH:
				var img = Image.new()
				var b_size: float = canvases[cc].drawing_settings.brush_settings.size * canvases[cc].scale.x
				if b_size > 127.0:
					using_cursor_image = true
					img.load_svg_from_string(get_2circle_svg(b_size, ceilf(b_size / 40.0 + 1.0), canvases[cc].drawing_settings.brush_settings.color, 0.5))
					cursor_big_brush.texture = ImageTexture.create_from_image(img)
					cursor_big_brush.size = Vector2(b_size, b_size)
				else:
					using_cursor_image = false
					b_size = clampf(b_size, 4.0, 127.0)
					img.load_svg_from_string(get_circle_svg(b_size, ceilf(b_size / 40.0 + 1.0), canvases[cc].drawing_settings.brush_settings.color, 0.5))
					Input.set_custom_mouse_cursor(img, Input.CURSOR_HELP, img.get_size() * 0.5)
			Enums.DrawingTool.ERASER_BRUSH:
				var img = Image.new()
				var b_size: float = canvases[cc].drawing_settings.eraser_brush_settings.size * canvases[cc].scale.x
				if b_size > 127.0:
					using_cursor_image = true
					img.load_svg_from_string(get_2circle_svg(b_size, ceilf(b_size / 40.0 + 1.0), GlobalColors.eraser_brush_color, 0.5))
					cursor_big_brush.texture = ImageTexture.create_from_image(img)
					cursor_big_brush.size = Vector2(b_size, b_size)
				else:
					using_cursor_image = false
					b_size = clampf(b_size, 4.0, 127.0)
					img.load_svg_from_string(get_circle_svg(b_size, ceilf(b_size / 40.0 + 1.0), GlobalColors.eraser_brush_color, 0.5))
					Input.set_custom_mouse_cursor(img, Input.CURSOR_HELP, img.get_size() * 0.5)
	use_mouse_cursor_big_brush()


# Toggles between replacing CursorHelp with TextureRect and default CursorHelp and returns true or false if TextureRect position needs to be updated
func use_mouse_cursor_big_brush() -> bool:
	if using_cursor_image and Input.get_current_cursor_shape() == Input.CURSOR_HELP:
		if Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			cursor_big_brush.visible = true
			Input.set_mouse_mode(Input.MOUSE_MODE_HIDDEN)
		return true
	else:
		if Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			cursor_big_brush.visible = false
			Input.set_mouse_mode(Input.MOUSE_MODE_VISIBLE)
		return false


func get_circle_svg(img_size: float, stroke_width: float, color: Color, transparency: float) -> String:
	return "<svg width=%d height=%d>
			<circle r=%0.2f cx=%0.2f cy=%0.2f fill=none stroke=#%s stroke-width=%0.2f stroke-opacity=%0.2f/>
			</svg>" % [
		int(img_size), int(img_size), 
		(img_size * 0.5 - stroke_width * 0.5), (img_size * 0.5), (img_size * 0.5), color.to_html(false), stroke_width, transparency
	]


func get_2circle_svg(img_size: float, stroke_width: float, color: Color, transparency: float) -> String:
	var original_color: Color = color
	if color.v > 0.5:
		color = color.darkened(0.25)
	else:
		color = color.lightened(0.25)
	return "<svg width=%d height=%d>
	<circle r=%0.2f cx=%0.2f cy=%0.2f fill=none stroke=#%s stroke-width=%0.2f stroke-opacity=%0.2f/>
	<circle r=%0.2f cx=%0.2f cy=%0.2f fill=none stroke=#%s stroke-width=%0.2f stroke-opacity=%0.2f/>
	</svg>" % [
		int(img_size), int(img_size), 
		(img_size * 0.5 - stroke_width * 0.75), (img_size * 0.5), (img_size * 0.5), original_color.to_html(false), stroke_width * 0.5, transparency,
		(img_size * 0.5 - stroke_width * 0.25), (img_size * 0.5), (img_size * 0.5), color.to_html(false), stroke_width * 0.5, transparency
	]


func change_accent_color(c: Color) -> void:
	if !canvases.has(cc):
		return
	if canvases[cc].settings.app_mode == Enums.AppMode.PLANNING:
		tool_box.theme.get_stylebox("panel", "ItemList").border_color = c
		style_settings.set_accent_color(c)
	if canvases[cc].settings.app_mode == Enums.AppMode.DRAWING:
		drawing_tool_box.theme.get_stylebox("panel", "ItemList").border_color = c
		drawing_tool_bar.set_accent_color(c)
	settings_drawer.set_accent_color(c)
	zoom_indicator.set_accent_color(c)
	button_theme.get_stylebox("focus", "Button").border_color = c
	button_theme.get_stylebox("hover", "Button").border_color = c
	button_theme.get_stylebox("hover_pressed", "Button").border_color = c
	button_theme.get_stylebox("normal", "Button").border_color = c
	button_theme.get_stylebox("pressed", "Button").border_color = c
	popup_dialog_theme.get_stylebox("panel", "AcceptDialog").border_color = c
	popup_dialog_theme.get_stylebox("embedded_border", "AcceptDialog").border_color = c
	popup_dialog_theme.get_stylebox("embedded_unfocused_border", "AcceptDialog").border_color = c
	popup_dialog_theme.get_stylebox("embedded_border", "Window").border_color = c
	popup_dialog_theme.get_stylebox("embedded_unfocused_border", "Window").border_color = c
	bottom_bar.theme.get_stylebox("grabber", "HScrollBar").bg_color = c
	bottom_bar.theme.get_stylebox("grabber_highlight", "HScrollBar").bg_color = c.lightened(0.15)
	bottom_bar.theme.get_stylebox("grabber_pressed", "HScrollBar").bg_color = c.lightened(0.30)


func find_tab_index(canvas_idx: int) -> int:
	for tab_idx in tab_to_canvas:
		if tab_to_canvas[tab_idx] == canvas_idx:
			return tab_idx
	push_error("Canvas ID not found in tab_to_canvas!")
	return 0


func move_tab_to_index(from: int, to: int) -> void:
	# Swap higher with lower until reaching target
	if to < from:
		for i in range(from, to, -1):
			var canvas_id1: int = tab_to_canvas[i]
			var canvas_id2: int = tab_to_canvas[i-1]
			tab_to_canvas[i] = canvas_id2
			tab_to_canvas[i-1] = canvas_id1
	# Swap lower with higher until reaching target
	if to > from:
		for i in range(from, to):
			var canvas_id1: int = tab_to_canvas[i]
			var canvas_id2: int = tab_to_canvas[i+1]
			tab_to_canvas[i] = canvas_id2
			tab_to_canvas[i+1] = canvas_id1


func _on_open_user_folder_requested() -> void:
	OS.shell_show_in_file_manager(ProjectSettings.globalize_path("user://"))


func _on_open_file_location_requested() -> void:
	if !canvases.has(cc) or canvases[cc].opened_file_path == "":
		return
	OS.shell_show_in_file_manager(canvases[cc].opened_file_path)


func _on_tool_box_item_selected(index: Enums.Tool) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].tool_id = index
	
	var move_images: bool = true if index == Enums.Tool.SELECT else false
	drawing_manager.toggle_clipboard_image_input(move_images)
	if index != Enums.Tool.ADD_CONNECTION:
		canvases[cc].reset_adding_connection()
	if index == Enums.Tool.STYLE_SETTINGS:
		style_settings.toggle_visible(true)
	elif index != Enums.Tool.STYLE_SETTINGS and style_settings.is_panel_visible():
		style_settings.toggle_visible(false)


func compare_app_versions(file_version: String) -> void:
	if file_version == "":
		status_bar.add_status_message("File was saved with older app version!", GlobalColors.ui_yellow)
		return
	var app_split: PackedStringArray = app_version.split(".")
	var file_split: PackedStringArray = file_version.split(".")
	var release_app: int = int(app_split[0])
	var release_file: int = int(file_split[0])
	var major_app: int = int(app_split[1])
	var major_file: int = int(file_split[1])
	var minor_app: int = int(app_split[2])
	var minor_file: int = int(file_split[2])
	var file_in_the_past: bool = false
	var file_in_the_future: bool = false
	if release_app == release_file:
		if major_app == major_file:
			if minor_app == minor_file:
				return
			elif minor_app < minor_file:
				file_in_the_future = true
			elif minor_app > minor_file:
				file_in_the_past = true
		elif major_app < major_file:
			file_in_the_future = true
		elif major_app > major_file:
			file_in_the_past = true
	elif release_app < release_file:
		file_in_the_future = true
	elif release_app > release_file:
		file_in_the_past = true
	if file_in_the_future:
		status_bar.add_status_message("File was saved with newer app version %s!" % [file_version], GlobalColors.ui_red)
	if file_in_the_past:
		status_bar.add_status_message("File was saved with old app version %s!" % [file_version], GlobalColors.ui_yellow)


func _on_new_button_pressed() -> void:
	if is_saving_images:
		return
	if canvases.size() == 0:
		new_file(true)
		set_current_tab_title("New File", "New File", "")
	if canvases.has(cc) and !canvases[cc].has_changes():
		new_file(false)
		set_current_tab_title("New File", "New File", "")
	else:
		new_file_confirmation.visible = true
		new_file_confirmation.dialog_text = ("This will erase any unsaved changes.\nSave %s?" % [canvases[cc].file_name_short])


func _on_new_file_confirmation_confirmed() -> void:
	canvases[cc].set_requested_save_action(Enums.RequestedActionType.NEW_BUTTON)
	_on_save_button_pressed()


func _on_new_file_confirmation_custom_action(action: StringName) -> void:
	if action == "no_save":
		new_file(false)
		set_current_tab_title("New File", "New File", "")
	new_file_confirmation.visible = false


func _on_save_button_pressed() -> void:
	if is_saving_images:
		return
	if canvases[cc].opened_file_path == "":
		file_dialog_save.visible = true
	elif drawing_manager.canvas_drawing_group_has_changes(cc):
		if close_this_tab:
			close_this_tab = false
			canvases[cc].set_requested_save_action(Enums.RequestedActionType.CLOSE_TAB_BUTTON)
		if exiting_app:
			canvases[cc].set_requested_save_action(Enums.RequestedActionType.CONFIRMATION_TAB)
		save_images()
	else:
		var new_file_requested: bool = true if canvases[cc].get_requested_save_action() == Enums.RequestedActionType.NEW_BUTTON else false
		save_file(canvases[cc].opened_file_path)
		if show_load_dialog:
			file_dialog_save.visible = false
			file_dialog_load.visible = true
			show_load_dialog = false
		if close_this_tab:
			close_this_tab = false
			close_tab(file_tab_bar.current_tab)
		if new_file_requested:
			new_file(false)
			set_current_tab_title("New File", "New File", "")
		if exiting_app:
			confirmation_tab_save(file_tab_bar.current_tab + 1)


func _on_save_as_button_pressed() -> void:
	if is_saving_images:
		return
	file_dialog_save.visible = true


func _on_file_dialog_save_file_selected(path: String) -> void:
	if drawing_manager.canvas_drawing_group_has_changes(cc):
		canvases[cc].set_file_names(path)
		if close_this_tab:
			close_this_tab = false
			canvases[cc].set_requested_save_action(Enums.RequestedActionType.CLOSE_TAB_BUTTON)
		if exiting_app:
			canvases[cc].set_requested_save_action(Enums.RequestedActionType.CONFIRMATION_TAB)
		save_images()
	else:
		var new_file_requested: bool = true if canvases[cc].get_requested_save_action() == Enums.RequestedActionType.NEW_BUTTON else false
		save_file(path)
		if show_load_dialog:
			file_dialog_save.visible = false
			file_dialog_load.visible = true
			show_load_dialog = false
		elif close_this_tab:
			close_this_tab = false
			close_tab(file_tab_bar.current_tab)
		if new_file_requested:
			new_file(false)
			set_current_tab_title("New File", "New File", "")
		if exiting_app:
			file_dialog_save.visible = false	# FileDialogSave is still showing as an exclusive window, need to show ExitTabConfirmation instead
			confirmation_tab_save(file_tab_bar.current_tab + 1)


func _on_file_dialog_save_canceled() -> void:
	show_load_dialog = false


func _on_load_button_pressed() -> void:
	if is_saving_images:
		return
	if canvases.has(cc) and canvases[cc].has_changes():
		load_file_confirmation.dialog_text = ("This will erase any unsaved changes.\nSave %s?" % [canvases[cc].file_name_short])
		load_file_confirmation.visible = true
	else:	# If empty file, load a new one without confirmation
		file_dialog_load.visible = true
		show_load_dialog = false


func _on_load_file_confirmation_confirmed() -> void:
	canvases[cc].set_requested_save_action(Enums.RequestedActionType.LOAD_BUTTON)
	if canvases[cc].opened_file_path == "":
		file_dialog_save.visible = true
		# Delay showing load file dialog until after closing save file dialog: _on_file_dialog_save_file_selected()
		show_load_dialog = true
	else:
		show_load_dialog = true
		_on_save_button_pressed()


func _on_load_file_confirmation_custom_action(action: StringName) -> void:
	if action == "no_save":
		load_file_confirmation.visible = false
		file_dialog_load.visible = true
		show_load_dialog = false


func _on_file_dialog_load_file_selected(path: String) -> void:
	if canvases.has(cc):
		canvases[cc].erase_everything()
	else:
		_on_add_file_button_pressed()
	load_file(path)


func _on_show_priorities_toggled(toggled_on: bool) -> void:
	canvases[cc].toggle_show_priorities(toggled_on)


func _on_priority_filter_value_changed(value: float) -> void:
	canvases[cc].change_priority_filter(int(value))


func _on_show_priority_tool_toggled(toggled_on: bool) -> void:
	canvases[cc].toggle_show_priority_tool(toggled_on)


func _on_canvas_done_adding_elements() -> void:
	tool_box.select(Enums.Tool.SELECT)
	_on_tool_box_item_selected(Enums.Tool.SELECT)


func _on_canvas_changed_zoom() -> void:
	if !canvases.has(cc):
		return
	zoom_indicator.update_zoom(canvases[cc].scale.x)
	pan_indicator_camera.update_zoom(canvases[cc].position, canvases[cc].scale.x)
	drawing_manager.scale = canvases[cc].scale
	drawing_manager.update_current_zoom(canvases[cc].scale.x)
	if canvases[cc].settings.app_mode == Enums.AppMode.DRAWING:
		change_drawing_tool_cursor()


func _on_canvas_changed_position() -> void:
	if !canvases.has(cc):
		return
	pan_indicator_camera.move_camera_and_highlight(canvases[cc].position)
	drawing_manager.position = canvases[cc].position


func _on_file_tab_bar_tab_changed(tab: int) -> void:
	if is_saving_images:
		return
	if tab_to_canvas.has(tab):
		switch_main_canvas(tab_to_canvas[tab])


func _on_add_file_button_pressed(tab_name: String = "New File") -> void:
	if is_saving_images:
		return
	var show_status: bool = true if tab_name == "New File" else false
	var canvas_id: int = new_file(true, show_status)
	canvases[canvas_id].file_name_short = tab_name
	tab_to_canvas[file_tab_bar.tab_count] = canvas_id
	file_tab_bar.add_tab(tab_name)
	file_tab_bar.current_tab = file_tab_bar.tab_count - 1	# Also switches to the new tab & calls switch_main_canvas(tab)


func _on_file_tab_bar_tab_close_pressed(tab: int) -> void:
	if is_saving_images:
		#if queued_file_action.is_empty():
			#queued_file_action.new_tab_action(FileActionType.CLOSE_TAB_BUTTON, tab)
		return
	if canvases[tab_to_canvas[tab]].has_changes():
		close_tab_confirmation.dialog_text = ("This will erase any unsaved changes.\nSave %s?" % [canvases[cc].file_name_short])
		close_tab_confirmation.visible = true
	else:
		close_tab(file_tab_bar.current_tab)


func _on_close_tab_confirmation_confirmed() -> void:
	# Delay after save dialog closed: _on_save_button_pressed() & _on_file_dialog_save_file_selected()
	close_this_tab = true
	_on_save_button_pressed()


func _on_close_tab_confirmation_custom_action(action: StringName) -> void:
	if action == "no_save":
		close_tab(file_tab_bar.current_tab)
		close_tab_confirmation.visible = false


func _on_exit_tab_confirmation_confirmed() -> void:
	if file_tab_bar.current_tab < file_tab_bar.tab_count:
		_on_save_button_pressed()


func _on_exit_tab_confirmation_custom_action(action: StringName) -> void:
	if action == "no_save":
		exit_tab_confirmation.visible = false
		if file_tab_bar.current_tab < file_tab_bar.tab_count:
			confirmation_tab_save(file_tab_bar.current_tab + 1)


func _on_exit_tab_confirmation_canceled() -> void:
	exiting_app = false


func _on_canvas_has_changed(id: int) -> void:
	#print("Canvas %d changed to %s" % [id, canvases[id].has_changes()])
	if canvases.has(id):
		set_tab_name_and_title_from_canvas(id)


func _on_style_settings_preset_added(preset: PresetStyle) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].update_single_style_preset(preset)


func _on_style_settings_preset_added_undo(preset: PresetStyle, selection_id: int) -> void:
	canvases[cc].undo_redo.create_action("Added Style Preset", UndoRedo.MERGE_DISABLE)
	canvases[cc].undo_redo.add_do_method(style_settings.add_preset.bind(preset.name, false))
	canvases[cc].undo_redo.add_undo_method(style_settings.remove_preset.bind(selection_id, false))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_individual_preset_changed(setting: Enums.StyleSetting, preset: PresetStyle, old_value: Variant, new_value: Variant) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].add_undo_for_individual_preset(setting, preset, old_value, new_value)


func _on_canvas_single_style_setting_change_requested(setting: Enums.StyleSetting, new_value: Variant, preset: PresetStyle) -> void:
	style_settings.set_individual_preset_single_setting(setting, new_value, preset)


func _on_canvas_individual_style_font_change_requested(preset: PresetStyle, which_font: Enums.FontEditMode, new_slot: Enums.PresetStyleFontSlot) -> void:
	style_settings.change_font_used_by_preset(preset, which_font, new_slot)


func _on_canvas_requested_style_font_change(preset: PresetStyle, slot: Enums.PresetStyleFontSlot, is_title_theme: bool) -> void:
	if is_title_theme:
		match slot:
			Enums.PresetStyleFontSlot.DEFAULT:
				preset.set_title_font(style_settings.fonts[0], Enums.PresetStyleFontSlot.DEFAULT, false)
			Enums.PresetStyleFontSlot.UI:
				preset.set_title_font(style_settings.fonts[1], Enums.PresetStyleFontSlot.UI, false)
	else:
		match slot:
			Enums.PresetStyleFontSlot.DEFAULT:
				preset.set_font(style_settings.fonts[0], Enums.PresetStyleFontSlot.DEFAULT)
			Enums.PresetStyleFontSlot.UI:
				preset.set_font(style_settings.fonts[1], Enums.PresetStyleFontSlot.UI)


func _on_style_settings_preset_changed(setting: Enums.StyleSetting, preset_selector_id: int, old_value: Variant, new_value: Variant) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].undo_redo.create_action("Set %s|%s" % [Enums.style_setting_names[setting], preset_selector_id], UndoRedo.MERGE_ENDS)
	canvases[cc].undo_redo.add_do_method(style_settings.set_existing_preset_single_setting.bind(setting, new_value, preset_selector_id))
	canvases[cc].undo_redo.add_undo_method(style_settings.set_existing_preset_single_setting.bind(setting, old_value, preset_selector_id))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_preset_font_changed(setting: Enums.StyleSetting, preset_font_order_id: int, old_value: Variant, new_value: Variant) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].undo_redo.create_action("Set %s|%s" % [Enums.style_setting_names[setting], preset_font_order_id], UndoRedo.MERGE_ENDS)
	canvases[cc].undo_redo.add_do_method(style_settings.set_preset_font_single_setting.bind(setting, new_value, preset_font_order_id))
	canvases[cc].undo_redo.add_undo_method(style_settings.set_preset_font_single_setting.bind(setting, old_value, preset_font_order_id))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_preset_name_changed(idx: int, old_name: String, new_name: String) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].undo_redo.create_action("Renamed Style Preset|%d" % [idx], UndoRedo.MERGE_ALL)
	canvases[cc].undo_redo.add_do_method(style_settings.rename_preset.bind(idx, new_name, false))
	canvases[cc].undo_redo.add_undo_method(style_settings.rename_preset.bind(idx, old_name, false))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_preset_color_changed(preset: PresetStyle) -> void:
	if !canvases.has(cc):
		return
	if preset.id == "individual":
		canvases[cc].update_connection_color(preset.element_id, preset.background_color)
	else:
		canvases[cc].update_connection_color_by_preset(preset.id)


func _on_style_settings_preset_removed(preset_id: String) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].remove_style_preset(preset_id)


func _on_style_settings_preset_removed_undo(preset_dict: Dictionary, order_id: int) -> void:
	if !canvases.has(cc):
		return
	var elements_assigned: PackedInt32Array = canvases[cc].get_elements_assigned_to_preset(preset_dict["id"]).duplicate()
	canvases[cc].undo_redo.create_action("Removed Style Preset %s" % [preset_dict["name"]], UndoRedo.MERGE_DISABLE)
	canvases[cc].undo_redo.add_do_method(style_settings.remove_preset.bind(order_id, false))
	canvases[cc].undo_redo.add_undo_method(style_settings.register_single_preset_from_dict.bind(preset_dict, order_id, elements_assigned))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_request_update_single_preset(preset: PresetStyle, elements_assigned: Array[int]) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].update_single_style_preset(preset)
	canvases[cc].bulk_assign_preset(preset, elements_assigned)


func _on_style_settings_preset_selected() -> void:
	if !canvases.has(cc):
		return
	var style_preset: PresetStyle = style_settings.get_selected_preset()
	if style_settings.preset_options.selected > 0:
		canvases[cc].change_selected_control_preset(style_preset)
	elif style_settings.preset_options.selected == 0:
		var selected_control: Control = get_selected_control()
		canvases[cc].unassign_selected_preset_style()
		canvases[cc].unassign_selected_control_preset()
		if selected_control and (selected_control is CanvasElement):
			style_settings.individual_preset = selected_control.individual_style
		else:
			style_settings.toggle_individual_preset_inputs(false)


func _on_style_settings_order_changed(old_order: Dictionary[int, String], new_order: Dictionary[int, String]) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].undo_redo.create_action("Reorder Style Presets", UndoRedo.MERGE_ENDS)
	canvases[cc].undo_redo.add_do_method(style_settings.reorder_by_preset_order_dict.bind(new_order))
	canvases[cc].undo_redo.add_undo_method(style_settings.reorder_by_preset_order_dict.bind(old_order))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_preset_font_selected(preset_selector_id: int, which_font: Enums.FontEditMode, old_slots: Array[Enums.PresetStyleFontSlot], new_slot: Enums.PresetStyleFontSlot) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].undo_redo.create_action("Changed font used|%d" % [preset_selector_id], UndoRedo.MERGE_ENDS)
	canvases[cc].undo_redo.add_do_method(style_settings.change_font_used_by_preset_id.bind(preset_selector_id, which_font, new_slot))
	if which_font == Enums.FontEditMode.TEXT or which_font == Enums.FontEditMode.ALL:
		canvases[cc].undo_redo.add_undo_method(style_settings.change_font_used_by_preset_id.bind(preset_selector_id, Enums.FontEditMode.TEXT, old_slots[0]))
	if which_font == Enums.FontEditMode.TITLE or which_font == Enums.FontEditMode.ALL:
		canvases[cc].undo_redo.add_undo_method(style_settings.change_font_used_by_preset_id.bind(preset_selector_id, Enums.FontEditMode.TITLE, old_slots[1]))
	canvases[cc].undo_redo.commit_action(false)


func _on_style_settings_individual_preset_font_selected(preset: PresetStyle, which_font: Enums.FontEditMode, old_slots: Array[Enums.PresetStyleFontSlot], new_slot: Enums.PresetStyleFontSlot) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].canvas_changed()
	canvases[cc].add_undo_for_individual_preset_changed_font(preset, which_font, old_slots, new_slot)


func _on_canvas_has_selected_control() -> void:
	if !canvases.has(cc):
		return
	var selected_control: Control = get_selected_control()
	if !selected_control:
		return
	if (selected_control is CanvasElement) and canvases[cc].selected_preset_style == "individual":
		style_settings.individual_preset = selected_control.individual_style
	style_settings.toggle_list_settings(selected_control is ObjectList)
	style_settings.select_by_style_preset_id(canvases[cc].selected_preset_style)
	style_settings.toggle_individual_preset_inputs(true)


func _on_canvas_has_deselected_control() -> void:
	style_settings.toggle_individual_preset_inputs(false)


func _on_canvas_status_message_requested(message: String, color: Color) -> void:
	status_bar.add_status_message(message, color)


func _on_resized() -> void:
	var window_size: Vector2 = get_viewport_rect().size
	if pan_indicator_camera:
		pan_indicator_camera.set_window_size(window_size)
	if drawing_manager:
		drawing_manager.resize_to_window()


func _on_drawing_manager_finished_saving(save_canvas: int) -> void:
	finish_saving_images_unlock_UI()
	if !canvases.has(save_canvas):
		push_error("Canvas %d doesn't exist!" % [save_canvas])
		return
	if cc != save_canvas:
		switch_main_canvas(save_canvas)
	var save_action = -1	# save_file() resets the save state of the canvas
	if canvases[save_canvas].has_requested_save_action():
		save_action = canvases[save_canvas].get_requested_save_action()
	
	save_file(canvases[save_canvas].opened_file_path)
	if save_action != -1:
		execute_file_action(save_action)


func _on_drawing_manager_status_message(message: String) -> void:
	status_bar.update_status_file(message, GlobalColors.ui_yellow)


func _on_drawing_tool_box_item_selected(index: Enums.DrawingTool) -> void:
	if !canvases.has(cc):
		return
	canvases[cc].drawing_settings.selected_tool = index as Enums.DrawingTool
	drawing_tool_bar.change_tool()
	var move_images: bool = true if index == Enums.DrawingTool.MOVE else false
	drawing_manager.toggle_clipboard_image_input(move_images)
	change_drawing_tool_cursor()


# true: DRAWING, false: PLANNING
func _on_toggle_mode_toggled(toggled_on: bool) -> void:
	if !canvases.has(cc):
		return
	if toggled_on:
		canvases[cc].settings.app_mode = Enums.AppMode.DRAWING
		canvases[cc].toggle_element_mouse_inputs(false)
		canvases[cc].toggle_show_priority_tool(false, false)		# Hide priority tool popup while drawing
		canvases[cc].set_default_cursor_shape(Control.CURSOR_HELP)	# To be replaced by custom mouse cursor
		tool_box.visible = false
		drawing_tool_box.visible = true
		drawing_tool_bar.visible = true
		style_settings.toggle_style_presets(false)
		change_accent_color(accent_color_drawing)
		var move_images: bool = drawing_tool_box.is_selected(Enums.DrawingTool.MOVE)
		drawing_manager.toggle_clipboard_image_input(move_images)
		set_toggle_mode_button_tooltip("Change to Planning Mode")
	else:
		drawing_manager.end_stroke()
		canvases[cc].settings.app_mode = Enums.AppMode.PLANNING
		canvases[cc].toggle_element_mouse_inputs(true)
		# Restore priority tool popup enabled state
		canvases[cc].toggle_show_priority_tool(canvases[cc].settings.checkbox_data[Enums.Checkbox.SHOW_PRIORITY_TOOL], false)
		canvases[cc].set_default_cursor_shape(Control.CURSOR_ARROW)	# Default
		tool_box.visible = true
		drawing_tool_box.visible = false
		drawing_tool_bar.visible = false
		style_settings.toggle_style_presets(true)
		tool_box.select(Enums.Tool.SELECT)
		_on_tool_box_item_selected(Enums.Tool.SELECT)
		change_accent_color(accent_color_planning)
		set_toggle_mode_button_tooltip("Change to Drawing Mode")
	change_drawing_tool_cursor()


func _on_drawing_tool_bar_color_picker_toggled(toggled_on) -> void:
	if canvases.has(cc):
		canvases[cc].is_color_picker_visible = toggled_on


func _on_drawing_tool_bar_swatch_added(color: Color) -> void:
	if canvases.has(cc):
		canvases[cc].add_swatch(color)


func _on_drawing_tooL_bar_swatch_removed(color: Color) -> void:
	if canvases.has(cc):
		canvases[cc].remove_swatch(color)


func _on_drawing_manager_added_clipboard_image() -> void:
	if canvases[cc].settings.app_mode == Enums.AppMode.DRAWING:
		drawing_tool_box.select(Enums.DrawingTool.MOVE)
		_on_drawing_tool_box_item_selected(Enums.DrawingTool.MOVE)
	elif canvases[cc].settings.app_mode == Enums.AppMode.PLANNING:
		tool_box.select(Enums.Tool.SELECT)
		_on_tool_box_item_selected(Enums.Tool.SELECT)
	drawing_manager.update_current_zoom(canvases[cc].scale.x)
	canvases[cc].canvas_changed()


func _on_drawing_manager_clipboard_images_changed() -> void:
	if canvases.has(cc):
		canvases[cc].canvas_changed()


func _on_file_tab_bar_active_tab_rearranged(idx_to: int) -> void:
	if !canvases.has(cc):
		return
	var idx_from: int = find_tab_index(cc)
	move_tab_to_index(idx_from, idx_to)


func _on_open_link_confirmation_confirmed() -> void:
	if opening_link_element:
		opening_link_element.set_link_trusted(trust_link_checkbox.button_pressed)
		OS.shell_open(opening_link_element.get_link())


func _on_open_link_confirmation_canceled() -> void:
	if opening_link_element:
		opening_link_element.set_link_trusted(false)
