# Inkrail for iPad

The iPadOS 17+ app uses the original Inkrail writing desk, library, stationery, ink renderer, sound recordings, and letter exporters. It works offline. The optional update check looks up the upstream Inkrail release. It does not update the installed iPad app.

<p align="center">
  <img src="../screenshots/inkrail-ipad-writing.png" width="64%" alt="Writing on the second page of a sealed letter with the landscape keyboard open" />
  <img src="../screenshots/inkrail-ipad-studio.png" width="30%" alt="Paper roll and margin settings in portrait orientation" />
</p>

## Write

Tap the paper to type. The undo and redo arrows at the top follow edits across pages. The keyboard button hides the onscreen keyboard. Tap the capsule to turn the lamp on or off. In a narrow window, swipe the row of tools at the bottom of the paper to see more controls.

The tray opens the letter box. Use **Import** for text or Markdown. Touch and hold a letter to rename it. Choose the clock for version history. Tap the photo button to add prints from Photos or Files. Use the seal and export buttons to send a finished letter. The [writing guide](../docs/WRITING.md) describes the formats and keyboard shortcuts. Monaco uses Inkrail’s Menlo fallback on devices without Monaco.

## Keep your writing

The default library is in **Files → On My iPad → Inkrail → Inkrail**. It is separate from the Mac library. Use **Make it yours → Storage** to copy the whole library to an empty folder and switch future saves there. Keep a separate backup, including the Photos and History folders. Avoid editing one library on multiple devices at the same time.

To move an individual draft from the Mac, export it as Markdown and import it from Files on the iPad. This keeps page breaks, formatting, prints, captions and the seal. Private library titles and prior versions stay in the original library.

## Install or renew a development build

For a simulator, open **Inkrail.xcodeproj** and choose an iPad destination. For your own iPad, select your team in Xcode. If the default bundle ID is unavailable, create a file named `Signing.local.xcconfig` next to `Signing.xcconfig` with a unique `PRODUCT_BUNDLE_IDENTIFIER` and your `DEVELOPMENT_TEAM`. Git ignores this file. Use the same team and bundle ID on each build so your library stays available.

Keep the app installed. Deleting it can remove the local library. With Xcode set up for the same Apple development account, connect and unlock the paired iPad. Close Inkrail after it reports that the letter is saved. Double-click **Install.command** on the Mac to rebuild, sign and install in place. The command prints the installed profile’s expiration date. If more than one iPad or signing team is available, use Xcode or pass the intended identifiers through the INKRAIL_IPAD_UDID and DEVELOPMENT_TEAM environment variables.

Alternatively, open **Inkrail.xcodeproj** in Xcode, select the Inkrail target, choose your team in Signing & Capabilities and run on your iPad. On the first launch, iPadOS may ask you to [trust your developer certificate](https://developer.apple.com/documentation/swiftui/food-truck-building-a-swiftui-multiplatform-app) in **Settings → General → VPN & Device Management**. Select only your own account.

[Personal Team profiles last seven days](https://developer.apple.com/help/account/basics/about-your-developer-account). Xcode can reuse a cached profile, so check the expiration date printed after installation.

## Development

The checked-in project requires no package downloads. Use the Inkrail scheme and an iPad simulator. Run **Product → Test** to exercise the editor, library, assets, exports, touch controls and rotation. UI tests use disposable simulator libraries. Run `swift test` from the repository root for the shared core tests. When adding files or changing targets, update `project.yml` and regenerate with `xcodegen generate --spec iPad/project.yml` from the root.
