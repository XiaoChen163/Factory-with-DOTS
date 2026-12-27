param(
    [ValidateSet('EditMode','PlayMode','All')][string]$Suite='EditMode',
    [ValidateSet('Auto','Editor','Batch')][string]$Mode='Auto',
    [string]$Filter='',
    [ValidateRange(1,86400)][int]$TimeoutSeconds=600
)
$ErrorActionPreference='Stop'
$root=(Resolve-Path "$PSScriptRoot/..").Path
$tools="$root/.agents/skills/unity-launch/scripts"
if ($Mode -eq 'Auto') { $Mode = if (Get-Process Unity -ErrorAction SilentlyContinue) { 'Editor' } else { 'Batch' } }
$platforms = if ($Suite -eq 'All') { 'EditMode','PlayMode' } else { $Suite }
foreach ($platform in $platforms) {
    if ($Mode -eq 'Editor') {
        & "$tools/Invoke-UnitySession.ps1" $platform -Filter $Filter -TimeoutSeconds $TimeoutSeconds
    } else {
        $result="$root/Logs/$platform-$([guid]::NewGuid()).xml"
        $selection = if ($Filter) { @('-testFilter',$Filter) } else {
            @('-assemblyNames',$(if ($platform -eq 'EditMode') {'Factory.Tests'} else {'Factory.PlayModeTests'}))
        }
        $params = @('-runTests','-testPlatform',$platform,'-testResults',$result) + $selection
        $batch = & "$tools/Run-UnityBatch.ps1" -ProjectPath $root -TimeoutSeconds $TimeoutSeconds -ExtraArgs $params
        if ($batch.ExitCode -ne 0 -or $batch.TimedOut -or !(Test-Path $result)) { throw "Batch run failed. See $($batch.LogFile)" }
        $run = ([xml](Get-Content $result -Raw)).'test-run'
        if ([int]$run.total -le 0 -or $run.result -ne 'Passed') { throw "Failed or empty tests: $result" }
        [pscustomobject]@{mode=$platform;passed=$run.passed;path=$result}
    }
}
