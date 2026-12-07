//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var exportSize: CGFloat = 1024

    var body: some View {
        HStack(spacing: 0) {
            // Configuration controls
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("QR Code Studio")
                        .font(.title2)
                        .fontWeight(.bold)
                        .padding(.bottom, 8)

                    // Content Card
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Content", systemImage: "pencil.and.outline")
                            .font(.headline)
                        TextField("Enter text or URL", text: $viewModel.inputText, axis: .vertical)
                            .lineLimit(3...6)
                            .textFieldStyle(.plain)
                            .padding(8)
                            .background(Color(nsColor: .textBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .stroke(Color.primary.opacity(0.1), lineWidth: 1)
                            )
                    }
                    .macOSCardStyle()

                    // Customization Card
                    VStack(alignment: .leading, spacing: 16) {
                        Label("Appearance", systemImage: "paintpalette")
                            .font(.headline)

                        VStack(spacing: 12) {
                            ColorPicker("Foreground", selection: $viewModel.foregroundColor)
                            ColorPicker("Background", selection: $viewModel.backgroundColor)
                        }

                        Divider()

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Error Correction")
                                .font(.subheadline)
                                .foregroundColor(.secondary)
                            Picker("", selection: $viewModel.correctionLevel) {
                                ForEach(QRCorrectionLevel.allCases) { level in
                                    Text(level.label).tag(level)
                                }
                            }
                            .labelsHidden()
                            .pickerStyle(.menu)
                        }
                    }
                    .macOSCardStyle()

                    // Export Settings Card
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Export Size", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(.headline)

                        Picker("", selection: $exportSize) {
                            Text("512 px").tag(CGFloat(512))
                            Text("1024 px").tag(CGFloat(1024))
                            Text("2048 px").tag(CGFloat(2048))
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .onChange(of: exportSize) { oldValue, newValue in
                            viewModel.outputDimension = newValue
                            viewModel.generateQRCode()
                        }
                    }
                    .macOSCardStyle()
                }
                .padding()
            }
            .frame(minWidth: 300, maxWidth: 400)

            Divider()

            // Preview Area
            VStack(spacing: 24) {
                Spacer()

                if let qrImage = viewModel.qrImage {
                    VStack(spacing: 0) {
                        // QR Code with quiet zone
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 300, maxHeight: 300)
                            .padding(32) // White quiet-zone padding
                            .background(Color.white)
                            .cornerRadius(8)
                            .elevatedCardStyle()
                    }
                } else {
                    ContentUnavailableView("No Content", systemImage: "qrcode", description: Text("Enter text or URL to generate a QR code"))
                }

                Spacer()

                // Actions Card
                if viewModel.qrImage != nil {
                    VStack(spacing: 12) {
                        CopyButton(textToCopy: nil, imageToCopy: viewModel.qrImage, label: "Copy to Clipboard")
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)

                        HStack(spacing: 12) {
                            Button(action: {
                                viewModel.exportPNG()
                            }) {
                                Label("Save PNG...", systemImage: "square.and.arrow.down")
                                    .frame(maxWidth: .infinity)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.large)

                            if let pngData = viewModel.pngData {
                                ShareLink(
                                    item: pngData,
                                    preview: SharePreview("QR Code", image: Image(nsImage: viewModel.qrImage ?? NSImage()))
                                ) {
                                    Label("Share", systemImage: "square.and.arrow.up")
                                        .frame(maxWidth: .infinity)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.large)
                            }
                        }
                    }
                    .padding()
                    .frame(maxWidth: 400)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }
}

#Preview {
    QRCodeStudioView()
}
