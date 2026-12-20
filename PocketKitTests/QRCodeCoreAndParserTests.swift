//
//  QRCodeCoreAndParserTests.swift
//  PocketKitTests
//

import XCTest
import Foundation
import SwiftUI
import AppKit
import CoreGraphics
@testable import PocketKitCore

final class QRCodeCoreAndParserTests: XCTestCase {

    // MARK: - Helpers

    /// Creates a `QRCodeViewModel` backed by ephemeral temp directories and an isolated
    /// `UserDefaults` suite so unit tests never touch production disk stores or spawn
    /// unnecessary background render tasks while exercising `vm.payload`.
    @MainActor
    private func makeIsolatedViewModel() -> (viewModel: QRCodeViewModel, tempRoot: URL, suiteName: String) {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitTests-\(UUID().uuidString)", isDirectory: true)
        let suiteName = "PocketKitTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard

        let viewModel = QRCodeViewModel(
            presetStore: QRStylePresetStore(
                baseDirectoryURL: tempRoot.appendingPathComponent("QRPresets", isDirectory: true)
            ),
            historyStore: QRHistoryStore(
                baseDirectoryURL: tempRoot.appendingPathComponent("QRHistory", isDirectory: true)
            ),
            userDefaults: defaults
        )
        viewModel.isSuppressingGeneration = true
        viewModel.generationCounter &+= 1
        viewModel.verificationTask?.cancel()
        viewModel.verificationTask = nil

        return (viewModel, tempRoot, suiteName)
    }

    private func cleanupIsolatedViewModel(tempRoot: URL, suiteName: String) {
        UserDefaults(suiteName: suiteName)?.removePersistentDomain(forName: suiteName)
        try? FileManager.default.removeItem(at: tempRoot)
    }

