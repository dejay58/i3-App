# Personal beta diagnostic receiver

Deployed at `https://ki.dronepix.at/BMWCockpit/diagnostics/ingest.php`.

- POST only; capability in `X-Diagnostic-Key`. No read API.
- `private/config.php` must return `['token_sha256' => '<SHA256 of capability>']`. Never commit the actual value or plaintext capability.
- `private/.htaccess` must contain `Require all denied`; verify HTTP 403 for an actual file inside private before enabling uploads.
- Parent `.htaccess`: `Options -Indexes`.
- Private directory holds packets named by UUID, idempotent retries, a global rate/storage counter and writer lock.
- Authenticated schema-only payloads, <=128 KiB, <=200 typed events; no free-form runtime messages, coordinates, VIN, odometer, trip names or BMW credentials.
- 10 new packets/minute global; total admitted content capped at 500 MiB. Storage limit is reported as HTTP 507; nothing is auto-deleted.
- Response `X-Receipt-ID` must match the request packet UUID before the client removes its local pending payload.
- Write-only app capability is supplied via GitHub Actions secret `DIAGNOSTIC_UPLOAD_KEY`, not via source control. As with any app-embedded capability, extraction is possible: never use FTP/admin/BMW credentials for it. Rotate it if needed.
- These are diagnostic uploads, NOT the BMW polling/push backend. No cron or APNs worker is deployed by this component.

Private diagnostic files are protected against HTTP access, not claimed to be encrypted at rest. Access remains possible through the authorized FTPS account. There is no automatic erasure; the owner can disable collection in the app.

The deployed receiver was tested over HTTPS with synthetic events for auth, schema, idempotency, receipt and private-file access controls. Real device/background behavior still requires the new native build and device testing.
