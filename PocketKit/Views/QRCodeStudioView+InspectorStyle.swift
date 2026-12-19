//
//  QRCodeStudioView+InspectorStyle.swift
//  PocketKit
//
//  Style tab content, color/gradient/module/eye/EC controls, built-in presets,
//  My Presets list, and Save Style Preset popover, moved verbatim from
//  QRCodeStudioView+Inspector.swift (behavior unchanged).
//

import SwiftUI

extension QRCodeStudioView.StudioInspectorCard {
    // MARK: - Style Tab Content

    var styleTabContent: some View {
        VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
            // Foreground / Swap / Background Controls (prevent truncation at 960x600 with sidebar open)
            ViewThatFits(in: .horizontal) {
                colorControlsRow(compact: false)
                colorControlsRow(compact: true)
            }

            // 4 Color Presets (Compact 2x2 Grid)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)],
                spacing: 6
            ) {
                ForEach(QRPreset.presets) { preset in
                    Button {
                        viewModel.performUndoableStyleMutation(actionName: "Color Preset") {
                            viewModel.foregroundColor = preset.foreground
                            viewModel.backgroundColor = preset.background
                        }
                    } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 4)
                                .fill(preset.foreground)
                                .frame(width: 14, height: 14)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                                )

                            Text(preset.name)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 6)
                        .background(adaptiveCardBackground)
                        .cornerRadius(6)
                        .overlay(
                            RoundedRectangle(cornerRadius: 6)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apply \(preset.name) color preset")
                }
            }

            // Compact User-Saved Custom Style Presets ("My Presets")
            myPresetsSection

            // Compact Surface & Gradient Toggles
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    transparentBackgroundToggle
                    Spacer(minLength: 4)
                    foregroundGradientToggle
                }

                VStack(alignment: .leading, spacing: 6) {
                    transparentBackgroundToggle
                    foregroundGradientToggle
                }
            }

            // Conditional Gradient Controls (only shown when Foreground Gradient is ON)
            if viewModel.useGradient {
                HStack(spacing: 10) {
                    ColorPicker(
                        "End Color",
                        selection: coalescedColorBinding(
                            \.gradientEndColor,
                            key: "gradientEndColor",
                            actionName: "Gradient Color"
                        )
                    )
                    .lineLimit(1)
                    .accessibilityLabel("Gradient end color")

                    Spacer(minLength: 6)

                    HStack(spacing: 6) {
                        Text("Direction")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Picker(
                            "Direction",
                            selection: discreteStyleBinding(
                                \.gradientDirection,
                                actionName: "Gradient Direction"
                            )
                        ) {
                            ForEach(QRGradientDirection.allCases) { direction in
                                Text(direction.label).tag(direction)
                            }
                        }
                        .pickerStyle(.menu)
                        .labelsHidden()
                        .controlSize(.small)
                        .frame(width: 98)
                        .accessibilityLabel("Gradient direction")
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(6)
                .overlay(
                    RoundedRectangle(cornerRadius: 6)
                        .strokeBorder(
                            colorScheme == .light ? Color.black.opacity(0.22) : adaptiveBorderColor.opacity(0.65),
                            lineWidth: 1
                        )
                )
            }

            // Compact 2-Column / Stacked Inline Shape Selectors (Modules & Eyes)
            ViewThatFits(in: .horizontal) {
                shapeSelectorsRow(layout: .twoColumnRegular)
                shapeSelectorsRow(layout: .stackedInlineRegular)
                shapeSelectorsRow(layout: .stackedInlineSmall)
            }

            // Quiet Zone (Margin) & Error Correction (Compact 2-Column Row)
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Quiet Zone (Margin): \(viewModel.margin, specifier: "%.0f")")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Slider(
                        value: $viewModel.margin,
                        in: 0...8,
                        step: 1,
                        onEditingChanged: { isEditing in
                            if isEditing {
                                viewModel.beginStyleTransaction(actionName: "Quiet Zone")
                            } else {
                                viewModel.endStyleTransaction()
                            }
                        }
                    )
                    .controlSize(.small)
                    .accessibilityLabel("Quiet zone margin")
                    .accessibilityValue("\(viewModel.margin, specifier: "%.0f") modules")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Error Correction")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Picker(
                        "",
                        selection: discreteStyleBinding(
                            \.correctionLevel,
                            actionName: "Error Correction"
                        )
                    ) {
                        ForEach(QRCorrectionLevel.allCases) { Text($0.label).tag($0) }
                    }
                    .labelsHidden()
                    .controlSize(.small)
                    .disabled(viewModel.isErrorCorrectionLocked)
                    .help(viewModel.isErrorCorrectionLocked ? "Auto-boosted to High (30%) while center mark is active" : "")
                    .accessibilityLabel("Error correction level")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Custom Style Presets Section ("My Presets")

    private var myPresetsSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .center, spacing: 8) {
                Text("My Presets")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    viewModel.presentSavePresetSheet()
                } label: {
                    Label("Save Style", systemImage: "plus")
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                }
                .labelStyle(.titleAndIcon)
                .controlSize(.small)
                .fixedSize(horizontal: true, vertical: false)
                .help("Save current QR colors, shapes, and logo as a reusable preset (⌥⌘S)")
                .accessibilityLabel("Save current style as preset")
                .popover(isPresented: $isSavePresetPopoverPresented, arrowEdge: .bottom) {
                    QRSaveStylePresetPopoverView(
                        onSave: { name, includeCenterMark in
                            viewModel.saveCurrentStyleAsPreset(
                                name: name,
                                includeCenterMark: includeCenterMark
                            )
                        },
                        onDismiss: {
                            isSavePresetPopoverPresented = false
                            viewModel.isSavePresetSheetPresented = false
                        }
                    )
                }
            }

            if viewModel.customPresets.isEmpty {
                Text("Save your current colors, shapes, and logo to reuse anytime.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(viewModel.customPresets) { preset in
                            customPresetPill(preset)
                        }
                    }
                    .padding(.vertical, 1)
                }
            }
        }
    }

    private func customPresetPill(_ preset: QRStylePreset) -> some View {
        Button {
            viewModel.applyCustomPreset(preset)
        } label: {
            HStack(spacing: 6) {
                presetSwatch(for: preset.snapshot)

                Text(preset.name)
                    .font(.caption)
                    .lineLimit(1)

                if preset.hasIncludedCenterMarkIndicator {
                    Image(
                        systemName: preset.snapshot.centerMark.type == .image
                            ? "photo"
                            : "star.square"
                    )
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(adaptiveCardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .help("Click to apply • Right-click to rename or delete")
        .accessibilityLabel("Apply custom preset \(preset.name)")
        .contextMenu {
            Button("Apply Preset") {
                viewModel.applyCustomPreset(preset)
            }

            Button("Rename...") {
                renameDraft = preset.name
                renamingPreset = preset
            }

            Divider()

            Button("Delete...", role: .destructive) {
                presetPendingDeletion = preset
            }
        }
    }

    @ViewBuilder
    private func presetSwatch(for snapshot: QRDesignSnapshot) -> some View {
        let swatchShape = RoundedRectangle(cornerRadius: 4)
        if snapshot.useGradient {
            let points = gradientPoints(for: snapshot.gradientDirection)
            swatchShape
                .fill(
                    LinearGradient(
                        colors: [
                            snapshot.foregroundColor.color,
                            snapshot.gradientEndColor.color
                        ],
                        startPoint: points.start,
                        endPoint: points.end
                    )
                )
                .frame(width: 14, height: 14)
                .overlay(
                    swatchShape
                        .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                )
        } else {
            swatchShape
                .fill(snapshot.foregroundColor.color)
                .frame(width: 14, height: 14)
                .overlay(
                    swatchShape
                        .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                )
        }
    }

    private func gradientPoints(for direction: QRGradientDirection) -> (start: UnitPoint, end: UnitPoint) {
        switch direction {
        case .diagonal: return (.topLeading, .bottomTrailing)
        case .horizontal: return (.leading, .trailing)
        case .vertical: return (.top, .bottom)
        }
    }

    private func colorControlsRow(compact: Bool) -> some View {
        HStack(spacing: compact ? 3 : 4) {
            ColorPicker(
                "Foreground",
                selection: coalescedColorBinding(
                    \.foregroundColor,
                    key: "foregroundColor",
                    actionName: "Foreground Color"
                )
            )
            .font(compact ? .caption : .subheadline)
            .controlSize(.small)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("QR code foreground color")

            Spacer(minLength: 2)

            Button("Swap") {
                viewModel.performUndoableStyleMutation(actionName: "Swap Colors") {
                    viewModel.swapColors()
                }
            }
            .controlSize(.small)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isTransparentBackground)
            .accessibilityLabel("Swap foreground and background colors")

            Spacer(minLength: 2)

            ColorPicker(
                "Background",
                selection: coalescedColorBinding(
                    \.backgroundColor,
                    key: "backgroundColor",
                    actionName: "Background Color"
                )
            )
            .font(compact ? .caption : .subheadline)
            .controlSize(.small)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isTransparentBackground)
            .opacity(viewModel.isTransparentBackground ? 0.45 : 1.0)
            .help(viewModel.isTransparentBackground ? "Disabled while Transparent Background is enabled" : "")
            .accessibilityLabel("QR code background color")
        }
    }

    private var transparentBackgroundToggle: some View {
        Toggle(
            "Transparent BG",
            isOn: discreteStyleBinding(
                \.isTransparentBackground,
                actionName: "Transparent Background"
            )
        )
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.caption)
        .fixedSize(horizontal: true, vertical: false)
        .help("Render QR code with a transparent background")
        .accessibilityLabel("Transparent background")
    }

    private var foregroundGradientToggle: some View {
        Toggle(
            "Gradient",
            isOn: discreteStyleBinding(
                \.useGradient,
                actionName: "Gradient"
            )
        )
        .toggleStyle(.switch)
        .controlSize(.small)
        .font(.caption)
        .fixedSize(horizontal: true, vertical: false)
        .help("Apply a linear gradient to the QR code foreground")
        .accessibilityLabel("Foreground gradient")
    }

    private enum ShapeSelectorLayout {
        case twoColumnRegular
        case stackedInlineRegular
        case stackedInlineSmall
    }

    @ViewBuilder
    private func shapeSelectorsRow(layout: ShapeSelectorLayout) -> some View {
        let moduleBinding = discreteStyleBinding(
            \.moduleStyle,
            actionName: "Module Style"
        )
        let eyeBinding = discreteStyleBinding(
            \.finderEyeStyle,
            actionName: "Eye Style"
        )

        switch layout {
        case .twoColumnRegular:
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Modules")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    LiquidGlassSegmentedControl(
                        selection: moduleBinding,
                        items: QRModuleStyle.allCases,
                        controlSize: .regular,
                        label: { $0.label }
                    )
                    .frame(minWidth: 216)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Module style")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                VStack(alignment: .leading, spacing: 4) {
                    Text("Eyes")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    LiquidGlassSegmentedControl(
                        selection: eyeBinding,
                        items: QRFinderEyeStyle.allCases,
                        controlSize: .regular,
                        label: { $0.label }
                    )
                    .frame(minWidth: 216)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Finder eye style")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

        case .stackedInlineRegular, .stackedInlineSmall:
            let controlSize: ControlSize = (layout == .stackedInlineRegular) ? .regular : .small
            let segmentMinWidth: CGFloat = (layout == .stackedInlineRegular) ? 216 : 188

            VStack(alignment: .leading, spacing: isCompactHeight ? 7 : 8) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Modules")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 6)

                    LiquidGlassSegmentedControl(
                        selection: moduleBinding,
                        items: QRModuleStyle.allCases,
                        controlSize: controlSize,
                        label: { $0.label }
                    )
                    .frame(minWidth: segmentMinWidth)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Module style")
                }

                HStack(alignment: .center, spacing: 8) {
                    Text("Eyes")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)

                    Spacer(minLength: 6)

                    LiquidGlassSegmentedControl(
                        selection: eyeBinding,
                        items: QRFinderEyeStyle.allCases,
                        controlSize: controlSize,
                        label: { $0.label }
                    )
                    .frame(minWidth: segmentMinWidth)
                    .fixedSize(horizontal: true, vertical: false)
                    .accessibilityLabel("Finder eye style")
                }
            }
        }
    }
}

