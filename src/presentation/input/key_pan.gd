class_name KeyPan
extends Node
## Panning with held keys or the stick (GDD 08 §8.5): while they are held the
## view moves on evenly, at the speed the player chose, instead of in steps; a
## tap moves it a little. The owner says when the keys are its to use and moves
## its camera as `panned` says. The keys are GuideKeys' pan_left, pan_right,
## pan_up and pan_down.

## The view should look `by` view px further.
signal panned(by: Vector2)

## View px a second at speed 1 (the pan_speed setting).
const SPEED: float = 900.0
## How far a stick moves before it counts.
const DEAD: float = 0.2
const WAYS: Dictionary = {&"pan_left": Vector2.LEFT, &"pan_right": Vector2.RIGHT, &"pan_up": Vector2.UP, &"pan_down": Vector2.DOWN}

var keys: GuideKeys
## () -> bool: whether the keys pan now (a window may keep them, or squads
## being placed).
var allowed: Callable


func _init(k: GuideKeys, when: Callable) -> void:
	name = "KeyPan"
	keys = k
	allowed = when


func _process(delta: float) -> void:
	var by := held() * SPEED * float(GameSettings.value("pan_speed")) * delta
	if by != Vector2.ZERO and allowed.call():
		panned.emit(by)


## Which way the keys and the stick point, up to 1 long.
func held() -> Vector2:
	var way := Vector2.ZERO
	for id: StringName in WAYS:
		var a: GUIDEAction = keys.actions.get(id)
		if a != null:
			way += (WAYS[id] as Vector2) * clampf(inverse_lerp(DEAD, 1.0, absf(a.value_axis_1d)), 0.0, 1.0)
	return way.limit_length(1.0)
