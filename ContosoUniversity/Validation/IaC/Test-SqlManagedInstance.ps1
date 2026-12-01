#requires -Version 5.1
# Dot-sourced by Test-Infrastructure.ps1 inside its fail-closed az mock boundary.
# Reuses the exact-script/native mock/snapshot helpers, never calls real Azure.

function Assert-PlatformDnsContract($Snapshot, $SqlArm) {
    # Check compiled ARM AND evaluated loop instances, not Bicep source tokens.
    # AzurePlatformDNS is a platform opt-out (Deny-only), not an ordinary allow tag:
    # https://learn.microsoft.com/azure/virtual-network/network-security-groups-overview#azure-platform-considerations
    # The documented, all-regions platform DNS address (not a custom resolver):
    # https://learn.microsoft.com/azure/virtual-network/what-is-ip-address-168-63-129-16
    $definition = $SqlArm.resources.dns
    Assert ($definition.type -eq 'Microsoft.Network/networkSecurityGroups/securityRules' -and
        $definition.apiVersion -eq '2024-05-01' -and $definition.copy.name -eq 'dns' -and
        -not $definition.PSObject.Properties['condition'] -and $definition.dependsOn -contains 'nsg') 'DNS compiles as ordinary NSG child rules, not admin/default/service-managed rules'
    Assert ($definition.properties.destinationAddressPrefix -eq '168.63.129.16' -and
        $definition.properties.access -ceq 'Allow' -and $definition.properties.direction -ceq 'Outbound' -and
        $definition.properties.sourceAddressPrefix -eq "[parameters('miSubnetPrefix')]" -and
        $definition.properties.destinationPortRange -eq '53') 'Serialized DNS allow uses the platform IP, never the Deny-only service tag'
    $network = Resource $Snapshot 'Microsoft.Network/virtualNetworks'
    $rules = @($Snapshot.predictedResources | Where-Object type -eq 'Microsoft.Network/networkSecurityGroups/securityRules')
    $dnsRules = @($rules | Where-Object { $_.name -like '*/allow-platform-dns-*' })
    Assert ($dnsRules.Count -eq 2) 'Exactly the two stable DNS loop resource names'
    foreach ($protocol in @('Tcp','Udp')) {
        $matches = @($dnsRules | Where-Object { $_.name -eq ((Resource $Snapshot 'Microsoft.Network/networkSecurityGroups').name + '/allow-platform-dns-' + $protocol.ToLowerInvariant()) })
        Assert ($matches.Count -eq 1 -and $matches[0].apiVersion -eq '2024-05-01' -and
            $matches[0].properties.access -ceq 'Allow' -and $matches[0].properties.direction -ceq 'Outbound' -and
            $matches[0].properties.protocol -ceq $protocol -and $matches[0].properties.sourcePortRange -eq '*' -and
            $matches[0].properties.sourceAddressPrefix -eq $network.properties.subnets[0].properties.addressPrefix -and
            $matches[0].properties.destinationAddressPrefix -eq '168.63.129.16' -and
            $matches[0].properties.destinationPortRange -eq '53' -and
            $matches[0].properties.priority -eq $(if ($protocol -eq 'Tcp') { 1020 } else { 1021 })) "Evaluated $protocol DNS tuple preserves Allow, subnet scope, port and priority"
    }
    Assert (@($rules | Where-Object {
        $_.properties.destinationAddressPrefix -eq 'AzurePlatformDNS' -or
        ($_.properties.PSObject.Properties['destinationAddressPrefixes'] -and $_.properties.destinationAddressPrefixes -contains 'AzurePlatformDNS')
    }).Count -eq 0) 'No platform DNS tag rule: Allow is invalid; replacing it with Deny would disable required DNS'
    Assert (-not $network.properties.PSObject.Properties['dhcpOptions'] -and
        $SqlArm.resources.vnet.dependsOn -contains 'dns') 'Platform IP requires default Azure DNS; DNS rules precede MI subnet delegation, including CIDR overrides'
}

