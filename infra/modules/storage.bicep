// Storage account for (a) the Functions runtime and (b) a private container with policy PDFs.
targetScope = 'resourceGroup'

param location string
param tags object
@description('Globally unique, 3-24 lowercase letters/digits.')
param accountName string

resource account 'Microsoft.Storage/storageAccounts@2023-05-01' = {
  name: accountName
  location: location
  tags: tags
  sku: {
    name: 'Standard_LRS'
  }
  kind: 'StorageV2'
  properties: {
    accessTier: 'Hot'
    allowBlobPublicAccess: false // no anonymous reads, ever
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowSharedKeyAccess: true // the connection string (account key) is stored in Key Vault, not in app settings
  }
}

resource blobs 'Microsoft.Storage/storageAccounts/blobServices@2023-05-01' = {
  name: 'default'
  parent: account
}

resource documents 'Microsoft.Storage/storageAccounts/blobServices/containers@2023-05-01' = {
  name: 'documents'
  parent: blobs
  properties: {
    publicAccess: 'None'
  }
}

output name string = account.name

// Stored in Key Vault and read by the Function through a Key Vault reference.
@secure()
output connectionString string = 'DefaultEndpointsProtocol=https;AccountName=${account.name};AccountKey=${account.listKeys().keys[0].value};EndpointSuffix=${environment().suffixes.storage}'
