# Insurance Broker Platform on Azure: a case study

> **Docs-only repository.** The application source code and the client's data are private and are not in this repo.
> What *is* here: the architecture, the deployment workflow, the security model, sanitized infrastructure-as-code
> and example configuration, so the approach can be read, reviewed and reproduced.

**Client:** [Andresa Melo Seguros](https://andresamelo.com.br), an independent insurance brokerage in Brazil.
**Built by:** Alex (Rokay) Costa: cloud architecture, backend, front end, deployment and operations.

![Architecture](docs/img/architecture.png)

---

## The problem

A small brokerage sells and services several kinds of products at once: insurance (health, life, auto, home, business...),
consortiums and financing. Everything the broker has to remember (which health-plan bill is due in three days, whose
policy renews next month, which commission instalment never arrived, who needs a welcome message) lives in
different places. She also needed a public web presence and a business mailbox on her own domain, and all of it had to
run at a cost a one-person business can carry, without becoming a security liability for her clients' data.

## The solution

Two pieces, delivered on Azure inside **one dedicated resource group per client**:

1. **A management system** (web panel + serverless API + SQL database) that tracks the sales funnel, clients, policies,
   consortiums, financing, finances and commission instalments, and that sends the right WhatsApp message at the right time.
2. **A landing page** for the brokerage with a WhatsApp click-to-chat button, plus **corporate email** on the client's domain.

### What the panel covers

The panel UI is in Brazilian Portuguese (the client's language); module names are shown here with an English gloss.

| Module (UI name) | What it does |
|---|---|
| **Início** (Today) | Daily to-do list: due bills, upcoming renewals and rate adjustments, open quotes, consortium alerts, commissions to receive. |
| **Funil** (Funnel) | Sales kanban per product line. Insurance: contact, quote, proposal, closed, welcome, lost. Consortium: contact, simulation, proposal, closed, lost. Financing: contact, simulation, credit analysis, approved, contract signed, lost. A closed deal can be converted into a client + policy (or consortium quota / financing record). |
| **Clientes** (Clients) | Client records; every policy, message and money movement hangs off the client. |
| **Mensagens** (Messages) | Log of every WhatsApp message in and out, with delivery status and origin (system, phone app, customer). |
| **Apólices** (Policies) | Policies by line of business (auto, business, condominium, e-bike, health, home, life, professional liability...). Line-specific fields are stored as JSON; PDFs go to private blob storage. |
| **Consórcios** (Consortiums) | Letter-of-credit simulator, quotas, bids and instalments, with assembly/instalment alerts. |
| **Financiamentos** (Financing) | Financing proposals with their own pipeline and commission. |
| **Financeiro** (Finance) | Ledger of commission, receipt and reversal entries, linked to policies, quotas and financing records. |
| **Controle de comissões** (Commission control) | Expected commission instalments generated from per-insurer rules; mark received (with difference), cancel, reverse; monthly totals and rankings; CSV statement reconciliation. |
| **Boletos e reajustes** (Billing & rate adjustments) | Health-plan bill due dates and yearly price-adjustment anniversaries, which drive the reminders. |
| **Cadastros** (Registers) | Insurers/partners (with categories) and access guides used in welcome messages. |

### Screenshots

Captured from a local run with **fictitious demo data** (the UI is in Portuguese).

| Funnel | Commission control |
|---|---|
| ![Funnel](docs/img/screenshots/funnel.png) | ![Commissions](docs/img/screenshots/commissions.png) |
| **Today** | **Policies** |
| ![Home](docs/img/screenshots/home.png) | ![Policies](docs/img/screenshots/policies.png) |

---

## Architecture

```mermaid
flowchart LR
    broker([Broker<br/>browser or phone])
    prospect([Prospect])
    gh[GitHub + Actions]

    subgraph rg["Azure: one resource group per client (tags, budget alerts, CanNotDelete lock)"]
        panel["Static Web App<br/>Panel (HTML/CSS/JS)"]
        landing["Static Web App<br/>Landing page + WhatsApp button"]
        func["Azure Functions (Python)<br/>HTTP API + 5 timers + webhook<br/>managed identity"]
        sql[("Azure SQL<br/>Basic tier")]
        blob[("Blob Storage<br/>private container: PDFs")]
        kv[["Key Vault<br/>RBAC mode"]]
    end

    provider["WhatsApp provider API<br/>(Business app + API on one number)"]
    wa([Customer's WhatsApp])
    zoho["Zoho Mail<br/>MX / SPF / DKIM on the client's domain"]

    broker -->|HTTPS| panel
    prospect -->|HTTPS| landing
    panel -->|REST + Bearer token| func
    func --> sql
    func --> blob
    func -.->|Key Vault references| kv
    func -->|templates / text| provider
    provider -.->|status + inbound webhooks| func
    provider --> wa
    gh -->|deploy on push| panel
    gh -->|deploy on push| landing
    gh -.->|manual func publish| func
```

More detail: [docs/architecture.md](docs/architecture.md).

### Azure services and why each one

| Service | Role | Why this choice |
|---|---|---|
| **Azure Static Web Apps** (Free) x2 | Panel and landing page | Static files, free TLS and custom domains, deploys straight from GitHub. No framework, so no build step to break. |
| **Azure Functions** (Python, Linux) | REST API, daily timers, webhook | Scales to zero and bills per execution; a brokerage "wakes" the API a few hundred times a day. Timers replace a separate scheduler. |
| **Azure SQL Database** (Basic) | System of record | Relational data (clients -> policies -> instalments -> money) with real constraints. The one fixed monthly cost. The same SQLAlchemy code runs on SQLite locally. |
| **Blob Storage** (private) | Policy PDFs | Keeps files out of the database; no public access. |
| **Key Vault** (RBAC) | All application secrets | Secrets never sit in Git or in plain app settings; the Function resolves them through its managed identity. |
| **Cost Management budget** | Spending guard | Monthly budget filtered to the client's resource group, alerts at 80% and 100%. |
| **Resource locks + tags** | Protection and accountability | `CanNotDelete` on the group; `client` / `project` / `environment` tags on everything for cost allocation. |
| **GitHub Actions** | CI/CD for the static sites | Push to deploy. |
| **WhatsApp provider API** (YCloud) | Messaging | Built and ready: the broker keeps the WhatsApp Business app on her number *and* the system sends automated messages (Coexistence), with signed webhooks. |
| **Zoho Mail** | Corporate email | Mailbox on the client's own domain, configured with MX, SPF and DKIM records. |

### Daily automation

Five timer-triggered functions (cron in UTC; Brazil has no daylight-saving time, so UTC-3 year-round):

| Local time | Job | Who gets a message |
|---|---|---|
| 09:00 | Billing reminder | Active health plans whose bill is due in N days (default 3) |
| 10:00 | Rate-adjustment review | Plans whose yearly adjustment anniversary is about 60 days away |
| 10:30 | Renewal | Closed policies ending within the next 30 days |
| 11:00 | Review request | Closed policies whose review request is scheduled for today or earlier |
| 11:30 | Consortium | Assembly, instalment, contemplation and proposal follow-ups |

Every send writes a message-log row with an idempotency key, so a re-run does not message the same person twice for the same event (an attempt that *failed* can be retried).

---

## Security in one screen

* **Secrets:** only in Key Vault (RBAC mode, soft-delete on), read by reference via the Function's managed identity. Nothing sensitive in the repo.
* **Auth:** single admin user, `pbkdf2-sha256` password hash (260,000 iterations), HMAC-signed bearer token valid 12 hours, constant-time comparisons. Every API route requires the token except the health check and the login. Webhooks verify the provider's HMAC signature.
* **Transport and storage:** HTTPS-only, TLS 1.2+, FTPS disabled, SQL connections encrypted, blob public access off.
* **Blast-radius control:** one resource group per client, `CanNotDelete` lock, budget alerts, tags.
* **Accounts:** MFA on the accounts that administer the cloud environment.
* **Messaging safety:** every automated message has an idempotency key; the webhook signing secret is required (missing secret → 503 and an error in the log; missing or invalid signature → 403); a send without provider credentials is refused and logged.

Full detail, including the trade-offs and known gaps: [docs/security.md](docs/security.md).

## CI/CD and deploy workflow

* **Panel and landing page:** GitHub Actions with `Azure/static-web-apps-deploy` and `skip_app_build: true` (there is nothing to compile). Push to the deploy branch, site updates.
* **API:** published from the CLI with Azure Functions Core Tools (`func azure functionapp publish`), remote build installs the requirements.
* **Infrastructure:** Bicep at subscription scope (`what-if` first, then `create`). A second template adapts resources originally created in the portal.
* **Database:** numbered, idempotent T-SQL migrations (`001` to `011`) applied by hand for existing databases; `create_all` covers fresh ones.

Step-by-step with placeholders: [docs/deployment.md](docs/deployment.md). Sanitized IaC: [infra/](infra/).

## Data model overview

19 tables around three hubs: **client**, **opportunity** (the funnel) and **message log**. Policies, health plans,
consortium quotas, financing records and ledger entries all point back to the client; commission instalments point to the
policy or quota that generated them; every message points to whatever it was about.

```mermaid
erDiagram
    CLIENT ||--o{ POLICY : has
    CLIENT ||--o{ HEALTH_PLAN : has
    CLIENT ||--o{ CONSORTIUM_QUOTA : holds
    CLIENT ||--o{ FINANCING : takes
    CLIENT ||--o{ LEDGER_ENTRY : "money in/out"
    CLIENT ||--o{ MESSAGE_LOG : "talks with"
    OPPORTUNITY }o--o| CLIENT : "converts into"
    CONSORTIUM_QUOTA ||--o{ CONSORTIUM_INSTALMENT : has
    CONSORTIUM_QUOTA ||--o{ CONSORTIUM_BID : has
    INSURER ||--o{ COMMISSION_RULE : defines
    INSURER ||--o{ INSURER_CATEGORY : "is tagged"
    POLICY ||--o{ COMMISSION_INSTALMENT : generates
    CONSORTIUM_QUOTA ||--o{ COMMISSION_INSTALMENT : generates
    COMMISSION_INSTALMENT ||--o{ COMMISSION_REVERSAL : "may have"
    COMMISSION_INSTALMENT ||--o{ COMMISSION_PAYOUT : "reserved for"
```

Details and the migration history: [docs/data-model.md](docs/data-model.md).

## Lessons learned

1. **Static sites with no build should say so.** The Static Web Apps build service (Oryx) failed on a stray `package.json`
   with no `build` script. `skip_app_build: true`, `app_location: "/"` and an empty `output_location` fixed it. Publishing
   the repo root (not just `web/`) also keeps shared assets such as the logo reachable.
2. **A linked Static Web App refuses CLI deploys.** Once a site is wired to GitHub, `swa deploy` with the CLI token is rejected; the workflow is the only path.
3. **`create_all` never alters an existing table.** Adding a column to a model works locally and silently breaks the live database. Numbered, idempotent migrations (and a "backfill whatever is missing" script) became the rule.
4. **Text columns need to be Unicode from day one.** Emoji in a message template turned into `?` because the ORM created `VARCHAR`; a migration moved the text columns to `NVARCHAR(MAX)`.
5. **In Bicep, `reference()` on app settings returns an empty collection.** Reading the existing settings that way and writing them back with `union()` wiped the ones the platform had added, and the next publish broke. `list()` (a POST that returns the values) is the fix.
6. **Plan types change the infrastructure code.** The greenfield template uses Linux Consumption; the production app that ended up in place runs on Flex Consumption with a user-assigned identity for deployment storage. The code stayed the same; the IaC and the publish flow did not.
7. **Budgets have sharp edges.** The start date must be the first of the current or a future month, and the amount has no currency field: it is in whatever currency the subscription is billed in.
8. **Key Vault references fail quietly without the role.** The identity needs *Key Vault Secrets User* before the reference resolves, and an unset secret should produce an *empty* setting, not a reference to a secret that does not exist.
9. **Treat messaging as production from day one.** An idempotency key on every message, a required webhook signature that fails closed (503 if the secret is missing, 403 if the signature is missing or invalid), and a provider adapter behind one interface keep the WhatsApp integration safe: a send without credentials is refused and logged.
10. **Time zones: say it in the table.** Timers run in UTC; the client thinks in local time. The schedule table lists both.
11. **Coexistence is a provider feature, not a switch.** To keep the WhatsApp Business app *and* the API on one number, a messaging provider that supports Coexistence was needed; connecting directly to the platform API as an individual developer did not offer it at the time of the research.

## Known gaps (and what comes next)

Honest list, also repeated in [docs/security.md](docs/security.md): single admin user (no roles yet); CORS is wide open in the
original template (tightened in the sanitized IaC here); the Function reaches SQL through the "Allow Azure services" rule
because the Consumption plan has no VNet integration; Application Insights is not part of the base template, to protect the budget.

## Repository map

```
README.md                    this file
docs/
  architecture.md            components, data flow, hosting choices
  deployment.md              reproducible step-by-step with placeholders
  security.md                controls, trade-offs, known gaps
  whatsapp-integration.md    provider adapter, signed webhooks, Coexistence
  email-and-domain.md        custom domain and Zoho Mail DNS records
  data-model.md              tables, relations, migration history
  img/                       architecture diagram + demo screenshots
infra/                       sanitized Bicep (subscription scope + modules)
config/                      example settings (placeholders only)
examples/github-actions/     deploy workflows for the two static sites
db/                          example of an idempotent migration
tools/                       diagram renderer, password-hash helper
```

## License

Documentation and code snippets: [MIT](LICENSE). The client's name, brand and the screenshots are used with the client's
permission and are **not** covered by that license; they remain the property of their owners.