Assert (-not $arm.parameters.enableSqlManagedInstance.defaultValue) 'SQL MI disabled by default'
Assert ($arm.resources.sqlManagedInstance.condition -eq "[parameters('enableSqlManagedInstance')]") 'MI module has explicit opt-in condition'
Assert ($arm.resources.appIntegration.condition -eq "[parameters('enableSqlManagedInstance')]") 'App networkConfig child has explicit opt-in condition'
Assert (-not $site.properties.PSObject.Properties['virtualNetworkSubnetId'] -and
    -not $site.properties.siteConfig.PSObject.Properties['vnetRouteAllEnabled']) 'OFF baseline site has no network property reset'
Assert ($arm.resources.appIntegration.properties.swiftSupported -eq $true) 'Regional Windows App Service swift integration'
Assert ($arm.resources.appIntegration.properties.subnetResourceId.Contains('appSubnetId')) 'App integrates with distinct application subnet output'
Assert ($arm.resources.appIntegration.properties.subnetResourceId.StartsWith("[if(parameters('enableSqlManagedInstance'),") -and
    $arm.resources.sqlManagedInstance.properties.parameters.adminName.StartsWith("[if(parameters('enableSqlManagedInstance'),")) 'Runtime module reference and administrator requirement are lazy-gated even inside conditional resources'
Assert ($arm.parameters.planSku.defaultValue -eq 'B1') 'No automatic App Service tier upgrade'

# Frozen from ad4d587 BEFORE editing; same synthetic deployment context as Snapshot.
$frozen = @{
    'Microsoft.Web/sites'='app-live-pmcxxopldb6yg'
    'Microsoft.Web/serverfarms'='asp-live-pmcxxopldb6yg'
    'Microsoft.Storage/storageAccounts'='stlivepmcxxopldb6yg'
    'Microsoft.Storage/storageAccounts/blobServices/containers'='stlivepmcxxopldb6yg/default/teaching-materials-live-pmcxxopldb6yg'
    'Microsoft.ServiceBus/namespaces'='sb-live-pmcxxopldb6yg'
    'Microsoft.ServiceBus/namespaces/queues'='sb-live-pmcxxopldb6yg/notifications-live-pmcxxopldb6yg'
    'Microsoft.KeyVault/vaults'='kv-live-pmcxxopldb6yg'
}
foreach ($type in $frozen.Keys) { Assert ((Resource $baseline $type).name -ceq $frozen[$type]) "Pre-edit baseline name unchanged: $type" }
$frozenRoles = @('41ea31e7-5665-5747-9fc1-ceb702423f46','41a8f8ec-2481-5030-bbe1-151376611684',
    '806df472-9946-5252-8271-9683eb1d5035','8c24ee21-18f5-59dd-8d01-25ea3541c6c0')
Assert (@(Compare-Object ($accessSnapshot.predictedResources.name | Sort-Object) ($frozenRoles | Sort-Object)).Count -eq 0) 'All four pre-edit child-scoped role GUIDs unchanged'
Assert (@($baseline.predictedResources | Where-Object { $_.type -match 'Microsoft.Sql/|Microsoft.Network/|networkConfig' }).Count -eq 0) 'Default snapshot contains ZERO SQL/network/integration resources'
Assert (@($baseline.outputs.sqlManagedInstance.PSObject.Properties).Count -eq 0) 'Disabled MI emits no target details'

$enabled = @{
    enableSqlManagedInstance=$true
    sqlMiAdminName='Offline SQL Administrators'
    sqlMiAdminObjectId='66666666-6666-6666-6666-666666666666'
}
$on = Snapshot $enabled
foreach ($type in $frozen.Keys) { Assert ((Resource $on $type).name -ceq $frozen[$type]) "Enabling MI preserves $type name" }
Assert (($on.predictedResources | Where-Object type -eq 'Microsoft.Authorization/roleAssignments' | Sort-Object name | ConvertTo-Json -Depth 100) -ceq
    ($baseline.predictedResources | Where-Object type -eq 'Microsoft.Authorization/roleAssignments' | Sort-Object name | ConvertTo-Json -Depth 100)) 'MI adds no role grants and preserves baseline scope/GUID expressions'
