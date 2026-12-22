//
//  ContentView.swift
//  PocketKit
//
//  Created by Md. Omar Faruk on 12/6/26.
//

import SwiftUI
import AppKit

// Developer tool action signals: sidebar rows (ContentView) post these;
// TextToolView acts on them once it mounts (see its onReceive handlers).
extension Notification.Name {
    static let devToolSelectJson = Notification.Name("devToolSelectJson")
    static let devToolSelectBase64 = Notification.Name("devToolSelectBase64")
    static let devToolSelectUrl = Notification.Name("devToolSelectUrl")
    static let devToolActionSample = Notification.Name("devToolActionSample")
    static let devToolActionClear = Notification.Name("devToolActionClear")
    static let devToolActionOpen = Notification.Name("devToolActionOpen")
    static let devToolActionFind = Notification.Name("devToolActionFind")
    static let devToolActionExport = Notification.Name("devToolActionExport")
    static let devToolActionFormat = Notification.Name("devToolActionFormat")
    static let devToolActionMinify = Notification.Name("devToolActionMinify")
    static let devToolActionValidate = Notification.Name("devToolActionValidate")
    static let devToolActionCopy = Notification.Name("devToolActionCopy")
    static let devToolActionEncode = Notification.Name("devToolActionEncode")
    static let devToolActionDecode = Notification.Name("devToolActionDecode")
    static let devToolSetUrlModeFull = Notification.Name("devToolSetUrlModeFull")
    static let devToolSetUrlModeComponent = Notification.Name("devToolSetUrlModeComponent")
}

struct ContentView: View {
    @State private var selectedDestination: SidebarDestination = .tool(.qrCode)
    @State private var commandTarget: ToolSection?

    // Always start with sidebar collapsed (.detailOnly)
    @State private var columnVisibility: NavigationSplitViewVisibility = .detailOnly
    @State private var activeDevTool: DeveloperTool = .json

    // Shared QR Code Studio view model so sidebar template selection and
    // programmatic mode changes (Import decode, History restore, Saved Folders)
    // stay in bi-directional sync without recreating or resetting Studio state.
    @State private var qrViewModel = QRCodeViewModel()

    // Shared Unit Converter view model so sidebar category selection stays in
    // bi-directional sync with the Smart Quick Bar, History, and Pinned Pairs.
    @State private var unitViewModel = UnitConverterViewModel(storage: .shared, persistsChanges: true)

    // Disclosure state is session-only (@State): QR Code Studio, Unit Converter,
    // and Developer Tools all start collapsed. Manual toggles during the session
    // are preserved; ⌘Q + reopen starts clean.
    @State private var isQRStudioExpanded: Bool = false
    @State private var isUnitConverterExpanded: Bool = false
    @State private var expandedUnitGroups: Set<ConversionCategoryGroup> = []
    @State private var isDevToolsExpanded: Bool = false
    @State private var isJSONExpanded: Bool = false
    @State private var isBase64Expanded: Bool = false
    @State private var isURLExpanded: Bool = false
    @State private var isFoldersExpanded: Bool = true

    // Saved Folders modal/alert state
    @State private var folderPendingRename: QRFolder?
    @State private var folderRenameConflict: SidebarFolderRenameConflict?
    @State private var folderPendingDeletion: QRFolder?

