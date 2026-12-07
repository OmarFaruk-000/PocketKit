//
//  View+Extensions.swift
//  PocketKit
//

import SwiftUI

extension View {
    func macOSCardStyle() -> some View {
        self
            .padding()
            .background(Color(nsColor: .controlBackgroundColor))
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
    }

    func elevatedCardStyle() -> some View {
        self
            .padding()
            .background(.regularMaterial)
            .cornerRadius(12)
            .overlay(
                RoundedRectangle(cornerRadius: 12)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.05), radius: 5, x: 0, y: 2)
    }
}

struct CopyButton: View {
    let textToCopy: String?
    let imageToCopy: NSImage?
    var label: String = "Copy"

    @State private var copied: Bool = false

    var body: some View {
        Button(action: {
            if let image = imageToCopy {
                PasteboardHelper.copy(image: image)
            } else if let text = textToCopy {
                PasteboardHelper.copy(text: text)
            }
            withAnimation(.spring()) {
                copied = true
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                withAnimation(.spring()) {
                    copied = false
                }
            }
        }) {
            HStack(spacing: 6) {
                Image(systemName: copied ? "checkmark" : "doc.on.doc")
                    .foregroundColor(copied ? .green : .primary)
                Text(copied ? "Copied!" : label)
                    .foregroundColor(copied ? .green : .primary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .disabled(textToCopy == nil && imageToCopy == nil)
    }
}
