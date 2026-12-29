# Owner answers

Written by `hx human`: each answer the owner gave a bead that was waiting on them, newest last. The bead notes hold the same text.

## 2026-11-28 21:20 AEST · sw-7vh · close
**Swarm spawn/merge env forces PYTHONPATH=main/harness/src, shadowing worktree hx code** (decision, P3)

> please close out this bead

## 2026-11-28 21:23 AEST · sw-swo · close
**Add a cooldown circuit breaker for nous rate-limit errors in the gateway** (blocked, P3)

> can be closed

## 2026-11-28 22:05 AEST · sw-5x6.2 · release
**GodotSteam transport behind a transport interface (lobbies, Sockets/SDR)** (blocked, P3)

> determine if still needed, close off if not

## 2026-11-28 22:09 AEST · sw-l4d · release
**Code-health review: data-oriented convergence** (blocked, P4)

> have an opus5.5 high thinking /delegate act in place of the user for decisions against it to unblock

## 2026-11-28 22:22 AEST · sw-lonr · release
**Owner decision: flip same_squad_separation default (sw-txnj.20)** (decision, P2)

> flip it on, body_size and separation radius should be separate, though body_size can be used to derive a default for separation radius if one isnt supplied

## 2026-11-30 22:07 AEST · sw-68h · release
**Decide: retire or repair delegation (gateway, bonsai, delegate MCP)** (decision, P3)

> repair -- we can drop nous and swarm for now, it was intended to take advantage of a free offer. investigate bonsai options as it's a fantastic tool for summaries and analysis that can offload many tokens from claude for simple image, code, and research.

## 2026-11-30 22:11 AEST · sw-7mjd · release
**Fixed.isqrt(2) returns 2 (floor sqrt is 1)** (decision, P3)

> fix only if it's performant to do so. happy to add a short-circuit for problematic values.

## 2026-11-30 22:13 AEST · sw-pmkr · release
**Recalibrate the SSIM diff threshold on a second machine's captures (U1 B13b follow-up)** (decision, P3)

> treat as if it works for now. we don't have access to another machine at this time.

## 2026-11-30 22:16 AEST · sw-5x6.2 · release
**GodotSteam transport behind a transport interface (lobbies, Sockets/SDR)** (blocked, P3)

> "use App ID 480 via steam_appid.txt; vendor the GodotSteam 4.7 GDExtension build; I'll do the two-machine live test"

## 2026-11-30 23:30 AEST · sw-lonr · release
**Owner decision: flip same_squad_separation default (sw-txnj.20)** (blocked, P2)

> check again if still blocked

## 2026-11-30 23:31 AEST · sw-7mjd · release
**Fixed.isqrt(2) returns 2 (floor sqrt is 1)** (decision, P3)

> b

## 2026-12-01 20:34 AEST · sw-jljn · release
**Tighten tagger rules for harness/feature/ops boundaries and chat outcomes** (decision, P3)

> keep tagging model as bonsai. have a haiku 5.5 high thinking session review the prompt and results to find an appropriate prompt update, which may include adding more examples. exclude probes, rewrite v2 tags.

## 2026-12-01 22:09 AEST · sw-pcl · release
**War room: take Reactions.forecast_all scratch turn off the main thread or reuse it (sw-kd5 follow-up)** (blocked, P3)

> good suggestion, yes

## 2026-12-01 22:16 AEST · sw-ryx · release
**Make unknown billing visible instead of showing $0 in spend** (blocked, P3)

> confirming, updated

## 2026-12-01 23:31 AEST · sw-l1su.1 · close
**Creature Arena: owner decisions (damage spread, elevation, runtime terrain in main battles)** (decision, P3)

> 1) No damage spread and no random draws. Damage varies only through stats and the pressure systems: how well a creature is doing at that moment (pools, stages, statuses, momentum) modulates its moves, on top of its inherent traits. 2) Build elevation now. Main track: behind a toggle (off) for now. Creature Arena tests and scenarios use elevation ON, in the sim and in the graphics. 3) Yes: add and improve whatever terrain the work needs, including runtime terrain in Simple War battles, and update or retire old tests so they keep up with the new terrain behaviour. sw-l1su.16 sw-l1su.30 sw-l1su.31 sw-l1su.40 sw-l1su.5

