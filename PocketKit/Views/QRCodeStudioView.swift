//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var exportSize: CGFloat = 1024

    var body: some View {
        VStack(spacing: 0) {
            // Top Mode Selector
            Picker("", selection: $viewModel.selectedType) {
                ForEach(QRType.allCases) { type in
                    Label(type.rawValue, systemImage: type.icon).tag(type)
                }
            }
            .pickerStyle(.segmented)
            .padding()
            .background(Color(nsColor: .windowBackgroundColor))

            Divider()

            HStack(spacing: 0) {
                // Configuration controls
                ScrollView {
                    VStack(alignment: .leading, spacing: 20) {
                        // Dynamic Content Card based on Mode
                        VStack(alignment: .leading, spacing: 12) {
                            Label("Content", systemImage: "pencil.and.outline")
                                .font(.headline)

                            switch viewModel.selectedType {
                            case .urlText:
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

                            case .wifi:
                                VStack(spacing: 10) {
                                    TextField("Network Name (SSID)", text: $viewModel.wifiSSID)
                                    SecureField("Password", text: $viewModel.wifiPassword)

                                    HStack {
                                        Picker("Encryption", selection: $viewModel.wifiEncryption) {
                                            Text("WPA/WPA2").tag("WPA/WPA2")
                                            Text("WEP").tag("WEP")
                                            Text("None").tag("None")
                                        }
                                        Toggle("Hidden", isOn: $viewModel.wifiIsHidden)
                                            .toggleStyle(.checkbox)
                                    }
                                }
                                .textFieldStyle(.roundedBorder)

                            case .vcard:
                                VStack(spacing: 10) {
                                    TextField("Full Name", text: $viewModel.contactName)
                                    TextField("Phone", text: $viewModel.contactPhone)
                                    TextField("Email", text: $viewModel.contactEmail)
                                    TextField("Website", text: $viewModel.contactWebsite)
                                }
                                .textFieldStyle(.roundedBorder)
                            }
                        }
                        .macOSCardStyle()

                        // Customization Card
                        VStack(alignment: .leading, spacing: 16) {
                            Label("Appearance", systemImage: "paintpalette")
                                .font(.headline)

                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Foreground").font(.caption).foregroundColor(.secondary)
                                    ColorPicker("", selection: $viewModel.foregroundColor).labelsHidden()
                                }
                                Spacer()
                                VStack(alignment: .leading) {
                                    Text("Background").font(.caption).foregroundColor(.secondary)
                                    ColorPicker("", selection: $viewModel.backgroundColor).labelsHidden()
                                }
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
                .frame(minWidth: 320, maxWidth: 400)

                Divider()

                // Preview Area
                VStack(spacing: 24) {
                    Spacer()

                    ZStack {
                        // Dot Grid Background
                        Canvas { context, size in
                            let dotSize: CGFloat = 2
                            let spacing: CGFloat = 20
                            for x in stride(from: 0, through: size.width, by: spacing) {
                                for y in stride(from: 0, through: size.height, by: spacing) {
                                    context.fill(Path(ellipseIn: CGRect(x: x, y: y, width: dotSize, height: dotSize)), with: .color(.primary.opacity(0.05)))
                                }
                            }
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)

                        if let qrImage = viewModel.qrImage {
                            VStack(spacing: 16) {
                                Image(nsImage: qrImage)
                                    .interpolation(.none)
                                    .resizable()
                                    .scaledToFit()
                                    .frame(maxWidth: 300, maxHeight: 300)
                                    .padding(32)
                                    .background(Color.white)
                                    .cornerRadius(14)
                                    .shadow(color: .black.opacity(0.15), radius: 20, x: 0, y: 10)

                                Text(viewModel.selectedType.rawValue)
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 4)
                                    .background(.secondary.opacity(0.1))
                                    .cornerRadius(4)
                            }
                        } else {
                            ContentUnavailableView("No Content", systemImage: "qrcode", description: Text("Configure settings to generate a QR code"))
                        }
                    }

                    Spacer()

                    // Actions Card
                    if viewModel.qrImage != nil {
                        VStack(spacing: 12) {
                            CopyButton(textToCopy: nil, imageToCopy: viewModel.qrImage, label: "Copy Image")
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
                .background(Color(nsColor: .controlBackgroundColor).opacity(0.5))
            }
        }
    }
}

#Preview {
    QRCodeStudioView()
}
