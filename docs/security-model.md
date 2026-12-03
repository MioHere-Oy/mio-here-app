# Security model

Tag channels are public interests. Validly issued compatible devices listening
to the same Tag can receive; the App does not implement private memberships.
Issuance-backed private transport protects raw Tag names on discovery, chat and
heat paths from a passive observer without the network material.

Signed device material and schedules are validated by firmware against a public
trust anchor. The source, public keys, protocol and algorithms can be public.
Issuer private keys, DeviceSeed, shared schedule seeds and seed-bearing signed
files are secrets. A signature does not encrypt a manifest.

Recovery requires a device-authorized credential, not a claimed UID alone. The
service checks a purpose/origin/receiver-bound fresh challenge, credential proof
and revocation state. Delivery is signed and sealed to the requesting device.
Credential exports use the bounded Argon2id/ChaCha20-Poly1305 profile; they contain
a recovery signing seed/proof, not the device/network seed or phone history.
Real exports remain private even though their payload is encrypted.

The nRF52840 issuance partition is not a TrustZone enclave or secure element.
Publishing verification code cannot prevent someone from changing checks in a
fork. Official identity relies on valid signatures; resistance to extracting
material from an issued device is a separate hardware/boot-chain concern.

Local ignores drop future chat before history, unread and alerts. Existing
history is hidden and returns when unignored; skipped messages cannot be recovered.
Reasons and timestamps stay local and do not report the peer to a server.

An explicit content report is separate from a local ignore. When a reporting
service is configured and supplies valid operational policy metadata, the user
can preview and confirm one selected message, its phone receipt timestamp, the
sender Node ID and a reason. Only that selection is submitted over HTTPS; other
history, Tags, memos, location and key material are not attached. The service can
observe request IP and metadata. A receipt confirms intake, not verified
authorship, a global radio ban or removal of copies held by other devices.
Uncertain submissions require an explicit same-selection retry; there is no
automatic offline reporting queue. Production service deployment and retention
are independent of the client's availability in source.

Android resident reception uses a live BLE lease. Loss of that lease stops
business delivery and clears pending business traffic; Mesh forwarding is separate.
The software does not promise delivery while the App process is absent/frozen.

Native private text uses the pinned MeshCore peer-key encryption, addressing, paths and acknowledgements. The App does not encrypt direct text with the shared Tag schedule. A location-free native signed advert introduces the radio public key for replies; its fixed product name does not contain Tags. Encrypted Tag identity records supply key-bound Node IDs to the channel UI without putting raw Tags on the air.

An ACK is radio receipt, not a human read receipt. The live-App/issuance admission check runs before generating private-text ACKs; disconnected receivers do not accumulate private messages for later retrieval. Sender timeouts are explicitly uncertain, and reconnect/restart does not turn pending sends into delivered messages. Threads are scoped to the local radio public key and remote Node ID. Private message history, source Tags, memos and ignore reasons stay on the phone. Native contacts without a known Tag have an explicit direct-contact source rather than a fabricated Tag.

Direct sending makes at most three automatic retries using native MeshCore attempt numbers. A retry resets a stale learned path through Companion command 13, then uses normal MeshCore flood/path learning. After those attempts, the UI reports uncertainty and allows an explicit retry. Valid ACK tokens from earlier attempts of the same logical message remain eligible, without creating duplicate history rows.
