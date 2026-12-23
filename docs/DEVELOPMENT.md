# Working on Edgehop

## What it does (1.0)

- **Both roles.** Main: this Mac's keyboard and mouse control the others (Deskflow runs as a client there).
  Secondary: another computer's keyboard and mouse control this Mac (Deskflow runs as the server there).
- **Desk plan.** Screens drawn to scale on a slate. Drag a computer to where it sits (left, right, above, below,
  partly overlapping); yellow doorways show where the shared edges meet and the pointer can cross. Undo, arrow
  keys to nudge, Tab to choose.
- **Keyboard that makes sense across systems.** Per computer: Command and Control swapped (Command acts as Ctrl,
  Control as the Windows key) or as labelled; Option as Alt, or typing the characters it types on the Mac
  (as AltGr) for international layouts; media keys; reverse scrolling. Keys travel as the characters they type,
  so a German Mac and a French PC each type with their own layout.
- **Clipboard text** in both directions, handed over when the pointer crosses.
- **Encrypted (TLS)**, with each computer's certificate fingerprint shown to approve the first time and checked
  every time after. A changed certificate is refused. Unencrypted connections only if you turn that on, with a
  warning.
- **Automatic reconnection** after sleep, a network change, or the other computer restarting.
- **⌃⌥⌘L** locks the pointer to its screen; **⌃⌥⌘M** brings it back to this Mac. A corner guard keeps hot
  corners working.
- **Setup guide** with this Mac's real address, name and fingerprint for what to enter in Deskflow.
- **No stuck keys:** everything held on the other computer is released when the pointer leaves, the connection
  drops or the Mac sleeps. With macOS secure input on (a password field), the pointer stays on the Mac.

## Architecture

```
App/                         the macOS app (SwiftUI + AppKit)
  Sources/App/               entry point, menus, windows, onboarding, Debug fixtures, snapshots, dry runs
  Sources/Engine/            MainEngine (listener, event tap logic, crossing, parking)
                             SecondaryEngine (connect, reconnect, post input)
  Sources/Services/          event tap, input injector, pointer parking, keyboard layouts (UCKeyTranslate),
                             displays, clipboard, secure input, sleep/network watching, permissions
  Sources/Model/             AppModel (state and actions), settings, storage, Keychain identity
  Sources/Design/ Sources/UI/  design tokens, glyphs, controls; desk plan, inspector, setup guide, settings
Packages/EdgehopKit/         no interface code
  EdgehopProtocol            framing, messages, key IDs, modifier masks, clipboard chunks
  EdgehopCore                desk layout and doorways, edge crossing, keyboard mapping both ways, the client
                             and server protocol state machines, reconnection back-off
  EdgehopNet                 Network.framework TCP/TLS, self-signed certificate (DER written by hand,
                             RSA 2048 from Security.framework), fingerprints, trust store
  edgehop-probe              command-line peer for testing against Deskflow
testing/linux-peer/          scripts for the Linux VM with Deskflow used to test the protocol
```

Input path, main role: a `CGEventTap` on its own high-priority thread decides each event. While the pointer is
on this Mac, events pass through untouched; a push past an edge with a doorway enters the other computer. From
then on mouse deltas move a virtual pointer on that computer (absolute positions, at the rate the mouse
reports), keys and buttons are sent and held back from the Mac, and the Mac's cursor is parked in place. State is
behind one lock; messages go straight to the connection. Measured handling time per move: median 35 µs.

## Permissions

| Feature | Permission | When it's asked |
|---|---|---|
| Main role: hold the Mac's input back, read the keyboard | Accessibility, Input Monitoring | Choosing Main |
| Secondary role: type and click for the other computer | Accessibility | Choosing Secondary |
| Talking to the other computer | Local Network (macOS asks on first connection) | First connection |

Not sandboxed (event taps and posting input to other apps can't run in the App Sandbox). No other entitlements
beyond the shared Macloving Keychain group used by MaclovingKit. Details: `docs/Permissions.md`.

## Data

- `~/Library/Application Support/Edgehop/`: `settings.json`, `layout.json`, `trust.json` (approved fingerprints).
  Versioned and written atomically; a damaged file is set aside as `<name>.damaged-<date>` and reported; a file
  from a newer Edgehop is left untouched.
- Keychain (login): "Edgehop connection certificate", this Mac's TLS key and certificate.
- Nothing typed or copied is stored or logged. Debug fixtures live in `Edgehop Fixtures`, dry runs in
  `Edgehop Dry Run`, never in the real folder.

## Troubleshooting

- **Nothing connects.** Same network? Deskflow uses port 24800 on both sides unless changed. Quit any other
  Deskflow or Synergy on this Mac (the port can only have one listener).
- **"Waiting for approval".** Compare the fingerprint Edgehop shows with Deskflow's and approve it. Deskflow also
  asks to trust this Mac's fingerprint (shown in the inspector and setup guide).
- **"Presented a different certificate".** The other computer's certificate changed (Deskflow reinstalled or its
  certificate regenerated). Forget it under Settings › Approved Computers, then approve the new one.
- **The pointer won't cross.** Check the yellow doorway on the plan, the lock (⌃⌥⌘L), the corner guard, and
  whether a password field has secure input on (the menu bar menu says so).
- **Keys do the wrong thing.** Try the Command and Control and Option settings for that computer.
