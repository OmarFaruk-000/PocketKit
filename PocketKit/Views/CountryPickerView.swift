//
//  CountryPickerView.swift
//  PocketKit
//

import SwiftUI

/// Reusable offline macOS-native text-only searchable Country Picker.
///
/// Backed by `Locale.Region.isoRegions` filtered to real ISO country/territory regions
/// with valid English localized names, deduplicated and sorted alphabetically.
/// Intentionally renders plain text country names ONLY (zero flags, emojis, or code badges).
struct CountryPickerView: View {
    @Binding var selectedCountry: String

    @State private var isPopoverPresented: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    /// Offline cached list of deduplicated, alphabetically sorted English country names.
    nonisolated static let allCountryNames: [String] = {
        let englishLocale = Locale(identifier: "en_US")
        let excludedCodes: Set<String> = ["EU", "EZ", "QO", "UN", "XA", "XB", "ZZ"]
        var seen: Set<String> = []
        var names: [String] = []

        for region in Locale.Region.isoRegions {
            let code = region.identifier.uppercased()
            guard code.count == 2,
                  code.allSatisfy({ $0.isASCII && $0.isLetter }),
                  !excludedCodes.contains(code),
                  region.subRegions.isEmpty,
                  let localized = englishLocale.localizedString(forRegionCode: code) else {
                continue
            }

            let cleaned = localized.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty, seen.insert(cleaned).inserted else {
                continue
            }
            names.append(cleaned)
        }

        return names.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }()

    /// Filters `allCountryNames` with case-insensitive substring matching.
    nonisolated static func filteredCountryNames(matching query: String) -> [String] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return allCountryNames }
        return allCountryNames.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private var triggerBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.26) : Color.white.opacity(0.20)
    }

    private var hasSelection: Bool {
        !selectedCountry.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(hasSelection ? selectedCountry : "Country")
                    .font(.body)
                    .foregroundStyle(hasSelection ? Color.primary : Color(nsColor: .placeholderTextColor))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(triggerBorderColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Contact country")
        .accessibilityValue(hasSelection ? selectedCountry : "None selected")
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            CountryPickerPopoverContent(
                selectedCountry: $selectedCountry,
                onDismiss: {
                    isPopoverPresented = false
                }
            )
        }
    }
}

private struct CountryPickerPopoverContent: View {
    @Binding var selectedCountry: String
    let onDismiss: () -> Void

    @State private var searchText: String = ""
    @FocusState private var isSearchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var filteredCountries: [String] {
        CountryPickerView.filteredCountryNames(matching: searchText)
    }

    private var searchBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.18)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Auto-focused search input
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Search countries...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .focused($isSearchFocused)
                    .accessibilityLabel("Search countries")

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear country search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(searchBorderColor, lineWidth: 1)
            )

            Divider()

            // Scrollable text-only country list (ZERO flags, ZERO emojis)
            if filteredCountries.isEmpty {
                VStack(spacing: 6) {
                    Text("No matching countries")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: 120, maxHeight: 220)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredCountries, id: \.self) { countryName in
                            CountryPickerRowView(
                                countryName: countryName,
                                isSelected: countryName.caseInsensitiveCompare(
                                    selectedCountry.trimmingCharacters(in: .whitespacesAndNewlines)
                                ) == .orderedSame
                            ) {
                                selectedCountry = countryName
                                onDismiss()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: 220)
            }

            Divider()

            // Footer with Clear action
            HStack {
                Button("Clear") {
                    selectedCountry = ""
                    onDismiss()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(selectedCountry.isEmpty ? Color.secondary.opacity(0.45) : Color.secondary)
                .disabled(selectedCountry.isEmpty)
                .accessibilityLabel("Clear selected country")

                Spacer(minLength: 8)

                Text("\(filteredCountries.count) countries")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
        .onAppear {
            isSearchFocused = true
            Task { @MainActor in
                isSearchFocused = true
            }
        }
    }
}

private struct CountryPickerRowView: View {
    let countryName: String
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var rowBackground: Color {
        if isSelected {
            return Color.accentColor.opacity(colorScheme == .light ? 0.12 : 0.20)
        }
        if isHovered {
            return Color.primary.opacity(colorScheme == .light ? 0.055 : 0.085)
        }
        return Color.clear
    }

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Text(countryName)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 8)

                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(rowBackground)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
    }
}

