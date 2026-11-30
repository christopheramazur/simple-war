# sw-fmst: short-range deploy role on deploy_drill (findings)

Bead: sw-fmst (follow-up for the side check: sw-upjh). Parent: sw-bafi.20.

## Question

sw-bafi.20 reported (30 seeds, batch b20261127-232234) that forward placement of short-range squads by UtilityDeploy raised P1 win rate by about +0.10 and cut P2 win rate by about 0.33. The task was to find the cause (front-edge exposure, terrain asymmetry, facing) before any role deployment default changes.

## Result

The original asymmetry does not reproduce on current code. At 120 seeds the short-range role on P2 moves P1 win rate by about -0.10 (P2 gains), which is about 1.6 standard errors and not significant. The short-range role on P1 is about +0.01.

| Batch | Variant | Seeds | P1 win |
|---|---|---|---|
| b20261130-190741 | baseline | 120 | 0.49 |
| b20261130-190741 | deploy_p2 (short-range role on P2) | 120 | 0.38 |
| b20261130-190741 | tune_p2_short0 (P2 short-range role off) | 120 | 0.48 |
| b20261130-191910 | deploy_smart (short-range role on P1, full) | 120 | 0.48 |
| b20261130-191910 | tune_p1_short0 (P1 short-range role off) | 120 | 0.47 |

Standard error of a difference between two 120-seed rates near 0.45 is about 0.064, so the P2 effect (0.10) is about 1.6 SE.

Run 1 (30 seeds, batch b20261130-185936): baseline 0.57, deploy_p2 0.50, tune_p2_short0 0.50, deploy_smart 0.50. The sign and size match run 2 within noise.

## Ruled out

- **Terrain.** `deploy_drill_map` is point-symmetric about (100, 50): forests, ruin blocks, road and deploy areas map onto each other under a half turn.
- **Facing.** P1 and P2 face 0 and 180 degrees, which is half-turn symmetric.
- **Front-edge placement.** Short-range squads are placed at x=27 and x=173, which mirror each other.
- **Seat order in zone claim.** Fixed by d3ddc3c (sw-763l). Pre-fix code shows a real seat bias (baseline P1 0.30), so the zone claim order was a genuine asymmetry, but it is separate from the short-range role.

## Not explained

The Nov 27 batch (baseline 0.50, deploy_p2 0.83, and 0.33 cost to P2) does not reproduce on either the current code or the pre-d3ddc3c code (pre-fix baseline P1 0.30, deploy_p2 0.40). The exact code state of that batch is not recovered. The most likely explanation is the old zone claim order, which made seat order matter; it is not evidence of a role effect.

## Decision

- No change to the role deployment default. The shipped default stays `auto`.
- No code change.
- sw-bafi.20 (make role deployment the default for profile_utility) should not change the default until the 400-seed side check tracked in sw-upjh is in.

## How to reproduce

```
harness/bin/hx sim run deploy_drill --variant baseline --variant deploy_p2 --variant tune_p2_short0 --seeds 120
harness/bin/hx sim report --batch <batch id>
```

Variant files: `data/sim/variants/deploy_p2.json`, `tune_p2_short0.json`, `tune_p1_short0.json`, `deploy_smart.json`. Results live in the main checkout's `harness/data/sim.duckdb`.