## 2026-12-02 14:48 AEST · sw-62i · release
**Dialogue playback: present dialogue_started via Dialogic and save dialogue progress** (blocked, P3)

> delegate an opus5.5 medium to review and determine if replacing dialogic works better for us

## 2026-12-02 14:49 AEST · sw-jljn · release
**Tighten tagger rules for harness/feature/ops boundaries and chat outcomes** (blocked, P3)

> delegate a haiku5.5 high agent to do this, it's approved

## 2026-12-02 14:51 AEST · sw-ryx · release
**Make unknown billing visible instead of showing $0 in spend** (blocked, P3)

> these should be set and good to go

## 2026-12-04 22:15 AEST · sw-ryx · close
**Make unknown billing visible instead of showing $0 in spend** (blocked, P3)

> Owner-authorised agent (2026-12-04, standing authorisation to unblock needs-human beads): applied the 2026-12-02 values at top level of harness/config/providers.toml: bonsai=none, openrouter=card, mistral=card (unconfirmed, conservative; provider disabled). No budget changed. claude-pro/opencode-zen/antigravity stay unknown (outside this bead).

## 2026-12-14 17:23 AEST · sw-l1su.63 · release
**Owner: should Morale obedience (balk, wilful, beyond) reach the main game?** (decision, P2)

> behaviour driven, if a squad has low morale but no behaviours attached to it, they will continue to function just with whatever penalties are the results of their low SIMPL pressure. We will introduce more behaviours and SIMPL integration into the game to flesh this out later.

## 2026-12-14 17:24 AEST · sw-l1su.105 · release
**Own sprites for the ten new-element arena creatures** (decision, P3)

> the harness and art flows should have been regenerated recently with more allowance for lower gpu. try again now.

## 2026-12-14 17:24 AEST · sw-l1su.75 · release
**Paint sprites for the 28 competitive-lineup arena creatures** (decision, P3)

> the harness and art flows should have been regenerated recently with more allowance for lower gpu. try again now.

## 2026-12-22 18:16 AEST · sw-ll4.9.1 · release
**Translation files: EN fallback tables and UI literals out of code** (stalled, P1)

> this looks acceptable to finish what was described and follow up with sw-ll4.9.2

## 2026-12-22 18:18 AEST · sw-4vgd · close
**Trial: local art pipeline (ComfyUI Klein 4B + Bonsai vision), one soldier and one creature** (decision, P2)

> the art being generated for now is fine pending futher work tbd and this can be closed.

## 2026-12-22 18:57 AEST · sw-1515 · release
**Battle sim per-tick cost ~2.3x since the sw-txnj behaviour work (MovementSystem per-unit loop)** (stalled, P2)

> prioritize raising the timeout and getting it merged then

## 2026-12-22 19:01 AEST · sw-4upn.7 · release
**Shared battle catalog: formats, team sheets, handler profiles, roster, learnable moves** (stalled, P2)

> Raise to orchestrator and beads-writing skills: if a bead is blocked by a constraint within the bead that has been externalized to another task as further work, as long as that work is properly logged both as a task and in the blocked bead, we can leave reference to the new work in the blocked bead and close it. that still allows us to traverse the causal chain but prevents beads blocked in this way from sitting stale.

## 2026-12-22 19:02 AEST · sw-nbfu · release
**Live skirmish profile of war room refresh after sw-w8x** (decision, P3)

> haven't noticed the hitches. make a note in description-writing skills or rules where appropriate: if alternative configuration launches are required, please also leave instructions for how to do them

## 2026-12-22 19:03 AEST · sw-68h · close
**Decide: retire or repair delegation (gateway, bonsai, delegate MCP)** (stalled, P3)

> this can be closed

