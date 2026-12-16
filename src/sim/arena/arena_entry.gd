class_name ArenaEntry
extends SimSystem
## Tick-exact entry for switched-in creatures (sw-l1su.13; arena 01 §2.6,
## build step 8, gap G6). A switch at Reveal places the incoming creature at
## its landing point but leaves it arriving on the bench, with entry_tick =
## the switch's tick + its flight (BattleSwitch.execute). On that tick, before
## any other system runs, this puts it in its slot (BattleSwitch.enter) and
## logs "entry": the tick's sense and fight see it, it can be targeted, and it
## cannot act until its act_tick. Squads in row order; nothing to do outside
## the arena (no squad ever has an entry tick).


func system_name() -> StringName:
	return &"arena_entry"


func run(ctx: SimContext) -> void:
	var state := ctx as BattleState
	var sq := state.squads
	for row in sq.count():
		var at := sq.entry_tick[row]
		if at < 0 or state.tick < at:
			continue
		if sq.destroyed[row] != 0 or sq.withdrawn[row] != 0:
			continue
		BattleSwitch.enter(state, sq.id_at(row))