$instance = Resource $on 'Microsoft.Sql/managedInstances'
$network = Resource $on 'Microsoft.Network/virtualNetworks'
$group = Resource $on 'Microsoft.Network/networkSecurityGroups'
$table = Resource $on 'Microsoft.Network/routeTables'
$integration = Resource $on 'Microsoft.Web/sites/networkConfig'
Assert ($instance.name -eq 'sqlmi-live-pmcxxopldb6yg') 'Generated bounded MI name shares canonical suffix'
Assert ($network.name -eq 'vnet-live-pmcxxopldb6yg' -and $group.name -eq 'nsg-mi-live-pmcxxopldb6yg' -and
    $table.name -eq 'rt-mi-live-pmcxxopldb6yg') 'Central deterministic network names'
Assert ($instance.apiVersion -eq '2023-08-01') 'Pinned supported stable MI API'
Assert ($instance.sku.name -eq 'GP_Gen5' -and $instance.sku.family -eq 'Gen5' -and $instance.sku.tier -eq 'GeneralPurpose' -and
    $instance.sku.capacity -eq 4 -and $instance.properties.vCores -eq 4 -and $instance.properties.storageSizeInGB -eq 128) 'Small classic GP demo capacity'
Assert ($instance.properties.licenseType -eq 'LicenseIncluded' -and -not $instance.properties.isGeneralPurposeV2 -and
    -not $instance.properties.zoneRedundant -and $instance.properties.requestedBackupStorageRedundancy -eq 'Local') 'Explicit license/backup/tier/zone defaults'
Assert ($instance.identity.type -eq 'SystemAssigned') 'MI system identity without directory grants'
Assert (-not $instance.properties.publicDataEndpointEnabled -and $instance.properties.proxyOverride -eq 'Proxy' -and
    $instance.properties.minimalTlsVersion -eq '1.2') 'Private Proxy TCP1433 only; TLS1.2 and public data endpoint OFF'
Assert ($instance.properties.administrators.azureADOnlyAuthentication -and
    $instance.properties.administrators.administratorType -eq 'ActiveDirectory' -and
    $instance.properties.administrators.principalType -eq 'Group' -and
    $instance.properties.administrators.login -eq $enabled.sqlMiAdminName -and
    $instance.properties.administrators.sid -eq $enabled.sqlMiAdminObjectId -and
    $instance.properties.administrators.tenantId -eq '22222222-2222-2222-2222-222222222222') 'Explicit nonsecret Entra group bootstrap; tenant from subscription'
Assert (-not $instance.properties.PSObject.Properties['administratorLogin'] -and
    -not $instance.properties.PSObject.Properties['administratorLoginPassword']) 'No SQL auth/password inputs or SQL admin credentials'
Assert ($network.location -eq 'eastus' -and $instance.location -eq (Resource $on 'Microsoft.Web/sites').location) 'MI/network/app same inherited region'
Assert ($network.properties.addressSpace.addressPrefixes[0] -eq '10.42.0.0/16' -and
    -not $network.properties.PSObject.Properties['dhcpOptions']) 'RFC1918 default VNet with Azure DNS'
$subnets = @($network.properties.subnets)
Assert ($subnets.Count -eq 2) 'Exactly two dedicated subnets'
$miSubnet = $subnets[0]; $appSubnet = $subnets[1]
Assert ($miSubnet.name -eq 'snet-mi-live-pmcxxopldb6yg' -and $miSubnet.properties.addressPrefix -eq '10.42.0.0/26') 'MI /26 sizing and generated name'
Assert ($appSubnet.name -eq 'snet-app-live-pmcxxopldb6yg' -and $appSubnet.properties.addressPrefix -eq '10.42.1.0/26') 'Distinct App Service /26 subnet'
Assert ($miSubnet.properties.delegations.Count -eq 1 -and $miSubnet.properties.delegations[0].properties.serviceName -ceq 'Microsoft.Sql/managedInstances') 'Exclusive MI delegation enables service-aided network intent'
Assert ($appSubnet.properties.delegations.Count -eq 1 -and $appSubnet.properties.delegations[0].properties.serviceName -ceq 'Microsoft.Web/serverFarms') 'Distinct supported App Service delegation'
Assert ($miSubnet.properties.networkSecurityGroup.id -eq $group.id -and
    $miSubnet.properties.routeTable.id -eq $table.id -and
    -not $appSubnet.properties.PSObject.Properties['routeTable']) 'Dedicated MI NSG/route table; not shared with app subnet'
