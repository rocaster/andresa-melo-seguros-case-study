# Security

This document describes the controls that are in the code and in the infrastructure templates, and separates them from
practices that are applied operationally in the live environment. It also lists what is *not* done yet. A security
write-up that only lists strengths is marketing.

Legend: **[code]** enforced by the application, **[iac]** enforced by the infrastructure template in [`../infra`](../infra),
**[ops]** an operational practice applied to the live environment, not captured in code.

## 1. Threat model in one paragraph

The system holds personal and financial data of a brokerage's clients (names, phone numbers, policy and commission data).
It is exposed to the internet because the broker uses it from any device. The realistic threats are credential theft or
guessing, a leaked secret in a repository, an accidental deletion or runaway bill, an unsolicited or duplicated message to a
customer, and a forged webhook. The controls below map to those.

## 2. Identity and access

| Control | Detail |
|---|---|
| Single admin user **[code]** | One login for the panel. Simple on purpose for a one-person business; no roles yet (see gaps). |
| Password storage **[code]** | `pbkdf2-sha256`, 260,000 iterations, random 16-byte salt. Only the hash is deployed; the plain password never leaves the owner's password manager. A helper to generate the hash is in [`../tools/hash_password.py`](../tools/hash_password.py). |
| Token **[code]** | HMAC-SHA256 signed `user|expiry|signature`, valid 12 hours, verified with constant-time comparison; user name and expiry are checked. |
| Route protection **[code]** | A wrapper authenticates every API handler. The only public routes are the health check and the login. Webhooks are separate routes and authenticate by signature. |
| No default credentials in production **[code/ops]** | The sample local settings use a demo password that is documented as *local only*; the deployment guide requires generating a fresh hash and a fresh signing secret before anything is published. |
| MFA **[ops]** | Enabled on the accounts that administer the cloud environment. Recommended for GitHub, the DNS registrar and the mail admin console as well. |
| Least privilege for the app **[iac]** | The Function's managed identity holds only *Key Vault Secrets User* (read secrets) on the vault. |

## 3. Secrets

* **Key Vault in RBAC mode** with soft-delete (7-day retention) **[iac]**. Secrets always present: SQL connection URL, storage connection string (account key used by the Functions runtime and by PDF storage), password hash, token-signing secret, and the WhatsApp webhook signing secret. The WhatsApp provider API key is added when it is issued; until then the setting stays empty rather than pointing at a missing secret.
* **Key Vault references** in app settings **[iac]**: the value of the setting is a pointer, not the secret. The Function's managed identity resolves `AzureWebJobsStorage` and `ARMAZENAMENTO_CONEXAO` from the secret `armazenamento-conexao`, plus SQL, the password hash, the token-signing secret and `YCLOUD_WEBHOOK_SEGREDO` (`ycloud-webhook-segredo`).
* **Deliberate exception — `DEPLOYMENT_STORAGE_CONNECTION_STRING` [ops/iac].** On Flex Consumption, `func azure functionapp publish` reads this setting itself and **does not resolve Key Vault references**. It stays a plain app setting on purpose. Putting it behind a reference would break the next publish (that already happened once). The package still uploads with the user-assigned managed identity; this string is only how the CLI finds the deployment container. `az functionapp config appsettings set` merges and does not delete it. The Consumption (Y1) template in this repo does not create the setting, because that plan publishes without it.
* **Nothing sensitive in Git [code/ops]:** `local.settings.json` is ignored; the repositories only carry an example file with placeholders; deployment tokens live in repository secrets.
* **Secrets on the command line:** the deployment guide reads them from environment variables or prompts so they do not land in shell history or in a committed parameters file.

## 4. Network and transport

