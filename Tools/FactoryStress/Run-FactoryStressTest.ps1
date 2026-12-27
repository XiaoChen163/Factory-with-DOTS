param(
    [ValidateSet('Auto','Editor','Batch')][string]$Mode = 'Auto',
    [string]$UnityExe = '',
    [switch]$SingleCapture,
    [string]$ProjectPath = '',
    [string]$Scene = 'Perf_Straight_Scalable',
    [int]$StartScale = 2,
    [int]$MaxScale = 0,
    [int]$Multiplier = 2,
    [int]$LoadPercent = 50,
    [float]$WarmupSeconds = 5,
    [float]$SampleSeconds = 10,
    [float]$TimeDelaySeconds = 0.25,
    [float]$DragSeconds = 0.25,
    [ValidateRange(0, 1)]
    [int]$DemolitionOrder = 0,
    [float]$TpsThreshold = 50,
    [float]$FpsThreshold = 0,
    [ValidateSet('Any', 'All')]
    [string]$ThresholdMode = 'Any',
    [string]$OutputDir = '',
    [int]$TimeoutSeconds = 300,
    [switch]$Graphics,
    [switch]$ReimportSubScene
)

$ErrorActionPreference = 'Stop'

if ([string]::IsNullOrWhiteSpace($ProjectPath)) {
    $ProjectPath = (Resolve-Path "$PSScriptRoot/../..").Path
}
if ([string]::IsNullOrWhiteSpace($OutputDir)) {
    $OutputDir = Join-Path $ProjectPath 'PerformanceReports\StressTest'
}
$ProjectPath = (Resolve-Path -LiteralPath $ProjectPath).Path
if ($ProjectPath -ne (Resolve-Path "$PSScriptRoot/../..").Path) { throw 'Wrong checkout' }
if ($Scene -notmatch '^Perf_[A-Za-z0-9_]+$' -or !(Test-Path "$ProjectPath/Assets/Scenes/Performance/$Scene.unity")) { throw 'Invalid scene' }
if ($SingleCapture) { $MaxScale = $StartScale }
if ($StartScale -lt 1 -or $MaxScale -lt $StartScale -or $Multiplier -lt 2 -or
    $TimeoutSeconds -lt 1 -or $TimeoutSeconds -gt 86400 -or $SampleSeconds -le 0 -or $WarmupSeconds -lt 0) {
    throw 'Specify positive finite scale bounds, timeout, sample duration and multiplier >= 2.'
}
$OutputDir = [IO.Path]::GetFullPath($OutputDir)
$tools = "$ProjectPath/.agents/skills/unity-launch/scripts"
if ($Mode -eq 'Auto') { $Mode = if (Get-Process Unity -ErrorAction SilentlyContinue) { 'Editor' } else { 'Batch' } }
if ($Mode -eq 'Editor' -and $ReimportSubScene) { throw 'Forced reimport requires Batch.' }

function Invoke-EditorCapture([string[]]$Arguments) {
    $request = "$ProjectPath/Temp/FactoryPerformance.request.json"
    $id = [guid]::NewGuid().ToString('N')
    $done = "$ProjectPath/Temp/FactoryPerformance-$id.done"
    $payload = @{id=$id; scene=$Scene; arguments=$Arguments; timeout=$TimeoutSeconds}
    if (Test-Path -LiteralPath $request) { throw "A pending request already exists: $request" }
    $temp = "$request.$id"
    $payload | ConvertTo-Json | Set-Content -LiteralPath $temp -Encoding utf8NoBOM
    [IO.File]::Move($temp,$request)
    try {
        & "$tools/Invoke-UnitySession.ps1" Capture | Out-Null
        $until = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds+45)
        while (!(Test-Path -LiteralPath $done)) {
            if ([DateTime]::UtcNow -gt $until) { throw 'Editor did not acknowledge completion. No process was killed.' }
            Start-Sleep -Milliseconds 400
        }
        $result = Get-Content -LiteralPath $done -Raw

        $after = & "$tools/Invoke-UnitySession.ps1" Status | ConvertFrom-Json
        if ($after.pid -ne $before.pid -or $after.playMode -ne 'stopped' -or
            (& "$tools/Invoke-UnitySession.ps1" Scenes) -ne $layout) { throw 'Editor or scene layout changed.' }
        if ($result -ne 'complete') { throw $result }
    } finally {
        foreach ($file in @($request,$done)) {
            if (Test-Path -LiteralPath $file) { Remove-Item -LiteralPath $file }
        }
    }
}
function Test-AttemptPassed {
    param(
        [pscustomobject]$Report
    )

    $tps = [double]$Report.fixedTicksPerSecond
    $fps = [double]$Report.framesPerSecond
    $tpsFailed = $TpsThreshold -gt 0 -and $tps -lt $TpsThreshold
    $fpsFailed = $FpsThreshold -gt 0 -and $fps -lt $FpsThreshold

    if ($ThresholdMode -eq 'All' -and
        $TpsThreshold -gt 0 -and
        $FpsThreshold -gt 0) {
        return -not ($tpsFailed -and $fpsFailed)
    }

    return -not ($tpsFailed -or $fpsFailed)
}

