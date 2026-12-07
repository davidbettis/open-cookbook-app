//
//  OnboardingView.swift
//  OpenCookbook
//
//  Created by Claude Code on 1/6/26.
//

import SwiftUI

/// Represents the current step in the onboarding flow
enum OnboardingStep {
    case welcome
    case storageSelection
    /// A folder is chosen; the app replaces onboarding with the library.
    case done
}

/// ViewModel for managing onboarding state and logic
@Observable
final class OnboardingViewModel {
    var currentStep: OnboardingStep = .welcome
    var selectedFolderURL: URL?
    var showPicker = false
    var errorMessage: String?
    var isCreatingFolder = false

    let folderManager: FolderManager

    init(folderManager: FolderManager) {
        self.folderManager = folderManager
    }

    func proceedToStorageSelection() {
        currentStep = .storageSelection
    }

    func selectDefaultLocalFolder() {
        do {
            let url = try folderManager.createDefaultLocalFolder()
            selectedFolderURL = url
            currentStep = .done
        } catch {
            errorMessage = FolderError.folderCreationFailed.errorDescription
        }
    }

    /// iCloud is off and the person was asked to turn it on.
    var showiCloudOff = false
    /// The person went to the Settings app to turn on iCloud; finish when they return.
    private var isWaitingForiCloud = false

    @MainActor
    func selectiCloudFolder() async {
        isCreatingFolder = true
        defer { isCreatingFolder = false }
        do {
            selectedFolderURL = try await folderManager.createDefaultiCloudFolder()
            currentStep = .done
        } catch FolderError.iCloudUnavailable {
            showiCloudOff = true
        } catch {
            errorMessage = (error as? FolderError)?.errorDescription
                ?? "Couldn't set up the Open Cookbook folder in iCloud Drive. Try again, or use a folder on this device."
        }
    }

    /// Opens the Settings app, where the person can sign in to iCloud.
    @MainActor
    func openSettingsForiCloud() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        isWaitingForiCloud = true
        UIApplication.shared.open(url)
    }

    /// Back from the Settings app: finish setting up iCloud if it's on now.
    @MainActor
    func returnedToApp() async {
        guard isWaitingForiCloud, currentStep == .storageSelection else { return }
        isWaitingForiCloud = false
        // Finish if iCloud is on now; if not, stay quiet rather than ask again.
        if let url = try? await folderManager.createDefaultiCloudFolder() {
            selectedFolderURL = url
            currentStep = .done
        }
    }

    func selectCustomFolder() {
        showPicker = true
    }

    func handleFolderSelected(_ url: URL) {
        do {
            try folderManager.saveFolder(url)
            selectedFolderURL = url
            currentStep = .done
        } catch {
            errorMessage = "Couldn't use this folder. Choose another one."
        }
    }

    func handleCancelled() {
        currentStep = .storageSelection
    }
}

/// Main onboarding view coordinating the welcome → storage choice flow
struct OnboardingView: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var viewModel: OnboardingViewModel
    init(folderManager: FolderManager) {
        self.viewModel = OnboardingViewModel(folderManager: folderManager)
    }

    /// Where to turn on iCloud. Apps can't open the iCloud screen itself, only the Settings app.
    static let iCloudOffMessage = "Open Settings, go back to the main Settings screen, then tap your name › iCloud to sign in and turn on iCloud Drive."

    var body: some View {
        Group {
            switch viewModel.currentStep {
            case .welcome:
                WelcomeView(onContinue: viewModel.proceedToStorageSelection)

            case .storageSelection:
                StorageSelectionView(
                    isWorking: viewModel.isCreatingFolder,
                    onSelectiCloud: { Task { await viewModel.selectiCloudFolder() } },
                    onSelectLocal: viewModel.selectDefaultLocalFolder,
                    onSelectCustom: viewModel.selectCustomFolder
                )

            case .done:
                EmptyView()
            }
        }
        .sheet(isPresented: $viewModel.showPicker) {
            FolderPicker(
                selectedURL: $viewModel.selectedFolderURL,
                onSelect: viewModel.handleFolderSelected,
                onCancel: viewModel.handleCancelled
            )
        }
        .alert("Turn On iCloud Drive", isPresented: $viewModel.showiCloudOff) {
            Button("Open Settings") { viewModel.openSettingsForiCloud() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(Self.iCloudOffMessage)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await viewModel.returnedToApp() } }
        }
        .alert("Couldn't Use This Folder", isPresented: .constant(viewModel.errorMessage != nil)) {
            Button("OK") {
                viewModel.errorMessage = nil
            }
        } message: {
            if let error = viewModel.errorMessage {
                Text(error)
            }
        }
    }
}

#Preview {
    OnboardingView(folderManager: FolderManager())
}
