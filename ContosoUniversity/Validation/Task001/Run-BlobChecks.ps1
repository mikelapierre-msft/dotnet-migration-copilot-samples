$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130121507'
[IO.Directory]::CreateDirectory($evidence) | Out-Null
$sandbox=Join-Path $env:TEMP 'contoso-20261130121507-blob'
if(Test-Path $sandbox) { Remove-Item $sandbox -Recurse -Force }
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$references=@()
foreach($dll in (Get-ChildItem "$root\bin" -File -Filter '*.dll')) {
    try { [void][Reflection.AssemblyName]::GetAssemblyName($dll.FullName) }
    catch [BadImageFormatException] {continue}
    [IO.File]::Copy($dll.FullName,(Join-Path $sandbox $dll.Name))
    # Compile unchanged production Blob/controller/model SOURCES, not the application startup/base.
    if($dll.Name -notmatch '^(ContosoUniversity|Microsoft\.EntityFrameworkCore).*\.dll$') { $references+="/r:$($dll.FullName)" }
}
$runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
[IO.File]::WriteAllText("$sandbox\BlobChecks.exe.config",("<configuration>"+$runtime+"</configuration>"))
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
$sources=@("$PSScriptRoot\BlobChecks.cs","$PSScriptRoot\ControllerStubs.cs","$root\Controllers\CoursesController.cs",
    "$root\Services\AzureClientConfiguration.cs","$root\Services\TeachingMaterialReference.cs",
    "$root\Services\BlobTeachingMaterialStore.cs","$root\Services\TeachingMaterialWorkflow.cs")
$sources+=@(Get-ChildItem "$root\Models" -Filter '*.cs' -File | ForEach-Object {$_.FullName})
$compile=@(& $compiler /nologo /target:exe /define:TRACE /langversion:latest "/out:$sandbox\BlobChecks.exe" /r:System.Configuration.dll /r:System.ComponentModel.DataAnnotations.dll /r:System.Web.dll /r:System.Web.Abstractions.dll /r:System.Web.Routing.dll /r:System.Xml.Linq.dll /r:System.Net.Http.dll @references @sources 2>&1)
$exit=$LASTEXITCODE
[IO.File]::WriteAllLines("$evidence\blob-compile.log",[string[]]$compile)
$compile | Write-Output
if($exit) {exit $exit}
$output=@(& "$sandbox\BlobChecks.exe" $root 2>&1)
$exit=$LASTEXITCODE
[IO.File]::WriteAllLines("$evidence\blob-checks.log",[string[]]$output)
$output | Write-Output
exit $exit
