---
name: factory-performance
description: Run and interpret ECS performance captures and explicitly requested stress tests for the Factory-with-DOTS project at D:/UnityProject/Factory-with-DOTS. Use its existing performance scenes, batch runner, and JSON/CSV reports; do not apply to other Unity projects.
---

# Factory-with-DOTS performance

This is a project-only skill. Resolve the project root from this skill's location; the current
checkout is D:/UnityProject/Factory-with-DOTS. Never route another project's profiling to these scenes.

## Choose a mode

Read [unity-launch](../unity-launch/SKILL.md). Use PowerShell 7 from this checkout.
Auto selects the existing main Editor via CLI and Pipeline if Unity is running.
Otherwise it uses the guarded batch runner. Never start another Editor on a failed
connection. Editor requires a clean saved layout, no Prefab Mode and stopped playback.
Do not run while the user is editing. Batch requires all Editors closed. Use Batch
for headless measurements, forced SubScene reimport or isolated extreme loads.

## Select the measurement

Follow Assets/Scenes/Performance/README.md. Run the fixed 4096 FullLoop by default
(scale 64, load 100%, warmup 5s, sample 10s). Use smaller diagnostics only on request.
Stress requires explicit authorization and a finite maximum. The second example is
a short smoke test, with thresholds disabled. Do not run it by default.

```powershell
./Tools/FactoryStress/FactoryPerformance.ps1
./Tools/FactoryStress/Run-FactoryStressTest.ps1 -Mode Editor -StartScale 2 -MaxScale 4 -TpsThreshold 0
```

In Editor mode the script submits one request via editor invoke_menu, waits for
the matching completion file, and checks the original PID, stopped playback and
scene layout. The Editor restores playModeStartScene on return to Edit Mode.
Never call FactoryPerformanceBatchRunner.Run on a live Editor. In Batch mode
the runner opens the scene and exits itself. Omit -quit. Add -Graphics to measure
rendering in Batch. Live runs always include Editor overhead.

## Validate and report

For Batch require ExitCode 0, no timeout and the opening and Play Mode markers.
For both modes verify READY before CAPTURE COMPLETE and inspect the requested
report, sampledFrames and actual sample duration. Detailed runs need CSV and
metrics. Compact stress attempts need JSON. Compare only matching modes and
scenarios. Stress reports live under PerformanceReports/StressTest.

Report mean and P95 frame time, fixed ticks/second, accepted transfers/second and relevant ECS
markers. State scene, scale, load, sampling duration, headless/graphics mode and artifact paths.
Do not interpret historical timings as current measurements.

Read [references/project-map.md](references/project-map.md) for source paths, report fields and
scene inventory. Read the scene README or actual argument parser for scene-specific scale rules,
continuous build parameters, demolition order and stress thresholds; do not invent defaults.
