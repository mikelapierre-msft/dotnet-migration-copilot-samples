$ErrorActionPreference='Stop'
$root=[IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..\..'))
$evidence=Join-Path $root '.github\modernize\code-migration\20261130134513'
$union=Get-Content "$evidence\union.json" -Raw|ConvertFrom-Json
function Require([bool]$ok,[string]$name) {if(!$ok){throw "Evidence gate failed: $name"}}
$banner=[IO.File]::ReadAllText("$evidence\banner-checks.log")
$notification=[IO.File]::ReadAllText("$evidence\notification-checks.log")
$blob=[IO.File]::ReadAllText("$evidence\BlobChecks-regression.log")
$isolated=[IO.File]::ReadAllText("$evidence\OfflineChecks-regression.log")
$shared=[IO.File]::ReadAllText("$evidence\SharedConsumers-regression.log")
$build=[IO.File]::ReadAllText("$evidence\build.log")
Require ($banner -match 'SUMMARY DemoBanner checks=(\d+) passed=\1 failed=0') 'banner'
$bannerCount=[int]$Matches[1]
Require ($notification -match 'PASS notification checks=(\d+)') 'notification'
$notificationCount=[int]$Matches[1]
Require ($blob -match 'SUMMARY checks=(\d+) passed=\1 failed=0') 'Blob'
$blobCount=[int]$Matches[1]
Require ($isolated -match 'SUMMARY checks=(\d+) passed=\1 failed=0') 'isolated'
$isolatedCount=[int]$Matches[1]
Require ($shared -match 'SUMMARY checks=(\d+) passed=\1 failed=0 signatures=(\d+)') 'shared'
$sharedCount=[int]$Matches[1];$signatures=[int]$Matches[2]
Require ($union.failed -eq 0) 'union and preservation'
Require ($build.Contains('ContosoUniversity ->') -and $build -notmatch '(?im)\b(warning|error)\b|MSB3277|MSB3247') 'exact Windows rebuild'
$files=@('ContosoUniversity.csproj','packages.config','Web.config','Controllers\HomeController.cs',
    'Views\Home\Index.cshtml','Services\DemoBannerService.cs')
$hashes=@(foreach($file in $files) {@{file=$file;sha256=(Get-FileHash "$root\$file").Hash}})
$logs=@(Get-ChildItem $evidence -File|Where-Object {$_.Extension -in @('.log','.json','.zip')}|ForEach-Object {
    @{file=$_.Name;sha256=(Get-FileHash $_.FullName).Hash}
})
$receipt=if(Test-Path "$PSScriptRoot\commit-receipt.json") {Get-Content "$PSScriptRoot\commit-receipt.json" -Raw|ConvertFrom-Json} else {$null}
$result=[ordered]@{
    task='003-transform-key-vault-demobanner'
    status=if($receipt -and !$receipt.requiredTrailers){'partial-commit-metadata'}else{'complete-local-offline'}
    implementationAndOfflineValidation='complete; only unmet requirement is implicit helper commit trailers when receipt reports absent'
    sessionId='c41c2159-bcc1-4adc-a48e-82001e9786b4'
    branch='modernize/dotnet-20261130171430';baselineCommit='5b56b3e9b59323545db81a93b94efb11460c3405'
    implementation='Direct Azure.Security.KeyVault.Secrets4.6.0 SecretClient.GetSecretAsync for DemoBanner only; normal Razor encoding; shared explicit MI/isolated CLI; safe unavailable states;3s network/5s total cancellation; no substitution/fallback/write/enumeration.'
    build=@{tool='required build wrapper succeeded, then exact Windows MSBuild Release Rebuild';exitCode=0;errors=0;warnings=0;MSB3277=0;MSB3247=0}
    checks=@{banner=$bannerCount;notificationsSendANDReceive=$notificationCount;blob=$blobCount;
        isolated=$isolatedCount;sharedConsumers=$sharedCount;signatures=$signatures;unionAndPreservation=$union.passed;failed=0}
    original=$union.original;preTask003=$union.preTask003;candidate=$union.candidate
    fullChangedSDKUnion=@{roots=$union.union.roots;pins=$union.union.nodeCount;satisfiedRanges=$union.union.edgeCount;
        privateAssemblies=$union.union.privateAssemblyCount;resolvedAssemblyEdges=$union.union.resolvedAssemblyEdgeCount;unresolvedIntroduced=0;rangeViolations=0;
        assets=$union.union.assets}
    incrementalKeyVault=@{pins=$union.incrementalKeyVault.nodeCount;satisfiedRanges=$union.incrementalKeyVault.edgeCount;newPackages=1;newDirectRanges=4}
    preservation='All existing pins/references/redirects,SQL connection/configuration,Global.asax.cs,Data/,models,Blob/ServiceBus/shared sources unchanged. net48/MVC5.2.9/classic/Windows retained.'
    consistency=@{toolCalled=$true;review='No unintended application behavior differences; only authorized additive demo';critical=0;major=0}
    completeness=@{toolCalled=$true;actualSearches=6;activeIssues=0;testProhibitionMatchesRetained=$true}
    cve=@{status='unavailable';error='TypeError: fetch failed';inheritedUnchanged='SqlClient GHSA-98g6-xh36-x2p7';securityCleanClaim=$false}
    standardTestTool=@{status='failed-before-execution';command='dotnet test solution --framework net48 --verbosity normal --no-build';actualOfflineTests='source-compiled harnesses above'}
    limits=@{wholeAppInheritedUnresolved=$union.inheritedAssemblyGaps;missingDeclaredPins=5;unknownMetadataSubgraphs=4;
        fullAppClosureClaim=$false;liveTestsRun=$false;azureGoldenReady=$false;localDBUnchanged=$true}
    boundaries=@{appStarted=$false;SQLConnected=$false;realTokenAcquired=$false;AzureCalled=$false;
        secretsReadOrWritten=$false;resourceOrRBACChanged=$false;deployed=$false;pushed=$false;PRCreated=$false;remoteRefsChanged=$false}
    sourceHashes=$hashes;rawEvidence='.github/modernize/code-migration/20261130134513 (local existing ignore policy retained)'
    evidenceHashes=$logs
    requiredCommitTrailers=@('Co-authored-by: Copilot <223556219+Copilot@users.noreply.github.com>',
        'Copilot-Session: b0636eeb-0703-40ef-94cb-131d91d513b0')
    implicitCommitAudit=if($receipt){@{commit=$receipt.commit;parent=$receipt.parent;files=$receipt.fileCount;
        taskOnly=$receipt.taskOnly;implementationAndValidationFilesMatch=$receipt.implementationAndValidationFilesMatch;
        requiredTrailers=$receipt.requiredTrailers;previousCommitsPreserved=$receipt.previousCommitsPreserved;
        limitation=$receipt.limitation;receipt='Validation/Task003/commit-receipt.json'}}else{$null}
}
[IO.File]::WriteAllText("$PSScriptRoot\result.json",($result|ConvertTo-Json -Depth 20))
Write-Output "Persisted task003 result: banner=$bannerCount notification=$notificationCount Blob=$blobCount isolated=$isolatedCount shared=$sharedCount union=$($union.passed); all focused assertions passed."
