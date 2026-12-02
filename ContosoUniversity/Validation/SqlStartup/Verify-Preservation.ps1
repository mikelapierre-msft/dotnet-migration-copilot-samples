$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$baseline=Join-Path $root '.github\modernize\restored-sqlmi-app-deployment\001-setupBaseline'
$out=Join-Path $root '.github\modernize\restored-sqlmi-app-deployment\003-transform-safe-startup-and-existing-provider-auth'
$snapshot=(Get-Content "$baseline\snapshot-info.json" -Raw | ConvertFrom-Json).snapshot
$fingerprints=Get-Content "$baseline\critical-fingerprints.json" -Raw | ConvertFrom-Json
$intentional=@('ContosoUniversity.csproj','Data/DbInitializer.cs','Data/SchoolContext.cs','Data/SchoolContextFactory.cs','Global.asax.cs','Web.config')
$verified=0
foreach($file in $fingerprints.files) {
    if($file.path -in $intentional) { continue }
    if((Get-FileHash (Join-Path $root $file.path)).Hash -ne $file.sha256) { throw "Preservation mismatch: $($file.path)" }
    $verified++
}
$original=[xml][IO.File]::ReadAllText("$snapshot\ContosoUniversity.csproj")
$candidate=[xml][IO.File]::ReadAllText("$root\ContosoUniversity.csproj")
if (($original.Project.ItemGroup.Reference.OuterXml -join '') -cne ($candidate.Project.ItemGroup.Reference.OuterXml -join '')) { throw 'Reference changes' }
if ($candidate.SelectSingleNode('//*[local-name()="TargetFrameworkVersion"]').InnerText -cne 'v4.8') { throw 'Framework changed' }
$old=[xml][IO.File]::ReadAllText("$snapshot\Web.config")
$now=[xml][IO.File]::ReadAllText("$root\Web.config")
if($old.configuration.runtime.OuterXml -cne $now.configuration.runtime.OuterXml) { throw 'Runtime bindings changed' }
if($old.configuration.connectionStrings.OuterXml -cne $now.configuration.connectionStrings.OuterXml) { throw 'Local connection default changed' }
foreach($directory in @('Services','Models','Controllers','Views','Scripts','infra')) {
    foreach($file in Get-ChildItem (Join-Path $snapshot $directory) -File -Recurse) {
        $relative=$file.FullName.Substring($snapshot.Length+1)
        if((Get-FileHash $file.FullName).Hash -ne (Get-FileHash (Join-Path $root $relative)).Hash) { throw "Feature source changed: $relative" }
    }
}
$bundle=Join-Path (Split-Path $snapshot) 'bundle\test-cases'
$fixtures=Get-Content "$baseline\frozen-bundle-manifest.json" -Raw | ConvertFrom-Json
foreach($file in $fixtures) {
    if((Get-FileHash (Join-Path $bundle $file.path)).Hash -ne $file.sha256) { throw "Frozen fixture mismatch: $($file.path)" }
}
$transformDll='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\MSBuild\Microsoft\VisualStudio\v17.0\Web\Microsoft.Web.XmlTransform.dll'
Add-Type -Path $transformDll
$document=[Microsoft.Web.XmlTransform.XmlTransformableDocument]::new()
$document.PreserveWhitespace=$true
$document.Load("$root\Web.config")
$transform=[Microsoft.Web.XmlTransform.XmlTransformation]::new("$root\Web.Release.config")
try {
    if(!$transform.Apply($document)) { throw 'Publish-off transform failed' }
    if($document.SelectSingleNode('/configuration/appSettings/add[@key="DatabaseInitializationEnabled"]').value -cne 'false') { throw 'Published initialization is not false' }
    if($now.configuration.appSettings.add.Where({$_.key -eq 'DatabaseInitializationEnabled'}).value -cne 'true') { throw 'Local initialization opt in missing' }
}
finally { $transform.Dispose(); $document.Dispose() }
$record=[ordered]@{
    checkedAtUtc=[DateTime]::UtcNow.ToString('o')
    criticalUnchangedHashes=$verified
    recoveredFrozenFixtureHashes=$fixtures.Count
    frozenBundle=$bundle
    packageReferencesTargetBindingsAndLocalDefaultUnchanged=$true
    originalFeatureSourcesUnchanged=$true
    actualReleaseTransformInitializationOff=$true
    inheritedRuntimeLoadBlocker='Microsoft.Bcl.HashCode, Version=1.0.0.0; pinned package 1.1.1 exists but is not referenced/copied by original csproj; no dependency repair performed'
}
[IO.File]::WriteAllText("$out\preservation.json",($record | ConvertTo-Json -Depth 4))
Write-Output "Preservation: $verified unchanged critical hashes; $($fixtures.Count)/7 exact frozen fixtures; references/framework/bindings/features preserved; actual Release transform off."
