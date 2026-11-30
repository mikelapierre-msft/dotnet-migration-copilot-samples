#requires -Version 5.1
<#
.SYNOPSIS
Local-only checks of the exact persisted entry point/templates; no Pester/packages.
.DESCRIPTION
Runs standalone Bicep, parser and ARM structure checks. Every execution of the
entry point is forced through a temporary az.cmd which invokes ONLY Mock-Az.ps1.
No actual az executable, account, endpoint, credential or application is used.
The harness writes only named temporary fixtures, and removes/restores them in finally.
Bicep >=0.44 with offline snapshot support is required for naming evaluation.
Snapshots use only local templates and fake context, never cloud deployment/what-if.
.EXAMPLE
.\Validation\IaC\Test-Infrastructure.ps1 -BicepPath C:\tools\bicep.exe
#>
[CmdletBinding()]
param([Parameter(Mandatory = $true)][string]$BicepPath)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$workspace = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$infra = Join-Path $workspace 'infra'
$entry = Join-Path $infra 'Invoke-Infrastructure.ps1'
$bicep = (Get-Command $BicepPath -CommandType Application | Select-Object -First 1).Source
$script:passed = 0
function Assert([bool]$Condition, [string]$Message) {
    if (-not $Condition) { throw "FAIL: $Message" }
    $script:passed++
}
function Expect-Failure([scriptblock]$Action, [string]$Message) {
    $failed = $false
    try { & $Action | Out-Null } catch { $failed = $true }
    Assert $failed $Message
}
function Write-Json([string]$Path, $Value) {
    [IO.File]::WriteAllText($Path, ($Value | ConvertTo-Json -Depth 100), (New-Object Text.UTF8Encoding($false)))
}
function Read-Calls {
    if (Test-Path -LiteralPath $script:log) {
        Get-Content -LiteralPath $script:log | ForEach-Object { $_ | ConvertFrom-Json }
    }
}
function Reset-Calls {
    if (Test-Path -LiteralPath $script:log) { Remove-Item -LiteralPath $script:log -Force }
}
function Snapshot([hashtable]$Values = @{}, [string]$Subscription = '11111111-1111-1111-1111-111111111111',
    [string]$Group = 'rg-offline-live', [string]$Region = 'eastus', [string]$Template = 'main') {
    $path = Join-Path $temporary 'naming.bicepparam'
    $templateUri = New-Object Uri((Join-Path $infra "$Template.bicep"))
    $directoryUri = New-Object Uri($temporary + '\')
    $relative = [Uri]::UnescapeDataString($directoryUri.MakeRelativeUri($templateUri).ToString()).Replace("'", "\'")
    $lines = @("using '$relative'")
    foreach ($key in $Values.Keys | Sort-Object) {
        $literal = if ($Values[$key] -is [bool]) { $Values[$key].ToString().ToLowerInvariant() }
            elseif ($Values[$key] -is [int] -or $Values[$key] -is [long]) { $Values[$key].ToString() }
            else { "'" + $Values[$key].Replace('\','\\').Replace("'","\'") + "'" }
        $lines += "param $key = $literal"
    }
    [IO.File]::WriteAllText($path, ($lines -join "`n"), (New-Object Text.UTF8Encoding($false)))
    & $bicep snapshot $path --subscription-id $Subscription --tenant-id 22222222-2222-2222-2222-222222222222 --resource-group $Group --location $Region --deployment-name offline
    Assert ($LASTEXITCODE -eq 0) "Offline Bicep snapshot $Template"
    $snapshot = Get-Content -LiteralPath (Join-Path $temporary 'naming.snapshot.json') -Raw | ConvertFrom-Json
    Assert ($snapshot.diagnostics.Count -eq 0) 'No offline snapshot diagnostics'
    return $snapshot
}
function Resource($Snapshot, [string]$Type) {
    return @($Snapshot.predictedResources | Where-Object type -eq $Type)[0]
}
function Check-Names($Snapshot, [string]$Stage) {
    $rules = @(
        @('Microsoft.Web/sites', "^app-$Stage-[a-z2-7]{13}$",60),
        @('Microsoft.Web/serverfarms', "^asp-$Stage-[a-z2-7]{13}$",60),
        @('Microsoft.Storage/storageAccounts', "^st$Stage[a-z2-7]{13}$",24),
        @('Microsoft.KeyVault/vaults', "^kv-$Stage-[a-z2-7]{13}$",24),
        @('Microsoft.ServiceBus/namespaces', "^sb-$Stage-[a-z2-7]{13}$",50),
        @('Microsoft.Storage/storageAccounts/blobServices/containers', "^teaching-materials-$Stage-[a-z2-7]{13}$",63),
        @('Microsoft.ServiceBus/namespaces/queues', "^notifications-$Stage-[a-z2-7]{13}$",260)
    )
    foreach ($rule in $rules) {
        $name = (Resource $Snapshot $rule[0]).name.Split('/')[-1]
        Assert ($name -cmatch $rule[1] -and $name.Length -le $rule[2]) "Valid bounded $($rule[0]): $name"
    }
    $appResource = Resource $Snapshot 'Microsoft.Web/sites'
    $planResource = Resource $Snapshot 'Microsoft.Web/serverfarms'
    Assert ($appResource.properties.serverFarmId -eq $planResource.id) 'Resolved plan ID matches app'
    Assert ($Snapshot.outputs.resolvedAppName -eq $appResource.name -and $Snapshot.outputs.appId -eq $appResource.id) 'Resolved app output matches actual resource'
    Assert ($Snapshot.outputs.containerId -eq (Resource $Snapshot 'Microsoft.Storage/storageAccounts/blobServices/containers').id) 'Resolved container output'
    Assert ($Snapshot.outputs.queueId -eq (Resource $Snapshot 'Microsoft.ServiceBus/namespaces/queues').id) 'Resolved queue output'
    Assert ($Snapshot.outputs.bannerScope -eq ((Resource $Snapshot 'Microsoft.KeyVault/vaults').id + '/secrets/DemoBanner')) 'Resolved secret scope'
    foreach ($type in @('Microsoft.Storage/storageAccounts/blobServices/containers','Microsoft.ServiceBus/namespaces/queues')) {
        $child = Resource $Snapshot $type
        $leaf = $child.name.Split('/')[-1]
        Assert ($Snapshot.outputs.appSettings.Contains("'$leaf'")) 'Resolved child name matches settings'
        $roleText = @($Snapshot.predictedResources | Where-Object type -eq 'Microsoft.Authorization/roleAssignments') | ConvertTo-Json -Depth 100
        Assert ($roleText.Contains($child.id)) 'Resolved child ID flows to access module role scope/GUID'
    }
}

$temporary = Join-Path ([IO.Path]::GetTempPath()) ('contoso iac tests-' + [guid]::NewGuid().ToString('N'))
$saved = @{}
$environmentNames = @('PATH','AZURE_CONFIG_DIR','AZURE_CORE_COLLECT_TELEMETRY','AZURE_CORE_CHECK_VERSION',
    'AZURE_EXTENSION_USE_DYNAMIC_INSTALL','CONTOSO_IAC_MOCK_DIRECTORY','CONTOSO_IAC_MOCK_FAIL')
foreach ($key in $environmentNames) { $saved[$key] = [Environment]::GetEnvironmentVariable($key, 'Process') }
try {
    foreach ($path in @($entry, $PSCommandPath, (Join-Path $PSScriptRoot 'Mock-Az.ps1'), (Join-Path $PSScriptRoot 'Test-SqlManagedInstance.ps1'))) {
        $tokens = $null; $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
        Assert ($errors.Count -eq 0) "PowerShell parser: $path"
    }
    $armJson = (& $bicep build (Join-Path $infra 'main.bicep') --stdout --no-restore) -join "`n"
    Assert ($LASTEXITCODE -eq 0) 'Bicep build main'
    $arm = $armJson | ConvertFrom-Json
    Assert (@($arm.parameters.PSObject.Properties | Where-Object {
        -not $_.Value.PSObject.Properties['defaultValue'] -and
        -not ($_.Value.PSObject.Properties['nullable'] -and $_.Value.nullable)
    }).Count -eq 0) 'Direct template has no mandatory parameters'
    foreach ($name in @('main','access','sql-managed-instance')) {
        $null = & $bicep build (Join-Path $infra "$name.bicep") --stdout --no-restore
        Assert ($LASTEXITCODE -eq 0) "Bicep build $name"
        & $bicep lint (Join-Path $infra "$name.bicep") --no-restore
        Assert ($LASTEXITCODE -eq 0) "Bicep lint $name"
    }
    $resources = @($arm.resources.PSObject.Properties | ForEach-Object { $_.Value })
    Assert ($resources.Count -eq 11) 'Eight baseline infrastructure resources, RBAC module, plus two conditional MI/integration resources'
    $site = @($resources | Where-Object type -eq 'Microsoft.Web/sites')[0]
    $plan = @($resources | Where-Object type -eq 'Microsoft.Web/serverfarms')[0]
    $storage = @($resources | Where-Object type -eq 'Microsoft.Storage/storageAccounts')[0]
    $container = @($resources | Where-Object type -eq 'Microsoft.Storage/storageAccounts/blobServices/containers')[0]
    $bus = @($resources | Where-Object type -eq 'Microsoft.ServiceBus/namespaces')[0]
    $vault = @($resources | Where-Object type -eq 'Microsoft.KeyVault/vaults')[0]
    $deployment = $arm.resources.access
    Assert (-not $plan.properties.reserved) 'Windows plan'
    Assert ($site.identity.type -eq 'SystemAssigned') 'Only system MI'
    Assert ($site.properties.siteConfig.netFrameworkVersion -eq 'v4.0') 'Classic CLR4'
    Assert ($site.properties.httpsOnly -and $site.properties.siteConfig.minTlsVersion -eq '1.2' -and
        $site.properties.siteConfig.scmMinTlsVersion -eq '1.2') 'App HTTPS/TLS'
    Assert (-not $site.properties.siteConfig.PSObject.Properties['appSettings'] -and
        -not $site.properties.PSObject.Properties['connectionStrings']) 'No settings/SQL collection overwrite'
    Assert (-not $storage.properties.allowSharedKeyAccess -and -not $storage.properties.allowBlobPublicAccess -and
        $storage.properties.supportsHttpsTrafficOnly -and $storage.properties.minimumTlsVersion -eq 'TLS1_2') 'Storage key/public/TLS controls'
    Assert ($container.properties.publicAccess -eq 'None') 'Private container'
    Assert ($bus.properties.disableLocalAuth -and $bus.properties.minimumTlsVersion -eq '1.2') 'Service Bus no local auth and TLS'
    Assert ($vault.properties.enableRbacAuthorization -and $vault.properties.enablePurgeProtection) 'RBAC vault'
    Assert ($deployment.properties.mode -eq 'Incremental') 'Nested deployment incremental'
    $roles = @($deployment.properties.template.resources)
    Assert ($roles.Count -eq 4) 'Exactly four least-privilege assignments'
    $roleFacts = @(
        @('ba92f5b4-2d11-453d-a403-e96b0029c9fe','blobServices/containers'),
        @('69a216fc-b8fb-44d8-bc22-1f3c2cd27a39','namespaces/queues'),
        @('4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0','namespaces/queues'),
        @('4633458b-17de-408a-b874-0445c86b69e6','vaults/secrets')
    )
    $nestedText = $deployment.properties.template | ConvertTo-Json -Depth 100
    foreach ($fact in $roleFacts) { Assert ($nestedText.Contains($fact[0])) "Authoritative role $($fact[0])" }
    foreach ($role in $roles) {
        Assert ($role.type -eq 'Microsoft.Authorization/roleAssignments') 'No data-plane secret/entity creation in access module'
        Assert ($role.name.Contains("parameters('principalId')") -and $role.name.Contains('guid(')) 'Deterministic per-principal role name'
        Assert ($role.properties.principalType -eq 'ServicePrincipal') 'Replication-safe principalType'
    }
    Assert ($roles[0].scope -eq "[resourceId('Microsoft.Storage/storageAccounts/blobServices/containers', parameters('storageAccountName'), 'default', parameters('containerName'))]") 'Container scope'
    $queueScope = "[resourceId('Microsoft.ServiceBus/namespaces/queues', parameters('serviceBusNamespaceName'), parameters('queueName'))]"
    Assert ($roles[1].scope -eq $queueScope -and $roles[2].scope -eq $queueScope) 'Both queue scopes'
    Assert ($roles[3].scope -eq "[resourceId('Microsoft.KeyVault/vaults/secrets', parameters('vaultName'), 'DemoBanner')]") 'DemoBanner secret scope ONLY'
    Assert ($roles[3].condition -eq "[parameters('grantBannerAccess')]") 'Explicit banner bootstrap gate'
    Assert ($armJson -notmatch 'Microsoft\.Sql/servers|Microsoft\.Sql/managedInstances/databases|Microsoft\.Insights/|Microsoft\.Container|listKeys|listSecrets|connectionStrings') 'No logical SQL server/database, unrelated expansion, secrets or keys'
    $owned = @('StorageServiceUri','StorageContainerName','ServiceBusFullyQualifiedNamespace','ServiceBusQueueName',
        'KeyVaultUri','DemoBannerSecretName','DemoStage','AzureCredentialMode')
    Assert (@(Compare-Object ($owned | Sort-Object) (@($arm.outputs.appSettings.value.PSObject.Properties.Name) | Sort-Object)).Count -eq 0) 'Exact eight keys'
    Assert ($arm.outputs.appSettings.value.AzureCredentialMode -eq 'ManagedIdentity') 'Explicit MI mode'
    Assert ($arm.outputs.appSettings.value.DemoBannerSecretName -eq 'DemoBanner') 'Direct SDK secret name'
    [xml]$web = Get-Content -LiteralPath (Join-Path $workspace 'Web.config') -Raw
    foreach ($key in $owned) { Assert (@($web.configuration.appSettings.add | Where-Object key -ceq $key).Count -eq 1) "Key mirrors actual Web.config: $key" }
    $sourceSettings = (Get-ChildItem -LiteralPath (Join-Path $workspace 'Services') -Filter '*.cs' |
        ForEach-Object { Get-Content -LiteralPath $_.FullName -Raw }) -join "`n"
    foreach ($key in $owned) { Assert ($sourceSettings.Contains('["' + $key + '"]')) "Key read by existing source: $key" }

    $null = New-Item -ItemType Directory -Path $temporary
    $script:log = Join-Path $temporary 'calls.jsonl'
    $parameterPath = Join-Path $temporary 'stage.json'
    $cliDirectory = Join-Path $temporary 'isolated-cli'
    $null = New-Item -ItemType Directory -Path $cliDirectory
    $pwsh = (Get-Process -Id $PID).Path
    $mock = Join-Path $PSScriptRoot 'Mock-Az.ps1'
    [IO.File]::WriteAllText((Join-Path $temporary 'az.cmd'), "@echo off`r`n`"$pwsh`" -NoLogo -NoProfile -File `"$mock`" %*`r`nexit /b %errorlevel%`r`n")
    $env:PATH = $temporary + [IO.Path]::PathSeparator + $env:PATH
    $env:CONTOSO_IAC_MOCK_DIRECTORY = $temporary
    $env:CONTOSO_IAC_MOCK_FAIL = ''
    Assert ((Get-Command az -CommandType Application | Select-Object -First 1).Source -eq (Join-Path $temporary 'az.cmd')) 'Actual Azure CLI shadowed by fail-closed offline executable'
    $fixtureSettings = [ordered]@{
        StorageServiceUri='https://offline.invalid/'; StorageContainerName='teaching-materials-live'
        ServiceBusFullyQualifiedNamespace='offline.invalid'; ServiceBusQueueName='notifications-live'
        KeyVaultUri='https://offline.invalid/'; DemoBannerSecretName='DemoBanner'
        DemoStage='live'; AzureCredentialMode='ManagedIdentity'
    }
    $outputs = [ordered]@{ appSettings=@{value=$fixtureSettings}; resolvedAppName=@{value='app-live-offline'} }
    foreach ($key in @('appId','appUrl','containerId','queueId','bannerScope')) { $outputs[$key] = @{value="offline-$key"} }
    Write-Json (Join-Path $temporary 'outputs.json') $outputs
    $document = Get-Content -LiteralPath (Join-Path $infra 'main.parameters.json') -Raw | ConvertFrom-Json
    $values = @{
        stage='live'; location='eastus'; tenantId='22222222-2222-2222-2222-222222222222'
        appName='cu-live-offline'; planName='cu-live-plan'; planSku='B1'
        storageAccountName='cuofflinelive'; storageSku='Standard_LRS'; containerName='teaching-materials-live'
        serviceBusNamespaceName='cu-live-offline-bus'; serviceBusSku='Standard'; queueName='notifications-live'
        vaultName='cu-live-offline-kv'; vaultSku='standard'; grantBannerAccess=$false
    }
    foreach ($key in $values.Keys) { $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$values[$key]} }
    Write-Json $parameterPath $document
    $arguments = @{
        TargetKind='DedicatedWindowsApp'
        ParameterFile=$parameterPath; SubscriptionId='11111111-1111-1111-1111-111111111111'
        ResourceGroupName='rg-offline-live'; AzureConfigDirectory=$cliDirectory; BicepPath=$bicep
    }
    $beforeEnvironment = @{}
    foreach ($key in $environmentNames | Where-Object { $_ -notlike 'CONTOSO_*' -and $_ -ne 'PATH' }) {
        $beforeEnvironment[$key] = [Environment]::GetEnvironmentVariable($key, 'Process')
    }
    & $entry @arguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Default Validate invokes zero az commands'
    & $entry -BicepPath $bicep | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Omitted parameter file/context/target validate offline'
    & $entry | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Zero-argument Validate discovers reusable Bicep without az'
    & $entry -Mode Provision -WhatIf | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Minimal preview needs no provisioning context'
    & $entry @arguments -Mode Provision -WhatIf -CreateResourceGroup | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Provision WhatIf including RG option invokes zero az commands'
    foreach ($key in $beforeEnvironment.Keys) {
        Assert ([Environment]::GetEnvironmentVariable($key, 'Process') -ceq $beforeEnvironment[$key]) "Validate/WhatIf preserve environment $key"
    }
    # Negative inputs must all fail before the executable boundary.
    foreach ($case in @(
        @('stage','production'), @('stage','LIVE'), @('planSku','F1'), @('storageSku','Premium_LRS'),
        @('serviceBusSku','Premium'), @('vaultSku','Standard'), @('location','east us'),
        @('tenantId','not-a-guid'), @('appName','-invalid'), @('vaultName','cu--live-kv'),
        @('containerName','Bad_container'), @('queueName','notifications?live'),
        @('storageAccountName','Bad-Storage'), @('grantBannerAccess','false'),
        @('appName',''), @('appName',$null), @('appName',('a' * 61)),
        @('planName','bad_plan'), @('planName',('a' * 61)),
        @('storageAccountName','aa'), @('storageAccountName',('a' * 25)),
        @('vaultName','1bad'), @('vaultName','bad-'), @('vaultName',('a' * 25)),
        @('containerName','a--b'), @('containerName',('a' * 64)),
        @('serviceBusNamespaceName','short'), @('serviceBusNamespaceName',('a' * 51)),
        @('queueName',('a' * 261)), @('queueName','a/../b'), @('queueName','a//b')
    )) {
        $document.parameters.($case[0]).value = $case[1]
        Write-Json $parameterPath $document
        Expect-Failure { & $entry @arguments -Mode Provision -WhatIf } "Reject $($case[0])=$($case[1])"
        $document.parameters.($case[0]).value = $values[$case[0]]
    }
    Write-Json $parameterPath $document
    $badArguments = $arguments.Clone(); $badArguments.SubscriptionId='not-a-guid'
    Expect-Failure { & $entry @badArguments } 'Reject subscription'
    $badArguments = $arguments.Clone(); $badArguments.ResourceGroupName='rg/invalid'
    Expect-Failure { & $entry @badArguments } 'Reject RG'
    $badArguments = $arguments.Clone(); $badArguments.AzureConfigDirectory='relative'
    Expect-Failure { & $entry @badArguments -Mode Provision -Confirm:$false } 'Reject relative CLI directory for Provision'
    $badArguments = $arguments.Clone(); $badArguments.AzureConfigDirectory='C:relative'
    Expect-Failure { & $entry @badArguments -Mode Provision -Confirm:$false } 'Reject drive-relative CLI directory for Provision'
    $badArguments = $arguments.Clone(); $badArguments.AzureConfigDirectory=Join-Path $HOME '.azure'
    Expect-Failure { & $entry @badArguments -Mode Provision -Confirm:$false } 'Reject default CLI directory for Provision'
    $badArguments = $arguments.Clone(); $badArguments.BicepPath=Join-Path $temporary 'absent.exe'
    Expect-Failure { & $entry @badArguments } 'Reject missing tool'
    $badArguments = $arguments.Clone(); $badArguments.ParameterFile=Join-Path $temporary 'absent.json'
    Expect-Failure { & $entry @badArguments } 'Reject explicitly missing parameter file'
    Expect-Failure { & $entry @arguments -Mode Invalid } 'Reject invalid mode'
    $badArguments = $arguments.Clone(); $badArguments.TargetKind='Slot'
    Expect-Failure { & $entry @badArguments } 'Reject unsupported slot/adoption design'
    $badArguments = $arguments.Clone(); $badArguments.ParameterFile=Join-Path $infra 'main.parameters.json'
    & $entry @badArguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Explicit bundled defaults valid without placeholder editing'
    $document.parameters | Add-Member -NotePropertyName 'clientSecret' -NotePropertyValue @{value='not-a-real-secret'}
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments } 'Reject unknown/credential parameter'
    $document.parameters.PSObject.Properties.Remove('clientSecret')
    $document.parameters.PSObject.Properties.Remove('vaultSku')
    Write-Json $parameterPath $document
    & $entry @arguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Missing optional parameter uses template default'
    $document.parameters | Add-Member -NotePropertyName 'vaultSku' -NotePropertyValue @{value='standard'}
    Write-Json $parameterPath $document
    Assert (@(Read-Calls).Count -eq 0) 'Every invalid argument rejected before az'
    foreach ($key in @('SubscriptionId','ResourceGroupName','AzureConfigDirectory')) {
        $badArguments = $arguments.Clone(); $badArguments[$key] = ''
        Expect-Failure { & $entry @badArguments -Mode Provision -Confirm:$false } "Provision requires $key"
    }
    $noFile = $arguments.Clone(); $noFile.Remove('ParameterFile')
    Expect-Failure { & $entry @noFile -Mode Provision -CreateResourceGroup -Confirm:$false } 'Creating RG requires explicit approved location'
    & $entry @noFile -Mode Provision -Confirm:$false | Out-Null
    Assert (@(Read-Calls).Count -eq 2) 'Provision omitted parameter file uses RG location without lookup'
    $calls = @(Read-Calls)
    Assert (@($calls[0].parameters.PSObject.Properties).Count -eq 0) 'No names or fabricated context sent when parameter file omitted'
    Reset-Calls
    $env:AZURE_CONFIG_DIR = $cliDirectory
    $inferred = $arguments.Clone(); $inferred.Remove('AzureConfigDirectory')
    & $entry @inferred -Mode Provision -Confirm:$false | Out-Null
    Assert (@(Read-Calls).Count -eq 2) 'Provision infers isolated AZURE_CONFIG_DIR'
    Reset-Calls
    if ($null -eq $beforeEnvironment.AZURE_CONFIG_DIR) { Remove-Item Env:AZURE_CONFIG_DIR -ErrorAction SilentlyContinue }
    else { $env:AZURE_CONFIG_DIR = $beforeEnvironment.AZURE_CONFIG_DIR }

    # Future Provision paths execute ONLY Mock-Az.ps1 through shadow az.cmd.
    & $entry @arguments -Mode Provision -Confirm:$false | Out-Null
    $calls = @(Read-Calls)
    Assert ($calls.Count -eq 2) 'Provision existing RG: deployment and settings merge only'
    Assert ($calls[0].arguments[0] -eq 'deployment' -and $calls[1].arguments[0] -eq 'webapp') 'No hidden probes'
    foreach ($key in $values.Keys) { Assert ($calls[0].parameters.$key.value -ceq $values[$key]) "Explicit override passed unchanged: $key" }
    Assert ($calls[1].arguments -contains 'app-live-offline') 'Settings target resolved app output, not optional input'
    Assert ($calls[0].arguments -contains 'Incremental' -and $calls[0].templateExists -and
        $calls[0].templateExtension -eq '.json') 'Compiled JSON incremental deployment, no CLI Bicep install'
    Assert (-not (Test-Path -LiteralPath $calls[0].templatePath)) 'Compiled temporary template cleaned'
    foreach ($call in $calls) {
        Assert ($call.arguments -contains '--subscription' -and $call.arguments -contains $arguments.SubscriptionId) 'Every CLI call pins subscription'
        Assert ($call.cliDirectory -eq $cliDirectory -and $call.telemetry -eq 'no' -and
            $call.versionCheck -eq 'false' -and $call.extensions -eq 'no') 'Process-local isolation and no auto installs'
    }
    $settingArguments = @($calls[1].arguments | Where-Object { $_ -match '=' })
    Assert ($settingArguments.Count -eq 8) 'Merge only eight nonsecret keys'
    Assert (($settingArguments -join ';') -notmatch 'DefaultConnection|APPLICATIONINSIGHTS|@Microsoft.KeyVault|ConnectionString') 'No SQL, telemetry or KV-reference substitution'
    foreach ($key in $beforeEnvironment.Keys) {
        Assert ([Environment]::GetEnvironmentVariable($key, 'Process') -ceq $beforeEnvironment[$key]) "Successful path restores $key"
    }
    Reset-Calls
    & $entry @arguments -Mode Provision -CreateResourceGroup -Confirm:$false | Out-Null
    $calls = @(Read-Calls)
    Assert ($calls.Count -eq 3 -and $calls[0].arguments[0] -eq 'group') 'RG mutation only with explicit switch'
    foreach ($fail in @('group','deployment','webapp')) {
        Reset-Calls
        $env:CONTOSO_IAC_MOCK_FAIL = $fail
        Expect-Failure { & $entry @arguments -Mode Provision -CreateResourceGroup -Confirm:$false } "Fail fast on native $fail exit97"
        $calls = @(Read-Calls)
        $expectedCount = @{group=1; deployment=2; webapp=3}[$fail]
        Assert ($calls.Count -eq $expectedCount) "No calls after failed $fail"
        foreach ($call in $calls | Where-Object { $_.PSObject.Properties['templatePath'] }) {
            Assert (-not (Test-Path -LiteralPath $call.templatePath)) "Failed $fail cleans template"
        }
        foreach ($key in $beforeEnvironment.Keys) {
            Assert ([Environment]::GetEnvironmentVariable($key, 'Process') -ceq $beforeEnvironment[$key]) "Failed $fail restores $key"
        }
    }
    $env:CONTOSO_IAC_MOCK_FAIL = ''
    Reset-Calls
    $document.parameters = [pscustomobject]@{stage=@{value='golden'}; grantBannerAccess=@{value=$true}}
    Write-Json $parameterPath $document
    & $entry @arguments -Mode Provision -WhatIf | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Golden, banner opt-in and WhatIf remain local only'
    $baseline = Snapshot
    Check-Names $baseline 'live'
    Assert ((Resource $baseline 'Microsoft.KeyVault/vaults').properties.tenantId -eq '22222222-2222-2222-2222-222222222222') 'Vault defaults to deployment subscription tenant'
    Assert (@($baseline.predictedResources | Where-Object type -eq 'Microsoft.Authorization/roleAssignments').Count -eq 3) 'Secret grant off by default'
    $repeat = Snapshot
    Assert (($baseline.predictedResources.id | Sort-Object | ConvertTo-Json) -ceq
        ($repeat.predictedResources.id | Sort-Object | ConvertTo-Json)) 'Same context repeats all resource IDs (snapshot dictionary ordering is not stable)'
    $canonical = Snapshot @{logicalIdentifier='CONTOSOUNIVERSITY'} '11111111-1111-1111-1111-111111111111' 'RG-OFFLINE-LIVE' 'EASTUS'
    Assert ($baseline.outputs.resolvedAppName -ceq $canonical.outputs.resolvedAppName) 'Context and logical identity case-normalized'
    foreach ($variant in @(
        @{Values=@{stage='golden'}},
        @{Values=@{logicalIdentifier='another app'}},
        @{Values=@{}; Subscription='33333333-3333-3333-3333-333333333333'},
        @{Values=@{}; Group='another-rg'},
        @{Values=@{}; Region='westus2'},
        @{Values=@{location='westus2'}},
        @{Values=@{logicalIdentifier=(('A !@#$%^&*()_-+=./' * 100).Substring(0,1024))}}
    )) {
        $snapshot = Snapshot @variant
        $stage = if ($variant.Values.ContainsKey('stage')) { $variant.Values.stage } else { 'live' }
        Check-Names $snapshot $stage
        foreach ($type in @('Microsoft.Web/sites','Microsoft.Storage/storageAccounts','Microsoft.ServiceBus/namespaces','Microsoft.KeyVault/vaults')) {
            Assert ((Resource $snapshot $type).name -cne (Resource $baseline $type).name) "Distinct $type for changed context/stage/identity"
        }
    }
    $overrides = @{
        appName=('A' * 60); planName=('P' * 60); storageAccountName=('s' * 24)
        containerName=('c' * 63); serviceBusNamespaceName=('B' * 50)
        queueName=('Q' * 260); vaultName=('V' * 24)
    }
    $overrideSnapshot = Snapshot $overrides
    $overrideTypes = @{
        appName='Microsoft.Web/sites'; planName='Microsoft.Web/serverfarms'; storageAccountName='Microsoft.Storage/storageAccounts'
        containerName='Microsoft.Storage/storageAccounts/blobServices/containers'; serviceBusNamespaceName='Microsoft.ServiceBus/namespaces'
        queueName='Microsoft.ServiceBus/namespaces/queues'; vaultName='Microsoft.KeyVault/vaults'
    }
    $document.parameters = [pscustomobject]@{}
    foreach ($key in $overrides.Keys) {
        Assert ((Resource $overrideSnapshot $overrideTypes[$key]).name.Split('/')[-1] -ceq $overrides[$key]) "Explicit $key retained verbatim at max length"
        $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$overrides[$key]}
    }
    Write-Json $parameterPath $document
    & $entry @arguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Valid maximum-length overrides accepted locally'
    $document.parameters = [pscustomobject]@{
        logicalIdentifier=@{value=(('LOUD <> !@#$/\.''_-+=' * 100).Substring(0,1024))}
    }
    Write-Json $parameterPath $document
    & $entry @arguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Full-length uppercase/punctuated identifier accepted without slugging'
    $document.parameters = [pscustomobject]@{
        appName=@{value='A1'}; planName=@{value='P'}; storageAccountName=@{value='abc'}
        containerName=@{value='a-b'}; serviceBusNamespaceName=@{value='Abc123'}
        queueName=@{value='Q'}; vaultName=@{value='Ab1'}
    }
    Write-Json $parameterPath $document
    & $entry @arguments | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Valid minimum-length overrides accepted without mandatory stage tokens'
    $document.parameters = [pscustomobject]@{logicalIdentifier=@{value=('x' * 1025)}}
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments } 'Reject overlong identifier rather than truncate'
    # Evaluate exact role GUID expressions with a fixed hypothetical principal.
    # Snapshot of main cannot allocate a real principal (nor should it).
    $accessValues = @{
        principalId='44444444-4444-4444-4444-444444444444'; grantBannerAccess=$true
        storageAccountName=(Resource $baseline 'Microsoft.Storage/storageAccounts').name
        containerName=(Resource $baseline 'Microsoft.Storage/storageAccounts/blobServices/containers').name.Split('/')[-1]
        serviceBusNamespaceName=(Resource $baseline 'Microsoft.ServiceBus/namespaces').name
        queueName=(Resource $baseline 'Microsoft.ServiceBus/namespaces/queues').name.Split('/')[-1]
        vaultName=(Resource $baseline 'Microsoft.KeyVault/vaults').name
    }
    $accessSnapshot = Snapshot -Values $accessValues -Template access
    $accessRepeat = Snapshot -Values $accessValues -Template access
    Assert ($accessSnapshot.predictedResources.Count -eq 4) 'Four assignments when secret grant opted in'
    Assert (($accessSnapshot.predictedResources.id | Sort-Object | ConvertTo-Json) -ceq
        ($accessRepeat.predictedResources.id | Sort-Object | ConvertTo-Json)) 'Role GUIDs stable for same scopes/principal/roles'
    foreach ($role in $accessSnapshot.predictedResources) {
        Assert ($role.name -cmatch '^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$') 'Evaluated stable role GUID'
        Assert ($role.id.Contains('/containers/') -or $role.id.Contains('/queues/') -or $role.id.Contains('/secrets/DemoBanner/')) 'Evaluated least-privilege child scope'
    }
    $accessValues.principalId='55555555-5555-5555-5555-555555555555'
    $changedPrincipal = Snapshot -Values $accessValues -Template access
    foreach ($role in $changedPrincipal.predictedResources) {
        Assert ($role.name -notin $accessSnapshot.predictedResources.name) 'Different principal changes role GUID'
    }
    $accessValues.principalId='44444444-4444-4444-4444-444444444444'
    $accessValues.containerName='another-container'
    $changedScope = Snapshot -Values $accessValues -Template access
    $changedBlobRole = @($changedScope.predictedResources | Where-Object { $_.id.Contains('/containers/') })[0]
    Assert ($changedBlobRole.name -notin $accessSnapshot.predictedResources.name) 'Different child scope changes role GUID'
    foreach ($role in $changedScope.predictedResources | Where-Object { -not $_.id.Contains('/containers/') }) {
        Assert ($role.name -in $accessSnapshot.predictedResources.name) 'Unchanged scopes preserve role GUID'
    }
    Assert (@(Get-ChildItem -LiteralPath $temporary -Filter 'contoso-infra-*.json').Count -eq 0) 'No local template under fixture directory'
    . (Join-Path $PSScriptRoot 'Test-SqlManagedInstance.ps1')
    Write-Output "PASS: $script:passed assertions; parser + Bicep build/lint + exact-script offline native mocks. Actual Azure CLI executions: 0."
} finally {
    foreach ($key in $environmentNames) {
        if ($null -eq $saved[$key]) {
            Remove-Item -LiteralPath "Env:$key" -ErrorAction SilentlyContinue
        } else {
            [Environment]::SetEnvironmentVariable($key, $saved[$key], 'Process')
        }
    }
    if (Test-Path -LiteralPath $temporary) { Remove-Item -LiteralPath $temporary -Recurse -Force -Confirm:$false -WhatIf:$false }
}
