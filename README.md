# Nearby Actions

A macOS 14+ menu-bar prototype for running Apple Shortcuts when a selected Bluetooth Low Energy device moves away or returns. It is an independent, best-effort recreation; it is not affiliated with Proximity Shortcuts.

## Build and run

Install Xcode and its command-line tools, then run:

```sh
sh scripts/build-app.sh
open "build/Nearby Actions.app"
```

Click the radio-wave icon in the menu bar and allow Bluetooth access. Select a named device, adjust the threshold and delay, then configure existing Shortcuts by their exact names under Settings. The play button tests a shortcut immediately. Run `swift test` to run the core tests.

If the phone is not listed by name, verify its name in iPhone Settings > General > About. CoreBluetooth may receive its advertisements without a name; unnamed devices are hidden and may not appear in the list. Keep actions disabled while checking the graph, then test with harmless notification shortcuts before configuring any consequential automation. Check behavior with the phone locked, after walking away and returning, and after the Mac sleeps.

For a return action, the selected device must first be detected as away, then its filtered signal must stay above the threshold plus the return offset for the action delay. The app cancels a pending transition after 10 seconds without an advertisement, so an intermittently advertising phone may not meet that requirement. Check the graph, threshold and offset, and enable the back shortcut with its exact name. A return during the shortcut cooldown waits until the cooldown expires, provided the phone is still detected nearby. Schedules and the locked-screen guard can also prevent the shortcut from running.

Settings and profiles are stored locally. The build is ad-hoc signed for local use, not notarized or prepared for App Store distribution. Login-item behavior and macOS permission prompts should be checked on your own machine.

When the popover is closed and no device is selected, scanning stops. With a device selected, Bluetooth scanning continues in the background so presence changes can be detected. Device-list updates are batched and the selected signal is sampled at most once per second. Actual battery use depends on Bluetooth hardware, radio conditions and the selected device; it has not been measured over a full battery cycle.

## Energy and Bluetooth

- Discovery without a selection uses CoreBluetooth's duplicate filtering; a device's displayed signal may remain unchanged during that session. Close and reopen the popover to refresh the list. With a selection, duplicate advertisements are enabled because repeated RSSI measurements are needed for proximity detection. This can increase energy use.
- Apple recommends [stopping unnecessary scans and avoiding duplicate discoveries](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/EnergyGuide-iOS/BluetoothBestPractices.html). The app stops the scan and its timer when there is no selection and the popover is closed, and stops scanning during sleep. The cited guide is archived iOS guidance; the relevant CoreBluetooth APIs also exist on macOS.
- [Filtering by service UUID](https://developer.apple.com/documentation/corebluetooth/cbcentralmanager/scanforperipherals(withservices:options:)) only finds devices advertising the chosen service. The selected iPhone has not been verified to advertise a stable suitable service, so the app does not apply such a filter.
- [Reading RSSI from a peripheral](https://developer.apple.com/documentation/corebluetooth/cbperipheral/readrssi()) requires a connection. Connecting to arbitrary devices may fail or change their behavior, and has not been tested with the selected iPhone.
- To assess actual energy impact, compare Activity Monitor's Energy Impact and Idle Wake Ups for the app over a longer period with the same device and conditions. Apple's [Mac energy guide](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/MonitoringEnergyUsage.html) also describes Instruments and Time Profiler. CPU percentage alone does not measure Bluetooth radio or whole-system energy.

## Limitations

- BLE scanning depends on advertising behavior. An iPhone, Apple Watch, or other device may not advertise a name or stable identifier, may advertise intermittently, or may not be discoverable at all. Devices without a name are hidden from the list. No background companion app is installed.
- RSSI is not a reliable measure of distance. Filtering, thresholds, signal-loss handling and timing are approximations and need real-device calibration. Do not rely on this app as a security boundary.
- The app does not unlock your Mac, store passwords, or include the separate unlock helper.
- Shortcut execution, screen-lock detection, sleep/wake recovery, launch at login, the interface, and real-device behavior have not yet been validated end to end. The current session did not expose the lock-state key used by the app, so enabling the locked-screen guard can suppress actions even when the Mac is unlocked; it fails closed when lock state is unknown.
- Profile renaming and descriptions are not yet implemented. This prototype is not feature-complete or an exact replica.