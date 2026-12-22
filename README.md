<p align="center">
  <img src="assets/brand/locus_mark_white.svg#gh-dark-mode-only" width="84" alt="">
  <img src="assets/brand/locus_mark_black.svg#gh-light-mode-only" width="84" alt="">
</p>

<h1 align="center">Locus</h1>

<p align="center">
  <b>Your health data, scored on your phone. Nothing in the cloud.</b><br>
  Local only · free · open source. No account, no subscription, no server.
</p>

<p align="center">
  <a href="https://github.com/pwpp08/Locus/releases/latest"><img alt="Download for Android" src="https://img.shields.io/badge/Download-Android_APK-ffffff?style=for-the-badge&labelColor=0b0d0f"></a>
  <a href="guides/IOS_SIDELOAD.md"><img alt="Install on an iPhone" src="https://img.shields.io/badge/Install-iPhone_IPA-ffffff?style=for-the-badge&labelColor=0b0d0f"></a>
  <a href="https://pwpp08.github.io/Locus/"><img alt="Website" src="https://img.shields.io/badge/Website-pwpp08.github.io%2FLocus-ffffff?style=for-the-badge&labelColor=0b0d0f"></a>
</p>

<p align="center">
  <a href="https://github.com/pwpp08/Locus/actions/workflows/test.yml"><img alt="Tests" src="https://github.com/pwpp08/Locus/actions/workflows/test.yml/badge.svg"></a>
  <a href="LICENSE"><img alt="License: AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-blue"></a>
  <a href="https://github.com/pwpp08/Locus/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/pwpp08/Locus"></a>
</p>

<p align="center">
  <img src="site/screens/today.png" width="24%" alt="Home: the Sleep, Recovery and Strain dials">
  <img src="site/screens/sleep.png" width="24%" alt="Sleep: performance, stages and need">
  <img src="site/screens/recovery.png" width="24%" alt="Recovery: HRV, resting heart rate and breathing">
  <img src="site/screens/workout.png" width="24%" alt="Live workout: strain, heart rate and zones">
</p>

Locus talks to your band over Bluetooth, decodes its raw data on the phone and
works out recovery, sleep and strain right there. There is no Locus cloud: the
data goes into a local database you can export, back up or erase, and the app
works in airplane mode.

## Highlights

- **Local only.** No account, no server, works offline. The optional AI coach
  talks straight from the phone to the provider you pick, with your own key.
- **Raw data, decoded on the phone.** The band's second-by-second records
  become heart rate, HRV, sleep stages and motion on the device.
- **Scored against you.** Strain uses your own quiet waking heart rate and
  Recovery your recent baseline, not population constants.
- **Honest numbers.** A night where the beat detector over-counted is refused
  rather than scored.
- **Several devices, one timeline.** Set the order per sleep, workouts and the
  day; each minute comes from the first device that recorded it, never an
  average.
- **Tested.** Over 7,000 automated tests run on every change.

## What it does

- **Recovery, sleep and strain** every day, scored against your own baselines
  rather than population averages, with the reasons behind each number.
- **Sleep** staging, sleep need and debt, latency, consistency and a sleep
  planner that tells you when to go to bed for tomorrow's wake time.
- **Smart alarm** on the band: a silent buzz at a set time, or once you have
  slept what you need.
- **Health**: live heart rate, Locus Age and your pace of aging, an overnight
  health monitor (respiratory rate, resting heart rate, HRV, skin temperature,
  and SpO2 on wearables that measure it), a stress monitor and a journal that
  finds what actually moves your numbers.
- **Energy reserve** through the day, charged by rest and drained by stress
  and effort.
- **Activity**: auto-detected workouts, live tracking with GPS routes, a
  strength trainer, heart-rate zones and VO2max.
- **AI coach** with your own API key: it reads your data on the phone and
  answers with your numbers, plans workouts and logs things for you.
- **Community** (opt-in): teams and a leaderboard.
- **Your data, elsewhere**: writes to Apple Health and Health Connect, exports
  the whole database, and keeps scheduled local backups.

The full list is in [docs/FEATURES.md](docs/FEATURES.md).

## Devices

| Device | Support |
|:--|:--|
| WHOOP 4.0, 5.0, MG | Full: every score is computed from these |
| Bluetooth heart-rate straps | Workouts |
| Oura, Garmin, Coros, Ultrahuman, Colmi, Mi Band | Experimental: pair and store their data; scores from them are switched on once checked on real hardware |
| Galaxy Watch, Pixel Watch, Fitbit, Garmin, Oura and others | Through Health Connect: several at once, in an order you set per sleep, workouts and the day |

The phone's own step counter fills in steps on bands without one.

## Getting started

Download the APK from the latest
[release](https://github.com/pwpp08/Locus/releases), or build from source with
[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md). The
[website](https://pwpp08.github.io/Locus/) answers the common questions.

A band talks to one app at a time, so close its own app's connection before
pairing it with Locus.

## Guides

- [Development: build and run from source](docs/DEVELOPMENT.md)
- [Features](docs/FEATURES.md)
- [Install on an iPhone](guides/IOS_SIDELOAD.md)
- [Build for iPhone yourself](guides/IOS_INSTALLATION.md)
- [iPhone Shortcuts](guides/IOS_SHORTCUTS.md)
- [Apple Watch](guides/WATCH_SETUP.md)
- [AI coach](guides/AI_COACH.md)
- [Tasker integration](guides/TASKER_INTEGRATION.md)
- [Buzz meanings](guides/BUZZ_MEANINGS.md)
- [Writing a device adapter](docs/ADAPTERS.md)

## Contributing

Bug reports from real devices are the most useful thing you can send. Pull
requests are welcome: read [CONTRIBUTING.md](CONTRIBUTING.md) first. Security
issues go through [SECURITY.md](SECURITY.md).

## Privacy

Everything stays on your phone unless you opt in. Details in
[PRIVACY.md](PRIVACY.md).

## Disclaimer

Locus is made by one developer, with no company behind it. It is independent
and not affiliated with or endorsed by WHOOP, Oura, Garmin, Samsung, Google or
any other company. Product names are trademarks of their owners and are used
only to describe compatibility. This repository contains no WHOOP source code,
firmware or assets. Locus is not a medical device; its numbers are estimates.

If you represent a company and have a concern, please
[open an issue](https://github.com/pwpp08/Locus/issues/new) and it will be
looked at and changed or taken down.

## License

AGPL-3.0. See [LICENSE](LICENSE).
