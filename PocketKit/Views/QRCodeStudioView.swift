//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var copied: Bool = false

    var body: some View {
        HSplitView {
            // Configuration controls
            VStack(alignment: .leading, spacing: 20) {
                Text("QR Code Studio")
                    .font(.title2)
                    .fontWeight(.bold)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Content")
                        .font(.headline)
                    TextField("Enter text or URL", text: $viewModel.inputText, axis: .vertical)
                        .lineLimit(3...6)
                        .textFieldStyle(.roundedBorder)
                }

                Divider()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Customization")
                        .font(.headline)

                    HStack {
                        ColorPicker("Foreground", selection: $viewModel.foregroundColor)
                        Spacer()
                        ColorPicker("Background", selection: $viewModel.backgroundColor)
                    }

                    Picker("Error Correction", selection: $viewModel.correctionLevel) {
                        ForEach(QRCorrectionLevel.allCases) { level in
                            Text(level.label).tag(level)
                        }
                    }
                    .pickerStyle(.menu)
                }

                Spacer()

                // Actions
                VStack(spacing: 10) {
                    Button(action: {
                        viewModel.copyToClipboard()
                        copied = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                            copied = false
                        }
                    }) {
                        HStack {
                            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            Text(copied ? "Copied!" : "Copy to Clipboard")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(viewModel.qrImage == nil)

                    HStack {
                        Button(action: {
                            viewModel.exportPNG()
                        }) {
                            Label("Save PNG...", systemImage: "square.and.arrow.down")
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        .disabled(viewModel.qrImage == nil)

                        if let pngData = viewModel.pngData {
                            ShareLink(
                                item: pngData,
                                preview: SharePreview("QR Code", image: Image(nsImage: viewModel.qrImage ?? NSImage()))
                            ) {
                                Label("Share", systemImage: "square.and.arrow.up")
                            }
                            .buttonStyle(.bordered)
                        }
                    }
                }
            }
            .padding()
            .frame(minWidth: 260, maxWidth: 350, maxHeight: .infinity)

            // Preview Area
            VStack {
                Spacer()
                if let qrImage = viewModel.qrImage {
                    Image(nsImage: qrImage)
                        .interpolation(.none)
                        .resizable()
                        .scaledToFit()
                        .frame(maxWidth: 320, maxHeight: 320)
                        .padding(24)
                        .background(
                            RoundedRectangle(cornerRadius: 12)
                                .fill(Color(nsColor: .controlBackgroundColor))
                                .shadow(color: .black.opacity(0.1), radius: 8, x: 0, y: 4)
                        )
                } else {
                    ContentUnavailableView("No Content", systemImage: "qrcode", description: Text("Enter text or URL to generate a QR code"))
                }
                Spacer()
            }
            .frame(minWidth: 350, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

#Preview {
    QRCodeStudioView()
}
