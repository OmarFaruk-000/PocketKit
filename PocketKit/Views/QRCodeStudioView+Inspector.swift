//
//  QRCodeStudioView+Inspector.swift
//  PocketKit
//
//  Right Column Tabbed Studio Inspector (Style, Center, Caption tabs and
//  their helper subviews/controls), moved verbatim from QRCodeStudioView.swift
//  (behavior unchanged).
//

import SwiftUI

extension QRCodeStudioView {
    // MARK: - Studio Inspector Card (Compact Tabbed Panel)

    struct StudioInspectorCard: View {
        @Bindable var viewModel: QRCodeViewModel
        @Binding var selectedTab: InspectorTab
        let isCompactHeight: Bool

        @Environment(\.colorScheme) var colorScheme
        @State private var isSavePresetPopoverPresented: Bool = false
        @State private var renamingPreset: QRStylePreset? = nil
        @State private var renameDraft: String = ""
        @State private var presetPendingDeletion: QRStylePreset? = nil

        private var isRenameAlertPresented: Binding<Bool> {
            Binding(
                get: { renamingPreset != nil },
                set: { isPresented in
                    if !isPresented {
                        renamingPreset = nil
                        renameDraft = ""
                    }
                }
            )
        }

        private var isDeleteAlertPresented: Binding<Bool> {
            Binding(
                get: { presetPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        presetPendingDeletion = nil
                    }
                }
            )
        }

