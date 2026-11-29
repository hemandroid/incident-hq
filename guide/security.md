# Security

- **What is captured.** The stack trace, device and OS details, recent log lines, the app version and commit, and optionally a screenshot. Nothing is sent until a crash or a manual report happens.
- **On the device.** Incidents wait in an on-device queue until they upload, and are removed once the server accepts them. The Android library always encrypts the queue with a key from the Android Keystore. The Flutter SDK encrypts it once the data key is available; if the key cannot be read, incidents are stored unencrypted and the SDK logs a warning. The Apple package always encrypts the queue with a key kept in the Keychain; without the Keychain, it does not start.
- **Screenshots** are masked before they leave the device.
- **App token.** It identifies your app to your server. It ships inside the app, so it is a per-app ingest token, not an admin secret: it cannot read tickets or settings. The rate limit and size cap on the server are the real protection. Rotate it by changing `INGEST_APP_TOKEN` and releasing the app.
- **Your server, your keys.** You host the server. Your Jira, Slack and AI keys live in its `.env` (mode 600, git-ignored) and nowhere else.
- **Server details.** The server ships as a compiled engine, in a container image or a downloaded binary, and runs on your infrastructure. For what that protects and what it does not, see [SECURITY.md](../SECURITY.md#how-the-server-engine-is-delivered).
