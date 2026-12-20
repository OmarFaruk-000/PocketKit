//
//  QRCodeStudioView+Inspector.swift
//  PocketKit
//
//  Right Column Tabbed Studio Inspector shell, header, alerts, and undoable
//  binding helpers. Tab bodies live in:
//  - QRCodeStudioView+InspectorStyle.swift
//  - QRCodeStudioView+InspectorCenter.swift
//  - QRCodeStudioView+InspectorCaption.swift
//

import SwiftUI

extension QRCodeStudioView {
    // MARK: - Studio Inspector Card (Compact Tabbed Panel)

    struct StudioInspectorCard: View {
        @Bindable var viewModel: QRCodeViewModel
        @Binding var selectedTab: InspectorTab
        let isCompactHeight: Bool
        var fillsAvailableHeight: Bool = false

        @Environment(\.colorScheme) var colorScheme
        @State var isSavePresetPopoverPresented: Bool = false
        @State var renamingPreset: QRStylePreset? = nil
        @State var renameDraft: String = ""
        @State var presetPendingDeletion: QRStylePreset? = nil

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

        var adaptiveBorderColor: Color {
            colorScheme == .light ? Color.black.opacity(0.28) : Color.white.opacity(0.20)
        }

        var adaptiveCardBackground: Color {
            colorScheme == .light ? Color(nsColor: .controlBackgroundColor) : Color.white.opacity(0.05)
        }

        var body: some View {
            let horizontalPadding: CGFloat = isCompactHeight ? 12 : 14
            let verticalPadding: CGFloat = isCompactHeight ? 10 : 14

            VStack(alignment: .leading, spacing: isCompactHeight ? 8 : 12) {
                // Pinned Inspector Header + Native Liquid Glass Tab Switcher
                ViewThatFits(in: .horizontal) {
                    inspectorHeaderRow(tabControlSize: .regular)
                    inspectorHeaderRow(tabControlSize: .small)
                }
                .padding(.horizontal, horizontalPadding)

                Divider()
                    .padding(.horizontal, horizontalPadding)

                // Tab Body: smoothly scrollable inside the card when vertical space is tight
                if fillsAvailableHeight {
                    ScrollView(.vertical, showsIndicators: true) {
                        inspectorTabBody
                            .padding(.horizontal, horizontalPadding)
                            .padding(.bottom, 2)
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                } else {
                    inspectorTabBody
                        .padding(.horizontal, horizontalPadding)
                }
            }
            .padding(.vertical, verticalPadding)
            .frame(
                maxWidth: .infinity,
                minHeight: fillsAvailableHeight ? 96 : nil,
                maxHeight: fillsAvailableHeight ? .infinity : nil,
                alignment: .topLeading
            )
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

        @ViewBuilder
        private var inspectorTabBody: some View {
            switch selectedTab {
            case .style:
                styleTabContent
            case .center:
                centerTabContent
            case .caption:
                captionTabContent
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
        func discreteStyleBinding<Value: Equatable>(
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
        func coalescedColorBinding(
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
    }
}
