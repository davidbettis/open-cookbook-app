//
//  AppDelegate.swift
//  OpenCookbook
//
//  Receives CloudKit share invitations, which SwiftUI has no modifier for
//

import CloudKit
import UIKit

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }
}

/// Hands accepted-share metadata to the coordinator. Implements nothing else,
/// so SwiftUI keeps handling the window, URLs, and the rest of the scene.
final class SceneDelegate: NSObject, UIWindowSceneDelegate {
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        // Cold launch from an invitation link.
        if let metadata = connectionOptions.cloudKitShareMetadata {
            SharedKeyCoordinator.deliver(metadata)
        }
    }

    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith metadata: CKShare.Metadata) {
        SharedKeyCoordinator.deliver(metadata)
    }
}
