class_name TestAssert
extends RefCounted

var failures: PackedStringArray = PackedStringArray()
var assertions_count: int = 0


func reset() -> void:
	failures.clear()
	assertions_count = 0


func has_failures() -> bool:
	return not failures.is_empty()


func assert_true(condition: bool, message: String = "") -> void:
	assertions_count += 1
	if not condition:
		failures.append("Expected true: %s" % message)


func assert_false(condition: bool, message: String = "") -> void:
	assertions_count += 1
	if condition:
		failures.append("Expected false: %s" % message)


func assert_eq(actual: Variant, expected: Variant, message: String = "") -> void:
	assertions_count += 1
	if actual != expected:
		failures.append("Expected %s == %s (%s)" % [str(actual), str(expected), message])


func assert_ne(actual: Variant, unexpected: Variant, message: String = "") -> void:
	assertions_count += 1
	if actual == unexpected:
		failures.append("Expected %s != %s (%s)" % [str(actual), str(unexpected), message])


func assert_approx(actual: float, expected: float, epsilon: float = 0.001, message: String = "") -> void:
	assertions_count += 1
	if absf(actual - expected) > epsilon:
		failures.append(
			"Expected %.4f ~= %.4f (eps=%.4f) (%s)" % [actual, expected, epsilon, message]
		)


func assert_not_null(value: Variant, message: String = "") -> void:
	assertions_count += 1
	if value == null:
		failures.append("Expected non-null value: %s" % message)
