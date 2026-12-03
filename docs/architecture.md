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
