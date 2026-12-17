import SwiftUI
import WebKit

/// The iPhone as a remote while a browser tab is on the glasses.
struct TheaterRemoteView: View {
    let app: AppState
    let tab: WebTab
    @State private var lastDrag = CGSize.zero

    var body: some View {
        VStack(spacing: 14) {
            Label("Showing on the glasses", systemImage: "eyeglasses")
                .font(.headline)
                .foregroundStyle(Theme.cyan)

            HStack(spacing: 24) {
                control("gobackward.10", "Back 10 seconds") { run(RemoteScript.skip(-10)) }
                control("playpause.fill", "Play or pause") { run(RemoteScript.playPause) }
                control("goforward.10", "Forward 10 seconds") { run(RemoteScript.skip(10)) }
            }
            .environment(\.layoutDirection, .leftToRight)

            HStack(spacing: 24) {
                control("chevron.backward", "Back") { tab.webView.goBack() }
                control("arrow.up", "Scroll up") { run(RemoteScript.scroll(-0.7)) }
                control("arrow.down", "Scroll down") { run(RemoteScript.scroll(0.7)) }
                control("rectangle.inset.filled", "Fill screen with video") { app.browser.videoFill.toggle() }
            }

            trackpad

            Button("Bring back to iPhone") { app.browser.leaveTheater() }
                .buttonStyle(.borderedProminent)
        }
        .padding()
        .frame(maxHeight: .infinity)
    }

    private var trackpad: some View {
        GeometryReader { geometry in
            RoundedRectangle(cornerRadius: 18)
                .fill(Theme.card)
                .overlay {
                    Text("Drag to move the pointer. Tap to click.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .gesture(
                    DragGesture(minimumDistance: 4)
                        .onChanged { value in
                            let width = max(geometry.size.width, 1)
                            let height = max(geometry.size.height, 1)
                            app.display.moveCursor(by: CGSize(
                                width: (value.translation.width - lastDrag.width) / width,
                                height: (value.translation.height - lastDrag.height) / height))
                            lastDrag = value.translation
                        }
                        .onEnded { _ in lastDrag = .zero }
                )
                .onTapGesture { run(RemoteScript.click(at: app.display.cursor)) }
        }
        // The pointer follows the finger, so this area is never mirrored for Arabic.
        .environment(\.layoutDirection, .leftToRight)
        .frame(minHeight: 160)
    }

    private func control(_ icon: String, _ label: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.title2).frame(width: 44, height: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(Text(label))
    }

    private func run(_ script: String) {
        tab.webView.evaluateJavaScript(script, completionHandler: nil)
    }
}
