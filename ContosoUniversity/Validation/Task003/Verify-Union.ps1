$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130134513'
$original=Join-Path $root '.github\modernize\code-migration\20261130113118'
$backup=Join-Path $env:TEMP 'contoso-task003-baseline\source'
if(!(Test-Path $backup)) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory("$evidence\baseline-source.zip",$backup)
}
$candidate=Get-Content "$evidence\closure-candidate.json" -Raw|ConvertFrom-Json
$baseline=Get-Content "$evidence\closure-baseline.json" -Raw|ConvertFrom-Json
$originalGraph=Get-Content "$original\closure-baseline.json" -Raw|ConvertFrom-Json
$checks=[Collections.Generic.List[object]]::new()
function Check([string]$name,[bool]$ok) {$checks.Add(@{name=$name;passed=$ok})}
function Closure([string[]]$roots) {
    $seen=@{};$q=[Collections.Generic.Queue[string]]::new()
    foreach($r in $roots) {$q.Enqueue($r)}
    while($q.Count) {
        $id=$q.Dequeue()
        if($seen.ContainsKey($id)) {continue}
        $seen[$id]=$true
        foreach($e in @($candidate.edges|Where-Object {$_.from -eq $id})) {$q.Enqueue($e.to)}
    }
    return $seen
}
# Derive ALL changed package roots relative to ORIGINAL, not the last task or a
# handpicked first-error SDK graph. Include every original SDK-fix change.
$roots=@($candidate.nodes|Where-Object {
    $node=$_
    $old=@($originalGraph.nodes|Where-Object {$_.pinned -and $_.id -eq $node.id})
    $node.pinned -and ($old.Count -eq 0 -or $old[0].version -ne $node.version)
}|ForEach-Object {$_.id})
$canonical=Get-Content "$original\candidate-changes.json" -Raw|ConvertFrom-Json
foreach($p in $canonical.packageChanges) {Check "Original SDK fix included in union roots $($p.id)" ($p.id -in $roots)}
foreach($id in @('Azure.Messaging.ServiceBus','Azure.Core.Amqp','Microsoft.Azure.Amqp','Azure.Security.KeyVault.Secrets')) {
    Check "Later SDK root included $id" ($id -in $roots)
}
$union=Closure $roots
$incremental=Closure @('Azure.Security.KeyVault.Secrets')
$unionNodes=@($candidate.nodes|Where-Object {$union.ContainsKey($_.id)})
$unionEdges=@($candidate.edges|Where-Object {$union.ContainsKey($_.from)})
$incrementalNodes=@($candidate.nodes|Where-Object {$incremental.ContainsKey($_.id)})
$incrementalEdges=@($candidate.edges|Where-Object {$incremental.ContainsKey($_.from)})
foreach($n in $unionNodes) {
    Check "UNION pinned and full metadata/payload $($n.id)" ($n.pinned -and !$n.missing -and $n.nupkgPresent)
    Check "UNION current nuspec matches graph $($n.id)" ((Get-FileHash $n.nuspec).Hash -eq $n.nuspecSHA256)
}
foreach($e in $unionEdges) {Check "UNION applicable range $($e.from) -> $($e.to) $($e.range)" $e.valid}
Check 'No introduced package/range issue versus original' (@($candidate.issues|Where-Object {$_ -notin $originalGraph.issues}).Count -eq 0)
Check 'No introduced package/range issue versus task003 baseline' (@($candidate.issues|Where-Object {$_ -notin $baseline.issues}).Count -eq 0)
Check 'All HintPaths exist' (@($candidate.hintPaths|Where-Object {!$_.exists}).Count -eq 0)
$nuget='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\NuGet'
Add-Type -Path "$nuget\NuGet.Frameworks.dll"
$framework=[NuGet.Frameworks.NuGetFramework]::ParseFolder('net48')
$reducer=[NuGet.Frameworks.FrameworkReducer]::new()
[xml]$project=[IO.File]::ReadAllText("$root\ContosoUniversity.csproj")
[xml]$oldProject=[IO.File]::ReadAllText("$backup\ContosoUniversity.csproj")
$refs=@($project.SelectNodes("//*[local-name()='Reference']"))
$oldRefs=@($oldProject.SelectNodes("//*[local-name()='Reference']"))
$assets=[Collections.Generic.List[object]]::new()
foreach($n in ($unionNodes|Sort-Object id)) {
    $lib="$root\packages\$($n.id).$($n.version)\lib"
    $fs=[Collections.Generic.List[NuGet.Frameworks.NuGetFramework]]::new()
    foreach($d in @(Get-ChildItem $lib -Directory)) {$fs.Add([NuGet.Frameworks.NuGetFramework]::ParseFolder($d.Name))}
    $nearest=$reducer.GetNearest($framework,$fs)
    Check "UNION compatible asset group $($n.id)" ($null -ne $nearest)
    if(!$nearest) {continue}
    $folder=$nearest.GetShortFolderName()
    if($n.id -eq 'Microsoft.Bcl.AsyncInterfaces') {
        $actual=@($refs|Where-Object {$_.Include -eq $n.id})[0]
        $old=@($oldRefs|Where-Object {$_.Include -eq $n.id})[0]
        $actualFolder=Split-Path (Split-Path $actual.HintPath) -Leaf
        Check 'Preserved AsyncInterfaces asset compatible and unchanged' (
            [NuGet.Frameworks.DefaultCompatibilityProvider]::Instance.IsCompatible($framework,[NuGet.Frameworks.NuGetFramework]::ParseFolder($actualFolder)) -and
            $actual.OuterXml -ceq $old.OuterXml)
        [xml]$spec=[IO.File]::ReadAllText($n.nuspec)
        $deps=@{}
        foreach($g in @($spec.SelectNodes("//*[local-name()='dependencies']/*[local-name()='group']"))) {
            $f=[NuGet.Frameworks.NuGetFramework]::Parse($g.targetFramework).GetShortFolderName()
            $deps[$f]=(@($g.SelectNodes("*[local-name()='dependency']")|ForEach-Object {"$($_.id)|$($_.version)"}|Sort-Object)-join ';')
        }
        Check 'Preserved AsyncInterfaces asset obligations same as nearest' ($deps[$folder] -ceq $deps[$actualFolder])
        $folder=$actualFolder
    }
    if($n.id -eq 'System.ValueTuple') {
        Check 'ValueTuple Framework implementation and facade exercised freshly' (
            [IO.File]::ReadAllText("$evidence\OfflineChecks-regression.log").Contains('PASS ValueTuple net48 Framework implementation and facade ONLY'))
        $assets.Add(@{package=$n.id;frameworkProvided=$true;group=$folder})
        continue
    }
    foreach($dll in @(Get-ChildItem "$lib\$folder" -Filter '*.dll' -File)) {
        $identity=[Reflection.AssemblyName]::GetAssemblyName($dll.FullName)
        $matching=@($refs|Where-Object {($_.Include -split ',')[0] -eq $identity.Name})
        Check "UNION exact selected compatible HintPath $($identity.Name)" ($matching.Count -eq 1 -and
            [IO.Path]::GetFullPath((Join-Path $root $matching[0].HintPath)) -ieq $dll.FullName)
        Check "UNION CopyLocal $($identity.Name)" ($matching.Count -eq 1 -and $matching[0].Private -eq 'True')
        $same=(Get-FileHash "$root\bin\$($dll.Name)").Hash -eq (Get-FileHash $dll.FullName).Hash
        Check "UNION exact output package bytes $($identity.Name)" $same
        $assets.Add(@{package=$n.id;version=$n.version;dependencyGroup=$n.group;libGroup=$folder;
            identity=$identity.FullName;assembly=$identity.Name;outputHashMatches=$same;sha256=(Get-FileHash $dll.FullName).Hash})
    }
}
$scan=Get-Content "$evidence\candidate-assembly-checks.log"
$originalScan=Get-Content "$original\baseline-assembly-checks.log"
$baseScan=Get-Content "$evidence\baseline-assembly-checks.log"
$unresolved=@($scan|Where-Object {$_ -like 'UNRESOLVED *'})
$originalUnresolved=@($originalScan|Where-Object {$_ -like 'UNRESOLVED *'})
$baseUnresolved=@($baseScan|Where-Object {$_ -like 'UNRESOLVED *'})
Check 'No introduced unresolved assembly versus original' (@($unresolved|Where-Object {$_ -notin $originalUnresolved}).Count -eq 0)
Check 'No introduced unresolved assembly versus task003 baseline' (@($unresolved|Where-Object {$_ -notin $baseUnresolved}).Count -eq 0)
Check 'Whole-app no private binding-policy/load issue' (@($scan|Where-Object {$_ -match '^(BINDING_ISSUE|LOAD_FAIL) '}).Count -eq 0)
$unionAssemblyNames=@($assets|Where-Object {!$_.frameworkProvided}|ForEach-Object {$_.assembly})
$unionResolved=@($scan|Where-Object {$_ -match '^RESOLVE (\S+) ->' -and $Matches[1] -in $unionAssemblyNames})
$unionUnresolved=@($unresolved|Where-Object {$_ -match '^UNRESOLVED (\S+) ->' -and $Matches[1] -in $unionAssemblyNames})
Check 'UNION every assembly reference resolves under actual redirects' ($unionUnresolved.Count -eq 0)
[xml]$web=[IO.File]::ReadAllText("$root\Web.config")
[xml]$oldWeb=[IO.File]::ReadAllText("$backup\Web.config")
Check 'All runtime redirects/config unchanged versus task003 baseline' ($web.configuration.runtime.OuterXml -ceq $oldWeb.configuration.runtime.OuterXml)
Check 'SQL connection strings untouched' ($web.configuration.connectionStrings.OuterXml -ceq $oldWeb.configuration.connectionStrings.OuterXml)
foreach($r in @($web.configuration.runtime.assemblyBinding.dependentAssembly)) {
    $path="$root\bin\$($r.assemblyIdentity.name).dll"
    if(Test-Path $path) {
        $identity=[Reflection.AssemblyName]::GetAssemblyName($path)
        Check "Actual redirect assembly identity $($identity.Name)" (
            $identity.Version.ToString() -eq $r.bindingRedirect.newVersion -and
            (($identity.GetPublicKeyToken()|ForEach-Object {$_.ToString('x2')})-join '') -eq $r.assemblyIdentity.publicKeyToken)
    }
}
# Enforce task003's surgical boundary independently of behavior tests.
[xml]$pins=[IO.File]::ReadAllText("$root\packages.config")
[xml]$oldPins=[IO.File]::ReadAllText("$backup\packages.config")
foreach($p in $oldPins.packages.package) {
    $match=@($pins.packages.package|Where-Object {$_.id -eq $p.id})
    Check "All existing pins unchanged $($p.id)" ($match.Count -eq 1 -and $match[0].OuterXml -ceq $p.OuterXml)
}
Check 'Only KeyVault4.6.0 added pin' ($pins.packages.package.Count -eq $oldPins.packages.package.Count+1 -and
    @($pins.packages.package|Where-Object {$_.id -eq 'Azure.Security.KeyVault.Secrets' -and $_.version -eq '4.6.0'}).Count -eq 1)
