// edgehop-probe: Edgehop's protocol engine on the command line, for testing against a real Deskflow without
// touching this Mac's keyboard, mouse or clipboard. It never captures or posts input on the Mac.
//
//   edgehop-probe identity <file>                        make or read an identity; print its fingerprint
//   edgehop-probe pem <file>                             print the identity as PEM (for Deskflow's trust files)
//   edgehop-probe server [options] <script>              listen as the main computer and run a script
//   edgehop-probe client [options] --host H              connect as a secondary computer and log what arrives
//
// Options: --port N (24800), --name NAME (edgehop-probe), --identity FILE, --plain, --trust FINGERPRINT
//          (repeatable; without it any certificate is accepted and its fingerprint printed),
//          --dialect synergy|barrier, --clipboard TEXT (client: text to hand back on leave),
//          --seconds N (client: how long to stay connected), --size WxH (client: screen size to report).
import EdgehopCore
import EdgehopNet
import EdgehopProtocol
import Foundation
import Synchronization

setvbuf(stdout, nil, _IOLBF, 0)

var args = Array(CommandLine.arguments.dropFirst())
guard !args.isEmpty else { fail("usage: edgehop-probe identity|pem|server|client …") }
opts.command = args.removeFirst()
while !args.isEmpty {
    let a = args.removeFirst()
    func value() -> String { if args.isEmpty { fail("\(a) needs a value") }; return args.removeFirst() }
    switch a {
    case "--port": opts.port = UInt16(value()) ?? 24800
    case "--name": opts.name = value()
    case "--identity": opts.identityFile = value()
    case "--plain": opts.plain = true
    case "--trust": guard let f = Fingerprint(hex: value()) else { fail("bad fingerprint") }; opts.trust.append(f)
    case "--dialect": opts.dialect = ProtocolDialect(rawValue: value().capitalized) ?? .barrier
    case "--host": opts.host = value()
    case "--clipboard": opts.clipboard = value()
    case "--record": opts.record = value(); FileManager.default.createFile(atPath: opts.record!, contents: nil)
    case "--seconds": opts.seconds = Double(value()) ?? 30
    case "--size":
        let parts = value().split(separator: "x").compactMap { Int16($0) }
        if parts.count == 2 { opts.width = parts[0]; opts.height = parts[1] }
    default: opts.positional.append(a)
    }
}

switch opts.command {
case "identity":
    let id = loadIdentity(opts.positional.first)
    print(id.fingerprint.colonHex)
    exit(0)
case "pem":
    print(loadIdentity(opts.positional.first).pem, terminator: "")
    exit(0)
case "client":
    runClient()
case "server":
    guard let script = opts.positional.first, let text = try? String(contentsOfFile: script, encoding: .utf8) else {
        fail("server needs a script file")
    }
    runServer(script: text)
default:
    fail("unknown command \(opts.command)")
}
dispatchMain()
