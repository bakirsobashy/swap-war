# Performance pass (2026-11-29)

This is full-game plan 5.3. The goal was to measure a busy match, fix what the numbers point at, and guard against leaks. **It was measured on a Windows desktop only.** There was no phone or browser to test on, so mobile and web still need a real-device check (see the end).

## How to measure

`Tools/perf_bench.gd` is a tool, not a pass/fail probe. It runs a live ArenaHazards match (the player plus 3 AIs, no win), samples every frame and prints a summary plus the worst frames with what happened in them (new effects, weapon spawns, a team swap, deaths).

```powershell
godot --headless --fixed-fps 60 --path . -s Tools/perf_bench.gd -- 15 all
```

- **Use `--fixed-fps 60`.** Each frame is then exactly 1/60 s of game time, simulated as fast as the machine can, so the wall time per frame is the real work: process plus one physics tick. Without it, headless frames are paced by idle timing: every mode, even an empty arena, read about 7.6 ms per frame.
- **Don't trust the `Performance.TIME_*` monitors headless.** A bare arena read 144 ms of "process" time at 126 fps.
- **Modes:**
  - `all`, `bows`, `melee`, `guns`
  - `noweapons` (fighters only)
  - `empty` (the player alone)
  - `+vfx_off` on any of them (HitFeel off)
  - an optional count of extra AIs
- **Windowed** (drop `--headless`), it also reports draw calls. Vsync and the compositor dominate windowed frame times here, though; see the pooling decision below.

## Baseline (desktop, `--fixed-fps 60`)

| mode | ms / frame avg | p99 | max |
|---|---|---|---|
| player alone | 0.69 | 1.4 | 5.6 |
| 4 fighters, no weapons | 2.05 | 6.1 | 10.7 |
| all weapons | 2.71 | 6.0 | 9.7 |
| all weapons, VFX off | 2.76 | 5.9 | 9.1 |

- **VFX cost nothing measurable on the CPU.** Their GPU side can't be measured headless.
- **The AI was the biggest single cost:** about 0.3–0.4 ms per AI per tick.
- **A full match used about 16% of a 60 fps frame here.** A phone or browser running GDScript 3–6× slower would land near the budget.

## Fixed

1. **Weapon scenes load with the arena, not at "GO!".**
   - `WeaponDatabase.get_scene` loads lazily, and the spawner's first wave asked for every enabled weapon at once: about 220 ms in one frame, right at the countdown's "GO!". That was the 232 ms max spike in every run.
   - `WeaponSpawner._warm_weapon_scenes()` now loads them in `_ready`, inside the already-blocking arena load.
   - **Result:** the worst process frame went from 232 ms to under 20 ms.
2. **Retreat scores refuges with one Dijkstra pass.**
   - `_plan_refuge` ran a full A* to *every* platform every 0.25 s, all in one tick.
   - `NavAStar.costs_from(graph, from_id, risk)` (wrapped as `NavGraph.costs_from`) returns the cost to every reachable platform in one pass. It uses the same edge costs, so each value equals `route().total_cost()` and the refuge choice is unchanged.
   - **Result:** Retreat went from 186 to 89 µs per tick with all weapons, and from 287 to 92 µs in bow matches.
3. **The bow AI memoizes per tick.** `bow_draw_target`, `bow_aim` and the arc check are asked several times a tick (AttackState, the fire gate, `_publish_aim`). They're now cached for the current physics frame and enemy (`_bow_memo`). The arc check, up to ~40 raycasts, runs at most once a tick and reuses one `PhysicsRayQueryParameters2D`.
4. **The sensors' lane raycasts reuse one query object** (`Sensors._los_ray`). Line of sight went from 39 to 31 µs per tick.
5. **Stain art: 256 px only.**
   - `StainLayer` loaded every PNG under `Assets/vfx/PNG/`, which included the pack's 512 px copies of all 36 splats: lossless, about 38 MB of VRAM, at a draw size of about 60 screen px.
   - `SPLAT_DIR` is now `Default (256px)/`, and `Double (512px)/` is `.gdignore`'d, so it isn't imported or exported.
   - **Result:** 36 textures, about 9 MB.

After the fixes the AI costs about 0.3 ms per AI per tick. Per-event costs on desktop: a hit's VFX about 0.3 ms, a kill about 0.4 ms plus the "+1" chip about 0.5 ms, a team swap about 1 ms.

## Guard

`Tools/match_soak_probe.gd` (in the suite) fast-forwards 60 s of a live 4-fighter, all-weapons match (`Engine.time_scale` 4) and checks:
- the weapon scenes are loaded before the first wave
- zero orphan nodes the whole match
- Effects, projectiles and live weapons stay bounded
- every other node (the tree minus Effects, Stains, weapons, projectiles and audio players) stays **flat**; it held at exactly 212
- kills happened

## Decided against (for now): pooling every effect

The roadmap suggested pooling hit and death effects.
- **Headless:** VFX on and off measured the same.
- **Windowed:** frames with fresh effects sometimes ran 21–31 ms. But frames with VFX **off** also reached 20–21 ms, and one run with VFX on peaked at 7.6 ms. On this machine windowed timing is vsync and compositor jitter, so it can't show that effect creation drops frames.
- **Cost of pooling:** it would rewrite every effect path, and most of the VFX probes detect "new" effect nodes. That's not worth it without evidence.
- **Revisit** if a real device shows stutter on hits or kills. The candidates are the CPUParticles2D emitters (hit spray, dust, sparks, bursts) and the Line2D/Polygon2D stars.

## Still to do on real devices (5.1 / 5.2)

- **Profile a web build** (Compatibility renderer, single-threaded WASM) and a mid-range Android phone with the same 4-fighter match. Godot's remote profiler or the in-game FPS readout will do.
- **First-use shader compiles:** the swap glow (`SwapVignette`) and the white death pop compile on first draw, mid-match. Pre-warm them during the countdown if a device shows a hitch on the first swap or kill.
- **Match size (Open Decision 5):** raising the AI cap scales the AI's ~0.3 ms per AI per tick linearly. `perf_bench`'s extra-AI argument measures it.
