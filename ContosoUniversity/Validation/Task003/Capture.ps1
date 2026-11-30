param([ValidateSet('baseline','candidate')][string]$Label='baseline')
$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130134513'
$prior=Join-Path $root '.github\modernize\code-migration\20261130113118'
if($Label -eq 'baseline' -and (Test-Path "$evidence\baseline-hashes.json")) {throw 'Never overwrite baseline'}
$sandbox=Join-Path $env:TEMP "contoso-task003-$Label"
[IO.Directory]::CreateDirectory($sandbox) | Out-Null
$identities=@(Get-ChildItem "$root\bin" -File -Filter '*.dll' | ForEach-Object {
    try {$identity=[Reflection.AssemblyName]::GetAssemblyName($_.FullName).FullName}
    catch [BadImageFormatException] {$identity='native'}
    [IO.File]::Copy($_.FullName,(Join-Path $sandbox $_.Name),$true)
    @{file=$_.Name;identity=$identity;sha256=(Get-FileHash $_.FullName).Hash}
})
[IO.File]::WriteAllText("$evidence\$Label-output-identities.json",($identities|ConvertTo-Json -Depth 5))
$runtime=([xml][IO.File]::ReadAllText("$root\Web.config")).configuration.runtime.OuterXml
[IO.File]::WriteAllText("$sandbox\BaselineAssemblyScan.exe.config",("<configuration>"+$runtime+"</configuration>"))
$compiler='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Current\Bin\Roslyn\csc.exe'
& $compiler /nologo /target:exe "/out:$sandbox\BaselineAssemblyScan.exe" /r:System.Xml.Linq.dll "$prior\BaselineAssemblyScan.cs"
if($LASTEXITCODE) {exit $LASTEXITCODE}
$output=@(& "$sandbox\BaselineAssemblyScan.exe" 2>&1)
[IO.File]::WriteAllLines("$evidence\$Label-assembly-checks.log",[string[]]$output)
$output | Where-Object {$_ -notlike 'RESOLVE *' -and $_ -notlike 'LOAD *'} | Write-Output
$files=@(Get-ChildItem $root -Recurse -File | Where-Object {
    $_.FullName.Substring($root.Length+1) -notmatch '^(\.git|\.github|packages|bin|obj|Validation)\\' -and
    $_.Extension -in @('.cs','.cshtml','.config','.csproj','.sln','.js')
})
$hashes=@(foreach($file in $files) {
    $relative=$file.FullName.Substring($root.Length+1)
    if($Label -eq 'baseline') {
        $dest=Join-Path "$sandbox\source" $relative
        [IO.Directory]::CreateDirectory((Split-Path $dest)) | Out-Null
        [IO.File]::Copy($file.FullName,$dest,$true)
    }
    @{file=$relative;sha256=(Get-FileHash $file.FullName).Hash}
})
[IO.File]::WriteAllText("$evidence\$Label-hashes.json",($hashes|ConvertTo-Json -Depth 5))
if($Label -eq 'baseline') {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::CreateFromDirectory("$sandbox\source","$evidence\baseline-source.zip")
}
# Reuse the exhaustive framework reducer without altering old scripts/evidence.
$closure=[IO.File]::ReadAllText("$prior\Check-Closure.ps1").Replace('$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot ''..\..\..\..''))',('$root = '''+$root+''''))
$closure=$closure.Replace('"$PSScriptRoot\',('"'+$evidence+'\'))
& ([scriptblock]::Create($closure)) -Label $Label