foreach($n in @($originalGraph.nodes|Where-Object {$_.id -match '^Microsoft\.(Data\.SqlClient|EntityFrameworkCore)'})) {
    $match=@($candidate.nodes|Where-Object {$_.id -eq $n.id})
    Check "SQL package versus ORIGINAL $($n.id)" ($match.Count -eq 1 -and $match[0].version -eq $n.version)
}
foreach($r in $oldRefs) {
    $match=@($refs|Where-Object {$_.Include -eq $r.Include})
    Check "All existing references preserved $($r.Include)" ($match.Count -eq 1 -and $match[0].OuterXml -ceq $r.OuterXml)
}
Check 'Exactly one new reference' ($refs.Count -eq $oldRefs.Count+1)
foreach($doc in @($project,$oldProject)) {
    foreach($node in @($doc.SelectNodes("//*[local-name()='Reference']")|Where-Object {$_.Include -eq 'Azure.Security.KeyVault.Secrets'})) {[void]$node.ParentNode.RemoveChild($node)}
    foreach($node in @($doc.SelectNodes("//*[local-name()='Compile']")|Where-Object {$_.Include -eq 'Services\DemoBannerService.cs'})) {[void]$node.ParentNode.RemoveChild($node)}
}
Check 'Entire project preserved except banner compile/reference items' ($project.OuterXml -ceq $oldProject.OuterXml)
Check 'net48 classic MVC5 Windows project target preserved' (
    !$project.Project.Sdk -and $project.Project.PropertyGroup.TargetFrameworkVersion -contains 'v4.8' -and
    @($refs|Where-Object {$_.Include -like 'System.Web.Mvc, Version=5.2.9.0,*'}).Count -eq 1 -and
    $project.Project.PropertyGroup.IISExpressWindowsAuthentication -contains 'enabled')
