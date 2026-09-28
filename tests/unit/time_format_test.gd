extends "res://tests/framework/test_case.gd"
## TimeFormat: day buckets (Today / Yesterday / This week / Older) and the short label shown under
## each, pinned with an explicit `now` and zone bias.

## 2026-09-28 14:03:05 UTC, a Monday.
const NOW := 1790604185


func _utc(s: String) -> int:
	return Time.get_unix_time_from_datetime_string(s)


func test_now_is_pinned_where_the_tests_assume() -> void:
	assert_eq(NOW, _utc("2026-09-28T14:03:05"))
	assert_eq(int(Time.get_datetime_dict_from_unix_time(NOW)["weekday"]), 1)


func test_buckets_follow_local_calendar_days() -> void:
	assert_eq(TimeFormat.bucket(_utc("2026-09-28T00:01:00"), NOW, 0), TimeFormat.Bucket.TODAY)
	assert_eq(TimeFormat.bucket(_utc("2026-09-27T23:59:00"), NOW, 0), TimeFormat.Bucket.YESTERDAY)
	assert_eq(TimeFormat.bucket(_utc("2026-09-22T12:00:00"), NOW, 0), TimeFormat.Bucket.THIS_WEEK)
	assert_eq(TimeFormat.bucket(_utc("2026-09-21T12:00:00"), NOW, 0), TimeFormat.Bucket.OLDER)


func test_a_future_stamp_counts_as_today() -> void:
	assert_eq(TimeFormat.bucket(NOW + 7200, NOW, 0), TimeFormat.Bucket.TODAY)


func test_bucket_labels() -> void:
	assert_eq(TimeFormat.bucket_label(TimeFormat.Bucket.TODAY), "Today")
	assert_eq(TimeFormat.bucket_label(TimeFormat.Bucket.THIS_WEEK), "This week")


func test_short_is_the_clock_under_today_and_yesterday() -> void:
	assert_eq(TimeFormat.short(_utc("2026-09-28T09:15:00"), NOW, 0), "09:15")
	assert_eq(TimeFormat.short(_utc("2026-09-27T23:59:00"), NOW, 0), "23:59")


func test_short_names_the_weekday_this_week() -> void:
	assert_eq(TimeFormat.short(_utc("2026-09-23T08:30:00"), NOW, 0), "Wed 08:30")


func test_short_is_month_and_day_earlier_this_year_and_a_date_before() -> void:
	assert_eq(TimeFormat.short(_utc("2026-02-03T07:08:00"), NOW, 0), "Feb 3 07:08")
	assert_eq(TimeFormat.short(_utc("2025-12-31T22:00:00"), NOW, 0), "2025-12-31")


## The zone bias moves both the clock and the day boundary: 23:30 UTC is already the next day at +60.
func test_bias_shifts_to_local_time() -> void:
	var late := _utc("2026-09-27T23:30:00")
	assert_eq(TimeFormat.bucket(late, NOW, 0), TimeFormat.Bucket.YESTERDAY)
	assert_eq(TimeFormat.bucket(late, NOW, 60), TimeFormat.Bucket.TODAY)
	assert_eq(TimeFormat.short(late, NOW, 60), "00:30")


func test_full_is_the_long_local_form() -> void:
	assert_eq(TimeFormat.full(NOW, 0), "2026-09-28 14:03:05")
	assert_eq(TimeFormat.full(NOW, -180), "2026-09-28 11:03:05")
