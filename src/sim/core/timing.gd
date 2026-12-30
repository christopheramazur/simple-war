class_name Timing
extends RefCounted
## Seconds in the content to ticks in the rules (MF1Q4, sw-ln92.1). Content
## writes every duration in seconds; a battle runs at its ruleset's
## ticks_per_second. A duration that is not a whole number of ticks at that
## rate is a content error, never rounded: rounding would quietly change a
## rate of fire when the tick rate changes.

## Work the simulation spreads over time (firing position cadences, route
## replans) runs on beats of a tenth of a second, whatever the tick rate, so
## tick rates are multiples of this.
const BEATS_PER_S: int = 10


## `value` (a fixed field: a number or decimal text) in ticks at `rate` per
## second. Appends to `errors` naming `src` when it is not a whole number.
static func ticks(value: Variant, rate: int, src: String, errors: PackedStringArray) -> int:
	return of_fixed(DataSchema.to_fixed(value), rate, src, errors)


## `ticks` for seconds already in fixed point.
static func of_fixed(seconds: int, rate: int, src: String, errors: PackedStringArray) -> int:
	var exact := seconds * rate
	var n := Fixed.to_int_round(exact)
	# Tenths are not exact in 16.16: each is up to half a unit off, times rate.
	if absi(exact - Fixed.from_int(n)) > rate / 2 + 1:
		errors.append("%s: %s s is not a whole number of ticks at %d per second" % [src, Fixed.to_display(seconds), rate])
	return n


## `ticks` for a duration that must last at least one tick.
static func at_least_one(value: Variant, rate: int, src: String, errors: PackedStringArray) -> int:
	var n := ticks(value, rate, src, errors)
	if n < 1:
		errors.append("%s must last at least one tick" % src)
	return maxi(n, 1)


## The whole number `per_s` a second gives on tick `tick`: it adds up to
## exactly `per_s` over every second.
static func share(per_s: int, tick: int, rate: int) -> int:
	return (tick + 1) * per_s / rate - tick * per_s / rate
