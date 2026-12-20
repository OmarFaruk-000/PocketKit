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

        return VStack(alignment: .leading, spacing: isCompactHeight ? 11 : 13) {
            // Label Text Input + Character Counter + Inline Clear Button
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Label Text")
                        .font(PocketTypography.fieldLabel)
                        .foregroundColor(.secondary)

                    Spacer()

                    Text("\(viewModel.captionText.count)/\(QRCodeViewModel.maxCaptionLength)")
                        .font(PocketTypography.monoMeta)
                        .foregroundColor(isAtCharacterLimit ? .orange : .secondary)
                }

                HStack(spacing: 8) {
                    TextField("Optional label (e.g., Scan to Connect)", text: $viewModel.captionText)
                        .font(PocketTypography.control)
                        .textFieldStyle(.roundedBorder)
                        .controlSize(.regular)
                        .accessibilityLabel("QR code caption text")

                    if !viewModel.captionText.isEmpty {
                        Button("Clear") {
                            viewModel.clearCaption()
                        }
                        .font(PocketTypography.controlMedium)
                        .controlSize(.regular)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Clear caption text")
                    }
                }
            }

            Divider()

            // Caption Formatting Controls (softly dimmed when caption text is empty)
            VStack(alignment: .leading, spacing: isCompactHeight ? 11 : 13) {
                // Position: Bottom | Top
                HStack(alignment: .center, spacing: 10) {
                    Text("Position")
                        .font(PocketTypography.fieldLabel)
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
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Font")
                            .font(PocketTypography.fieldLabel)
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
                        .controlSize(.regular)
                        .accessibilityLabel("Caption font style")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Weight")
                            .font(PocketTypography.fieldLabel)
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
                        .controlSize(.regular)
                        .accessibilityLabel("Caption font weight")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                // Optional Custom Caption Color Switch + Inline ColorPicker
                HStack(alignment: .center, spacing: 10) {
                    Toggle(
                        isOn: discreteStyleBinding(
                            \.useCustomCaptionColor,
                            actionName: "Caption Color"
                        )
                    ) {
                        Text("Custom Color")
                            .font(PocketTypography.fieldLabel)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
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
                        .controlSize(.regular)
                        .accessibilityLabel("Caption text color")
                    } else {
                        Text("Matches Foreground")
                            .font(PocketTypography.helper)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                    }
                }

                // Proportional Size Slider (Small to Large)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Size")
                            .font(PocketTypography.fieldLabel)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(captionPointSize) pt")
                            .font(PocketTypography.monoMeta)
                            .foregroundColor(.secondary)
                    }

                    HStack(spacing: 8) {
                        Text("Small")
                            .font(PocketTypography.helper)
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
                        .controlSize(.regular)
                        .accessibilityLabel("Caption size")
                        .accessibilityValue("\(captionPointSize) points")

                        Text("Large")
                            .font(PocketTypography.helper)
                            .foregroundColor(.secondary)
                    }
                }
            }
            .disabled(!isCaptionActive)
            .opacity(isCaptionActive ? 1.0 : 0.45)
        }
    }
}
