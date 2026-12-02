# Deployment: from an empty subscription to a running client environment

A reproducible walkthrough. Everything client- or tenant-specific is a placeholder in angle brackets.
Nothing here needs to be run to *read* the case study; it documents what was done and how to repeat it.

> **Conventions.** `<client-slug>` is a short lowercase name (for example `acme-seguros`). `<resource-group>` is the group the
> template creates (`rg-<client-slug>-prod` by default). `<function-app-name>`, `<vault-name>`, `<sql-server-name>`,
> `<panel-app-name>` and `<landing-app-name>` are read from the deployment outputs; never guess them, they contain a hash suffix.
> Run commands from the repository root of the *application* repositories (private), with the IaC from [`../infra`](../infra).

## 0. Prerequisites

| Need | Notes |
|---|---|
| Azure subscription | Billed in the currency you want the budget to be measured in (the budget has no currency field). |
| Permissions | **Owner**, or **Contributor + User Access Administrator**. The template assigns a role (Key Vault Secrets User) and creates a subscription-scope budget. |
| Tools | Azure CLI + Bicep (`az bicep install`), Azure Functions Core Tools 4, Python 3.11/3.12, Git, GitHub CLI (optional). ODBC Driver 18 for SQL Server if you run SQL from your machine. |
| Accounts | GitHub (two repositories: system and landing page), the WhatsApp provider account, Zoho Mail admin, access to the domain's DNS. **Turn on MFA for all of them first.** |
| Domain | The client's domain, with DNS you can edit. |

```bash
az login
az account set --subscription "<subscription-name-or-id>"
az bicep install
```

## 1. Prepare the secrets (locally, never in Git)

Generate the panel password hash, a token-signing secret and the WhatsApp webhook signing secret.
Keep the plain panel password in a password manager.

```bash
python tools/hash_password.py                 # prompts twice, prints the hash
export PANEL_PASSWORD_HASH='<paste hash>'
export AUTH_SECRET="$(python -c 'import secrets; print(secrets.token_urlsafe(48))')"
export YCLOUD_WEBHOOK_SECRET="$(python -c 'import secrets; print(secrets.token_urlsafe(48))')"
read -rs SQL_ADMIN_PASSWORD && export SQL_ADMIN_PASSWORD     # silent prompt
```

The SQL admin password needs upper case, lower case, a digit and a symbol. The SQL admin login cannot be `admin`.

## 2. Create the environment (Bicep, subscription scope)

`what-if` shows the plan and creates nothing. Read it before continuing.

```bash
az deployment sub what-if \
  --location brazilsouth \
  --name <client-slug>-what-if \
  --template-file infra/main.bicep \
  --parameters infra/main.parameters.example.json \
  --parameters clientSlug="<client-slug>" \
               alertEmail="<alert-email>" \
               budgetStartDate="<yyyy-MM-01>" \
               sqlAdminLogin="<sql-admin-login>" \
               sqlAdminPassword="$SQL_ADMIN_PASSWORD" \
               panelPasswordHash="$PANEL_PASSWORD_HASH" \
               authSecret="$AUTH_SECRET" \
               ycloudWebhookSecret="$YCLOUD_WEBHOOK_SECRET"
```

Expected: one resource group; a storage account; a SQL server with a Basic database; a Key Vault holding the SQL and storage
connection strings, the password hash, the token-signing secret and the webhook signing secret; a Linux
Consumption Function App with its plan (app settings are Key Vault references, including `AzureWebJobsStorage`); two Static Web Apps; a budget; a delete lock. If it looks right, repeat the command with
`create` instead of `what-if` (and `--name <client-slug>-create`).

Then read the outputs:

```bash
az deployment sub show --name <client-slug>-create --query properties.outputs
```

You get `resourceGroupName`, `apiHostname`, `panelHostname`, `landingHostname`, `vaultName`, `sqlServerFqdn`.

Gotchas seen in practice:

