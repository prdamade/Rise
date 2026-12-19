# Rise

A free iOS alarm clock with wake-up missions. No ads, subscriptions, accounts or tracking.

## Features

- **Alarms:** unlimited, repeat days, one-time, labels, skip next, duplicate, vacation mode
- **Real alarms on iOS 26+** (AlarmKit): rings in Silent mode and through Focus, even when the app is closed. Older iOS falls back to time-sensitive notifications that repeat every 30 s for 3 minutes.
- **9 missions**, chainable up to 5: Math, Shake, Typing, Memory, Steps, Squats, Puzzle, Barcode/QR, Photo
- **Anti-cheat:** if you leave the app mid-mission, the alarm rings again about 2.5 minutes later
- **Escape hatch:** a broken camera or sensor mission can be swapped for 5 hard math problems after 2 minutes
- **19 built-in sounds including Air Raid** (all synthesized, original) + import your own, previews, favorites, gradual volume, vibration
- **Snooze:** length and limit per alarm
- **Smart wake-up:** rings gently at an *estimated* end of a 90-minute sleep cycle in your window
- **Sleep:** tracking, schedule, goal, bedtime + wind-down reminders, weekly/monthly reports, consistency score, history, Apple Health import/export
- **15 sleep sounds** play offline with a fade-out timer. Choose White Noise, Pink Noise, Brown Noise, Rain, Ocean, Creek, Wind, Thunder, Crickets, Fan, Fireplace, Night Train, Chimes, Soft Keys or Drift. Tap the selected sound to stop it.
- **Stats:** streaks, success rate, average wake time, weekly/monthly consistency, mission times, charts, 12 achievements, alarm history
- **Rise Wrapped** in Stats shows wake-ups, sleep, snoozed alarms, snooze taps, sleep sound playback, and first-time badge unlocks. Swipe through animated stories or revisit previous years. The artwork and counters respect Reduce Motion. January highlights last year when available. Share a summary image without names or alarm labels.
- **Sleep sound history** starts with this update. Rise saves listening time on device every 30 seconds during playback and when it stops. JSON backups include listening history and older backups still work.
- **Wallpapers** in Settings → Appearance → Background include a Lighthouse and Mountains that change with local time, four fixed landscapes, an automatic rotation and a plain background. Preview dawn, noon, dusk or night without changing the clock. Adjust the wallpaper intensity or choose a photo, drag to frame and zoom to fit. Rise stores a resized copy on this device and leaves the original in Photos.
- **Settings:** light/dark/system, 6 accent themes, greetings by name, daily quotes, free weather (Open-Meteo), haptics, accessibility, JSON backup/restore

## Build (no Mac needed)

GitHub Actions builds an unsigned `Rise.ipa` on every push to `main`:

1. Open the repo's **Actions** tab, then the latest **Build unsigned IPA** run.
2. Download the **Rise-ipa** artifact and unzip it to get `Rise.ipa`.
3. Install it with [Sideloadly](https://sideloadly.io) on Windows: plug in the iPhone, drop in the IPA, sign in with your Apple ID.
4. On the iPhone, trust your Apple ID under Settings › General › VPN & Device Management. On iOS 16+, turn on Developer Mode.

A free Apple ID signature expires after **7 days**. Re-sideload to renew it. Your data stays.

## Limits

- **Free Apple ID builds:** Apple Health may be refused, because free provisioning doesn't grant every entitlement. Everything else works.
- **Notification fallback (before iOS 26):** alarms can't override Silent mode. Each alert plays at most 30 seconds.
- **Not yet built:** Home/Lock Screen widgets, calendar-based alarms and alarm profiles. These need an extension target and a paid developer account for App Groups.

## Local development (on a Mac)

```sh
brew install xcodegen
xcodegen generate
open Rise.xcodeproj
```