    private var selectedTool: ToolSection? {
        selectedDestination.toolSection
    }

    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            SidebarContent()
        } detail: {
            DetailContainer()
                .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        }
        .frame(minWidth: 1040, minHeight: 730)
        .dismissTextFocusOnOutsideClick()
        .onAppear {
            // One-time cleanup of legacy persisted disclosure defaults from
            // earlier @AppStorage versions (no-op if keys are absent).
            for key in ["sidebar.devToolsExpanded", "sidebar.jsonExpanded", "sidebar.base64Expanded", "sidebar.urlExpanded"] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSNotification.Name("NavigateToTool"))) { notification in
            if let tool = notification.userInfo?["tool"] as? ToolSection {
                commandTarget = tool
            }
        }
        .onChange(of: commandTarget) { _, newValue in
            if let newValue {
                selectedDestination = .tool(newValue)
                commandTarget = nil
            }
        }
        .onChange(of: folderPendingRename) { _, pending in
            if pending == nil {
                folderRenameConflict = nil
            }
        }
        .sheet(item: $folderPendingRename) { folder in
            QRNamePromptSheet(
                title: "Rename Folder",
                subtitle: "Update the name for this offline QR folder.",
                fieldLabel: "Folder Name",
                placeholder: "Business Cards",
                initialValue: folder.name,
                confirmLabel: "Save",
                dismissesOnConfirm: false
            ) { newName in
                let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                if let conflict = qrViewModel.existingFolder(named: trimmed, excluding: folder.id) {
                    folderRenameConflict = SidebarFolderRenameConflict(
                        sourceFolder: folder,
                        conflictFolder: conflict,
                        proposedName: trimmed
                    )
                } else {
                    qrViewModel.renameFolder(id: folder.id, newName: trimmed)
                    folderPendingRename = nil
                }
            }
            .alert(
                folderRenameConflict.map { "A folder named \"\($0.conflictFolder.name)\" already exists." } ?? "",
                isPresented: Binding(
                    get: { folderRenameConflict != nil },
                    set: { isPresented in
                        if !isPresented {
                            folderRenameConflict = nil
                        }
                    }
                ),
                presenting: folderRenameConflict
            ) { conflict in
                Button("Cancel", role: .cancel) {
                    folderRenameConflict = nil
                }
                Button("Replace", role: .destructive) {
                    for item in conflict.conflictFolder.items {
                        QRFolderGalleryView.removeCachedThumbnail(for: item)
                    }
                    if selectedDestination == .folder(conflict.conflictFolder.id) {
                        selectedDestination = .folder(conflict.sourceFolder.id)
                    }
                    qrViewModel.renameFolderReplacingDuplicate(
                        id: conflict.sourceFolder.id,
                        newName: conflict.proposedName,
                        replacingFolderID: conflict.conflictFolder.id
                    )
                    folderRenameConflict = nil
                    folderPendingRename = nil
                }
            } message: { conflict in
                let count = conflict.conflictFolder.items.count
                let itemText = count == 1 ? "1 saved item" : "\(count) saved items"
                Text("Folder names must be unique. Replace the existing \"\(conflict.conflictFolder.name)\" folder (permanently deleting its \(itemText)), or cancel to choose a different name?")
            }
        }
        .alert(
            "Delete Folder?",
            isPresented: Binding(
                get: { folderPendingDeletion != nil },
                set: { isPresented in
                    if !isPresented {
                        folderPendingDeletion = nil
                    }
                }
            ),
            presenting: folderPendingDeletion
        ) { folder in
            Button("Cancel", role: .cancel) {
                folderPendingDeletion = nil
            }
            Button("Delete Folder", role: .destructive) {
                deleteFolderAndUpdateSelection(folder)
                folderPendingDeletion = nil
            }
        } message: { folder in
            let itemLabel = folder.items.count == 1 ? "1 saved QR code" : "\(folder.items.count) saved QR codes"
            Text("\"\(folder.name)\" contains \(itemLabel). Deleting it will permanently remove all saved items inside this folder.")
        }
    }

    @ViewBuilder
    private func SidebarContent() -> some View {
        ScrollView(.vertical, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 4) {
                Text("UTILITIES")
                    .font(PocketTypography.meta.weight(.semibold))
                    .tracking(0.5)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 12)
                    .padding(.top, 6)
                    .padding(.bottom, 5)

                qrStudioSection

                unitConverterSection

                developerToolsSection

                if !qrViewModel.folders.isEmpty {
                    foldersSidebarSection
                        .padding(.top, 12)
                }
            }
            .padding(.bottom, 16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    @ViewBuilder
    private var foldersSidebarSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    isFoldersExpanded.toggle()
                }
            } label: {
                HStack(spacing: 4) {
                    Text("FOLDERS")
                        .font(PocketTypography.meta.weight(.semibold))
                        .tracking(0.5)
                        .foregroundColor(.secondary)

                    Spacer(minLength: 4)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(.secondary.opacity(0.75))
                        .rotationEffect(.degrees(isFoldersExpanded ? 90 : 0))
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isFoldersExpanded ? "Collapse Folders" : "Expand Folders")

            if isFoldersExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(qrViewModel.folders) { folder in
                        FolderSidebarRowView(
                            folder: folder,
                            isSelected: selectedDestination == .folder(folder.id),
                            onSelect: {
                                withAnimation(.easeInOut(duration: 0.16)) {
                                    selectedDestination = .folder(folder.id)
                                }
                            },
                            onRename: {
                                folderPendingRename = folder
                            },
                            onDelete: {
                                if folder.items.isEmpty {
                                    deleteFolderAndUpdateSelection(folder)
                                } else {
                                    folderPendingDeletion = folder
                                }
                            }
                        )
                    }
                }
                .padding(.horizontal, 6)
            }
        }
    }

    private func deleteFolderAndUpdateSelection(_ folder: QRFolder) {
        for item in folder.items {
            QRFolderGalleryView.removeCachedThumbnail(for: item)
        }
        if selectedDestination == .folder(folder.id) {
            selectedDestination = .tool(.qrCode)
        }
        qrViewModel.deleteFolder(id: folder.id)
    }

    @ViewBuilder
    private var qrStudioSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            QRStudioTopLevelRow(
                isExpanded: isQRStudioExpanded,
                isSelected: selectedTool == .qrCode && !isQRStudioExpanded,
                onChevron: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isQRStudioExpanded.toggle()
                    }
                },
                onActivate: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if selectedTool == .qrCode {
                            isQRStudioExpanded.toggle()
                        } else {
                            selectedDestination = .tool(.qrCode)
                        }
                    }
                }
            )

            if isQRStudioExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(QRType.sidebarTemplates) { template in
                        QRTemplateRowView(
                            template: template,
                            isSelected: selectedTool == .qrCode && qrViewModel.selectedType == template
                        ) {
                            qrViewModel.selectedType = template
                            if selectedTool != .qrCode {
                                withAnimation(.easeInOut(duration: 0.2)) {
                                    selectedDestination = .tool(.qrCode)
                                }
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private var unitConverterSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            UnitConverterTopLevelRow(
                isExpanded: isUnitConverterExpanded,
                isSelected: selectedTool == .unitConverter && !isUnitConverterExpanded,
                onChevron: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        isUnitConverterExpanded.toggle()
                    }
                },
                onActivate: {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        if selectedTool == .unitConverter {
                            isUnitConverterExpanded.toggle()
                        } else {
                            selectedDestination = .tool(.unitConverter)
                        }
                    }
                }
            )

            if isUnitConverterExpanded {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(ConversionCategoryGroup.allCases) { group in
                        let isGroupExpanded = expandedUnitGroups.contains(group)
                        let categories = ConversionCategory.allCases.filter { $0.group == group }

                        VStack(alignment: .leading, spacing: 2) {
                            UnitCategoryGroupRowView(
                                group: group,
                                icon: unitGroupIcon(for: group),
                                isExpanded: isGroupExpanded,
                                isSelected: selectedTool == .unitConverter
                                    && unitViewModel.selectedCategory.group == group,
                                onChevron: {
                                    toggleUnitGroupExpansion(group)
                                },
                                onSelect: {
                                    if unitViewModel.selectedCategory.group != group,
                                       let firstCategory = ConversionCategory.allCases.first(where: { $0.group == group }) {
                                        unitViewModel.selectedCategory = firstCategory
                                    }
                                    withAnimation(.easeInOut(duration: 0.2)) {
                                        selectedDestination = .tool(.unitConverter)
                                    }
                                }
                            )

                            if isGroupExpanded {
                                VStack(alignment: .leading, spacing: 2) {
                                    ForEach(categories) { category in
                                        UnitCategoryRowView(
                                            category: category,
                                            isSelected: selectedTool == .unitConverter
                                                && unitViewModel.selectedCategory == category
                                        ) {
                                            unitViewModel.selectedCategory = category
                                            if selectedTool != .unitConverter {
                                                withAnimation(.easeInOut(duration: 0.2)) {
                                                    selectedDestination = .tool(.unitConverter)
                                                }
                                            }
                                        }
                                    }
                                }
                                .padding(.leading, 22)
                            }
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 6)
    }

    private func toggleUnitGroupExpansion(_ group: ConversionCategoryGroup) {
        withAnimation(.easeInOut(duration: 0.2)) {
            if expandedUnitGroups.contains(group) {
                expandedUnitGroups.remove(group)
            } else {
                expandedUnitGroups.insert(group)
            }
        }
    }

    private func unitGroupIcon(for group: ConversionCategoryGroup) -> String {
        switch group {
        case .everyday:
            return "ruler"
        case .science:
            return "atom"
        case .computing:
            return "cpu"
        }
    }

    @ViewBuilder
    private var developerToolsSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            DevToolsTopLevelRow(
                isExpanded: isDevToolsExpanded,
                isSelected: selectedTool == .textTools && !isDevToolsExpanded,
                onChevron: { withAnimation(.easeInOut(duration: 0.2)) { isDevToolsExpanded.toggle() } },
                onActivate: {
                    // Preserve manual expand/collapse: label activates
                    // Developer Tools without touching its expanded state.
                    withAnimation(.easeInOut(duration: 0.2)) {
                        selectedDestination = .tool(.textTools)
                    }
                }
            )

            if isDevToolsExpanded {
                subToolRow(.json,
                           isExpanded: isJSONExpanded,
                           isActive: selectedTool == .textTools && activeDevTool == .json,
                           onChevron: { withAnimation(.easeInOut(duration: 0.2)) { isJSONExpanded.toggle() } },
                           onSelect: {
                               // Preserve manual state: select only, no auto-expand.
                               activeDevTool = .json
                               withAnimation(.easeInOut(duration: 0.2)) {
                                   selectedDestination = .tool(.textTools)
                               }
                               NotificationCenter.default.post(name: .devToolSelectJson, object: nil)
                           }) {
                    if isJSONExpanded { jsonActionRows }
                }

                subToolRow(.base64,
                           isExpanded: isBase64Expanded,
                           isActive: selectedTool == .textTools && activeDevTool == .base64,
                           onChevron: { withAnimation(.easeInOut(duration: 0.2)) { isBase64Expanded.toggle() } },
                           onSelect: {
                               // Preserve manual state: select only, no auto-expand.
                               activeDevTool = .base64
                               withAnimation(.easeInOut(duration: 0.2)) {
                                   selectedDestination = .tool(.textTools)
                               }
                               NotificationCenter.default.post(name: .devToolSelectBase64, object: nil)
                           }) {
                    if isBase64Expanded { base64ActionRows }
                }

                subToolRow(.url,
                           isExpanded: isURLExpanded,
                           isActive: selectedTool == .textTools && activeDevTool == .url,
                           onChevron: { withAnimation(.easeInOut(duration: 0.2)) { isURLExpanded.toggle() } },
                           onSelect: {
                               // Preserve manual state: select only, no auto-expand.
                               activeDevTool = .url
                               withAnimation(.easeInOut(duration: 0.2)) {
                                   selectedDestination = .tool(.textTools)
                               }
                               NotificationCenter.default.post(name: .devToolSelectUrl, object: nil)
                           }) {
                    if isURLExpanded { urlModeAndActionRows }
                }
            }
        }
        .padding(.horizontal, 6)
    }

    @ViewBuilder
    private func subToolRow<Children: View>(
        _ tool: DeveloperTool,
        isExpanded: Bool,
        isActive: Bool,
        onChevron: @escaping () -> Void,
        onSelect: @escaping () -> Void,
        @ViewBuilder children: () -> Children
    ) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            SubToolRowView(
                tool: tool,
                isExpanded: isExpanded,
                isSelected: isActive,
                onChevron: onChevron,
                onSelect: onSelect
            )
            if isExpanded { children().padding(.leading, 22) }
        }
    }

    @ViewBuilder
    private var jsonActionRows: some View {
        actionRow(symbol: "doc.text", label: "Sample") { activateTool(.json, post: .devToolActionSample) }
        actionRow(symbol: "trash", label: "Clear") { activateTool(.json, post: .devToolActionClear) }
        actionRow(symbol: "folder", label: "Open") { activateTool(.json, post: .devToolActionOpen) }
        actionRow(symbol: "magnifyingglass", label: "Find") { activateTool(.json, post: .devToolActionFind) }
        actionRow(symbol: "square.and.arrow.up", label: "Export") { activateTool(.json, post: .devToolActionExport) }
        actionRow(symbol: "wand.and.rays", label: "Format") { activateTool(.json, post: .devToolActionFormat) }
        actionRow(symbol: "scissors", label: "Minify") { activateTool(.json, post: .devToolActionMinify) }
        actionRow(symbol: "checkmark.seal", label: "Validate") { activateTool(.json, post: .devToolActionValidate) }
        actionRow(symbol: "doc.on.doc", label: "Copy") { activateTool(.json, post: .devToolActionCopy) }
    }

    @ViewBuilder
    private var base64ActionRows: some View {
        actionRow(symbol: "doc.text", label: "Sample") { activateTool(.base64, post: .devToolActionSample) }
        actionRow(symbol: "trash", label: "Clear") { activateTool(.base64, post: .devToolActionClear) }
        actionRow(symbol: "lock.doc", label: "Encode") { activateTool(.base64, post: .devToolActionEncode) }
        actionRow(symbol: "lock.open.doc", label: "Decode") { activateTool(.base64, post: .devToolActionDecode) }
        actionRow(symbol: "doc.on.doc", label: "Copy") { activateTool(.base64, post: .devToolActionCopy) }
    }

    @ViewBuilder
    private var urlModeAndActionRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            urlModeRow(symbol: "link", label: "Full URL", mode: .full)
            urlModeRow(symbol: "link.badge.plus", label: "Component", mode: .component)
        }
        Divider().padding(.vertical, 3)
        actionRow(symbol: "doc.text", label: "Sample") { activateTool(.url, post: .devToolActionSample) }
        actionRow(symbol: "trash", label: "Clear") { activateTool(.url, post: .devToolActionClear) }
        actionRow(symbol: "link", label: "Encode") { activateTool(.url, post: .devToolActionEncode) }
        actionRow(symbol: "link.badge.plus", label: "Decode") { activateTool(.url, post: .devToolActionDecode) }
        actionRow(symbol: "doc.on.doc", label: "Copy") { activateTool(.url, post: .devToolActionCopy) }
    }

    private func activateTool(_ sub: DeveloperTool, post name: Notification.Name) {
        // Level-3 action rows: activate + run the action, but strictly
        // preserve the user's manual expand/collapse state (never auto-expand).
        activeDevTool = sub

        withAnimation(.easeInOut(duration: 0.2)) {
            selectedDestination = .tool(.textTools)
        }
        switch sub {
        case .json: NotificationCenter.default.post(name: .devToolSelectJson, object: nil)
        case .base64: NotificationCenter.default.post(name: .devToolSelectBase64, object: nil)
        case .url: NotificationCenter.default.post(name: .devToolSelectUrl, object: nil)
        default: break
        }
        DispatchQueue.main.async { NotificationCenter.default.post(name: name, object: nil) }
    }

    @ViewBuilder
    private func actionRow(symbol: String, label: String, action: @escaping () -> Void) -> some View {
        ActionRowView(symbol: symbol, label: label, action: action)
    }

    @ViewBuilder
    private func urlModeRow(symbol: String, label: String, mode: URLCodingMode) -> some View {
        UrlModeRowView(symbol: symbol, label: label, mode: mode) {
            // Preserve manual expand/collapse: select + set mode only.
            activeDevTool = .url
            withAnimation(.easeInOut(duration: 0.2)) {
                selectedDestination = .tool(.textTools)
            }
            NotificationCenter.default.post(name: .devToolSelectUrl, object: nil)
            DispatchQueue.main.async {
                NotificationCenter.default.post(name: mode == .full ? .devToolSetUrlModeFull : .devToolSetUrlModeComponent, object: nil)
            }
        }
    }

    @ViewBuilder
    private func DetailContainer() -> some View {
        switch selectedDestination {
        case .tool(let tool):
            selectedToolView(tool)
        case .folder(let folderID):
            if let folder = qrViewModel.folders.first(where: { $0.id == folderID }) {
                QRFolderGalleryView(
                    viewModel: qrViewModel,
                    folder: folder,
                    onOpenInStudio: { item in
                        qrViewModel.openSavedQR(item)
                        selectedDestination = .tool(.qrCode)
                    },
                    onCreateNewQR: {
                        selectedDestination = .tool(.qrCode)
                    }
                )
            } else {
                QRCodeStudioView(viewModel: qrViewModel)
            }
        }
    }

    @ViewBuilder
    private func selectedToolView(_ tool: ToolSection) -> some View {
        switch tool {
        case .qrCode: QRCodeStudioView(viewModel: qrViewModel)
        case .unitConverter: UnitConverterView(viewModel: unitViewModel)
        case .textTools: TextToolView()
        }
    }
}

