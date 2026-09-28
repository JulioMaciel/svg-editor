extends "res://tests/framework/test_case.gd"
## TimeFormat.stamp/full: compact local-time labels, pinned with an explicit `now` and zone bias.

## 2026-09-28 14:03:05 UTC.
const NOW := 1790604185


func _utc(s: String) -> int:
	return Time.get_unix_time_from_datetime_string(s)


func test_now_is_pinned_where_the_tests_assume() -> void:
	assert_eq(NOW, _utc("2026-09-28T14:03:05"))


func test_same_day_reads_today() -> void:
	assert_eq(TimeFormat.stamp(_utc("2026-09-28T09:15:00"), NOW, 0), "today 09:15")


func test_previous_day_reads_yesterday() -> void:
	assert_eq(TimeFormat.stamp(_utc("2026-09-27T23:59:00"), NOW, 0), "yesterday 23:59")


func test_earlier_this_year_reads_month_and_day() -> void:
	assert_eq(TimeFormat.stamp(_utc("2026-02-03T07:08:00"), NOW, 0), "Feb 3 07:08")


func test_an_earlier_year_reads_the_date_only() -> void:
	assert_eq(TimeFormat.stamp(_utc("2025-12-31T22:00:00"), NOW, 0), "2025-12-31")


## The zone bias moves both the clock and the day boundary: 23:30 UTC is already the next day at +60.
func test_bias_shifts_to_local_time() -> void:
	var late := _utc("2026-09-27T23:30:00")
	assert_eq(TimeFormat.stamp(late, NOW, 0), "yesterday 23:30")
	assert_eq(TimeFormat.stamp(late, NOW, 60), "today 00:30")


func test_full_is_the_long_local_form() -> void:
	assert_eq(TimeFormat.full(NOW, 0), "2026-09-28 14:03:05")
	assert_eq(TimeFormat.full(NOW, -180), "2026-09-28 11:03:05")
