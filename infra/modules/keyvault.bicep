// Key Vault (RBAC mode). Every secret the API needs lives here; the Function reads them by reference.
targetScope = 'resourceGroup'

param location string
param tags object
param vaultName string

@secure()
param sqlConnectionUrl string
@secure()
param storageConnectionString string
@secure()
param panelPasswordHash string
@secure()
param authSecret string
@secure()
@description('HMAC secret that signs provider webhooks. Required: missing secret -> 503; bad signature -> 403.')
param ycloudWebhookSecret string
@secure()
@description('Provider API key. Leave empty until the key is issued; the setting stays empty rather than pointing at a missing secret.')
param ycloudApiKey string = ''

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' = {
  name: vaultName
  location: location
  tags: tags
  properties: {
    tenantId: subscription().tenantId
    sku: {
      family: 'A'
      name: 'standard'
    }
    enableRbacAuthorization: true // role assignments, not access policies
    enableSoftDelete: true
    softDeleteRetentionInDays: 7
  }
}

resource sqlSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: vault
  name: 'sql-connection-string'
  properties: {
    value: sqlConnectionUrl
  }
}

resource storageSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: vault
  name: 'armazenamento-conexao'
  properties: {
    value: storageConnectionString
  }
}

resource hashSecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: vault
  name: 'admin-password-hash'
  properties: {
    value: panelPasswordHash
  }
}

resource authSecretResource 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: vault
  name: 'auth-secret'
  properties: {
    value: authSecret
  }
}

resource ycloudWebhookSecretResource 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = {
  parent: vault
  name: 'ycloud-webhook-segredo'
  properties: {
    value: ycloudWebhookSecret
  }
}

resource ycloudKeySecret 'Microsoft.KeyVault/vaults/secrets@2023-07-01' = if (ycloudApiKey != '') {
  parent: vault
  name: 'ycloud-api-key'
  properties: {
    value: ycloudApiKey
  }
}

output name string = vault.name
output id string = vault.id
output uri string = vault.properties.vaultUri
