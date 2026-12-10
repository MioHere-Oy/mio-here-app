# Connection identifiers and channel-state repair

## Identity display

The scan list no longer presents the operating system's BLE remote identifier as
a node number. It shows the advertised device name and an instruction to connect
for identification. No stable node identifier is added to advertisements. The BLE
remote identifier remains unchanged internally for connection and saved-radio use.

After the existing pairing and protected GATT flow returns the radio public key,
the connected device label uses the same SHA256(public key) first-eight-byte node
identity as channel messages. Its display retains the existing first-four/last-four
hex abbreviation. Avatar initials retain the existing first four characters.
Full node identities and public keys remain available in node details. None of
these display abbreviations is used for matching a peer, verifying a key, routing
private messages, or applying ignore records.

Different Tag channels still use the existing global node identity. Per-Tag
pseudonyms were discussed but explicitly deferred. This patch does not introduce
per-channel keys, a new identity algorithm, or a new wire format.

## Dynamic sending state

The old conversation captured a nullable send callback when opened. Opening while
offline/not ready could leave the page read-only after recovery. The callback now
remains available, while every render and submit checks current connection,
business readiness and channel listening state. Changes to verified issuance
status notify the application. Connection and listening changes also refresh it.

Unavailable sending explains the actual known cause: disconnected radio,
unsupported firmware, pending authorization check, authorization requiring
recovery, required phone time, or a channel not currently being listened to.
Listening and phone-time synchronization have explicit actions. Synchronization
uses the existing phone-authoritative command and rereads issuance state; it does
not extend authorization validity or replace keys. Drafts survive state changes.

The model refuses Tag sending when a readiness-reporting radio is not ready,
before creating the outgoing identity packet. The existing Companion send guard
and firmware authorization/time checks remain in force. Enabling an editor does
not grant sending permission. Public interest advertising and notification choices
are independent from permission to send in an authorized listened-to channel.

## Security review and validation

- Firmware, BLE security permissions, signing trust, device/network seeds, private
  message addressing, packet encoding and recovery cryptography are unchanged.
- No additional identity material is disclosed before connection. A four-character
  code is not promoted to an identity-verification mechanism.
- Targeted widget tests cover offline entry followed by connection/listening,
  authorization loss and recovery without reopening, disconnected state, time
  synchronization, unsent draft retention and model-level refusal before send.
- The complete App test suite passed213tests with4conditional skips. Subsequent
  display-preservation checks passed the targeted26test suite. Static analysis
  completed with no issues.
- Existing firmware security-core tests passed signed installation, UID binding,
  rollback/replay/interrupted-write protection, authenticated private Tag transport
  and independent recovery cryptography checks. No physical device was flashed.

These are bounded regression results, not a claim of formal verification or a new
cross-device hardware certification. Real device and store publication status is
recorded separately from source-level validation.
