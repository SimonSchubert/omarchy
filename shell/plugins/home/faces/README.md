# Home screen faces

The pages the home screen shows on a phone-sized screen, faces from the [widget store](https://github.com/SimonSchubert/omarchy-widgets) (MIT), copied as published:

- `manga/face.owl` (page 1, "manga") and `manga/page-2.owl` (page 2, "boulevard"): `faces/simonschubert/manga` at 0587ef18.

The runtime that draws them, `../owl/`, is the store's `runtimes/quickshell` at the same commit, with these changes:

- `OwlHost.qml` has a `notifications` property that `android.notifications` reads (`OwlSource.qml`).
