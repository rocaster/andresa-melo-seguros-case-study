# Data model

19 tables, SQLAlchemy models, Azure SQL in the cloud and SQLite locally. Table and column names in the code are in
Portuguese (the client's domain language); English glosses are used here.

## Tables by area

| Area | Tables (code name -> meaning) |
|---|---|
| Clients | `cliente` -> client |
| Sales funnel | `oportunidade` -> opportunity (one table for insurance, consortium and financing pipelines, told apart by a product field and its own stage list), `pendencia_feita` -> to-do items marked done |
| Policies | `apolice` -> policy (line-specific fields kept in a JSON column; PDF reference), `plano_saude` -> health plan (bill due day, yearly adjustment date) |
| Consortiums | `consorcio_simulacao` -> simulation, `consorcio_cota` -> quota, `consorcio_lance` -> bid, `consorcio_parcela` -> instalment |
| Financing | `financiamento` -> financing record |
| Finance | `lancamento_financeiro` -> ledger entry (commission / receipt / reversal) |
| Commissions | `comissao_regra` -> per-insurer, per-line rule (percentage, instalments, expected day), `parcela_comissao` -> expected instalment (status: pending, paid, paid with difference, cancelled, reversed; *overdue* is derived: pending with an expected date in the past), `estorno_comissao` -> reversal, `repasse_comissao` -> producer payout reservation (no screen yet) |
| Registers | `seguradora` -> insurer/partner, `seguradora_categoria` -> its categories, `guia_acesso` -> access guide used in welcome messages |
| Messaging | `mensagem_log` -> message log |

## Relationships

```mermaid
erDiagram
    CLIENT ||--o{ POLICY : has
    CLIENT ||--o{ HEALTH_PLAN : has
    POLICY |o--o{ HEALTH_PLAN : "optionally backs"
    CLIENT ||--o{ CONSORTIUM_QUOTA : holds
    CLIENT ||--o{ FINANCING : takes
    CLIENT ||--o{ LEDGER_ENTRY : "money in/out"
    CLIENT ||--o{ MESSAGE_LOG : "talks with"
    OPPORTUNITY }o--o| CLIENT : "converts into"
    CONSORTIUM_QUOTA ||--o{ CONSORTIUM_INSTALMENT : has
    CONSORTIUM_QUOTA ||--o{ CONSORTIUM_BID : has
    CONSORTIUM_SIMULATION }o--o| CLIENT : "for"
    INSURER ||--o{ COMMISSION_RULE : defines
    INSURER ||--o{ INSURER_CATEGORY : "is tagged"
    POLICY ||--o{ COMMISSION_INSTALMENT : generates
    CONSORTIUM_QUOTA ||--o{ COMMISSION_INSTALMENT : generates
    COMMISSION_INSTALMENT ||--o{ COMMISSION_REVERSAL : "may have"
    COMMISSION_INSTALMENT ||--o{ COMMISSION_PAYOUT : "reserved for"
    COMMISSION_INSTALMENT }o--o| LEDGER_ENTRY : "posts to"
    MESSAGE_LOG }o--o| POLICY : "about"
    MESSAGE_LOG }o--o| OPPORTUNITY : "about"
```

Design notes:

* **Policy -> insurer is by name**, not by key (the policy stores the insurer name; the form only offers active insurers of the right category). Simple, and a renamed insurer does not rewrite history.
* **Line-specific fields are JSON.** Each line of business (auto, home, life, health, professional liability, e-bike...) defines its own fields in code; the database stays narrow.
* **Commission instalments are generated, then protected.** Pending ones are recalculated when the policy or rule changes; instalments already paid, paid with a difference, or reversed are never rewritten.
* **Idempotency in the message log.** A unique key per automated event prevents duplicates; inbound events use `provider:direction:id`.
* **Money uses fixed-point `Numeric` columns**, not floats.

## Migration history

Numbered T-SQL scripts, applied in order to databases that already exist. All are idempotent and none drops data.

| # | Purpose |
|---|---|
| 001 | Initial schema: clients, policies, health plans, ledger, access guides, message log |
| 002 | Funnel (opportunities) and "marked done" to-do items |
| 003 | Consortiums: simulations, quotas, bids, instalments; links from funnel and ledger |
| 004 | Insurers/partners with categories, financing, seeded partner list |
| 005 | Seeds the health-plan access guides without overwriting edits, and applies a partner rename consistently across tables |
| 006 | Messaging: direction, origin, provider and opportunity link on the message log |
| 007 | Commissions: rules, expected instalments, reversals, payout reservation |
| 008 | "Backfill whatever is missing" for columns/tables that `create_all` does not add to existing tables; prints a before/after check |
| 009 | Wording update of the seeded health-plan guides (only rows not edited by the user) |
| 010 | Second wording update of the same guides (same protection) |
| 011 | Text columns converted to `NVARCHAR(MAX)` so emoji and accents survive; repairs rows that had been stored with `?` |

A generic example of the pattern is in [`../db/example-migration.sql`](../db/example-migration.sql).
