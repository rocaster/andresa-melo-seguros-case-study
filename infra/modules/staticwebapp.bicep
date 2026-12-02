// An (empty) Static Web App on the Free tier. Content is pushed later by GitHub Actions.
targetScope = 'resourceGroup'

param location string
param tags object
param appName string

resource site 'Microsoft.Web/staticSites@2023-12-01' = {
  name: appName
  location: location
  tags: tags
  sku: {
    name: 'Free'
    tier: 'Free'
  }
  properties: {}
}

output hostname string = site.properties.defaultHostname
output name string = site.name