## 2026-12-22 19:05 AEST · sw-ac9w · release
**Battle tick at scale: movement and small-system per-unit cost (11 + 7 ms/t at 160 squads)** (stalled, P3)

> this seems fine to merge and close then, if not please update autopilot description with further info.

## 2026-12-22 19:06 AEST · sw-l1su.33 · release
**Handler trait layer with a strength dial; the eight traits as data with gates and metrics** (stalled, P3)

> merge and close, we have the followup work logged and beaded

## 2026-12-22 19:08 AEST · sw-l87e · release
**Battle tick at scale: combat per-unit and target-choice cost (11 ms/t at 160 squads)** (stalled, P3)

> 7.8 is fine.

## 2026-12-22 19:11 AEST · sw-pd2l.9 · release
**Focus area plan perf: mortar range ~2.4x nearest per combat tick** (stalled, P4)

> authorize the plan-semantics change, b

## 2026-12-24 19:53 AEST · sw-hvlg · release
**Main checkout has uncommitted files that block autopilot fast-forward of main** (decision, P1)

> 1

## 2026-12-24 19:53 AEST · sw-ll4.30 · close
**Options: untimed assist and difficulty label (sw-luo audit F1/F10)** (decision, P2)

> 1

## 2026-12-24 19:56 AEST · sw-ym6c · release
**Options: mid-game untimed switch and timer scaling (sw-ll4.30 deferred part)** (decision, P2)

> timer scaling should be deferred for later, we'll build out a unified model for dynamic and convenient timer options the player can use and the appropriate restrictions for ranked online play once the game's human playability and enjoyability at its current defaults is more settled

## 2026-12-24 19:57 AEST · sw-ekp7 · close
**Fix or drop the dead nous model route and stop retrying it after a 404** (decision, P3)

> close as covered

## 2026-12-26 22:33 AEST · sw-hvlg · close
**Main checkout has uncommitted files that block autopilot fast-forward of main** (decision, P1)

> 1

## 2026-12-26 22:34 AEST · sw-4upn.11 · close
**Creature Arena plays battles in the shared battle scene; delete creature_arena.gd's battle half** (decision, P2)

> 1

## 2026-12-26 23:35 AEST · sw-am9y · release
**Overworld AI with no commander left cannot recruit or hire again** (decision, P2)

> should be defined as part of campaign-level rules, with default allowing hiring commanders from owned features that can produce them at the defined cost (e.g. if normally 25% for remote, then use that).

## 2026-12-26 23:35 AEST · sw-c8zl · close
**hx godot test gate fails on the engine's exit-time 'resources still in use' ERROR (pre-existing on main)** (decision, P2)

> 1

## 2026-12-26 23:35 AEST · sw-h5il · close
**Godot exit-time leak: 58 resources in use at exit fails hx godot test check** (decision, P2)

> 1

## 2026-12-26 23:38 AEST · sw-mv0m.11 · release
**Owner: listen to the new sounds and say which to change** (decision, P2)

> menu sounds are just the wind and some slightly electronic fairly monotonic organ, which crackles/skips occasio
> menu sound is a fairly monotonic electronic organ noise that occasionally swaps left to right with wind, and there seems to be crackling in the output.

## 2026-12-26 23:44 AEST · sw-v6e2 · release
**Guard stalemates: overworld commanders sit on guarded sites to the turn limit** (decision, P2)

> let's build a more complex base testing scenario so we can see if desirable behaviours emerge; economy should be pushing ai to make more commanders, so we could disincentivize having more than one commander on a tile, and disincentivize having more army value on a tile than a certain ratio of that tile's limits. this will also likely change as we add more complex battle rules and diverse squads.

## 2026-12-26 23:45 AEST · sw-c5p9 · release
**Overworld AI on large maps: stranded garrisons, no recovery after losing commanders, stalled eliminations** (stalled, P2)

> as noted in sw-v6e2, we first need to incentivize enough exploration and aggression that maps can be completed

