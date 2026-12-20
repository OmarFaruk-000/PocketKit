//
//  QRCodeStudioView+PayloadPopover.swift
//  PocketKit
//
//  Raw Payload Inspector pill button and popover UI, moved verbatim from
//  QRCodeStudioView+Preview.swift (behavior unchanged).
//

import SwiftUI

// MARK: - Interactive Raw Payload Pill & Inspector Popover

struct QRRawPayloadPillButton: View {
    let viewModel: QRCodeViewModel
    let horizontalPadding: CGFloat
    let adaptiveCardBackground: Color
    let adaptiveBorderColor: Color

    @State private var showRawPayloadPopover: Bool = false
    @State private var isHovering: Bool = false

    private var rawPayload: String {
        viewModel.rawEncodedPayload
    }

    private var byteCount: Int {
        rawPayload.utf8.count
    }

    var body: some View {
        Button {
            showRawPayloadPopover.toggle()
        } label: {
            HStack(spacing: 4) {
                Image(systemName: "curlybraces")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(isHovering ? Color.accentColor : .secondary)

                Text("\(byteCount) bytes")
                    .font(PocketTypography.monoMeta)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
            .padding(.horizontal, horizontalPadding)
            .padding(.vertical, 5)
            .background(isHovering ? Color.accentColor.opacity(0.10) : adaptiveCardBackground)
            .cornerRadius(6)
            .overlay(
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(
                        isHovering ? Color.accentColor.opacity(0.55) : adaptiveBorderColor,
                        lineWidth: 1
                    )
            )
            .contentShape(RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .disabled(rawPayload.isEmpty)
        .onHover { hovering in
            isHovering = hovering && !rawPayload.isEmpty
        }
        .help("Inspect Raw Payload")
        .accessibilityLabel("Inspect raw QR payload, \(byteCount) bytes")
        .popover(isPresented: $showRawPayloadPopover, arrowEdge: .bottom) {
            QRRawPayloadPopoverView(viewModel: viewModel)
        }
    }
}

private struct QRRawPayloadPopoverView: View {
    let viewModel: QRCodeViewModel

    @State private var copiedRecently: Bool = false
    @State private var copyResetTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    private var rawPayload: String {
        viewModel.rawEncodedPayload
    }

    private var byteCount: Int {
        rawPayload.utf8.count
    }

    private var modeBadgeLabel: String {
        switch viewModel.selectedType {
        case .urlText: return "URL / Text"
        case .wifi: return "Wi-Fi"
        case .vcard: return "vCard"
        case .email: return "mailto"
        case .phoneSMS: return viewModel.phoneActionMode == .sms ? "SMS" : "Phone"
        case .event: return "iCal"
        case .location: return "Location"
        case .whatsapp: return "WhatsApp"
        case .social: return viewModel.socialPlatform.label
        }
    }

    private var containerBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.18)
    }

    private var pillBackgroundColor: Color {
        colorScheme == .light ? Color.black.opacity(0.05) : Color.white.opacity(0.08)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // Header: title + active mode & byte count pill
            HStack(spacing: 8) {
                HStack(spacing: 6) {
                    Image(systemName: "curlybraces")
                        .font(.system(size: 13.5, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text("Raw Payload")
                        .font(PocketTypography.cardTitle)
                }

                Spacer(minLength: 8)

                Text("\(modeBadgeLabel) • \(byteCount) bytes")
                    .font(PocketTypography.monoMeta)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3.5)
                    .background(pillBackgroundColor)
                    .clipShape(Capsule())
                    .overlay(
                        Capsule()
                            .strokeBorder(containerBorderColor, lineWidth: 0.75)
                    )
            }

            Divider()

            // Body: scrollable selectable monospace payload container
            ScrollView(.vertical, showsIndicators: true) {
                Text(rawPayload)
                    .font(PocketTypography.monoControl)
                    .foregroundStyle(.primary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(10)
            }
            .frame(minHeight: 76, maxHeight: 200)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(containerBorderColor, lineWidth: 1)
            )

            // Footer: Copy Raw Payload action
            HStack {
                Spacer(minLength: 0)

                Button {
                    if viewModel.copyRawPayload() {
                        copyResetTask?.cancel()
                        copiedRecently = true
                        copyResetTask = Task { @MainActor in
                            try? await Task.sleep(for: .seconds(1.5))
                            guard !Task.isCancelled else { return }
                            copiedRecently = false
                            copyResetTask = nil
                        }
                    }
                } label: {
                    Label(
                        copiedRecently ? "Copied" : "Copy Raw Payload",
                        systemImage: copiedRecently ? "checkmark" : "doc.on.doc"
                    )
                    .font(PocketTypography.controlMedium)
                    .labelStyle(.titleAndIcon)
                }
                .controlSize(.regular)
                .disabled(rawPayload.isEmpty)
                .accessibilityLabel("Copy raw QR payload to clipboard")
            }
        }
        .padding(16)
        .frame(width: 364, alignment: .leading)
        .onDisappear {
            copyResetTask?.cancel()
            copyResetTask = nil
        }
    }
}
