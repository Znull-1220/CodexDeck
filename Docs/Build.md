# Build and verify

Use an Apple Silicon Mac with Xcode Command Line Tools and Swift 6. The build uses Swift 5 language mode, with macOS 14 as the deployment target for the main app. Run from the project root.

```bash
bash Scripts/build.sh
bash Scripts/test.sh
python3 Tests/browser_login.py
(cd dist && shasum -a 256 -c SHA256SUMS)
```

The first build downloads the pinned [CLIProxyAPI 8.0.53 release](https://github.com/router-for-me/CLIProxyAPI/releases/tag/v8.0.53), checks the archive SHA-256 and compares its [license](../ThirdParty/CLIProxyAPI-LICENSE.txt). The resulting application lives in `.build/CodexDeck.app`. The ZIP and checksum go to `dist/`. Build products are ignored by Git. A distribution build can use a configured signing identity through SIGN_IDENTITY. Notarization is a separate step.

Run tests on macOS 15 or later. They create temporary accounts and start isolated loopback servers with synthetic credentials, never sending a model prompt. The last test checks that the bundled helper creates a browser authorization URL without opening a browser or completing a login. It requires an available OAuth callback port. Screenshots in Docs use fictitious accounts. Test renders under .build can contain local installation paths and should stay private.

## SDK compatibility

If Swift reports an incompatible SDK and you have Command Line Tools installed, try its bundled SDK for this build only. This leaves your system settings unchanged.

```bash
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk bash Scripts/build.sh
open .build/CodexDeck.app
```
