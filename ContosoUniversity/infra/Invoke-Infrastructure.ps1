#requires -Version 5.1
<#
.SYNOPSIS
Validates locally (default), or explicitly provisions ONLY dedicated Windows infrastructure.
.DESCRIPTION
No assessment, app publish/startup, SQL test, login, account switch, secret read/write,
deployment slot or slot swap. Use an operator-selected dedicated app/plan and resource
names; this is NOT an adoption template for arbitrary existing resources. A repeat
invocation manages the same owned resources incrementally. Do not repoint these names
at unrelated resources. Existing apps/slots require a separately reviewed design.

Prerequisites: standalone Bicep CLI >= 0.34.44 with built-in types, Azure CLI on PATH, PowerShell
5.1+. No app restore/packages are needed. Validate and -WhatIf run only local Bicep
build/lint with no restore; they never run Azure CLI or write files/environment.
Supply a COPY of main.parameters.json, replacing ALL REPLACE placeholders.
Subscription, tenant, region, resource group, isolated CLI directory, names/SKUs and
stage are operator inputs. Provision requires a pre-authenticated, absolute isolated
CLI directory (NOT the default .azure directory) for that tenant/subscription.
No automatic login, extension installation or provider registration is performed.
The operator must separately verify region/SKU availability, name ownership,
Azure public-cloud target, permissions/policy and resource-provider registration.

Future provisioning needs resource write permissions and roleAssignments/write at the
specific child scopes. The app gets only container Blob Data Contributor, queue
Sender AND Receiver, and optionally DemoBanner-secret Secrets User. No operator data
roles are assigned. First provision with grantBannerAccess=false. An independently
authorized operator must then bootstrap DemoBanner in the RBAC vault WITHOUT using
this script; rerun explicitly with grantBannerAccess=true. Never broaden to vault
scope if policy blocks secret scope. RBAC propagation/live access are NOT validated.
Changing true back to false does not remove prior roles in incremental ARM mode.

SQL IS EXTERNAL AND UNCHANGED. DefaultConnection is still integrated-security LocalDB;
both Global.asax.cs and Data/SchoolContextFactory.cs use the existing provider.
Before any separate application deployment, provide separately approved,
existing-provider-compatible SQL connectivity/configuration without guessing support
for managed-identity connection keywords. Startup UNCONDITIONALLY calls the initializer;
EnsureCreated and seeding can run. Review/authorize schema/startup readiness against
an appropriate database separately. Infrastructure is NOT deployment-ready proof.
No database connection strings or APPLICATIONINSIGHTS_CONNECTION_STRING are changed.
Only the eight owned application keys are merged by Azure CLI appsettings set;
unrelated settings/connection strings remain. Reconfiguration of an already deployed
owned app can recycle it: schedule separately; this script never starts/tests it.
No rollback/delete/complete deployment or automatic next phase. Partial failures
stop immediately; rerun with the same names after operator diagnosis.
.PARAMETER TargetKind
Explicit target-design choice. Only DedicatedWindowsApp is supported: an owned,
stage-dedicated app, not an existing arbitrary target, slot or shared production app.
.PARAMETER Mode
Validate is nonmutating and default. Provision requires explicit selection and
ShouldProcess approval; -Mode Provision -WhatIf is LOCAL ONLY, not ARM what-if.
.PARAMETER ResourceGroupName
Existing RG by default. -CreateResourceGroup explicitly permits RG creation/update.
.PARAMETER BicepPath
Standalone executable path or command; never uses az bicep (which may install tools).
.EXAMPLE
.\infra\Invoke-Infrastructure.ps1 -TargetKind DedicatedWindowsApp -Mode Validate -ParameterFile C:\operator\stage.json -SubscriptionId '<GUID>' -ResourceGroupName '<RG>' -AzureConfigDirectory C:\operator\isolated-cli -BicepPath C:\tools\bicep.exe
.EXAMPLE
.\infra\Invoke-Infrastructure.ps1 -TargetKind DedicatedWindowsApp -Mode Provision -WhatIf -ParameterFile C:\operator\stage.json -SubscriptionId '<GUID>' -ResourceGroupName '<RG>' -AzureConfigDirectory C:\operator\isolated-cli -BicepPath C:\tools\bicep.exe
.EXAMPLE
# FUTURE ONLY, after independent authorization/prerequisites; omit -WhatIf explicitly:
.\infra\Invoke-Infrastructure.ps1 -TargetKind DedicatedWindowsApp -Mode Provision -ParameterFile C:\operator\stage.json -SubscriptionId '<GUID>' -ResourceGroupName '<RG>' -AzureConfigDirectory C:\operator\isolated-cli -BicepPath C:\tools\bicep.exe -Confirm
# Add -CreateResourceGroup only if creation of that RG is expressly intended.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Validate', 'Provision')][string]$Mode = 'Validate',
    [Parameter(Mandatory = $true)][ValidateSet('DedicatedWindowsApp')][string]$TargetKind,
    [Parameter(Mandatory = $true)][string]$ParameterFile,
    [Parameter(Mandatory = $true)][string]$SubscriptionId,
    [Parameter(Mandatory = $true)][string]$ResourceGroupName,
    [Parameter(Mandatory = $true)][string]$AzureConfigDirectory,
    [string]$BicepPath = 'bicep',
    [switch]$CreateResourceGroup
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Assert-Match([string]$Name, [string]$Value, [string]$Pattern) {
    if ($Value -cnotmatch $Pattern) { throw "Invalid $Name." }
}

