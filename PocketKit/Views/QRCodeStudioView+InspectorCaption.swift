//
//  QRCodeStudioView+InspectorCaption.swift
//  PocketKit
//
//  Caption tab content, text input, position/font/weight/size/custom color
//  controls, moved verbatim from QRCodeStudioView+Inspector.swift
//  (behavior unchanged).
//

import SwiftUI

extension QRCodeStudioView.StudioInspectorCard {
    // MARK: - Caption Tab Content (Label Text, Position, Typeface, Weight, Size)

    var captionTabContent: some View {
        let isCaptionActive = viewModel.hasActiveCaption
        let captionPointSize = Int((viewModel.outputDimension * viewModel.captionSize).rounded())
        let isAtCharacterLimit = viewModel.captionText.count >= QRCodeViewModel.maxCaptionLength

        return VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
            // Label Text Input + Character Counter + Inline Clear Button
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Label Text")
                        .font(.caption)
                        .foregroundColor(.secondary)

                    Spacer()

                    Text("\(viewModel.captionText.count)/\(QRCodeViewModel.maxCaptionLength)")
                        .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                        .foregroundColor(isAtCharacterLimit ? .orange : .secondary)
                }

                HStack(spacing: 6) {
                    TextField("Optional label (e.g., Scan to Connect)", text: $viewModel.captionText)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.regular)
                        .accessibilityLabel("QR code caption text")

                    if !viewModel.captionText.isEmpty {
                        Button("Clear") {
                            viewModel.clearCaption()
                        }
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Clear caption text")
                    }
                }
            }

            Divider()

            // Caption Formatting Controls (softly dimmed when caption text is empty)
            VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
                // Position: Bottom | Top
                HStack(alignment: .center, spacing: 10) {
                    Text("Position")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    LiquidGlassSegmentedControl(
                        selection: discreteStyleBinding(
                            \.captionPosition,
                            actionName: "Caption Position"
                        ),
                        items: QRCaptionPosition.allCases,
                        controlSize: .regular,
                        label: { $0.label }
                    )
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Caption position")
                }

                // Typeface & Weight (Clean 2-Column Picker Row)
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Font")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Picker(
                            "Font",
                            selection: discreteStyleBinding(
                                \.captionFontStyle,
                                actionName: "Caption Font"
                            )
                        ) {
                            ForEach(QRCaptionFontStyle.allCases) { style in
                                Text(style.label).tag(style)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Caption font style")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Weight")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Picker(
                            "Weight",
                            selection: discreteStyleBinding(
                                \.captionWeight,
                                actionName: "Caption Weight"
                            )
                        ) {
                            ForEach(QRCaptionWeight.allCases) { weight in
                                Text(weight.label).tag(weight)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Caption font weight")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Optional Custom Caption Color Switch + Inline ColorPicker
                HStack(alignment: .center, spacing: 10) {
                    Toggle(
                        "Custom Color",
                        isOn: discreteStyleBinding(
                            \.useCustomCaptionColor,
                            actionName: "Caption Color"
                        )
                    )
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .font(.caption)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Use custom caption color")

                    Spacer(minLength: 4)

                    if viewModel.useCustomCaptionColor {
                        ColorPicker(
                            "Caption Color",
                            selection: coalescedColorBinding(
                                \.captionColor,
                                key: "captionColor",
                                actionName: "Caption Color"
                            )
                        )
                        .labelsHidden()
                        .controlSize(.small)
                        .accessibilityLabel("Caption text color")
                    } else {
                        Text("Matches Foreground")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                // Proportional Size Slider (Small to Large)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Size")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(captionPointSize) pt")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    HStack(spacing: 8) {
                        Text("Small")
                            .font(.caption2)
                            .foregroundColor(.secondary)

                        Slider(
                            value: $viewModel.captionSize,
                            in: QRStyleOptions.captionSizeRange,
                            onEditingChanged: { isEditing in
                                if isEditing {
                                    viewModel.beginStyleTransaction(actionName: "Caption Size")
                                } else {
                                    viewModel.endStyleTransaction()
                                }
                            }
                        )
                        .controlSize(.small)
                        .accessibilityLabel("Caption size")
                        .accessibilityValue("\(captionPointSize) points")

                        Text("Large")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .disabled(!isCaptionActive)
            .opacity(isCaptionActive ? 1.0 : 0.45)
        }
    }
}
