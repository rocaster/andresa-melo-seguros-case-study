# Architecture

![Architecture diagram](img/architecture.png)

## 1. Design goals

| Goal | Consequence |
|---|---|
| Run for a one-person business | Serverless and free tiers wherever they exist; one small fixed cost (SQL Basic). |
| Safe with clients' personal and financial data | Secrets in Key Vault, private storage, authenticated API, signed webhooks, no data in Git. |
| Reusable for the next client | One resource group per client, everything parameterized, tags for cost allocation. |
| Easy to demo and test | The same code runs on SQLite locally; a fictitious demo dataset; unit tests never call the provider. |
| No messaging accidents | Messages are idempotent, logged and gated by a switch that is **off by default**. |

## 2. Components

### 2.1 Panel (Azure Static Web Apps)

Plain HTML, CSS and JavaScript: no framework, no bundler, no build step. One page per module, a shared script for the menu,
API calls and formatting. The API address is saved in the browser at sign-in, so the same panel build can point at a local
API or the cloud one. The bearer token is kept in the browser and sent as an `Authorization` header (no cookies, so no CSRF surface and
CORS can stay credential-less).

A `staticwebapp.config.json` at the repo root redirects `/` to `/web/index.html` with a 302 (a rewrite would leave the URL at `/` and
the relative `css/` and `js/` paths would 404). The site is published from the **repo root** so the pages and the shared logo folder travel together.

### 2.2 Landing page (Azure Static Web Apps)

A single `index.html` with inline CSS, a handful of images and a floating WhatsApp button (a `wa.me` click-to-chat link with a
pre-filled message). It carries Open Graph tags, a canonical URL and JSON-LD structured data for search and link previews.
It lives in its **own repository and its own Static Web App**, so the marketing site and the business system deploy and fail independently.

### 2.3 API (Azure Functions, Python, programming model v2)

* One blueprint per module (clients, policies, consortiums, health plans, funnel/opportunities, pending items, finance, commissions, financing, insurers, access guides, reports, session, webhooks).
* A thin web layer wraps every handler: it answers CORS pre-flights, checks the bearer token unless the route is explicitly public (`/api/saude` health check and `/api/login`), and maps domain errors to JSON responses.
* Business rules live in a `servicos` (services) layer that works on a SQLAlchemy session, which is why the same logic is covered by plain `pytest` tests against SQLite.
* Per-line-of-business field definitions are small modules; their values are stored as JSON on the policy.
* Five **timer triggers** run the daily routines (billing, rate adjustment, renewal, review request, consortium). They use the same services as the HTTP routes.
* Two **webhook routes** receive delivery/inbound events from the WhatsApp provider (see [whatsapp-integration.md](whatsapp-integration.md)); they authenticate by signature, not by bearer token.
* On start-up the app calls `create_all` for a fresh database and seeds reference data (insurers, health-plan access guides) without overwriting what the broker edited.

### 2.4 Data (Azure SQL Database, Basic)

SQLAlchemy 2 over `pyodbc` and ODBC Driver 18, with `Encrypt=yes`. 19 tables; see [data-model.md](data-model.md).
Schema changes for databases that already exist are **numbered, idempotent T-SQL scripts**.

### 2.5 Files (Blob Storage)

Policy PDFs go to a private container (public access disabled). Uploads are checked (must start with the PDF signature, 5 MB cap), file names are sanitized
and the storage layer refuses paths that escape its folder. Locally the same interface writes to a folder on disk.

### 2.6 Secrets (Key Vault)

RBAC authorization (no access policies). The Function app has a managed identity with the *Key Vault Secrets User* role.
App settings contain `@Microsoft.KeyVault(SecretUri=...)` references; the platform resolves them at run time. Secrets always held:
SQL connection URL, storage connection string, panel password hash, token-signing secret, and the WhatsApp webhook signing secret.
The WhatsApp provider API key is added when it is issued.

### 2.7 Messaging (WhatsApp provider API)

A provider-agnostic sender with two adapters selected by one setting, templates for each business event, a message log
with idempotency keys, and a signed webhook. Details: [whatsapp-integration.md](whatsapp-integration.md).