| Control | Detail |
|---|---|
| HTTPS only, TLS 1.2 minimum **[iac]** | Function App `httpsOnly`, `minTlsVersion 1.2`; SQL `minimalTlsVersion 1.2`; storage `supportsHttpsTrafficOnly` + `TLS1_2`. |
| FTP/FTPS disabled **[iac]** | `ftpsState: Disabled` on the Function App. |
| Encrypted SQL connections **[code]** | Connection URL requires `Encrypt=yes` and does not trust unknown certificates. |
| CORS **[iac]** | No credentials are used (bearer token), and the sanitized template restricts origins to the panel hostname. *The project's original template used `*`; acceptable only because there are no cookies, and tightened here.* |
| SQL firewall **[iac] + [ops]** | The template creates only the *Allow Azure services* rule, because the Consumption plan has no fixed outbound IP and no VNet integration. Anything else is a short-lived rule for the administrator's own IP, removed after use; the live rule set is reviewed and kept minimal. |

## 5. Data protection

* **Private blob container, public access disabled** at the account level **[iac]**.
* **Upload validation [code]:** must be a real PDF (signature check), 5 MB cap, sanitized file name, storage layer refuses paths outside its root.
* **Phone numbers in logs are masked [code]** (first digits and last two only); the full number is stored only where the business needs it, in the database.
* **Schema is parameter-bound [code]:** SQLAlchemy with bound parameters; no string-built SQL in request paths.
* **No personal data in this repository.** The screenshots come from a fictitious dataset.

## 6. Protecting the environment from mistakes

| Control | Detail |
|---|---|
| One resource group per client **[iac]** | Isolation, simple access reviews, simple cost view. |
| `CanNotDelete` lock **[iac]** | On the resource group; inherited by every resource and child resource. Deleting on purpose means removing the lock first, which is the point. Run schema work and temporary firewall changes *before* locking, or remove the lock for the duration. |
| Tags on every resource **[iac]** | `client`, `project`, `environment`. |
| Budget with alerts **[iac]** | Monthly budget filtered to the group; e-mail at 80% and 100% of actual spend. |
| Soft-delete on Key Vault **[iac]** | 7 days to recover a deleted vault or secret. |
| Infrastructure as code **[iac]** | `what-if` before `create`; a second template adapts resources originally created in the portal without recreating them. |

## 7. Messaging safety

* **Webhook signatures fail closed [code].** The signing secret is required and lives in Key Vault (`ycloud-webhook-segredo`, setting `YCLOUD_WEBHOOK_SEGREDO`). Provider events must carry a valid HMAC-SHA256 over the raw body (see [whatsapp-integration.md](whatsapp-integration.md)). If the secret is missing, the endpoint returns `503` and logs an error; it does not process the body. A missing or invalid signature returns `403`.
* **Sends without credentials are refused [code].** A send needs the provider API key and the sender number; if either is missing the adapter refuses and records a failure, so a half-configured system cannot message anyone.
* **Idempotency [code]:** every automated message has a key (event + target); a key that already succeeded is skipped.
* **Templates [ops]:** business-initiated messages use pre-approved *utility* templates only.
* **Review requests are scheduled, not immediate**, and the lead time is validated (3 to 5 days).

## 8. Known gaps and trade-offs

1. **Single admin user.** No roles, no per-user audit trail. Fine for one owner; the first thing to change for a team.
2. **"Allow Azure services" SQL rule.** Broader than a private endpoint. Closing it needs VNet integration (Flex Consumption or Premium) and a private endpoint, at higher cost.
3. **Storage access is still key-based**, even though the key lives in Key Vault and is read through a Key Vault reference. Moving the runtime and the PDF code to identity-based access (RBAC on the storage account) would remove the key altogether.
4. **No application-level rate limiting or lockout on the login route.** The platform's own throttling applies; adding a failed-attempt counter is on the list.
5. **Telemetry is minimal** by design (cost). Log stream and invocation history exist; alerts on exceptions do not.
6. **Static Web Apps Free tier** has no SLA and no private networking; acceptable for a brochure site and a panel with no sensitive logic in the browser.
