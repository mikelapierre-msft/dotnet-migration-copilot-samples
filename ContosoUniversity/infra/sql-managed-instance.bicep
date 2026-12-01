targetScope = 'resourceGroup'

// Called only by main's opt-in gate. Names are generated ONLY in main.
// Cross-parameter CIDR/Windows-worker checks are enforced by the PS entry point.
param names {
  instance: string
  vnet: string
  miSubnet: string
  appSubnet: string
  nsg: string
  routes: string
}
param location string
param stage string
param tenantId string
@minLength(1)
@maxLength(128)
param adminName string
@minLength(36)
@maxLength(36)
param adminObjectId string
@allowed(['Group', 'User'])
param adminPrincipalType string
@allowed(['GP_Gen5', 'GP_G8IM'])
param skuName string
@allowed([4, 8, 16])
param vCores int
@minValue(32)
@maxValue(16384)
param storageSizeInGB int
@allowed(['LicenseIncluded', 'BasePrice'])
param licenseType string
param vnetPrefix string
param miSubnetPrefix string
param appSubnetPrefix string

// Microsoft Learn: managedinstances@2023-08-01; Entra-only creation ARM example:
// /azure/azure-sql/database/authentication-azure-ad-only-authentication-create-server
// No SQL administrator login/password is required when Entra-only is true.
// administrators is a CREATE-time bootstrap, not administrator update/adoption.
// No directory roles/Graph permissions are granted to the system identity here.

resource nsg 'Microsoft.Network/networkSecurityGroups@2024-05-01' = {
  name: names.nsg
  location: location
  tags: { DemoStage: stage }
  // Do NOT PUT an inline securityRules collection over service-managed rules.
}

// Service-aided subnet configuration owns mandatory internal/health-probe rules
// and routes. Never hard-code or use its reserved Microsoft.Sql-managedInstances_
// rule prefix. Explicit application/control-plane rules do not rely on OPTIONAL
// service-created rules. Lower-priority deny rules leave mandatory rules intact.
resource appSql 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = {
  parent: nsg
  name: 'allow-app-tds'
  properties: {
    access: 'Allow'
    direction: 'Inbound'
    priority: 1000
    protocol: 'Tcp'
    sourceAddressPrefix: appSubnetPrefix
    sourcePortRange: '*'
    destinationAddressPrefix: miSubnetPrefix
    destinationPortRange: '1433'
  }
}
resource denyInbound 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = {
  parent: nsg
  name: 'deny-other-inbound'
  properties: {
    access: 'Deny'
    direction: 'Inbound'
    priority: 4096
    protocol: '*'
    sourceAddressPrefix: '*'
    sourcePortRange: '*'
    destinationAddressPrefix: '*'
    destinationPortRange: '*'
  }
}
resource azureHttps 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = {
  parent: nsg
  name: 'allow-azure-https'
  properties: {
    access: 'Allow'
    direction: 'Outbound'
    priority: 1000
    protocol: 'Tcp'
    sourceAddressPrefix: miSubnetPrefix
    sourcePortRange: '*'
    destinationAddressPrefix: 'AzureCloud'
    destinationPortRange: '443'
  }
}
resource entraHttps 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = {
  parent: nsg
  name: 'allow-entra-https'
  properties: {
    access: 'Allow'
    direction: 'Outbound'
    priority: 1010
    protocol: 'Tcp'
    sourceAddressPrefix: miSubnetPrefix
    sourcePortRange: '*'
    destinationAddressPrefix: 'AzureActiveDirectory'
    destinationPortRange: '443'
  }
}
// AzurePlatformDNS is a Deny-only platform opt-out tag, NOT an Allow target.
// Keep DNS available: use the documented all-regions platform IP for these allows.
// With default Azure DNS, DNS bypasses NSGs unless that special tag is targeted.
// https://learn.microsoft.com/azure/virtual-network/what-is-ip-address-168-63-129-16
resource dns 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = [for (protocol, i) in ['Tcp', 'Udp']: {
  parent: nsg
  name: 'allow-platform-dns-${toLower(protocol)}'
  properties: {
    access: 'Allow'
    direction: 'Outbound'
    priority: 1020 + i
    protocol: protocol
    sourceAddressPrefix: miSubnetPrefix
    sourcePortRange: '*'
    destinationAddressPrefix: '168.63.129.16'
    destinationPortRange: '53'
  }
}]
resource denyOutbound 'Microsoft.Network/networkSecurityGroups/securityRules@2024-05-01' = {
  parent: nsg
  name: 'deny-other-outbound'
  properties: {
    access: 'Deny'
    direction: 'Outbound'
    priority: 4096
    protocol: '*'
    sourceAddressPrefix: '*'
    sourcePortRange: '*'
    destinationAddressPrefix: '*'
    destinationPortRange: '*'
  }
}
resource routes 'Microsoft.Network/routeTables@2024-05-01' = {
  name: names.routes
  location: location
  tags: { DemoStage: stage }
  properties: {
    disableBgpRoutePropagation: false
    // Omit routes: preserve service-aided mandatory routes on repeat provision.
    // No forced tunnel, Internet SQL exposure, VPN, peering or custom DNS.
  }
}
resource vnet 'Microsoft.Network/virtualNetworks@2024-05-01' = {
  name: names.vnet
  location: location
  tags: { DemoStage: stage }
  properties: {
    addressSpace: { addressPrefixes: [vnetPrefix] }
    // Default Azure DNS resolves the public MI hostname to its VNet-local IP.
    // Do not create/override database.windows.net with a private DNS zone.
    subnets: [
      {
        name: names.miSubnet
        properties: {
          addressPrefix: miSubnetPrefix
          networkSecurityGroup: { id: nsg.id }
          routeTable: { id: routes.id }
          delegations: [
            {
              name: 'sql-managed-instance'
              properties: { serviceName: 'Microsoft.Sql/managedInstances' }
            }
          ]
        }
      }
      {
        name: names.appSubnet
        properties: {
          addressPrefix: appSubnetPrefix
          delegations: [
            {
              name: 'app-service'
              properties: { serviceName: 'Microsoft.Web/serverFarms' }
            }
          ]
        }
      }
    ]
  }
  dependsOn: [appSql, denyInbound, azureHttps, entraHttps, dns, denyOutbound]
}