### 2.8 Email and domain

Corporate mailbox on the client's own domain with Zoho Mail, DNS records for delivery and authentication. It is deliberately
**independent of the application**: the system does not send email. Details: [email-and-domain.md](email-and-domain.md).

## 3. Request flows

### 3.1 A broker works in the panel

```mermaid
sequenceDiagram
    participant B as Broker (browser)
    participant S as Static Web App
    participant F as Function App
    participant K as Key Vault
    participant Q as Azure SQL
    B->>S: GET panel pages (static)
    B->>F: POST /api/login {user, password}
    F->>K: (at start-up) resolve secret references
    F-->>B: bearer token (valid 12 h)
    B->>F: GET/POST /api/... with Authorization: Bearer
    F->>Q: SQLAlchemy session, commit or roll back
    F-->>B: JSON
```

### 3.2 A policy is closed and the customer gets a welcome message

```mermaid
sequenceDiagram
    participant B as Broker
    participant F as Function App
    participant Q as Azure SQL
    participant P as WhatsApp provider
    participant C as Customer
    B->>F: save policy with status "closed"
    F->>Q: policy row, expected commission instalments generated
    F->>Q: pick the access guide (line-specific first, then general)
    F->>P: send "welcome" template
    F->>Q: message_log row with idempotency key
    P->>C: WhatsApp message
    P-->>F: webhook: delivered / read
    F->>Q: update status (never moves backwards)
    Note over F,Q: the review request is scheduled a few days later and sent by a timer
```

### 3.3 The nightly routines

Timers fire in UTC and the table in the README lists the local-time equivalents. Each routine selects candidates with a date window
(for example "bill due in exactly N days"), builds an idempotency key per event, skips events already handled, sends or simulates the
message, and writes the log row. A one-day tolerance on the rate-adjustment window absorbs a missed timer.

## 4. Hosting choices and trade-offs

| Topic | Decision | Trade-off |
|---|---|---|
| Compute | Functions on a consumption-style plan | Scales to zero; cold starts; no VNet integration on classic Consumption. |
| Plan type | The reference IaC creates **Linux Consumption (Y1)**. The production app that is running uses **Flex Consumption** with a user-assigned managed identity for deployment storage and Key Vault references, Python 3.12. | Flex changes how packages are deployed and how app settings are modelled; the application code is identical. On Flex, `DEPLOYMENT_STORAGE_CONNECTION_STRING` must stay a plain setting: `func publish` does not resolve Key Vault references. |
| Database | Azure SQL Basic, 2 GB | Fixed monthly cost; plenty for one brokerage; easy to scale later. |
| SQL access | "Allow Azure services" rule | The Function has no fixed outbound IP. A stricter posture needs a plan with VNet integration (and a private endpoint). |
| Front end | No framework | No build chain to maintain; a rewrite would be needed for heavy interactivity. |
| Observability | Log stream and per-function invocation history; budget alerts. Application Insights is optional and not in the base template | Less telemetry, no ingestion bill. Where it exists, sampling is capped. |
| Regions | Data and compute in Brazil South; Static Web Apps in East US 2 | The Free tier is not offered everywhere; static files make the distance irrelevant. |
| One group per client | Full isolation and per-client cost view | Names, tags and the budget are per client; a new client means a new parameter set (and a template edit for client-specific prefixes). |

## 5. Environments

| Where | Database | Messaging | Storage |
|---|---|---|---|
| Developer machine | SQLite file | Unit tests; a local webhook secret (missing secret → 503, bad signature → 403) | Folder on disk (Azurite for the Functions host) |
| Demo | In-memory, one HTML file with fictitious data | None | None |
| Cloud | Azure SQL | YCloud integration, built and ready | Private blob container |

## 6. Testing

A `pytest` suite exercises the services and webhook parsing against SQLite: commissions (generation, receipt, differences, reversals,
reconciliation), consortium maths, funnel and pending items, health-plan guides, line-of-business validation and auth, daily routines
and welcome flow, insurer/financing rules, document storage, and the WhatsApp provider adapter (payloads, signatures, event mapping).
The suite never calls the network.