* `budgetStartDate` must be the **first day of the current or a future month**, or the deployment fails on the budget resource.
* Resources already created by hand in the portal? Do not run this template on top of them; adapt them with an `existing`-based template (see the note in [`../infra/README.md`](../infra/README.md)).
* The lock is created last. From now on, deleting anything (including temporary firewall rules) requires removing the lock first, so finish sections 3 to 5 before relying on it, or remove and re-apply it (section 10).

## 3. Database

**Fresh database:** the API creates the tables on first start (`create_all`) and seeds reference data. Skip to section 4.

**Existing database:** apply the numbered scripts in order, from the lowest number not yet applied. They are idempotent and never
drop data. See [data-model.md](data-model.md) for what each one does.

To run scripts from your machine, add a *temporary* firewall rule for your own IP, and remove it afterwards:

```bash
MY_IP="$(curl -s https://api.ipify.org)"
az sql server firewall-rule create -g <resource-group> -s <sql-server-name> \
   -n temp-admin --start-ip-address "$MY_IP" --end-ip-address "$MY_IP"

# ... run the scripts with sqlcmd, Azure Data Studio or the portal query editor ...

az sql server firewall-rule delete -g <resource-group> -s <sql-server-name> -n temp-admin
```

If the lock already exists, the `delete` will be refused until the lock is removed.

## 4. Publish the API

```bash
cd api
func azure functionapp publish <function-app-name> --python
```

Notes:

* Do not use `--no-build`; the remote build installs `requirements.txt` (including `pyodbc`).
* The Function needs **ODBC Driver 18** at run time. If `GET /api/saude` works but every list fails, check the log stream for a missing driver first.
* Key Vault references resolve through the managed identity; allow a few minutes, and restart the app if a setting still shows as unresolved.
* On **Flex Consumption** (the plan the production app uses), leave `DEPLOYMENT_STORAGE_CONNECTION_STRING` as a **plain** app setting. `func azure functionapp publish` reads it directly and does not resolve Key Vault references; turning it into a reference breaks the publish. The package itself still goes up with the user-assigned identity. `appsettings set` merges and will not delete that setting — do not remove it by hand.

Smoke test:

```bash
curl -s https://<function-app-name>.azurewebsites.net/api/saude
# -> {"status":"ok","servico":"..."}
```

## 5. Publish the panel (Static Web Apps + GitHub Actions)

1. Push the system repository to GitHub.
2. Link the panel Static Web App to the repository (portal: *Deployment* -> *GitHub*), or add the workflow from
   [`../examples/github-actions/deploy-panel.yml`](../examples/github-actions/deploy-panel.yml) and store the deployment token as the repository secret
   `AZURE_STATIC_WEB_APPS_API_TOKEN`:
   ```bash
   az staticwebapp secrets list --name <panel-app-name> --query properties.apiKey -o tsv \
     | gh secret set AZURE_STATIC_WEB_APPS_API_TOKEN --repo <github-owner>/<repo>
   ```
3. Keep these workflow settings: `app_location: "/"`, `output_location: ""`, `skip_app_build: true`. Publishing the root keeps `web/` and the shared `assets/` together; the root `staticwebapp.config.json` ([example](../config/staticwebapp.config.json)) redirects `/` to `/web/index.html`.
4. The workflow only fires on the branch listed in `on.push.branches`. Change it when the deploy branch changes.
5. A Static Web App linked to GitHub **refuses `swa deploy` with the CLI token**. Deploy through the workflow.
6. Open the panel, and on the sign-in screen save the API address: `https://<function-app-name>.azurewebsites.net/api` (no trailing slash).
7. Once the panel hostname is final, make sure the Function's CORS allows exactly that origin.

## 6. Publish the landing page

Same pattern, separate repository and separate Static Web App: [`../examples/github-actions/deploy-landing.yml`](../examples/github-actions/deploy-landing.yml).
It is one `index.html` plus assets; no build, so `skip_app_build: true`. Edit the WhatsApp number in the click-to-chat links to the business number before publishing.

## 7. Custom domain and email

