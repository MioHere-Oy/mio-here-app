# Demo mode

Open **Settings → Demo mode**. No account, password, payment or external radio is required for the simulation. Entering disconnects the real radio first. The persistent banner identifies simulated messages and delivery, and **Exit demo** remains visible on nested pages.

The demo has an in-memory store, a simulated T9 and a fictitious peer on `hiking` and `coffee`. Send a channel message to receive a clearly labelled simulated reply. Open the channel's node list or the peer avatar to inspect the demo node, add local memo tags, ignore it, or start a private conversation. Private delivery acknowledgements and replies are simulated. Changing the emoji avatar, channel preferences and local ignores affects only that demo session. The bundled Helsinki map and offline POI search remain available.

Exiting discards the demo session. Starting another demo creates fresh sample data. Real conversations, subscriptions, saved radios and recovery credentials use the normal store and are not replaced by demo data. The demo does not use Bluetooth, LoRa, production content reports, recovery credentials, firmware journals or system message notifications. It does not fetch the online institution directory or create an institution endorsement.

Firmware installation requires an actual compatible radio; the demo explains that limitation instead of installing an image. Real Bluetooth pairing, radio transmission, radio acknowledgement reliability and OTA must be verified with hardware. A simulation is not evidence that those operations succeeded. App-store review notes must disclose these limits rather than state that simulated delivery validates radio delivery.

Tests exercise simulated channel/private receive paths, acknowledgements, fresh-session isolation, the persistent banner, nested navigation, exit and absence of native service calls during the UI flow.