Assert ($instance.properties.subnetId -eq ($network.id + '/subnets/' + $miSubnet.name) -and
    $integration.properties.subnetResourceId -eq ($network.id + '/subnets/' + $appSubnet.name)) 'MI and regional App Service target correct distinct subnet IDs'
Assert (-not $group.PSObject.Properties['properties'] -or -not $group.properties.PSObject.Properties['securityRules']) 'No inline NSG collection PUT over service-aided rules'
Assert (-not $table.properties.PSObject.Properties['routes'] -and -not $table.properties.disableBgpRoutePropagation) 'No route collection reset/forced tunnel over service-aided routes'
$rules = @($on.predictedResources | Where-Object type -eq 'Microsoft.Network/networkSecurityGroups/securityRules')
Assert ($rules.Count -eq 7) 'Seven focused NSG rules'
$tds = @($rules | Where-Object { $_.name -like '*/allow-app-tds' })[0]
Assert ($tds.properties.sourceAddressPrefix -eq $appSubnet.properties.addressPrefix -and
    $tds.properties.destinationAddressPrefix -eq $miSubnet.properties.addressPrefix -and
    $tds.properties.destinationPortRange -eq '1433' -and $tds.properties.protocol -eq 'Tcp') 'TDS allowed only from app subnet to MI subnet'
Assert (@($rules | Where-Object { $_.properties.direction -eq 'Inbound' -and $_.properties.access -eq 'Allow' }).Count -eq 1) 'No broad public/VNet SQL inbound allow'
foreach ($direction in @('Inbound','Outbound')) {
    Assert (@($rules | Where-Object { $_.properties.direction -eq $direction -and $_.properties.access -eq 'Deny' -and
        $_.properties.priority -eq 4096 -and $_.properties.destinationPortRange -eq '*' }).Count -eq 1) "Default-deny MI $direction after service-aided rules"
}
foreach ($tag in @('AzureCloud','AzureActiveDirectory')) {
    Assert (@($rules | Where-Object { $_.properties.destinationAddressPrefix -eq $tag -and $_.properties.direction -eq 'Outbound' -and
        $_.properties.access -eq 'Allow' -and $_.properties.destinationPortRange -eq '443' -and $_.properties.protocol -eq 'Tcp' }).Count -eq 1) "Explicit $tag HTTPS egress independent of optional service rules"
}
Assert-PlatformDnsContract $on $arm.resources.sqlManagedInstance.properties.template
Assert (@($rules | Where-Object { $_.name -match 'UseOnly_mi-|optional-' }).Count -eq 0) 'Never owns service-reserved NSG rules'
Assert ($armJson -notmatch 'Directory.Read|Directory Readers|Microsoft.Graph|roleManagement|administratorLoginPassword') 'No directory grants or password path'
$sqlArm = $arm.resources.sqlManagedInstance.properties.template
Assert (@(Compare-Object @('id','fqdn','port','vnetId','miSubnetId','appSubnetId','nsgId','routeTableId') @($sqlArm.outputs.connectionTarget.value.PSObject.Properties.Name)).Count -eq 0) 'MI output is only nonsecret target/network metadata'

