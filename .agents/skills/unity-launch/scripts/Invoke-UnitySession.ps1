# PowerShell 7. Project-scoped Unity CLI. Never launches or closes an Editor.
param([ValidateSet('Status','Console','Compile','Play','Stop','Scenes','Capture','EditMode','PlayMode')]
      [string]$Action = 'Status',
      [string]$Filter = '',
      [ValidateRange(1,86400)][int]$TimeoutSeconds = 600)
$ErrorActionPreference = 'Stop'
$root = (Resolve-Path -LiteralPath "$PSScriptRoot/../../../..").Path
$version = ((Get-Content "$root/ProjectSettings/ProjectVersion.txt" -First 1) -split ': ')[1]
$cli = "$env:LOCALAPPDATA/Unity/bin/unity.exe"
if (!(Test-Path -LiteralPath $cli)) { $cli = (Get-Command unity.exe -CommandType Application).Source }

function Invoke-ProjectCli {
    $json = & $cli --non-interactive --json @args --project-path $root
    $reply = $json | ConvertFrom-Json
    if ($LASTEXITCODE -ne 0 -or $reply.success -ne $true) {
        $message = ($reply.errors.message -join ' ') + ' ' + ($reply.data | ConvertTo-Json -Compress -Depth 5)
        throw "Unity CLI failed ($LASTEXITCODE): $($message.Substring(0,[Math]::Min(1800,$message.Length)))"
    }
    $reply.data
}
function Get-MainEditor {
    $matchesFound = @((Invoke-ProjectCli status).instances | Where-Object {
        $_.project -eq $root -and $_.version -eq $version -and $_.role -eq 'main'
    })
    if ($matchesFound.Count -ne 1 -or $matchesFound[0].state -ne 'ready') {
        throw 'Expected one ready main Editor for this project and version.'
    }
    $matchesFound[0]
}
function Invoke-Regression {
    $mode = if ($Action -eq 'EditMode') { 'editor' } else { 'playmode' }
    $assembly = if ($mode -eq 'editor') { 'Factory.Tests' } else { 'Factory.PlayModeTests' }
    $selection = if ($Filter) { @('--filter-type','TestName','--filter',$Filter) }
                 else { @('--filter-type','Assembly','--filter',$assembly) }
    $launch = Invoke-ProjectCli command --timeout 60 test run --mode $mode --async-tests @selection
    $id = $launch.result.operation.id
    if (!$id) { throw 'No operation ID. Check test status before retrying.' }
    $until = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
    do {
        Start-Sleep -Seconds 2
        $json = & $cli --non-interactive --json command --project-path $root --timeout 20 test status --id $id --detail failures
        $reply = $json | ConvertFrom-Json
        $run = $reply.data.result
        if (!$run -or $run.status -eq 'running') { continue }
        if ($run.status -ne 'completed' -or $run.id -ne $id) { throw "Test $id ended with $($run.status)" }
        $file = "$root/Logs/$Action-$id.json"
        $run | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $file
        if (!$reply.success -or $run.summary.total -le 0 -or $run.summary.failed -gt 0) {
            throw "Test run failed or empty. See $file"
        }
        return [pscustomobject]@{mode=$Action; summary=$run.summary; path=$file}
    } while ([DateTime]::UtcNow -lt $until)
    if ($run.id -eq $id -and $run.status -eq 'running') {
        Invoke-ProjectCli command test cancel | Out-Null
    }
    throw "Timed out waiting for test $id. Check test status."
}

function Invoke-LiveAction {
    $main = Get-MainEditor
    $response = Invoke-ProjectCli command --timeout 30 editor status
    $state = $response.result
    if ($response.target.port -ne $main.port -or $state.projectPath -ne $root -or
        $state.unityVersion -ne $version -or $state.role -ne 'main') { throw 'Unexpected Editor target.' }
    switch ($Action) {
        Status { return [pscustomobject]@{pid=$main.pid; version=$version; status=$state.status
            playMode=$state.playMode; sceneDirty=$state.sceneDirty; compiling=$state.compiling
            reloading=$state.domainReloadInProgress} }
        Console { return (Invoke-ProjectCli command --timeout 30 console get --level error --tail 10).result }
        Scenes { return (Invoke-ProjectCli command --timeout 30 scene list_open).result }
    }
    if ($state.status -ne 'ready' -or $state.compiling -ne $false -or $state.domainReloadInProgress -ne $false -or
        $(if ($Action -eq 'Stop') { $state.playMode -notin 'playing','paused' }
          else { $state.playMode -ne 'stopped' -or $state.sceneDirty -ne $false })) {
        throw 'Busy Editor, unsaved scene or unexpected playback state.'
    }
    switch ($Action) {
        EditMode { Invoke-Regression }
        PlayMode { Invoke-Regression }
        Capture { (Invoke-ProjectCli command --timeout 60 editor invoke_menu --path 'Tools/Factory/Run Pending Capture').result }
        Compile { Invoke-ProjectCli recompile --timeout 240 }
        Play { (Invoke-ProjectCli command --timeout 60 editor.playmode start).result }
        Stop { (Invoke-ProjectCli command --timeout 60 editor.playmode stop).result }
    }
    if ($Action -ne 'Capture' -and (Get-MainEditor).pid -ne $main.pid) { throw 'Editor changed during operation. Verify manually.' }
}
$lock = [Threading.Mutex]::new($false,'Local\FactoryWithDotsUnitySession')
try {
    try { $held = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (!$held) { throw 'Another Unity session operation is in progress.' }
    Invoke-LiveAction | ConvertTo-Json -Depth 7 -Compress
} finally {
    if ($held) { $lock.ReleaseMutex() }
    $lock.Dispose()
}
