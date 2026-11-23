extends Control
## Minigame "Tìm đồ vật ẩn": có đúng 1 vật phẩm mục tiêu, người chơi có số lượt (trái tim) giới hạn.
## ChapterBase gọi configure() trước khi thêm node, rồi restore_state() nếu đang Continue.
## Kết quả trả qua finished({"outcome": "win" | "lose", ...}); chapter dùng "branches" trong JSON để rẽ nhánh.
##
## Luồng trạng thái:
##   PLAYING --click trúng mục tiêu--------------> FOUND  -> _on_main_branch_triggered()        -> finished(win)
##   PLAYING --click sai: hearts_left -= 1-------> PLAYING
##   PLAYING --click sai và hearts_left == 0-----> FAILED -> _on_alternative_branch_triggered() -> finished(lose)

## Phát đúng một lần sau khi hiệu ứng thắng/thua kết thúc; chapter sở hữu việc dọn node.
signal finished(result: Dictionary)
## Phát kèm finished khi thắng / thua, tiện cho code khác (âm thanh, thống kê) lắng nghe riêng.
signal main_branch_triggered(result: Dictionary)
signal alternative_branch_triggered(result: Dictionary)

enum State { PLAYING, FOUND, FAILED }

const FONT := preload("res://assets/backgrounds/fonts/Roboto-Light.ttf")
const PIXEL_FONT := preload("res://assets/backgrounds/fonts/dearpix-1-94.otf")
const SPRITE_DIR := "res://assets/minigame/"
## Kích thước tham chiếu của viewport (project.godot); sprite được nhân scale theo tỉ lệ so với chiều rộng này.
const REF_WIDTH := 1280.0
const SFX_WRONG := "res://assets/backgrounds/audio/sfx/JDSherbert - Wooden UI SFX Pack - Cancel - 1.wav"

## Cấu hình mặc định; event JSON chỉ cần ghi đè phần muốn đổi (title, max_attempts, items...).
## items[].pos là tọa độ chuẩn hóa 0..1 trên ảnh nền; hit_radius tính theo tỉ lệ chiều rộng ảnh.
const DEFAULT_CONFIG := {
	"title": "Chìa khóa ở đâu?",
	"instruction": "Tìm chiếc chìa khóa nhà đang được giấu trong khung cảnh. Chạm sai sẽ mất một trái tim.",
	"background": "res://assets/cong_nha.png",
	"max_attempts": 5,
	"muted_background": true,
	"sfx_wrong": SFX_WRONG,
	"items": [
		{"id": "key", "kind": "target", "name": "Chìa khóa nhà", "texture": SPRITE_DIR + "key.png",
			"pos": [0.586, 0.675], "scale": 2.6, "rotation": -25.0, "hit_radius": 0.024},
		{"id": "bug", "kind": "decoy", "name": "Con bọ", "texture": SPRITE_DIR + "bug.png",
			"pos": [0.246, 0.505], "scale": 2.4, "rotation": 15.0, "hit_radius": 0.020},
		{"id": "butterfly", "kind": "decoy", "name": "Con bướm", "texture": SPRITE_DIR + "butterfly.png",
			"pos": [0.160, 0.205], "scale": 2.4, "rotation": -10.0, "hit_radius": 0.024},
		{"id": "flower", "kind": "decoy", "name": "Bông hoa", "texture": SPRITE_DIR + "flower.png",
			"pos": [0.905, 0.800], "scale": 2.4, "rotation": 0.0, "hit_radius": 0.022},
	],
}

const COLORIZE_SHADER := """
shader_type canvas_item;
// Nền hơi nhạt màu khi đang chơi; khi tìm thấy vật phẩm, màu "nở" loang ra từ vị trí đó (gợi ý Love Is Small Things).
uniform vec2 center = vec2(0.5, 0.5);
uniform float radius = 0.0;
uniform float base_saturation = 0.6;
uniform float aspect = 1.777;
void fragment() {
	vec4 c = texture(TEXTURE, UV);
	vec3 gray = vec3(dot(c.rgb, vec3(0.299, 0.587, 0.114)));
	vec3 muted = mix(gray, c.rgb, base_saturation);
	float d = length((UV - center) * vec2(aspect, 1.0));
	float k = 1.0 - smoothstep(radius - 0.15, radius, d);
	COLOR = vec4(mix(muted, c.rgb, k), c.a);
}
"""

