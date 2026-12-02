
extends CharacterBody2D

## Từ khóa chung: Kiên, nhân vật, di chuyển, đi bộ, chạy, hoạt ảnh.
@export var speed: float = 120.0
@export var run_speed_multiplier: float = 2.0

@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
@onready var map_sprite: Sprite2D = $"../BgSanTruongSang"

var _automatic_target_x: float = NAN
var _automatic_arrival_callback: Callable

## Từ khóa: di chuyển tự động, tọa độ đích, callback khi đến nơi.
func move_to_x(target_x: float, arrival_callback: Callable = Callable()) -> void:
	_automatic_target_x = target_x
	_automatic_arrival_callback = arrival_callback

## Từ khóa: điều khiển nhân vật, phím trái/phải, Shift, đi/chạy, animation.
func _physics_process(_delta: float) -> void:
	var direction := 0.0
	if not is_nan(_automatic_target_x):
		var distance := _automatic_target_x - global_position.x
		if absf(distance) <= 8.0:
			direction = 0.0
			_automatic_target_x = NAN
			var callback := _automatic_arrival_callback
			_automatic_arrival_callback = Callable()
			if callback.is_valid():
				callback.call_deferred()
		else:
			direction = signf(distance)
	else:
		direction = Input.get_axis("move_left", "move_right")
	var is_running := direction != 0.0 and Input.is_key_pressed(KEY_SHIFT)
	var current_speed := speed * (run_speed_multiplier if is_running else 1.0)

	velocity = Vector2(direction * current_speed, 0)

	if direction != 0:
		sprite.flip_h = direction < 0
		sprite.play("run" if is_running else "walk")
	else:
		sprite.play("idle")

	move_and_slide()
	_keep_inside_map()


## Từ khóa: giới hạn di chuyển, biên bản đồ, CollisionShape2D, sân trường.
## Giữ nhân vật và vùng va chạm bên trong phạm vi bản đồ.
func _keep_inside_map() -> void:
	var map_rect := map_sprite.get_rect()
	var map_left := map_sprite.to_global(map_rect.position).x
	var map_right := map_sprite.to_global(map_rect.end).x
	var collision_shape := $CollisionShape2D
	var collision_box := collision_shape.shape as RectangleShape2D

	var half_collision_width: float = 0.0
	var collision_offset_x: float = collision_shape.position.x
	if collision_box != null:
		half_collision_width = collision_box.size.x * absf(collision_shape.global_scale.x) * 0.5

	var min_x: float = map_left - collision_offset_x + half_collision_width
	var max_x: float = map_right - collision_offset_x - half_collision_width

	global_position.x = clampf(global_position.x, min_x, max_x)
