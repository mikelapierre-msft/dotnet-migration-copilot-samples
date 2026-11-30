param([ValidateSet('baseline','candidate')][string]$Label='baseline')
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130132116'
if($Label -eq 'baseline' -and (Test-Path "$evidence\baseline-hashes.json")) { throw 'Baseline already captured; refusing to overwrite evidence.' }
$prior=Join-Path $root '.github\modernize\code-migration\20261130113118'
$sandbox=Join-Path $env:TEMP "contoso-task002-$Label"
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$identities=@(Get-ChildItem "$root\bin" -File -Filter '*.dll' | ForEach-Object {
    try { $identity=[Reflection.AssemblyName]::GetAssemblyName($_.FullName).FullName }
    catch [BadImageFormatException] { $identity='native' }
    [IO.File]::Copy($_.FullName,(Join-Path $sandbox $_.Name),$true)
    @{file=$_.Name;identity=$identity;sha256=(Get-FileHash $_.FullName -Algorithm SHA256).Hash}
})
[IO.File]::WriteAllText("$evidence\$Label-output-identities.json",($identities|ConvertTo-Json -Depth 5))
$runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
[IO.File]::WriteAllText("$sandbox\BaselineAssemblyScan.exe.config",("<configuration>"+$runtime+"</configuration>"))
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
& $compiler /nologo /target:exe "/out:$sandbox\BaselineAssemblyScan.exe" /r:System.Xml.Linq.dll "$prior\BaselineAssemblyScan.cs"
if($LASTEXITCODE) { exit $LASTEXITCODE }
$output=@(& "$sandbox\BaselineAssemblyScan.exe" 2>&1)
[IO.File]::WriteAllLines("$evidence\$Label-assembly-checks.log",[string[]]$output)
$output | Where-Object {$_ -notlike 'RESOLVE *' -and $_ -notlike 'LOAD *'} | Write-Output
$files=@('ContosoUniversity.csproj','packages.config','Web.config','Global.asax.cs','Models\Notification.cs',
    'Controllers\BaseController.cs','Controllers\NotificationsController.cs','Controllers\StudentsController.cs',
    'Controllers\CoursesController.cs','Controllers\InstructorsController.cs','Controllers\DepartmentsController.cs',
    'Views\Shared\_Layout.cshtml','Views\Notifications\Index.cshtml','Scripts\notifications.js',
    'Services\NotificationService.cs','Services\AzureClientConfiguration.cs','Services\BlobTeachingMaterialStore.cs',
    'Services\TeachingMaterialReference.cs','Services\TeachingMaterialWorkflow.cs')
$files+=@(Get-ChildItem "$root\Data" -File -Recurse | ForEach-Object {$_.FullName.Substring($root.Length+1)})
$hashes=@(foreach($file in $files) {
    $dest=Join-Path "$sandbox\source" $file
    [IO.Directory]::CreateDirectory((Split-Path $dest)) | Out-Null
    [IO.File]::Copy((Join-Path $root $file),$dest,$true)
    @{file=$file;sha256=(Get-FileHash (Join-Path $root $file)).Hash}
})
[IO.File]::WriteAllText("$evidence\$Label-hashes.json",($hashes|ConvertTo-Json -Depth 5))
if($Label -eq 'baseline') {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory("$sandbox\source","$evidence\baseline-source.zip")
}
# Reuse the proven packages.config framework reducer without editing prior evidence.
# ScriptBlock path replacement needs quoted literals in standalone occurrences.
$closure=[IO.File]::ReadAllText("$prior\Check-Closure.ps1").Replace('$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ''..\..\..\..''))',('$root = '''+$root+''''))
$closure=$closure.Replace('"$PSScriptRoot\',('"'+$evidence+'\'))
& ([scriptblock]::Create($closure)) -Label $Label
