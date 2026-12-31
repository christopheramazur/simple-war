extends GutTest
## Every way to play reads the content the workshop edits (sw-ln92.15). A
## promoted change is written to these packages (test_workshop_tuning.gd), so
## it shows in skirmish, the campaign, Angelfall and the arena alike.


func test_every_mode_compiles_the_workshops_content() -> void:
	assert_eq(MatchDriver.demo_session().data_hash, WorkshopRun.loader_for("core").data_hash, "skirmish and the campaign")
	var m := ArenaMatch.create("format_1v1", PackedStringArray(["glintwing"]), PackedStringArray(["sparkhound"]), 3)
	assert_true(m.start(), m.error)
	assert_eq(m.run.data_hash, WorkshopRun.loader_for("arena").data_hash, "the arena")


func test_a_promotion_makes_the_next_battle_read_the_packages_again() -> void:
	var before := WorkshopRun.loader_for("core")
	WorkshopRun.forget()
	assert_ne(WorkshopRun.loader_for("core"), before)


func test_every_ruleset_simulates_its_shots() -> void:
	for package: String in ["core", "arena"]:
		var t := WorkshopRun.loader_for(package).templates
		for id: String in t.ids():
			if t.kind_of(id) == "ruleset":
				assert_eq(t.values_of(id)["fire"]["resolution"], "projectile", id)
