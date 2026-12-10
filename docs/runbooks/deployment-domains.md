# Deployment domains

## Current state

The Academy sources no host from a custom domain. Every deployment is reached
at its `*.vercel.app` URL, currently
`https://innovasci-open-academy.vercel.app`, until the zone is delegated to
Vercel. The site builds its canonical origin from `NEXT_PUBLIC_APP_URL`, then
`VERCEL_PROJECT_PRODUCTION_URL`, then `VERCEL_URL`; no host is hard-coded.

The zone `innovasciopenacademy.com.ng` currently returns NXDOMAIN, so it is not
delegated to any nameserver. Check the registrar account before changing it.
Removing any custom-domain alias from the Vercel project needs a token with
write access to that project.

## Delegate the zone to Vercel

1. In the domain registrar, replace every existing nameserver with:

   ```
   ns1.vercel-dns.com
   ns2.vercel-dns.com
   ```

2. Wait for the registrar to publish the delegation. Confirm it:

   ```bash
   dig +short NS innovasciopenacademy.com.ng
   ```

3. Add the domain back to the Vercel project only after the nameservers
   resolve to Vercel. Vercel then issues the certificate.

4. Set the production environment variable:

   ```
   NEXT_PUBLIC_APP_URL=https://www.innovasciopenacademy.com.ng
   ```

5. Update the Supabase Auth site URL and redirect URLs in
   `supabase/config.toml`, and set the WebAuthn relying-party ID to
   `innovasciopenacademy.com.ng`.

6. Update the data settings that hold absolute URLs:

   - `credentials.verify.base_url`
   - `comms.marketing.unsubscribe_base_url`

7. Keep the Postmark sender on a domain with verified DKIM and SPF records.
   A `*.vercel.app` host cannot send mail.

## Without the custom domain

- Vercel supplies `VERCEL_PROJECT_PRODUCTION_URL`; `getSiteUrl()` uses it.
- Supabase Auth accepts `https://*.vercel.app/**` in local configuration.
- Passkeys cannot use a wildcard relying-party ID. Enrol passkeys only after
  the custom domain is delegated, or use a stable `*.vercel.app` project URL
  and set the relying-party ID to that exact host.
- The notice link allowlist accepts both the Vercel host and the retired
  Academy host, so notices issued before the change keep working.

## Rollback

Re-add the previous nameservers at the registrar and remove the domain from the
Vercel project. Set `NEXT_PUBLIC_APP_URL` back to the Vercel URL.
