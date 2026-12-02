extends Control
## Autoload hiển thị nút cài đặt và Auto trên các chương, kể cả khi game tạm dừng.
## CanvasLayer giữ nút phía trên gameplay; cài đặt được mở thành lớp phủ riêng.
## Từ khóa chung: menu toàn cục, con trỏ chuột, cài đặt, pause, Auto, điều hướng.

const SETTINGS_SCENE := preload("res://scenes/settings/settings.tscn")
const HOVER_SCALE := Vector2(1.12, 1.12)
const HOVER_DURATION := 0.12
# Từ khóa: ảnh con trỏ chuột, cursor thường, cursor hover, cursor_hand.
const CURSOR_NORMAL := preload("res://assets/backgrounds/ui/cursor.png")
const CURSOR_HOVER := preload("res://assets/backgrounds/ui/cursor_hover.png")

@onready var menu_button: TextureButton = $CanvasLayer/MenuButton
@onready var auto_button: Button = $CanvasLayer/AutoButton
@onready var canvas_layer: CanvasLayer = $CanvasLayer as CanvasLayer
@onready var popup_panel: Control = get_node_or_null("CanvasLayer/PopupPanel") as Control
@onready var settings_button: Button = get_node_or_null("CanvasLayer/PopupPanel/VBoxContainer/setting") as Button
@onready var main_menu_button: Button = get_node_or_null("CanvasLayer/PopupPanel/VBoxContainer/main_menu") as Button
@onready var close_button: Button = get_node_or_null("CanvasLayer/PopupPanel/VBoxContainer/close") as Button

var _hover_tween: Tween
## Từ khóa: Auto, tự động đọc thoại, tốc độ thường, tốc độ x2.
## Chế độ đọc tự động: 0 = tắt, 1 = thường, 2 = x2; giữ qua các chapter, không ghi vào save.
var auto_mode := 0


## Từ khóa: khởi tạo menu, con trỏ tùy chỉnh, cursor hover, kết nối nút.
## Cấu hình menu chạy cả khi game tạm dừng, kết nối sự kiện và ẩn bảng tùy chọn ban đầu.
func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.set_custom_mouse_cursor(CURSOR_NORMAL, Input.CURSOR_ARROW)
	Input.set_custom_mouse_cursor(CURSOR_HOVER, Input.CURSOR_POINTING_HAND)
	get_tree().node_added.connect(_configure_mouse_cursor)
	for control in get_tree().root.find_children("*", "Control", true, false):
		_configure_mouse_cursor(control)
	canvas_layer.process_mode = Node.PROCESS_MODE_ALWAYS
	if menu_button == null:
		push_error("[GlobalMenu] Không tìm thấy CanvasLayer/MenuButton.")
		return
	menu_button.process_mode = Node.PROCESS_MODE_ALWAYS
	menu_button.tooltip_text = "Mở cài đặt (Esc)"
	auto_button.pressed.connect(_on_auto_button_pressed)
	_update_auto_button()
	if popup_panel != null:
		popup_panel.process_mode = Node.PROCESS_MODE_ALWAYS
	menu_button.pivot_offset = menu_button.size * 0.5
	if not menu_button.pressed.is_connected(_on_menu_button_pressed):
		menu_button.pressed.connect(_on_menu_button_pressed)
	if not menu_button.mouse_entered.is_connected(_on_menu_button_mouse_entered):
		menu_button.mouse_entered.connect(_on_menu_button_mouse_entered)
	if not menu_button.mouse_exited.is_connected(_on_menu_button_mouse_exited):
		menu_button.mouse_exited.connect(_on_menu_button_mouse_exited)
	if settings_button != null:
		settings_button.pressed.connect(_on_setting_button_pressed)
	if main_menu_button != null:
		main_menu_button.pressed.connect(_on_main_menu_button_pressed)
	if close_button != null:
		close_button.pressed.connect(_on_close_button_pressed)
	if popup_panel != null:
		popup_panel.hide()


# --- Cập nhật menu và chế độ Auto ---


## Từ khóa: hiện ẩn menu toàn cục, Auto trong chapter, xử lý mỗi frame.
## Ẩn menu toàn cục ở các màn hình mở đầu, menu chính và phần cảm ơn.
## Mỗi frame chuyển delta/chế độ Auto cho chapter; rời chapter thì đặt Auto về tắt.
func _process(delta: float) -> void:
	if GameManager.is_chapter_transition_active():
		canvas_layer.hide()
		return
	var current_scene = get_tree().current_scene

	if current_scene == null:
		canvas_layer.hide()
		return

	if current_scene.name == "MainMenu" or current_scene.name == "Splash" or current_scene.name == "Credits":
		canvas_layer.visible = false
	else:
		canvas_layer.visible = true
	auto_button.visible = current_scene is ChapterBase
	if current_scene is ChapterBase:
		current_scene.update_auto_play(delta, auto_mode)
	elif auto_mode != 0:
		auto_mode = 0
		_update_auto_button()


