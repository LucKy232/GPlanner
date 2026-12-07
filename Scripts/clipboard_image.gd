class_name ClipboardImage extends Control
## Movable, resizable TextureRect, doesn't interacting with drawings

@export var IMAGE_FRONT_TEXTURE: CompressedTexture2D
@export var DRAWING_FRONT_TEXTURE: CompressedTexture2D
@export var RESIZE_RECT: Vector2 = Vector2(32.0, 32.0)
@export var MINIMUM_SIZE: float = 16.0
@export var MAXIMUM_SIZE: float = 4096.0
@onready var texture_rect: TextureRect = $TextureRect
@onready var hide_button: Button = %HideButton
@onready var order_button: Button = %OrderButton
@onready var main_shape: CollisionShape2D = %MainShape
@onready var resize_shape: CollisionShape2D = %ResizeShape
@onready var margin_container: MarginContainer = $MarginContainer
@onready var area_2d_move: Area2D = $Area2DMove
@onready var area_2d_resize: Area2D = $Area2DResize
@onready var visible_on_screen_notifier_2d: VisibleOnScreenNotifier2D = %VisibleOnScreenNotifier2D
var serialized_data: String = ""	## Set on file load from .json
var cached_position: Vector2 = Vector2.ZERO 	## To be read by a different thread, used on save
var cached_scale: float = 1.0					## To be read by a different thread, used on save
var image_size: Vector2 = Vector2.ZERO
var image: Image
var to_save: bool = true		## Used to check which images to save to disk
var resize_area_active: bool = false
var is_resizing: bool = false
var is_loaded: bool = false
var input_enabled: bool = true

signal mouse_pressed
signal request_unload
signal request_reload_from_data


func _ready() -> void:
	#connect_on_screen_visible_notifier()
	pass


func update_from_image(img: Image) -> void:
	image_size = Vector2(img.get_size())
	cached_scale = 1.0
	texture_rect.texture = ImageTexture.create_from_image(img)
	texture_rect.size = image_size
	main_shape.shape = main_shape.shape.duplicate()
	main_shape.shape.size = image_size
	main_shape.position = image_size * 0.5
	resize_shape.shape = resize_shape.shape.duplicate()
	resize_shape.shape.size = RESIZE_RECT
	resize_shape.position = Vector2(image_size) - RESIZE_RECT * 0.5
	visible_on_screen_notifier_2d.rect = main_shape.shape.get_rect()
	visible_on_screen_notifier_2d.rect.position += visible_on_screen_notifier_2d.rect.size * 0.5
	is_loaded = true


func load_from_dict(dict: Dictionary, create_image: bool = true) -> void:
	serialized_data = dict["serialized_data"]
	var pos: Vector2 = Vector2(dict["pos_x"], dict["pos_y"])
	var scl: float = dict["scale"]
	if dict.has("in_front_of_drawings"):
		var value: bool = bool(dict["in_front_of_drawings"])
		toggle_in_front_of_drawings(value, true)
	position = pos
	texture_rect.scale = Vector2(scl, scl)
	cached_position = pos
	cached_scale = scl
	if create_image:
		load_image_from_data()


func load_image_from_data() -> void:
	var raw: PackedByteArray = Marshalls.base64_to_raw(serialized_data)
	if raw.size() > 0:
		free_image()
		image.load_png_from_buffer(raw)
		image_size = image.get_size()
		call_thread_safe("redraw_texture_from_image")
		call_thread_safe("reset_texture_rect_scale")


func redraw_texture_from_image() -> void:
	if !image or image.is_empty():
		return
	texture_rect.texture = ImageTexture.create_from_image(image)
	texture_rect.size = image_size
	main_shape.shape = main_shape.shape.duplicate()
	resize_shape.shape = resize_shape.shape.duplicate()
	resize_shape.shape.size = RESIZE_RECT
	visible_on_screen_notifier_2d.rect = main_shape.shape.get_rect()
	visible_on_screen_notifier_2d.rect.position += visible_on_screen_notifier_2d.rect.size * 0.5
	is_loaded = true
	free_image()


func save_image(path: String) -> void:
	if image and !image.is_empty():
		image.save_png(path)


# Remove the image from RAM
func free_image() -> void:
	image = Image.new()


# Remove the image from VRAM
func free_texture() -> void:
	texture_rect.texture = ImageTexture.new()
	is_loaded = false


# Only call if image is prepared
func get_serialized_data_from_texture() -> String:
	image = texture_rect.texture.get_image()
	var imgdata: PackedByteArray = image.save_png_to_buffer()
	serialized_data = Marshalls.raw_to_base64(imgdata)
	free_image()
	return serialized_data


