param(
    [ValidateSet('Auto','Editor','Batch')][string]$Mode='Auto',
    [string]$Scene='Perf_4096_Mk4_FullLoop',
    [int]$Scale=64, [int]$LoadPercent=100,
    [float]$WarmupSeconds=5, [float]$SampleSeconds=10,
    [int]$TimeoutSeconds=240, [switch]$Graphics
)
$ErrorActionPreference='Stop'
& "$PSScriptRoot/Run-FactoryStressTest.ps1" -SingleCapture -Mode $Mode -Scene $Scene -StartScale $Scale -LoadPercent $LoadPercent -WarmupSeconds $WarmupSeconds -SampleSeconds $SampleSeconds -TimeoutSeconds $TimeoutSeconds -Graphics:$Graphics -TpsThreshold 0 -OutputDir "$PSScriptRoot/../../PerformanceReports"