// MARK: - Saved Folder Sidebar Row

private struct SidebarFolderRenameConflict: Identifiable {
    let id = UUID()
    let sourceFolder: QRFolder
    let conflictFolder: QRFolder
    let proposedName: String
}

private struct FolderSidebarRowView: View {
    let folder: QRFolder
    let isSelected: Bool
    let onSelect: () -> Void
    let onRename: () -> Void
    let onDelete: () -> Void

    @State private var isHovered: Bool = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 13.5, weight: .medium))
                    .foregroundColor(isSelected ? .white : .secondary)
                    .frame(width: 18, alignment: .center)

                Text(folder.name)
                    .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.control)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Text("\(folder.items.count)")
                    .font(PocketTypography.monoMeta)
                    .foregroundColor(isSelected ? .white.opacity(0.88) : .secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(
                        Capsule()
                            .fill(isSelected ? Color.white.opacity(0.20) : Color.primary.opacity(0.07))
                    )
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
            )
        }
        .buttonStyle(.plain)
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
        .contextMenu {
            Button {
                onRename()
            } label: {
                Label("Rename Folder...", systemImage: "pencil")
            }

            Divider()

            Button(role: .destructive) {
                onDelete()
            } label: {
                Label("Delete Folder", systemImage: "trash")
            }
        }
        .accessibilityLabel("\(folder.name) folder, \(folder.items.count) items")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// Sidebar Row Views

