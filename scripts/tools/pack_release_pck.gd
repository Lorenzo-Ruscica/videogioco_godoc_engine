extends SceneTree

const OUT_PCK := "res://build/linux/SottoTensione.pck"

var _packed_count: int = 0


func _init() -> void:
	call_deferred("_pack")


func _pack() -> void:
	var packer := PCKPacker.new()
	var abs_out: String = ProjectSettings.globalize_path(OUT_PCK)
	DirAccess.make_dir_recursive_absolute(abs_out.get_base_dir())
	var err: Error = packer.pck_start(abs_out)
	if err != OK:
		printerr("PCK_FAIL: start ", err)
		quit(1)
		return

	_add_dir_recursive(packer, "res://")
	packer.add_file("res://project.godot", "res://project.godot")
	_packed_count += 1
	packer.add_file("res://steam_appid.txt", "res://steam_appid.txt")
	_packed_count += 1
	for meta_file: String in [
		"res://.godot/global_script_class_cache.cfg",
		"res://.godot/extension_list.cfg",
		"res://.godot/uid_cache.bin",
	]:
		if FileAccess.file_exists(meta_file):
			packer.add_file(meta_file, meta_file)
			_packed_count += 1

	var flush_err: Error = packer.flush()
	if flush_err != OK:
		printerr("PCK_FAIL: flush ", flush_err)
		quit(2)
		return

	print("PCK_BUILD_OK | path=%s | files=%d" % [abs_out, _packed_count])
	quit(0)


func _add_dir_recursive(packer: PCKPacker, path: String) -> void:
	var da := DirAccess.open(path)
	if da == null:
		return
	da.list_dir_begin()
	var item: String = da.get_next()
	while not item.is_empty():
		if item.begins_with(".") or item in ["build", "docs"]:
			item = da.get_next()
			continue
		var full: String = path + item if path.ends_with("/") else path + "/" + item
		if da.current_is_dir():
			_add_dir_recursive(packer, full)
		else:
			if not item.ends_with(".tmp") and not item.ends_with(".bak"):
				packer.add_file(full, full)
				_packed_count += 1
		item = da.get_next()
	da.list_dir_end()

	if path == "res://":
		# Include imported resources inside .godot/imported/ so runtime assets load cleanly
		var imp_dir := DirAccess.open("res://.godot/imported")
		if imp_dir != null:
			imp_dir.list_dir_begin()
			var imp_f: String = imp_dir.get_next()
			while not imp_f.is_empty():
				if not imp_dir.current_is_dir():
					var imp_full := "res://.godot/imported/" + imp_f
					packer.add_file(imp_full, imp_full)
					_packed_count += 1
				imp_f = imp_dir.get_next()
			imp_dir.list_dir_end()
