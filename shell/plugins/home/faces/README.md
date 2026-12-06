# Home screen faces

The pages the home screen shows on a phone-sized screen, faces from the [widget store](https://github.com/SimonSchubert/omarchy-widgets) (MIT), copied as published:

- `manga/face.owl` (page 1, "manga") and `manga/page-2.owl` (page 2, "boulevard"): `faces/simonschubert/manga` at 0587ef18.

The runtime that draws them, `../owl/`, is the store's `runtimes/quickshell` at the same commit, with these changes:

- `OwlShader.js`, `OwlShaderCompiler.qml` and `OwlShaderNode.qml` are new: a Shader's AGSL is translated to GLSL and compiled with Qt's `qsb` (qt6-shadertools), so Shaders draw instead of their `fallback`. Shaders that sample an image or take array uniforms still draw their fallback.
- `OwlHost.qml` has the compiler (`shaders`) and a `notifications` property that `android.notifications` reads (`OwlSource.qml`).
- `OwlNode.qml` sizes a line of spans by its largest span, as Android does: a clock spanned into a smaller Text sat on a line too short for it.
- `OwlHost.qml`'s `cannedAnswer(method, url)` can answer a request in place of the server, which `OwlWidget.qml` asks before it sends one. The home screen answers from `~/.config/omarchy/home/canned.json`, for showing the faces on a phone with no network.