struct QRStudioTopLevelRow: View {
    let isExpanded: Bool
    let isSelected: Bool
    let onChevron: () -> Void
    let onActivate: () -> Void
    @State private var isHovered = false
    @State private var isChevronHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChevron) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isChevronHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isChevronHovered = $0 }
            .accessibilityLabel(isExpanded ? "Collapse QR Code Studio" : "Expand QR Code Studio")

            Button(action: onActivate) {
                HStack(spacing: 10) {
                    Image(systemName: ToolSection.qrCode.icon)
                        .font(.system(size: 14))
                    Text(ToolSection.qrCode.rawValue)
                        .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Spacer()
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear)))
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

struct QRTemplateRowView: View {
    let template: QRType
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: template.sidebarIcon)
                    .font(.system(size: 13))
                    .frame(width: 18, alignment: .center)
                Text(template.displayTitle)
                    .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.control)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.leading, 28)
            .padding(.trailing, 8)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
            )
        }
        .buttonStyle(.plain)
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.16), value: isSelected)
        .accessibilityLabel("\(template.displayTitle) QR template")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct UnitConverterTopLevelRow: View {
    let isExpanded: Bool
    let isSelected: Bool
    let onChevron: () -> Void
    let onActivate: () -> Void
    @State private var isHovered = false
    @State private var isChevronHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChevron) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isChevronHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isChevronHovered = $0 }
            .accessibilityLabel(isExpanded ? "Collapse Unit Converter" : "Expand Unit Converter")

            Button(action: onActivate) {
                HStack(spacing: 10) {
                    Image(systemName: ToolSection.unitConverter.icon)
                        .font(.system(size: 14))
                    Text(ToolSection.unitConverter.rawValue)
                        .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
        )
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

private struct UnitCategoryGroupRowView: View {
    let group: ConversionCategoryGroup
    let icon: String
    let isExpanded: Bool
    let isSelected: Bool
    let onChevron: () -> Void
    let onSelect: () -> Void
    @State private var isHovered = false
    @State private var isChevronHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChevron) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isChevronHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isChevronHovered = $0 }
            .accessibilityLabel(isExpanded ? "Collapse \(group.rawValue)" : "Expand \(group.rawValue)")

            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 12.5))
                        .foregroundColor(isSelected ? .white : .secondary)
                        .frame(width: 18, alignment: .center)
                    Text(group.rawValue)
                        .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.control)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear))
        )
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.16), value: isSelected)
        .accessibilityLabel("\(group.rawValue) unit category group")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct UnitCategoryRowView: View {
    let category: ConversionCategory
    let isSelected: Bool
    let onSelect: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: category.icon)
                    .font(.system(size: 12.5))
                    .foregroundColor(isSelected ? .primary : .secondary)
                    .frame(width: 18, alignment: .center)
                Text(category.rawValue)
                    .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.control)
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
                Spacer()
            }
            .contentShape(Rectangle())
            .padding(.horizontal, 10)
            .padding(.vertical, 5.5)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(
                        isSelected
                            ? Color.primary.opacity(0.12)
                            : (isHovered ? Color.primary.opacity(0.06) : Color.clear)
                    )
            )
        }
        .buttonStyle(.plain)
        .foregroundColor(.primary)
        .onHover { isHovered = $0 }
        .animation(.easeInOut(duration: 0.16), value: isSelected)
        .accessibilityLabel("\(category.rawValue) unit converter category")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct DevToolsTopLevelRow: View {
    let isExpanded: Bool
    let isSelected: Bool
    let onChevron: () -> Void
    let onActivate: () -> Void
    @State private var isHovered = false
    @State private var isChevronHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChevron) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isChevronHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isChevronHovered = $0 }
            .accessibilityLabel(isExpanded ? "Collapse Developer Tools" : "Expand Developer Tools")

            Button(action: onActivate) {
                HStack(spacing: 10) {
                    Image(systemName: ToolSection.textTools.icon)
                        .font(.system(size: 14))
                    Text(ToolSection.textTools.rawValue)
                        .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                        .lineLimit(1)
                        .minimumScaleFactor(0.9)
                    Spacer()
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear)))
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

