class_name TimeFormat
extends RefCounted
## Compact local-time labels for unix timestamps (UTC seconds). Pure: the caller passes `now` and the
## zone's `bias_min` (minutes east of UTC -- `local_bias_min()` reads the system's), so tests pin both.

## Which day-group a timestamp falls in, relative to `now` (local calendar days).
enum Bucket { TODAY, YESTERDAY, THIS_WEEK, OLDER }

const _BUCKET_LABELS: PackedStringArray = ["Today", "Yesterday", "This week", "Older"]
const _MONTHS: PackedStringArray = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const _WEEKDAYS: PackedStringArray = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
const _DAY_SEC := 86400


## Local calendar days between `unix` and `now` (0 = the same day; negative for a future stamp).
static func days_ago(unix: int, now: int, bias_min: int) -> int:
	var local := unix + bias_min * 60
	var local_now := now + bias_min * 60
	return floori(float(local_now) / _DAY_SEC) - floori(float(local) / _DAY_SEC)


## TODAY (also any future stamp), YESTERDAY, THIS_WEEK (2-6 days ago), else OLDER.
static func bucket(unix: int, now: int, bias_min: int) -> Bucket:
	var d := days_ago(unix, now, bias_min)
	if d <= 0:
		return Bucket.TODAY
	if d == 1:
		return Bucket.YESTERDAY
	if d < 7:
		return Bucket.THIS_WEEK
	return Bucket.OLDER


static func bucket_label(b: Bucket) -> String:
	return _BUCKET_LABELS[b]


## The label to show under a `bucket` header, which already names the day: "14:03" today or
## yesterday, "Mon 14:03" this week, "Sep 20 14:03" earlier this year, else "2025-09-20".
static func short(unix: int, now: int, bias_min: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(unix + bias_min * 60)
	var clock := "%02d:%02d" % [int(d["hour"]), int(d["minute"])]
	match bucket(unix, now, bias_min):
		Bucket.TODAY, Bucket.YESTERDAY:
			return clock
		Bucket.THIS_WEEK:
			return "%s %s" % [_WEEKDAYS[int(d["weekday"])], clock]
	var year_now := int(Time.get_datetime_dict_from_unix_time(now + bias_min * 60)["year"])
	if int(d["year"]) == year_now:
		return "%s %d %s" % [_MONTHS[int(d["month"]) - 1], int(d["day"]), clock]
	return "%04d-%02d-%02d" % [int(d["year"]), int(d["month"]), int(d["day"])]


## "2026-09-28 14:03:05" -- the full local form, for a tooltip.
static func full(unix: int, bias_min: int) -> String:
	var d := Time.get_datetime_dict_from_unix_time(unix + bias_min * 60)
	return "%04d-%02d-%02d %02d:%02d:%02d" % [int(d["year"]), int(d["month"]), int(d["day"]),
		int(d["hour"]), int(d["minute"]), int(d["second"])]


## The system time zone's offset from UTC, in minutes.
static func local_bias_min() -> int:
	return int(Time.get_time_zone_from_system().get("bias", 0))


static func now_unix() -> int:
	return int(Time.get_unix_time_from_system())
