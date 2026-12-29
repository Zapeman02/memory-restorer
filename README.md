<p align="center">
  <img src="docs/icon.png" width="128" alt="Memory Restorer icon">
</p>

<h1 align="center">Memory Restorer</h1>

<p align="center">
  Move your Snapchat Memories to your iPhone, with text, date and place put back.<br>
  <b>Everything happens on your phone. Your photos are never uploaded anywhere.</b>
</p>

## Why

Snapchat gives you 5 GB for Memories. After that you pay every month. You can export everything for free, but what you get is a pile of ZIP files where the text is separate from the photo, the date and place are missing, and older videos can be cut into pieces.

Memory Restorer puts it all back together and saves it to Photos, so you no longer need to pay Snapchat to keep your memories.

## Your photos stay on your phone

- **No server.** There is nothing to upload to. All work is done on the phone.
- **No account, no ads, no tracking, no analytics.**
- **Photo suggestions run on the phone** with the models that Apple has built into iOS.
- **Your Snapchat password is never read or saved by the app.** You log in on Snapchat's own page.

The app only uses the internet to show Snapchat's page and download your files from it, to show Apple's map when you fill in a missing place, and to fetch photos and files that you already keep in your own iCloud. If you use iCloud Photos, what you save to Photos is synced to your iCloud like any other photo.

## Features

- **Download from Snapchat** – log in, tap once, and the ZIP files are downloaded one at a time.
- **Text, date and place** – put back on every photo and video.
- **Split videos** – joined again when the order is clear. You decide when it is not.
- **Swipe** – right to keep, left to remove, up for maybe.
- **Recommended photos** – finds blurry photos, screenshots, near duplicates and photos saved both with and without text. You decide what to remove.
- **Clean up Photos** – the same for the photos you already have, to make room first.
- **No duplicates** – skips what is already in Photos.
- **Backup** – save as ZIP files, sorted by year, to any folder.

## What it costs instead

The app is free, but your memories need to live somewhere:

- **On your phone.** You need about as much free space as your memories take up, and up to twice that until the ZIP files are deleted. If it does not fit, the app does it in steps.
- **In iCloud Photos,** if the phone is too small. That can cost money, but it covers all your photos and not only those from Snapchat.
- **On a computer or an external drive,** as ZIP files. A good idea in any case, since iCloud syncs what you delete and is not a real backup.

Do not delete anything from Snapchat until you have checked that everything is saved.

## How to use it

1. Go to [accounts.snapchat.com](https://accounts.snapchat.com), open **My Data**, turn on **Export your Memories** and submit. The app shows each step.
2. Wait for the email from Snapchat. It can take hours or days.
3. Open the app, tap **Download from Snapchat** and then **Download all**. Keep the app open while it downloads.
4. Look through your memories, remove what you do not want, and save the rest to Photos.
5. Delete the ZIP files in the app to get the space back.

## Requirements

iPhone with iOS 18 or later. English and Swedish.

## Install

iOS only installs apps that are signed. This app is free and not in the App Store, so you sign it yourself with your own Apple ID. That is what the tools below do for you.

The source address used in both options is:

```
https://github.com/Zapeman02/memory-restorer/releases/latest/download/apps.json
```

### Option 1: SideStore (computer needed once)

Recommended. You need a computer (Mac, Windows or Linux) only for the first install. After that the phone refreshes the app by itself. SideStore needs iOS 15 or later, a passcode on the phone and Wi-Fi.

1. On the computer, download iloader and follow [the SideStore install guide](https://docs.sidestore.io/docs/installation/prerequisites). On Windows, install iTunes first (Apple's own download, not the Microsoft Store version).
2. Connect the iPhone with a cable. Unlock it and tap **Trust** if asked.
3. Open iloader, sign in with your Apple ID and choose your device.
4. Tap **Install SideStore (Stable)**.
5. On the iPhone, open **Settings > General > VPN & Device Management**, tap your Apple ID under Developer App and trust it.
6. On iOS 16 and later, open **Settings > Privacy & Security**, scroll to the bottom and turn on **Developer Mode**. The phone restarts.
7. Install a VPN app that SideStore uses to talk to your own phone: LocalDevVPN or StosVPN. Turn it on. (SideStore also supports WireGuard, see its guide.)
8. Open SideStore, allow local network access, and sign in with the same Apple ID. Then go to **My Apps** and tap the **7 DAYS** counter next to SideStore to refresh it once.
9. In SideStore, open **Sources**, add the source address above, and install Memory Restorer. You can also open `sidestore://source?url=` followed by the address.

If you already use SideStore for other apps, you can skip steps 1 to 8.

### Option 2: AltStore Classic (computer needed every week)

Use this if SideStore does not work for you. The computer must be on, with AltServer running, whenever the app is refreshed. This is the Mac guide; for Windows see [the AltStore guide](https://faq.altstore.io).

1. On a Mac with macOS 11 or later, download AltServer from [the AltStore guide](https://faq.altstore.io/altstore-classic/how-to-install-altstore-macos) and copy `AltServer.app` to **Applications**. Open it. An icon appears in the menu bar.
2. Connect the iPhone with a cable. Keep it unlocked and tap **Trust** if asked.
3. In Finder, select the iPhone and turn on **Show this iPhone when on WiFi**.
4. Click the AltServer icon in the menu bar, choose **Install AltStore** and pick your iPhone. If asked, install the Mail plug-in by following AltStore's guide.
5. Enter your Apple ID. AltStore says it is sent only to Apple.
6. When AltServer says AltStore is installed, restart the iPhone if the icon does not show.
7. On the iPhone, open **Settings > General > VPN & Device Management**, tap your Apple ID, tap **Trust** and then **Allow**.
8. On iOS 16 and later, open **Settings > Privacy & Security** and turn on **Developer Mode**.
9. In AltStore, open **Sources**, tap **+** and add the source address above.
10. Install Memory Restorer. Updates show up in AltStore.

### Every 7 days

With a free Apple ID, an app stops opening after 7 days unless it is refreshed. A free Apple ID also allows only 3 active apps at a time (SideStore counts as one) and 10 new app IDs per week.

- **SideStore:** refreshes in the background. Keep the VPN app on and the phone on Wi-Fi. If it does not work, open SideStore, go to **My Apps** and tap the counter next to the app.
- **AltStore:** refreshes when the phone is on the same Wi-Fi as a computer that runs AltServer. Open AltStore, go to **My Apps** and tap **Refresh All** if you want to do it by hand.

**Do not delete the app if it stops opening.** Everything in it would be lost. Refresh it instead, and everything in it is still there.

Security practices, the SBOM and how to report a vulnerability are described in [CRA.md](CRA.md).

## Build from source

Requires Xcode 26. Open `SnapRebuild.xcodeproj`, choose your own team under Signing & Capabilities and run.

The checks also need Python with Pillow, and ffmpeg:

```sh
./check.sh        # everything
./check.sh unit   # without the simulator
```

The only dependency is [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (MIT).

## License

[MIT](LICENSE) © Kasper Back. Free to use, modify and share. Just keep the copyright notice.

Memory Restorer is not made by, connected to or approved by Snap Inc. Snapchat is a trademark of Snap Inc.