$variant = $enabled.Clone()
$variant.sqlMiAdminName='Another Explicit User'
$variant.sqlMiAdminObjectId='77777777-7777-7777-7777-777777777777'
$variant.sqlMiAdminPrincipalType='User'
$variant.sqlMiSku='GP_G8IM'; $variant.sqlMiVCores=8; $variant.sqlMiStorageSizeInGB=8192
$variant.sqlMiLicenseType='BasePrice'
$variant.sqlMiVnetPrefix='192.168.0.0/16'
$variant.sqlMiSubnetPrefix='192.168.10.0/27'
$variant.sqlMiAppSubnetPrefix='192.168.11.0/28'
$changed = Snapshot $variant
Assert-PlatformDnsContract $changed $arm.resources.sqlManagedInstance.properties.template
foreach ($type in $frozen.Keys) { Assert ((Resource $changed $type).name -ceq $frozen[$type]) "Admin/capacity/network/license changes do not enter baseline hash: $type" }
Assert ((Resource $changed 'Microsoft.Sql/managedInstances').name -eq $instance.name -and
    (Resource $changed 'Microsoft.Network/virtualNetworks').name -eq $network.name) 'MI/network names also stable across config changes'
$changedInstance = Resource $changed 'Microsoft.Sql/managedInstances'
Assert ($changedInstance.sku.family -eq 'G8IM' -and $changedInstance.sku.capacity -eq 8 -and
    $changedInstance.properties.storageSizeInGB -eq 8192 -and $changedInstance.properties.licenseType -eq 'BasePrice' -and
    $changedInstance.properties.administrators.principalType -eq 'User') 'Validated override configuration reaches MI'
$goldenValues = $enabled.Clone(); $goldenValues.stage='golden'
$goldenMi = Snapshot $goldenValues
Assert ((Resource $goldenMi 'Microsoft.Sql/managedInstances').name -match '^sqlmi-golden-[a-z2-7]{13}$') 'MI inherits stage and bounded deterministic suffix'
Assert ((Resource $goldenMi 'Microsoft.Sql/managedInstances').name -ne $instance.name) 'MI stage changes resource identity'

# Wrapper off/on, direct-switch and sparse JSON inputs. All calls still hit ONLY
# the native fake executable, with zero boundary calls for Validate/WhatIf.
Reset-Calls
$document.parameters = [pscustomobject]@{}
Write-Json $parameterPath $document
& $entry @arguments -EnableSqlManagedInstance -SqlMiAdminName $enabled.sqlMiAdminName -SqlMiAdminObjectId $enabled.sqlMiAdminObjectId | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'MI-enabled switch Validate has ZERO az calls'
& $entry -EnableSqlManagedInstance -SqlMiAdminName $enabled.sqlMiAdminName -SqlMiAdminObjectId $enabled.sqlMiAdminObjectId -Mode Provision -WhatIf -BicepPath $bicep | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'Shortest MI WhatIf needs no context/file/names/auth and has ZERO az calls'
Assert (@((Get-Content $parameterPath -Raw | ConvertFrom-Json).parameters.PSObject.Properties).Count -eq 0) 'CLI overrides never mutate source parameter file'
foreach ($key in $enabled.Keys) { $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$enabled[$key]} }
Write-Json $parameterPath $document
& $entry @arguments | Out-Null
& $entry @arguments -Mode Provision -WhatIf | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'Config-file opt-in Validate/WhatIf has ZERO az calls'
& $entry @arguments -EnableSqlManagedInstance:$false | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'Explicit false switch overrides file opt-in without Azure calls'
$document.parameters | Add-Member -NotePropertyName administratorLoginPassword -NotePropertyValue @{value='forbidden-test-marker'}
Write-Json $parameterPath $document
Expect-Failure { & $entry @arguments } 'SQL authentication/password parameter is never accepted'
$document.parameters.PSObject.Properties.Remove('administratorLoginPassword')

