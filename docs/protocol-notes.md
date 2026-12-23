# Protocol notes

What Edgehop implements, and what was learned from a real Deskflow 1.27.0 (Ubuntu 26.10, X11 under Xvfb) on
13 Nov 2026. Written from the protocol's observable behaviour, Deskflow's user documentation
(`/usr/share/doc/deskflow/Configuration.md`) and recorded traffic. No Deskflow source code was read or copied.

## Wire format

- Every message: a 4-byte big-endian length, then the body. Edgehop refuses frames over 4 MB.
- Greeting: the server sends `Barrier` or `Synergy`, then major and minor (2 bytes each). The client answers the
  same word, its version and its screen name (4-byte length + UTF-8). Deskflow 1.27 greets as **Barrier** by
  default (`protocol` option), speaks 1.8, and "downgrades" to 1.6 when Edgehop answers 1.6. Edgehop speaks 1.6
  in both roles and accepts either word.
- Integers are big-endian; strings are 4-byte length + bytes; lists are 4-byte count + 4-byte values.
- Messages used: `QINF` → `DINF` (x, y, w, h, 0, mouse x, mouse y) → `CIAK`, `CROP`, `DSOP` (option pairs;
  Deskflow 1.27 sends a heartbeat option); `CALV` keep-alive every 3 s, answered by the client, three missed is
  a drop; `CINN` (x, y, sequence, modifier mask) / `COUT`; `DMMV` absolute moves, `DMRM` relative (unused by
  Edgehop as server), `DMDN`/`DMUP` (1 left, 2 middle, 3 right, 4–5 extra), `DMWM` (120 per notch, positive is
  up / right); `DKDN`/`DKUP`/`DKRP` (key ID, mask, button); `CCLP` grab and `DCLP` clipboard chunks (id, sequence,
  mark 1 = start with size as text, 2 = data, 3 = end); `CBYE`, `EICV`, `EBSY`, `EUNK`, `EBAD`. Unknown codes
  (file transfer, language sync) are ignored.
- Key IDs: printable keys are their character; special keys are 0xEFxx (X11 keysym layout, e.g. Return 0xEF0D,
  Shift_L 0xEFE1); media keys 0xE0xx (Windows virtual key + 0xE000); dead keys the combining accent.
- Observed: Deskflow releases a key by its **button** and may name a different key ID on release (presses "H"
  with Shift, releases "h" after Shift is up). Edgehop matches releases by button in both directions.
- Observed: Ctrl+C from Linux arrives as "c" with the Control mask; Super+Space and Alt+Tab as expected.
- Clipboard text uses "\n" line endings. X11's selection (clipboard id 1) is ignored.

## TLS and trust (observed)

- Deskflow uses TLS by default; **both sides present certificates**. A Deskflow client won't connect without its
  own `tls/deskflow.pem`.
- Fingerprints are SHA-256 of the DER certificate. Deskflow keeps trusted ones in
  `<config>/tls/trusted-servers` (client) and `<config>/tls/trusted-clients` (server, when
  `checkPeerFingerprints` is on), one per line as `v2:sha256:<lowercase hex>`. Its GUI asks the person on
  first connection.
- OpenSSL 3 in Deskflow accepts Edgehop's self-signed RSA 2048 certificate (subject `O=Edgehop, CN=Edgehop`,
  SHA-256 with RSA, written as DER by `EdgehopNet/Identity.swift`).
- Found while testing: with Network.framework, `sec_protocol_options_set_peer_authentication_required(false)`
  makes the handshake ignore a `false` from the verify block. Edgehop always requires peer authentication.
- Edgehop as client refuses an unapproved server during the handshake. Edgehop as server lets the handshake
  finish so it can learn the computer's name, then accepts it only if that name's fingerprint is approved;
  nothing but the greeting is exchanged before that. A known name with a different fingerprint is refused.

## Configuring Deskflow 1.27 by file (for tests)

- Settings: `~/.config/Deskflow/Deskflow.conf` (`[core] computerName, port, coreMode`, `[client] remoteHost`,
  `[security] tlsEnabled, checkPeerFingerprints`, `[server] externalConfig, externalConfigFile`).
- Server layout file: only `section: links` (screens moved to `[computer_<name>]` sections in the settings file).
- `deskflow-core client|server`; a second instance on one machine needs `--new-instance`.

## Measured (Edgehop probe and dry runs against this Deskflow)

- Pointer motion: 240 moves sent at 120 Hz over TLS arrived as 241 X motion events, median 8 ms apart, max 11 ms
  (Apple Virtualization NAT network). Over Lima's user-mode network, packets were batched and Deskflow kept only
  the last move of each batch (about 7 per second); that is the test network, not Edgehop.
- Edgehop's own handling per pointer move (event in, message handed to the network): median 35 µs, p99 83 µs.
- Round trip to the VM: 0.36 ms average.
