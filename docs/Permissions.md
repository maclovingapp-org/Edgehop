# Permissions and entitlements

Edgehop asks for a permission only when the person turns on the role that needs it (choosing Main or Secondary
in the desk plan or the menu bar menu). Onboarding explains both and shows their live status; it never blocks.

| Capability | Mechanism | Needed for | Asked when | Without it |
|---|---|---|---|---|
| Hold back this Mac's input while the pointer is elsewhere (active `CGEventTap` at the HID level) | Accessibility (TCC) | Main role | Choosing Main | Main role doesn't start; a banner explains and opens the pane |
| Read the keyboard in the tap | Input Monitoring (TCC) | Main role | Choosing Main | Same banner |
| Post the other computer's keys, clicks and scrolls (`CGEvent.post`) | Accessibility (TCC) | Secondary role | Choosing Secondary | Secondary role doesn't start |
| Connect to the other computer | Local Network (TCC, prompted by macOS) | Both roles | First connection | No connection |
| This Mac's TLS key and certificate | Login Keychain (generic password, this app only) | Both roles | Silently, first use | n/a |
| Open at login | `SMAppService.mainApp` | Optional | Settings switch | Off by default |

Entitlements (`App/Resources/Edgehop.entitlements`, generated from `project.yml`): none. No App Sandbox (event taps and posting input to other apps don't work in it), Hardened Runtime on, no
other runtime exceptions. Info.plist: `NSLocalNetworkUsageDescription`, `LSUIElement` (menu bar app),
`ATSApplicationFontsPath`.

Not used, on purpose: Screen Recording (not needed to read input), Full Disk Access, Automation, a privileged
helper, kernel or system extensions, private API (the cursor is hidden with `CGDisplayHideCursor`, which macOS
may ignore for a background app; Edgehop then parks it 40 points inside the edge it left by).

Privacy: keystrokes and clipboard contents are forwarded to the approved computer only and never stored or
logged. No analytics or telemetry. Network use is limited to the computers the person configured or approved,
on the port set in Settings (24800 by default), plus MaclovingKit's update check once a Sparkle key is set.
