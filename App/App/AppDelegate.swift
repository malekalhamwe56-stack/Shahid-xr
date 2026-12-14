import SwiftUI
import UIKit

/// Scene configurations live in Info.plist.
@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let app = AppState.shared
        app.control.start()
        app.social.start()
        return true
    }
}

final class MainSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.overrideUserInterfaceStyle = .dark
        window.rootViewController = RootViewController(rootView: RootView(app: AppState.shared))
        window.makeKeyAndVisible()
        self.window = window
    }

    func sceneDidBecomeActive(_ scene: UIScene) {
        // Continues jobs that were waiting while the app was closed.
        AppState.shared.queue.pump()
    }

    func sceneDidEnterBackground(_ scene: UIScene) {
        AppState.shared.didEnterBackground()
    }
}

/// Hosts the phone interface and asks iOS for the external display.
final class RootViewController: UIHostingController<RootView> {
    /// Typed as Any so iOS 18-26 can load the class.
    private var displayRegistration: Any?

    override func viewDidLoad() {
        super.viewDidLoad()
        // iOS 27 only connects an external-display scene after this registration.
        // iOS 18-26 connect it from the Info.plist entry.
        if #available(iOS 27.0, *) {
            let configuration = UISceneConfiguration()
            configuration.delegateClass = ExternalSceneDelegate.self
            let accessory = UISceneAccessory.externalNonInteractive(sceneConfiguration: configuration)
            displayRegistration = registerSceneAccessory(accessory)
        }
    }
}
