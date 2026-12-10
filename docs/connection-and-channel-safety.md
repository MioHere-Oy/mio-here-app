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


## Physical Xiaomi validation, 2026-12-10

The normal App entry point was run on the physical Xiaomi M2102K1C, using the
real Companion BLE implementation and existing local storage, with demo mode
false. App 0.16.7 (39) retained the existing user data.

The physical-radio sequence passed: enter an existing Tag channel while offline,
restore the saved BLE connection without reopening that route, preserve the
unsent draft, refuse submission after stopping channel listening, resume through
the normal listening action, and submit the draft successfully to the radio.
The test waits for the real computed send permission after listening resumes;
calling an asynchronous action does not itself prove it has completed.

The connected radio initially ran 0.11.0 and rejected the channel send with
unsupported-command response 1. The normal App downloaded the official update
and completed BLE OTA to 0.11.1. The subsequent complete sequence passed.
The public-key-derived node identity remained unchanged, authorization was ready,
and the phone-clock readiness check passed. No authorization overrides, key
replacement, data clearing or radio-parameter changes were used.

These results confirm real App-to-radio submission. Reception by a second radio
has not yet been confirmed in this run. The second radio was last observed on
0.10.1, and its Windows BLE connection attempt failed; its update and independent
reception are separate acceptance steps.


The second T9 was subsequently updated from 0.10.1 to the approved 0.11.1
application over USB DFU. Readback confirmed the same device identifier and
network schedule record, with phone-time synchronization required after reboot.
The owner then reported successful bidirectional messaging with the S26 Ultra.
This is owner-reported peer acceptance, separate from the automated Xiaomi trace.
