# sktvd-club-bridge

Discourse plugin that receives HMAC-signed webhook events from `skotovody.com` (sktvd-auth Hook #1) about WC Subscription status changes and updates Discourse `members` group accordingly.

This plugin is the **Discourse-side counterpart** of the WordPress sktvd-auth `Club_Subscription_Sync` class. Together they keep Club membership state in real-time sync between WP/WC (source of truth) and Discourse (read replica).

## Architecture

```
  skotovody.com (WP/WC)              club.skotovody.com (Discourse)
  ─────────────────────              ────────────────────────────
  WC Subscription state              "members" group membership
  changes (active|cancelled|         ↑
   expired|on-hold)                  │
                                     │ POST /sktvd-club/subscription-sync
                                     │ HMAC-SHA256 signed (X-Sktvd-Signature)
  sktvd-auth                         │
  Club_Subscription_Sync ────────────┘
  (Hook #1)
```

The bridge does NOT manage Club application approval status — that's per-user `_club_application_status` user_meta on WP side, surfaced to Discourse via SSO payload (sktvd-auth Hook #2 — see `class-discourse-sso.php::build_outgoing_payload()`). The webhook only handles subscription transitions.

## Endpoint

```
POST /sktvd-club/subscription-sync
Headers:
  Content-Type: application/json
  X-Sktvd-Signature: <hex hmac-sha256 of body>
  X-Sktvd-Event: subscription.status_changed
Body:
  {
    "event": "subscription.status_changed",
    "external_id": "<wp_user_id>",
    "is_club_member": true|false,
    "old_status": "trial|active|on-hold|cancelled|expired",
    "new_status": "active|cancelled|expired",
    "subscription_id": "<wc_sub_id>",
    "tier": "real|associate|honorary|none",
    "application_status": "approved|pending|rejected|none",
    "emitted_at": "<ISO8601>"
  }
Responses:
  200 { "state": "applied", "action": "added|removed", "user_id": N }
  200 { "state": "already_in_sync", "user_id": N }
  200 { "state": "deferred", "reason": "user_not_in_discourse_yet" }
  400 { "error": "invalid json" | "external_id required" }
  401 { "error": "invalid signature" }
  500 { "error": "members_group_not_configured" | "internal_server_error" }
```

## Configuration

### 1. Members group

Create a Discourse group named exactly `members` (admin → Groups → New → name: `members`). This is the gate that the bridge plugin manages.

If the group is missing, the plugin returns 500 — it does NOT auto-create it (admin should configure permissions on the group first).

### 2. HMAC secret

Plugin reads from Site Setting `discourse_connect_secret` (same as DiscourseConnect SSO secret). The WP-side emitter (sktvd-auth) signs with the same secret. **Both sides must have identical secrets** — change them in lockstep if rotating.

A future-proofing TODO: add a dedicated Site Setting `sktvd_club_webhook_secret` separate from SSO secret. For Phase 1 the shared secret is acceptable (simpler config, same threat model).

### 3. Discourse permissions

`members` group must have permissions on all closed categories (per Phase D design — closed-club model). Configure via Discourse Categories admin → each category → Security tab → grant `members` group: see + reply + create.

## Installation on production VPS

Add to `/var/discourse/containers/app.yml` under `plugins:` section:

```yaml
plugins:
  - https://github.com/bzrkv/discourse-skotovody-club-bridge.git
```

> ⚠️ Until repo `bzrkv/discourse-skotovody-club-bridge` exists on GitHub, this plugin lives at `bzrkv/skotovody-club` repo (path: `discourse/plugins/sktvd-club-bridge`). To install pre-repo-split, either:
> - Push this directory to a new GitHub repo and reference that URL, OR
> - SCP this directory to `/var/discourse/plugins/sktvd-club-bridge/` and add to app.yml as a local path

Then rebuild Discourse container:

```bash
cd /var/discourse
./launcher rebuild app
```

This will pull the plugin during rebuild. Rebuild takes ~10-15 minutes.

## Enabling the WP-side webhook

After installing this plugin and verifying it responds, add to `wp-config.php` on skotovody.com:

```php
define('SKT_CLUB_WEBHOOK_ENABLED', true);
```

This activates the emitter in sktvd-auth (which is dormant by default to avoid 404 noise before this plugin is ready).

## Testing

After install and `members` group setup, test from WP-side:

```php
// In WP admin → Tools → Site Health → manually trigger a subscription status change
// OR
// curl -X POST https://club.skotovody.com/sktvd-club/subscription-sync \
//   -H "Content-Type: application/json" \
//   -H "X-Sktvd-Signature: $(echo -n '<body>' | openssl dgst -sha256 -hmac '<secret>' | awk '{print $2}')" \
//   -d '{"event":"subscription.status_changed","external_id":"1","is_club_member":true,"old_status":"trial","new_status":"active","subscription_id":"100","tier":"real","application_status":"approved","emitted_at":"2026-05-19T10:00:00Z"}'
```

Check Discourse logs (`/var/discourse/shared/standalone/log/rails/production.log`) for entries with `[sktvd-club-bridge]` prefix.

## Audit log

Every webhook handling creates a `UserHistory` entry with `custom_type: sktvd_club_bridge`. Visible in Admin → Logs (custom type filter) and via Rails console:

```ruby
UserHistory.where(custom_type: "sktvd_club_bridge").order(created_at: :desc).limit(10)
```

## Failure modes

| Scenario | Behavior |
|---|---|
| Signature invalid | 401 returned, no state change, logged at WARN |
| `external_id` doesn't map to any Discourse user yet | 200 `deferred` returned, no state change — user gets correct state on next SSO login (Hook #2 fallback) |
| `members` group doesn't exist | 500 returned, no state change, logged at ERROR — admin must create group |
| User already in target state | 200 `already_in_sync` (no-op, idempotent) |
| Unexpected exception | 500 returned, logged at ERROR with backtrace |

## Future work (Phase 2+)

- Separate dedicated Site Setting `sktvd_club_webhook_secret` (independence from SSO secret)
- Webhook retry queue on WP side for failed deliveries (Phase 1 relies on SSO fallback)
- Multiple groups (currently only `members`; eventually `verified-farm`, `verified-expert`, etc. may also be webhook-managed)
- Telegram closed-group access via fan-out — extend payload to include `tg_user_id` so a TG bot can also be subscribed to the webhook (Phase 2 per spec)
