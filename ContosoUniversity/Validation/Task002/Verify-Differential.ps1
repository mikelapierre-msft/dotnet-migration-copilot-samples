$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130132116'
$backup=Join-Path $env:TEMP 'contoso-task002-baseline\source'
if(!(Test-Path $backup)) {
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    [IO.Compression.ZipFile]::ExtractToDirectory("$evidence\baseline-source.zip",$backup)
}
$baseline=Get-Content "$evidence\closure-baseline.json" -Raw | ConvertFrom-Json
$candidate=Get-Content "$evidence\closure-candidate.json" -Raw | ConvertFrom-Json
$checks=[Collections.Generic.List[object]]::new()
function Check([string]$name,[bool]$ok) { $checks.Add(@{name=$name;passed=$ok}) }
function Read-Set([string]$label,[string]$prefix) {
    @(Get-Content "$evidence\$label-assembly-checks.log" | Where-Object { $_.StartsWith($prefix) } | Sort-Object -Unique)
}
$baseUnresolved=@(Read-Set 'baseline' 'UNRESOLVED ')
$newUnresolved=@(Read-Set 'candidate' 'UNRESOLVED ')
$introducedUnresolved=@($newUnresolved | Where-Object {$_ -notin $baseUnresolved})
$newBindings=@(Read-Set 'candidate' 'BINDING_ISSUE ')
$newIssues=@($candidate.issues | Where-Object {$_ -notin $baseline.issues})
Check 'No introduced whole-app unresolved edge' ($introducedUnresolved.Count -eq 0)
Check 'No whole-app private binding-policy issue' ($newBindings.Count -eq 0)
Check 'No introduced package/range issue' ($newIssues.Count -eq 0)
Check 'No output load failure' (@(Read-Set 'candidate' 'LOAD_FAIL ').Count -eq 0)
Check 'All project HintPaths exist' (@($candidate.hintPaths | Where-Object {!$_.exists}).Count -eq 0)
[xml]$oldPins=[IO.File]::ReadAllText("$backup\packages.config")
[xml]$newPins=[IO.File]::ReadAllText("$root\packages.config")
foreach($p in $oldPins.packages.package) {
    $match=@($newPins.packages.package | Where-Object {$_.id -eq $p.id})
    Check "Existing package unchanged $($p.id)" ($match.Count -eq 1 -and $match[0].OuterXml -ceq $p.OuterXml)
}
$added=@($newPins.packages.package | Where-Object {$_.id -notin @($oldPins.packages.package.id)})
Check 'Only three added SDK packages' (($added.id|Sort-Object)-join '|' -eq 'Azure.Core.Amqp|Azure.Messaging.ServiceBus|Microsoft.Azure.Amqp')
$reachable=@{}
$queue=[Collections.Generic.Queue[string]]::new()
foreach($p in $added) { $queue.Enqueue($p.id) }
while($queue.Count) {
    $id=$queue.Dequeue()
    if($reachable.ContainsKey($id)) {continue}
    $reachable[$id]=$true
    foreach($edge in @($candidate.edges | Where-Object {$_.from -eq $id})) { $queue.Enqueue($edge.to) }
}
$sdkNodes=@($candidate.nodes | Where-Object {$reachable.ContainsKey($_.id)})
$sdkEdges=@($candidate.edges | Where-Object {$reachable.ContainsKey($_.from)})
Check 'Changed closure metadata and explicit pins' (@($sdkNodes | Where-Object {!$_.pinned -or $_.missing -or !$_.nupkgPresent}).Count -eq 0)
Check 'Changed closure all applicable ranges satisfied' (@($sdkEdges | Where-Object {!$_.valid}).Count -eq 0)
$nuget='C:\Program Files (x86)\Microsoft Visual Studio\2022\BuildTools\Common7\IDE\CommonExtensions\Microsoft\NuGet'
Add-Type -Path "$nuget\NuGet.Frameworks.dll"
$framework=[NuGet.Frameworks.NuGetFramework]::ParseFolder('net48')
$reducer=[NuGet.Frameworks.FrameworkReducer]::new()
[xml]$project=[IO.File]::ReadAllText("$root\ContosoUniversity.csproj")
[xml]$oldProject=[IO.File]::ReadAllText("$backup\ContosoUniversity.csproj")
$refs=@($project.SelectNodes("//*[local-name()='Reference']"))
$oldRefs=@($oldProject.SelectNodes("//*[local-name()='Reference']"))
$assets=[Collections.Generic.List[object]]::new()
foreach($node in ($sdkNodes|Sort-Object id)) {
    $lib="$root\packages\$($node.id).$($node.version)\lib"
    $fs=[Collections.Generic.List[NuGet.Frameworks.NuGetFramework]]::new()
    foreach($d in @(Get-ChildItem $lib -Directory)) { $fs.Add([NuGet.Frameworks.NuGetFramework]::ParseFolder($d.Name)) }
    $nearest=$reducer.GetNearest($framework,$fs)
    Check "net48 compatible lib group $($node.id)" ($null -ne $nearest)
    if(!$nearest) {continue}
    $folder=$nearest.GetShortFolderName()
    if($node.id -eq 'Microsoft.Bcl.AsyncInterfaces') {
        $actual=@($refs | Where-Object {$_.Include -eq $node.id})[0]
        $prior=@($oldRefs | Where-Object {$_.Include -eq $node.id})[0]
        $actualFolder=Split-Path (Split-Path $actual.HintPath) -Leaf
        Check 'Preserved AsyncInterfaces asset compatible/unchanged' (
            [NuGet.Frameworks.DefaultCompatibilityProvider]::Instance.IsCompatible($framework,[NuGet.Frameworks.NuGetFramework]::ParseFolder($actualFolder)) -and
            $actual.OuterXml -ceq $prior.OuterXml)
        [xml]$spec=[IO.File]::ReadAllText($node.nuspec)
        $groups=@($spec.SelectNodes("//*[local-name()='dependencies']/*[local-name()='group']"))
        $deps=@{}
        foreach($g in $groups) {
            $f=[NuGet.Frameworks.NuGetFramework]::Parse($g.targetFramework).GetShortFolderName()
            $deps[$f]=(@($g.SelectNodes("*[local-name()='dependency']") | ForEach-Object {"$($_.id)|$($_.version)"} | Sort-Object)-join ';')
        }
        Check 'AsyncInterfaces preserved group same obligations as nearest' ($deps[$folder] -ceq $deps[$actualFolder])
        $folder=$actualFolder
    }
    foreach($dll in @(Get-ChildItem "$lib\$folder" -Filter '*.dll' -File)) {
        $identity=[Reflection.AssemblyName]::GetAssemblyName($dll.FullName)
        if($node.id -eq 'System.ValueTuple') {
            # Framework4.8 supplies implementation/facade. The reused isolated
            # compatibility harness exercises both (no private DLL required).
            Check 'ValueTuple Framework implementation/facade exercised in isolated CLR' (
                [IO.File]::ReadAllText("$evidence\OfflineChecks-regression.log").Contains('PASS ValueTuple net48 Framework implementation and facade ONLY'))
            $assets.Add(@{package=$node.id;version=$node.version;dependencyGroup=$node.group;libGroup=$folder;identity=$identity.FullName;frameworkProvided=$true})
            continue
        }
        $matching=@($refs | Where-Object {($_.Include -split ',')[0] -eq $identity.Name})
        Check "Selected compatible HintPath $($identity.Name)" ($matching.Count -eq 1 -and [IO.Path]::GetFullPath((Join-Path $root $matching[0].HintPath)) -ieq $dll.FullName)
        Check "CopyLocal $($identity.Name)" ($matching.Count -eq 1 -and $matching[0].Private -eq 'True')
        $same=(Get-FileHash "$root\bin\$($dll.Name)").Hash -eq (Get-FileHash $dll.FullName).Hash
        Check "Output exact package bytes $($identity.Name)" $same
        $assets.Add(@{package=$node.id;version=$node.version;dependencyGroup=$node.group;libGroup=$folder;identity=$identity.FullName;outputHashMatches=$same;sha256=(Get-FileHash $dll.FullName).Hash})
    }
}
[xml]$config=[IO.File]::ReadAllText("$root\Web.config")
[xml]$oldConfig=[IO.File]::ReadAllText("$backup\Web.config")
Check 'All redirects byte-equivalent XML unchanged including SQL' ($config.configuration.runtime.OuterXml -ceq $oldConfig.configuration.runtime.OuterXml)
Check 'Connection strings untouched' ($config.configuration.connectionStrings.OuterXml -ceq $oldConfig.configuration.connectionStrings.OuterXml)
foreach($r in @($config.configuration.runtime.assemblyBinding.dependentAssembly)) {
    $path="$root\bin\$($r.assemblyIdentity.name).dll"
    if(Test-Path $path) {
        $identity=[Reflection.AssemblyName]::GetAssemblyName($path)
        Check "Actual redirect identity/version $($identity.Name)" ($identity.Version.ToString() -eq $r.bindingRedirect.newVersion -and
            (($identity.GetPublicKeyToken() | ForEach-Object {$_.ToString('x2')}) -join '') -eq $r.assemblyIdentity.publicKeyToken)
    }
}
foreach($r in $oldRefs) {
    if($r.Include -eq 'System.Messaging') {continue}
    $match=@($refs|Where-Object {$_.Include -eq $r.Include})
    Check "Existing reference untouched $($r.Include)" ($match.Count -eq 1 -and $match[0].OuterXml -ceq $r.OuterXml)
}
Check 'Only three references added and obsolete reference removed' ($refs.Count -eq $oldRefs.Count+2 -and !($refs.Include -contains 'System.Messaging'))
$normalizedProject=[IO.File]::ReadAllText("$root\ContosoUniversity.csproj")
$normalizedProject=[regex]::Replace($normalizedProject,'(?m)^    <Compile Include="Services\\ServiceBusNotificationTransport.cs" />\r?\n','')
[xml]$normalizedProjectXml=$normalizedProject
[xml]$normalizedOldProject=[IO.File]::ReadAllText("$backup\ContosoUniversity.csproj")
foreach($doc in @($normalizedProjectXml,$normalizedOldProject)) {
    foreach($reference in @($doc.SelectNodes("//*[local-name()='Reference']"))) { [void]$reference.ParentNode.RemoveChild($reference) }
}
Check 'Entire non-reference project unchanged except one transport compile item' ($normalizedProjectXml.OuterXml -ceq $normalizedOldProject.OuterXml)
Check 'Framework4.8 classic MVC project preserved' (
    $project.Project.PropertyGroup.TargetFrameworkVersion -contains 'v4.8' -and !$project.Project.Sdk -and
    @($refs|Where-Object {$_.Include -like 'System.Web.Mvc, Version=5.2.9.0,*'}).Count -eq 1)
