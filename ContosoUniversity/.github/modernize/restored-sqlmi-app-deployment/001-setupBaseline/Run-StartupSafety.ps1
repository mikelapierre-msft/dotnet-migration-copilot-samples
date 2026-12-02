param([Parameter(Mandatory=$true)][string]$Snapshot)
$ErrorActionPreference='Stop'
$out=Join-Path $PSScriptRoot 'startup-results'
[IO.Directory]::CreateDirectory($out) | Out-Null
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
$exe=Join-Path $out 'StartupSafety.exe'
$sources=@((Join-Path $PSScriptRoot 'StartupSafetyStubs.cs'),(Join-Path $Snapshot 'Global.asax.cs'),(Join-Path $Snapshot 'Data\DbInitializer.cs'))
$sources+=@(Get-ChildItem (Join-Path $Snapshot 'Models') -Filter '*.cs' -File | ForEach-Object {$_.FullName})
$compile=@(& $compiler /noconfig /nologo /target:exe /langversion:latest "/out:$exe" /r:mscorlib.dll /r:System.dll /r:System.Core.dll /r:System.ComponentModel.DataAnnotations.dll @sources 2>&1)
$code=$LASTEXITCODE
[IO.File]::WriteAllLines((Join-Path $out 'compile.log'),[string[]]$compile)
$compile | Write-Output
if($code){exit $code}
$output=@(& $exe 2>&1)
$code=$LASTEXITCODE
[IO.File]::WriteAllLines((Join-Path $out 'startup-red.log'),[string[]]$output)
$output | Write-Output
@{snapshot=$Snapshot;startedFrom='Unmodified frozen source compiled with fail-fast in-memory stubs; no web/EF/SQL binaries';exitCode=$code;endedAt=(Get-Date).ToUniversalTime().ToString('o')} |
    ConvertTo-Json | Set-Content -LiteralPath (Join-Path $out 'run.json') -Encoding UTF8
exit $code
