targetScope = 'resourceGroup'

@description('Existing Windows App Service. This template never redeploys the site or its backend resources.')
param appName string
param tenantId string = subscription().tenantId
param location string = resourceGroup().location
param clientId string = ''

@description('Prepare creates only the dedicated sign-in identity. Enable only after registration, federation, settings and application deployment are ready.')
param enableAuthentication bool = false

resource app 'Microsoft.Web/sites@2023-12-01' existing = {
  name: appName
}

resource signInIdentity 'Microsoft.ManagedIdentity/userAssignedIdentities@2023-01-31' = {
  name: 'id-auth-${uniqueString(app.id, tenantId)}'
  location: location
}

resource authentication 'Microsoft.Web/sites/config@2023-12-01' = if (enableAuthentication) {
  parent: app
  name: 'authsettingsV2'
  properties: {
    platform: {
      enabled: true
    }
    globalValidation: {
      requireAuthentication: true
      unauthenticatedClientAction: 'RedirectToLoginPage'
      redirectToProvider: 'azureActiveDirectory'
    }
    identityProviders: {
      azureActiveDirectory: {
        enabled: true
        registration: {
          clientId: clientId
          openIdIssuer: uri(environment().authentication.loginEndpoint, '${tenantId}/v2.0')
          clientSecretSettingName: 'OVERRIDE_USE_MI_FIC_ASSERTION_CLIENTID'
        }
        login: {
          loginParameters: [
            'scope=openid profile email'
          ]
        }
        validation: {
          allowedAudiences: [
            clientId
            'api://${clientId}'
          ]
        }
      }
    }
    login: {
      tokenStore: {
        enabled: true
      }
      allowedExternalRedirectUrls: []
    }
    httpSettings: {
      requireHttps: true
    }
  }
}

output identityId string = signInIdentity.id
output identityClientId string = signInIdentity.properties.clientId
output identityPrincipalId string = signInIdentity.properties.principalId
output callbackUrl string = 'https://${appName}.azurewebsites.net/.auth/login/aad/callback'
output authenticationEnabled bool = enableAuthentication