foreach($file in @('Controllers\StudentsController.cs','Controllers\CoursesController.cs','Controllers\InstructorsController.cs','Controllers\DepartmentsController.cs')) {
    $old=[IO.File]::ReadAllText("$backup\$file")
    $now=[IO.File]::ReadAllText("$root\$file")
    $normalized=$now.Replace('await SendEntityNotificationAsync(','SendEntityNotification(').Replace('async System.Threading.Tasks.Task<ActionResult>','ActionResult')
    Check "Entire controller unchanged except awaited helper/signature $file" ($normalized -ceq $old)
    foreach($operation in @('CREATE','UPDATE','DELETE')) {
        $matches=[regex]::Matches($now,"await SendEntityNotificationAsync\([^\r\n]*EntityOperation\.$operation\);")
        Check "Exactly one awaited $operation notification $file" ($matches.Count -eq 1)
        if($matches.Count) {
            $prefix=$now.Substring(0,$matches[0].Index)
            Check "Save precedes $operation notification $file" ($prefix.LastIndexOf('db.SaveChanges();') -gt $prefix.LastIndexOf('public async '))
        }
    }
}
$protected=@('Global.asax.cs','Models\Notification.cs','Services\AzureClientConfiguration.cs','Services\BlobTeachingMaterialStore.cs',
    'Services\TeachingMaterialReference.cs','Services\TeachingMaterialWorkflow.cs','Scripts\notifications.js')
