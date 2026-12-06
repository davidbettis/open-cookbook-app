//
//  StorageSelectionView.swift
//  OpenCookbook
//
//  Created by Claude Code on 2/26/26.
//

import SwiftUI

struct StorageSelectionView: View {
    /// The iCloud folder is being set up.
    let isWorking: Bool
    let onSelectiCloud: () -> Void
    let onSelectLocal: () -> Void
    let onSelectCustom: () -> Void

    /// "iPhone", "iPad" or "Mac". The app runs on a Mac as an iPad app, so check that first.
    private static var deviceName: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer()

            Text("Where do you want to keep your recipes?")
                .font(.title2)
                .bold()
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)

            VStack(spacing: 16) {
                StorageOptionButton(
                    icon: "icloud",
                    title: "iCloud Drive",
                    subtitle: "On all your devices, in iCloud Drive › Open Cookbook › Recipes",
                    action: onSelectiCloud
                )

                StorageOptionButton(
                    icon: "folder",
                    title: "On This \(Self.deviceName) Only",
                    subtitle: "Deleted if you delete the app",
                    action: onSelectLocal
                )

                StorageOptionButton(
                    icon: "folder.badge.questionmark",
                    title: "Choose a Folder",
                    subtitle: "Use recipes you already have, or another location",
                    action: onSelectCustom
                )
            }
            .padding(.horizontal, 32)
            .disabled(isWorking)

            ProgressView()
                .opacity(isWorking ? 1 : 0)

            Spacer()
        }
    }
}

private struct StorageOptionButton: View {
    let icon: String
    let title: String
    let subtitle: String
    let action: () -> Void

    /// "iPhone", "iPad" or "Mac". The app runs on a Mac as an iPad app, so check that first.
    private static var deviceName: String {
        if ProcessInfo.processInfo.isiOSAppOnMac { return "Mac" }
        return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 16) {
                Image(systemName: icon)
                    .font(.title2)
                    .frame(width: 32)
                    .foregroundStyle(.blue)

                VStack(alignment: .leading, spacing: 4) {
                    Text(title)
                        .font(.body)
                        .foregroundStyle(.primary)

                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color(.systemGray6))
            .cornerRadius(12)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(subtitle)
    }
}

#Preview {
    StorageSelectionView(
        isWorking: false,
        onSelectiCloud: {},
        onSelectLocal: {},
        onSelectCustom: {}
    )
}