    /// Creates a real solid-color opaque `CGImage` and matching `NSImage` containing no QR code.
    @MainActor
    private func makeSolidOpaqueImage(
        width: Int = 256,
        height: Int = 256,
        red: CGFloat = 0.85,
        green: CGFloat = 0.88,
        blue: CGFloat = 0.92
    ) throws -> (cgImage: CGImage, nsImage: NSImage) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            )
        )
        ctx.setFillColor(red: red, green: green, blue: blue, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        return (cgImage, nsImage)
    }

    /// Creates a real RGBA geometric `CGImage` and matching `NSImage` (non-QR) to also exercise
    /// alpha-channel backdrop compositing paths cleanly.
    @MainActor
    private func makeGeometricNonQRImage(
        width: Int = 256,
        height: Int = 256
    ) throws -> (cgImage: CGImage, nsImage: NSImage) {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        ctx.setFillColor(red: 0.96, green: 0.97, blue: 0.99, alpha: 1.0)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))

        ctx.setFillColor(red: 0.16, green: 0.35, blue: 0.78, alpha: 1.0)
        ctx.fillEllipse(in: CGRect(x: 48, y: 48, width: 160, height: 160))

        ctx.setFillColor(red: 0.95, green: 0.55, blue: 0.15, alpha: 1.0)
        ctx.fill(CGRect(x: 96, y: 96, width: 64, height: 64))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: width, height: height))
        return (cgImage, nsImage)
    }

    /// Draws a clean programmatic emblem `NSImage` suitable for QR center-logo embedding.
    @MainActor
    private func makeProgrammaticLogoImage(size: Int = 128) throws -> NSImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let ctx = try XCTUnwrap(
            CGContext(
                data: nil,
                width: size,
                height: size,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        )
        let dimension = CGFloat(size)
        let inset = dimension * 0.08
        let outerRect = CGRect(
            x: inset,
            y: inset,
            width: dimension - inset * 2,
            height: dimension - inset * 2
        )

        ctx.setFillColor(red: 0.12, green: 0.30, blue: 0.68, alpha: 1.0)
        ctx.addPath(CGPath(roundedRect: outerRect, cornerWidth: dimension * 0.22, cornerHeight: dimension * 0.22, transform: nil))
        ctx.fillPath()

        let innerInset = dimension * 0.28
        ctx.setFillColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0)
        ctx.fillEllipse(in: CGRect(
            x: innerInset,
            y: innerInset,
            width: dimension - innerInset * 2,
            height: dimension - innerInset * 2
        ))

        let cgImage = try XCTUnwrap(ctx.makeImage())
        return NSImage(cgImage: cgImage, size: NSSize(width: size, height: size))
    }

    // MARK: - 1. Wi-Fi Production Encoder → Reverse-Parser Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testWiFiRoundTripWithSpecialCharactersEncryptionsAndHiddenFlag() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .wifi

        let specialSSID = #"Office;বাংলা,5G:রাজশাহী\"Lab\\Core""#
        let specialPassword = #"P@ss;পাসওয়ার্ড,1:2\"3\\4""#
        let encryptionTypes = QRType.wifi.encryptionOptions

        XCTAssertEqual(encryptionTypes, ["WPA/WPA2", "WPA3", "WPA2-Enterprise (EAP)", "WEP", "None"])

        for encryption in encryptionTypes {
            for isHidden in [false, true] {
                vm.clearWiFiFields()
                vm.wifiSSID = specialSSID
                vm.wifiPassword = specialPassword
                vm.wifiEncryption = encryption
                vm.wifiIsHidden = isHidden

                XCTAssertTrue(vm.isPayloadValid)
                let productionPayload = vm.payload
                XCTAssertEqual(vm.rawEncodedPayload, productionPayload)

                switch encryption {
                case "WPA/WPA2":
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:WPA;"))
                case "WPA3":
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:SAE;"))
                    XCTAssertTrue(productionPayload.contains("T:SAE;"))
                    XCTAssertFalse(productionPayload.contains("T:WPA3;"))
                case "WPA2-Enterprise (EAP)":
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:WPA2-EAP;"))
                case "WEP":
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:WEP;"))
                case "None":
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:nopass;"))
                    XCTAssertFalse(productionPayload.contains(";P:"))
                default:
                    XCTFail("Unexpected Wi-Fi encryption option: \(encryption)")
                }

                let parsed = QRCodeService.parseRawPayload(productionPayload)
                let expectedPassword = encryption == "None" ? "" : specialPassword

                XCTAssertEqual(parsed.qrType, .wifi)
                XCTAssertEqual(
                    parsed,
                    .wifi(
                        ssid: specialSSID,
                        password: expectedPassword,
                        encryption: encryption,
                        isHidden: isHidden
                    ),
                    "Production Wi-Fi vm.payload round-trip failed for encryption=\(encryption), isHidden=\(isHidden)"
                )
            }
        }

        // Verify reverse-parser handles both standard `T:SAE` and legacy/third-party `T:WPA3`
        let saeParsed = QRCodeService.parseRawPayload("WIFI:T:SAE;S:Studio5G;P:saeSecret;H:true;;")
        XCTAssertEqual(
            saeParsed,
            .wifi(ssid: "Studio5G", password: "saeSecret", encryption: "WPA3", isHidden: true)
        )

        let legacyWPA3Parsed = QRCodeService.parseRawPayload("WIFI:T:WPA3;S:LegacyNet;P:legacySecret;H:false;;")
        XCTAssertEqual(
            legacyWPA3Parsed,
            .wifi(ssid: "LegacyNet", password: "legacySecret", encryption: "WPA3", isHidden: false)
        )
    }

    @MainActor
    func testWiFiWPA3EncodesStandardSAEAndDecodesLegacyWPA3Tag() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .wifi
        vm.wifiSSID = "Studio5G"
        vm.wifiPassword = "saeSecret"
        vm.wifiSecurityType = .wpa3
        vm.wifiIsHidden = false

        // Preserve existing Codable / UI rawValue while emitting standard `T:SAE;` on the wire
        XCTAssertEqual(vm.wifiEncryption, QRWiFiSecurityType.wpa3.rawValue)
        XCTAssertEqual(QRWiFiSecurityType.wpa3.wireToken, "SAE")

        let productionPayload = vm.payload
        XCTAssertEqual(productionPayload, "WIFI:T:SAE;S:Studio5G;P:saeSecret;H:false;;")
        XCTAssertTrue(productionPayload.contains("T:SAE;"))
        XCTAssertFalse(productionPayload.contains("T:WPA3;"))

        // Round-trip production payload through reverse-parser back to `.wpa3`
        let parsedProduction = QRCodeService.parseRawPayload(productionPayload)
        XCTAssertEqual(
            parsedProduction,
            .wifi(
                ssid: "Studio5G",
                password: "saeSecret",
                encryption: QRWiFiSecurityType.wpa3.rawValue,
                isHidden: false
            )
        )
        if case let .wifi(_, _, encryption, _, _, _, _, _) = parsedProduction {
            XCTAssertEqual(QRWiFiSecurityType.from(rawOrWireValue: encryption), .wpa3)
        } else {
            XCTFail("Expected .wifi decoded payload for standard T:SAE; WPA3 QR")
        }

        // Backward-compatible decoding of third-party / legacy `WIFI:T:WPA3;...` payloads
        let legacyThirdParty = "WIFI:T:WPA3;S:ThirdPartyWPA3;P:routerPass123;H:true;;"
        let parsedLegacy = QRCodeService.parseRawPayload(legacyThirdParty)
        XCTAssertEqual(
            parsedLegacy,
            .wifi(
                ssid: "ThirdPartyWPA3",
                password: "routerPass123",
                encryption: QRWiFiSecurityType.wpa3.rawValue,
                isHidden: true
            )
        )
        if case let .wifi(_, _, encryption, _, _, _, _, _) = parsedLegacy {
            XCTAssertEqual(QRWiFiSecurityType.from(rawOrWireValue: encryption), .wpa3)
        } else {
            XCTFail("Expected .wifi decoded payload for legacy third-party T:WPA3; QR")
        }
    }

    // MARK: - 1B. Wi-Fi `WPA2-Enterprise (EAP)` Round-Trip & Strict Privacy Redaction

    @MainActor
    func testWiFiWPA2EnterpriseEAPRoundTripAndStrictHistoryPrivacyRedaction() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .wifi

        let specialSSID = #"Corp;বাংলা,5G:Campus\"Net\\01""#
        let secretEAPPassword = #"EAP$ecret;পাস,9:8\"7\\6""#
        let specialIdentity = #"maruf;admin,dev:01\"dept\\corp@example.org"#
        let specialAnonymousIdentity = #"anon;guest,id:2\"outer\\realm@example.org"#

        for eapMethod in QRWiFiEAPMethod.allCases {
            for phase2Method in QRWiFiPhase2Method.allCases {
                for isHidden in [false, true] {
                    vm.clearWiFiFields()
                    vm.wifiSSID = specialSSID
                    vm.wifiPassword = secretEAPPassword
                    vm.wifiSecurityType = .wpa2EAP
                    vm.wifiEAPIdentity = specialIdentity
                    vm.wifiEAPMethod = eapMethod
                    vm.wifiEAPPhase2Method = phase2Method
                    vm.wifiEAPAnonymousIdentity = specialAnonymousIdentity
                    vm.wifiIsHidden = isHidden

                    XCTAssertTrue(vm.isPayloadValid)
                    let productionPayload = vm.payload
                    XCTAssertEqual(vm.rawEncodedPayload, productionPayload)
                    XCTAssertTrue(productionPayload.hasPrefix("WIFI:T:WPA2-EAP;"))
                    XCTAssertTrue(productionPayload.contains(";E:\(eapMethod.rawValue);"))

                    let expectedPhase2: QRWiFiPhase2Method = eapMethod.supportsPhase2 ? phase2Method : .none
                    if let expectedToken = expectedPhase2.wireToken {
                        XCTAssertTrue(productionPayload.contains(";PH2:\(expectedToken);"))
                    } else {
                        XCTAssertFalse(productionPayload.contains(";PH2:"))
                    }

                    let parsed = QRCodeService.parseRawPayload(productionPayload)
                    XCTAssertEqual(parsed.qrType, .wifi)
                    XCTAssertEqual(
                        parsed,
                        .wifi(
                            ssid: specialSSID,
                            password: secretEAPPassword,
                            encryption: QRWiFiSecurityType.wpa2EAP.rawValue,
                            isHidden: isHidden,
                            eapIdentity: specialIdentity,
                            eapMethod: eapMethod,
                            eapPhase2Method: expectedPhase2,
                            eapAnonymousIdentity: specialAnonymousIdentity
                        ),
                        "Production WPA2-EAP round-trip failed for E=\(eapMethod.rawValue), PH2=\(phase2Method.rawValue), H=\(isHidden)"
                    )
                }
            }
        }

        // Strict Privacy Guarantee: recording a WPA2-Enterprise (EAP) QR into History
        // MUST NEVER serialize the EAP password, eapIdentity, or eapAnonymousIdentity to disk,
        // and restoring MUST clear wifiPassword, wifiEAPIdentity, and wifiEAPAnonymousIdentity
        // while preserving SSID, security type, EAP method, Phase 2 method, and hidden flag.
        vm.clearWiFiFields()
        vm.wifiSSID = "EnterpriseLab"
        vm.wifiPassword = secretEAPPassword
        vm.wifiSecurityType = .wpa2EAP
        vm.wifiEAPIdentity = "engineer@corp.example"
        vm.wifiEAPMethod = .peap
        vm.wifiEAPPhase2Method = .mschapv2
        vm.wifiEAPAnonymousIdentity = "anonymous@corp.example"
        vm.wifiIsHidden = true

        vm.recordCurrentQRInHistory(force: true)
        XCTAssertEqual(vm.historyEntries.count, 1)

        let saved = try XCTUnwrap(vm.historyEntries.first)
        XCTAssertTrue(saved.isWiFiPasswordRedacted)
        XCTAssertEqual(saved.displayTitle, "EnterpriseLab")
        XCTAssertTrue(saved.displaySubtitle.contains("WPA2-Enterprise (EAP)"))
        XCTAssertTrue(saved.displaySubtitle.contains("Password not stored"))
        XCTAssertEqual(
            saved.payload,
            .wifi(
                ssid: "EnterpriseLab",
                encryption: QRWiFiSecurityType.wpa2EAP.rawValue,
                isHidden: true,
                eapMethod: "PEAP",
                eapPhase2Method: "MSCHAPV2"
            )
        )

        let rawHistoryJSON = try String(contentsOf: vm.historyStore.historyFileURL, encoding: .utf8)
        XCTAssertTrue(rawHistoryJSON.contains("EnterpriseLab"))
        XCTAssertTrue(rawHistoryJSON.contains(QRWiFiSecurityType.wpa2EAP.rawValue))
        XCTAssertTrue(rawHistoryJSON.contains("PEAP"))
        XCTAssertTrue(rawHistoryJSON.contains("MSCHAPV2"))
        XCTAssertFalse(
            rawHistoryJSON.contains(secretEAPPassword),
            "WPA2-Enterprise EAP password must NEVER be written to history.json"
        )
        XCTAssertFalse(
            rawHistoryJSON.localizedCaseInsensitiveContains("\"password\""),
            "history.json must never contain a password key"
        )
        XCTAssertFalse(
            rawHistoryJSON.contains("engineer@corp.example"),
            "WPA2-Enterprise EAP identity must NEVER be written to history.json"
        )
        XCTAssertFalse(
            rawHistoryJSON.localizedCaseInsensitiveContains("\"eapIdentity\""),
            "history.json must never contain an eapIdentity key"
        )
        XCTAssertFalse(
            rawHistoryJSON.contains("anonymous@corp.example"),
            "WPA2-Enterprise EAP anonymous identity must NEVER be written to history.json"
        )
        XCTAssertFalse(
            rawHistoryJSON.localizedCaseInsensitiveContains("\"eapAnonymousIdentity\""),
            "history.json must never contain an eapAnonymousIdentity key"
        )

        // Mutate to a different network with sensitive credentials/identities, then restore the EAP entry
        vm.wifiSSID = "OtherWiFi"
        vm.wifiPassword = "OtherSecretPassword!"
        vm.wifiSecurityType = .wpa
        vm.wifiEAPIdentity = "stale-user@other.example"
        vm.wifiEAPAnonymousIdentity = "stale-anon@other.example"
        vm.wifiIsHidden = false

        vm.restoreHistoryEntry(saved)
        XCTAssertEqual(vm.selectedType, .wifi)
        XCTAssertEqual(vm.wifiSSID, "EnterpriseLab")
        XCTAssertEqual(vm.wifiSecurityType, .wpa2EAP)
        XCTAssertEqual(vm.wifiEAPMethod, .peap)
        XCTAssertEqual(vm.wifiEAPPhase2Method, .mschapv2)
        XCTAssertTrue(vm.wifiIsHidden)
        XCTAssertEqual(
            vm.wifiPassword,
            "",
            "Restoring an EAP Wi-Fi history entry must always clear wifiPassword"
        )
        XCTAssertEqual(
            vm.wifiEAPIdentity,
            "",
            "Restoring an EAP Wi-Fi history entry must always clear wifiEAPIdentity"
        )
        XCTAssertEqual(
            vm.wifiEAPAnonymousIdentity,
            "",
            "Restoring an EAP Wi-Fi history entry must always clear wifiEAPAnonymousIdentity"
        )

        // Backward-compatible decoding of legacy history.json entries containing EAP identities
        let legacyEAPHistoryJSON = Data(
            #"""
            [{
              "schemaVersion": 1,
              "payload": {
                "kind": "wifi",
                "ssid": "LegacyCorpWiFi",
                "encryption": "WPA2-Enterprise (EAP)",
                "isHidden": true,
                "eapIdentity": "legacy-user@corp.example",
                "eapMethod": "TTLS",
                "eapPhase2Method": "GTC",
                "eapAnonymousIdentity": "legacy-anon@corp.example"
              }
            }]
            """#.utf8
        )
        let decodedLegacyEAP = try JSONDecoder().decode([QRHistoryEntry].self, from: legacyEAPHistoryJSON)
        let legacyEAPEntry = try XCTUnwrap(decodedLegacyEAP.first)
        XCTAssertEqual(
            legacyEAPEntry.payload,
            .wifi(
                ssid: "LegacyCorpWiFi",
                encryption: QRWiFiSecurityType.wpa2EAP.rawValue,
                isHidden: true,
                eapMethod: "TTLS",
                eapPhase2Method: "GTC"
            )
        )
        let reencodedLegacyJSON = String(
            decoding: try JSONEncoder().encode(legacyEAPEntry),
            as: UTF8.self
        )
        XCTAssertTrue(reencodedLegacyJSON.contains("LegacyCorpWiFi"))
        XCTAssertTrue(reencodedLegacyJSON.contains("TTLS"))
        XCTAssertTrue(reencodedLegacyJSON.contains("GTC"))
        XCTAssertFalse(reencodedLegacyJSON.contains("legacy-user@corp.example"))
        XCTAssertFalse(reencodedLegacyJSON.contains("legacy-anon@corp.example"))
        XCTAssertFalse(reencodedLegacyJSON.localizedCaseInsensitiveContains("\"eapIdentity\""))
        XCTAssertFalse(reencodedLegacyJSON.localizedCaseInsensitiveContains("\"eapAnonymousIdentity\""))
    }

    // MARK: - 2. vCard Production Encoder → Reverse-Parser Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testVCardRoundTripWithSpecialCharactersAndBengaliUnicode() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .vcard

        let fullName = "বাংলা নাম; Jr., Sr."
        let organization = "PocketKit; Labs, ঢাকা"
        let title = "Staff Engineer; macOS, Swift — প্রধান"
        let phone = "+880-1711-000123;ext=42,0"
        let email = "contact@pocketkit.example"
        let website = "https://pocketkit.example/বাংলা?tag=a;b,c"
        let singleLineAddress = "রোড ৭; সেক্টর ৩, পদ্মা আবাসিক, রাজশাহী 6000"

        vm.contactName = fullName
        vm.contactOrganization = organization
        vm.contactTitle = title
        vm.contactPhone = phone
        vm.contactEmail = email
        vm.contactWebsite = website
        vm.contactAddress = singleLineAddress

        XCTAssertTrue(vm.isPayloadValid)
        let singleLineProductionPayload = vm.payload
        XCTAssertEqual(vm.rawEncodedPayload, singleLineProductionPayload)

        let expectedSplit = QRCodeService.splitFullName(fullName)
        let parsedSingleLine = QRCodeService.parseRawPayload(singleLineProductionPayload)
        XCTAssertEqual(parsedSingleLine.qrType, .vcard)
        XCTAssertEqual(
            parsedSingleLine,
            .contact(
                QRContactPayload(
                    firstName: expectedSplit.firstName,
                    lastName: expectedSplit.lastName,
                    organization: organization,
                    title: title,
                    mobilePhone: phone,
                    email: email,
                    website: website,
                    street: singleLineAddress
                )
            )
        )

        // Verify multiline address entered on QRCodeViewModel normalizes line breaks cleanly through vm.payload
        vm.contactAddress = "House 12; Road 4, পদ্মা আবাসিক\nরাজশাহী 6000"
        let multilineProductionPayload = vm.payload
        let parsedMultiline = QRCodeService.parseRawPayload(multilineProductionPayload)
        XCTAssertEqual(parsedMultiline.qrType, .vcard)
        XCTAssertEqual(
            parsedMultiline,
            .contact(
                QRContactPayload(
                    firstName: expectedSplit.firstName,
                    lastName: expectedSplit.lastName,
                    organization: organization,
                    title: title,
                    mobilePhone: phone,
                    email: email,
                    website: website,
                    // PocketKit's single-line ADR unescaper normalizes `\n` to `, `
                    street: "House 12; Road 4, পদ্মা আবাসিক, রাজশাহী 6000"
                )
            )
        )
    }

    // MARK: - 2B. Expanded `vCard 3.0` Production Encoder → Reverse-Parser Round-Trip & History Persistence

    @MainActor
    func testExpandedVCard30RoundTripHistoryPersistenceAndLegacyJSONCompat() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectedType = .vcard

        let birthdayDate = try XCTUnwrap(QRCodeService.parseVCardBirthdayDate("1995-08-14"))
        let expectedContact = QRContactPayload(
            firstName: "মারুফ; Jr.",
            lastName: "রহমান, Sr.",
            organization: "PocketKit; Labs, ঢাকা",
            department: "Core; Platform, macOS",
            title: "Staff Engineer; Swift — প্রধান",
            mobilePhone: "+880-1711-000123",
            workPhone: "+880-2-9999888;ext=42",
            homePhone: "+880-1811-555444",
            email: "maruf@pocketkit.example",
            website: "https://pocketkit.example/বাংলা?a=1;b=2",
            street: "রোড ৭; ব্লক বি, পদ্মা আবাসিক",
            city: "রাজশাহী",
            state: "রাজশাহী বিভাগ",
            postalCode: "6000",
            country: "Bangladesh",
            nickname: "Maruf; Dev",
            birthday: "1995-08-14",
            linkedIn: "https://linkedin.com/in/maruf-dev",
            gitHub: "https://github.com/maruf-dev",
            notes: "Line 1: macOS; Swift, vCard 3.0\nLine 2: C:\\Users\\PocketKit\nলাইন ৩: বাংলা নোট"
        )

        vm.contactFirstName = expectedContact.firstName
        vm.contactLastName = expectedContact.lastName
        vm.contactOrganization = expectedContact.organization
        vm.contactDepartment = expectedContact.department
        vm.contactTitle = expectedContact.title
        vm.contactPhone = expectedContact.mobilePhone
        vm.contactWorkPhone = expectedContact.workPhone
        vm.contactHomePhone = expectedContact.homePhone
        vm.contactEmail = expectedContact.email
        vm.contactWebsite = expectedContact.website
        vm.contactStreet = expectedContact.street
        vm.contactCity = expectedContact.city
        vm.contactState = expectedContact.state
        vm.contactPostalCode = expectedContact.postalCode
        vm.contactCountry = expectedContact.country
        vm.contactNickname = expectedContact.nickname
        vm.contactIncludeBirthday = true
        vm.contactBirthday = birthdayDate
        vm.contactLinkedIn = expectedContact.linkedIn
        vm.contactGitHub = expectedContact.gitHub
        vm.contactNotes = expectedContact.notes

        XCTAssertTrue(vm.isPayloadValid)
        let productionPayload = vm.payload
        XCTAssertEqual(vm.rawEncodedPayload, productionPayload)

        let lines = productionPayload.components(separatedBy: "\r\n")
        XCTAssertEqual(lines.first, "BEGIN:VCARD")
        XCTAssertEqual(lines.last, "END:VCARD")
        XCTAssertTrue(lines.contains("VERSION:3.0"))
        XCTAssertTrue(lines.contains(#"N:রহমান\, Sr.;মারুফ\; Jr.;;;"#))
        XCTAssertTrue(lines.contains(#"FN:মারুফ\; Jr. রহমান\, Sr."#))
        XCTAssertTrue(lines.contains(#"ORG:PocketKit\; Labs\, ঢাকা;Core\; Platform\, macOS"#))
        XCTAssertTrue(lines.contains("TEL;TYPE=CELL:+880-1711-000123"))
        XCTAssertTrue(lines.contains(#"TEL;TYPE=WORK:+880-2-9999888\;ext=42"#))
        XCTAssertTrue(lines.contains("TEL;TYPE=HOME:+880-1811-555444"))
        XCTAssertTrue(lines.contains("EMAIL;TYPE=INTERNET:maruf@pocketkit.example"))
        XCTAssertTrue(lines.contains(#"ADR;TYPE=WORK:;;রোড ৭\; ব্লক বি\, পদ্মা আবাসিক;রাজশাহী;রাজশাহী বিভাগ;6000;Bangladesh"#))
        XCTAssertTrue(lines.contains(#"NICKNAME:Maruf\; Dev"#))
        XCTAssertTrue(lines.contains("BDAY:1995-08-14"))
        XCTAssertTrue(lines.contains("X-SOCIALPROFILE;type=linkedin:https://linkedin.com/in/maruf-dev"))
        XCTAssertTrue(lines.contains("X-SOCIALPROFILE;type=github:https://github.com/maruf-dev"))
        XCTAssertTrue(lines.contains(#"NOTE:Line 1: macOS\; Swift\, vCard 3.0\nLine 2: C:\\Users\\PocketKit\nলাইন ৩: বাংলা নোট"#))

        // Full production encoder → reverse-parser round-trip
        let parsed = QRCodeService.parseRawPayload(productionPayload)
        XCTAssertEqual(parsed.qrType, .vcard)
        XCTAssertEqual(parsed, .contact(expectedContact))

        // Verify birthday is omitted cleanly when contactIncludeBirthday is false
        vm.contactIncludeBirthday = false
        XCTAssertFalse(vm.payload.contains("BDAY:"))
        vm.contactIncludeBirthday = true

        // Verify History save → disk reload → clear → restore preserves every expanded field
        vm.recordCurrentQRInHistory(force: true)
        let reloadedStore = QRHistoryStore(baseDirectoryURL: vm.historyStore.baseDirectoryURL)
        let reloadedEntries = reloadedStore.loadEntries()
        let reloadedEntry = try XCTUnwrap(reloadedEntries.first)
        XCTAssertEqual(reloadedEntry.payload, .contact(expectedContact))

        vm.clearContactFields()
        XCTAssertFalse(vm.hasContactFormInput)
        vm.restoreHistoryEntry(reloadedEntry)
        XCTAssertEqual(vm.currentContactPayload, expectedContact)
        XCTAssertTrue(vm.contactIncludeBirthday)
        XCTAssertEqual(QRCodeService.formatVCardBirthday(vm.contactBirthday), "1995-08-14")

        // Verify legacy History JSON on disk (pre-expansion schema) decodes with zero data loss
        let legacyHistoryJSON = Data(
            #"""
            [{
              "schemaVersion": 1,
              "payload": {
                "kind": "contact",
                "name": "Ada Lovelace",
                "organization": "Analytical Engine Labs",
                "title": "Lead Mathematician",
                "phone": "+44-20-7946-0199",
                "email": "ada@example.com",
                "website": "https://example.com/ada",
                "address": "12 St James's Square, London"
              }
            }]
            """#.utf8
        )
        let decodedLegacy = try JSONDecoder().decode([QRHistoryEntry].self, from: legacyHistoryJSON)
        let legacyEntry = try XCTUnwrap(decodedLegacy.first)
        XCTAssertEqual(
            legacyEntry.payload,
            .contact(
                QRContactPayload(
                    firstName: "Ada",
                    lastName: "Lovelace",
                    organization: "Analytical Engine Labs",
                    title: "Lead Mathematician",
                    mobilePhone: "+44-20-7946-0199",
                    email: "ada@example.com",
                    website: "https://example.com/ada",
                    street: "12 St James's Square, London"
                )
            )
        )
    }

    // MARK: - 2C. Legacy vCard Backward-Compatibility Reverse-Parsing

    func testLegacyVCardBackwardCompatibilityParsing() {
        // Legacy vCard with `FN` only (no `N`), plain untyped `TEL:`, plain `EMAIL:`, and flat single-field `ADR`
        let legacyMultiWordVCard = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Ada Lovelace
        ORG:Analytical Engine Labs
        TEL:+1-555-0199
        EMAIL:ada@example.com
        ADR:;;221B Baker St\\, London;;;;
        END:VCARD
        """

        let parsedMultiWord = QRCodeService.parseRawPayload(legacyMultiWordVCard)
        XCTAssertEqual(parsedMultiWord.qrType, .vcard)
        XCTAssertEqual(
            parsedMultiWord,
            .contact(
                QRContactPayload(
                    firstName: "Ada",
                    lastName: "Lovelace",
                    organization: "Analytical Engine Labs",
                    mobilePhone: "+1-555-0199",
                    email: "ada@example.com",
                    street: "221B Baker St, London"
                )
            )
        )

        // Legacy vCard with single-word `FN` without `N` and ultra-flat `ADR:` without semicolons
        let legacyFlatVCard = """
        BEGIN:VCARD
        VERSION:3.0
        FN:Cher
        TEL:555-0100
        ADR:1 Infinite Loop\\, Cupertino
        END:VCARD
        """

        let parsedFlat = QRCodeService.parseRawPayload(legacyFlatVCard)
        XCTAssertEqual(parsedFlat.qrType, .vcard)
        XCTAssertEqual(
            parsedFlat,
            .contact(
                QRContactPayload(
                    firstName: "Cher",
                    lastName: "",
                    mobilePhone: "555-0100",
                    street: "1 Infinite Loop, Cupertino"
                )
            )
        )
    }

    // MARK: - 2D. Single History Delete Alert Title Truncation & Text-Only Country Picker

    func testSingleHistoryDeleteAlertTitleTruncationHelper() {
        // Short string left untouched
        XCTAssertEqual(
            QRHistoryPopoverView.truncatedAlertTitle("https://apple.com"),
            "https://apple.com"
        )

        // Exact 50-character string left untouched without ellipsis
        let exactFifty = String(repeating: "a", count: 50)
        XCTAssertEqual(QRHistoryPopoverView.truncatedAlertTitle(exactFifty), exactFifty)
        XCTAssertFalse(QRHistoryPopoverView.truncatedAlertTitle(exactFifty).hasSuffix("…"))

        // Multi-line, tabbed, and repeated whitespace collapses cleanly into single spaces
        let messyShort = "  PocketKit\n\t   Studio \r\n  QR  "
        XCTAssertEqual(
            QRHistoryPopoverView.truncatedAlertTitle(messyShort),
            "PocketKit Studio QR"
        )

        // Long multi-line string collapses whitespace and clamps cleanly to <= 50 chars + "…"
        let longMultiline = "Line 1: PocketKit\n\tLine 2: Offline macOS QR Studio\r\nLine 3: Extra trailing payload notes that exceed fifty characters"
        let truncated = QRHistoryPopoverView.truncatedAlertTitle(longMultiline)
        XCTAssertFalse(truncated.contains("\n"))
        XCTAssertFalse(truncated.contains("\t"))
        XCTAssertTrue(truncated.hasSuffix("…"))
        XCTAssertLessThanOrEqual(truncated.count, 51)
        XCTAssertEqual(truncated, "Line 1: PocketKit Line 2: Offline macOS QR Studio…")

        // Long Bengali Unicode string (> 50 grapheme clusters; each "বাংলা " is 3 clusters)
        // clamps cleanly on grapheme cluster boundaries without trailing space before "…"
        let longBengali = String(repeating: "বাংলা ", count: 25)
        let truncatedBengali = QRHistoryPopoverView.truncatedAlertTitle(longBengali)
        XCTAssertTrue(truncatedBengali.hasSuffix("…"))
        XCTAssertFalse(truncatedBengali.hasSuffix(" …"))
        XCTAssertLessThanOrEqual(truncatedBengali.count, 51)
    }

    func testCountryPickerListIsTextOnlySortedDeduplicatedAndZeroFlags() {
        let countries = CountryPickerView.allCountryNames
        XCTAssertGreaterThan(countries.count, 180)
        XCTAssertTrue(countries.contains("Bangladesh"))
        XCTAssertTrue(countries.contains("Canada"))
        XCTAssertTrue(countries.contains("United States"))

        // Deduplicated and alphabetically sorted
        XCTAssertEqual(Set(countries).count, countries.count)
        let sorted = countries.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
        XCTAssertEqual(countries, sorted)

        // Strictly ZERO regional indicator flag emojis or pictographic emoji scalars
        for name in countries {
            for scalar in name.unicodeScalars {
                XCTAssertFalse(
                    (0x1F1E6...0x1F1FF).contains(scalar.value),
                    "Country picker must NEVER contain flag emojis: \(name)"
                )
                XCTAssertFalse(
                    scalar.properties.isEmojiPresentation,
                    "Country picker must be plain text only (found emoji in \(name))"
                )
            }
        }

        // Case-insensitive search filtering
        XCTAssertEqual(CountryPickerView.filteredCountryNames(matching: "bangla"), ["Bangladesh"])
        XCTAssertEqual(CountryPickerView.filteredCountryNames(matching: "   "), countries)
    }

    // MARK: - 2E. Country-Aware Postal Code Labels, Offline Subdivisions & Country Sync

    func testAddressRegionCatalogPostalCodeLabels() {
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "United States"), "ZIP Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "US"), "ZIP Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Puerto Rico"), "ZIP Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Philippines"), "ZIP Code")

        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "United Kingdom"), "Postcode")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "GB"), "Postcode")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Australia"), "Postcode")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "New Zealand"), "Postcode")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Singapore"), "Postcode")

        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "India"), "PIN Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Ireland"), "Eircode")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Brazil"), "CEP")

        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Bangladesh"), "Postal Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Canada"), "Postal Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Germany"), "Postal Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "France"), "Postal Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: ""), "Postal Code")
        XCTAssertEqual(AddressRegionCatalog.postalCodeLabel(for: "Unmapped Territory"), "Postal Code")
    }

    @MainActor
    func testAddressRegionCatalogSubdivisionsTextOnlyAndCountrySync() throws {
        // Bangladesh: 8 Divisions including Rajshahi & Dhaka
        XCTAssertEqual(AddressRegionCatalog.subdivisionLabel(for: "Bangladesh"), "Division")
        let bdDivisions = try XCTUnwrap(AddressRegionCatalog.subdivisions(for: "Bangladesh"))
        XCTAssertEqual(bdDivisions.count, 8)
        XCTAssertTrue(bdDivisions.contains("Rajshahi"))
        XCTAssertTrue(bdDivisions.contains("Dhaka"))

        // United States: 50 states + DC including California
        XCTAssertEqual(AddressRegionCatalog.subdivisionLabel(for: "United States"), "State")
        let usStates = try XCTUnwrap(AddressRegionCatalog.subdivisions(for: "United States"))
        XCTAssertGreaterThanOrEqual(usStates.count, 50)
        XCTAssertTrue(usStates.contains("California"))

        // Canada: 13 Provinces & Territories including Alberta & Quebec
        XCTAssertEqual(AddressRegionCatalog.subdivisionLabel(for: "Canada"), "Province")
        let caProvinces = try XCTUnwrap(AddressRegionCatalog.subdivisions(for: "Canada"))
        XCTAssertEqual(caProvinces.count, 13)
        XCTAssertTrue(caProvinces.contains("Alberta"))
        XCTAssertTrue(caProvinces.contains("Quebec"))

        // Unmapped / city-state entries gracefully return nil / empty
        XCTAssertNil(AddressRegionCatalog.subdivisions(for: "Singapore"))
        XCTAssertNil(AddressRegionCatalog.subdivisions(for: "Monaco"))
        XCTAssertNil(AddressRegionCatalog.subdivisions(for: ""))
        XCTAssertNil(AddressRegionCatalog.subdivisions(for: "Atlantis"))
        XCTAssertTrue(AddressRegionCatalog.filteredSubdivisions(for: "Singapore", matching: "a").isEmpty)

        // Strictly text-only (ZERO flags or pictographic emojis)
        for subdivision in bdDivisions + usStates + caProvinces {
            for scalar in subdivision.unicodeScalars {
                XCTAssertFalse(
                    (0x1F1E6...0x1F1FF).contains(scalar.value),
                    "Subdivision picker must NEVER contain flag emojis: \(subdivision)"
                )
                XCTAssertFalse(
                    scalar.properties.isEmojiPresentation,
                    "Subdivision picker must be plain text only (found emoji in \(subdivision))"
                )
            }
        }

        // Country synchronization clears stale state/region values when switching countries
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.selectContactCountry("United States")
        vm.contactState = "California"
        XCTAssertEqual(vm.contactCountry, "United States")
        XCTAssertEqual(vm.contactState, "California")

        vm.selectContactCountry("Bangladesh")
        XCTAssertEqual(vm.contactCountry, "Bangladesh")
        XCTAssertEqual(vm.contactState, "", "Switching country must clear non-matching subdivision")

        vm.contactState = "Rajshahi"
        vm.selectContactCountry("Singapore")
        XCTAssertEqual(vm.contactCountry, "Singapore")
        XCTAssertEqual(vm.contactState, "", "Switching to a city-state must clear stale subdivision")
    }

    // MARK: - 3. URL / Text Round-Trip & Malformed `WIFI:` Prefix Guard (`parseRawPayload`)

    func testURLTextRoundTripAndMalformedWifiPrefixGuard() {
        let normalURL = "https://pocketkit.app/studio?lang=bn&mode=qr#export"
        let parsedURL = QRCodeService.parseRawPayload(normalURL)
        XCTAssertEqual(parsedURL.qrType, .urlText)
        XCTAssertEqual(parsedURL, .urlOrText(normalURL))

        let multilineText = "Line 1: PocketKit Notes\nLine 2: রাজশাহী, বাংলাদেশ\nLine 3: Done"
        let parsedText = QRCodeService.parseRawPayload(multilineText)
        XCTAssertEqual(parsedText.qrType, .urlText)
        XCTAssertEqual(parsedText, .urlOrText(multilineText))

        let malformedWifiInputs = [
            "WIFI: hello world",
            "wifi: ask the front desk for guest access",
            "WIFI: Note: no structured fields here",
            "WIFI:T:WPA;P:secret123;;",
            "WIFI:S:   ;T:nopass;H:false;;"
        ]

        for fakeWifi in malformedWifiInputs {
            let parsed = QRCodeService.parseRawPayload(fakeWifi)
            XCTAssertEqual(parsed.qrType, .urlText, "Malformed Wi-Fi string must stay URL/Text: \(fakeWifi)")
            XCTAssertEqual(parsed, .urlOrText(fakeWifi), "Malformed Wi-Fi string must not lose text: \(fakeWifi)")
        }
    }

    // MARK: - 4. `decodeQRPayload` Round-Trip

    @MainActor
    func testDecodeQRPayloadRoundTripASCIIAndUnicode() throws {
        let originalPayload = "https://pocketkit.app/decode?title=নমস্কার-বাংলা&city=রাজশাহী&ok=1"

        let generated = QRCodeService.shared.generate(
            payload: originalPayload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2
        )

        let nsImage = try XCTUnwrap(generated.image, "Expected generated QR NSImage")
        let cgImage = try XCTUnwrap(
            QRCodeService.extractCGImageForDecoding(from: nsImage),
            "Expected extractable CGImage from generated NSImage"
        )
        let pngData = try XCTUnwrap(generated.data, "Expected generated QR PNG data")

        XCTAssertEqual(QRCodeService.decodeQRPayload(from: nsImage), originalPayload)
        XCTAssertEqual(QRCodeService.decodeQRPayload(from: cgImage), originalPayload)
        XCTAssertEqual(QRCodeService.decodeQRPayload(from: pngData), originalPayload)
    }

    // MARK: - 5. Valid Non-QR Image to `decodeQRPayload`

    @MainActor
    func testDecodeQRPayloadReturnsNilForValidNonQRImages() throws {
        let solid = try makeSolidOpaqueImage()
        XCTAssertNil(QRCodeService.decodeQRPayload(from: solid.nsImage))
        XCTAssertNil(QRCodeService.decodeQRPayload(from: solid.cgImage))

        let geometric = try makeGeometricNonQRImage()
        XCTAssertNil(QRCodeService.decodeQRPayload(from: geometric.nsImage))
        XCTAssertNil(QRCodeService.decodeQRPayload(from: geometric.cgImage))
    }

    // MARK: - 6. `verifyQRCode` (Standard QR)

    @MainActor
    func testVerifyQRCodeStandardStyledQR() throws {
        let payload = "https://pocketkit.app/verify/standard-styled"
        let style = QRStyleOptions(
            moduleStyle: .rounded,
            finderEyeStyle: .soft
        )

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)
    }

    // MARK: - 7. `verifyQRCode` (Transparent Background + Dark Foreground)

    @MainActor
    func testVerifyQRCodeTransparentBackgroundDarkForeground() throws {
        let payload = "https://pocketkit.app/verify/transparent-dark-fg"
        let style = QRStyleOptions(isTransparentBackground: true)

        // Pure black foreground on transparent background
        let blackGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let blackImage = try XCTUnwrap(blackGenerated.image)
        let blackCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: blackImage))

        let blackVerification = QRCodeService.verifyQRCode(
            cgImage: blackCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )

        XCTAssertTrue(blackVerification.isDecodable)
        XCTAssertEqual(blackVerification.decodedPayload, payload)
        XCTAssertTrue(blackVerification.matchesExpectedPayload)
        XCTAssertTrue(blackVerification.isVerified)

        // Compositing pure black modules onto a dark test backdrop produces an unreadable solid black image,
        // proving the white-backing transparent compositing branch is actively exercised above.
        let wrongBackdropVerification = QRCodeService.verifyQRCode(
            cgImage: blackCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: false
        )
        XCTAssertFalse(wrongBackdropVerification.isVerified)

        // Deep navy dark foreground on transparent background
        let deepNavy = Color(red: 0.1, green: 0.2, blue: 0.4)
        let navyGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepNavy,
            backgroundColor: .white,
            dimension: 512,
            margin: 2,
            style: style
        )

        let navyImage = try XCTUnwrap(navyGenerated.image)
        let navyCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: navyImage))

        let navyVerification = QRCodeService.verifyQRCode(
            cgImage: navyCGImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )

        XCTAssertTrue(navyVerification.isDecodable)
        XCTAssertEqual(navyVerification.decodedPayload, payload)
        XCTAssertTrue(navyVerification.matchesExpectedPayload)
        XCTAssertTrue(navyVerification.isVerified)
    }

    // MARK: - 8. `verifyQRCode` (Transparent Background + Light Foreground)

    @MainActor
    func testVerifyQRCodeTransparentBackgroundLightForeground() throws {
        let payload = "https://pocketkit.app/verify/transparent-light-fg"
        let style = QRStyleOptions(isTransparentBackground: true)

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: .white,
            backgroundColor: .black,
            dimension: 512,
            margin: 2,
            style: style
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        // Exercises the light-foreground transparent compositing branch (dark backing compositing)
        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: false
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)

        // Compositing pure white modules onto a white test backdrop produces an unreadable solid white image,
        // proving the dark-backing transparent compositing branch is actively exercised above.
        let wrongBackdropVerification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload,
            isTransparentBackground: true,
            isDarkForeground: true
        )
        XCTAssertFalse(wrongBackdropVerification.isVerified)
    }

    // MARK: - 9. `verifyQRCode` (Deep Ocean Preset & Colored Gradient + Dot Modules)

    @MainActor
    func testVerifyQRCodeDeepOceanPresetWithSolidAndGradientForeground() throws {
        let payload = "https://pocketkit.app/verify/deep-ocean-preset"
        let deepOcean = try XCTUnwrap(
            QRPreset.presets.first { $0.name == "Deep Ocean" },
            "Expected built-in Deep Ocean preset in QRPreset.presets"
        )

        // Exact built-in Deep Ocean preset colors with default sharp/square module & eye geometry
        let solidStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: false
        )

        let solidGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 512,
            margin: 2,
            style: solidStyle
        )

        let solidImage = try XCTUnwrap(solidGenerated.image)
        let solidCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: solidImage))
        let solidVerification = QRCodeService.verifyQRCode(
            cgImage: solidCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(solidVerification.isDecodable)
        XCTAssertEqual(solidVerification.decodedPayload, payload)
        XCTAssertTrue(solidVerification.matchesExpectedPayload)
        XCTAssertTrue(solidVerification.isVerified)

        // Deep Ocean preset combined with PocketKit's colored foreground gradient
        let gradientStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: true,
            gradientEndColor: QRStyleOptions.defaultGradientEndColor,
            gradientDirection: .diagonal
        )

        let gradientGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 512,
            margin: 2,
            style: gradientStyle
        )

        let gradientImage = try XCTUnwrap(gradientGenerated.image)
        let gradientCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: gradientImage))
        let gradientVerification = QRCodeService.verifyQRCode(
            cgImage: gradientCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(gradientVerification.isDecodable)
        XCTAssertEqual(gradientVerification.decodedPayload, payload)
        XCTAssertTrue(gradientVerification.matchesExpectedPayload)
        XCTAssertTrue(gradientVerification.isVerified)
    }

    @MainActor
    func testVerifyQRCodeColoredGradientWithDotModules() throws {
        let payload = "https://pocketkit.app/verify/colored-gradient-dots"
        let deepOcean = try XCTUnwrap(
            QRPreset.presets.first { $0.name == "Deep Ocean" },
            "Expected built-in Deep Ocean preset in QRPreset.presets"
        )

        let dotGradientStyle = QRStyleOptions(
            moduleStyle: .dots,
            finderEyeStyle: .square,
            isTransparentBackground: false,
            useGradient: true,
            gradientEndColor: QRStyleOptions.defaultGradientEndColor,
            gradientDirection: .diagonal
        )

        let generated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .medium,
            foregroundColor: deepOcean.foreground,
            backgroundColor: deepOcean.background,
            dimension: 640,
            margin: 2,
            style: dotGradientStyle
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payload
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payload)
        XCTAssertTrue(verification.matchesExpectedPayload)
        XCTAssertTrue(verification.isVerified)
    }

    // MARK: - 10. `verifyQRCode` (QR with Center Logo)

    @MainActor
    func testVerifyQRCodeWithCenterLogoRemainsScannable() throws {
        let payload = "https://pocketkit.app/verify/center-logo"
        let logo = try makeProgrammaticLogoImage(size: 128)

        let highECStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            centerBackingShape: .roundedSquare,
            centerScale: 0.20,
            centerImageFitMode: .fit
        )

        let highECGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .high,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 640,
            margin: 2,
            logo: logo,
            style: highECStyle,
            autoBoostErrorCorrection: true
        )

        let highECImage = try XCTUnwrap(highECGenerated.image)
        let highECCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: highECImage))
        let highECVerification = QRCodeService.verifyQRCode(
            cgImage: highECCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(highECVerification.isDecodable)
        XCTAssertEqual(highECVerification.decodedPayload, payload)
        XCTAssertTrue(highECVerification.matchesExpectedPayload)
        XCTAssertTrue(highECVerification.isVerified)

        // Also verify Quartile EC with a safe scale and circular backing remains scannable
        let quartileStyle = QRStyleOptions(
            moduleStyle: .sharp,
            finderEyeStyle: .square,
            centerBackingShape: .circle,
            centerScale: 0.16,
            centerImageFitMode: .fit
        )

        let quartileGenerated = QRCodeService.shared.generate(
            payload: payload,
            correctionLevel: .quartile,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 640,
            margin: 2,
            logo: logo,
            style: quartileStyle,
            autoBoostErrorCorrection: false
        )

        let quartileImage = try XCTUnwrap(quartileGenerated.image)
        let quartileCGImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: quartileImage))
        let quartileVerification = QRCodeService.verifyQRCode(
            cgImage: quartileCGImage,
            expectedPayload: payload
        )

        XCTAssertTrue(quartileVerification.isDecodable)
        XCTAssertEqual(quartileVerification.decodedPayload, payload)
        XCTAssertTrue(quartileVerification.matchesExpectedPayload)
        XCTAssertTrue(quartileVerification.isVerified)
    }

    // MARK: - 11. `verifyQRCode` (Mismatched `expectedPayload`)

    @MainActor
    func testVerifyQRCodeMismatchedExpectedPayload() throws {
        let payloadA = "https://pocketkit.app/verify/payload-A"
        let payloadB = "https://pocketkit.app/verify/payload-B"

        let generated = QRCodeService.shared.generate(
            payload: payloadA,
            correctionLevel: .medium,
            foregroundColor: .black,
            backgroundColor: .white,
            dimension: 512,
            margin: 2
        )

        let nsImage = try XCTUnwrap(generated.image)
        let cgImage = try XCTUnwrap(QRCodeService.extractCGImageForDecoding(from: nsImage))

        let verification = QRCodeService.verifyQRCode(
            cgImage: cgImage,
            expectedPayload: payloadB
        )

        XCTAssertTrue(verification.isDecodable)
        XCTAssertEqual(verification.decodedPayload, payloadA)
        XCTAssertFalse(verification.matchesExpectedPayload)
        XCTAssertFalse(verification.isVerified)
    }

    // MARK: - 12. `escapeXMLString` Special Characters

    func testEscapeXMLStringSpecialCharactersAndUnicode() throws {
        let allFive = #"<>&"'"#
        XCTAssertEqual(
            QRCodeService.escapeXMLString(allFive),
            "&lt;&gt;&amp;&quot;&apos;"
        )

        let mixedInput = #"AT&T <script> "বাংলা" & 'রাজশাহী' > 0"#
        let escaped = QRCodeService.escapeXMLString(mixedInput)

        XCTAssertEqual(
            escaped,
            "AT&amp;T &lt;script&gt; &quot;বাংলা&quot; &amp; &apos;রাজশাহী&apos; &gt; 0"
        )
        XCTAssertTrue(escaped.contains("&lt;"))
        XCTAssertTrue(escaped.contains("&gt;"))
        XCTAssertTrue(escaped.contains("&amp;"))
        XCTAssertTrue(escaped.contains("&quot;"))
        XCTAssertTrue(escaped.contains("&apos;"))

        // Zero unescaped raw XML delimiters
        XCTAssertFalse(escaped.contains("<"))
        XCTAssertFalse(escaped.contains(">"))
        XCTAssertFalse(escaped.contains("\""))
        XCTAssertFalse(escaped.contains("'"))

        // Zero standalone unescaped ampersands
        let bareAmpersandRegex = try NSRegularExpression(pattern: "&(?!amp;|lt;|gt;|quot;|apos;)")
        let range = NSRange(escaped.startIndex..<escaped.endIndex, in: escaped)
        XCTAssertEqual(bareAmpersandRegex.numberOfMatches(in: escaped, range: range), 0)

        // Ampersand-first ordering guarantees pre-existing entity text is escaped once
        XCTAssertEqual(QRCodeService.escapeXMLString("&lt;"), "&amp;lt;")
    }

    // MARK: - 13. SVG Caption XML Validity (`XMLParser`)

    @MainActor
    func testSVGCaptionProducesValidXMLWithSpecialCharactersAndBengali() throws {
        let maliciousCaption = #"<script>alert("x") & 'y'</script> বাংলা"#

        for fontStyle in QRCaptionFontStyle.allCases {
            let style = QRStyleOptions(
                captionText: maliciousCaption,
                captionPosition: fontStyle == .sfMono ? .top : .bottom,
                captionFontStyle: fontStyle,
                captionWeight: .semibold
            )

            let generated = QRCodeService.shared.generate(
                payload: "https://pocketkit.app/svg-xml-check",
                correctionLevel: .medium,
                foregroundColor: .black,
                backgroundColor: .white,
                dimension: 512,
                margin: 2,
                style: style
            )

            let svgString = try XCTUnwrap(generated.svgString, "Expected generated SVG string")
            XCTAssertFalse(
                svgString.contains("<script>"),
                "Generated SVG must never contain an unescaped <script> tag"
            )

            let svgData = try XCTUnwrap(svgString.data(using: .utf8))
            let collector = SVGXMLCollector()
            let parser = XMLParser(data: svgData)
            parser.delegate = collector

            XCTAssertTrue(
                parser.parse(),
                "XMLParser failed for fontStyle=\(fontStyle.rawValue): \(String(describing: parser.parserError))"
            )
            XCTAssertNil(parser.parserError)
            XCTAssertTrue(collector.elementNames.contains("svg"))
            XCTAssertTrue(collector.elementNames.contains("text"))
            XCTAssertFalse(collector.elementNames.contains("script"))
            XCTAssertEqual(collector.textContents, [maliciousCaption])
        }
    }
}

// MARK: - XMLParserDelegate Helper

private final class SVGXMLCollector: NSObject, XMLParserDelegate {
    private(set) var elementNames: [String] = []
    private(set) var textContents: [String] = []

    private var isInsideTextElement = false
    private var currentTextBuffer = ""

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        elementNames.append(elementName)
        if elementName == "text" {
            isInsideTextElement = true
            currentTextBuffer = ""
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        if isInsideTextElement {
            currentTextBuffer.append(string)
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "text" {
            textContents.append(currentTextBuffer)
            isInsideTextElement = false
            currentTextBuffer = ""
        }
    }
}
