// CanNotDelete lock on the whole resource group: nobody (including an admin mid-cleanup) can delete a
// resource by accident. To delete on purpose, remove the lock first.
targetScope = 'resourceGroup'

resource lock 'Microsoft.Authorization/locks@2020-05-01' = {
  name: 'protect-from-deletion'
  properties: {
    level: 'CanNotDelete'
    notes: 'Client workload. Remove this lock deliberately before deleting anything.'
  }
}
