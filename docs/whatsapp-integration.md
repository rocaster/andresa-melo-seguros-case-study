# WhatsApp integration

The YCloud integration is built and ready. The broker keeps using the **WhatsApp Business app** on her number, and the system sends the routine messages
(bill reminder, rate-adjustment notice, renewal, welcome with an access guide, review request, consortium follow-ups)
through an API, **on the same number**, with every message, sent or received, visible in the panel.

## 1. Why a provider, and why Coexistence

WhatsApp Business **Coexistence** lets one phone number be active on the Business app *and* on the API at the same time.
At the time this was researched (late 2026), Meta's documentation placed Coexistence onboarding inside Embedded Signup and
required the party doing the onboarding to be a Solution Partner or Tech Provider, so an individual developer integrating directly
could not offer it to a client. The practical routes were: use a provider that supports it, become a Tech Provider (disproportionate for one
client), move the number to API-only (the broker loses the app), or use two numbers. The project chose a **provider API (YCloud)** with Coexistence.
Re-check the current rules and prices before copying this decision; they change.

## 2. Components

```mermaid
flowchart LR
    subgraph app["Function App"]
        routines["Daily timers + welcome flow"]
        sender["Sender<br/>(provider adapter)"]
        hook["POST /api/webhook/ycloud"]
        log[("message_log")]
    end
    routines --> sender
    sender -->|"POST /v2/whatsapp/messages<br/>X-API-Key"| prov["Provider API"]
    prov --> cust(["Customer"])
    prov -.->|"events (signed)"| hook
    hook --> log
    sender --> log
    phone(["Broker's phone<br/>WhatsApp Business app"]) <--> prov
```

| Piece | Behaviour |
|---|---|
| **Provider selector** | `WHATSAPP_PROVEDOR` is `meta` (direct Cloud API, the default) or `ycloud`. Both implement the same small interface, so the routines do not know which one is active. |
| **Templates** | Nine message templates, one per business event: billing reminder, rate-adjustment notice, renewal, welcome, Google-review request, and four consortium messages (assembly, instalment, contemplation, proposal). Each declares an ordered list of variables and a body with positional placeholders. They are registered with the provider/Meta in the *utility* category, language `pt_BR`; names must match the approved names exactly. |
| **Free text** | Available through the YCloud adapter for replies inside the service window. The direct-Meta adapter sends templates only. |
| **Sending path** | Default: the provider's asynchronous queue endpoint. A synchronous "send directly" endpoint exists and can be requested per call. |
| **Phone handling** | Numbers are normalized to digits with country code, converted to E.164 (`+<country><area><number>`) for the provider, and **masked in logs**. |
| **Message log** | Every message in or out becomes a `message_log` row: phone, direction (`in` / `out`), origin (`system`, `app`, `customer`), template, text, provider payload, status, external id, idempotency key, and links to the client / policy / health plan / opportunity when the number matches. |
| **Idempotency** | Each automated event builds a key (event type + target). A key that already succeeded is skipped, so re-running a timer cannot double-send. Failed attempts can be retried. |

## 3. Send guards and a fail-closed webhook

* A send needs the provider **API key** and the **sender number**. If either is missing the adapter refuses and records a failure, so a half-configured system cannot message anyone.
* Phone numbers are **masked in logs**.
* The webhook signing secret is **required** and lives in Key Vault as `ycloud-webhook-segredo` (app setting `YCLOUD_WEBHOOK_SEGREDO`). If the secret is missing, the endpoint returns **503** and writes an error to the log (`YCLOUD_WEBHOOK_SEGREDO` is not configured). A missing header or an invalid signature returns **403**. The body is not processed in either case.

## 4. Webhook endpoint

`POST /api/webhook/ycloud` in the Function App (anonymous at the platform level; authenticated by signature in code).

