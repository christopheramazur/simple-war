extends GutTest
## The shared search, filter and sort of long lists (UiListBar, GDD 08 §8.10).


func test_every_list_sorts_by_name_first() -> void:
	for id: String in UiListBar.table():
		assert_eq(UiListBar.table()[id]["sorts"][0]["id"], "name", id)
		for s: Dictionary in UiListBar.table()[id]["sorts"] + UiListBar.table()[id].get("filters", []):
			assert_ne(Words.say("ui.list." + str(s["id"])), "ui.list." + str(s["id"]), "%s has words" % s["id"])


func test_names_sort_as_people_read_them() -> void:
	var rows := ["b", "A", "a/10", "a/2", "C"].map(func(n: String) -> Dictionary: return {"label": n})
	assert_eq(UiListBar.ordered("tuning", rows, "name").map(func(r: Dictionary) -> String: return r["label"]), ["A", "a/2", "a/10", "b", "C"])
	assert_eq(UiListBar.ordered("tuning", rows, "authored"), rows)


func test_search_and_filter_narrow_together() -> void:
	var b: UiListBar = autofree(UiListBar.make("tuning"))
	var rows := [{"label": "fire/aim", "group": "Standard", "tuned": true}, {"label": "fire/policy", "group": "Standard", "tuned": false},
		{"label": "range", "group": "Rifle", "tuned": true}]
	assert_false(b.is_narrowed())
	b.search.text = "standard FIRE"
	assert_eq(b.arrange(rows).size(), 2)
	(b.filters["changed"] as CheckBox).set_pressed_no_signal(true)
	assert_eq(b.arrange(rows), [rows[0]])
	assert_true(b.is_narrowed())
