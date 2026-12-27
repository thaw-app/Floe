#!/bin/sh
# Run by org-ci's release-macos-app.yml before anything is published. An update signed with another key than the one in
# Info.plist would be refused by every installed copy, so the signature the appcast gives this release is checked first.
set -eu

ROOT=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
zip="$RUNNER_TEMP/sparkle-archives/Floe_$RELEASE_TAG.zip"

PUBLIC_KEY=$(plutil -extract SUPublicEDKey raw "$ROOT/Resources/Info.plist") ZIP="$zip" xcrun swift - <<'SWIFT'
import CryptoKit
import Foundation

func stop(_ message: String) -> Never {
    print("::error::\(message)")
    exit(1)
}

let environment = ProcessInfo.processInfo.environment
let zip = URL(fileURLWithPath: environment["ZIP"] ?? "")
let feed = URL(fileURLWithPath: environment["APPCAST_PATH"] ?? "")
let tag = environment["RELEASE_TAG"] ?? ""

guard let raw = Data(base64Encoded: environment["PUBLIC_KEY"] ?? ""),
      let key = try? Curve25519.Signing.PublicKey(rawRepresentation: raw)
else { stop("SUPublicEDKey in Info.plist is not an EdDSA public key.") }
guard let archive = try? Data(contentsOf: zip, options: .mappedIfSafe) else { stop("No update ZIP at \(zip.path).") }
guard let appcast = try? XMLDocument(contentsOf: feed) else { stop("The appcast at \(feed.path) cannot be read.") }

let enclosures = (try? appcast.nodes(forXPath: "/rss/channel/item/enclosure")) ?? []
let signature = enclosures.compactMap { $0 as? XMLElement }
    .first { $0.attribute(forName: "url")?.stringValue?.hasSuffix("/\(tag)/\(zip.lastPathComponent)") == true }?
    .attribute(forName: "sparkle:edSignature")?.stringValue
guard let signature, let bytes = Data(base64Encoded: signature) else {
    stop("The appcast has no signature for \(zip.lastPathComponent).")
}
guard key.isValidSignature(bytes, for: archive) else {
    stop("\(zip.lastPathComponent) is not signed with the private half of SUPublicEDKey. Installed copies would reject the update.")
}
print("The signature of \(zip.lastPathComponent) matches SUPublicEDKey.")
SWIFT

echo "appcast-path=$APPCAST_PATH" >>"$GITHUB_OUTPUT"
