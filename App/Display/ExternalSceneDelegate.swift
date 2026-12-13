import UIKit

final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        AppState.shared.display.connect(windowScene)
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        AppState.shared.display.disconnect(scene)
    }
}
