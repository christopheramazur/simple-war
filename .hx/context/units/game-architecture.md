+++
id = "game-architecture"
order = 50
fixed = false
+++
## 5. Non-negotiable game architecture
1. **Who owns what:** for every state variable, know who owns it, who may change it (the owner, via a public method), and who must hear about it (a signal). If you can't answer all three, there's a coupling problem.
2. **Layer cake:** presentation ← logic ← data (Resources) ← infrastructure (autoloads). Presentation never mutates data. Signals travel up.
3. **A scoped signal bus per combat.** The global bus is for lifecycle only (`match_started`, `match_ended`).
4. **`RefCounted` for logic packets, `Resource` for data, `Node` only for spatial or per-frame work.** In practice gameplay data is JSON content packages (`data/packages/`) compiled into packed arrays at load, never `Resource` files or scenes; that is what makes Workshop mods possible without running code.
5. **Determinism:** same inputs plus same seed gives the same result. Ranked multiplayer depends on it.
6. **F6 principle:** every scene runs standalone.
7. **One feature, many hosts:** build a feature as data, sim logic and API that don't know who uses them, then expose it. The workshop, war room, arena, Angelfall and headless tools are hosts: they differ in which controls and information they offer, never in the rules, the turn pipeline or how a thing is drawn.
   - **Never build it for one host and port it to another.** If a host needs something the shared part lacks, extend the shared part.
   - **Presentation draws what the sim recorded**, through shared views and tables (`BattleRecord`, `BattleFx`, `ContextView`, `data/ui/`). It never invents a value (a flight path, a hit) and has no host-only drawing mode. Anything the workshop shows could be shown in any battle. That includes smoothing: how long a change takes to show is data, the sim records it with its ticks, and the view draws it at the battle's own time.
   - **A change to shared data or rules reaches every host.** Expect tests to break when it does: settle how the scenario should behave first, then update them or list them in `tests/quarantine.json`.
