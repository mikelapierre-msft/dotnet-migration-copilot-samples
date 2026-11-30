$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
# Re-run the proven source-compiled notification + Blob/shared/isolated runners,
# redirecting evidence AND temporary artifacts, never modifying old evidence.
foreach($name in @('Run-Checks.ps1','Run-Regressions.ps1')) {
    $script=[IO.File]::ReadAllText("$root\Validation\Task002\$name")
    $script=$script.Replace('$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot ''..\..''))',('$root='''+$root+''''))
    $script=$script.Replace('20261130132116','20261130134513').Replace('contoso-task002-','contoso-task003-')
    $script=$script.Replace('contoso-task003-checks','contoso-task003-notification-checks')
    $script=$script.Replace('$PSScriptRoot\NotificationChecks.cs',"$root\Validation\Task002\NotificationChecks.cs")
    $adapted=Join-Path $env:TEMP "contoso-task003-adapted-$name"
    [IO.File]::WriteAllText($adapted,$script)
    # Original scripts use exit; isolate them so both suites always run.
    & (Get-Process -Id $PID).Path -NoProfile -File $adapted
    if($LASTEXITCODE) {throw "Regression runner failed: $name"}
}
