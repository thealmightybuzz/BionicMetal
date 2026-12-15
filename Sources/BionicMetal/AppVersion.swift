import BionicMetalDispatcherCore
import SwiftUI

/// App build version, stamped into Info.plist from the repository VERSION file
/// by scripts/make_app.sh. Unbundled debug runs report "dev".
enum AppVersionInfo {
    static var version: String {
        (Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString")
            as? String) ?? "dev"
    }
}

/// Bottom-strip badge showing both version numbers at all times: the app's own
/// version and the linked dispatcher core version.
struct VersionStatusBadge: View {
    var body: some View {
        Text("BionicMetal v\(AppVersionInfo.version) · dispatcher v\(DispatcherCoreInfo.version)")
            .font(.system(size: 10, weight: .medium, design: .monospaced))
            .foregroundStyle(.white.opacity(0.78))
            .padding(.horizontal, 9)
            .padding(.vertical, 3)
            .background(Color.black.opacity(0.9), in: Capsule())
            .overlay(Capsule().stroke(Color.white.opacity(0.22), lineWidth: 1))
            .help("BionicMetal \(AppVersionInfo.version) · dispatcher core \(DispatcherCoreInfo.version)")
    }
}