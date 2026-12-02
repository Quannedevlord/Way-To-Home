extends Node
## Quản lý chuyển màn hình, lưu tiến trình và giữ trạng thái truyện giữa các chương.
## Mỗi chương cung cấp dữ liệu cần lưu; GameManager ghi dữ liệu đó vào file.

const SAVE_PATH := "user://savegame.save"
const MAIN_MENU_PATH := "res://scenes/main_menu/main_menu.tscn"
const CHAPTERS_PATH := "res://scenes/chapters"
const CREDITS_PATH := "res://scenes/credits/credits.tscn"
const FIRST_CHAPTER_PATH := "res://scenes/chapters/chapter_01/chapter1.tscn"
const FIRST_CHAPTER_INTRO_PATH := "res://scenes/chapters/chapter_01/intro_chap1.tscn"
const SCHOOL_GATE_PATH := "res://scenes/chapters/chapter_01/cong_truong.tscn"
const ChapterTransition := preload("res://scenes/ui/chapter_transition.gd")

var current_scene_path: String = "res://scenes/main_menu/main_menu.tscn"
# Cho phép bài kiểm tra dùng file save riêng; game dùng SAVE_PATH.
var save_path: String = SAVE_PATH
## Cờ lựa chọn, việc chuẩn bị và manh mối dùng chung giữa các chương.
var campaign_state: Dictionary = {}
## Dữ liệu lưu tại từng mốc, gồm vị trí đọc và trạng thái truyện lúc tạo mốc.
var story_checkpoints: Dictionary = {}
## Các kết thúc đã hoàn thành; không xóa mục này khi bắt đầu lượt chơi mới.
var seen_endings: Array = []
var _chapter_transition: CanvasLayer
var _paused_before_transition := false


# --- Trạng thái truyện, save và checkpoint ---


## Từ khóa: tải save, trạng thái truyện, campaign_state, checkpoint, ending.
## Đọc trạng thái truyện, mốc và bộ sưu tập từ file save.
## Gọi trước khi tạo giao diện để chương hiển thị đúng dữ liệu đã lưu.
func load_campaign() -> void:
	var config := ConfigFile.new()
	config.load(save_path)
	campaign_state = config.get_value("campaign", "state", {}).duplicate(true)
	story_checkpoints = config.get_value("campaign", "checkpoints", {}).duplicate(true)
	seen_endings = config.get_value("collection", "endings", []).duplicate()


## Từ khóa: lưu game, save_game, ghi file save, snapshot, lưu tiến trình.
## Lưu tiến trình được truyền vào, hoặc lấy từ chương đang chạy nếu progress để trống.
## source_scene_path ngăn scene cũ ghi đè save; dữ liệu cũ của cùng scene được giữ lại.
## Trả true nếu lưu thành công hoặc đang ở menu; trả false nếu lưu thất bại.
func save_game(progress: Dictionary = {}, source_scene_path: String = "") -> bool:
	# Không để scene cũ ghi đè tiến trình của scene mới.
	if not source_scene_path.is_empty() and source_scene_path != current_scene_path:
		return false
	var active_scene := get_tree().current_scene
	if current_scene_path == MAIN_MENU_PATH:
		return true
	if progress.is_empty() and active_scene != null and active_scene.scene_file_path == current_scene_path and active_scene.has_method("get_progress"):
		progress = active_scene.call("get_progress")
	var config := ConfigFile.new()
	config.load(save_path)
	if config.get_value("progress", "current_scene", "") != current_scene_path and config.has_section("progress"):
		# Giữ trạng thái hướng dẫn khi bắt đầu lưu dữ liệu của scene mới.
		var continue_hint_dismissed := bool(config.get_value("progress", "continue_hint_dismissed", true))
		config.erase_section("progress")
		config.set_value("progress", "continue_hint_dismissed", continue_hint_dismissed)
	config.set_value("progress", "current_scene", current_scene_path)
	for key in progress:
		config.set_value("progress", key, progress[key])
	config.set_value("campaign", "state", campaign_state)
	config.set_value("campaign", "checkpoints", story_checkpoints)
	config.set_value("collection", "endings", seen_endings)
	return config.save(save_path) == OK


## Từ khóa: đọc save, load_game, tải tiến trình, phần progress.
## Đọc phần progress trong file save và trả về dưới dạng Dictionary.
## Trả Dictionary rỗng nếu file không tồn tại hoặc chưa có tiến trình.
func load_game() -> Dictionary:
	var config := ConfigFile.new()
	if config.load(save_path) != OK:
		return {}
	if not config.has_section("progress"):
		return {}
	var progress: Dictionary = {}
	for key in config.get_section_keys("progress"):
		progress[key] = config.get_value("progress", key)
	return progress


