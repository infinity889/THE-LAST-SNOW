extends SceneTree

const TESTS_DIR := "res://tests"
const TestAssertScript := preload("res://tests/test_assert.gd")
const LocScript := preload("res://scripts/ui/loc.gd")


var _started: bool = false


func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run_all()
	return false


func _run_all() -> void:
	var filter := _parse_filter()
	var suite_paths := _discover_suites()
	suite_paths.sort()

	var total_tests := 0
	var passed_tests := 0
	var failed_tests := 0

	for suite_path in suite_paths:
		var script_res: Script = load(suite_path)
		if script_res == null:
			printerr("[ERROR] Failed to load test suite: %s" % suite_path)
			failed_tests += 1
			continue

		var suite: Object = script_res.new()
		var methods: Array[Dictionary] = script_res.get_script_method_list()
		var test_names: Array[String] = []
		for method_info in methods:
			var method_name: String = method_info["name"]
			if method_name.begins_with("test_"):
				test_names.append(method_name)
		test_names.sort()

		for test_name in test_names:
			var full_name := "%s::%s" % [suite_path.get_file(), test_name]
			if not filter.is_empty() and not full_name.contains(filter):
				continue

			total_tests += 1
			LocScript.set_locale(&"ru", false)
			var t: RefCounted = TestAssertScript.new()
			if suite.has_method("set_tree"):
				suite.call("set_tree", self)
			if suite.has_method("before_each"):
				suite.call("before_each")

			suite.call(test_name, t)

			if suite.has_method("after_each"):
				suite.call("after_each")

			if t.has_failures():
				failed_tests += 1
				print("[FAIL] %s" % full_name)
				for failure in t.failures:
					print("       - %s" % failure)
			else:
				passed_tests += 1
				print("[PASS] %s (%d assertions)" % [full_name, t.assertions_count])

		if suite is Node:
			(suite as Node).free()

	print("")
	print("=== TEST SUMMARY: %d passed, %d failed, %d total ===" % [passed_tests, failed_tests, total_tests])
	quit(0 if failed_tests == 0 else 1)


func _discover_suites() -> Array[String]:
	var suites: Array[String] = []
	var dir := DirAccess.open(TESTS_DIR)
	if dir == null:
		return suites
	dir.list_dir_begin()
	var file_name := dir.get_next()
	while not file_name.is_empty():
		if (
			not dir.current_is_dir()
			and file_name.begins_with("test_")
			and file_name.ends_with(".gd")
			and file_name != "test_assert.gd"
		):
			suites.append("%s/%s" % [TESTS_DIR, file_name])
		file_name = dir.get_next()
	dir.list_dir_end()
	return suites


func _parse_filter() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			return arg.substr("--filter=".length())
	return ""
