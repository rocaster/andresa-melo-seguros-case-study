// Azure SQL logical server + one small Basic-tier database.
targetScope = 'resourceGroup'

param location string
param tags object
param serverName string
param databaseName string = 'app'
param adminLogin string
@secure()
param adminPassword string

resource server 'Microsoft.Sql/servers@2023-08-01-preview' = {
  name: serverName
  location: location
  tags: tags
  properties: {
    administratorLogin: adminLogin
    administratorLoginPassword: adminPassword
    minimalTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
  }
}

resource database 'Microsoft.Sql/servers/databases@2023-08-01-preview' = {
  parent: server
  name: databaseName
  location: location
  tags: tags
  sku: {
    name: 'Basic'
    tier: 'Basic'
  }
  properties: {
    collation: 'Latin1_General_CI_AI'
    maxSizeBytes: 2147483648 // 2 GB is plenty for one brokerage
    requestedBackupStorageRedundancy: 'Local'
  }
}

// The Consumption plan has no fixed outbound IP and cannot join a VNet, so the Function reaches
// SQL through the "Allow Azure services" rule (0.0.0.0). See docs/security.md for the trade-off.
resource allowAzureServices 'Microsoft.Sql/servers/firewallRules@2023-08-01-preview' = {
  parent: server
  name: 'AllowAzureServices'
  properties: {
    startIpAddress: '0.0.0.0'
    endIpAddress: '0.0.0.0'
  }
}

var fqdn = server.properties.fullyQualifiedDomainName

output serverFqdn string = fqdn
output databaseName string = database.name

// SQLAlchemy URL. Marked secure so it never shows up in deployment outputs; the caller stores it in Key Vault.
@secure()
output connectionUrl string = 'mssql+pyodbc://${adminLogin}:${uriComponent(adminPassword)}@${fqdn}:1433/${databaseName}?driver=ODBC+Driver+18+for+SQL+Server&Encrypt=yes&TrustServerCertificate=no'
