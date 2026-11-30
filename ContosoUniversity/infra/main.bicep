targetScope = 'resourceGroup'

@allowed(['live', 'golden'])
param stage string
param location string
param tenantId string

@description('Operator-owned dedicated Windows app/plan. Not an adoption or slot template.')
param appName string
param planName string
@allowed(['B1', 'B2', 'B3', 'S1', 'S2', 'S3', 'P1v3', 'P2v3', 'P3v3'])
param planSku string
param storageAccountName string
@allowed(['Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS'])
param storageSku string
param containerName string
param serviceBusNamespaceName string
@allowed(['Basic', 'Standard'])
param serviceBusSku string
param queueName string
param vaultName string
@allowed(['standard', 'premium'])
param vaultSku string

@description('Opt in ONLY after an operator has separately bootstrapped DemoBanner. No secret value is accepted.')
param grantBannerAccess bool = false

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: planName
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
  name: appName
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

resource storage 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: storageAccountName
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
  name: containerName
  properties: { publicAccess: 'None' }
}

resource bus 'Microsoft.ServiceBus/namespaces@2024-01-01' = {
  name: serviceBusNamespaceName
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
  name: queueName
  properties: {
    lockDuration: 'PT1M'
    maxDeliveryCount: 10
    defaultMessageTimeToLive: 'P14D'
  }
}

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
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
  name: 'contoso-${stage}-access'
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

// Safe configuration only; no app payload, SQL, telemetry or secret output.
output appId string = app.id
output appUrl string = 'https://${app.properties.defaultHostName}'
output containerId string = container.id
output queueId string = queue.id
output bannerScope string = '${vault.id}/secrets/DemoBanner'
output appSettings object = {
  StorageServiceUri: storage.properties.primaryEndpoints.blob
  StorageContainerName: containerName
  ServiceBusFullyQualifiedNamespace: split(split(split(bus.properties.serviceBusEndpoint, '://')[1], '/')[0], ':')[0]
  ServiceBusQueueName: queueName
  KeyVaultUri: vault.properties.vaultUri
  DemoBannerSecretName: 'DemoBanner'
  DemoStage: stage
  AzureCredentialMode: 'ManagedIdentity'
}
