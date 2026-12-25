class_name CameraLag
extends RefCounted
## How far what a camera shows still is from where it should look (GDD 04
## §4.8): the glide of the overworld's camera and of a battle's. A camera
## moves its goal at once and hands the difference over here, where it wears
## off. What is not handed over (a drag, a resized window) shows at once.
##   - Scale is plane units to a view px (one over the zoom). It eases as the
##     place does, so a point zoomed about stays under the cursor all the way.
##   - With no time to take (UiMotion: reduced motion) nothing ever lags.

## Closer than this to its goal (view px) it has arrived.
const NEAR_PX: float = 0.3

## Seconds a glide takes (about: it eases out); below 0 = the interface's
## "camera_glide".
var seconds: float = -1.0
## From the goal to what shows: in plane units, and in plane units to a px.
var at: Vector2 = Vector2.ZERO
var unit: float = 0.0


## The goal moved: this is how far off it is now.
func take(offset: Vector2, unit_offset: float) -> void:
	if _time() <= 0.0:
		settle()
		return
	at = offset
	unit = unit_offset


## Wears off by `delta` seconds; `goal_unit` is the scale it ends at. Whether
## anything moved.
func step(delta: float, goal_unit: float) -> bool:
	if is_settled():
		return false
	var time := _time()
	var k := exp(-4.0 * delta / time) if time > 0.0 else 0.0
	at *= k
	unit *= k
	if at.length() < NEAR_PX * (goal_unit + unit) and absf(unit) < 0.001 * goal_unit:
		settle()
	return true


func settle() -> void:
	at = Vector2.ZERO
	unit = 0.0


func is_settled() -> bool:
	return at == Vector2.ZERO and unit == 0.0


func _time() -> float:
	return seconds if seconds >= 0.0 else UiMotion.seconds("camera_glide")