## 2026-12-26 23:50 AEST · sw-rji8 · release
**Overworld AI commanders attack pass forts and camps and lose to the guards** (stalled, P2)

> would it make sense to provide a model of battles to the computer faction based on their disposition so that they can have disposition-based expectations of which battles they'll win or not, and act in-line with their dispositions? e.g. if during training we first provide full battle % chance to win based on historic maskless matchup, then mask differently for different dispositions?

## 2026-12-26 23:50 AEST · sw-7kl4 · release
**Tag one-turn chat sessions with no follow-up as abandoned, not completed** (decision, P3)

> 1

## 2026-12-26 23:53 AEST · sw-cocx · release
**Should arena turn-1 placements hide foes like a main-game deployment?** (decision, P3)

> campaign and battle rules should cover whether players can see each others' reserves and when. for creature arena right now, default to hiding each other's creatures that haven't already been revealed. returned creatures should have their last known information kept available, with an indicator on whether that information was confirmed when they were returned or not.

## 2026-12-26 23:53 AEST · sw-gbd3 · release
**Cut the GUT suite runtime below the merge gate budget (14.6 min vs 1800s test_timeout_s)** (decision, P3)

> 1

## 2026-12-27 00:08 AEST · sw-gyn5 · release
**Reflection evidence counts classifier outages as tool errors** (decision, P3)

> 1

## 2026-12-27 00:09 AEST · sw-m8no · release
**Find and remove the delegate route that returns 404 on every call** (decision, P3)

> you can remove the route, usage for it is over, we can remove nous provider.

## 2026-12-27 00:09 AEST · sw-b1wa · release
**Add hx wait to the agent prompt next to the long-running godot commands** (blocked, P3)

> sounds good, do so

## 2026-12-27 00:10 AEST · sw-z8r4 · close
**Point PowerShell searches to Bash/hx and fix the lowercase 'bash' tool calls** (blocked, P3)

> 1

## 2026-12-27 20:47 AEST · sw-aefx · release
**Vendor addons/custom_graph_editor as plain files (replace the gitlink)** (decision, P2)

> if we aren't using it, just remove it. if we are using it, vendor it.

## 2026-12-27 20:51 AEST · sw-gbd3 · close
**Cut the GUT suite runtime below the merge gate budget (14.6 min vs 1800s test_timeout_s)** (decision, P3)

> 1

## 2026-12-27 20:52 AEST · sw-kder · close
**Classifier outages still counted as errors in ledger prompt_summary, experiment report and expreport** (decision, P3)

> 1

## 2026-12-28 20:53 AEST · sw-ujgs · release
**sw-50ii B: owner decision - should a commander advance into an unseen hex?** (decision, P2)

> yes, decisionmaking should generally prefer exploration and information gathering over being passive, even for defensive profiles.

## 2026-12-28 20:55 AEST · sw-4fyg · close
**Auto-tag or split long untagged sessions** (decision, P3)

> 1

## 2026-12-28 20:56 AEST · sw-bexf · release
**Think-time limit is wall clock: deterministic work budget instead of ms?** (decision, P3)

> leave this for now. The methodology we are approaching computer controllers from is likely flawed and deserves a serious look-over.

## 2026-12-28 20:58 AEST · sw-m8no · release
**Find and remove the delegate route that returns 404 on every call** (decision, P3)

> 2

## 2026-12-29 13:19 AEST · sw-jjvj · release
**Owner: pick how the skirmish mirror AI balance works under per-side battleforce caps** (decision, P2)

> b is something we should do regardless, but we should also note that a controlled faction should always beat an idle faction in a mirror matc, or in an even battle, otherwise there's really no point in having a controller, is there? Battle cap should not be exceedable by commander's squad, and having the commander's squad be treated separately by battleforce limit rules seems like it has been mishandled in the past; should definitely be addressed.

## 2026-12-29 13:21 AEST · sw-l5re · close
**sw-c5p9 items 3-4: re-hiring after losing every commander, and why the last two sides never meet** (decision, P2)

> 1