function Invoke-Checked([string]$Executable, [string[]]$Arguments) {
    # Capture stdout; Azure results are never echoed wholesale. No az --debug.
    $result = & $Executable @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Local/native command failed (exit $LASTEXITCODE): $([IO.Path]::GetFileName($Executable)) $($Arguments[0])" }
    return ($result -join [Environment]::NewLine)
}

Assert-Match 'SubscriptionId' $SubscriptionId '\A(?!00000000-0000-0000-0000-000000000000\z)[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z'
Assert-Match 'ResourceGroupName' $ResourceGroupName '\A[a-zA-Z0-9_()\-][a-zA-Z0-9_().\-]{0,88}[a-zA-Z0-9_()\-]\z'
if ($AzureConfigDirectory -notmatch '\A(?:[a-zA-Z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+(?:[\\/]|$))') {
    throw 'AzureConfigDirectory must be a fully qualified Windows drive or UNC path.'
}
$cliDirectory = [IO.Path]::GetFullPath($AzureConfigDirectory).TrimEnd('\', '/')
$defaultCli = [IO.Path]::GetFullPath((Join-Path $HOME '.azure')).TrimEnd('\', '/')
if ($cliDirectory -ieq $defaultCli -or $cliDirectory.StartsWith($defaultCli + [IO.Path]::DirectorySeparatorChar, [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Select an isolated CLI directory outside the default .azure directory.'
}
if (-not (Test-Path -LiteralPath $ParameterFile -PathType Leaf)) { throw 'ParameterFile not found.' }
$parameterPath = (Resolve-Path -LiteralPath $ParameterFile).Path
$document = Get-Content -LiteralPath $parameterPath -Raw | ConvertFrom-Json
if (-not $document.PSObject.Properties['parameters']) { throw 'Expected an ARM parameters document.' }
$expected = @('stage','location','tenantId','appName','planName','planSku','storageAccountName','storageSku',
    'containerName','serviceBusNamespaceName','serviceBusSku','queueName','vaultName','vaultSku','grantBannerAccess')
$actual = @($document.parameters.PSObject.Properties.Name)
if (@(Compare-Object ($expected | Sort-Object) ($actual | Sort-Object)).Count) { throw 'Parameter names must exactly match main.parameters.json.' }
$p = @{}
foreach ($key in $expected) {
    $entry = $document.parameters.$key
    if (@($entry.PSObject.Properties).Count -ne 1 -or -not $entry.PSObject.Properties['value']) { throw "Only a literal value is allowed for $key." }
    $value = $entry.value
    if ($key -eq 'grantBannerAccess') {
        if ($value -isnot [bool]) { throw 'grantBannerAccess must be a JSON boolean.' }
    } elseif ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value) -or $value -match 'REPLACE|<|>') {
        throw "Supply a nonsecret, explicit value for $key."
    }
    $p[$key] = $value
}
Assert-Match 'stage' $p.stage '\A(live|golden)\z'
Assert-Match 'location' $p.location '\A[a-z][a-z0-9]{1,39}\z'
Assert-Match 'tenantId' $p.tenantId '\A(?!00000000-0000-0000-0000-000000000000\z)[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z'
Assert-Match 'appName' $p.appName '\A[a-z][a-z0-9-]{0,58}[a-z0-9]\z'
Assert-Match 'planName' $p.planName '\A[a-z][a-z0-9-]{0,38}[a-z0-9]\z'
Assert-Match 'storageAccountName' $p.storageAccountName '\A[a-z0-9]{3,24}\z'
Assert-Match 'containerName' $p.containerName '\A[a-z0-9][a-z0-9-]{1,61}[a-z0-9]\z'
Assert-Match 'serviceBusNamespaceName' $p.serviceBusNamespaceName '\A[a-z][a-z0-9-]{4,48}[a-z0-9]\z'
Assert-Match 'queueName' $p.queueName '\A[a-z][a-z0-9-]{1,258}[a-z0-9]\z'
Assert-Match 'vaultName' $p.vaultName '\A[a-z][a-z0-9-]{1,22}[a-z0-9]\z'
foreach ($key in @('appName','planName','containerName','serviceBusNamespaceName','queueName','vaultName')) {
    if ($p[$key].Contains('--') -or $p[$key] -cnotmatch "(^|-)$($p.stage)(-|$)" -or
        $p[$key] -cmatch "(^|-)$(if ($p.stage -eq 'live') { 'golden' } else { 'live' })(-|$)") {
        throw "$key must contain only the selected stage as a hyphen-delimited token; no double hyphens."
    }
}
if (-not $p.storageAccountName.EndsWith($p.stage, [StringComparison]::Ordinal)) { throw 'Storage account name must end with the selected stage.' }
foreach ($key in @('containerName','queueName')) {
    if (-not $p[$key].EndsWith("-$($p.stage)", [StringComparison]::Ordinal)) { throw "$key must end with -$($p.stage)." }
}
if ($p.planSku -cnotin @('B1','B2','B3','S1','S2','S3','P1v3','P2v3','P3v3')) { throw 'Unsupported Windows planSku.' }
if ($p.storageSku -cnotin @('Standard_LRS','Standard_ZRS','Standard_GRS','Standard_RAGRS')) { throw 'Unsupported storageSku.' }
if ($p.serviceBusSku -cnotin @('Basic','Standard')) { throw 'Unsupported serviceBusSku.' }
if ($p.vaultSku -cnotin @('standard','premium')) { throw 'Unsupported vaultSku.' }

$bicep = (Get-Command $BicepPath -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$az = (Get-Command az -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$template = Join-Path $PSScriptRoot 'main.bicep'
$versionText = Invoke-Checked $bicep @('--version')
if ($versionText -notmatch 'Bicep CLI version (\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt [version]'0.34.44') {
    throw 'Standalone Bicep CLI >= 0.34.44 is required for the pinned API types.'
}
$compiled = Invoke-Checked $bicep @('build', $template, '--stdout', '--no-restore')
$null = $compiled | ConvertFrom-Json
$null = Invoke-Checked $bicep @('lint', $template, '--no-restore')
Write-Output 'Local parameter checks and Bicep build/lint passed. No Azure CLI invoked yet.'
Write-Warning 'NOT application-ready: external SQL/provider/startup EnsureCreated readiness and separate DemoBanner bootstrap/access remain operator prerequisites.'
if ($Mode -eq 'Validate') { return }
if (-not $PSCmdlet.ShouldProcess("$SubscriptionId/$ResourceGroupName/$($p.appName) [$($p.stage)]",
    'Incrementally provision dedicated Windows infrastructure/RBAC and merge eight app settings (no app deployment)')) { return }

if (-not (Test-Path -LiteralPath $cliDirectory -PathType Container)) { throw 'Pre-authenticated isolated CLI directory must already exist; script never logs in.' }
$environmentNames = @('AZURE_CONFIG_DIR','AZURE_CORE_COLLECT_TELEMETRY','AZURE_CORE_CHECK_VERSION','AZURE_EXTENSION_USE_DYNAMIC_INSTALL')
$saved = @{}
foreach ($name in $environmentNames) { $saved[$name] = [Environment]::GetEnvironmentVariable($name, 'Process') }
$armPath = $null
try {
    [Environment]::SetEnvironmentVariable('AZURE_CONFIG_DIR', $cliDirectory, 'Process')
    [Environment]::SetEnvironmentVariable('AZURE_CORE_COLLECT_TELEMETRY', 'no', 'Process')
    [Environment]::SetEnvironmentVariable('AZURE_CORE_CHECK_VERSION', 'false', 'Process')
    [Environment]::SetEnvironmentVariable('AZURE_EXTENSION_USE_DYNAMIC_INSTALL', 'no', 'Process')
    # Pass compiled JSON, NOT .bicep, to CLI: no implicit CLI Bicep install/version
    # check, remote module restore or global configuration edits.
    $armPath = Join-Path ([IO.Path]::GetTempPath()) ("contoso-infra-" + [guid]::NewGuid().ToString('N') + '.json')
    [IO.File]::WriteAllText($armPath, $compiled, (New-Object Text.UTF8Encoding($false)))
    $common = @('--subscription', $SubscriptionId, '--only-show-errors')
    if ($CreateResourceGroup) {
        $null = Invoke-Checked $az (@('group','create','--name',$ResourceGroupName,'--location',$p.location,'--output','none') + $common)
    }
    # Exactly Incremental; no hidden cloud validation/what-if/account/provider commands.
    $raw = Invoke-Checked $az (@('deployment','group','create','--resource-group',$ResourceGroupName,
        '--name',"contoso-$($p.stage)-infra",'--mode','Incremental','--template-file',$armPath,
        '--parameters',"@$parameterPath",'--query','properties.outputs','--output','json') + $common)
    $outputs = $raw | ConvertFrom-Json
    $settings = $outputs.appSettings.value
    $owned = @('StorageServiceUri','StorageContainerName','ServiceBusFullyQualifiedNamespace','ServiceBusQueueName',
        'KeyVaultUri','DemoBannerSecretName','DemoStage','AzureCredentialMode')
    # Eight keys: the contract's seven feature/stage settings plus explicit credential mode.
    # appSettings is an output from this persisted template, not operator-supplied secrets.
    if (@(Compare-Object ($owned | Sort-Object) (@($settings.PSObject.Properties.Name) | Sort-Object)).Count) {
        throw 'Unexpected appSettings output; no settings applied.'
    }
    $arguments = @('webapp','config','appsettings','set','--resource-group',$ResourceGroupName,'--name',$p.appName,'--settings')
    foreach ($key in $owned) { $arguments += "$key=$($settings.$key)" }
    $null = Invoke-Checked $az ($arguments + @('--output','none') + $common)
    foreach ($key in @('appId','appUrl','containerId','queueId','bannerScope')) { Write-Output "$key=$($outputs.$key.value)" }
    Write-Output "Configured keys: $($owned -join ', ')."
    Write-Warning 'Infrastructure only. No application deployment or live access/SQL/startup test performed. Allow RBAC propagation; bootstrap DemoBanner separately and explicitly enable secret-scoped access.'
} finally {
    foreach ($name in $environmentNames) {
        if ($null -eq $saved[$name]) {
            Remove-Item -LiteralPath "Env:$name" -ErrorAction SilentlyContinue -WhatIf:$false -Confirm:$false
        } else {
            [Environment]::SetEnvironmentVariable($name, $saved[$name], 'Process')
        }
    }
    if ($armPath -and (Test-Path -LiteralPath $armPath -PathType Leaf)) { Remove-Item -LiteralPath $armPath -Force -WhatIf:$false -Confirm:$false }
}
