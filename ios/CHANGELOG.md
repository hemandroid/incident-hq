# Changelog

## Unreleased

- First release: crash capture for iOS and macOS apps, as a Swift package (`IncidentApple`) for iOS 15 and macOS 10.15 or later.
- Reports main-thread hangs with how long the main thread was blocked.
- Adds recent screens, breadcrumbs and device details to each report.
- Keeps reports in an encrypted queue on the device until your server accepts them.