## Từ khóa: bật tắt Auto, Auto x2, tốc độ đọc thoại.
## Một nút luân phiên: tắt → Auto thường → Auto x2 → tắt.
func _on_auto_button_pressed() -> void:
	auto_mode = (auto_mode + 1) % 3
	_update_auto_button()
	var chapter := get_tree().current_scene as ChapterBase
	if chapter != null:
		chapter.update_auto_play(0.0, auto_mode)


## Từ khóa: nhãn Auto, trạng thái nút, tooltip tốc độ đọc.
## Cập nhật chữ, trạng thái bật và tooltip theo auto_mode mà không phát lại signal nút.
func _update_auto_button() -> void:
	auto_button.text = ["Auto: Tắt", "Auto", "Auto x2"][auto_mode]
	auto_button.set_pressed_no_signal(auto_mode != 0)
	var next_action: String = ["Bấm để bật tự động đọc thoại.", "Bấm để chuyển sang tốc độ x2.", "Bấm để tắt tự động đọc thoại."][auto_mode]
	auto_button.tooltip_text = next_action + "\nAuto chờ khi mở cài đặt, sổ tay, gặp lựa chọn hoặc minigame."


# --- Con trỏ chuột và hiệu ứng hover ---


## Từ khóa: hình con trỏ trên nút, button cursor, slider cursor, pointing hand.
## Godot tự trả về mũi tên khi rời nút; không cần đổi ảnh mỗi frame.
func _configure_mouse_cursor(node: Node) -> void:
	if node is BaseButton or node is Slider:
		node.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND


## Từ khóa: hover nút menu, phóng to, làm sáng.
## Phóng nhẹ và làm sáng nút khi con trỏ đi vào.
func _on_menu_button_mouse_entered() -> void:
	_animate_menu_button(HOVER_SCALE, Color(1.12, 1.12, 1.12, 1.0))


## Từ khóa: rời hover, đặt lại kích thước, màu nút.
## Đưa nút về kích thước và màu ban đầu khi con trỏ rời khỏi.
func _on_menu_button_mouse_exited() -> void:
	_animate_menu_button(Vector2.ONE, Color.WHITE)


## Từ khóa: tween hover, hiệu ứng nút, scale, modulate.
## Chạy hiệu ứng đổi kích thước và màu; dừng hiệu ứng cũ nếu vẫn đang chạy.
func _animate_menu_button(target_scale: Vector2, target_modulate: Color) -> void:
	if _hover_tween != null and _hover_tween.is_running():
		_hover_tween.kill()
	_hover_tween = create_tween().set_parallel(true)
	_hover_tween.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_hover_tween.tween_property(menu_button, "scale", target_scale, HOVER_DURATION)
	_hover_tween.tween_property(menu_button, "modulate", target_modulate, HOVER_DURATION)


# --- Cài đặt và điều hướng ---


## Từ khóa: phím Escape, mở cài đặt, input, chặn Esc.
## Mở cài đặt bằng phím Escape khi menu toàn cục đang hiển thị.
func _input(event: InputEvent) -> void:
	if GameManager.is_chapter_transition_active():
		return
	# Bảng cài đặt tự nhận Esc để đóng và chặn phím mở lại trong cùng lượt input.
	if get_tree().root.get_node_or_null("Setting") != null:
		return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode != KEY_ESCAPE and event.physical_keycode != KEY_ESCAPE:
		return
	if not canvas_layer.visible:
		return

	_open_settings()
	get_viewport().set_input_as_handled()


## Từ khóa: nút menu, mở cài đặt, settings.
## Mở màn hình cài đặt khi người chơi nhấn nút menu.
func _on_menu_button_pressed() -> void:
	_open_settings()


## Từ khóa: nút cài đặt, đóng popup, mở settings.
## Đóng bảng tùy chọn rồi mở màn hình cài đặt.
func _on_setting_button_pressed() -> void:
	if popup_panel != null:
		popup_panel.visible = false
	_open_settings()


## Từ khóa: mở cài đặt, pause game, settings overlay, giữ scene hiện tại.
## Tạm dừng game và mở cài đặt dạng lớp phủ mà không đổi scene hiện tại.
func _open_settings() -> void:
	if GameManager.is_chapter_transition_active():
		return
	# Settings là lớp phủ, nên scene đang chơi và tiến độ hiện tại không bị thay đổi.
	if get_tree().root.get_node_or_null("Setting") != null:
		return
	GameManager.set_paused(true)
	var settings_instance := SETTINGS_SCENE.instantiate()
	settings_instance.process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().root.add_child(settings_instance)


## Từ khóa: nút đóng, ẩn popup, bảng tùy chọn.
## Ẩn bảng tùy chọn khi người chơi nhấn nút đóng.
func _on_close_button_pressed() -> void:
	if popup_panel != null:
		popup_panel.hide()


## Từ khóa: về menu chính, bỏ pause, chuyển scene.
## Bỏ tạm dừng game và chuyển về menu chính.
func _on_main_menu_button_pressed() -> void:
	GameManager.set_paused(false)
	GameManager.change_scene(GameManager.MAIN_MENU_PATH)
