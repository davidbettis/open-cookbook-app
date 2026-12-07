//
//  OnboardingViewModelTests.swift
//  OpenCookbookTests
//
//  Created by Claude Code on 2/26/26.
//

import Testing
import Foundation
@testable import OpenCookbook

struct OnboardingViewModelTests {

    @Test func initialStepIsWelcome() {
        let viewModel = OnboardingViewModel(folderManager: FolderManager())

        #expect(viewModel.currentStep == .welcome)
    }

    @Test func proceedToStorageSelectionTransitionsStep() {
        let viewModel = OnboardingViewModel(folderManager: FolderManager())

        viewModel.proceedToStorageSelection()

        #expect(viewModel.currentStep == .storageSelection)
    }

    @Test func selectDefaultLocalFolderFinishes() {
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let folderManager = FolderManager()
        let viewModel = OnboardingViewModel(folderManager: folderManager)

        viewModel.selectDefaultLocalFolder()

        #expect(viewModel.currentStep == .done)
        #expect(viewModel.selectedFolderURL != nil)
        #expect(viewModel.selectedFolderURL?.lastPathComponent == "Recipes")

        // Cleanup
        folderManager.clearSavedFolder()
    }

    @Test func selectCustomFolderShowsPicker() {
        let viewModel = OnboardingViewModel(folderManager: FolderManager())

        viewModel.selectCustomFolder()

        #expect(viewModel.showPicker == true)
    }

    @Test func handleCancelledReturnsToStorageSelection() {
        let viewModel = OnboardingViewModel(folderManager: FolderManager())
        viewModel.currentStep = .storageSelection
        viewModel.selectCustomFolder()

        viewModel.handleCancelled()

        #expect(viewModel.currentStep == .storageSelection)
    }

    @MainActor
    @Test func iCloudOffAsksToTurnItOn() async {
        UserDefaults.standard.removeObject(forKey: "selectedFolderBookmark")
        let folderManager = FolderManager()
        let viewModel = OnboardingViewModel(folderManager: folderManager)
        viewModel.proceedToStorageSelection()

        await viewModel.selectiCloudFolder()
        // Only meaningful where iCloud Drive is off, as on a fresh simulator.
        guard viewModel.currentStep != .done else {
            folderManager.clearSavedFolder()
            return
        }

        #expect(viewModel.showiCloudOff)
        #expect(viewModel.errorMessage == nil)
        #expect(viewModel.currentStep == .storageSelection)
    }

    @MainActor
    @Test func returningWithoutAskingDoesNothing() async {
        let viewModel = OnboardingViewModel(folderManager: FolderManager())
        viewModel.proceedToStorageSelection()

        await viewModel.returnedToApp()

        #expect(viewModel.currentStep == .storageSelection)
        #expect(!viewModel.showiCloudOff)
    }
}
