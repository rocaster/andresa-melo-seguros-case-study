# infra: sanitized Bicep

A generalized version of the infrastructure code used for the client environment. Names are derived from a `clientSlug`
parameter plus a short hash; there are no subscription, tenant or resource identifiers, and no secrets (they are `@secure()`
parameters supplied at deploy time).

```
main.bicep                    subscription scope: resource group, modules, budget, lock
main.parameters.example.json  non-secret parameters only
modules/
  storage.bicep               storage account + private "documents" container
  sql.bicep                   SQL server + Basic database + "Allow Azure services" rule
  keyvault.bicep              Key Vault (RBAC) + secrets (SQL, storage, auth, webhook; API key when issued)
  functionapp.bicep           Linux Consumption Function App, Key Vault references (including AzureWebJobsStorage), role assignment
  staticwebapp.bicep          Static Web App (Free), used for the panel and for the landing page
  locks.bicep                 CanNotDelete lock on the resource group
```

Compile check (no Azure access needed): `bicep build infra/main.bicep` (or `az bicep build -f infra/main.bicep`).

## How this differs from the project's own IaC

* **Adapted, not copied.** Resource, parameter and secret names were translated and generalized; the structure and the security-relevant choices are the same.
* **WhatsApp provider settings:** the sanitized template requires the webhook signing secret and stores it in Key Vault as `ycloud-webhook-segredo` (setting `YCLOUD_WEBHOOK_SEGREDO`). A missing secret makes `POST /api/webhook/ycloud` return 503 and log an error; a bad signature returns 403. The API key is added when it is issued. The project's original template was written for the direct Meta Cloud API first and gained the provider switch afterwards.
* **Storage secrets:** `AzureWebJobsStorage` and `ARMAZENAMENTO_CONEXAO` are Key Vault references to the same `armazenamento-conexao` secret, resolved by the Function's managed identity. The project's earlier template put those connection strings in app settings.
* **Flex exception:** on Flex Consumption, `DEPLOYMENT_STORAGE_CONNECTION_STRING` stays a plain setting. `func azure functionapp publish` reads it directly and does not resolve Key Vault references. This template (Y1) does not create that setting.
* **CORS** is restricted to the panel hostname here; the project's original template allowed `*` (acceptable with bearer tokens and no cookies, but wider than necessary).
* **Lock module** is included here as a first-class piece.
* **Not included:** the second template the project uses to *adapt* resources that were first created in the portal (it references existing resources and merges app settings), and any Flex Consumption specifics (user-assigned identity for deployment storage, runtime in `functionAppConfig`). Both are client-environment specific.

## Known limits of the template

* Linux **Consumption (Y1)**: no VNet integration, hence the "Allow Azure services" SQL rule. See `docs/security.md`.
* Storage access is still key-based, but the connection string lives in Key Vault and is read through a Key Vault reference rather than a plain app setting.
* The budget amount has no currency; it is in the currency the subscription is billed in. The start date must be the first of the current or a future month.
* Not validated against a live subscription as part of this write-up: it compiles with the Bicep CLI, and each module mirrors resources that were deployed for the real project.
