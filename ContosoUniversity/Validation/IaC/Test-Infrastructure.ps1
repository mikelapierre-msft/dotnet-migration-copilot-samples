#requires -Version 5.1
<#
.SYNOPSIS
Local-only checks of the exact persisted entry point/templates; no Pester/packages.
.DESCRIPTION
Runs standalone Bicep, parser and ARM structure checks. Every execution of the
entry point is forced through a temporary az.cmd which invokes ONLY Mock-Az.ps1.
No actual az executable, account, endpoint, credential or application is used.
The harness writes only named temporary fixtures, and removes/restores them in finally.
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

$temporary = Join-Path ([IO.Path]::GetTempPath()) ('contoso iac tests-' + [guid]::NewGuid().ToString('N'))
$saved = @{}
$environmentNames = @('PATH','AZURE_CONFIG_DIR','AZURE_CORE_COLLECT_TELEMETRY','AZURE_CORE_CHECK_VERSION',
    'AZURE_EXTENSION_USE_DYNAMIC_INSTALL','CONTOSO_IAC_MOCK_DIRECTORY','CONTOSO_IAC_MOCK_FAIL')
foreach ($key in $environmentNames) { $saved[$key] = [Environment]::GetEnvironmentVariable($key, 'Process') }
try {
    foreach ($path in @($entry, $PSCommandPath, (Join-Path $PSScriptRoot 'Mock-Az.ps1'))) {
        $tokens = $null; $errors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$errors)
        Assert ($errors.Count -eq 0) "PowerShell parser: $path"
    }
    $armJson = (& $bicep build (Join-Path $infra 'main.bicep') --stdout --no-restore) -join "`n"
    Assert ($LASTEXITCODE -eq 0) 'Bicep build main'
    $arm = $armJson | ConvertFrom-Json
    foreach ($name in @('main','access')) {
        & $bicep lint (Join-Path $infra "$name.bicep") --no-restore
        Assert ($LASTEXITCODE -eq 0) "Bicep lint $name"
    }
    $resources = @($arm.resources)
    Assert ($resources.Count -eq 9) 'Only eight infrastructure resources and one RBAC nested deployment'
    $site = @($resources | Where-Object type -eq 'Microsoft.Web/sites')[0]
    $plan = @($resources | Where-Object type -eq 'Microsoft.Web/serverfarms')[0]
    $storage = @($resources | Where-Object type -eq 'Microsoft.Storage/storageAccounts')[0]
    $container = @($resources | Where-Object type -eq 'Microsoft.Storage/storageAccounts/blobServices/containers')[0]
    $bus = @($resources | Where-Object type -eq 'Microsoft.ServiceBus/namespaces')[0]
    $vault = @($resources | Where-Object type -eq 'Microsoft.KeyVault/vaults')[0]
    $deployment = @($resources | Where-Object type -eq 'Microsoft.Resources/deployments')[0]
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
    Assert ($roles[0].scope -eq "[format('Microsoft.Storage/storageAccounts/{0}/blobServices/{1}/containers/{2}', parameters('storageAccountName'), 'default', parameters('containerName'))]") 'Container scope'
    $queueScope = "[format('Microsoft.ServiceBus/namespaces/{0}/queues/{1}', parameters('serviceBusNamespaceName'), parameters('queueName'))]"
    Assert ($roles[1].scope -eq $queueScope -and $roles[2].scope -eq $queueScope) 'Both queue scopes'
    Assert ($roles[3].scope -eq "[format('Microsoft.KeyVault/vaults/{0}/secrets/{1}', parameters('vaultName'), 'DemoBanner')]") 'DemoBanner secret scope ONLY'
    Assert ($roles[3].condition -eq "[parameters('grantBannerAccess')]") 'Explicit banner bootstrap gate'
    Assert ($armJson -notmatch 'Microsoft\.Sql/|Microsoft\.Insights/|Microsoft\.Container|listKeys|listSecrets|connectionStrings') 'No expansion, SQL, secrets or keys'
    $owned = @('StorageServiceUri','StorageContainerName','ServiceBusFullyQualifiedNamespace','ServiceBusQueueName',
        'KeyVaultUri','DemoBannerSecretName','DemoStage','AzureCredentialMode')
    Assert (@(Compare-Object ($owned | Sort-Object) (@($arm.outputs.appSettings.value.PSObject.Properties.Name) | Sort-Object)).Count -eq 0) 'Exact eight keys'
    Assert ($arm.outputs.appSettings.value.AzureCredentialMode -eq 'ManagedIdentity') 'Explicit MI mode'
    Assert ($arm.outputs.appSettings.value.DemoBannerSecretName -eq 'DemoBanner') 'Direct SDK secret name'
    [xml]$web = Get-Content -LiteralPath (Join-Path $workspace 'Web.config') -Raw
    foreach ($key in $owned) { Assert (@($web.configuration.appSettings.add | Where-Object key -ceq $key).Count -eq 1) "Key mirrors actual Web.config: $key" }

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
    $outputs = [ordered]@{ appSettings=@{value=$fixtureSettings} }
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
    foreach ($key in $values.Keys) { $document.parameters.$key.value = $values[$key] }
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
    & $entry @arguments -Mode Provision -WhatIf -CreateResourceGroup | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Provision WhatIf including RG option invokes zero az commands'
    foreach ($key in $beforeEnvironment.Keys) {
        Assert ([Environment]::GetEnvironmentVariable($key, 'Process') -ceq $beforeEnvironment[$key]) "Validate/WhatIf preserve environment $key"
    }
    # Negative inputs must all fail before the executable boundary.
    foreach ($case in @(
        @('stage','production'), @('stage','LIVE'), @('planSku','F1'), @('storageSku','Premium_LRS'),
        @('serviceBusSku','Premium'), @('vaultSku','Standard'), @('location','east us'),
        @('tenantId','not-a-guid'), @('appName','cu-golden-offline'), @('vaultName','cu--live-kv'),
        @('containerName','teaching-materials-golden'), @('queueName','notifications-live/../golden'),
        @('storageAccountName','cuofflinegolden'), @('grantBannerAccess','false')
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
    Expect-Failure { & $entry @badArguments } 'Reject relative CLI directory'
    $badArguments = $arguments.Clone(); $badArguments.AzureConfigDirectory='C:relative'
    Expect-Failure { & $entry @badArguments } 'Reject drive-relative CLI directory'
    $badArguments = $arguments.Clone(); $badArguments.AzureConfigDirectory=Join-Path $HOME '.azure'
    Expect-Failure { & $entry @badArguments } 'Reject default CLI directory'
    $badArguments = $arguments.Clone(); $badArguments.BicepPath=Join-Path $temporary 'absent.exe'
    Expect-Failure { & $entry @badArguments } 'Reject missing tool'
    Expect-Failure { & $entry @arguments -Mode Invalid } 'Reject invalid mode'
    $badArguments = $arguments.Clone(); $badArguments.TargetKind='Slot'
    Expect-Failure { & $entry @badArguments } 'Reject unsupported slot/adoption design'
    $badArguments = $arguments.Clone(); $badArguments.ParameterFile=Join-Path $infra 'main.parameters.json'
    Expect-Failure { & $entry @badArguments } 'Nonsecret example placeholders fail closed'
    $document.parameters | Add-Member -NotePropertyName 'clientSecret' -NotePropertyValue @{value='not-a-real-secret'}
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments } 'Reject unknown/credential parameter'
    $document.parameters.PSObject.Properties.Remove('clientSecret')
    $document.parameters.PSObject.Properties.Remove('vaultSku')
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments } 'Reject missing required template parameter'
    $document.parameters | Add-Member -NotePropertyName 'vaultSku' -NotePropertyValue @{value='standard'}
    Write-Json $parameterPath $document
    Assert (@(Read-Calls).Count -eq 0) 'Every invalid argument rejected before az'

    # Future Provision paths execute ONLY Mock-Az.ps1 through shadow az.cmd.
    & $entry @arguments -Mode Provision -Confirm:$false | Out-Null
    $calls = @(Read-Calls)
    Assert ($calls.Count -eq 2) 'Provision existing RG: deployment and settings merge only'
    Assert ($calls[0].arguments[0] -eq 'deployment' -and $calls[1].arguments[0] -eq 'webapp') 'No hidden probes'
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
    foreach ($key in @('appName','planName','containerName','serviceBusNamespaceName','queueName','vaultName','storageAccountName')) {
        $document.parameters.$key.value = $values[$key].Replace('live','golden')
    }
    $document.parameters.stage.value = 'golden'
    $document.parameters.grantBannerAccess.value = $true
    Write-Json $parameterPath $document
    & $entry @arguments -Mode Provision -WhatIf | Out-Null
    Assert (@(Read-Calls).Count -eq 0) 'Golden, banner opt-in and WhatIf remain local only'
    Assert (@(Get-ChildItem -LiteralPath $temporary -Filter 'contoso-infra-*.json').Count -eq 0) 'No local template under fixture directory'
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