**Registration** (in the provider's dashboard):

* URL: `https://<function-app-name>.azurewebsites.net/api/webhook/ycloud`
* Events: `whatsapp.message.updated` (delivery status), `whatsapp.inbound_message.received` (customer wrote), `whatsapp.smb.message.echoes` (the broker wrote from the phone app), and, to import the app's past conversations, `whatsapp.smb.history`.
* Shared secret: stored in Key Vault, surfaced as `YCLOUD_WEBHOOK_SEGREDO`.

**Signature check.** The signature header has the form `t=<timestamp>,s=<hex>`. The expected value is
`HMAC-SHA256(secret, "<timestamp>." + <raw request body bytes>)`, compared in constant time.
A missing secret is handled **before** this check and returns `503` (with an error in the log). A missing header or an
invalid signature returns `403`. Invalid JSON -> `400`.

**Event handling.**

| Event | Result |
|---|---|
| `message.updated` | Finds the log row by provider/WhatsApp message id and moves the status `accepted/sent -> sent`, `delivered -> delivered`, `read -> read`. Status only moves **forward** (a late "sent" cannot overwrite "read"); `failed` always wins and stores the provider's error text. |
| `inbound_message.received` | New row: direction `in`, origin `customer`. The phone is matched to a client and/or open opportunity. |
| `smb.message.echoes` | New row: direction `out`, origin `app`, i.e. what the broker typed on her phone. |
| `smb.history` | Same shape as above, marked as history; duplicates are ignored via the idempotency key (`provider:direction:message-id`). History records that carry no message (only progress/phase) write nothing. |
| anything else | Logged and ignored. |

The result is that the panel's *Messages* screen shows one conversation history that mixes automated messages, customer replies
and the broker's own phone messages.

## 5. Onboarding the number (Coexistence): the human part

Done once, with the broker present, because it needs her phone and her Facebook/Meta business account:

1. Update the **WhatsApp Business** app (not the regular WhatsApp) on her phone to a recent version; keep the phone online.
2. Make sure the person who signs in during the flow is an **administrator of the Meta business portfolio that owns the number**. This is the step that fails most often: the number may be attached to a portfolio the signed-in account cannot see, and the flow then offers a "Disconnect WhatsApp Business account?" screen instead of continuing. Do **not** disconnect; sign in with the account that administers that portfolio (or have that admin add you), and pick that portfolio.
3. In the provider dashboard choose the Coexistence / Business-app connection, sign in with Facebook, select the portfolio, enter the number, scan or enter the code the app shows.
4. On the phone, confirm the connection and choose whether to share chat history; leave the app open while it syncs.
5. Check the connection status in the provider dashboard; create the API key.
6. Register the templates; wait for approval.
7. Store the API key in Key Vault (the webhook secret is already there from the initial deploy), set `WHATSAPP_PROVEDOR=ycloud` and the sender number, register the webhook, and confirm a test message to a number you control.

Operational limits to know (verify against current provider/Meta documentation): groups, disappearing and view-once messages, broadcast lists and
some app-only features are not available through the API; linked devices are re-linked after onboarding; the Business app must be opened periodically
or the API connection can be dropped; the 24-hour customer-service window applies to API sends but not to what is typed in the app.

## 6. Configuration reference

| Setting | Purpose | Secret? |
|---|---|---|
| `WHATSAPP_PROVEDOR` | `meta` or `ycloud` | no |
| `YCLOUD_API_KEY` | Provider API key, sent as `X-API-Key` | **yes** (Key Vault) |
| `YCLOUD_NUMERO_REMETENTE` | Connected sender number, E.164 | no |
| `YCLOUD_WEBHOOK_SEGREDO` | Verifies webhook signatures | **yes** (Key Vault) |
| `LINK_AVALIACAO_GOOGLE` | URL used by the review-request template | no |
| `DIAS_ANTES_BOLETO` / `DIAS_ANTES_REAJUSTE` / `JANELA_REAJUSTE` / `DIAS_ANTES_RENOVACAO` / `DIAS_AVALIACAO_GOOGLE` | Lead times for the routines (defaults 3 / 60 / 1 / 30 / 4) | no |

(Setting names are the application's own and are kept as-is so the examples in [`../config`](../config) match the code.)

## 7. Testing

The test suite covers the provider adapter's payload building (template and text), masked logging, the refusal when credentials
are missing, a missing webhook secret (the route returns 503 and logs an error), signature validation (valid, invalid, missing or malformed header returns 403), event mapping (status
order, inbound, echo, history duplicates), and phone-to-client matching. None of it touches the network.

A manual end-to-end check: with the provider connected, send a message to **one test number you control**; confirm delivery
webhooks update the status; confirm a reply typed on the phone appears as an `app`-origin row.