## Từ khóa: tiếp tục game, Continue, kiểm tra save, save hợp lệ.
## Kiểm tra save có thể dùng để tiếp tục hay không.
## Cần có vị trí đọc hợp lệ, game chưa hoàn thành và scene vẫn tồn tại.
func has_save() -> bool:
	var save_data := load_game()
	var saved_scene: String = save_data.get("current_scene", "")
	return save_data.has("episode_index") \
		and save_data.has("scene_index") \
		and save_data.has("dialogue_index") \
		and not bool(save_data.get("completed", false)) \
		and not saved_scene.is_empty() \
		and saved_scene != MAIN_MENU_PATH \
		and ResourceLoader.exists(saved_scene)


## Từ khóa: xóa save, reset game, xóa checkpoint, giữ bộ sưu tập kết thúc.
## Xóa tiến trình và mốc, nhưng giữ lại danh sách kết thúc đã hoàn thành.
func clear_save() -> void:
	campaign_state = {}
	story_checkpoints = {}
	var config := ConfigFile.new()
	config.load(save_path)
	seen_endings = config.get_value("collection", "endings", []).duplicate()
	if FileAccess.file_exists(save_path):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path))
	if not seen_endings.is_empty():
		var collection := ConfigFile.new()
		collection.set_value("collection", "endings", seen_endings)
		collection.save(save_path)


## Từ khóa: chơi mới, reset tiến trình, xóa checkpoint, giữ ending.
## Xóa tiến trình và các mốc cũ, giữ lại bộ sưu tập kết thúc.
func start_new_game() -> void:
	clear_save()


## Từ khóa: tạo mốc, lưu checkpoint, snapshot, vị trí chơi, trạng thái truyện.
## Lưu vị trí chơi và trạng thái truyện hiện tại dưới tên mốc id.
## Dùng bản sao để những thay đổi sau này không làm thay đổi dữ liệu của mốc.
func remember_checkpoint(id: String, progress: Dictionary) -> void:
	var snapshot := progress.duplicate(true)
	snapshot["current_scene"] = current_scene_path
	snapshot["story_state"] = campaign_state.duplicate(true)
	story_checkpoints[id] = snapshot
	save_game()


## Từ khóa: quay lại mốc, khôi phục checkpoint, restore, phục hồi trạng thái.
## Mở lại scene của mốc, khôi phục trạng thái truyện và lưu vị trí để chương nạp lại.
## Trả false nếu không tìm thấy mốc, không chuyển được scene hoặc không lưu được.
func restore_checkpoint(id: String) -> bool:
	if not story_checkpoints.has(id):
		return false
	var snapshot: Dictionary = story_checkpoints[id].duplicate(true)
	if not change_scene(str(snapshot["current_scene"])):
		return false
	campaign_state = snapshot["story_state"].duplicate(true)
	snapshot.erase("story_state")
	snapshot["completed"] = false
	return save_game(snapshot)


# --- Chuyển scene và trạng thái tạm dừng ---


## Từ khóa: thoát game, đóng cửa sổ, tự lưu, close request.
## Khi người chơi đóng cửa sổ, lưu tiến trình nếu không ở menu rồi thoát game.
## Các thông báo khác của Godot không được xử lý tại đây.
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		if current_scene_path != "res://scenes/main_menu/main_menu.tscn":
			save_game()
		get_tree().quit()


## Từ khóa: chuyển scene, đổi màn hình, lưu trước khi chuyển, giới thiệu chương.
## Lưu chương hiện tại rồi chuyển sang scene tại `path`.
## Trả true nếu chuyển thành công; nếu không, báo lỗi và trả false.
func change_scene(path: String, show_chapter_intro: bool = false) -> bool:
	if is_chapter_transition_active():
		return false
	if path.is_empty() or not ResourceLoader.exists(path):
		push_error("Không tìm thấy scene: %s" % path)
		return false
	var active_scene := get_tree().current_scene
	if active_scene != null and active_scene.has_method("get_progress") and active_scene.scene_file_path == current_scene_path:
		save_game()
	if show_chapter_intro:
		_paused_before_transition = get_tree().paused
		_chapter_transition = ChapterTransition.new()
		get_tree().root.add_child(_chapter_transition)
		get_tree().paused = true
	var result := get_tree().change_scene_to_file(path)
	if result != OK:
		_finish_chapter_transition()
		push_error("Không thể chuyển đến scene %s: %s" % [path, error_string(result)])
		return false
	current_scene_path = path
	if show_chapter_intro:
		_play_chapter_intro()
	return true


## Từ khóa: kiểm tra chuyển chương, màn hình giới thiệu, transition overlay.
## Cho biết màn hình giới thiệu chương đang hiển thị hay không.
func is_chapter_transition_active() -> bool:
	return is_instance_valid(_chapter_transition)


