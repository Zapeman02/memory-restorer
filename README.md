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
- **The app never connects to Snapchat.** You download your files yourself in Safari, and the app only reads the ZIP files you choose.

The app only uses the internet to show Apple's map when you fill in a missing place, and to fetch photos and files that you already keep in your own iCloud. If you use iCloud Photos, what you save to Photos is synced to your iCloud like any other photo.

## Features

- **No double storage of the ZIP files** – the app can move them in and delete them from Files.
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
3. Download every ZIP file in Safari without unzipping them. Then open the app, tap **Add ZIP files**, choose them all and let the app delete them from Files. If space is short, take a few at a time and begin with the one without a number at the end.
4. Look through your memories, remove what you do not want, and save the rest to Photos.
5. Delete the ZIP files in the app to get the space back.

## Requirements

iPhone with iOS 18 or later. English and Swedish.

## Install

The app is being prepared for TestFlight, Apple's app for trying apps before they are in the App Store. The link will be added here. Until then you can build it from source.

**Save your memories to Photos before you delete the app.** What is only in the app is deleted with it.

Security practices, the SBOM and how to report a vulnerability are described in [CRA.md](CRA.md).

## Build from source

Requires Xcode 26. Open `MemoryRestorer.xcodeproj`, choose your own team under Signing & Capabilities and run.

The checks also need Python with Pillow, and ffmpeg:

```sh
./check.sh        # everything
./check.sh unit   # without the simulator
```

The only dependency is [ZIPFoundation](https://github.com/weichsel/ZIPFoundation) (MIT).

## License

[MIT](LICENSE) © Kasper Back. Free to use, modify and share. Just keep the copyright notice.

Memory Restorer is not made by, connected to or approved by Snap Inc. Snapchat is a trademark of Snap Inc.