var config: Dictionary = {}
var state: State = State.PLAYING
var max_hearts := 5
var hearts_left := 5
var wrong_clicks := 0
## Đặt true để bỏ qua hiệu ứng/chờ (dùng cho kiểm thử hoặc tùy chọn giảm chuyển động).
var skip_effects := false

var _emitted := false
var _cooldown := false
var _result_item := ""
var _entries: Array = []          # mỗi phần tử: {"data": Dictionary, "node": TextureRect, "pos": Vector2}
var _heart_nodes: Array = []
var _full_heart: Texture2D
var _empty_heart: Texture2D
var _stage: Control
var _items_layer: Control
var _flash: ColorRect
var _background: TextureRect
var _material: ShaderMaterial
var _banner_label: Label
var _banner_icon: TextureRect
var _sfx_player: AudioStreamPlayer


## Gộp cấu hình event vào mặc định (sao chép sâu để không sửa JSON gốc).
func configure(value: Dictionary) -> void:
	config = DEFAULT_CONFIG.duplicate(true)
	for key in value:
		config[key] = value[key]


## Dựng toàn bộ giao diện từ config rồi đặt vật phẩm theo kích thước màn hình hiện tại.
func _ready() -> void:
	if config.is_empty():
		configure({})
	mouse_filter = Control.MOUSE_FILTER_STOP
	max_hearts = maxi(int(config["max_attempts"]), 1)
	hearts_left = max_hearts
	_full_heart = load(SPRITE_DIR + "heart_full.png") as Texture2D
	_empty_heart = load(SPRITE_DIR + "heart_empty.png") as Texture2D
	_build_stage()
	_build_items()
	_build_hud()
	_build_audio()
	_refresh_hearts()
	call_deferred("_layout_items")


# ---------------------------------------------------------------------------------------------
# Dựng giao diện
# ---------------------------------------------------------------------------------------------

## Nền đen + khung tỉ lệ cố định (FIT) chứa ảnh nền, lớp vật phẩm và lớp nháy đỏ khi chọn sai.
func _build_stage() -> void:
	var backdrop := ColorRect.new()
	backdrop.color = Color(0.03, 0.04, 0.07, 1)
	backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)

	var texture := load(str(config["background"])) as Texture2D
	var ratio := AspectRatioContainer.new()
	ratio.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ratio.stretch_mode = AspectRatioContainer.STRETCH_FIT
	ratio.ratio = float(texture.get_width()) / float(texture.get_height()) if texture != null else 16.0 / 9.0
	ratio.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ratio)

	_stage = Control.new()
	_stage.name = "Stage"
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_STOP
	_stage.gui_input.connect(_on_stage_input)
	_stage.resized.connect(_layout_items)
	ratio.add_child(_stage)

	_background = TextureRect.new()
	_background.name = "Background"
	_background.texture = texture
	_background.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_background.stretch_mode = TextureRect.STRETCH_SCALE
	_background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shader := Shader.new()
	shader.code = COLORIZE_SHADER
	_material = ShaderMaterial.new()
	_material.shader = shader
	_material.set_shader_parameter("aspect", ratio.ratio)
	_material.set_shader_parameter("base_saturation", 0.6 if bool(config["muted_background"]) else 1.0)
	_background.material = _material
	_stage.add_child(_background)

	_items_layer = Control.new()
	_items_layer.name = "Items"
	_items_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_items_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_items_layer)

	_flash = ColorRect.new()
	_flash.name = "WrongFlash"
	_flash.color = Color(0.85, 0.12, 0.12, 0.0)
	_flash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_flash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_stage.add_child(_flash)


