# No native CLI calls. Exercise the actual session wrapper with a fake executable.
$ErrorActionPreference = 'Stop'
$runner = Join-Path $PSScriptRoot 'Invoke-UnitySession.ps1'
$checkout = (Resolve-Path "$PSScriptRoot/../../../..").Path
$expected = ((Get-Content "$checkout/ProjectSettings/ProjectVersion.txt" -First 1) -split ': ')[1]
$calls = [Collections.Generic.List[string]]::new()
function Test-Path { param($LiteralPath) return $false }
function Get-Command { param($Name,$CommandType) return @{Source='Invoke-FakeCli'} }
function Invoke-FakeCli {
    $position = [array]::IndexOf($args,'--project-path')
    if ($position -lt 0 -or $args[$position+1] -ne $checkout) { throw 'Missing project scope' }
    $cmd = $args[2..($position-1)] -join ' '
    $calls.Add($cmd)
    $item = @{project=$checkout; role='main'; version=$expected; state='ready'; pid=123; port=7800}
    $details = @{status='ready'; projectPath=$checkout; unityVersion=$expected; role='main'
        compiling=$false; domainReloadInProgress=$false; sceneDirty=$false; playMode='stopped'}
    switch ($case) {
        path { $item.project += '-copy' }
        version { $item.version = 'other' }
        clone { $item.role = 'clone' }
        busy { $details.compiling = $true }
        dirty { $details.sceneDirty = $true }
        playing { $details.playMode = 'playing' }
        reload { $details.domainReloadInProgress = $true }
    }
    $data = switch -Wildcard ($cmd) {
        status { @{instances=$(if($case -eq 'duplicate') { @($item,$item) } else { @($item) })} }
        '*editor status' { @{target=@{port=7800}; result=$details} }
        'recompile *' { @{done=$true} }
        default { @{result=$cmd} }
    }
    @{success=$true;data=$data} | ConvertTo-Json -Depth 6
}
$LASTEXITCODE = 0
foreach ($case in 'path','version','clone','busy','dirty','playing','reload','duplicate') {
    $calls.Clear()
    $blocked = $false
    foreach ($operation in 'Compile','Capture','EditMode','PlayMode') {
        $blocked = $false
        try { & $runner $operation | Out-Null } catch { $blocked = $true }
        if (!$blocked -or ($calls -match 'recompile|invoke_menu|test run')) { throw "Unsafe $operation in $case" }
    }
}
$case='idle'
if ((& $runner Status | ConvertFrom-Json).pid -ne 123 -or (& $runner Compile | ConvertFrom-Json).done -ne $true -or
    (& $runner Console) -notmatch 'console get' -or (& $runner Scenes) -notmatch 'scene list_open' -or
    (& $runner Capture) -notmatch 'invoke_menu' -or (& $runner Play) -notmatch 'playmode start') { throw 'Idle command failed' }
$case='playing'
if ((& $runner Stop) -notmatch 'playmode stop') { throw 'Stop failed' }
'PASS scoped CLI commands and session guards'