foreach ($required in @('sqlMiAdminName','sqlMiAdminObjectId')) {
    $document.parameters.PSObject.Properties.Remove($required)
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments } "MI ON requires explicit $required"
    $document.parameters | Add-Member -NotePropertyName $required -NotePropertyValue @{value=$enabled[$required]}
}
foreach ($case in @(
    @('enableSqlManagedInstance','true'),
    @('sqlMiAdminObjectId','00000000-0000-0000-0000-000000000000'), @('sqlMiAdminObjectId','not-an-object-guid'),
    @('sqlMiAdminName',''), @('sqlMiAdminName',"bad`nname"), @('sqlMiAdminName',('x'*129)),
    @('sqlMiAdminPrincipalType','Application'), @('sqlMiAdminPrincipalType','group'),
    @('sqlMiSku','BC_Gen5'), @('sqlMiSku','GP_Unknown'),
    @('sqlMiVCores',2), @('sqlMiVCores',6), @('sqlMiVCores','4'), @('sqlMiVCores',4.5),
    @('sqlMiStorageSizeInGB',0), @('sqlMiStorageSizeInGB',33), @('sqlMiStorageSizeInGB',2080),
    @('sqlMiStorageSizeInGB',16416), @('sqlMiLicenseType','Free'),
    @('planSku','F1'), @('planSku','D1'), @('planSku','Y1'),
    @('sqlMiVnetPrefix','0.0.0.0/0'), @('sqlMiVnetPrefix','203.0.113.0/24'),
    @('sqlMiVnetPrefix','10.42.0.0/28'), @('sqlMiVnetPrefix','10.42.1.0/16'),
    @('sqlMiSubnetPrefix','10.42.0.0/28'), @('sqlMiSubnetPrefix','10.43.0.0/26'),
    @('sqlMiSubnetPrefix','10.42.0.1/26'), @('sqlMiSubnetPrefix','10.42.256.0/26'),
    @('sqlMiSubnetPrefix','10.42.00.0/26'), @('sqlMiSubnetPrefix','::/64'),
    @('sqlMiAppSubnetPrefix','10.42.0.0/27'), @('sqlMiAppSubnetPrefix','10.42.0.32/27'),
    @('sqlMiAppSubnetPrefix','10.42.1.0/29'), @('sqlMiAppSubnetPrefix','10.44.0.0/26')
)) {
    $key=$case[0]
    $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$case[1]} -Force
    Write-Json $parameterPath $document
    Expect-Failure { & $entry @arguments -Mode Provision -WhatIf } "MI invalid $key rejected before az: $($case[1])"
    $document.parameters.PSObject.Properties.Remove($key)
    if ($enabled.ContainsKey($key)) { $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$enabled[$key]} }
}
$document.parameters | Add-Member -NotePropertyName sqlMiVnetPrefix -NotePropertyValue @{value='10.10.0.0/16'}
$document.parameters | Add-Member -NotePropertyName sqlMiSubnetPrefix -NotePropertyValue @{value='10.10.0.0/26'}
$document.parameters | Add-Member -NotePropertyName sqlMiAppSubnetPrefix -NotePropertyValue @{value='10.10.1.0/26'}
Write-Json $parameterPath $document
Expect-Failure { & $entry @arguments } 'Reject Windows worker destination CIDR collision'
$document.parameters = [pscustomobject]@{}
foreach ($key in $variant.Keys) { $document.parameters | Add-Member -NotePropertyName $key -NotePropertyValue @{value=$variant[$key]} }
Write-Json $parameterPath $document
& $entry @arguments | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'Valid GP premium/8cores/max-storage/minimum-private-subnets/User/BasePrice combination accepted offline'
$document.parameters.sqlMiVCores.value=16; $document.parameters.sqlMiStorageSizeInGB.value=16384
Write-Json $parameterPath $document
& $entry @arguments | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'Valid 16core/16TB bounded combination accepted offline'
$document.parameters.sqlMiVCores.value=8; $document.parameters.sqlMiStorageSizeInGB.value=8224
Write-Json $parameterPath $document
Expect-Failure { & $entry @arguments } '8core storage upper bound checked'
$document.parameters.enableSqlManagedInstance.value=$false
$document.parameters.PSObject.Properties.Remove('sqlMiAdminName')
$document.parameters.PSObject.Properties.Remove('sqlMiAdminObjectId')
$document.parameters.sqlMiSku.value='ignored-when-off'
$document.parameters.sqlMiVCores.value='ignored-when-off'
Write-Json $parameterPath $document
& $entry @arguments | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'MI OFF does not require admin or validate dormant MI-only values'
& $entry @arguments -Mode Provision -WhatIf | Out-Null
Assert (@(Read-Calls).Count -eq 0) 'MI OFF WhatIf ignores dormant invalid MI-only values with ZERO az calls'
& $entry @arguments -Mode Provision -Confirm:$false | Out-Null
$offCalls=@(Read-Calls)
Assert ($offCalls.Count -eq 2 -and @($offCalls[0].parameters.PSObject.Properties | Where-Object { $_.Name -clike 'sqlMi*' }).Count -eq 0) 'MI OFF mock Provision never sends ignored MI-only values to ARM'
Assert (-not (Test-Path -LiteralPath $offCalls[0].parameterPath)) 'MI OFF mock Provision cleans filtered parameter file'
Reset-Calls

