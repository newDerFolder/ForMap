class_name ForMapClass extends Node

## 是否启用"小文件直接跳转"功能（默认开启）
@export var quick_switch_enabled: bool = true:
	set(v):
		quick_switch_enabled = v

## 快速跳转的文件大小阈值（字节）。
## 文件大小 <= 该值时直接跳转，不展示加载页。
@export var quick_switch_max_size: int = 10 * 1024:
	set(v):
		quick_switch_max_size = max(v, 0)

var cache: Dictionary[String, PackedScene]


func goto(path: String, force_loading: bool = false):
	# 判断是否满足"直接跳转"条件（强制加载时跳过快速跳转）
	if not force_loading and _should_quick_switch(path):
		var scene := await get_scene(path)
		if scene != null:
			get_tree().change_scene_to_packed(scene)
		else:
			push_error("快速跳转失败: ", path)
		return

	# 否则走加载页流程
	var page = make_load_page(path)
	get_tree().change_scene_to_node(page)


## 判断该路径是否满足"小文件直接跳转"条件
func _should_quick_switch(path: String) -> bool:
	if not quick_switch_enabled:
		return false
	var size := get_file_size(path)
	if size < 0:
		# 拿不到大小（文件不存在等），交给后续流程去报错
		return false
	return size <= quick_switch_max_size


## 获取文件字节大小；失败返回 -1
## 注意：这是 O(1) 元数据读取，不会把文件加载进内存
static func get_file_size(path: String) -> int:
	if not FileAccess.file_exists(path):
		return -1
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return -1
	var size := f.get_length()
	f.close()
	return size


static func make_load_page(path: String) -> Node:
	var page = preload("res://addons/for_map/scene/loading_page.tscn").instantiate()
	page.load_path = path
	return page


static func load_by_path(path: String) -> PackedScene:
	# 1. 发起异步加载请求
	var err = ResourceLoader.load_threaded_request(path)
	if err != OK:
		push_error("加载失败: ", path)
		return null

	# 2. 等待加载完成
	while true:
		var status = ResourceLoader.load_threaded_get_status(path)
		if status == ResourceLoader.THREAD_LOAD_LOADED:
			var res = ResourceLoader.load_threaded_get(path)
			return res as PackedScene
		elif status == ResourceLoader.THREAD_LOAD_FAILED:
			push_error("加载失败: ", path)
			return null

		# 让出主线程，让 Timer / UI 继续运行
		await Engine.get_main_loop().process_frame

	return null


func add_to_cache(path: String, packed_scene: PackedScene):
	cache[path] = packed_scene


func get_scene(path: String) -> PackedScene:
	if cache.has(path):
		return cache[path]
	else:
		var new_scene := await load_by_path(path)
		add_to_cache(path, new_scene)
		return new_scene


func free_scene(path: String):
	if cache.has(path):
		cache.erase(path)
