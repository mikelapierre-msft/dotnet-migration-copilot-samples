#requires -Version 5.1
<#
.SYNOPSIS
Validates locally (default), or explicitly provisions ONLY dedicated Windows infrastructure.
.DESCRIPTION
No assessment, app publish/startup, SQL test, login, account switch, secret read/write,
deployment slot or slot swap. Uses a dedicated Windows app/plan; this is NOT an
adoption template for arbitrary existing resources. A repeat
invocation manages the same owned resources incrementally. Do not repoint these names
at unrelated resources. Existing apps/slots require a separately reviewed design.

Prerequisites: standalone Bicep CLI >= 0.34.44 with built-in types, PowerShell
5.1+. No app restore/packages are needed. Validate and -WhatIf run only local Bicep
build/lint with no restore; they never run Azure CLI or write files/environment.
No arguments are needed for local Validate or Provision -WhatIf. ParameterFile is
optional (bundled nonsecret defaults); a supplied ARM JSON file may override any
subset of template parameters. No placeholders need editing. Bicep owns ALL defaults
and naming; the wrapper does not reimplement them. Defaults: live, contosouniversity,
B1 Windows plan, Standard_LRS storage, Basic Service Bus, standard vault. These are
small supported tiers, NOT a price/availability recommendation. Location and vault
tenant come from the deployment RG/subscription unless explicitly overridden.
Names use type prefixes, stage and Bicep uniqueString (13 characters / 64 bits) of
lowercase subscription ID, RG name, location, stage, lowercase logicalIdentifier.
The full logicalIdentifier is hashed (1-1024 characters), not slugged/truncated.
Same context gives same names; changing any identity field creates different
resources, not a rename/migration. This reduces collisions, NOT an absolute global
availability guarantee. Explicit name overrides are validated, never repaired.
Changing identity/names/regions can leave old resources/roles behind.
Provision additionally needs Azure CLI on PATH, SubscriptionId, ResourceGroupName
and a pre-authenticated, absolute isolated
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
Defaults to the sole supported DedicatedWindowsApp: an owned,
stage-dedicated app, not an existing arbitrary target, slot or shared production app.
.PARAMETER Mode
Validate is nonmutating and default. Provision requires explicit selection and
ShouldProcess approval; -Mode Provision -WhatIf is LOCAL ONLY, not ARM what-if.
.PARAMETER ResourceGroupName
Existing RG by default. -CreateResourceGroup explicitly permits RG creation/update.
Its location is the default resource region; creating a new RG requires location
in the optional parameter file. No location/existence lookup is made by this script.
.PARAMETER ParameterFile
Optional sparse ARM JSON overrides. Omit for main.parameters.json (empty overrides;
defaults live in main.bicep). Names, SKUs, stage and logicalIdentifier are optional.
.PARAMETER AzureConfigDirectory
Provision only. Inferred from AZURE_CONFIG_DIR when omitted. Must be isolated.
.PARAMETER BicepPath
Explicit standalone executable wins, then PATH, then existing CLI/azd tool caches.
Never uses az bicep, installs tools, queries Azure or changes global CLI context.
.EXAMPLE
.\infra\Invoke-Infrastructure.ps1
.EXAMPLE
.\infra\Invoke-Infrastructure.ps1 -Mode Provision -WhatIf
# Local build/lint/parameter checks only; no cloud lookup or evaluated ARM names.
# Optional sparse golden.json: {"parameters":{"stage":{"value":"golden"}}}
.EXAMPLE
# FUTURE ONLY, after independent authorization/prerequisites; omit -WhatIf explicitly:
.\infra\Invoke-Infrastructure.ps1 -Mode Provision -SubscriptionId '<subscription-guid>' -ResourceGroupName '<owned-rg>' -AzureConfigDirectory '<absolute-isolated-cli-directory>' -Confirm
# Add -CreateResourceGroup ONLY if intended, plus -ParameterFile with location.
# e.g. {"parameters":{"location":{"value":"<approved-region>"}}}; no secret values.
#>
[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
param(
    [ValidateSet('Validate', 'Provision')][string]$Mode = 'Validate',
    [ValidateSet('DedicatedWindowsApp')][string]$TargetKind = 'DedicatedWindowsApp',
    [string]$ParameterFile = (Join-Path $PSScriptRoot 'main.parameters.json'),
    [string]$SubscriptionId,
    [string]$ResourceGroupName,
    [string]$AzureConfigDirectory = $env:AZURE_CONFIG_DIR,
    [string]$BicepPath,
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

if ($SubscriptionId) { Assert-Match 'SubscriptionId' $SubscriptionId '\A(?!00000000-0000-0000-0000-000000000000\z)[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z' }
if ($ResourceGroupName) { Assert-Match 'ResourceGroupName' $ResourceGroupName '\A(?!.*\.\z)[a-zA-Z0-9_().\-]{1,90}\z' }

if ($BicepPath) {
    $bicep = (Get-Command $BicepPath -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
} else {
    $bicep = $null
    $candidates = @(
        Get-Command bicep -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object { $_.Source }
        if ($env:AZURE_CONFIG_DIR) { Join-Path $env:AZURE_CONFIG_DIR 'bin\bicep.exe' }
        Join-Path $HOME '.azure\bin\bicep.exe'
        Join-Path $HOME '.azd\bin\bicep.exe'
        Join-Path $HOME '.az\*\azure\bin\bicep.exe'
        Join-Path $HOME '.az\*\azd\bin\bicep.exe'
        Join-Path $HOME '.azd-tenants\*\bin\bicep.exe'
    )
    foreach ($path in $candidates) {
        foreach ($candidate in @(Get-Item -Path $path -ErrorAction SilentlyContinue | Sort-Object FullName)) {
            # An old PATH/cache tool must not hide a compatible installed one.
            $text = Invoke-Checked $candidate.FullName @('--version')
            if ($text -match 'Bicep CLI version (\d+\.\d+\.\d+)' -and [version]$Matches[1] -ge [version]'0.34.44') {
                $bicep = $candidate.FullName; break
            }
        }
        if ($bicep) { break }
    }
    if (-not $bicep) { throw 'Standalone Bicep CLI >= 0.34.44 not found. Supply -BicepPath.' }
}
$template = Join-Path $PSScriptRoot 'main.bicep'
$versionText = Invoke-Checked $bicep @('--version')
if ($versionText -notmatch 'Bicep CLI version (\d+\.\d+\.\d+)' -or [version]$Matches[1] -lt [version]'0.34.44') {
    throw 'Standalone Bicep CLI >= 0.34.44 is required for the pinned API types.'
}
$compiled = Invoke-Checked $bicep @('build', $template, '--stdout', '--no-restore')
$arm = $compiled | ConvertFrom-Json
$null = Invoke-Checked $bicep @('lint', $template, '--no-restore')

if (-not (Test-Path -LiteralPath $ParameterFile -PathType Leaf)) { throw 'ParameterFile not found.' }
$parameterPath = (Resolve-Path -LiteralPath $ParameterFile).Path
$document = Get-Content -LiteralPath $parameterPath -Raw | ConvertFrom-Json
if (-not $document.PSObject.Properties['parameters']) { throw 'Expected an ARM parameters document.' }
$expected = @($arm.parameters.PSObject.Properties.Name)
$actual = @($document.parameters.PSObject.Properties | ForEach-Object { $_.Name })
foreach ($key in $actual) { if ($key -cnotin $expected) { throw "Unknown parameter: $key." } }
$p = @{}
foreach ($key in $actual) {
    $entry = $document.parameters.$key
    if (@($entry.PSObject.Properties).Count -ne 1 -or -not $entry.PSObject.Properties['value']) { throw "Only a literal value is allowed for $key." }
    $value = $entry.value
    $definition = $arm.parameters.$key
    if ($definition.type -eq 'bool') {
        if ($value -isnot [bool]) { throw "$key must be a JSON boolean." }
    } elseif ($value -isnot [string] -or [string]::IsNullOrWhiteSpace($value)) {
        throw "Supply a nonsecret, explicit value for $key."
    }
    foreach ($limit in @('minLength','maxLength')) {
        if ($definition.PSObject.Properties[$limit] -and
            (($limit -eq 'minLength' -and $value.Length -lt $definition.$limit) -or
             ($limit -eq 'maxLength' -and $value.Length -gt $definition.$limit))) { throw "Invalid $key length." }
    }
    if ($definition.PSObject.Properties['allowedValues'] -and $value -cnotin $definition.allowedValues) { throw "Unsupported $key." }
    $p[$key] = $value
}
# Only validate supplied values. Omitted values remain Bicep defaults, including
# deployment-context expressions, which local Validate deliberately does not resolve.
$patterns = @{
    location='\A[a-z][a-z0-9]{1,39}\z'
    tenantId='\A(?!00000000-0000-0000-0000-000000000000\z)[0-9a-fA-F]{8}(?:-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}\z'
    logicalIdentifier='\A[\s\S]{1,1024}\z'
    appName='\A[a-zA-Z0-9][a-zA-Z0-9-]{0,58}[a-zA-Z0-9]\z'
    planName='\A[a-zA-Z0-9-]{1,60}\z'
    storageAccountName='\A[a-z0-9]{3,24}\z'
    containerName='\A(?!.*--)[a-z0-9][a-z0-9-]{1,61}[a-z0-9]\z'
    serviceBusNamespaceName='\A[a-zA-Z][a-zA-Z0-9-]{4,48}[a-zA-Z0-9]\z'
    queueName='\A(?!.*\.\.)(?!.*//)[a-zA-Z0-9](?:[a-zA-Z0-9._/-]{0,258}[a-zA-Z0-9])?\z'
    vaultName='\A(?!.*--)[a-zA-Z][a-zA-Z0-9-]{1,22}[a-zA-Z0-9]\z'
}
foreach ($key in $patterns.Keys) {
    if ($p.ContainsKey($key)) { Assert-Match $key $p[$key] $patterns[$key] }
}
Write-Output 'Local parameter checks and Bicep build/lint passed. No Azure CLI invoked yet.'
Write-Warning 'NOT application-ready: external SQL/provider/startup EnsureCreated readiness and separate DemoBanner bootstrap/access remain operator prerequisites.'
if ($Mode -eq 'Validate') { return }
if (-not $PSCmdlet.ShouldProcess("$SubscriptionId/$ResourceGroupName (names resolved by main.bicep)",
    'Incrementally provision dedicated Windows infrastructure/RBAC and merge eight app settings (no app deployment)')) { return }

if (-not $SubscriptionId -or -not $ResourceGroupName -or -not $AzureConfigDirectory) {
    throw 'Provision requires SubscriptionId, ResourceGroupName and isolated AzureConfigDirectory (or AZURE_CONFIG_DIR).'
}
if ($CreateResourceGroup -and -not $p.ContainsKey('location')) { throw 'CreateResourceGroup requires an explicit location in ParameterFile.' }
if ($AzureConfigDirectory -notmatch '\A(?:[a-zA-Z]:[\\/]|\\\\[^\\/]+[\\/][^\\/]+(?:[\\/]|$))') {
    throw 'AzureConfigDirectory must be a fully qualified Windows drive or UNC path.'
}
$cliDirectory = [IO.Path]::GetFullPath($AzureConfigDirectory).TrimEnd('\', '/')
$defaultCli = [IO.Path]::GetFullPath((Join-Path $HOME '.azure')).TrimEnd('\', '/')
if ($cliDirectory -ieq $defaultCli -or $cliDirectory.StartsWith($defaultCli + '\', [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Select an isolated CLI directory outside the default .azure directory.'
}
if (-not (Test-Path -LiteralPath $cliDirectory -PathType Container)) { throw 'Pre-authenticated isolated CLI directory must already exist; script never logs in.' }
$az = (Get-Command az -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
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
        '--name','contoso-infra','--mode','Incremental','--template-file',$armPath,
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
    Assert-Match 'resolvedAppName output' $outputs.resolvedAppName.value $patterns.appName
    $arguments = @('webapp','config','appsettings','set','--resource-group',$ResourceGroupName,'--name',$outputs.resolvedAppName.value,'--settings')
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