function Invoke-PerformanceAttempt {
    param(
        [int]$Scale,
        [bool]$Detailed,
        [string]$OutputPath
    )

    $attemptLog = Join-Path (Split-Path -Parent $OutputPath) 'unity.log'
    $unityArgs = @(
        '-executeMethod', $(if ($ReimportSubScene) {
            'FactoryPerformanceBatchRunner.ReimportSubSceneAndRun'
        } else {
            'FactoryPerformanceBatchRunner.Run'
        }),
        '-factoryPerformanceScene', $Scene,
        '-factoryPerformanceScale', ([string]$Scale),
        '-factoryPerformanceLoadPercent', ([string]$LoadPercent),
        '-factoryPerformanceCapture',
        '-factoryPerformanceWarmupSeconds', ([string]$WarmupSeconds),
        '-factoryPerformanceSampleSeconds', ([string]$SampleSeconds),
        '-factoryPerformanceTimeDelay', ([string]$TimeDelaySeconds),
        '-factoryPerformanceDragSeconds', ([string]$DragSeconds),
        '-factoryPerformanceDemolitionOrder', ([string]$DemolitionOrder),
        '-factoryPerformanceOutput', $OutputPath
    )
    if (-not $Detailed) {
        $unityArgs += @('-factoryPerformanceCompact')
    }
    if ($Mode -eq 'Editor') {
        try {
            Invoke-EditorCapture $unityArgs[2..($unityArgs.Length-1)]
        } catch {
            $_.Exception.Message | Set-Content -LiteralPath $attemptLog
            throw
        }
        $timedOut = $false
        $exitCode = 0
    } else {
        if (!$Graphics) { $unityArgs += '-nographics' }
        $process = & "$tools/Run-UnityBatch.ps1" -ProjectPath $ProjectPath -UnityExe $UnityExe -LogFile $attemptLog -TimeoutSeconds $TimeoutSeconds -ExtraArgs $unityArgs
        $timedOut = $process.TimedOut
        $exitCode = $process.ExitCode
    }
    $status = 'error'
    $report = $null
    if (-not $timedOut -and $exitCode -eq 0 -and
        (Test-Path -LiteralPath $OutputPath)) {
        $report = Get-Content -LiteralPath $OutputPath -Raw | ConvertFrom-Json
        if ($null -ne $report.fixedTicksPerSecond -and $report.sampledFrames -gt 0 -and
            $report.batchMode -eq ($Mode -eq 'Batch') -and (!$Detailed -or
                ($report.metrics.Count -gt 0 -and (Test-Path ([IO.Path]::ChangeExtension($OutputPath,'csv')))))) {
            $status = if (Test-AttemptPassed -Report $report) {
                'passed'
            } else {
                'failed'
            }
        }
    }

    return [pscustomobject]@{
        Status = $status
        Report = $report
        TimedOut = $timedOut
    }
}

