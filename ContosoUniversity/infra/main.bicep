targetScope = 'resourceGroup'

@allowed(['live', 'golden'])
param stage string = 'live'
param location string = resourceGroup().location
param tenantId string = subscription().tenantId

@description('Stable logical identity, hashed in full, never embedded in resource names. Changing identity/location/stage creates different resources; not adoption.')
@minLength(1)
@maxLength(1024)
param logicalIdentifier string = 'contosouniversity'

// Sole naming implementation. No wrapper-side naming algorithm. Case-normalized
// subscription/RG/location/logical identity + stage, not deployment name/time.
// uniqueString is a deterministic 13-character (64-bit) suffix, NOT an
// availability guarantee. Type prefixes and bounded stages keep even KV <=24.
@minLength(2)
@maxLength(60)
param appName string?
@minLength(1)
@maxLength(60)
param planName string?
@allowed(['B1', 'B2', 'B3', 'S1', 'S2', 'S3', 'P1v3', 'P2v3', 'P3v3'])
param planSku string = 'B1'
@minLength(3)
@maxLength(24)
param storageAccountName string?
@allowed(['Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS'])
param storageSku string = 'Standard_LRS'
@minLength(3)
@maxLength(63)
param containerName string?
@minLength(6)
@maxLength(50)
param serviceBusNamespaceName string?
@allowed(['Basic', 'Standard'])
param serviceBusSku string = 'Basic'
@minLength(1)
@maxLength(260)
param queueName string?
@minLength(3)
@maxLength(24)
param vaultName string?
@allowed(['standard', 'premium'])
param vaultSku string = 'standard'

@description('Opt in ONLY after an operator has separately bootstrapped DemoBanner. No secret value is accepted.')
param grantBannerAccess bool = false

@description('Opt-in infrastructure ONLY. Does not migrate SQL, configure a connection or grant database access. Use Invoke-Infrastructure.ps1 for cross-parameter checks.')
param enableSqlManagedInstance bool = false
@minLength(1)
@maxLength(128)
param sqlMiAdminName string?
@minLength(36)
@maxLength(36)
param sqlMiAdminObjectId string?
@allowed(['Group', 'User'])
param sqlMiAdminPrincipalType string = 'Group'
@allowed(['GP_Gen5', 'GP_G8IM'])
param sqlMiSku string = 'GP_Gen5'
@allowed([4, 8, 16])
param sqlMiVCores int = 4
@minValue(32)
@maxValue(16384)
param sqlMiStorageSizeInGB int = 128
@description('BasePrice is an explicit operator assertion of Azure Hybrid Benefit entitlement; no entitlement is inferred.')
@allowed(['LicenseIncluded', 'BasePrice'])
param sqlMiLicenseType string = 'LicenseIncluded'
param sqlMiVnetPrefix string = '10.42.0.0/16'
param sqlMiSubnetPrefix string = '10.42.0.0/26'
param sqlMiAppSubnetPrefix string = '10.42.1.0/26'

var suffix = uniqueString(toLower(subscription().subscriptionId), toLower(resourceGroup().name), toLower(location), stage, toLower(logicalIdentifier))
var names = {
  app: appName ?? 'app-${stage}-${suffix}'
  plan: planName ?? 'asp-${stage}-${suffix}'
  storage: storageAccountName ?? 'st${stage}${suffix}'
  container: containerName ?? 'teaching-materials-${stage}-${suffix}'
  bus: serviceBusNamespaceName ?? 'sb-${stage}-${suffix}'
  queue: queueName ?? 'notifications-${stage}-${suffix}'
  vault: vaultName ?? 'kv-${stage}-${suffix}'
  sqlMi: 'sqlmi-${stage}-${suffix}'
  vnet: 'vnet-${stage}-${suffix}'
  miSubnet: 'snet-mi-${stage}-${suffix}'
  appSubnet: 'snet-app-${stage}-${suffix}'
  miNsg: 'nsg-mi-${stage}-${suffix}'
  miRoutes: 'rt-mi-${stage}-${suffix}'
}

