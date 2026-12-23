<p align="center">
  <a href="https://macloving.app/apps/edgehop"><img src="docs/icon.png" width="128" height="128" alt="Edgehop app icon"></a>
</p>

<h1 align="center">Edgehop for Mac</h1>

<p align="center"><strong>Use one keyboard and mouse for your Mac and the PC beside it, moving the pointer across the shared screen edge.</strong></p>

<p align="center">
  <img alt="macOS: 26+" src="https://img.shields.io/badge/macOS-26%2B-1f6feb">
  <img alt="Mac: Apple silicon" src="https://img.shields.io/badge/Mac-Apple%20silicon-444">
  <img alt="License: GPL-3.0" src="https://img.shields.io/badge/License-GPL--3.0-2ea043">
  <img alt="Price: Free" src="https://img.shields.io/badge/Price-Free-8957e5">
</p>

<p align="center">
  <a href="https://macloving.app/download/edgehop"><strong>Download</strong></a> ·
  <a href="https://macloving.app/apps/edgehop">Website</a> ·
  <a href="#features">Features</a> ·
  <a href="#questions">Questions</a> ·
  <a href="https://macloving.app/support">Support</a>
</p>

Push the pointer past your Mac's screen edge and keep working on the next computer, with the keyboard and copied text following.

<!-- screenshot: docs/screenshot-light.png and docs/screenshot-dark.png go here once they exist -->

## What it does

Edgehop lets one keyboard and mouse control every computer on your desk. Push the pointer past the edge of your Mac's screen and it carries on on the PC beside it; the keyboard and copied text go with it. The other computer runs the free, open-source Deskflow, and Edgehop talks to it directly.

Your Mac can be the main computer, whose keyboard and mouse control the others, or a secondary one controlled from another computer. You arrange the screens on a desk plan drawn to scale, and the pointer crosses wherever their edges meet.

Connections are encrypted. The first time a computer connects, you compare its fingerprint and approve it; after that it is checked every time, and a changed certificate is refused. What you type and copy goes only to the computers you approved and is never stored or logged.

Use it to:

- Control your Mac and a PC with the keyboard and mouse you already use
- Copy text on one computer and paste it on the other
- Keep shortcuts like copy and paste working the way your fingers expect on each computer
- Pick up where you left off after sleep or a network change, without reconnecting by hand

## Features

- **Main or secondary:** Make this Mac the main computer that controls the others, or a secondary one controlled from another computer's keyboard and mouse.
- **Desk plan:** Drag each screen to where it sits: left, right, above, below or partly overlapping. Yellow doorways show where the pointer can cross. Arrow keys nudge, and changes can be undone.
- **Keys that make sense on both sides:** Per computer, swap Command and Control so ⌘C copies there too, and choose whether Option acts as Alt or types characters. Keys travel as the characters they type, so each computer keeps its own keyboard layout.
- **Clipboard text:** Copy text on one computer and paste it on the other, in both directions. It is handed over when the pointer crosses.
- **Encrypted, approved connections:** Connections use TLS. Each computer's fingerprint is shown for you to approve the first time and checked every time after. Unencrypted connections only run if you turn them on in Settings.
- **Reconnects by itself:** After sleep, a network change or the other computer restarting, Edgehop connects again on its own.
- **Lock and bring home:** ⌃⌥⌘L keeps the pointer on its current screen and ⌃⌥⌘M brings it back to this Mac. A corner guard keeps hot corners working.
- **No stuck keys:** Every key held on the other computer is released when the pointer leaves, the connection drops or the Mac sleeps. While a password field is active, the pointer stays on the Mac.
- **Setup guide:** Shows this Mac's real address, name and fingerprint, and what to enter in Deskflow on the other computer.
- **Menu bar app:** Edgehop lives in the menu bar and can open at login. Its menu says so when a password field keeps the pointer on the Mac.

## Install

1. [Download Edgehop](https://macloving.app/download/edgehop) from macloving.app.
2. Open the disk image and drag Edgehop to Applications.
3. Open it. Edgehop checks macloving.app for updates and installs them when you agree.

The download is signed and notarized by Apple. It's free, with no Macloving account.

## Requirements

- macOS 26 or later
- A Mac with Apple silicon
- The other computer needs Deskflow, which is free and open source, and runs on Windows and Linux.
- Both computers must be on the same local network. Deskflow uses port 24800 unless you change it.

### Permissions

| Permission | Why |
| --- | --- |
| Accessibility | Asked when you choose Main or Secondary. As the main computer, it lets Edgehop hold this Mac's input back while you work on another computer; as a secondary one, it lets Edgehop type and click for the other computer. |
| Input Monitoring | Asked when you choose Main, so Edgehop can read what you type and send it to the other computer. |
| Local Network | macOS asks on the first connection, so Edgehop can reach the other computer on your network. |

## Privacy

- **Network:** Edgehop connects only to the computers you set up or approved, on your local network, plus the app's update check.
- **Your data:** Keystrokes and copied text are sent only to approved computers and are never stored or logged. Settings, the desk plan and approved fingerprints stay on your Mac; this Mac's connection certificate is kept in your Keychain. No analytics.

Read the full [privacy policy](https://macloving.app/privacy).

## Questions

### What do I need on the other computer?

Deskflow, which is free and open source. Edgehop's setup guide shows what to enter in it, including this Mac's name and fingerprint.

### Can the other computer control my Mac instead?

Yes. Choose Secondary, and the computer running Deskflow as the server controls this Mac with its keyboard and mouse.

### Is what I type sent over the network unprotected?

No. Connections are encrypted and only approved computers can connect. Unencrypted connections only run if you turn them on in Settings, after a warning.

### Does it copy images or files?

Not in this version. The clipboard shares text in both directions.

## Build from source

You need Xcode 27 or later.

```bash
git clone https://github.com/maclovingapp-org/Edgehop.git
cd Edgehop
open Edgehop.xcodeproj
```

Pick the **Edgehop** scheme, choose your own team under Signing & Capabilities, and press Run.

[docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) explains how the code is laid out and tested.

## Help and contributing

- Found a bug or have an idea? [Open an issue](https://github.com/maclovingapp-org/Edgehop/issues).
- Want to send a change? Read [CONTRIBUTING.md](CONTRIBUTING.md) first.
- Found a security problem? Please report it privately. [SECURITY.md](SECURITY.md) explains how.

## More free Mac apps from Macloving

- [BrowserPick](https://github.com/maclovingapp-org/BrowserPick): The right browser for every link.
- [Clonewell](https://github.com/maclovingapp-org/Clonewell): Keeps a complete, verified copy of your Mac on another disk, up to date on a schedule and simple to restore.
- [Crossmount](https://github.com/maclovingapp-org/Crossmount): Read and write Windows and Linux disks on your Mac, right in Finder.
- [Farscreen](https://github.com/maclovingapp-org/Farscreen): See and use your other Macs, Windows PCs and Linux computers from this Mac.

See [all apps](https://macloving.app/apps).

## License

Edgehop is released under the [GPL-3.0 license](LICENSE). Third-party parts keep their own licenses.

The Macloving and Edgehop names, logos and icons are not covered by that license. Please use your own if you publish a changed version.

© 2026 Macloving, a Space Cherries LLC product.
