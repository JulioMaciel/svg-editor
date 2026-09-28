class_name TimeFormat
extends RefCounted
## Compact local-time labels for unix timestamps (UTC seconds). Pure: the caller passes `now` and the
## zone's `bias_min` (minutes east of UTC -- `local_bias_min()` reads the system's), so tests pin both.

const _MONTHS: PackedStringArray = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
const _DAY_SEC := 86400


## "today 14:03", "yesterday 09:12", "Sep 20 14:03" earlier this year, else "2025-09-20".
static func stamp(unix: int, now: int, bias_min: int) -> String:
	var local := unix + bias_min * 60
	var local_now := now + bias_min * 60
	var d := Time.get_datetime_dict_from_unix_time(local)
	var clock := "%02d:%02d" % [int(d["hour"]), int(d["minute"])]
	var days_ago := floori(float(local_now) / _DAY_SEC) - floori(float(local) / _DAY_SEC)
	if days_ago == 0:
		return "today " + clock
	if days_ago == 1:
		return "yesterday " + clock
	var year_now := int(Time.get_datetime_dict_from_unix_time(local_now)["year"])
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