struct SubToolRowView: View {
    let tool: DeveloperTool
    let isExpanded: Bool
    let isSelected: Bool
    let onChevron: () -> Void
    let onSelect: () -> Void
    @State private var isHovered = false
    @State private var isChevronHovered = false

    var body: some View {
        HStack(spacing: 0) {
            Button(action: onChevron) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(isSelected ? .white.opacity(0.85) : .secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isChevronHovered ? Color.primary.opacity(0.08) : Color.clear)
                    )
            }
            .buttonStyle(.plain)
            .onHover { isChevronHovered = $0 }
            .accessibilityLabel(isExpanded ? "Collapse \(tool.rawValue)" : "Expand \(tool.rawValue)")

            Button(action: onSelect) {
                HStack(spacing: 8) {
                    Image(systemName: tool.icon)
                        .font(.system(size: 13))
                    Text(tool.rawValue)
                        .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.control)
                        .lineLimit(1)
                        .minimumScaleFactor(0.88)
                    Spacer()
                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
        }
        .padding(.leading, 10)
        .padding(.trailing, 6)
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear)))
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

struct ActionRowView: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(width: 18)
                Text(label)
                    .font(PocketTypography.fieldLabel.weight(.regular))
                    .lineLimit(1)
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isHovered ? Color.primary.opacity(0.06) : Color.clear))
        }
        .buttonStyle(.plain)
        .foregroundColor(.primary)
        .onHover { isHovered = $0 }
    }
}