module sqlManagedInstance './sql-managed-instance.bicep' = if (enableSqlManagedInstance) {
  name: 'sqlmi-${stage}-${suffix}'
  params: {
    location: location
    stage: stage
    tenantId: tenantId
    names: {
      instance: names.sqlMi
      vnet: names.vnet
      miSubnet: names.miSubnet
      appSubnet: names.appSubnet
      nsg: names.miNsg
      routes: names.miRoutes
    }
    adminName: enableSqlManagedInstance ? (sqlMiAdminName ?? fail('SQL MI requires an explicit Entra administrator name.')) : ''
    adminObjectId: enableSqlManagedInstance ? (sqlMiAdminObjectId ?? fail('SQL MI requires an explicit Entra administrator object ID.')) : ''
    adminPrincipalType: sqlMiAdminPrincipalType
    skuName: sqlMiSku
    vCores: sqlMiVCores
    storageSizeInGB: sqlMiStorageSizeInGB
    licenseType: sqlMiLicenseType
    vnetPrefix: sqlMiVnetPrefix
    miSubnetPrefix: sqlMiSubnetPrefix
    appSubnetPrefix: sqlMiAppSubnetPrefix
  }
}

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: names.plan
  location: location
  tags: { DemoStage: stage }
  kind: 'app'
  sku: {
    name: planSku
    tier: startsWith(planSku, 'B') ? 'Basic' : startsWith(planSku, 'S') ? 'Standard' : 'PremiumV3'
    capacity: 1
  }
  properties: {
    reserved: false
  }
}

resource app 'Microsoft.Web/sites@2023-12-01' = {
  name: names.app
  location: location
  tags: { DemoStage: stage }
  kind: 'app'
  identity: { type: 'SystemAssigned' }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    siteConfig: {
      // App Service's Windows CLR v4.0 stack runs .NET Framework 4.8.
      netFrameworkVersion: 'v4.0'
      managedPipelineMode: 'Integrated'
      alwaysOn: true
      minTlsVersion: '1.2'
      scmMinTlsVersion: '1.2'
      ftpsState: 'Disabled'
      // Deliberately NO appSettings/connectionStrings collection PUT.
      // The entry point merges only the eight owned keys after ARM succeeds.
    }
  }
}

// Conditional child PUT, not a null/false property on the baseline site.
// OFF never clears/reconfigures an existing integration. Incremental mode also
// does not delete previously opted-in MI/network resources when switched off.
resource appIntegration 'Microsoft.Web/sites/networkConfig@2023-12-01' = if (enableSqlManagedInstance) {
  parent: app
  name: 'virtualNetwork'
  properties: {
    subnetResourceId: enableSqlManagedInstance ? sqlManagedInstance!.outputs.appSubnetId : ''
    swiftSupported: true
  }
}

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: names.storage
  location: location
  tags: { DemoStage: stage }
  kind: 'StorageV2'
  sku: { name: storageSku }
  properties: {
    supportsHttpsTrafficOnly: true
    minimumTlsVersion: 'TLS1_2'
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
  }
}

resource blobs 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  parent: storage
  name: 'default'
}

resource container 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  parent: blobs
  name: names.container
  properties: { publicAccess: 'None' }
}

resource bus 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: names.bus
  location: location
  tags: { DemoStage: stage }
  sku: {
    name: serviceBusSku
    tier: serviceBusSku
  }
  properties: {
    disableLocalAuth: true
    minimumTlsVersion: '1.2'
  }
}

resource queue 'Microsoft.ServiceBus/namespaces/queues@2024-01-01' = {
  parent: bus
  name: names.queue
  properties: {
    lockDuration: 'PT1M'
    maxDeliveryCount: 10
    defaultMessageTimeToLive: 'P14D'
  }
}

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: names.vault
  location: location
  tags: { DemoStage: stage }
  properties: {
    tenantId: tenantId
    sku: {
      family: 'A'
      name: vaultSku
    }
    enableRbacAuthorization: true
    accessPolicies: []
    enableSoftDelete: true
    softDeleteRetentionInDays: 90
    enablePurgeProtection: true
  }
}

// Separate deployment boundary makes the newly allocated principal ID available
// for deterministic GUIDs before assignment deployment starts.
module access './access.bicep' = {
  name: 'access-${uniqueString(app.id)}'
  params: {
    principalId: app.identity.principalId
    storageAccountName: storage.name
    containerName: container.name
    serviceBusNamespaceName: bus.name
    queueName: queue.name
    vaultName: vault.name
    grantBannerAccess: grantBannerAccess
  }
}

// Safe configuration only; no app payload, connection, telemetry or secret output.
output sqlManagedInstance object = enableSqlManagedInstance ? sqlManagedInstance!.outputs.connectionTarget : {}
output appId string = app.id
output resolvedAppName string = app.name
output appUrl string = 'https://${app.properties.defaultHostName}'
output containerId string = container.id
output queueId string = queue.id
output bannerScope string = '${vault.id}/secrets/DemoBanner'
output appSettings object = {
  StorageServiceUri: storage.properties.primaryEndpoints.blob
  StorageContainerName: container.name
  ServiceBusFullyQualifiedNamespace: split(split(split(bus.properties.serviceBusEndpoint, '://')[1], '/')[0], ':')[0]
  ServiceBusQueueName: queue.name
  KeyVaultUri: vault.properties.vaultUri
  DemoBannerSecretName: 'DemoBanner'
  DemoStage: stage
  AzureCredentialMode: 'ManagedIdentity'
}
