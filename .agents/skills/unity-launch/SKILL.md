---
name: unity-launch
description: Open or run the Factory-with-DOTS Unity project on Windows, including batch compilation, Play Mode workflows, and executeMethod tasks. Reuse the matching open Editor via Unity CLI and com.unity.pipeline, or launch the exact required version when no Editor is open. Use factory-performance for performance captures.
---

# Unity Editor launch

This is a project skill for Factory-with-DOTS. Resolve the project root relative to this
SKILL.md (`../../..`); the current checkout is D:/UnityProject/Factory-with-DOTS.
Use it for this checkout. Performance scenarios are defined by the sibling
[factory-performance skill](../factory-performance/SKILL.md).

## Prefer the open project

Check `Get-Process -Name Unity -ErrorAction SilentlyContinue` before Unity work.
If any Editor exists, never start another. Use the existing interactive instance of this
checkout through Unity CLI and the installed com.unity.pipeline package. In PowerShell 7.2+:

```powershell
$session = '<skill-dir>/scripts/Invoke-UnitySession.ps1'
& $session -Action Status
```

The helper prefers `$env:LOCALAPPDATA/Unity/bin/unity.exe` (tested with beta.13)
over the older WindowsApps alias. It passes the absolute project path and checks
the main Editor role, port, path and version. It returns compact JSON. Never target
a process by name alone. Do not use MCP as an automatic fallback. If connection
fails, check the CLI version, scoped status and package loading. Report a blocker
if the matching instance is unavailable. Do not launch a second Editor.

- Status confirms an open request. Scenes lists open scenes and dirty flags.
- Console returns error entries and groundTruth counts. Preserve existing entries.
- Compile calls `unity recompile` once (240 second timeout). Verify completion,
  Status and Console groundTruth.compilationFailed. Do not infer success from idle alone.
- Play and Stop use editor.playmode. Verify playMode afterwards. Stop only playback
  started by this task or explicitly requested by the user. Check Scenes before
  mutations and preserve unsaved edits. The mutex serializes individual calls only.
- Wait for busy Editors. On disconnect or timeout recheck status before any further
  action. Never blindly repeat a mutation, dismiss dialogs, save/discard changes,
  close or kill the user's Editor, or stop licensing processes.
- Run project regression with `./Tools/FactoryTest.ps1 EditMode`, PlayMode or All.
  Optional -Filter matches a test name. Editor runs poll the returned operation ID.
  Full suites can regenerate assets. Inspect the working tree before and after.
- For performance use the factory-performance skill's Auto or Editor entry.
- Batch-only methods calling EditorApplication.Exit
  require no open Editors. Report that limitation for unsupported tasks. Never inject
  batch arguments into a live session or bypass Run-UnityBatch.ps1.

Never print full process command lines or raw Hub logs, which may contain tokens.
With no running Editors use the launch instructions below.

## Resolve the project and Editor

- Resolve this checkout's root as above, verify Assets, Packages, and
  ProjectSettings/ProjectVersion.txt, and pass that root explicitly to the runner.
- Read m_EditorVersion and use that exact Editor. The script discovers installations under
  D:/Application/Unity and standard Unity Hub paths, or accepts -UnityExe.
- Follow the active session's permissions. With full access and no approvals, do not request
  escalation or pass forbidden permission flags. In restricted sessions, follow the actual
  tool's approval flow only when a real access failure requires it.
- Locate helpers relative to this SKILL.md. Use the available shell tool, currently
  exec_command; poll returned sessions with write_stdin rather than relaunching.

## Choose the launch method

For batch compilation, Play Mode, and executeMethod tasks, use the guarded batch wrapper below
by default. For interactive opening, launch the resolved Editor directly. Do not require Unity
CLI discovery or a CLI attempt before either workflow.

Use the official Unity CLI (`unity`) when the user requests it or a specific task benefits from
its capabilities. Apply the no-running-Editors launch check and exact project-version resolution
before any CLI launch.
Prefer the same local CLI path as the helper. Check --version and command --help
before choosing arguments. The CLI and the Editor are separate executables.
Always pass the full project root. Never use close or quit on a user session.

For opening a project, use the explicit project root and resolved Editor path:

```powershell
& '<resolved-unity-cli>' open '<absolute-project-path>' `
  --editor-path '<resolved-editor-Unity.exe>' --non-interactive
```

Use CLI commands for compilation, Play Mode, or executeMethod workflows when the installed
CLI supports the required operation and preserves the task's timeout, logs, window visibility,
and owned-process cleanup. Inspect its help rather than assuming command names or flags.
If a chosen CLI workflow is unavailable or cannot meet the task's requirements, use the guarded
batch wrapper or direct Editor launch below when it still satisfies the user's request. Do not retry
after a CLI launch failure until you have checked whether it already started an Editor.

## Batch execution

The wrapper uses a hard timeout (default 240 seconds), hidden process startup, properly quoted
Windows arguments, and project-local logs. Licensing IPC comes from an explicit parameter,
the newest usable Hub launch record, or the current Windows username. Never output Hub credentials.

```powershell
& '<skill-dir>/scripts/Run-UnityBatch.ps1' `
  -ProjectPath '<this-project-root>' `
  -TimeoutSeconds 240 `
  -ExtraArgs @('-nographics', '-quit')
```

Choose exit behavior for the actual task:

- Compile/import-only: -quit is appropriate; inspect compilation errors and successful exit.
- Synchronous executeMethod: use -quit only when the method returns after all work completes.
- Asynchronous Play Mode/capture: omit -quit if the pipeline calls EditorApplication.Exit itself;
  inspect its completion marker and expected artifacts. Reuse the project's existing runner.

For interactive opening, use Start-Process with the resolved Editor executable and explicit
-projectPath after performing the same process check and version resolution.
Use -WindowStyle Hidden unless the user explicitly requests a visible Editor; preserve this
visibility requirement when choosing a CLI launch as well.
Do not use the timeout-based batch wrapper for a persistent interactive session.

## Verification and cleanup

Check ExitCode, TimedOut, task-specific log markers/errors and expected outputs. A zero exit code
alone is insufficient when a method may return early. Factory ECS markers do not apply to other projects.

If Unity compiles but dotnet reports missing source types, regenerate ignored csproj/solution files
through the installed IDE integration, then rerun the original build. With the Rider package, the
CLI entry is Packages.Rider.Editor.RiderScriptEditor.SyncSolution; verify generated Compile entries.
Use this batch entry only when no Editor is running. Do not alter gameplay code to repair stale project files.

On timeout/interruption, terminate only the batch Editor owned by this invocation. Never kill
Licensing Clients by name or installation path; leave shared licensing processes untouched.
Only clean up auxiliary processes when ownership by this invocation is proven.

For launcher maintenance, run scripts/Test-UnitySession.ps1 for reuse and scripts/Test-UnityBatch.ps1 for launch. It mocks all process launches and
checks existing-Editor/race blocking, Windows argument round-trips, timeout and exception cleanup.
It must not be replaced with a real Editor launch while the user has an Editor open.

If the required Editor is missing, licensing fails, or an Editor opens before launch, stop and report
that condition. Never retry by killing user processes or blindly changing permissions.