        private var adaptiveBorderColor: Color {
            colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.20)
        }

        private var adaptiveCardBackground: Color {
            colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
        }

        var body: some View {
            VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
                // Inspector Header + Native Liquid Glass Tab Switcher
                ViewThatFits(in: .horizontal) {
                    inspectorHeaderRow(tabControlSize: .regular)
                    inspectorHeaderRow(tabControlSize: .small)
                }

                Divider()

                // Tab Body
                switch selectedTab {
                case .style:
                    styleTabContent
                case .center:
                    centerTabContent
                case .caption:
                    captionTabContent
                }
            }
            .padding(isCompactHeight ? 12 : 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(adaptiveCardBackground)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
            )
            .onChange(of: viewModel.isSavePresetSheetPresented) { _, isPresented in
                if isPresented {
                    if selectedTab != .style {
                        selectedTab = .style
                        Task { @MainActor in
                            guard viewModel.isSavePresetSheetPresented else { return }
                            isSavePresetPopoverPresented = true
                        }
                    } else {
                        isSavePresetPopoverPresented = true
                    }
                } else if isSavePresetPopoverPresented {
                    isSavePresetPopoverPresented = false
                }
            }
            .onChange(of: isSavePresetPopoverPresented) { _, isPresented in
                if !isPresented && viewModel.isSavePresetSheetPresented {
                    viewModel.isSavePresetSheetPresented = false
                }
            }
            .alert(
                "Rename Style Preset",
                isPresented: isRenameAlertPresented,
                presenting: renamingPreset
            ) { preset in
                TextField("Preset Name", text: $renameDraft)
                Button("Cancel", role: .cancel) {
                    renamingPreset = nil
                    renameDraft = ""
                }
                Button("Rename") {
                    let updatedName = renameDraft.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !updatedName.isEmpty {
                        viewModel.renameCustomPreset(id: preset.id, newName: updatedName)
                    }
                    renamingPreset = nil
                    renameDraft = ""
                }
                .disabled(renameDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } message: { _ in
                Text("Enter a new name for this saved style preset.")
            }
            .alert(
                presetPendingDeletion.map { "Delete Preset \"\($0.name)\"?" } ?? "Delete Preset?",
                isPresented: isDeleteAlertPresented,
                presenting: presetPendingDeletion
            ) { preset in
                Button("Cancel", role: .cancel) {
                    presetPendingDeletion = nil
                }
                Button("Delete", role: .destructive) {
                    viewModel.deleteCustomPreset(id: preset.id)
                    presetPendingDeletion = nil
                }
            } message: { preset in
                if preset.includesCenterMark && preset.snapshot.centerMark.logoAssetID != nil {
                    Text("This preset and its saved logo copy will be permanently removed. This action cannot be undone.")
                } else {
                    Text("This custom style preset will be permanently removed. This action cannot be undone.")
                }
            }
        }

        private func inspectorHeaderRow(tabControlSize: ControlSize) -> some View {
            HStack(alignment: .center, spacing: 8) {
                Text("Inspector")
                    .font(.headline)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)

                Spacer(minLength: 4)

                LiquidGlassSegmentedControl(
                    selection: $selectedTab,
                    items: InspectorTab.allCases,
                    controlSize: tabControlSize,
                    label: { $0.rawValue }
                )
                .fixedSize(horizontal: true, vertical: false)
                .accessibilityLabel("Studio Inspector Tab")
            }
        }

        // MARK: - Undoable Control Binding Helpers

        @MainActor
        private func discreteStyleBinding<Value: Equatable>(
            _ keyPath: ReferenceWritableKeyPath<QRCodeViewModel, Value>,
            actionName: String
        ) -> Binding<Value> {
            let targetViewModel = viewModel
            return Binding(
                get: { targetViewModel[keyPath: keyPath] },
                set: { newValue in
                    guard targetViewModel[keyPath: keyPath] != newValue else { return }
                    targetViewModel.performUndoableStyleMutation(actionName: actionName) {
                        targetViewModel[keyPath: keyPath] = newValue
                    }
                }
            )
        }

        @MainActor
        private func coalescedColorBinding(
            _ keyPath: ReferenceWritableKeyPath<QRCodeViewModel, Color>,
            key: String,
            actionName: String
        ) -> Binding<Color> {
            let targetViewModel = viewModel
            return Binding(
                get: { targetViewModel[keyPath: keyPath] },
                set: { newValue in
                    guard targetViewModel[keyPath: keyPath] != newValue else { return }
                    targetViewModel.recordCoalescedStyleMutation(key: key, actionName: actionName) {
                        targetViewModel[keyPath: keyPath] = newValue
                    }
                }
            )
        }

        private var styleTabContent: some View {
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
                            .strokeBorder(adaptiveBorderColor.opacity(0.65), lineWidth: 1)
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

        // MARK: - Center Tab Content (SF Symbols, Custom Image, Backing, Scale, Auto-Boost)

        private var centerTabContent: some View {
            VStack(alignment: .leading, spacing: isCompactHeight ? 9 : 11) {
                // Top Center Mark Type Selector: None | Symbol | Image
                LiquidGlassSegmentedControl(
                    selection: discreteStyleBinding(
                        \.centerMarkType,
                        actionName: "Center Mark"
                    ),
                    items: QRCenterMarkType.allCases,
                    controlSize: .regular,
                    label: { $0.label }
                )
                .accessibilityLabel("Center mark type")

                switch viewModel.centerMarkType {
                case .none:
                    Text("Add a native SF Symbol or custom image emblem to the center of this QR code.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)

                case .symbol:
                    centerSymbolGrid
                    Divider()
                    centerMarkOptionsSection

                case .image:
                    centerImagePickerSection
                    Divider()
                    centerMarkOptionsSection
                }
            }
        }

        private var centerSymbolGrid: some View {
            let columns = Array(repeating: GridItem(.flexible(), spacing: 6), count: 6)

            return LazyVGrid(columns: columns, spacing: 6) {
                ForEach(QRCenterSymbolPreset.allCases) { preset in
                    let isSelected = viewModel.centerSymbolPreset == preset
                    Button {
                        viewModel.performUndoableStyleMutation(actionName: "Center Symbol") {
                            viewModel.centerSymbolPreset = preset
                        }
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: preset.symbolName)
                                .font(.system(size: 14, weight: .semibold))
                                .frame(height: 16)

                            Text(preset.label)
                                .font(.system(size: 9.5, weight: isSelected ? .semibold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 5)
                        .padding(.horizontal, 2)
                        .background(isSelected ? Color.accentColor.opacity(0.16) : adaptiveCardBackground)
                        .foregroundColor(isSelected ? .accentColor : .primary)
                        .cornerRadius(7)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(
                                    isSelected ? Color.accentColor : adaptiveBorderColor,
                                    lineWidth: isSelected ? 1.25 : 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                    .help(preset.label)
                    .accessibilityLabel("\(preset.label) symbol")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }

        @ViewBuilder
        private var centerImagePickerSection: some View {
            if let logoImage = viewModel.logoImage {
                VStack(alignment: .leading, spacing: isCompactHeight ? 8 : 10) {
                    HStack(alignment: .center, spacing: 12) {
                        Image(nsImage: logoImage)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 44, height: 44)
                            .padding(4)
                            .background(Color(nsColor: .textBackgroundColor))
                            .cornerRadius(8)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8)
                                    .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                            )
                            .accessibilityLabel("Selected logo preview")

                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text("Logo")
                                    .font(.subheadline.weight(.medium))
                                Text("Selected")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                            }

                            HStack(spacing: 8) {
                                Button("Choose Logo...") { viewModel.selectLogo() }
                                    .controlSize(.small)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .accessibilityLabel("Change logo image")

                                Button("Remove") { viewModel.removeLogo() }
                                    .controlSize(.small)
                                    .fixedSize(horizontal: true, vertical: false)
                                    .accessibilityLabel("Remove logo")
                            }
                        }

                        Spacer(minLength: 0)
                    }

                    // Image Fit Selector: Fit | Fill (shown only when a custom image is loaded)
                    ViewThatFits(in: .horizontal) {
                        HStack(alignment: .center, spacing: 10) {
                            Text("Image Fit")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            Spacer(minLength: 4)

                            imageFitModeControl
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            Text("Image Fit")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .lineLimit(1)

                            imageFitModeControl
                        }
                    }

                    // Non-blocking inline aspect guide for non-square custom images
                    if viewModel.isCenterImageNonSquare, let ratio = viewModel.centerImageAspectLabel {
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: "info.circle")
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .padding(.top, 1)

                            Text(nonSquareGuideMessage(for: ratio))
                                .font(.caption)
                                .foregroundColor(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 7)
                                .fill(colorScheme == .light ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7)
                                .strokeBorder(adaptiveBorderColor.opacity(0.55), lineWidth: 0.75)
                        )
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "photo.badge.plus")
                        .font(.system(size: 18))
                        .foregroundColor(.secondary)
                        .frame(width: 44, height: 44)
                        .background(Color(nsColor: .textBackgroundColor))
                        .cornerRadius(8)
                        .overlay(
                            RoundedRectangle(cornerRadius: 8)
                                .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                        )

                    VStack(alignment: .leading, spacing: 2) {
                        Text("Logo")
                            .font(.subheadline.weight(.medium))
                        Text("Add a PNG or JPEG center emblem")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }

                    Spacer(minLength: 8)

                    Button("Choose Logo...") { viewModel.selectLogo() }
                        .controlSize(.small)
                        .fixedSize(horizontal: true, vertical: false)
                        .accessibilityLabel("Choose logo image")
                }
            }
        }

        private var imageFitModeControl: some View {
            LiquidGlassSegmentedControl(
                selection: discreteStyleBinding(
                    \.centerImageFitMode,
                    actionName: "Image Fit"
                ),
                items: QRCenterImageFitMode.allCases,
                controlSize: .regular,
                label: { $0.displayTitle }
            )
            .frame(minWidth: 140)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Center image fit mode")
        }

        private func nonSquareGuideMessage(for ratio: String) -> String {
            switch viewModel.centerImageFitMode {
            case .fit:
                return "Non-square image (\(ratio)) — scaled cleanly with Aspect Fit. Switch to Fill to crop."
            case .fill:
                return "Non-square image (\(ratio)) — center-cropped cleanly with Fill, zero stretching."
            }
        }

        private var centerMarkOptionsSection: some View {
            let scalePercentage = Int((viewModel.centerScale * 100).rounded())

            return VStack(alignment: .leading, spacing: isCompactHeight ? 8 : 10) {
                // Backing Shape Selector: None | Circle | Rounded
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .center, spacing: 10) {
                        Text("Backing")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        backingShapeControl
                    }

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Backing")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        backingShapeControl
                    }
                }

                // Safe Size Slider (12% to 26%)
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("Size")
                            .font(.caption)
                            .foregroundColor(.secondary)

                        Spacer()

                        Text("\(scalePercentage)%")
                            .font(.system(size: 11, weight: .medium, design: .monospaced))
                            .foregroundColor(.secondary)
                    }

                    Slider(
                        value: $viewModel.centerScale,
                        in: QRStyleOptions.centerScaleRange,
                        step: 0.01,
                        onEditingChanged: { isEditing in
                            if isEditing {
                                viewModel.beginStyleTransaction(actionName: "Center Mark Size")
                            } else {
                                viewModel.endStyleTransaction()
                            }
                        }
                    )
                    .controlSize(.small)
                    .accessibilityLabel("Center mark size")
                    .accessibilityValue("\(scalePercentage) percent")
                }

                // Auto-Boost Error Correction Toggle + Status Caption
                VStack(alignment: .leading, spacing: 3) {
                    Toggle(
                        isOn: discreteStyleBinding(
                            \.autoBoostErrorCorrectionForCenterMark,
                            actionName: "Auto-Boost EC"
                        )
                    ) {
                        Text("Auto-Boost EC (High 30%)")
                            .font(.caption)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .toggleStyle(.switch)
                    .controlSize(.small)
                    .accessibilityLabel("Auto-boost error correction to high")

                    Text(autoBoostStatusCaption)
                        .font(.caption2)
                        .foregroundColor(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }

        private var backingShapeControl: some View {
            LiquidGlassSegmentedControl(
                selection: discreteStyleBinding(
                    \.centerBackingShape,
                    actionName: "Center Backing"
                ),
                items: QRCenterBackingShape.allCases,
                controlSize: .regular,
                label: { $0.label }
            )
            .frame(minWidth: 204)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityLabel("Center mark backing shape")
        }

        private var autoBoostStatusCaption: String {
            if viewModel.autoBoostErrorCorrectionForCenterMark {
                if viewModel.isErrorCorrectionLocked {
                    return "Error Correction locked to High (30%) for reliable scanning."
                } else {
                    return "Automatically boosts Error Correction to High (30%) once an image is selected."
                }
            } else {
                return "Manual Error Correction active (\(viewModel.correctionLevel.label))."
            }
        }

        // MARK: - Caption Tab Content (Label Text, Position, Typeface, Weight, Size)

        private var captionTabContent: some View {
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