// MARK: - Scoped Text-Only Searchable State / Region Picker

/// Reusable offline macOS-native text-only searchable State / Region picker
/// scoped to the currently selected country's administrative subdivisions.
/// Intentionally renders plain text names ONLY (zero flags, emojis, or icons).
struct StateRegionPickerView: View {
    @Binding var selectedRegion: String
    let label: String
    let subdivisions: [String]

    @State private var isPopoverPresented: Bool = false
    @Environment(\.colorScheme) private var colorScheme

    private var triggerBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.26) : Color.white.opacity(0.20)
    }

    private var hasSelection: Bool {
        !selectedRegion.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var body: some View {
        Button {
            isPopoverPresented.toggle()
        } label: {
            HStack(spacing: 4) {
                Text(hasSelection ? selectedRegion : label)
                    .font(.body)
                    .foregroundStyle(hasSelection ? Color.primary : Color(nsColor: .placeholderTextColor))
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 4)

                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 3.5)
            .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(triggerBorderColor, lineWidth: 1)
            )
            .contentShape(RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Contact \(label.lowercased())")
        .accessibilityValue(hasSelection ? selectedRegion : "None selected")
        .popover(isPresented: $isPopoverPresented, arrowEdge: .bottom) {
            StateRegionPickerPopoverContent(
                selectedRegion: $selectedRegion,
                label: label,
                subdivisions: subdivisions,
                onDismiss: {
                    isPopoverPresented = false
                }
            )
        }
    }
}

private struct StateRegionPickerPopoverContent: View {
    @Binding var selectedRegion: String
    let label: String
    let subdivisions: [String]
    let onDismiss: () -> Void

    @State private var searchText: String = ""
    @FocusState private var isSearchFocused: Bool
    @Environment(\.colorScheme) private var colorScheme

    private var filteredSubdivisions: [String] {
        let trimmed = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return subdivisions }
        return subdivisions.filter { $0.localizedCaseInsensitiveContains(trimmed) }
    }

    private var listHeight: CGFloat {
        min(220, max(120, CGFloat(subdivisions.count) * 28 + 6))
    }

    private var searchBorderColor: Color {
        colorScheme == .light ? Color.black.opacity(0.24) : Color.white.opacity(0.18)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Auto-focused search input
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                TextField("Search \(label.lowercased())...", text: $searchText)
                    .textFieldStyle(.plain)
                    .font(.subheadline)
                    .focused($isSearchFocused)
                    .accessibilityLabel("Search \(label.lowercased())")

                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Color(nsColor: .textBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(searchBorderColor, lineWidth: 1)
            )

            Divider()

            // Scrollable text-only subdivision list (ZERO flags, ZERO emojis)
            if filteredSubdivisions.isEmpty {
                VStack(spacing: 6) {
                    Text("No matching results")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, minHeight: listHeight, maxHeight: listHeight)
            } else {
                ScrollView(.vertical, showsIndicators: true) {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(filteredSubdivisions, id: \.self) { subdivision in
                            CountryPickerRowView(
                                countryName: subdivision,
                                isSelected: subdivision.caseInsensitiveCompare(
                                    selectedRegion.trimmingCharacters(in: .whitespacesAndNewlines)
                                ) == .orderedSame
                            ) {
                                selectedRegion = subdivision
                                onDismiss()
                            }
                        }
                    }
                    .padding(.vertical, 2)
                }
                .frame(height: listHeight)
            }

            Divider()

            // Footer with Clear action
            HStack {
                Button("Clear") {
                    selectedRegion = ""
                    onDismiss()
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
                .foregroundStyle(selectedRegion.isEmpty ? Color.secondary.opacity(0.45) : Color.secondary)
                .disabled(selectedRegion.isEmpty)
                .accessibilityLabel("Clear selected \(label.lowercased())")

                Spacer(minLength: 8)

                Text("\(filteredSubdivisions.count) \(filteredSubdivisions.count == 1 ? "option" : "options")")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(12)
        .frame(width: 260, alignment: .leading)
        .onAppear {
            isSearchFocused = true
            Task { @MainActor in
                isSearchFocused = true
            }
        }
    }
}
