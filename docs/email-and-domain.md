# Custom domain and corporate email

The client's domain serves three things: the **landing page** (Static Web Apps), the **mailbox** (Zoho Mail) and,
indirectly, her brand in WhatsApp messages. They share one DNS zone and must not step on each other.

## Website

* The landing page is a Static Web App with a custom domain. Azure issues and renews the TLS certificate at no cost.
* DNS: a `CNAME` for `www` pointing at the Static Web App hostname, and the validation record Azure asks for. The bare domain
  (apex) needs an alias-style record or a registrar that can flatten `CNAME`s; if your registrar cannot, use `www` as the canonical host and redirect.
* The page declares its canonical URL and Open Graph / JSON-LD metadata so link previews and search show the brand correctly.

## Email (Zoho Mail)

Zoho hosts the mailbox; Azure is not involved. Steps, in order:

1. Create the organization in Zoho Mail and **add the domain**.
2. **Verify ownership** with the TXT (or CNAME) record Zoho shows.
3. **MX records**, so mail arrives. For Zoho's US data center these are `mx.zoho.com` (priority 10), `mx2.zoho.com` (20) and `mx3.zoho.com` (50). Other regions use other hosts (`.eu`, `.in`, `.com.au`...); copy the values from your admin console.
4. **SPF**, so receivers know Zoho may send for the domain: one TXT record at the apex, `v=spf1 include:zoho.com ~all` (use the include for your region). There must be exactly **one** SPF record per domain; merge if you already have one.
5. **DKIM**, so messages are signed: Zoho generates a selector and a public key; publish it as a TXT record at `<selector>._domainkey.<your-domain>`, then enable it in the console.
6. Optional but recommended: **DMARC**, a TXT record at `_dmarc.<your-domain>`, for example `v=DMARC1; p=none; rua=mailto:<report-address>` to start in monitoring mode.
7. Turn on **MFA** for the Zoho admin and for the mailbox owner.
8. Test with a message to and from an external mailbox; inspect the headers for `spf=pass` and `dkim=pass`.

Record values change between Zoho regions and plans; treat the above as the shape of the work and copy the exact values from Zoho's current documentation and your admin console.

## What the application does *not* do with email

The system does not send email. Customer notifications go through WhatsApp. That keeps the mail setup a pure DNS and
account-hygiene task, with no credentials in the application.

## Checklist

- [ ] `www` (and apex or redirect) resolve to the Static Web App and serve over HTTPS.
- [ ] MX, SPF (single record), DKIM, and DMARC are published and verified.
- [ ] MFA on the registrar, DNS provider and Zoho admin accounts.
- [ ] The registrar account recovery details belong to the business owner.
