# Locus on an iPhone, without the App Store

Every [release](https://github.com/pwpp08/Locus/releases/tag/latest) has a file
ending in `.ipa` beside the Android APK. It is free. Apple does not let an iPhone
install it by itself, so a small tool does it for you. You need iOS 15 or newer
(home-screen widgets and the live workout in the Dynamic Island need iOS 17).

Which tool depends on your iOS version (Settings, General, About):

| iOS | Tool | Stays installed |
|---|---|---|
| 15.0 to 16.6.1, or 17.0 | [TrollStore](https://github.com/opa334/TrollStore) | for good |
| anything newer | [SideStore](https://sidestore.io) | refresh every 7 days, on the phone itself |
| anything newer, with a computer at hand | [AltStore Classic](https://altstore.io) or [Sideloadly](https://sideloadly.io) | refresh every 7 days, near the computer |

The 7 days are Apple's limit for a free Apple ID; a paid developer account makes it a
year. Be careful with sites that sell certificates: Apple revokes them, and the app
stops opening.

## SideStore or AltStore

1. Install the tool by its own guide. It asks for an Apple ID; that goes to Apple, not
   to Locus.
2. Add the Locus source, so new versions are offered to you. In **Sources**, press **+**
   and paste:

   ```
   https://github.com/pwpp08/Locus/releases/download/latest/apps.json
   ```
3. Open Locus in the source and install it. If it asks about app extensions, keep them:
   they are the widgets.
4. The first time, iOS may say the developer is not trusted. Settings, General, VPN &
   Device Management, your Apple ID, **Trust**. On iOS 16 and newer also turn on
   Settings, Privacy & Security, **Developer Mode**.

Locus and its widgets use two of the ten app identifiers a free Apple ID gets each week.

## TrollStore or Sideloadly

Download the `.ipa` and open it in the tool.

## What is different in a copy installed this way

- **Apple Health.** SideStore and AltStore leave the Health permission out when they
  sign an app, so Locus leaves out everything that needs Apple Health there. Bands,
  rings and watches over Bluetooth do not need it. TrollStore keeps the permission.
- **App blocker.** It uses Apple's Screen Time, which needs a paid developer account.
  Without one Locus hides it.
- **Apple Watch app.** Not in the file: it cannot survive being signed again.

[Building it yourself](IOS_INSTALLATION.md) with a paid account has all three.