// MARK: - Save Style Preset Popover

private struct QRSaveStylePresetPopoverView: View {
    let onSave: (String, Bool) -> Void
    let onDismiss: () -> Void

    @State private var presetName: String = ""
    @State private var includeCenterMark: Bool = true
    @FocusState private var isNameFieldFocused: Bool

    private var trimmedName: String {
        presetName.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Save Style Preset")
                .font(.headline)

            TextField("e.g. Brand Dark, Print Minimal", text: $presetName)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFieldFocused)
                .onSubmit {
                    submit()
                }
                .accessibilityLabel("Style preset name")

            Toggle("Include Logo / Center Mark", isOn: $includeCenterMark)
                .toggleStyle(.switch)
                .controlSize(.small)
                .font(.caption)
                .accessibilityLabel("Include logo or center mark")

            HStack(spacing: 8) {
                Spacer()

                Button("Cancel") {
                    onDismiss()
                }
                .keyboardShortcut(.cancelAction)
                .controlSize(.small)

                Button("Save") {
                    submit()
                }
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled(trimmedName.isEmpty)
            }
        }
        .padding(14)
        .frame(width: 280)
        .onAppear {
            isNameFieldFocused = true
        }
    }

    private func submit() {
        guard !trimmedName.isEmpty else { return }
        onSave(trimmedName, includeCenterMark)
        onDismiss()
    }
}
