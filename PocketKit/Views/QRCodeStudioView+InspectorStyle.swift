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
        VStack(alignment: .leading, spacing: isCompactHeight ? 12 : 14) {
            // Foreground / Swap / Background Controls (prevent truncation at 960x600 with sidebar open)
            ViewThatFits(in: .horizontal) {
                colorControlsRow(compact: false)
                colorControlsRow(compact: true)
            }

            // 4 Color Presets (Spacious 2x2 Grid)
            LazyVGrid(
                columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                spacing: 8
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
                                .frame(width: 15, height: 15)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 4)
                                        .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                                )

                            Text(preset.name)
                                .font(PocketTypography.controlMedium)
                                .lineLimit(1)
                                .minimumScaleFactor(0.9)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .frame(minHeight: 34)
                        .padding(.horizontal, 10)
                        .background(adaptiveCardBackground)
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Apply \(preset.name) color preset")
                }
            }

            // User-Saved Custom Style Presets ("My Presets")
            myPresetsSection

            // Surface & Gradient Toggles
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    transparentBackgroundToggle
                    Spacer(minLength: 4)
                    foregroundGradientToggle
                }

                VStack(alignment: .leading, spacing: 8) {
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
                    .font(PocketTypography.fieldLabel)
                    .lineLimit(1)
                    .accessibilityLabel("Gradient end color")

                    Spacer(minLength: 6)

                    HStack(spacing: 8) {
                        Text("Direction")
                            .font(PocketTypography.fieldLabel)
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
                        .controlSize(.regular)
                        .frame(width: 106)
                        .accessibilityLabel("Gradient direction")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color(nsColor: .controlBackgroundColor))
                .cornerRadius(8)
                .overlay(
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(
                            colorScheme == .light ? Color.black.opacity(0.22) : adaptiveBorderColor.opacity(0.65),
                            lineWidth: 1
                        )
                )
            }

            // 2-Column / Stacked Inline Shape Selectors (Modules & Eyes)
            ViewThatFits(in: .horizontal) {
                shapeSelectorsRow(layout: .twoColumnRegular)
                shapeSelectorsRow(layout: .stackedInlineRegular)
                shapeSelectorsRow(layout: .stackedInlineSmall)
            }

            // Quiet Zone (Margin) & Error Correction (2-Column Row)
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Quiet Zone (Margin): \(viewModel.margin, specifier: "%.0f")")
                            .font(PocketTypography.fieldLabel)
                            .monospacedDigit()
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.9)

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
                        .controlSize(.regular)
                        .accessibilityLabel("Quiet zone margin")
                        .accessibilityValue("\(viewModel.margin, specifier: "%.0f") modules")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Error Correction")
                            .font(PocketTypography.fieldLabel)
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
                        .controlSize(.regular)
                        .disabled(viewModel.isErrorCorrectionLocked)
                        .help(viewModel.isErrorCorrectionLocked ? "Auto-boosted to High (30%) while center mark is active" : "")
                        .accessibilityLabel("Error correction level")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                if viewModel.margin < 2 {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Image(systemName: "exclamationmark.triangle")
                            .font(PocketTypography.meta)
                            .foregroundStyle(.orange)

                        Text("Quiet zone too small for some scanners — use 2+ on dark or printed surfaces.")
                            .font(PocketTypography.helper)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .transition(.opacity.combined(with: .move(edge: .top)))
                    .accessibilityElement(children: .combine)
                }
            }
            .animation(.easeInOut(duration: 0.18), value: viewModel.margin < 2)
        }
    }

    // MARK: - Custom Style Presets Section ("My Presets")

    private var myPresetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 8) {
                Text("My Presets")
                    .font(PocketTypography.sectionTitle)
                    .foregroundColor(.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                Button {
                    viewModel.presentSavePresetSheet()
                } label: {
                    Label("Save Style", systemImage: "plus")
                        .font(PocketTypography.fieldLabel)
                        .lineLimit(1)
                }
                .labelStyle(.titleAndIcon)
                .controlSize(.regular)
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
                    .font(PocketTypography.helper)
                    .foregroundColor(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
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
            HStack(spacing: 7) {
                presetSwatch(for: preset.snapshot)

                Text(preset.name)
                    .font(PocketTypography.controlMedium)
                    .lineLimit(1)

                if preset.hasIncludedCenterMarkIndicator {
                    Image(
                        systemName: preset.snapshot.centerMark.type == .image
                            ? "photo"
                            : "star.square"
                    )
                    .font(.system(size: 11, weight: .medium))
                    .foregroundColor(.secondary)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 32)
            .background(adaptiveCardBackground)
            .cornerRadius(7)
            .overlay(
                RoundedRectangle(cornerRadius: 7)
                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7))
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
                .frame(width: 15, height: 15)
                .overlay(
                    swatchShape
                        .strokeBorder(adaptiveBorderColor, lineWidth: 0.75)
                )
        } else {
            swatchShape
                .fill(snapshot.foregroundColor.color)
                .frame(width: 15, height: 15)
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
        HStack(spacing: compact ? 4 : 6) {
            ColorPicker(
                "Foreground",
                selection: coalescedColorBinding(
                    \.foregroundColor,
                    key: "foregroundColor",
                    actionName: "Foreground Color"
                )
            )
            .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
            .controlSize(compact ? .small : .regular)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("QR code foreground color")

            Spacer(minLength: 4)

            Button {
                viewModel.performUndoableStyleMutation(actionName: "Swap Colors") {
                    viewModel.swapColors()
                }
            } label: {
                Text("Swap")
                    .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
            }
            .controlSize(compact ? .small : .regular)
            .fixedSize(horizontal: true, vertical: false)
            .disabled(viewModel.isTransparentBackground)
            .accessibilityLabel("Swap foreground and background colors")

            Spacer(minLength: 4)

            ColorPicker(
                "Background",
                selection: coalescedColorBinding(
                    \.backgroundColor,
                    key: "backgroundColor",
                    actionName: "Background Color"
                )
            )
            .font(compact ? PocketTypography.meta : PocketTypography.fieldLabel)
            .controlSize(compact ? .small : .regular)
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
            isOn: discreteStyleBinding(
                \.isTransparentBackground,
                actionName: "Transparent Background"
            )
        ) {
            Text("Transparent BG")
                .font(PocketTypography.fieldLabel)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
        .fixedSize(horizontal: true, vertical: false)
        .help("Render QR code with a transparent background")
        .accessibilityLabel("Transparent background")
    }

    private var foregroundGradientToggle: some View {
        Toggle(
            isOn: discreteStyleBinding(
                \.useGradient,
                actionName: "Gradient"
            )
        ) {
            Text("Gradient")
                .font(PocketTypography.fieldLabel)
        }
        .toggleStyle(.switch)
        .controlSize(.small)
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
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Modules")
                        .font(PocketTypography.fieldLabel)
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

                VStack(alignment: .leading, spacing: 6) {
                    Text("Eyes")
                        .font(PocketTypography.fieldLabel)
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

            VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 10) {
                HStack(alignment: .center, spacing: 8) {
                    Text("Modules")
                        .font(PocketTypography.fieldLabel)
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
                        .font(PocketTypography.fieldLabel)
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Save Style Preset")
                .font(PocketTypography.cardTitle)

            TextField("e.g. Brand Dark, Print Minimal", text: $presetName)
                .font(PocketTypography.control)
                .textFieldStyle(.roundedBorder)
                .focused($isNameFieldFocused)
                .onSubmit {
                    submit()
                }
                .accessibilityLabel("Style preset name")

            Toggle(isOn: $includeCenterMark) {
                Text("Include Logo / Center Mark")
                    .font(PocketTypography.fieldLabel)
            }
            .toggleStyle(.switch)
            .controlSize(.small)
            .accessibilityLabel("Include logo or center mark")

            HStack(spacing: 8) {
                Spacer()

                Button("Cancel") {
                    onDismiss()
                }
                .font(PocketTypography.controlMedium)
                .keyboardShortcut(.cancelAction)
                .controlSize(.regular)

                Button("Save") {
                    submit()
                }
                .font(PocketTypography.controlMedium)
                .keyboardShortcut(.defaultAction)
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .disabled(trimmedName.isEmpty)
            }
        }
        .padding(16)
        .frame(width: 300)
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