## Tạo một TextureRect pixel cho mỗi vật phẩm. Hitbox là vòng tròn quanh pos, không phụ thuộc node hiển thị.
func _build_items() -> void:
	for raw in config["items"]:
		var data: Dictionary = raw
		var texture := load(str(data["texture"])) as Texture2D
		if texture == null:
			push_error("[HiddenObjectGame] Không tải được sprite: %s" % str(data.get("texture", "")))
			continue
		var node := TextureRect.new()
		node.name = str(data["id"])
		node.texture = texture
		node.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		node.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		node.stretch_mode = TextureRect.STRETCH_SCALE
		node.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_items_layer.add_child(node)
		var p: Array = data["pos"]
		_entries.append({"data": data, "node": node, "pos": Vector2(float(p[0]), float(p[1]))})


## Đặt lại kích thước/vị trí sprite theo kích thước khung hiện tại (gọi lại mỗi khi cửa sổ đổi cỡ).
func _layout_items() -> void:
	if not is_instance_valid(_stage) or _stage.size.x <= 0.0:
		return
	for entry in _entries:
		var node: TextureRect = entry["node"]
		var data: Dictionary = entry["data"]
		var pixel_size: Vector2 = node.texture.get_size() * float(data.get("scale", 2.4)) * (_stage.size.x / REF_WIDTH)
		node.size = pixel_size
		node.pivot_offset = pixel_size * 0.5
		node.position = (entry["pos"] as Vector2) * _stage.size - pixel_size * 0.5
		node.rotation_degrees = float(data.get("rotation", 0.0))


## HUD: góc trên-trái là tiêu đề và trái tim (nút Auto/Cài đặt nằm góc phải), dưới cùng là banner hướng dẫn.
func _build_hud() -> void:
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for edge in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + edge, 16)
	add_child(margin)

	var top_panel := PanelContainer.new()
	top_panel.add_theme_stylebox_override("panel", _panel_style())
	top_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	top_panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	top_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(top_panel)
	var top_box := VBoxContainer.new()
	top_box.add_theme_constant_override("separation", 6)
	top_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_panel.add_child(top_box)
	var title := Label.new()
	title.text = str(config["title"])
	title.add_theme_font_override("font", FONT)
	title.add_theme_font_size_override("font_size", 22)
	title.add_theme_color_override("font_color", Color(0.98, 0.84, 0.56))
	top_box.add_child(title)
	var hearts_box := HBoxContainer.new()
	hearts_box.add_theme_constant_override("separation", 4)
	hearts_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_box.add_child(hearts_box)
	for i in range(max_hearts):
		var heart := TextureRect.new()
		heart.texture = _full_heart
		heart.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		heart.custom_minimum_size = Vector2(33, 30)
		heart.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		heart.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		heart.pivot_offset = Vector2(16, 15)
		heart.mouse_filter = Control.MOUSE_FILTER_IGNORE
		hearts_box.add_child(heart)
		_heart_nodes.append(heart)

	var bottom_panel := PanelContainer.new()
	bottom_panel.add_theme_stylebox_override("panel", _panel_style())
	bottom_panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	bottom_panel.size_flags_vertical = Control.SIZE_SHRINK_END
	bottom_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(bottom_panel)
	var bottom_box := HBoxContainer.new()
	bottom_box.add_theme_constant_override("separation", 12)
	bottom_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_panel.add_child(bottom_box)
	_banner_icon = TextureRect.new()
	_banner_icon.texture = _first_target_texture()
	_banner_icon.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_banner_icon.custom_minimum_size = Vector2(40, 30)
	_banner_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_banner_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_banner_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_box.add_child(_banner_icon)
	_banner_label = Label.new()
	_banner_label.text = str(config["instruction"])
	_banner_label.custom_minimum_size = Vector2(600, 0)
	_banner_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_banner_label.add_theme_font_override("font", FONT)
	_banner_label.add_theme_font_size_override("font_size", 18)
	_banner_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bottom_box.add_child(_banner_label)


## Khung tối viền nâu vàng, cùng tông với header của ChapterBase.
func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.066667, 0.105882, 0.188235, 0.9)
	style.border_color = Color(0.588235, 0.454902, 0.278431, 1)
	style.set_border_width_all(2)
	style.set_corner_radius_all(4)
	style.content_margin_left = 14
	style.content_margin_right = 14
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	style.anti_aliasing = false
	return style


## Player SFX riêng trên bus SFX; thiếu file âm thanh thì bỏ qua, không lỗi.
func _build_audio() -> void:
	_sfx_player = AudioStreamPlayer.new()
	_sfx_player.bus = "SFX"
	add_child(_sfx_player)


