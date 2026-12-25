extends GutTest
## HexFog (GDD 08 §8.3): how clearly each overworld hex shows, as one number
## that eases from state to state and is shared by the ground and the sites.

const W := 4
const H := 2


func _obs(plots: Dictionary, surveyed: Array = [], whose: String = "1") -> Dictionary:
	var out := {"width": W, "height": H, "perspective": whose, "plots": {}, "surveyed": {}}
	for p: int in plots:
		out["plots"][p] = {"visible": plots[p], "features": []}
	for p: int in surveyed:
		out["surveyed"][p] = {"features": []}
	return out


## What the shader is told of hex p (the image behind field(): headless Godot
## does not carry a texture's updates).
func _shown(f: HexFog, p: int) -> Color:
	return f._image.get_pixel(p % W, p / W)


func test_the_four_states() -> void:
	var f := HexFog.new()
	f.sync(_obs({0: true, 1: false}, [2]))
	assert_eq([f.clarity(0), f.clarity(1), f.clarity(2), f.clarity(3)], [HexFog.SEEN, HexFog.REMEMBERED, HexFog.SURVEYED, HexFog.UNKNOWN])
	for p in W * H:
		assert_almost_eq(_shown(f, p).r, f.clarity(p) / HexFog.SEEN, 0.005, "the shader is told the same for hex %d" % p)
	assert_eq(f.shade(0), 1.0)
	assert_gt(f.shade(1), f.shade(2), "what is remembered stands out more than what is only made out")
	assert_gt(f.shade(2), 0.0)


func test_without_a_fade_a_change_shows_at_once() -> void:
	var f := HexFog.new()
	f.sync(_obs({}, [2]))
	f.sync(_obs({2: true}))
	assert_eq(f.clarity(2), HexFog.SEEN)
	assert_false(f.step(0.1), "nothing left to do")


func test_a_change_eases_and_arrives() -> void:
	var f := HexFog.new()
	f.seconds = 0.4
	f.sync(_obs({0: true}, [2]))
	assert_eq(f.clarity(0), HexFog.SEEN, "the first picture does not fade in")
	f.sync(_obs({0: false, 2: true}))
	assert_eq(f.clarity(2), HexFog.SURVEYED, "it starts from what showed")
	var last := f.clarity(2)
	var frames := 0
	while f.step(1.0 / 60.0):
		assert_gte(f.clarity(2), last)
		assert_lte(f.clarity(2), HexFog.SEEN)
		last = f.clarity(2)
		frames += 1
	assert_eq([f.clarity(0), f.clarity(2)], [HexFog.REMEMBERED, HexFog.SEEN])
	assert_between(frames, 15, 60, "it takes about its fade time")
	assert_almost_eq(_shown(f, 2).r, 1.0, 0.005)


## A force that walks on closes the fog again while it still opens: the hex
## turns round where it is.
func test_a_change_of_mind_does_not_jump() -> void:
	var f := HexFog.new()
	f.seconds = 0.4
	f.sync(_obs({0: true}))
	f.sync(_obs({0: true, 1: true}))
	for i in 5:
		f.step(1.0 / 60.0)
	var midway := f.clarity(1)
	assert_between(midway, 0.5, 2.9)
	f.sync(_obs({0: true, 1: false}))
	assert_eq(f.clarity(1), midway)
	while f.step(1.0 / 60.0):
		pass
	assert_eq(f.clarity(1), HexFog.REMEMBERED)


func test_another_views_knowledge_shows_at_once() -> void:
	var f := HexFog.new()
	f.seconds = 0.4
	f.sync(_obs({0: true}))
	f.sync(_obs({5: true}, [], "2"))
	assert_eq([f.clarity(0), f.clarity(5)], [HexFog.UNKNOWN, HexFog.SEEN])
	assert_almost_eq(_shown(f, 0).r, 0.0, 0.005)


func test_what_is_in_reach_is_marked_and_cleared() -> void:
	var f := HexFog.new()
	f.sync(_obs({0: true, 1: true}), {1: 5, 3: 9})
	assert_eq([_shown(f, 0).b, _shown(f, 1).b, _shown(f, 3).b], [0.0, 1.0, 1.0])
	assert_almost_eq(_shown(f, 3).r, 0.0, 0.005, "reach over unknown ground stays unknown")
	f.sync(_obs({0: true, 1: true}))
	assert_eq([_shown(f, 1).b, _shown(f, 3).b], [0.0, 0.0])
