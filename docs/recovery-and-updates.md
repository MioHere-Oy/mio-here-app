# Device updates and recovery

The configured HTTPS catalog supplies board-labelled application ZIPs. Metadata,
hash, image structure, application bounds and version are checked before transfer.
The App reconnects to the expected identity and confirms the version afterward.
Hashes are integrity checks, not publisher signatures. No bootloader or SoftDevice
payload is accepted by the normal App flow.

A pending update record survives App restart. Stopping/cancelling must wait for
the native operation's terminal result; an error is not reported as success.
USB recovery is available for supported board/layout artifacts, including cases
where an interrupted BLE update cannot resume wirelessly.

Device issuance is stored outside the normal application range. Official
application updates preserve it. When another firmware erased it, the App can
use its previously device-authorized credential and the configured service to
restore original authorization without creating a new identity.

Settings → Device recovery credentials supports encrypted export/import and
revocation workflows. Keep exports and their passwords private. The file moves
the recovery credential, not chat history; the App does not restore historical
phone data from the server. The local test service is not a production service.