## Texture của vật phẩm mục tiêu, dùng làm biểu tượng "đang tìm gì" trên banner.
func _first_target_texture() -> Texture2D:
	for entry in _entries:
		if str(entry["data"].get("kind", "")) == "target":
			return (entry["node"] as TextureRect).texture
	return null


# ---------------------------------------------------------------------------------------------
# Nhận click và phát hiện va chạm
# ---------------------------------------------------------------------------------------------

## Chỉ nhận click trái khi đang chơi; có khoảng nghỉ ngắn sau mỗi lần sai để không mất nhiều tim vì bấm đúp.
func _on_stage_input(event: InputEvent) -> void:
	if state != State.PLAYING or _cooldown:
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		_handle_click(event.position)


## Điểm vào của một lượt chọn: local_pos là tọa độ pixel trong Stage. Trả "target" / "decoy" / "empty".
func _handle_click(local_pos: Vector2) -> String:
	if state != State.PLAYING:
		return ""
	var hit: Dictionary = _hit_test(local_pos)
	if hit.is_empty():
		_on_wrong_click(local_pos, "")
		return "empty"
	if str(hit.get("kind", "decoy")) == "target":
		_on_target_found(hit)
		return "target"
	_on_wrong_click(local_pos, str(hit["id"]))
	return "decoy"


## Hàm công khai cho kiểm thử/gỡ lỗi: click tại tọa độ chuẩn hóa 0..1 của ảnh nền.
func click_normalized(point: Vector2) -> String:
	return _handle_click(point * _stage_size())


## Kích thước khung để quy đổi tọa độ; dùng kích thước dự phòng nếu layout chưa chạy (ví dụ headless).
func _stage_size() -> Vector2:
	if is_instance_valid(_stage) and _stage.size.x > 0.0 and _stage.size.y > 0.0:
		return _stage.size
	return Vector2(REF_WIDTH, REF_WIDTH * 9.0 / 16.0)


## Tìm vật phẩm gần điểm click nhất trong bán kính hit_radius (đơn vị: tỉ lệ chiều rộng ảnh). Rỗng nếu trượt.
func _hit_test(local_pos: Vector2) -> Dictionary:
	var stage_size := _stage_size()
	var aspect_fix := Vector2(1.0, stage_size.y / stage_size.x)
	var best: Dictionary = {}
	var best_distance := INF
	for entry in _entries:
		var data: Dictionary = entry["data"]
		var distance := ((local_pos / stage_size - (entry["pos"] as Vector2)) * aspect_fix).length()
		if distance <= float(data.get("hit_radius", 0.02)) and distance < best_distance:
			best = data
			best_distance = distance
	return best


# ---------------------------------------------------------------------------------------------
# Lượt chọn & rẽ nhánh
# ---------------------------------------------------------------------------------------------

## Chọn sai (vật nhiễu hoặc vùng trống): trừ 1 tim, báo sai; hết tim thì chuyển sang nhánh phụ.
func _on_wrong_click(local_pos: Vector2, decoy_id: String) -> void:
	hearts_left = maxi(hearts_left - 1, 0)
	wrong_clicks += 1
	_refresh_hearts(hearts_left)
	_play_wrong_effect(local_pos, decoy_id)
	if hearts_left <= 0:
		_on_out_of_attempts()
	elif not skip_effects:
		_cooldown = true
		var tween := create_tween()
		tween.tween_interval(0.35)
		tween.tween_callback(func() -> void: _cooldown = false)


## Trúng mục tiêu: khóa tương tác, chạy hiệu ứng tìm thấy rồi kích hoạt nhánh chính.
func _on_target_found(item: Dictionary) -> void:
	state = State.FOUND
	_result_item = str(item["id"])
	await _play_found_effect(item)
	if not is_inside_tree():
		return
	_on_main_branch_triggered()


## Hết lượt: khóa tương tác, chạy hiệu ứng thất bại rồi kích hoạt nhánh phụ.
func _on_out_of_attempts() -> void:
	state = State.FAILED
	await _play_fail_effect()
	if not is_inside_tree():
		return
	_on_alternative_branch_triggered()