foreach($setting in @($oldWeb.configuration.appSettings.add)) {
    $match=@($web.configuration.appSettings.add|Where-Object {$_.key -eq $setting.key})
    Check "All previous app settings unchanged $($setting.key)" ($match.Count -eq 1 -and $match[0].OuterXml -ceq $setting.OuterXml)
}
Check 'Exactly two minimal nonsecret keys' (
    $web.configuration.appSettings.add.Count -eq $oldWeb.configuration.appSettings.add.Count+2 -and
    @($web.configuration.appSettings.add|Where-Object {$_.key -eq 'KeyVaultUri' -and $_.value -eq ''}).Count -eq 1 -and
    @($web.configuration.appSettings.add|Where-Object {$_.key -eq 'DemoBannerSecretName' -and $_.value -ceq 'DemoBanner'}).Count -eq 1)
# Normalize ONLY the two new settings/comment; every other config byte protected.
$nowWeb=[IO.File]::ReadAllText("$root\Web.config")
$nowWeb=[regex]::Replace($nowWeb,'(?m)^    <!-- Direct SDK demonstration only; configure an existing stage-specific vault\. -->\r?\n','')
$nowWeb=[regex]::Replace($nowWeb,'(?m)^    <add key="(?:KeyVaultUri|DemoBannerSecretName)" value="[^"]*" />\r?\n','')
Check 'All config bytes except two nonsecret settings/comment untouched' ($nowWeb -ceq [IO.File]::ReadAllText("$backup\Web.config"))
$allowed=@('ContosoUniversity.csproj','packages.config','Web.config','Controllers\HomeController.cs','Views\Home\Index.cshtml')
foreach($h in @(Get-Content "$evidence\baseline-hashes.json" -Raw|ConvertFrom-Json)) {
    if($h.file -notin $allowed) {Check "Protected source bytes $($h.file)" ((Get-FileHash "$root\$($h.file)").Hash -eq $h.sha256)}
}
foreach($h in @(Get-Content "$original\baseline-hashes.json" -Raw|ConvertFrom-Json|Where-Object {$_.path -match '^ContosoUniversity\\(Global\.asax\.cs|Data\\)'})) {
    Check "SQL/startup bytes versus ORIGINAL $($h.path)" ((Get-FileHash (Join-Path (Split-Path $root) $h.path)).Hash -eq $h.sha256)
}
$oldHome=[IO.File]::ReadAllText("$backup\Controllers\HomeController.cs")
$homeSource=[IO.File]::ReadAllText("$root\Controllers\HomeController.cs")
Check 'All non-Index Home actions byte-equivalent' ($homeSource.Substring($homeSource.IndexOf('        public ActionResult About()')) -ceq $oldHome.Substring($oldHome.IndexOf('        public ActionResult About()')))
$oldView=[IO.File]::ReadAllText("$backup\Views\Home\Index.cshtml")
$view=[IO.File]::ReadAllText("$root\Views\Home\Index.cshtml")
$normalizedView=[regex]::Replace($view,'(?m)^@model .*\r?\n','')
$normalizedView=[regex]::Replace($normalizedView,'(?s)<div class="alert alert-info" role="status">.*?</div>\r?\n\r?\n','')
Check 'Entire original home markup/navigation retained' ($normalizedView -ceq $oldView)
$build=[IO.File]::ReadAllText("$evidence\build.log")
Check 'Final Windows rebuild output clean' ($build.Contains('ContosoUniversity ->') -and $build -notmatch '(?im)\b(warning|error)\b|MSB3277|MSB3247')
$fail=@($checks|Where-Object {!$_.passed})
$result=[ordered]@{
    decision=if($fail.Count){'FAIL'}else{'PASS-local-offline-union-and-preservation'}
    checkCount=$checks.Count;passed=$checks.Count-$fail.Count;failed=$fail.Count;checks=$checks
    original=@{pins=$originalGraph.explicitPinCount;nodes=$originalGraph.nodeCount;edges=$originalGraph.edgeCount;unresolved=$originalUnresolved.Count}
    preTask003=@{pins=$baseline.explicitPinCount;nodes=$baseline.nodeCount;edges=$baseline.edgeCount;unresolved=$baseUnresolved.Count}
    candidate=@{pins=$candidate.explicitPinCount;nodes=$candidate.nodeCount;edges=$candidate.edgeCount;unresolved=$unresolved.Count}
    union=@{roots=$roots;nodeCount=$unionNodes.Count;edgeCount=$unionEdges.Count;nodes=$unionNodes;edges=$unionEdges;
        assets=$assets;privateAssemblyCount=$unionAssemblyNames.Count;resolvedAssemblyEdgeCount=$unionResolved.Count;unresolved=$unionUnresolved}
    incrementalKeyVault=@{nodeCount=$incrementalNodes.Count;edgeCount=$incrementalEdges.Count;nodes=$incrementalNodes;edges=$incrementalEdges;
        newlyAddedPackages=@('Azure.Security.KeyVault.Secrets');newDirectRanges=4}
    inheritedPackageIssues=$candidate.issues;inheritedAssemblyGaps=$unresolved;unknownMetadataSubgraphs=$candidate.unexpandedCount
    limits='Full changed UNION closure, not full-app closure. Original immutable graph/assembly baseline reused for comparison; candidate freshly captured. Five inherited missing pins/four unknown metadata subgraphs outside union. No Azure/SQL/startup/token calls.'
}
[IO.File]::WriteAllText("$evidence\union.json",($result|ConvertTo-Json -Depth 20))
Write-Output "UNION decision=$($result.decision) checks=$($checks.Count) passed=$($checks.Count-$fail.Count) failed=$($fail.Count)"
Write-Output "UNION=$($unionNodes.Count) pins/$($unionEdges.Count) ranges/$($unionAssemblyNames.Count) private assemblies/$($unionResolved.Count) resolved edges; incremental KeyVault=$($incrementalNodes.Count) pins/$($incrementalEdges.Count) ranges; whole-app unresolved $($originalUnresolved.Count)->$($baseUnresolved.Count)->$($unresolved.Count)"
$fail|ConvertTo-Json -Depth 5|Write-Output
if($fail.Count) {exit 1}
