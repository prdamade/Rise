# Wake

A free, ad-free iPhone alarm and sleep app in development. Requires iOS 17 or later. The working name is pending clearance.

[Support](SUPPORT.md) · [Privacy policy](PRIVACY.md) · [Consumer Health Data Privacy Policy](HEALTH-PRIVACY.md)

## Features

- Alarms with optional missions, snoozing, schedule reminders and an earlier alert based on a timer. AlarmKit on supported devices, local notifications as a fallback.
- Fifteen synthesized sleep sounds with live mixing, a shared sleep timer and an optional Night Train horn.
- Photo backgrounds and time-aware scenery, achievements, sleep logs and an animated Year in Review.
- Optional Apple Health sleep import and manual saves. Weather by [Open-Meteo](https://open-meteo.com/), adapted under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Review [service terms](https://open-meteo.com/en/terms) before distribution.

Use a backup alarm for important events and open Wake regularly to refresh future alarms. Sleep times are personal estimates. Wake does not detect sleep stages or provide medical advice.

## Build

Install Xcode 26 or later and XcodeGen on macOS. Run `xcodegen generate` and open `Rise.xcodeproj`. The project name and bundle identifier remain unchanged for existing installations. For device builds select a signing team and a provisioning profile with HealthKit access. The GitHub Actions workflow runs tests, renders previews and produces an unsigned `Wake.ipa` for testing. Signing and device verification are separate steps.

The Harbor Call alarm can be regenerated with `node Tools/harbor-call.cjs`. Its legacy file name preserves previous alarm selections.
