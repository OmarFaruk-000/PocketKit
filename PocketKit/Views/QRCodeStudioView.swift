//
//  QRCodeStudioView.swift
//  PocketKit
//

import SwiftUI
import UniformTypeIdentifiers

struct QRCodeStudioView: View {
    @State private var viewModel = QRCodeViewModel()
    @State private var exportSize: CGFloat = 1024

    var body: some View {
        HStack(spacing: 0) {
            // Left Configuration Column
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header & Mode Switcher
                    VStack(alignment: .leading, spacing: 12) {
                        Text("QR Code Studio")
                            .font(.system(size: 20, weight: .bold, design: .rounded))
                            .padding(.horizontal, 24)

                        HStack {
                            Spacer()
                            Button("Sample") {
                                viewModel.applySample()
                            }
                            .controlSize(.small)
                        }
                        .padding(.trailing, 24)

                        Picker("", selection: $viewModel.selectedType) {
                            ForEach(QRType.allCases) { type in
                                Text(type.rawValue).tag(type)
                            }
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, 24)
                    }
                    .padding(.top, 16)
                    .frame(maxWidth: .infinity, alignment: .leading)

                    // Dynamic Input Card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Content")
                            .font(.headline)
                            .padding(.horizontal, 24)

                        switch viewModel.selectedType {
                        case .urlText:
                            VStack(spacing: 8) {
                                TextEditor(text: $viewModel.inputText)
                                    .frame(height: 96)
                                    .textFieldStyle(.plain)
                                    .padding(8)
                                    .background(Color(nsColor: .textBackgroundColor))
                                    .cornerRadius(8)

                                HStack {
                                    Button("Clear") { viewModel.inputText = "" }
                                    Spacer()
                                    Button("Paste") {
                                        if let clipboard = NSPasteboard.general.string(forType: .string) {
                                            viewModel.inputText = clipboard
                                        }
                                    }
                                }
                            }
                            .padding(.horizontal, 24)

                        case .wifi:
                            VStack(spacing: 8) {
                                TextField("Network Name (SSID)", text: $viewModel.wifiSSID)
                                SecureField("Password", text: $viewModel.wifiPassword)
                                Picker("Security", selection: $viewModel.wifiEncryption) {
                                    ForEach(QRType.wifi.encryptionOptions, id: \.self) { Text($0).tag($0) }
                                }
                                Toggle("Hidden Network", isOn: $viewModel.wifiIsHidden)
                            }
                            .textFieldStyle(.roundedBorder)
                            .padding(.horizontal, 24)

                        case .vcard:
                            VStack(spacing: 8) {
                                TextField("Full Name", text: $viewModel.contactName)
                                TextField("Organization", text: .constant("")) // Needs ViewModel update
                                TextField("Phone", text: $viewModel.contactPhone)
                                TextField("Email", text: $viewModel.contactEmail)
                                TextField("Website", text: $viewModel.contactWebsite)
                            }
                            .textFieldStyle(.roundedBorder)
                            .padding(.horizontal, 24)
                        }
                    }

                    // Appearance Card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Appearance & Branding")
                            .font(.headline)
                            .padding(.horizontal, 18)

                        HStack {
                            ColorPicker("Foreground", selection: $viewModel.foregroundColor)
                            Spacer()
                            ColorPicker("Background", selection: $viewModel.backgroundColor)
                        }
                        .padding(.horizontal, 18)

                        // Color Presets (2x2 Grid)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach(QRPreset.presets) { preset in
                                Button(action: {
                                    viewModel.foregroundColor = preset.foreground
                                    viewModel.backgroundColor = preset.background
                                }) {
                                    HStack {
                                        Rectangle().fill(preset.foreground).frame(width: 16, height: 16)
                                        Text(preset.name).font(.caption)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(8)
                                    .background(Color(nsColor: .controlBackgroundColor))
                                    .cornerRadius(6)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, 18)

                        // Quiet Zone
                        VStack(alignment: .leading) {
                            Text("Quiet Zone (Margin): \(viewModel.margin, specifier: "%.0f")")
                                .font(.caption)
                            Slider(value: $viewModel.margin, in: 0...4, step: 1)
                        }
                        .padding(.horizontal, 18)

                        // Logo
                        HStack {
                            Text("Logo")
                            Spacer()
                            if let logo = viewModel.logo {
                                Text("Selected").font(.caption).foregroundColor(.secondary)
                                Button("Remove") { viewModel.removeLogo() }.controlSize(.small)
                            } else {
                                Button("Choose Logo...") { viewModel.selectLogo() }.controlSize(.small)
                            }
                        }
                        .padding(.horizontal, 18)

                        // Correction Level
                        VStack(alignment: .leading) {
                            Text("Error Correction")
                                .font(.caption)
                            Picker("", selection: $viewModel.correctionLevel) {
                                ForEach(QRCorrectionLevel.allCases) { Text($0.label).tag($0) }
                            }
                            .disabled(viewModel.logo != nil)
                        }
                        .padding(.horizontal, 18)
                    }

                    // Export Resolution Card
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Export Resolution")
                            .font(.headline)
                            .padding(.horizontal, 18)

                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                            ForEach([512, 1024, 2048, 4096], id: \.self) { size in
                                Button("\(size) px") {
                                    exportSize = CGFloat(size)
                                    viewModel.outputDimension = CGFloat(size)
                                    viewModel.generateQRCode()
                                }
                                .controlSize(.regular)
                            }
                        }
                        .padding(.horizontal, 18)
                    }
                }
                .padding(.vertical, 16)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minWidth: 370, idealWidth: 410, maxWidth: 450)

            Divider()

            // Right Live Preview Canvas
            VStack(spacing: 24) {
                Spacer()

                if let qrImage = viewModel.qrImage {
                    VStack(spacing: 16) {
                        Image(nsImage: qrImage)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 300, maxHeight: 300)
                            .padding(24)
                            .background(Color.white)
                            .cornerRadius(14)
                            .shadow(color: .black.opacity(0.1), radius: 10)

                        Text("Scan Ready • High Contrast")
                            .font(.caption)
                            .padding(8)
                            .background(Color.green.opacity(0.1))
                            .foregroundColor(.green)
                            .cornerRadius(6)
                    }
                } else {
                    Text("Enter details to generate live QR")
                        .foregroundColor(.secondary)
                }

                // Action Buttons
                HStack {
                    Button("Copy Image") { viewModel.copyToClipboard() }
                    Button("Save PNG...") { viewModel.exportPNG() }
                    Button("Save SVG...") { viewModel.exportSVG() }
                }

                Spacer()
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(nsColor: .controlBackgroundColor).opacity(0.3))
        }
    }
}

#Preview {
    QRCodeStudioView()
}
