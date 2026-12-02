param([Parameter(Mandatory=$true)][string]$Snapshot)
$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'offline-results'
[IO.Directory]::CreateDirectory($out) | Out-Null
$runs=@(
    @{id='notification';file='Validation\Task002\Run-Checks.ps1'},
    @{id='regressions';file='Validation\Task002\Run-Regressions.ps1'},
    @{id='banner';file='Validation\Task003\Run-Checks.ps1'}
)
$results=@()
foreach($run in $runs) {
    $original=Join-Path $Snapshot $run.file
    $script=[IO.File]::ReadAllText($original)
    $script=$script.Replace('$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot ''..\..''))',('$root='''+$Snapshot+''''))
    $script=[regex]::Replace($script,'(?m)^\$evidence=Join-Path \$root .*$',('$evidence='''+$out+''''))
    $script=$script.Replace('$PSScriptRoot\',((Split-Path $original)+'\'))
    $script=$script.Replace('contoso-task002-checks','cu-001-frozen-notification-20261202')
    $script=$script.Replace('contoso-task002-regressions','cu-001-frozen-regressions-20261202')
    $script=$script.Replace('contoso-task003-checks','cu-001-frozen-banner-20261202')
    $adapter=Join-Path $PSScriptRoot ($run.id+'-adapter.ps1')
    [IO.File]::WriteAllText($adapter,$script)
    $started=(Get-Date).ToUniversalTime().ToString('o')
    $lines=@(& (Get-Process -Id $PID).Path -NoProfile -File $adapter 2>&1)
    $code=$LASTEXITCODE
    [IO.File]::WriteAllLines((Join-Path $out ($run.id+'-runner.log')),[string[]]$lines)
    $results+=@{id=$run.id;source=$run.file;sourceSha256=(Get-FileHash $original -Algorithm SHA256).Hash.ToLowerInvariant();startedAt=$started;endedAt=(Get-Date).ToUniversalTime().ToString('o');exitCode=$code;summaries=@($lines | Where-Object {$_ -match 'SUMMARY|UNRESOLVED|error CS|Exception'})}
    Write-Output "=== $($run.id) exit=$code ==="
    $lines | Where-Object {$_ -match 'SUMMARY|UNRESOLVED|error CS|Exception'} | Write-Output
}
$results | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $out 'runs.json') -Encoding UTF8
if(@($results | Where-Object {$_.exitCode -ne 0}).Count){exit 1}
