$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130132116'
$prior=Join-Path $root '.github\modernize\code-migration\20261130113118'
$sandbox=Join-Path $env:TEMP 'contoso-task002-regressions'
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$references=@(); $featureReferences=@()
foreach($dll in (Get-ChildItem "$root\bin" -File -Filter '*.dll')) {
    try { [void][Reflection.AssemblyName]::GetAssemblyName($dll.FullName) }
    catch [BadImageFormatException] {continue}
    [IO.File]::Copy($dll.FullName,(Join-Path $sandbox $dll.Name),$true)
    $references+="/r:$($dll.FullName)"
    if($dll.Name -notmatch '^(ContosoUniversity|Microsoft\.EntityFrameworkCore).*\.dll$') { $featureReferences+="/r:$($dll.FullName)" }
}
$runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
# The old Blob harness substitutes its SQL/base boundary. Adapt ONLY that test stub
# in temporary memory for the new awaited helper; original task001 files stay untouched.
$stub=[IO.File]::ReadAllText("$root\Validation\Task001\ControllerStubs.cs")
$stub=$stub.Replace('protected void SendEntityNotification(string type,string id,string title,EntityOperation operation) {++Notifications;}',
    'protected System.Threading.Tasks.Task SendEntityNotificationAsync(string type,string id,string title,EntityOperation operation) {++Notifications;return System.Threading.Tasks.Task.CompletedTask;}')
[IO.File]::WriteAllText("$sandbox\ControllerStubs.cs",$stub)
$sources=@("$root\Validation\Task001\BlobChecks.cs","$sandbox\ControllerStubs.cs","$root\Controllers\CoursesController.cs",
    "$root\Services\AzureClientConfiguration.cs","$root\Services\TeachingMaterialReference.cs",
    "$root\Services\BlobTeachingMaterialStore.cs","$root\Services\TeachingMaterialWorkflow.cs")
$sources+=@(Get-ChildItem "$root\Models" -Filter '*.cs' -File | ForEach-Object {$_.FullName})
$compile=@(& $compiler /nologo /target:exe /define:TRACE /langversion:latest "/out:$sandbox\BlobChecks.exe" /r:System.Configuration.dll /r:System.ComponentModel.DataAnnotations.dll /r:System.Web.dll /r:System.Web.Abstractions.dll /r:System.Web.Routing.dll /r:System.Xml.Linq.dll /r:System.Net.Http.dll @featureReferences @sources 2>&1)
$exit=$LASTEXITCODE
[IO.File]::WriteAllLines("$evidence\blob-regression-compile.log",[string[]]$compile)
$compile | Write-Output
if($exit) {exit $exit}
foreach($exe in @('BlobChecks','SharedConsumers','OfflineChecks')) {
    [IO.File]::WriteAllText("$sandbox\$exe.exe.config",("<configuration>"+$runtime+"</configuration>"))
    if($exe -eq 'SharedConsumers') {
        & $compiler /nologo /target:exe "/out:$sandbox\$exe.exe" "$prior\SharedConsumers.cs"
        if($LASTEXITCODE) {exit $LASTEXITCODE}
    }
    if($exe -eq 'OfflineChecks') {
        $compile=@(& $compiler /nologo /target:exe /langversion:latest "/out:$sandbox\$exe.exe" /r:System.Data.dll /r:System.Xml.Linq.dll /r:System.Net.Http.dll @references "$prior\OfflineChecks.cs" 2>&1)
        $exit=$LASTEXITCODE
        [IO.File]::WriteAllLines("$evidence\isolated-compile.log",[string[]]$compile)
        $compile | Write-Output
        if($exit) {exit $exit}
    }
    $output=@(& "$sandbox\$exe.exe" $root 2>&1)
    $exit=$LASTEXITCODE
    [IO.File]::WriteAllLines("$evidence\$exe-regression.log",[string[]]$output)
    $output | Where-Object {$_ -notlike 'RESOLVE *'} | Write-Output
    if($exe -ne 'OfflineChecks' -and $exit) {exit $exit}
    # OfflineChecks intentionally returns1 for inherited assembly gaps; assert its
    # bounded check summary independently and compare whole-app gaps in differential.
    if($exe -eq 'OfflineChecks' -and ($output -join "`n") -notmatch 'SUMMARY checks=\d+ passed=\d+ failed=0') {
        throw 'Isolated compatibility assertion summary did not pass.'
    }
}
exit 0
