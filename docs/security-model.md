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

Android resident reception uses a live BLE lease. Loss of that lease stops
business delivery and clears pending business traffic; Mesh forwarding is separate.
The software does not promise delivery while the App process is absent/frozen.