$mutex = [Threading.Mutex]::new($false,'Local\FactoryWithDotsUnitySession')
try {
    try { $held = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $held = $true }
    if (!$held) { throw 'Unity task in progress' }
    if ($Mode -eq 'Editor') {
        $before = & "$tools/Invoke-UnitySession.ps1" Status | ConvertFrom-Json
        $layout = & "$tools/Invoke-UnitySession.ps1" Scenes
    }
    $runId = $(if ($SingleCapture) { 'capture-' } else { 'stress-' }) + (Get-Date -Format 'yyyyMMdd-HHmmss-fff')
    $runRoot = Join-Path $OutputDir (Join-Path $Scene $runId)
    New-Item -ItemType Directory -Path $runRoot -Force | Out-Null

    $attempts = @()
    $scale = $StartScale
    $lastPassingScale = $null
    $firstFailingScale = $null
    $thresholdReportPath = $null
    $limitFound = $false
    $noLimit = $false
    $aborted = $false

    while ($scale -le $MaxScale) {
        $attemptPath = Join-Path $runRoot ("scale-{0}" -f $scale)
        New-Item -ItemType Directory -Path $attemptPath -Force | Out-Null
        $writeDetailed = $SingleCapture -or $scale -eq 4096
        $reportPath = if ($writeDetailed) {
            Join-Path $attemptPath 'report-detailed.json'
        } else {
            Join-Path $attemptPath 'report.json'
        }

        $result = Invoke-PerformanceAttempt `
            -Scale $scale `
            -Detailed $writeDetailed `
            -OutputPath $reportPath
        $status = $result.Status
        $report = $result.Report

        if ($status -eq 'passed' -and -not $writeDetailed -and
            $null -ne $report -and
            ($report.beltEntities -eq 4096 -or
             $report.itemEntities -eq 4096 -or
             $report.expectedBelts -eq 4096 -or
             $report.peakBeltEntities -eq 4096)) {
            $writeDetailed = $true
            $reportPath = Join-Path $attemptPath 'report-detailed.json'
            $result = Invoke-PerformanceAttempt `
                -Scale $scale `
                -Detailed $true `
                -OutputPath $reportPath
            $status = $result.Status
            $report = $result.Report
        }

        if ($status -eq 'failed' -and -not $writeDetailed) {
            $writeDetailed = $true
            $reportPath = Join-Path $attemptPath 'report-detailed.json'
            $result = Invoke-PerformanceAttempt `
                -Scale $scale `
                -Detailed $true `
                -OutputPath $reportPath
            $status = $result.Status
            $report = $result.Report
        }

        $attempt = [pscustomobject]@{
            scale = $scale
            scaleUnit = if ($null -ne $report.scaleUnit) { $report.scaleUnit } else { '' }
            status = $status
            fixedTicksPerSecond = if ($null -ne $report) {
                [double]$report.fixedTicksPerSecond
            } else {
                0
            }
            framesPerSecond = if ($null -ne $report) {
                [double]$report.framesPerSecond
            } else {
                0
            }
            frameTimeMeanMilliseconds = if ($null -ne $report) {
                [double]$report.frameTimeMeanMilliseconds
            } else {
                0
            }
            frameTimeP95Milliseconds = if ($null -ne $report) {
                [double]$report.frameTimeP95Milliseconds
            } else {
                0
            }
            beltEntities = if ($null -ne $report) {
                [int]$report.beltEntities
            } else {
                0
            }
            itemEntities = if ($null -ne $report) {
                [int]$report.itemEntities
            } else {
                0
            }
            reportPath = $reportPath
        }
        $attempts += $attempt

        if ($status -eq 'passed') {
            $lastPassingScale = $scale
        } elseif ($status -eq 'failed') {
            $limitFound = $true
            $firstFailingScale = $scale
            $thresholdReportPath = $reportPath
            break
        } else {
            $aborted = $true
            break
        }

        if ($scale -ge $MaxScale) {
            $noLimit = $true
            break
        }
        if ($scale -gt [int]::MaxValue / $Multiplier) {
            $noLimit = $true
            break
        }
        $scale *= $Multiplier
    }

    if (-not $limitFound -and -not $noLimit -and -not $aborted) {
        $noLimit = $true
    }

    $summary = [pscustomobject]@{
        mode = $Mode
        runId = $runId
        scene = $Scene
        loadPercent = $LoadPercent
        warmupSeconds = $WarmupSeconds
        sampleSeconds = $SampleSeconds
        timeDelaySeconds = $TimeDelaySeconds
        dragSeconds = $DragSeconds
        demolitionOrder = $DemolitionOrder
        startScale = $StartScale
        maxScale = $MaxScale
        multiplier = $Multiplier
        tpsThreshold = $TpsThreshold
        fpsThreshold = $FpsThreshold
        thresholdMode = $ThresholdMode
        attempts = $attempts
        result = [pscustomobject]@{
            foundLimit = $limitFound
            noLimit = $noLimit
            aborted = $aborted
            lastPassingScale = $lastPassingScale
            firstFailingScale = $firstFailingScale
            thresholdReportPath = $thresholdReportPath
        }
    }

    $summaryPath = Join-Path $runRoot 'stress-summary.json'
    $summary | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $summaryPath -Encoding UTF8
    $attempts | Export-Csv -LiteralPath (Join-Path $runRoot 'attempts.csv') -NoTypeInformation

    if ($aborted) { throw "Capture failed. See $summaryPath" }
    if ($SingleCapture) { return $attempt }
    if ($null -ne $thresholdReportPath) {
        Write-Host "[factory-stress] LIMIT FOUND: first failing scale=$firstFailingScale, last passing scale=$lastPassingScale"
        Write-Host "[factory-stress] Threshold report: $thresholdReportPath"
    } else {
        Write-Host "[factory-stress] No limit found up to scale=$MaxScale"
    }
    Write-Host "[factory-stress] Summary: $summaryPath"

    [pscustomobject]@{
        RunRoot = $runRoot
        SummaryPath = $summaryPath
        LimitFound = $limitFound
        LastPassingScale = $lastPassingScale
        FirstFailingScale = $firstFailingScale
    }
} finally {
    if ($held) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
}
