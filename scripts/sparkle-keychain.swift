import CryptoKit
import Foundation
import Security

private let keyService = "com.hwong103.heymac.sparkle"
private let keyAccount = "update-signing-v1"

private func fail(_ message: String) -> Never {
    fputs("sparkle-keychain: \(message)\n", stderr)
    exit(1)
}

private func loadSeed() -> Data {
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: keyService,
        kSecAttrAccount as String: keyAccount,
        kSecReturnData as String: true,
        kSecMatchLimit as String: kSecMatchLimitOne,
    ]
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    guard status == errSecSuccess, let encoded = result as? Data,
          let seed = Data(base64Encoded: encoded), seed.count == 32 else {
        fail("could not read the fork update key from the login Keychain (status \(status))")
    }
    return seed
}

private func publicKey(_ seed: Data) -> String {
    do {
        return try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
            .publicKey.rawRepresentation.base64EncodedString()
    } catch {
        fail("stored signing key is invalid")
    }
}

private func saveSeed(_ seed: Data) {
    guard seed.count == 32 else { fail("expected a 32-byte Ed25519 seed on standard input") }
    let query: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: keyService,
        kSecAttrAccount as String: keyAccount,
        kSecAttrLabel as String: "HeyMac fork Sparkle update signing key",
        kSecValueData as String: seed.base64EncodedData(),
    ]
    let status = SecItemAdd(query as CFDictionary, nil)
    guard status == errSecSuccess else {
        fail(status == errSecDuplicateItem ? "fork update key already exists; it was not replaced" : "could not save the fork update key in the login Keychain (status \(status))")
    }
    print(publicKey(seed))
}

private func runSigner(tool: String, arguments: [String], seed: Data) -> Never {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: tool)
    process.arguments = ["--ed-key-file", "-"] + arguments
    let input = Pipe()
    process.standardInput = input
    do {
        try process.run()
        input.fileHandleForWriting.write(seed.base64EncodedData())
        input.fileHandleForWriting.write(Data([0x0A]))
        try input.fileHandleForWriting.close()
        process.waitUntilExit()
        exit(process.terminationStatus)
    } catch {
        fail("could not run Sparkle sign_update: \(error.localizedDescription)")
    }
}

let arguments = Array(CommandLine.arguments.dropFirst())
guard let command = arguments.first else {
    fail("usage: sparkle-keychain.swift create | public | sign <sign_update> <file> | verify <sign_update> <file> <signature>")
}

switch command {
case "create":
    guard let line = readLine(), let encoded = Data(base64Encoded: line), encoded.count == 32 else {
        fail("pipe a base64-encoded 32-byte Ed25519 seed to create")
    }
    saveSeed(encoded)
case "public":
    print(publicKey(loadSeed()))
case "sign":
    guard arguments.count >= 3 else { fail("usage: sparkle-keychain.swift sign <sign_update> <file> [sign_update options]") }
    runSigner(tool: arguments[1], arguments: Array(arguments.dropFirst(2)), seed: loadSeed())
case "verify":
    guard arguments.count == 4 else { fail("usage: sparkle-keychain.swift verify <sign_update> <file> <signature>") }
    let seed = loadSeed()
    guard let signature = Data(base64Encoded: arguments[3]),
          let payload = try? Data(contentsOf: URL(fileURLWithPath: arguments[2])) else {
        fail("could not read the test signature or payload")
    }
    do {
        let key = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
        guard key.publicKey.isValidSignature(signature, for: payload) else {
            fail("CryptoKit rejected the Sparkle signature for the configured public key")
        }
    } catch {
        fail("stored signing key is invalid")
    }
    runSigner(tool: arguments[1], arguments: ["--verify", arguments[2], arguments[3]], seed: seed)
default:
    fail("unknown command")
}