## Từ khóa: mở giới thiệu chương, chapter intro, chờ scene mới.
## Đợi scene chương mới sẵn sàng rồi hiển thị màn hình giới thiệu.
func _play_chapter_intro() -> void:
	await get_tree().scene_changed
	var chapter := get_tree().current_scene
	await _chapter_transition.play(str(chapter.get("chapter_name")))
	_finish_chapter_transition()


## Từ khóa: đóng giới thiệu chương, kết thúc transition, khôi phục pause.
## Xóa màn hình giới thiệu và khôi phục trạng thái tạm dừng trước đó.
func _finish_chapter_transition() -> void:
	if not is_chapter_transition_active():
		return
	_chapter_transition.queue_free()
	_chapter_transition = null
	get_tree().paused = _paused_before_transition


## Từ khóa: pause, tạm dừng game, tiếp tục game, scene tree.
## Tạm dừng hoặc tiếp tục toàn bộ scene tree.
## Các node được phép chạy khi tạm dừng, như menu, vẫn hoạt động.
func set_paused(paused: bool) -> void:
	get_tree().paused = paused


# --- Điều hướng và hoàn thành chương ---


## Từ khóa: chương tiếp theo, next chapter, credits, bắt đầu chương.
## Mở chương kế tiếp và lưu vị trí bắt đầu; nếu hết chương thì mở phần credits.
## Chỉ cập nhật save khi chuyển scene thành công.
func change_to_next_chapter() -> void:
	var next_chapter_path := get_next_chapter_path(current_scene_path)
	if next_chapter_path.is_empty():
		if change_scene(CREDITS_PATH):
			save_game({"completed": true})
		return
	if change_scene(next_chapter_path, true):
		save_game({
			"current_story_path": "",
			"episode_index": 0,
			"scene_index": 0,
			"dialogue_index": 0,
			"selected_choice_index": -1,
			"completed": false,
		})


## Từ khóa: hoàn thành chương, chapter_completed, tự chuyển chương, credits.
## Khi chương hiện tại hoàn thành, mở chương tiếp theo với màn hình giới thiệu.
## Bỏ qua thông báo từ scene cũ để không chuyển chương nhầm hoặc lặp lại.
func on_chapter_completed(chapter: Node) -> void:
	if get_tree().current_scene != chapter or chapter.scene_file_path != current_scene_path:
		return
	change_to_next_chapter()


## Từ khóa: tìm chương kế tiếp, đường dẫn chapter, thứ tự chương.
## Tìm thư mục chương có số thứ tự kế tiếp sau current_path.
## Trả đường dẫn scene của chương đó, hoặc chuỗi rỗng nếu không tìm thấy.
func get_next_chapter_path(current_path: String = current_scene_path) -> String:
	var current_chapter_number := _get_chapter_number(current_path)
	if current_chapter_number < 0:
		return ""

	var next_chapter_number := -1
	var next_chapter_directory := ""
	for directory_name in DirAccess.get_directories_at(CHAPTERS_PATH):
		var chapter_number := _get_chapter_number(directory_name)
		if chapter_number <= current_chapter_number:
			continue
		if next_chapter_number < 0 or chapter_number < next_chapter_number:
			next_chapter_number = chapter_number
			next_chapter_directory = directory_name

	if next_chapter_directory.is_empty():
		return ""

	return _find_chapter_scene(CHAPTERS_PATH.path_join(next_chapter_directory))


## Từ khóa: đọc số chương, chapter_XX, phân tích tên thư mục.
## Lấy số chương từ tên thư mục dạng chapter_XX hoặc đường dẫn bên trong thư mục đó.
## Trả -1 nếu không tìm thấy tên thư mục đúng định dạng.
func _get_chapter_number(value: String) -> int:
	var directory_name := value.get_file()
	if value.contains("/"):
		directory_name = value.get_base_dir().get_file()
	if not directory_name.begins_with("chapter_"):
		return -1

	var number_text := directory_name.trim_prefix("chapter_")
	return int(number_text) if number_text.is_valid_int() else -1


## Từ khóa: tìm scene chương, tscn, chapter scene, chọn scene theo tên.
## Tìm scene .tscn có tên bắt đầu bằng chapter trong thư mục chỉ định.
## Nếu có nhiều scene, chọn tên đứng đầu theo thứ tự chữ; nếu không có, trả chuỗi rỗng.
func _find_chapter_scene(chapter_directory: String) -> String:
	var scene_paths: Array[String] = []
	# ResourceLoader trả tên .tscn gốc, kể cả khi bản xuất game dùng file .remap.
	for file_name in ResourceLoader.list_directory(chapter_directory):
		if file_name.get_extension().to_lower() == "tscn" and file_name.get_basename().to_lower().begins_with("chapter"):
			scene_paths.append(chapter_directory.path_join(file_name))

	scene_paths.sort()
	return scene_paths[0] if not scene_paths.is_empty() else ""
