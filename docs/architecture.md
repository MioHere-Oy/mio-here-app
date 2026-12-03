# Architecture

`MioHere` application state owns interests, local channels/history, institution
trust/following, approximate areas and ignored nodes. `Companion` adapts the
secured BLE interface; business state does not use an internet message relay.

Protocol parsers validate bounded lengths, UTF-8, signatures and metadata before
publishing state. BLE commands are serialized and tied to a connection generation
so responses from an earlier radio cannot complete a later session's request.

The four primary pages are Device, Tags, Feeds and Settings. Tags combines local
interests, channel previews and unread state. Opening a channel starts listening
when appropriate; it does not implicitly advertise interests. Counts represent
distinct recently heard peers on this phone, excluding self/ignored nodes.

Settings are local unless explicitly saved through a typed radio command.
Advanced mode controls visibility, not a silent reset of device preferences.
Persisted radio settings are independently read back after a successful save.

The Android native layer owns TMAP random-access reading/search, the receiver
foreground service and secure credential storage. Recovery export uses a separate
password-encrypted file; ordinary phone history is not part of that format.

The bundled map is a public OSM-derived sample. Native POI rendering/search and
the smoothed aggregate heat overlay share it; personal exact coordinates are not
sent by the heat contribution path. iOS native parity is not claimed.

Content reports use an explicit immutable selection with a random request ID.
Only a selected message, its phone receipt time, sender Node ID and reason are
submitted after a separate preview and confirmation. Retries reuse that selection;
there is no automatic offline reporting queue. Local ignore controls live in node
details and remain independent of internet reporting. Report actions are hidden
unless a service URL is configured. Submission requires valid service policy
metadata; unconfigured or unavailable services cannot produce a success receipt.
This client plumbing does not establish a deployed moderation operation.

App 0.16.0 uses the fixed emoji avatar catalog with firmware 0.11.0. Local node
identity kind 6 carries a little-endian uint16 avatar ID after the 32-byte key;
the tag count follows it. Firmware encrypts this ID with the key and opaque Tag
tokens. The catalog includes 1,849 emoji plus the default entry, with English
and Finnish search data and append-only IDs. Older firmware remains connectable
for OTA, but the App does not emit the new identity record to it.

Node details read the radio's learned outbound contact path. The encoded path
byte separates hash width from relay count; unknown is not reported as zero.
Cached observations are scoped to the local radio key and time checked. They
do not claim the route taken by every received packet or a physical distance.

The Feeds page automatically fetches the configured institution directory on its
first visit and offers refresh. A validated cache is bound to the exact source
URL. Network failure retains available cached results and local subscriptions.
The top add menu handles explicit local imports; it does not expose server URLs
as a normal user task. Nearby wording describes the radio use case, not a GPS
filter applied to the server directory.

Avatar changes refresh node identity for channels where the user has already
participated, including private conversations sourced from a Tag. This also
runs on reconnect. Merely listening to a channel does not initiate an avatar
announcement. Node details and private bubbles render the received peer ID,
independently of the local avatar selection.

Incoming alert events have a conversation target and reach local Android/iOS
notification APIs even while the UI is backgrounded. The Android message
channel is separate from the low-priority connected-device service channel.
Message sounds, vibration and banners remain subject to notification permission,
channel settings and system silent/Do Not Disturb policy. These are local
notifications, not an internet message-push service or an offline inbox.