func reset_texture_rect_scale() -> void:
	texture_rect.scale = Vector2(cached_scale, cached_scale)
	texture_rect.size = image_size
	cached_scale = cached_scale
	main_shape.shape.size = image_size * cached_scale
	main_shape.position = image_size * cached_scale * 0.5
	resize_shape.position = image_size * cached_scale - RESIZE_RECT * 0.5


func set_new_scale(new_scale: Vector2, use_signal: bool = true) -> void:
	var old_scale: Vector2 = texture_rect.scale
	var min_axis: float = minf(new_scale.x, new_scale.y)
	var min_image: float = minf(image_size.x, image_size.y)
	var max_image: float = maxf(image_size.x, image_size.y)
	if min_axis * min_image < MINIMUM_SIZE:
		min_axis = MINIMUM_SIZE / min_image
	elif min_axis * max_image > MAXIMUM_SIZE:
		min_axis = MAXIMUM_SIZE / max_image
	cached_scale = min_axis
	texture_rect.scale = Vector2(cached_scale, cached_scale)
	reset_texture_rect_scale()
	if use_signal:
		resized.emit(old_scale)


func set_new_scale_no_signal(new_scale: Vector2) -> void:
	set_new_scale(new_scale, false)


func to_json() -> Dictionary:
	var dict: Dictionary
	if serialized_data == "":
		dict["serialized_data"] = get_serialized_data_from_texture()
	else:
		dict["serialized_data"] = serialized_data
	dict["pos_x"] = cached_position.x
	dict["pos_y"] = cached_position.y
	dict["scale"] = cached_scale
	dict["in_front_of_drawings"] = order_button.button_pressed
	return dict


func unload() -> void:
	texture_rect.texture = ImageTexture.new()
	image = Image.new()
	is_loaded = false


func toggle_visible_and_save(toggled_on: bool) -> void:
	visible = toggled_on
	to_save = toggled_on


func toggle_in_front_of_drawings(toggled_on: bool, update_button: bool = false) -> void:
	if toggled_on:
		z_index = -2
		order_button.icon = IMAGE_FRONT_TEXTURE
		order_button.tooltip_text = "Image in front"
	else:
		z_index = -4
		order_button.icon = DRAWING_FRONT_TEXTURE
		order_button.tooltip_text = "Drawings in front"
	if update_button:
		order_button.set_pressed_no_signal(toggled_on)


func get_in_front_of_drawings() -> bool:
	return order_button.button_pressed


func connect_on_screen_visible_notifier() -> void:
	visible_on_screen_notifier_2d.screen_entered.connect(_on_visible_on_screen_notifier_2d_screen_entered)
	visible_on_screen_notifier_2d.screen_exited.connect(_on_visible_on_screen_notifier_2d_screen_exited)


func _on_hide_button_pressed() -> void:
	toggle_visible_and_save(false)


func toggle_input(toggled_on: bool) -> void:
	if input_enabled == toggled_on:
		return
	if toggled_on:
		input_enabled = true
		texture_rect.mouse_filter = Control.MOUSE_FILTER_PASS
		area_2d_move.input_pickable = true
		area_2d_resize.input_pickable = true
	else:
		input_enabled = false
		texture_rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
		area_2d_move.input_pickable = false
		area_2d_resize.input_pickable = false
		margin_container.visible = false


func _on_order_button_toggled(toggled_on: bool) -> void:
	toggle_in_front_of_drawings(toggled_on)


func _on_area_2d_move_mouse_entered() -> void:
	margin_container.visible = true


func _on_area_2d_move_mouse_exited() -> void:
	margin_container.visible = false


func _on_area_2d_resize_mouse_exited() -> void:
	resize_area_active = false


func _on_area_2d_resize_mouse_entered() -> void:
	resize_area_active = true


func _on_area_2d_move_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	if resize_area_active:
		return
	texture_rect.mouse_default_cursor_shape = Control.CURSOR_MOVE
	if event is InputEventMouseButton and event.button_index == MouseButton.MOUSE_BUTTON_LEFT and event.is_pressed():
		mouse_pressed.emit()


func _on_area_2d_resize_input_event(_viewport: Node, event: InputEvent, _shape_idx: int) -> void:
	texture_rect.mouse_default_cursor_shape = Control.CURSOR_FDIAGSIZE
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_pressed():
		is_resizing = true


func _input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_released():
		is_resizing = false
	elif event is InputEventMouseMotion and is_resizing:
		set_new_scale(texture_rect.scale * (texture_rect.size / (texture_rect.size - event.relative)))


func _on_visible_on_screen_notifier_2d_screen_entered() -> void:
	request_reload_from_data.emit()


func _on_visible_on_screen_notifier_2d_screen_exited() -> void:
	request_unload.emit()