$protected+=@(Get-ChildItem "$backup\Data" -Recurse -File | ForEach-Object {$_.FullName.Substring($backup.Length+1)})
foreach($file in $protected) { Check "Protected bytes $file" ((Get-FileHash "$root\$file").Hash -eq (Get-FileHash "$backup\$file").Hash) }
$build=[IO.File]::ReadAllText("$evidence\build.log")
Check 'Windows build output no errors/warnings/conflicts' ($build -notmatch '(?im)\b(warning|error)\b|MSB3277|MSB3247' -and $build.Contains('ContosoUniversity ->'))
$fail=@($checks | Where-Object {!$_.passed})
$result=[ordered]@{
    decision=if($fail.Count){'FAIL'}else{'PASS-local-differential'}
    checks=$checks;checkCount=$checks.Count;passed=$checks.Count-$fail.Count;failed=$fail.Count
    wholePackageBaseline=@{pins=$baseline.explicitPinCount;nodes=$baseline.nodeCount;edges=$baseline.edgeCount;unexpanded=$baseline.unexpandedCount}
    wholePackageCandidate=@{pins=$candidate.explicitPinCount;nodes=$candidate.nodeCount;edges=$candidate.edgeCount;unexpanded=$candidate.unexpandedCount}
    newPackageIssues=$newIssues;preservedPackageIssues=$candidate.issues
    changedClosure=@{nodeCount=$sdkNodes.Count;edgeCount=$sdkEdges.Count;nodes=$sdkNodes;edges=$sdkEdges;assets=$assets}
    assemblies=@{baselineUnresolved=$baseUnresolved;candidateUnresolved=$newUnresolved;new=$introducedUnresolved;bindingIssues=$newBindings}
    note='Full changed closure; whole-app DIFFERENTIAL not full closure. Four inherited metadata subgraphs unknown. No cloud/SQL/startup/token operations.'
}
[IO.File]::WriteAllText("$evidence\differential.json",($result|ConvertTo-Json -Depth 20))
Write-Output "Differential: $($result.decision); checks=$($checks.Count) passed=$($checks.Count-$fail.Count) failed=$($fail.Count)"
Write-Output "Changed closure=$($sdkNodes.Count) nodes/$($sdkEdges.Count) edges; whole-app unresolved=$($baseUnresolved.Count)->$($newUnresolved.Count) NEW=$($introducedUnresolved.Count); NEW package issues=$($newIssues.Count); binding issues=$($newBindings.Count)"
$fail | ConvertTo-Json -Depth 5 | Write-Output
if($fail.Count) {exit 1}