struct UrlModeRowView: View {
    let symbol: String
    let label: String
    let mode: URLCodingMode
    let action: () -> Void
    @AppStorage("pocketkit.urlCodingModeRaw") private var storedModeRaw: String = "full"
    @State private var isHovered = false
    private var isActive: Bool { storedModeRaw == (mode == .full ? "full" : "component") }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                ZStack {
                    if isActive {
                        Image(systemName: "checkmark")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                    }
                }
                .frame(width: 14)

                Image(systemName: symbol)
                    .font(.system(size: 12))
                    .foregroundColor(.secondary)
                    .frame(width: 18)

                Text(label)
                    .font(isActive ? PocketTypography.fieldLabel.weight(.semibold) : PocketTypography.fieldLabel.weight(.regular))
                    .foregroundColor(isActive ? .primary : .primary.opacity(0.85))
                    .lineLimit(1)

                Spacer()

                if isActive {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 6, height: 6)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(isHovered ? Color.primary.opacity(0.06) : Color.clear))
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
    }
}

struct SidebarRowView: View {
    let tool: ToolSection
    let isSelected: Bool
    let action: () -> Void
    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: tool.icon).font(.system(size: 14))
                Text(tool.rawValue)
                    .font(isSelected ? PocketTypography.controlMedium.weight(.semibold) : PocketTypography.controlMedium)
                    .lineLimit(1)
                    .minimumScaleFactor(0.9)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(isSelected ? Color.accentColor : (isHovered ? Color.primary.opacity(0.08) : Color.clear)))
        }
        .buttonStyle(.plain)
        .foregroundColor(isSelected ? .white : .primary)
        .onHover { isHovered = $0 }
    }
}

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                window.styleMask.insert(.fullSizeContentView)
                window.titlebarAppearsTransparent = true
            }
        }
        return view
    }
    func updateNSView(_ nsView: NSView, context: Context) {}
}

#Preview {
    ContentView()
}
