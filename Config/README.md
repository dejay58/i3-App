# Signed automatic UI configuration

Starting with native app 1.3.11, the app checks
`https://ki.dronepix.at/BMWCockpit/config/app-config.signed.json`
on activation and every five minutes while active. Compatible higher revisions
apply automatically by default; the owner can disable automatic application.
Failed/offline/invalid-signature downloads leave the last verified configuration intact.

Only prepared options are supported: accent color, default design (does not
replace a user-selected design), short labels, quota/last-fetch/charging
explanation/charging end/charging power visibility and compact trip metadata.
No remote Swift, JavaScript, changed calculations, BMW descriptors, endpoints,
authentication changes, timers or executable layouts.

`app-config.json` is the editable payload; `app-config.signed.json` is an
Ed25519-signed envelope. The app ships only the public verification key. The
private signing key and the publishing script are outside this repository in
the confidential project workspace and encrypted project-state backups.
Editing/uploading unsigned JSON alone does NOT update the app.

For later display updates: edit only supported parameters, increase revision,
validate the schema, then run the external `publish_ota_config.py` script.
It preserves old signed revisions and uploads the new pointer via FTPS. A
rollback is a newer revision with restored older parameters, not a decreasing
revision. No native build is required for such compatible parameter changes.
New native capabilities still require TestFlight/App Store delivery.

Older binaries do not acquire this mechanism remotely; install 1.3.11 once.
