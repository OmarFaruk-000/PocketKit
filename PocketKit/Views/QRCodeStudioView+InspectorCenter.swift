//
//  QRCodeStudioView+InspectorCenter.swift
//  PocketKit
//
//  Center mark tab content, symbol/image picker, backing shape, Fit/Fill controls,
//  scale slider, and Auto-Boost EC, moved verbatim from
//  QRCodeStudioView+Inspector.swift (behavior unchanged).
//

import SwiftUI

extension QRCodeStudioView.StudioInspectorCard {
    // MARK: - Center Tab Content (SF Symbols, Custom Image, Backing, Scale, Auto-Boost)

    var centerTabContent: some View {
        VStack(alignment: .leading, spacing: isCompactHeight ? 11 : 13) {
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
                    .font(PocketTypography.helper)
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
        let columns = Array(repeating: GridItem(.flexible(), spacing: 7), count: 6)

        return LazyVGrid(columns: columns, spacing: 7) {
            ForEach(QRCenterSymbolPreset.allCases) { preset in
                let isSelected = viewModel.centerSymbolPreset == preset
                Button {
                    viewModel.performUndoableStyleMutation(actionName: "Center Symbol") {
                        viewModel.centerSymbolPreset = preset
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: preset.symbolName)
                            .font(.system(size: 15, weight: .semibold))
                            .frame(height: 18)

                        Text(preset.label)
                            .font(isSelected ? PocketTypography.meta.weight(.semibold) : PocketTypography.meta)
                            .lineLimit(1)
                            .minimumScaleFactor(0.76)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 7)
                    .padding(.horizontal, 3)
                    .background(isSelected ? Color.accentColor.opacity(0.16) : adaptiveCardBackground)
                    .foregroundColor(isSelected ? .accentColor : .primary)
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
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
            VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
                HStack(alignment: .center, spacing: 12) {
                    Image(nsImage: logoImage)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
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
                                .font(PocketTypography.sectionTitle)
                            Text("Selected")
                                .font(PocketTypography.helper)
                                .foregroundColor(.secondary)
                        }

                        HStack(spacing: 8) {
                            Button("Choose Logo...") { viewModel.selectLogo() }
                                .font(PocketTypography.controlMedium)
                                .controlSize(.regular)
                                .fixedSize(horizontal: true, vertical: false)
                                .accessibilityLabel("Change logo image")

                            Button("Remove") { viewModel.removeLogo() }
                                .font(PocketTypography.controlMedium)
                                .controlSize(.regular)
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
                            .font(PocketTypography.fieldLabel)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        imageFitModeControl
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Image Fit")
                            .font(PocketTypography.fieldLabel)
                            .foregroundColor(.secondary)
                            .lineLimit(1)

                        imageFitModeControl
                    }
                }

                // Non-blocking inline aspect guide for non-square custom images
                if viewModel.isCenterImageNonSquare, let ratio = viewModel.centerImageAspectLabel {
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: "info.circle")
                            .font(PocketTypography.meta)
                            .foregroundColor(.secondary)
                            .padding(.top, 1)

                        Text(nonSquareGuideMessage(for: ratio))
                            .font(PocketTypography.helper)
                            .foregroundColor(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
                    .background(
                        RoundedRectangle(cornerRadius: 8)
                            .fill(colorScheme == .light ? Color.black.opacity(0.04) : Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(
                                colorScheme == .light ? Color.black.opacity(0.20) : adaptiveBorderColor.opacity(0.55),
                                lineWidth: 0.75
                            )
                    )
                }
            }
        } else {
            HStack(alignment: .center, spacing: 12) {
                Image(systemName: "photo.badge.plus")
                    .font(.system(size: 19))
                    .foregroundColor(.secondary)
                    .frame(width: 48, height: 48)
                    .background(Color(nsColor: .textBackgroundColor))
                    .cornerRadius(8)
                    .overlay(
                        RoundedRectangle(cornerRadius: 8)
                            .strokeBorder(adaptiveBorderColor, lineWidth: 1)
                    )

                VStack(alignment: .leading, spacing: 3) {
                    Text("Logo")
                        .font(PocketTypography.sectionTitle)
                    Text("Add a PNG or JPEG center emblem")
                        .font(PocketTypography.helper)
                        .foregroundColor(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 8)

                Button("Choose Logo...") { viewModel.selectLogo() }
                    .font(PocketTypography.controlMedium)
                    .controlSize(.regular)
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

        return VStack(alignment: .leading, spacing: isCompactHeight ? 10 : 12) {
            // Backing Shape Selector: None | Circle | Rounded
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .center, spacing: 10) {
                    Text("Backing")
                        .font(PocketTypography.fieldLabel)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    Spacer(minLength: 4)

                    backingShapeControl
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("Backing")
                        .font(PocketTypography.fieldLabel)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    backingShapeControl
                }
            }

            // Safe Size Slider (12% to 26%)
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Size")
                        .font(PocketTypography.fieldLabel)
                        .foregroundColor(.secondary)

                    Spacer()

                    Text("\(scalePercentage)%")
                        .font(PocketTypography.monoMeta)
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
                .controlSize(.regular)
                .accessibilityLabel("Center mark size")
                .accessibilityValue("\(scalePercentage) percent")
            }

            // Auto-Boost Error Correction Toggle + Status Caption
            VStack(alignment: .leading, spacing: 4) {
                Toggle(
                    isOn: discreteStyleBinding(
                        \.autoBoostErrorCorrectionForCenterMark,
                        actionName: "Auto-Boost EC"
                    )
                ) {
                    Text("Auto-Boost EC (High 30%)")
                        .font(PocketTypography.fieldLabel)
                        .lineLimit(1)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .toggleStyle(.switch)
                .controlSize(.small)
                .accessibilityLabel("Auto-boost error correction to high")

                Text(autoBoostStatusCaption)
                    .font(PocketTypography.helper)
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
}
