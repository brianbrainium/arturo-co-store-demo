# Arturo Co Provisioning Demo

This workspace now contains three pieces:

1. A static Arturo Co marketing site with a real `Create My Store` provisioning modal.
2. A PowerShell HTTP server that serves the site and implements the draft-store API.
3. A WordPress multisite network plugin scaffold for production provisioning.

## Local Run

Use the PowerShell server because the provisioning modal calls `/api/store-drafts`.

```powershell
powershell -ExecutionPolicy Bypass -File .\server\Start-ArturoCoServer.ps1
```

Then open:

```text
http://127.0.0.1:8787
```

To validate server configuration without starting the listener:

```powershell
powershell -ExecutionPolicy Bypass -File .\server\Start-ArturoCoServer.ps1 -ValidateOnly
```

## Local Behavior

- `POST /api/store-drafts` creates an idempotent draft store record.
- Demo mode simulates WordPress provisioning and redirects to `onboarding.html`.
- Generated storefronts are served locally under the same root at `/stores/{slug}/`.
- `GET /api/storefronts/{slug}` powers the generated storefront preview page.
- Central store records are saved in `data/store-drafts.json`.
- Onboarding progress and publish state are persisted through the API.

## GitHub Pages

- The marketing site can be published directly from the repository root with GitHub Pages.
- GitHub Pages runs a static demo mode:
  - `Create My Store` opens a simulated onboarding flow stored in browser local storage.
  - `onboarding.html` and `storefront.html` work without the PowerShell API.
  - Real-time provisioning still requires the local server or a real backend.

## Switching To Real WordPress Provisioning

1. Copy `server/config.example.json` to a real config file.
2. Set `DemoMode` to `false`.
3. Point `WordPressProvisioningEndpoint` at the multisite network plugin route:
   - `/wp-json/arturo-provisioning/v1/provision-draft-store`
4. Set the same shared secret in:
   - the server config
   - the WordPress network option or `ARTURO_PROVISIONING_SHARED_SECRET`
5. Install the plugin from `wordpress-plugin/arturo-provisioning-network` in the multisite network plugins directory.

## Production Integration Notes

- The PowerShell server is a dev/demo scaffold for this environment.
- In production, the provisioning API should be moved into a dedicated service runtime with:
  - persistent database storage
  - structured logging
  - request tracing
  - proper secret management
  - background retry/compensation support
- The WordPress plugin is the production-facing provisioning hook for multisite site creation, seed catalog import, privacy gating, and onboarding bootstrap.