# Mocked provisioning ON: same two native calls, merged nonsecret JSON, no SQL
# connection or CLI SQL/network commands. Never execute this outside mock boundary.
$document.parameters = [pscustomobject]@{}
Write-Json $parameterPath $document
$outputs.sqlManagedInstance = @{value=@{
    id='offline-mi-id'; fqdn='offline-mi.invalid'; port=1433; vnetId='offline-vnet-id'
    miSubnetId='offline-mi-subnet-id'; appSubnetId='offline-app-subnet-id'
    nsgId='offline-nsg-id'; routeTableId='offline-route-id'
}}
Write-Json (Join-Path $temporary 'outputs.json') $outputs
& $entry @arguments -EnableSqlManagedInstance -SqlMiAdminName $enabled.sqlMiAdminName -SqlMiAdminObjectId $enabled.sqlMiAdminObjectId -Mode Provision -Confirm:$false | Out-Null
$miCalls = @(Read-Calls)
Assert ($miCalls.Count -eq 2 -and $miCalls[0].arguments[0] -eq 'deployment' -and $miCalls[1].arguments[0] -eq 'webapp') 'MI mock Provision adds no CLI probes/SQL/network/data commands'
foreach ($key in $enabled.Keys) { Assert ($miCalls[0].parameters.$key.value -ceq $enabled[$key]) "Explicit MI switch/admin passed in nonsecret effective JSON: $key" }
Assert (-not (Test-Path -LiteralPath $miCalls[0].parameterPath) -and -not (Test-Path -LiteralPath $miCalls[0].templatePath)) 'MI Provision cleans its effective parameters and compiled ARM'
Assert ((@($miCalls[1].arguments | Where-Object { $_ -match '=' })).Count -eq 8 -and
    ($miCalls[1].arguments -join ';') -notmatch 'DefaultConnection|sqlmi|Authentication=') 'MI Provision STILL merges only eight baseline nonsecret settings'
Assert (($miCalls[0].arguments -join ';') -notmatch 'Offline SQL|66666666|password') 'Administrator values never literal Azure CLI arguments'
foreach ($failure in @('deployment','webapp')) {
    Reset-Calls
    $env:CONTOSO_IAC_MOCK_FAIL=$failure
    Expect-Failure { & $entry @arguments -EnableSqlManagedInstance -SqlMiAdminName $enabled.sqlMiAdminName -SqlMiAdminObjectId $enabled.sqlMiAdminObjectId -Mode Provision -Confirm:$false } "MI mock $failure fails fast"
    $failureCalls=@(Read-Calls)
    Assert ($failureCalls.Count -eq @{deployment=1;webapp=2}[$failure]) "No calls after MI mock $failure failure"
    Assert (-not (Test-Path -LiteralPath $failureCalls[0].parameterPath) -and -not (Test-Path -LiteralPath $failureCalls[0].templatePath)) "MI mock $failure cleans both temporary files"
}
$env:CONTOSO_IAC_MOCK_FAIL=''
foreach ($key in $beforeEnvironment.Keys) {
    Assert ([Environment]::GetEnvironmentVariable($key, 'Process') -ceq $beforeEnvironment[$key]) "MI paths restore $key"
}
Reset-Calls