## Nhánh chính (thắng). ChapterBase đọc result.outcome = "win" để đi theo branches.win trong JSON.
func _on_main_branch_triggered() -> void:
	var result := _build_result("win")
	main_branch_triggered.emit(result)
	_emit_finished(result)


## Nhánh phụ (thất bại). ChapterBase đọc result.outcome = "lose" để đi theo branches.lose trong JSON.
func _on_alternative_branch_triggered() -> void:
	var result := _build_result("lose")
	alternative_branch_triggered.emit(result)
	_emit_finished(result)


func _build_result(outcome: String) -> Dictionary:
	return {"outcome": outcome, "hearts_left": hearts_left, "wrong_clicks": wrong_clicks, "item": _result_item}


## Phát finished đúng một lần dù hàm nhánh bị gọi lại (ví dụ khi khôi phục từ save).
func _emit_finished(result: Dictionary) -> void:
	if _emitted:
		return
	_emitted = true
	finished.emit(result)


# ---------------------------------------------------------------------------------------------
# UI + hiệu ứng (các hàm placeholder: thay thân hàm để gắn hiệu ứng/âm thanh đẹp hơn sau này)
# ---------------------------------------------------------------------------------------------

## Cập nhật hình trái tim; truyền chỉ số tim vừa mất để nó "nảy" một nhịp.
func _refresh_hearts(just_lost: int = -1) -> void:
	for i in range(_heart_nodes.size()):
		var heart: TextureRect = _heart_nodes[i]
		heart.texture = _full_heart if i < hearts_left else _empty_heart
		if i == just_lost and not skip_effects:
			var tween := create_tween()
			tween.tween_property(heart, "scale", Vector2(1.5, 1.5), 0.08)
			tween.tween_property(heart, "scale", Vector2.ONE, 0.18).set_trans(Tween.TRANS_BACK)


## PLACEHOLDER hiệu ứng sai: nháy đỏ, dấu X tại điểm bấm, rung nhẹ vật nhiễu và phát âm báo sai.
func _play_wrong_effect(local_pos: Vector2, decoy_id: String) -> void:
	var sfx_path := str(config.get("sfx_wrong", SFX_WRONG))
	if ResourceLoader.exists(sfx_path):
		_sfx_player.stream = load(sfx_path) as AudioStream
		_sfx_player.play()
	if skip_effects:
		return
	_flash.color.a = 0.28
	var flash_tween := create_tween()
	flash_tween.tween_property(_flash, "color:a", 0.0, 0.3)

	var mark := Label.new()
	mark.text = "X"
	mark.add_theme_font_override("font", PIXEL_FONT)
	mark.add_theme_font_size_override("font_size", 40)
	mark.add_theme_color_override("font_color", Color(0.95, 0.25, 0.25))
	mark.add_theme_color_override("font_outline_color", Color(0.2, 0.05, 0.05))
	mark.add_theme_constant_override("outline_size", 6)
	mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mark.position = local_pos - Vector2(14, 24)
	_stage.add_child(mark)
	var mark_tween := create_tween().set_parallel(true)
	mark_tween.tween_property(mark, "position:y", mark.position.y - 22.0, 0.5)
	mark_tween.tween_property(mark, "modulate:a", 0.0, 0.5)
	mark_tween.chain().tween_callback(mark.queue_free)

	for entry in _entries:
		if str(entry["data"]["id"]) == decoy_id:
			var node: TextureRect = entry["node"]
			var base_rotation := float(entry["data"].get("rotation", 0.0))
			var wobble := create_tween()
			wobble.tween_property(node, "rotation_degrees", base_rotation + 14.0, 0.06)
			wobble.tween_property(node, "rotation_degrees", base_rotation - 14.0, 0.1)
			wobble.tween_property(node, "rotation_degrees", base_rotation, 0.06)


