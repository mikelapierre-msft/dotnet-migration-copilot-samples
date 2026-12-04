#requires -Version 5.1
<#
.SYNOPSIS
Validates locally, prepares secretless Entra sign-in, or enables it on an existing app.
.DESCRIPTION
Uses the currently signed-in Azure CLI profile and explicit subscription, without
login/account switches or credential copies. Validate and -WhatIf are offline.
Prepare creates/reuses an owned single-tenant registration with an Admin app role,
assigns the current CLI user that role, creates a dedicated user-assigned identity,
and configures federation. Any tenant user may sign in; no assignment is required.
It preserves the site's existing system-assigned identity and existing settings.
No passwords/client secrets, backend resource provisioning, SQL changes, application
deployment, Git operations or automatic site start/stop occur in this script.

Deploy the tested MVC artifact separately BEFORE Enable. Enable changes only the
site's authentication configuration, after rechecking the registration and federation.
Current-profile Graph application/role-assignment permissions and managed identity/
site configuration write permissions are required. No tenant-wide directory roles
or Graph application permissions are granted to either identity.
.EXAMPLE
.\infra\Invoke-EntraAuthentication.ps1
.EXAMPLE
.\infra\Invoke-EntraAuthentication.ps1 -Mode Prepare -SubscriptionId '<guid>' -ResourceGroupName '<rg>' -AppName '<existing-app>' -Confirm
.EXAMPLE
.\infra\Invoke-EntraAuthentication.ps1 -Mode Enable -SubscriptionId '<guid>' -ResourceGroupName '<rg>' -AppName '<existing-app>' -Confirm
#>
[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact='High')]
param(
    [ValidateSet('Validate','Prepare','Enable')][string]$Mode = 'Validate',
    [string]$SubscriptionId,
    [string]$ResourceGroupName,
    [string]$AppName,
    [string]$BicepPath
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$template = Join-Path $PSScriptRoot 'entra-authentication.bicep'
if (-not $BicepPath) {
    $command = Get-Command bicep -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command) { $BicepPath = $command.Source }
    elseif (Test-Path -LiteralPath (Join-Path $HOME '.azure\bin\bicep.exe')) { $BicepPath = Join-Path $HOME '.azure\bin\bicep.exe' }
}
if (-not $BicepPath -or -not (Test-Path -LiteralPath $BicepPath -PathType Leaf)) { throw 'Provide an existing BicepPath.' }
$compiled = @(& $BicepPath build $template --stdout --no-restore)
if ($LASTEXITCODE) { throw 'Authentication Bicep build failed.' }
& $BicepPath lint $template --no-restore
if ($LASTEXITCODE) { throw 'Authentication Bicep lint failed.' }
if ($Mode -eq 'Validate' -or $WhatIfPreference) {
    [pscustomobject]@{mode=$Mode;offline=$true;templateValidated=$true;azureCalls=0}
    return
}
$subscription = [Guid]::Empty
if (-not [Guid]::TryParse($SubscriptionId,[ref]$subscription) -or $subscription -eq [Guid]::Empty) { throw 'SubscriptionId is required.' }
if ([string]::IsNullOrWhiteSpace($ResourceGroupName) -or $ResourceGroupName -match '[/\\]') { throw 'ResourceGroupName is required.' }
if ($AppName -notmatch '^[a-zA-Z0-9][a-zA-Z0-9-]{0,58}[a-zA-Z0-9]$') { throw 'Provide the existing AppName.' }
if (-not $PSCmdlet.ShouldProcess("$SubscriptionId/$ResourceGroupName/$AppName","$Mode secretless Entra authentication")) { return }
$az = (Get-Command az -CommandType Application -ErrorAction Stop | Select-Object -First 1).Source
$azPrefix = @()
if ([IO.Path]::GetExtension($az) -eq '.cmd') {
    # Avoid cmd.exe interpreting Graph query '&' characters as extra commands.
    $python = Join-Path (Split-Path (Split-Path $az -Parent) -Parent) 'python.exe'
    if (-not (Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Azure CLI installer Python executable was not found.' }
    $az = $python
    $azPrefix = @('-IBm','azure.cli')
}
$temporary = Join-Path ([IO.Path]::GetTempPath()) ('contoso-entra-' + [Guid]::NewGuid().ToString('N'))
[void][IO.Directory]::CreateDirectory($temporary)
$utf8 = New-Object Text.UTF8Encoding($false)
function Invoke-Azure([string[]]$Arguments) {
    $output = @(& $az @azPrefix @Arguments --subscription $SubscriptionId --only-show-errors --output json 2>&1)
    if ($LASTEXITCODE) {
        $message = ($output | ForEach-Object {$_.ToString()}) -join "`n"
        throw "Azure operation failed: $message"
    }
    if (-not $output.Count) { return $null }
    try { return (($output | ForEach-Object {$_.ToString()}) -join "`n") | ConvertFrom-Json }
    catch { throw 'Azure operation returned invalid JSON; raw configuration output suppressed.' }
}
function Graph([string]$Method,[string]$Path,$Body=$null) {
    $arguments = @('rest','--method',$Method,'--url',('https://graph.microsoft.com/v1.0/' + $Path))
    if ($null -ne $Body) {
        $bodyPath = Join-Path $temporary ([Guid]::NewGuid().ToString('N') + '.json')
        [IO.File]::WriteAllText($bodyPath,($Body | ConvertTo-Json -Depth 20 -Compress),$utf8)
        $arguments += @('--body',('@' + $bodyPath),'--headers','Content-Type=application/json')
    }
    return Invoke-Azure $arguments
}
function Single($Response,[string]$Description,[switch]$Optional) {
    if ($Response.PSObject.Properties['@odata.nextLink']) { throw "Ambiguous paginated $Description; no item selected." }
    $items = @($Response.value)
    if ($items.Count -eq 0 -and $Optional) { return $null }
    if ($items.Count -ne 1) { throw "Expected one $Description; found $($items.Count)." }
    return $items[0]
}
try {
    $context = Invoke-Azure @('account','show','--query','{tenantId:tenantId,userType:user.type,cloud:environmentName}')
    if ($context.userType -ne 'user') { throw 'Current CLI profile must be the user selected for the initial Admin assignment.' }
    if ($context.cloud -ne 'AzureCloud') { throw 'This federation workflow targets Azure public cloud only.' }
    $tenant = $context.tenantId
    $me = Graph 'GET' 'me?$select=id'
    $site = Invoke-Azure @('webapp','show','-g',$ResourceGroupName,'-n',$AppName,
        '--query','{id:id,host:defaultHostName,kind:kind,location:location,principalId:identity.principalId}')
    if ($site.kind -match 'linux|container' -or -not $site.principalId -or $site.host -ne "$AppName.azurewebsites.net") {
        throw 'Expected an existing dedicated Windows app with its system-assigned identity.'
    }
    $systemPrincipal = $site.principalId
    $callback = "https://$($site.host)/.auth/login/aad/callback"
    $displayName = "$AppName-signin"
    $filter = [Uri]::EscapeDataString("displayName eq '$displayName'")
    $application = Single (Graph 'GET' ("applications?`$filter=$filter&`$select=id,appId,displayName,signInAudience,web,appRoles")) 'owned sign-in registration' -Optional
    if (-not $application) {
        if ($Mode -ne 'Prepare') { throw 'Run Prepare before Enable.' }
        $application = Graph 'POST' 'applications' @{
            displayName=$displayName
            signInAudience='AzureADMyOrg'
            web=@{
                redirectUris=@($callback)
                implicitGrantSettings=@{enableIdTokenIssuance=$true;enableAccessTokenIssuance=$false}
            }
            appRoles=@(@{
                id=[Guid]::NewGuid().ToString(); allowedMemberTypes=@('User')
                description='Receive and manage application notifications.'
                displayName='Admin';isEnabled=$true;value='Admin'
            })
        }
    }
    if ($application.signInAudience -ne 'AzureADMyOrg' -or $callback -notin @($application.web.redirectUris)) {
        throw 'Existing registration does not match the intended tenant/callback; no overwrite.'
    }
    if (-not $application.web.implicitGrantSettings.enableIdTokenIssuance) {
        if ($Mode -ne 'Prepare') { throw 'Run Prepare to enable ID tokens for the sign-in flow.' }
        $null = Graph 'PATCH' "applications/$($application.id)" @{
            web=@{implicitGrantSettings=@{
                enableIdTokenIssuance=$true
                enableAccessTokenIssuance=[bool]$application.web.implicitGrantSettings.enableAccessTokenIssuance
            }}
        }
    }
    $adminRole = @($application.appRoles | Where-Object {$_.value -ceq 'Admin' -and $_.isEnabled})
    if ($adminRole.Count -ne 1) { throw 'Expected exactly one enabled Admin app role.' }
    $client = $application.appId
    $filter = [Uri]::EscapeDataString("appId eq '$client'")
    $servicePrincipal = Single (Graph 'GET' ("servicePrincipals?`$filter=$filter&`$select=id,appId,appRoleAssignmentRequired")) 'application service principal' -Optional
    if (-not $servicePrincipal) {
        if ($Mode -ne 'Prepare') { throw 'Application service principal missing.' }
        $servicePrincipal = Graph 'POST' 'servicePrincipals' @{appId=$client;appRoleAssignmentRequired=$false}
    }
    if ($servicePrincipal.appRoleAssignmentRequired) { throw 'Registration requires assignment, contrary to the approved tenant-wide audience.' }
    $assignments = Graph 'GET' ("servicePrincipals/$($servicePrincipal.id)/appRoleAssignedTo?`$select=principalId,appRoleId")
    if ($assignments.PSObject.Properties['@odata.nextLink']) { throw 'Application role assignments require pagination; no duplicate assignment attempted.' }
    $assigned = @($assignments.value | Where-Object {$_.principalId -eq $me.id -and $_.appRoleId -eq $adminRole[0].id})
    if (-not $assigned.Count) {
        if ($Mode -ne 'Prepare') { throw 'Initial user Admin assignment missing.' }
        $null = Graph 'POST' "servicePrincipals/$($servicePrincipal.id)/appRoleAssignedTo" @{
            principalId=$me.id;resourceId=$servicePrincipal.id;appRoleId=$adminRole[0].id
        }
    }
    $jsonPath = Join-Path $temporary 'authentication.json'
    [IO.File]::WriteAllText($jsonPath,($compiled -join "`n"),$utf8)
    $deploymentName = 'entra-' + $AppName
    $location = ([string]$site.location).Replace(' ','').ToLowerInvariant()
    $arguments = @('deployment','group','create','-g',$ResourceGroupName,'-n',$deploymentName,
        '--template-file',$jsonPath,'--parameters',"appName=$AppName","tenantId=$tenant","location=$location","clientId=$client",
        ('enableAuthentication=' + ($Mode -eq 'Enable').ToString().ToLowerInvariant()))
    if ($Mode -eq 'Prepare') {
        $deployment = Invoke-Azure $arguments
        $outputs = $deployment.properties.outputs
        $identityId = $outputs.identityId.value
        $identityClientId = $outputs.identityClientId.value
        $identityPrincipalId = $outputs.identityPrincipalId.value
        $attached = Invoke-Azure @('webapp','identity','show','-g',$ResourceGroupName,'-n',$AppName)
        $alreadyAttached = $null -ne $attached.userAssignedIdentities -and
            @($attached.userAssignedIdentities.PSObject.Properties | Where-Object Name -ieq $identityId).Count -gt 0
        if (-not $alreadyAttached) {
            $null = Invoke-Azure @('webapp','identity','assign','-g',$ResourceGroupName,'-n',$AppName,'--identities','[system]',$identityId)
        }
        $federations = Graph 'GET' "applications/$($application.id)/federatedIdentityCredentials"
        $name = 'app-service-signin'
        $existing = @($federations.value | Where-Object name -eq $name)
        $issuer = "https://login.microsoftonline.com/$tenant/v2.0"
        if ($existing.Count) {
            if ($existing.Count -ne 1 -or $existing[0].issuer -ne $issuer -or
                $existing[0].subject -ne $identityPrincipalId -or
                @($existing[0].audiences).Count -ne 1 -or $existing[0].audiences[0] -ne 'api://AzureADTokenExchange') {
                throw 'Existing federation differs; no overwrite.'
            }
        } else {
            $null = Graph 'POST' "applications/$($application.id)/federatedIdentityCredentials" @{
                name=$name;issuer=$issuer;subject=$identityPrincipalId;audiences=@('api://AzureADTokenExchange')
            }
        }
        $currentSetting = @(Invoke-Azure @('webapp','config','appsettings','list','-g',$ResourceGroupName,'-n',$AppName,
            '--query',"[?name=='OVERRIDE_USE_MI_FIC_ASSERTION_CLIENTID'].{value:value,sticky:slotSetting}"))
        if ($currentSetting.Count -ne 1 -or $currentSetting[0].value -ne $identityClientId -or -not $currentSetting[0].sticky) {
            $null = Invoke-Azure @('webapp','config','appsettings','set','-g',$ResourceGroupName,'-n',$AppName,
                '--slot-settings',"OVERRIDE_USE_MI_FIC_ASSERTION_CLIENTID=$identityClientId")
        }
    } else {
        $previous = Invoke-Azure @('deployment','group','show','-g',$ResourceGroupName,'-n',$deploymentName)
        $outputs = $previous.properties.outputs
        $identityId = $outputs.identityId.value
        $identityClientId = $outputs.identityClientId.value
        $identityPrincipalId = $outputs.identityPrincipalId.value
        $federations = Graph 'GET' "applications/$($application.id)/federatedIdentityCredentials"
        $valid = @($federations.value | Where-Object {
            $_.name -eq 'app-service-signin' -and $_.subject -eq $identityPrincipalId -and
            $_.issuer -eq "https://login.microsoftonline.com/$tenant/v2.0" -and
            'api://AzureADTokenExchange' -in $_.audiences
        })
        if ($valid.Count -ne 1) { throw 'Prepared federation is missing or changed.' }
        $settings = @(Invoke-Azure @('webapp','config','appsettings','list','-g',$ResourceGroupName,'-n',$AppName,
            '--query',"[?name=='OVERRIDE_USE_MI_FIC_ASSERTION_CLIENTID'].value"))
        if (@($settings).Count -ne 1 -or $settings[0] -ne $identityClientId) { throw 'Prepared identity setting is missing or changed.' }
        $null = Invoke-Azure $arguments
    }
    $after = Invoke-Azure @('webapp','identity','show','-g',$ResourceGroupName,'-n',$AppName)
    if ($after.principalId -ne $systemPrincipal -or -not $after.userAssignedIdentities.PSObject.Properties[$identityId]) {
        throw 'Existing system identity or prepared sign-in identity changed.'
    }
    $authState = Invoke-Azure @('rest','--method','GET','--url',
        ("https://management.azure.com$($site.id)/config/authsettingsV2?api-version=2023-12-01"),
        '--query','properties.platform.enabled')
    if ($Mode -eq 'Enable' -and -not $authState) { throw 'Authentication was not enabled successfully.' }
    [pscustomobject]@{
        mode=$Mode;appName=$AppName;clientId=$client;tenantId=$tenant;callbackUrl=$callback
        signInIdentityId=$identityId;signInIdentityClientId=$identityClientId
        initialAdminAssigned=$true;anyTenantUserAllowed=$true;systemIdentityPreserved=$true
        authenticationEnabled=[bool]$authState;clientSecretCreated=$false
    }
} finally {
    Remove-Item -LiteralPath $temporary -Recurse -Force
}
