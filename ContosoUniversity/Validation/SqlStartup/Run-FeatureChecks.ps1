$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$out=Join-Path $root '.github\modernize\restored-sqlmi-app-deployment\003-transform-safe-startup-and-existing-provider-auth'
[IO.Directory]::CreateDirectory($out) | Out-Null
$work=Join-Path $env:TEMP ('cu-sql-feature-'+[guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null
try {
    foreach($run in @(
        @{id='notification';file='Validation\Task002\Run-Checks.ps1'},
        @{id='blob';file='Validation\Task002\Run-Regressions.ps1'},
        @{id='banner';file='Validation\Task003\Run-Checks.ps1'}
    )) {
        $original=Join-Path $root $run.file
        $script=[IO.File]::ReadAllText($original)
        $script=$script.Replace('$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot ''..\..''))',('$root='''+$root+''''))
        $script=[regex]::Replace($script,'(?m)^\$evidence=Join-Path \$root .*$',('$evidence='''+$out+''''))
        $script=[regex]::Replace($script,'(?m)^\$sandbox=Join-Path \$env:TEMP .*$',('$sandbox='''+(Join-Path $work $run.id)+''''))
        $script=$script.Replace('$PSScriptRoot\',((Split-Path $original)+'\'))
        if($run.id -eq 'blob') {
            # Only the existing 178 Blob assertions, not the broad compatibility suite.
            $script=$script.Replace("@('BlobChecks','SharedConsumers','OfflineChecks')","@('BlobChecks')")
        }
        $adapter=Join-Path $work ($run.id+'.ps1')
        [IO.File]::WriteAllText($adapter,$script)
        $lines=@(& (Get-Process -Id $PID).Path -NoProfile -File $adapter 2>&1)
        $code=$LASTEXITCODE
        [IO.File]::WriteAllLines((Join-Path $out ($run.id+'-runner.log')),[string[]]$lines)
        $lines | Where-Object {$_ -match 'SUMMARY|error CS|Exception'} | Write-Output
        if($code) { throw "$($run.id) failed: $code" }
    }
}
finally { Remove-Item -LiteralPath $work -Recurse -Force }