resource instance 'Microsoft.Sql/managedInstances@2023-08-01' = {
  name: names.instance
  location: location
  tags: { DemoStage: stage }
  identity: { type: 'SystemAssigned' }
  sku: {
    name: skuName
    tier: 'GeneralPurpose'
    family: skuName == 'GP_Gen5' ? 'Gen5' : 'G8IM'
    capacity: vCores
  }
  properties: {
    administrators: {
      administratorType: 'ActiveDirectory'
      azureADOnlyAuthentication: true
      login: adminName
      sid: adminObjectId
      principalType: adminPrincipalType
      tenantId: tenantId
    }
    subnetId: '${vnet.id}/subnets/${names.miSubnet}'
    vCores: vCores
    storageSizeInGB: storageSizeInGB % 32 == 0 && storageSizeInGB <= (vCores == 4 ? 2048 : vCores == 8 ? 8192 : 16384)
      ? storageSizeInGB : fail('Unsupported classic General Purpose storage/vCore combination.')
    licenseType: licenseType
    publicDataEndpointEnabled: false
    proxyOverride: 'Proxy' // Private TDS 1433 only; no redirect port range needed.
    minimalTlsVersion: '1.2'
    isGeneralPurposeV2: false
    zoneRedundant: false
    requestedBackupStorageRedundancy: 'Local'
  }
}

output appSubnetId string = '${vnet.id}/subnets/${names.appSubnet}'
output connectionTarget object = {
  id: instance.id
  fqdn: instance.properties.fullyQualifiedDomainName
  port: 1433
  vnetId: vnet.id
  miSubnetId: '${vnet.id}/subnets/${names.miSubnet}'
  appSubnetId: '${vnet.id}/subnets/${names.appSubnet}'
  nsgId: nsg.id
  routeTableId: routes.id
}
