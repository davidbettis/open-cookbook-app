//
//  AddSharedKeyView.swift
//  OpenCookbook
//
//  Where a recipient adds a key someone shared with them
//

import PhotosUI
import SwiftUI

struct AddSharedKeyView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var viewModel: AddSharedKeyViewModel
    @State private var photoItem: PhotosPickerItem?
    @State private var showFileImporter = false
    /// Set when the confirmation finished, so this screen closes after the sheet does.
    @State private var didFinish = false

    init(viewModel: AddSharedKeyViewModel = AddSharedKeyViewModel()) {
        _viewModel = State(initialValue: viewModel)
    }

    private var isMac: Bool { ProcessInfo.processInfo.isiOSAppOnMac }

    var body: some View {
        Form {
            Section {
                Text("If someone shared recipe import with you, add their key from the QR code they sent.")
            }

            if viewModel.canScanLive {
                SharedKeyScanSection(viewModel: viewModel)
            }

            Section {
                chooseImageButton

                if viewModel.isReadingImage {
                    ProgressView("Reading the code…")
                }
                if let error = viewModel.error {
                    SharedKeyErrorRows(error: error)
                }
            } footer: {
                Text(isMac
                    ? "Choose a screenshot or image of the code. You can also drag an image here."
                    : "Choose a screenshot or photo of the code.")
            }
        }
        .navigationTitle("Add Shared Key")
        .disabled(viewModel.isReadingImage)
        .onDisappear { viewModel.stopScanning() }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            photoItem = nil
            Task { await loadPhoto(item) }
        }
        .fileImporter(isPresented: $showFileImporter, allowedContentTypes: [.image]) { result in
            if case .success(let url) = result {
                Task { await viewModel.handleImageFile(url) }
            }
        }
        .dropDestination(for: Data.self) { items, _ in
            guard let data = items.first else { return false }
            Task { await viewModel.handleImageData(data) }
            return true
        }
        .sheet(item: $viewModel.payloadToConfirm, onDismiss: closeIfFinished) { payload in
            ConfirmSharedKeyView(payload: payload) { didFinish = true }
        }
    }

    @ViewBuilder
    private var chooseImageButton: some View {
        if isMac {
            Button {
                showFileImporter = true
            } label: {
                Label("Choose Image…", systemImage: "photo")
            }
        } else {
            PhotosPicker(selection: $photoItem, matching: .images) {
                Label("Choose Image…", systemImage: "photo")
            }
        }
    }

    private func loadPhoto(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self) else {
            viewModel.error = .imageUnreadable
            return
        }
        await viewModel.handleImageData(data)
    }

    private func closeIfFinished() {
        if didFinish {
            dismiss()
        }
    }
}

/// The live scanner, or the button that starts it.
private struct SharedKeyScanSection: View {
    let viewModel: AddSharedKeyViewModel

    var body: some View {
        Section {
            if viewModel.isScanning {
                QRScannerView(
                    onScan: { viewModel.handleScanned($0) },
                    onStartFailure: { viewModel.scannerFailedToStart() }
                )
                    .frame(height: 320)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
                    .listRowInsets(EdgeInsets())
                    .accessibilityLabel("Camera viewfinder")

                if let hint = viewModel.scanHint {
                    Text(hint).foregroundStyle(.secondary)
                }
                Button("Stop Scanning") { viewModel.stopScanning() }
            } else {
                Button {
                    Task { await viewModel.startScanning() }
                } label: {
                    Label("Scan QR Code", systemImage: "qrcode.viewfinder")
                }
            }
        } footer: {
            Text("Point the camera at the code on the other person's screen.")
        }
    }
}

/// What went wrong, with a way to fix camera access when it's been turned off.
private struct SharedKeyErrorRows: View {
    @Environment(\.openURL) private var openURL
    let error: SharedKeyError

    var body: some View {
        Label(error.errorDescription ?? "Something went wrong.", systemImage: "exclamationmark.circle")
            .foregroundStyle(.red)
        if error == .cameraPermissionDenied {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    openURL(url)
                }
            }
        }
    }
}

#if DEBUG
#Preview {
    NavigationStack {
        AddSharedKeyView(viewModel: AddSharedKeyViewModel(canScanLive: false))
    }
    .environment(SharedKeyCoordinator())
}
#endif
