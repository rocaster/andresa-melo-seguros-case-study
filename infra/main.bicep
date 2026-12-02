// One resource group per client: tagged, budget-capped, delete-protected.
// Subscription-scope deployment. Sanitized/adapted from the project's own IaC; every name is a parameter or derived.
targetScope = 'subscription'

@description('Short lowercase slug of the client, e.g. "acme-seguros". Drives names and the cost-allocation tag.')
@minLength(3)
@maxLength(20)
param clientSlug string

@description('Region for data and compute. Pick the one closest to the client.')
param location string = 'brazilsouth'

@description('Region for the Static Web Apps (the Free tier is not offered in every region).')
param staticWebAppLocation string = 'eastus2'

@allowed([ 'prod', 'staging' ])
param environmentName string = 'prod'

@description('Receives the 80% and 100% budget alerts.')
param alertEmail string

@description('Monthly budget, in the currency the subscription is billed in.')
param monthlyBudget int = 60

@description('First day of a month (yyyy-MM-01): the current one or a future one. The Budgets API rejects anything else.')
param budgetStartDate string

@description('SQL administrator login. "admin" is not allowed by Azure.')
param sqlAdminLogin string

@secure()
param sqlAdminPassword string

param panelUser string = 'admin'

@secure()
@description('pbkdf2 hash of the panel password (see tools in the API repo; never the plain password).')
param panelPasswordHash string

@secure()
@description('Long random string used to sign the 12-hour login token.')
param authSecret string

@secure()
@description('HMAC secret that signs provider webhooks. Required: missing secret -> 503; bad signature -> 403.')
param ycloudWebhookSecret string

@secure()
param ycloudApiKey string = ''
@description('Sender number in E.164, e.g. +<country><area><number>. Not a secret.')
param ycloudSenderNumber string = ''

var uniq = take(uniqueString(subscription().subscriptionId, clientSlug), 6)
var tags = {
  client: clientSlug
  project: 'broker-management-system'
  environment: environmentName
}
var rgName = 'rg-${clientSlug}-${environmentName}'

resource rg 'Microsoft.Resources/resourceGroups@2024-03-01' = {
  name: rgName
  location: location
  tags: tags
}

module storage 'modules/storage.bicep' = {
  name: 'storage'
  scope: rg
  params: {
    location: location
    tags: tags
    accountName: take('st${replace(clientSlug, '-', '')}${uniq}', 24)
  }
}

module sql 'modules/sql.bicep' = {
  name: 'sql'
  scope: rg
  params: {
    location: location
    tags: tags
    serverName: 'sql-${clientSlug}-${uniq}'
    adminLogin: sqlAdminLogin
    adminPassword: sqlAdminPassword
  }
}

module vault 'modules/keyvault.bicep' = {
  name: 'keyvault'
  scope: rg
  params: {
    location: location
    tags: tags
    vaultName: take('kv-${clientSlug}-${uniq}', 24)
    sqlConnectionUrl: sql.outputs.connectionUrl
    storageConnectionString: storage.outputs.connectionString
    panelPasswordHash: panelPasswordHash
    authSecret: authSecret
    ycloudWebhookSecret: ycloudWebhookSecret
    ycloudApiKey: ycloudApiKey
  }
}

module panel 'modules/staticwebapp.bicep' = {
  name: 'panel'
  scope: rg
  params: {
    location: staticWebAppLocation
    tags: tags
    appName: 'swa-${clientSlug}-panel-${uniq}'
  }
}

module landing 'modules/staticwebapp.bicep' = {
  name: 'landing'
  scope: rg
  params: {
    location: staticWebAppLocation
    tags: tags
    appName: 'swa-${clientSlug}-landing-${uniq}'
  }
}

module api 'modules/functionapp.bicep' = {
  name: 'api'
  scope: rg
  params: {
    location: location
    tags: tags
    appName: 'func-${clientSlug}-${uniq}'
    planName: 'plan-${clientSlug}-${uniq}'
    vaultName: vault.outputs.name
    vaultId: vault.outputs.id
    panelUser: panelUser
    ycloudSenderNumber: ycloudSenderNumber
    hasYcloudKey: ycloudApiKey != ''
    // The Static Web Apps hostname is only known after creation; tighten this after the first deploy.
    allowedOrigins: [
      'https://${panel.outputs.hostname}'
    ]
  }
}

// Budget lives at subscription scope but is filtered to this client's resource group.
resource budget 'Microsoft.Consumption/budgets@2024-08-01' = {
  name: 'budget-${clientSlug}'
  properties: {
    category: 'Cost'
    amount: monthlyBudget
    timeGrain: 'Monthly'
    timePeriod: {
      startDate: budgetStartDate
    }
    filter: {
      dimensions: {
        name: 'ResourceGroupName'
        operator: 'In'
        values: [
          rg.name
        ]
      }
    }
    notifications: {
      Alert80: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 80
        contactEmails: [
          alertEmail
        ]
        thresholdType: 'Actual'
      }
      Alert100: {
        enabled: true
        operator: 'GreaterThan'
        threshold: 100
        contactEmails: [
          alertEmail
        ]
        thresholdType: 'Actual'
      }
    }
  }
}

// Last: lock the group once everything exists.
module locks 'modules/locks.bicep' = {
  name: 'locks'
  scope: rg
  dependsOn: [
    api
    landing
    panel
  ]
}

output resourceGroupName string = rg.name
output apiHostname string = api.outputs.hostname
output panelHostname string = panel.outputs.hostname
output landingHostname string = landing.outputs.hostname
output vaultName string = vault.outputs.name
output sqlServerFqdn string = sql.outputs.serverFqdn