## PLACEHOLDER hiệu ứng tìm thấy: vật phẩm phóng to + sáng, vòng sáng lan ra, màu nền "nở" loang từ vị trí vật phẩm.
## Hàm chờ xong hiệu ứng rồi mới trả về để _on_target_found() gọi nhánh chính.
func _play_found_effect(item: Dictionary) -> void:
	_set_banner("Tìm thấy rồi!", false)
	if skip_effects:
		_material.set_shader_parameter("radius", 2.0)
		return
	var entry := _entry_for(str(item["id"]))
	var node: TextureRect = entry["node"]
	var center: Vector2 = entry["pos"]
	_material.set_shader_parameter("center", center)
	node.z_index = 5

	var ring := Panel.new()
	var ring_style := StyleBoxFlat.new()
	ring_style.draw_center = false
	ring_style.set_border_width_all(4)
	ring_style.set_corner_radius_all(60)
	ring_style.border_color = Color(1.0, 0.9, 0.5, 1.0)
	ring.add_theme_stylebox_override("panel", ring_style)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.size = Vector2(80, 80)
	ring.pivot_offset = Vector2(40, 40)
	ring.position = center * _stage.size - Vector2(40, 40)
	_items_layer.add_child(ring)

	var tween := create_tween().set_parallel(true)
	tween.tween_property(node, "scale", Vector2(1.7, 1.7), 0.45).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(node, "modulate", Color(1.4, 1.3, 1.0, 1.0), 0.45)
	tween.tween_property(ring, "scale", Vector2(3.2, 3.2), 0.9).set_ease(Tween.EASE_OUT)
	tween.tween_property(ring, "modulate:a", 0.0, 0.9)
	tween.tween_method(_set_reveal_radius, 0.0, 1.8, 1.4).set_trans(Tween.TRANS_SINE)
	await tween.finished
	ring.queue_free()
	await _wait(0.6)


## PLACEHOLDER hiệu ứng thất bại: nền tối và nhạt màu dần, banner báo bỏ cuộc.
func _play_fail_effect() -> void:
	_set_banner("Không thấy chìa khóa đâu cả...", false)
	if skip_effects:
		return
	var tween := create_tween().set_parallel(true)
	tween.tween_property(_stage, "modulate", Color(0.55, 0.55, 0.6, 1.0), 1.0)
	tween.tween_method(_set_saturation, 0.6, 0.0, 1.0)
	await tween.finished
	await _wait(0.5)


func _set_reveal_radius(value: float) -> void:
	_material.set_shader_parameter("radius", value)


func _set_saturation(value: float) -> void:
	_material.set_shader_parameter("base_saturation", value)


## Đổi chữ banner; show_icon = false ẩn biểu tượng chìa khóa khi đã có kết quả.
func _set_banner(text: String, show_icon: bool = true) -> void:
	_banner_label.text = text
	_banner_icon.visible = show_icon


## Chờ bằng tween (dừng theo khi game pause, khác với create_timer mặc định vẫn chạy lúc pause).
func _wait(seconds: float) -> void:
	if skip_effects:
		return
	var tween := create_tween()
	tween.tween_interval(seconds)
	await tween.finished


func _entry_for(id: String) -> Dictionary:
	for entry in _entries:
		if str(entry["data"]["id"]) == id:
			return entry
	return {}


# ---------------------------------------------------------------------------------------------
# Lưu / tiếp tục
# ---------------------------------------------------------------------------------------------

## Dữ liệu thuần để lưu ván đang dở (ChapterBase gọi khi autosave).
func get_save_state() -> Dictionary:
	return {"hearts": hearts_left, "wrong_clicks": wrong_clicks, "state": int(state), "item": _result_item}


## Khôi phục số tim; nếu ván đã ngã ngũ lúc lưu thì phát lại kết quả ngay, không chạy hiệu ứng.
func restore_state(saved: Dictionary) -> void:
	if saved.is_empty():
		return
	hearts_left = clampi(int(saved.get("hearts", max_hearts)), 0, max_hearts)
	wrong_clicks = int(saved.get("wrong_clicks", 0))
	_result_item = str(saved.get("item", ""))
	_refresh_hearts()
	var saved_state := int(saved.get("state", State.PLAYING))
	if saved_state == State.FOUND:
		state = State.FOUND
		skip_effects = true
		call_deferred("_on_main_branch_triggered")
	elif saved_state == State.FAILED or hearts_left <= 0:
		state = State.FAILED
		skip_effects = true
		call_deferred("_on_alternative_branch_triggered")
