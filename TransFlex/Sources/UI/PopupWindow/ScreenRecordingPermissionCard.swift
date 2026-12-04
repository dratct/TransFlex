import SwiftUI

/// Shown in the output area when Translate Area needs the Screen Recording
/// grant. It has no confirmed state: macOS applies the grant only after it
/// quits and reopens the app, so a step says to choose that. On macOS 15 and
/// later the first capture after the grant also asks the user to let the app
/// bypass the system picker, and that alert ends the selection on screen.
struct ScreenRecordingPermissionCard: View {
    /// The name System Settings lists, so the card and the pane read the same.
    private var appName: String { AccessibilityPermission.listedAppName }
    private var paneName: String { ScreenRecordingPermission.settingsPaneName }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.accentColor.gradient)
                    .frame(width: 36, height: 36)
                    .overlay(
                        Image(systemName: "rectangle.dashed")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                    )
                VStack(alignment: .leading, spacing: 2) {
                    Text("One permission needed")
                        .font(.system(size: 15, weight: .semibold))
                    Text("\(appName) needs \(paneName) to see the area you select.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                step(1, "Click **Open System Settings** below.")
                step(2, "Under \(paneName), turn on **\(appName)**.")
                step(3, "Choose **Quit & Reopen** when macOS asks, then press the shortcut again.")
                step(4, "If macOS then asks to let \(appName) bypass the system private window picker, choose **Allow** and press the shortcut again.")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.65))
            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .stroke(Color(nsColor: .separatorColor).opacity(0.45), lineWidth: 1)
            )
        }
        .padding(.top, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func step(_ number: Int, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text("\(number)")
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .frame(width: 18, height: 18)
                .background(Circle().fill(Color.accentColor))
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
