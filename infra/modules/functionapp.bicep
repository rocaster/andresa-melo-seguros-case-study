// Linux Consumption (Y1) Function App with a system-assigned identity.
// Secrets are NOT stored in app settings: they are Key Vault references resolved by that identity.
targetScope = 'resourceGroup'

param location string
param tags object
param appName string
param planName string
param vaultName string
param vaultId string
param panelUser string
param whatsappProvider string = 'ycloud'
param ycloudSenderNumber string = ''
param hasYcloudKey bool = false
param googleReviewLink string = ''
@description('Origins allowed by CORS. Use the panel hostname once it is known.')
param allowedOrigins array = []

// Built-in role: Key Vault Secrets User
var keyVaultSecretsUserRole = '4633458b-17de-408a-b874-0445c86b69e6'
var vaultDns = 'https://${vaultName}${environment().suffixes.keyvaultDns}'

resource vault 'Microsoft.KeyVault/vaults@2023-07-01' existing = {
  name: vaultName
}

resource plan 'Microsoft.Web/serverfarms@2023-12-01' = {
  name: planName
  location: location
  tags: tags
  sku: {
    name: 'Y1'
    tier: 'Dynamic'
  }
  properties: {
    reserved: true // Linux
  }
}

resource app 'Microsoft.Web/sites@2023-12-01' = {
  name: appName
  location: location
  tags: tags
  kind: 'functionapp,linux'
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    serverFarmId: plan.id
    httpsOnly: true
    clientAffinityEnabled: false
    siteConfig: {
      linuxFxVersion: 'Python|3.11'
      ftpsState: 'Disabled'
      minTlsVersion: '1.2'
      cors: {
        allowedOrigins: allowedOrigins
        supportCredentials: false // the panel authenticates with a Bearer token, not cookies
      }
      appSettings: [
        { name: 'FUNCTIONS_EXTENSION_VERSION', value: '~4' }
        { name: 'FUNCTIONS_WORKER_RUNTIME', value: 'python' }
        { name: 'AzureWebJobsFeatureFlags', value: 'EnableWorkerIndexing' }
        // --- secrets: Key Vault references -------------------------------------------------
        { name: 'AzureWebJobsStorage', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/armazenamento-conexao/)' }
        { name: 'SQL_CONNECTION_STRING', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/sql-connection-string/)' }
        { name: 'ADMIN_SENHA_HASH', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/admin-password-hash/)' }
        { name: 'AUTH_SEGREDO', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/auth-secret/)' }
        { name: 'ARMAZENAMENTO_CONEXAO', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/armazenamento-conexao/)' }
        { name: 'YCLOUD_WEBHOOK_SEGREDO', value: '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/ycloud-webhook-segredo/)' }
        { name: 'YCLOUD_API_KEY', value: hasYcloudKey ? '@Microsoft.KeyVault(SecretUri=${vaultDns}/secrets/ycloud-api-key/)' : '' }
        // --- plain settings -----------------------------------------------------------------
        { name: 'ADMIN_USUARIO', value: panelUser }
        { name: 'WHATSAPP_PROVEDOR', value: whatsappProvider }
        { name: 'YCLOUD_NUMERO_REMETENTE', value: ycloudSenderNumber }
        { name: 'LINK_AVALIACAO_GOOGLE', value: googleReviewLink }
        { name: 'DIAS_ANTES_BOLETO', value: '3' }
        { name: 'DIAS_ANTES_REAJUSTE', value: '60' }
        { name: 'JANELA_REAJUSTE', value: '1' }
        { name: 'DIAS_ANTES_RENOVACAO', value: '30' }
        { name: 'DIAS_AVALIACAO_GOOGLE', value: '4' }
        { name: 'ARMAZENAMENTO_CONTAINER', value: 'documents' }
      ]
    }
  }
}

// Let the Function's identity read (only read) secrets from the vault.
resource secretsAccess 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(vaultId, app.id, keyVaultSecretsUserRole)
  scope: vault
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', keyVaultSecretsUserRole)
    principalId: app.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

output hostname string = app.properties.defaultHostName
output principalId string = app.identity.principalId