* Website: add the custom domain in the Static Web App and create the DNS record it asks for (a `CNAME` for `www`, plus the validation record or an apex alias if your DNS supports it). The certificate is issued by Azure at no cost.
* Email: follow [email-and-domain.md](email-and-domain.md) (Zoho Mail: verification, MX, SPF, DKIM).

## 8. Connect WhatsApp

Follow [whatsapp-integration.md](whatsapp-integration.md). In short: onboard the number in the provider (Coexistence), get an API key,
store it in Key Vault, point the app setting at that secret, set the sender number and register the webhook
(`https://<function-app-name>.azurewebsites.net/api/webhook/ycloud`). The webhook signing secret is already in the vault
from the initial deploy; do not overwrite it unless you are rotating it. Confirm a test message to a number you control.

```bash
az keyvault secret set --vault-name <vault-name> --name ycloud-api-key --value "<api-key>"
az functionapp config appsettings set -g <resource-group> -n <function-app-name> --settings \
  "YCLOUD_API_KEY=@Microsoft.KeyVault(SecretUri=https://<vault-name>.vault.azure.net/secrets/ycloud-api-key/)" \
  "YCLOUD_NUMERO_REMETENTE=<sender-number-in-E.164>" \
  "WHATSAPP_PROVEDOR=ycloud"
```

Alternatively, redeploy `infra/main.bicep` passing `ycloudApiKey` and `ycloudSenderNumber` as well as the secrets already used on the first deploy (including `ycloudWebhookSecret`): the template then creates the API-key secret and the reference for you. Re-running with those parameters empty would blank the settings again, so keep one method.

(You need the *Key Vault Secrets Officer* role, or equivalent, to write secrets in an RBAC vault; the Function only has read access.)

## 9. Verify

- [ ] `az deployment sub show` lists all outputs, no errors.
- [ ] Resource group has the three tags; budget shows the group filter; the alert e-mail address is correct.
- [ ] `GET /api/saude` returns `{"status":"ok",...}`.
- [ ] Signing in with the **new** credentials works (and the example demo credentials do not).
- [ ] `AzureWebJobsStorage` and `ARMAZENAMENTO_CONEXAO` are Key Vault references to `armazenamento-conexao`; `YCLOUD_WEBHOOK_SEGREDO` points at `ycloud-webhook-segredo`. An unsigned post with no secret configured returns `503` (and an error in the log); a missing or invalid signature returns `403`. On Flex, `DEPLOYMENT_STORAGE_CONNECTION_STRING` is still a plain setting, not a Key Vault reference.
- [ ] Upload a PDF: it lands in the private `documents` container (and the container has no public access).
- [ ] After the provider is connected, a test message to a number you control is logged and its delivery status updates.
- [ ] Lock exists on the group; Key Vault soft-delete is on.
- [ ] MFA is on for every admin account; temporary firewall rules are gone.
- [ ] Cost Management, filtered by the group, looks like the expectation (the Basic SQL database is the largest line).

## 10. Operating notes

**Change something while the lock is on.** Updating and creating resources works; only deletion is blocked. To remove something on purpose:

```bash
az lock delete --name protect-from-deletion --resource-group <resource-group>
# ... do the work ...
az deployment group create -g <resource-group> --template-file infra/modules/locks.bicep
```

**Rotate a secret.** Add a new version of the secret in Key Vault; the Function picks up the new version of the reference
within minutes (restart if not). Rotating the panel password means a new hash and a new `admin-password-hash` version.

**Time zones.** Timer schedules are UTC. Brazil has no daylight-saving time, so local time is UTC-3 all year.

## 11. Tear down

```bash
az lock delete --name protect-from-deletion --resource-group <resource-group>
az group delete --name <resource-group> --yes
az consumption budget delete --budget-name budget-<client-slug>      # the budget lives at subscription scope
```

The Key Vault stays in a soft-deleted state for 7 days (the name is reserved until purged). Deleting the group deletes the
database; the Basic tier's backups go with the server. Export what the client needs first.
