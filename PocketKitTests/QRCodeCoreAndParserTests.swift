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
            folderStore: QRFolderStore(
                fileURL: tempRoot.appendingPathComponent("qr-folders.json", isDirectory: false)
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

    // MARK: - 14. All 9 Sidebar Templates Order, Symbols, `inputMode` Sync, `Sample` & `Clear`

    @MainActor
    func testAllNineSidebarTemplatesOrderTitlesSymbolsAndSampleClearLifecycle() {
        XCTAssertEqual(
            QRType.sidebarTemplates,
            [.urlText, .wifi, .vcard, .email, .phoneSMS, .event, .location, .whatsapp, .social]
        )
        XCTAssertEqual(QRType.sidebarTemplates.count, 9)
        XCTAssertEqual(
            QRType.sidebarTemplates.map(\.displayTitle),
            ["URL / Text", "Wi-Fi", "Contact", "Email", "Phone / SMS", "Event", "Location", "WhatsApp", "Social"]
        )
        XCTAssertEqual(
            QRType.sidebarTemplates.map(\.sidebarIcon),
            [
                "link",
                "wifi",
                "person.crop.rectangle",
                "envelope",
                "phone.and.waveform",
                "calendar",
                "mappin.and.ellipse",
                "bubble.left.and.bubble.right",
                "at"
            ]
        )

        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        for mode in [QRInputMode.email, .phoneSMS, .event, .location, .whatsapp, .social] {
            vm.inputMode = mode
            XCTAssertEqual(vm.selectedType, mode)
            XCTAssertEqual(vm.inputMode, mode)

            // Initially empty
            XCTAssertFalse(vm.isPayloadValid)
            XCTAssertEqual(vm.payload, "")
            XCTAssertEqual(vm.rawEncodedPayload, "")

            // Load Sample -> becomes valid and reverse-parses back to the same mode
            vm.applySample()
            XCTAssertTrue(vm.isPayloadValid, "Sample must produce a valid payload for \(mode.displayTitle)")
            XCTAssertFalse(vm.payload.isEmpty)
            let parsedSample = QRCodeService.parseRawPayload(vm.payload)
            XCTAssertEqual(parsedSample.qrType, mode)

            // For Phone / SMS, also test Sample in both `.sms` and `.call` action modes
            if mode == .phoneSMS {
                vm.phoneActionMode = .sms
                vm.applySample()
                XCTAssertTrue(vm.isPayloadValid)
                XCTAssertTrue(vm.payload.hasPrefix("SMSTO:"))
                XCTAssertEqual(QRCodeService.parseRawPayload(vm.payload).qrType, .phoneSMS)

                vm.phoneActionMode = .call
                vm.applySample()
                XCTAssertTrue(vm.isPayloadValid)
                XCTAssertTrue(vm.payload.hasPrefix("tel:"))
                XCTAssertEqual(QRCodeService.parseRawPayload(vm.payload).qrType, .phoneSMS)
            }

            // Clear -> returns cleanly to empty invalid state
            switch mode {
            case .email:
                XCTAssertTrue(vm.hasEmailFormInput)
                vm.clearEmailFields()
                XCTAssertFalse(vm.hasEmailFormInput)
            case .phoneSMS:
                XCTAssertTrue(vm.hasPhoneSMSFormInput)
                vm.clearPhoneSMSFields()
                XCTAssertFalse(vm.hasPhoneSMSFormInput)
            case .event:
                XCTAssertTrue(vm.hasEventFormInput)
                vm.clearEventFields()
                XCTAssertFalse(vm.hasEventFormInput)
            case .location:
                XCTAssertTrue(vm.hasLocationFormInput)
                vm.clearLocationFields()
                XCTAssertFalse(vm.hasLocationFormInput)
            case .whatsapp:
                XCTAssertTrue(vm.hasWhatsAppFormInput)
                vm.clearWhatsAppFields()
                XCTAssertFalse(vm.hasWhatsAppFormInput)
            case .social:
                XCTAssertTrue(vm.hasSocialFormInput)
                vm.clearSocialFields()
                XCTAssertFalse(vm.hasSocialFormInput)
            case .urlText, .wifi, .vcard:
                break
            }

            XCTAssertFalse(vm.isPayloadValid)
            XCTAssertEqual(vm.payload, "")
        }
    }

    // MARK: - 15. `Email` (`mailto:` — RFC 6068) Production Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testEmailTemplateProductionRoundTripRFC6068AndBengaliUTF8() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .email

        // Empty `To` must emit empty payload even if optional fields are populated
        vm.emailTo = "   "
        vm.emailSubject = "Draft Subject"
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        // `To`-only must omit trailing `?`
        vm.clearEmailFields()
        vm.emailTo = "  hello+studio@pocketkit.app  "
        XCTAssertTrue(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "mailto:hello+studio@pocketkit.app")
        XCTAssertFalse(vm.payload.contains("?"))
        XCTAssertEqual(
            QRCodeService.parseRawPayload(vm.payload),
            .email(QREmailPayload(to: "hello+studio@pocketkit.app"))
        )

        // Full `To`, `CC`, `BCC`, `Subject`, multi-line `Body` with `& ? = # +` and Bengali UTF-8
        let expectedTo = "support+qr@pocketkit.app"
        let expectedCC = "cc1@pocketkit.app, cc2+dev@pocketkit.app"
        let expectedBCC = "audit@pocketkit.app"
        let expectedSubject = "রিলিজ আপডেট: Q&A? v1=2+3 #বাংলা"
        let expectedBody = "প্রিয় টিম,\nপ্রশ্ন? param1=a&param2=b+c #ট্যাগ\nধন্যবাদ!"

        vm.emailTo = "  \(expectedTo)  "
        vm.emailCC = expectedCC
        vm.emailBCC = expectedBCC
        vm.emailSubject = expectedSubject
        vm.emailBody = expectedBody

        XCTAssertTrue(vm.isPayloadValid)
        let productionPayload = vm.payload
        XCTAssertTrue(productionPayload.hasPrefix("mailto:support+qr@pocketkit.app?"))
        XCTAssertFalse(productionPayload.contains(" "), "Spaces must be percent-encoded as %20")
        XCTAssertFalse(productionPayload.contains("\n"), "Newlines must be percent-encoded as %0A")
        XCTAssertTrue(productionPayload.contains("%20"))
        XCTAssertTrue(productionPayload.contains("%0A"))
        XCTAssertTrue(productionPayload.contains("%26"))
        XCTAssertTrue(productionPayload.contains("%3F"))
        XCTAssertTrue(productionPayload.contains("%3D"))
        XCTAssertTrue(productionPayload.contains("%2B"))

        let parsed = QRCodeService.parseRawPayload(productionPayload)
        XCTAssertEqual(parsed.qrType, .email)
        XCTAssertEqual(
            parsed,
            .email(
                QREmailPayload(
                    to: expectedTo,
                    cc: expectedCC,
                    bcc: expectedBCC,
                    subject: expectedSubject,
                    body: expectedBody
                )
            )
        )

        // Case-insensitive `MAILTO:` reverse-parse
        let upperParsed = QRCodeService.parseRawPayload("MAILTO:info@pocketkit.app?SUBJECT=Hello%20 C%2B%2B")
        XCTAssertEqual(
            upperParsed,
            .email(QREmailPayload(to: "info@pocketkit.app", subject: "Hello  C++"))
        )
    }

    // MARK: - 16. Unified `Phone / SMS` (`tel:` & `SMSTO:`) Production Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testUnifiedPhoneSMSTemplateCallAndSMSModesRoundTripColonsBengaliAndLegacyURIs() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .phoneSMS

        // Verify exact compatibility summaries for Call and SMS action modes
        XCTAssertEqual(
            QRPhoneActionMode.call.compatibilitySummary,
            "iOS & Android Camera Ready • Prompts to dial number"
        )
        XCTAssertEqual(
            QRPhoneActionMode.sms.compatibilitySummary,
            "iOS & Android Camera Ready • Pre-fills Messages app"
        )

        // Empty / non-digit phone must produce empty payload in both `.call` and `.sms`
        vm.phoneActionMode = .call
        vm.phoneSMSNumber = "   --- ()   "
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        vm.phoneActionMode = .sms
        vm.phoneSMSNumber = " + () -- "
        vm.phoneSMSMessage = "Hello"
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        // Explicit `.call` action ALWAYS emits `tel:<sanitizedNumber>` even if a draft message exists
        vm.phoneActionMode = .call
        vm.phoneSMSNumber = "+880 1712-345678"
        vm.phoneSMSMessage = "Leftover draft text must not trigger SMSTO in Call mode"
        XCTAssertTrue(vm.isPayloadValid)
        let callPayload = vm.payload
        XCTAssertEqual(callPayload, "tel:+8801712345678")
        XCTAssertEqual(vm.suggestedExportFileName(extension: "png"), "PocketKit-Phone.png")

        let parsedCall = QRCodeService.parseRawPayload(callPayload)
        XCTAssertEqual(parsedCall.qrType, .phoneSMS)
        XCTAssertEqual(
            parsedCall,
            .phoneSMS(QRPhoneSMSPayload(action: .call, phoneNumber: "+8801712345678", message: ""))
        )

        // Switching `.call` -> `.sms` preserves the entered phone number
        vm.phoneActionMode = .sms
        XCTAssertEqual(vm.phoneSMSNumber, "+880 1712-345678")
        XCTAssertEqual(vm.suggestedExportFileName(extension: "png"), "PocketKit-SMS.png")

        // Explicit `.sms` with empty message emits `SMSTO:<sanitizedNumber>:`
        vm.phoneSMSNumber = "+880 (1712) 345-678"
        vm.phoneSMSMessage = ""
        XCTAssertTrue(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "SMSTO:+8801712345678:")
        XCTAssertEqual(
            QRCodeService.parseRawPayload(vm.payload),
            .phoneSMS(QRPhoneSMSPayload(action: .sms, phoneNumber: "+8801712345678", message: ""))
        )

        // Explicit `.sms` with international number + multi-line Bengali UTF-8 message containing colons (`:`)
        let colonRichMessage = "মিটিং: সকাল ১০:৩০\nNote: Gate A:B:04 — সময়মতো আসবেন"
        vm.phoneSMSNumber = "  +880 1712-345678  "
        vm.phoneSMSMessage = colonRichMessage

        XCTAssertTrue(vm.isPayloadValid)
        let smsPayload = vm.payload
        XCTAssertEqual(smsPayload, "SMSTO:+8801712345678:\(colonRichMessage)")

        let parsedSMS = QRCodeService.parseRawPayload(smsPayload)
        XCTAssertEqual(parsedSMS.qrType, .phoneSMS)
        XCTAssertEqual(
            parsedSMS,
            .phoneSMS(
                QRPhoneSMSPayload(
                    action: .sms,
                    phoneNumber: "+8801712345678",
                    message: colonRichMessage
                )
            )
        )

        // Local formatted number without leading `+` in `.call` mode + case-insensitive `TEL:`
        vm.phoneActionMode = .call
        vm.phoneSMSNumber = "(415) 555-0199"
        XCTAssertEqual(vm.payload, "tel:4155550199")
        XCTAssertEqual(
            QRCodeService.parseRawPayload("TEL:+880 (1811) 222-333"),
            .phoneSMS(QRPhoneSMSPayload(action: .call, phoneNumber: "+8801811222333", message: ""))
        )

        // Backward-compatible decoding of `sms:<num>?body=...` (with `%2B` & Bengali) and bare `SMS:<num>`
        let decodedSMSURIWithBody = QRCodeService.parseRawPayload("sms:+8801712345678?body=Hello%20World%20%2B%20%E0%A6%AC%E0%A6%BE%E0%A6%82%E0%A6%B2%E0%A6%BE")
        XCTAssertEqual(
            decodedSMSURIWithBody,
            .phoneSMS(QRPhoneSMSPayload(action: .sms, phoneNumber: "+8801712345678", message: "Hello World + বাংলা"))
        )

        let decodedBareSMSURI = QRCodeService.parseRawPayload("SMS:+880-1712-345678")
        XCTAssertEqual(
            decodedBareSMSURI,
            .phoneSMS(QRPhoneSMSPayload(action: .sms, phoneNumber: "+8801712345678", message: ""))
        )
    }

    // MARK: - 17. `Event` (`VCALENDAR` / `VEVENT` — RFC 5545) Timed UTC, All-Day Exclusive `DTEND` & Bare `VEVENT`

    @MainActor
    func testEventTemplateTimedUTCAllDayExclusiveDTENDAutoGuardAndBareVEvent() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .event

        // Empty title must emit empty payload
        vm.eventTitle = "   "
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        // 1. Timed UTC Event with RFC 5545 special characters (`; , \ \n`) and Bengali UTF-8
        var utcCalendar = Calendar(identifier: .gregorian)
        utcCalendar.timeZone = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let timedStart = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 9, minute: 30, second: 0))
        )
        let timedEnd = try XCTUnwrap(
            utcCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25, hour: 11, minute: 0, second: 0))
        )

        let specialTitle = #"রিলিজ মিটিং; Phase 1, v2\core"#
        let specialLocation = #"ঢাকা স্টুডিও; রুম ৪, ব্লক এ\বি"#
        let specialDescription = "Line 1: Review; QA, Path C:\\Docs\\QR\nলাইন ২: বাংলা বিবরণ"

        vm.eventTitle = specialTitle
        vm.eventLocation = specialLocation
        vm.eventIsAllDay = false
        vm.eventStartDate = timedStart
        vm.eventEndDate = timedEnd
        vm.eventDescription = specialDescription

        XCTAssertTrue(vm.isPayloadValid)
        let timedPayload = vm.payload
        let timedLines = timedPayload.components(separatedBy: "\r\n")
        XCTAssertEqual(timedLines.first, "BEGIN:VCALENDAR")
        XCTAssertEqual(timedLines.last, "END:VCALENDAR")
        XCTAssertTrue(timedLines.contains("VERSION:2.0"))
        XCTAssertTrue(timedLines.contains("BEGIN:VEVENT"))
        XCTAssertTrue(timedLines.contains("END:VEVENT"))
        XCTAssertTrue(timedLines.contains("DTSTART:20261225T093000Z"))
        XCTAssertTrue(timedLines.contains("DTEND:20261225T110000Z"))
        XCTAssertTrue(timedLines.contains(#"SUMMARY:রিলিজ মিটিং\; Phase 1\, v2\\core"#))
        XCTAssertTrue(timedLines.contains(#"LOCATION:ঢাকা স্টুডিও\; রুম ৪\, ব্লক এ\\বি"#))
        XCTAssertTrue(timedLines.contains(#"DESCRIPTION:Line 1: Review\; QA\, Path C:\\Docs\\QR\nলাইন ২: বাংলা বিবরণ"#))

        let parsedTimed = QRCodeService.parseRawPayload(timedPayload)
        XCTAssertEqual(parsedTimed.qrType, .event)
        XCTAssertEqual(
            parsedTimed,
            .event(
                QREventPayload(
                    title: specialTitle,
                    location: specialLocation,
                    isAllDay: false,
                    startDate: timedStart,
                    endDate: timedEnd,
                    eventDescription: specialDescription
                )
            )
        )

        // 2. All-Day Event (single-day AND multi-day) verifying RFC 5545 exclusive `DTEND` (+1 day encode / -1 day decode)
        var localCalendar = Calendar(identifier: .gregorian)
        localCalendar.timeZone = .current
        let singleDayStart = try XCTUnwrap(
            localCalendar.date(from: DateComponents(year: 2026, month: 12, day: 25))
        )
        let multiDayEnd = try XCTUnwrap(
            localCalendar.date(from: DateComponents(year: 2026, month: 12, day: 27))
        )

        vm.clearEventFields()
        vm.eventTitle = "বিজয় মেলা ও বার্ষিক ছুটি"
        vm.eventLocation = "ঢাকা, বাংলাদেশ"
        vm.eventIsAllDay = true
        vm.eventStartDate = singleDayStart
        vm.eventEndDate = singleDayStart

        let singleAllDayPayload = vm.payload
        let singleAllDayLines = singleAllDayPayload.components(separatedBy: "\r\n")
        XCTAssertTrue(singleAllDayLines.contains("DTSTART;VALUE=DATE:20261225"))
        XCTAssertTrue(
            singleAllDayLines.contains("DTEND;VALUE=DATE:20261226"),
            "Single-day all-day RFC 5545 VEVENT must encode exclusive DTEND = startDay + 1 day"
        )

        let parsedSingleAllDay = QRCodeService.parseRawPayload(singleAllDayPayload)
        XCTAssertEqual(
            parsedSingleAllDay,
            .event(
                QREventPayload(
                    title: "বিজয় মেলা ও বার্ষিক ছুটি",
                    location: "ঢাকা, বাংলাদেশ",
                    isAllDay: true,
                    startDate: singleDayStart,
                    endDate: singleDayStart,
                    eventDescription: ""
                )
            )
        )

        // Multi-day All-Day event (Dec 25 through Dec 27 inclusive -> wire DTEND 20261228 -> decoded Dec 27)
        vm.eventEndDate = multiDayEnd
        let multiAllDayPayload = vm.payload
        XCTAssertTrue(multiAllDayPayload.contains("DTSTART;VALUE=DATE:20261225"))
        XCTAssertTrue(multiAllDayPayload.contains("DTEND;VALUE=DATE:20261228"))
        XCTAssertEqual(
            QRCodeService.parseRawPayload(multiAllDayPayload),
            .event(
                QREventPayload(
                    title: "বিজয় মেলা ও বার্ষিক ছুটি",
                    location: "ঢাকা, বাংলাদেশ",
                    isAllDay: true,
                    startDate: singleDayStart,
                    endDate: multiDayEnd,
                    eventDescription: ""
                )
            )
        )

        // 3. Date Auto-Guard: moving Start past End advances End; moving End before Start clamps End >= Start
        let laterDate = singleDayStart.addingTimeInterval(86_400 * 5)
        let earlierDate = singleDayStart.addingTimeInterval(-86_400 * 2)
        vm.eventStartDate = laterDate
        XCTAssertEqual(vm.eventEndDate, laterDate)
        vm.eventEndDate = earlierDate
        XCTAssertEqual(vm.eventEndDate, laterDate)

        // 4. Bare `BEGIN:VEVENT ... END:VEVENT` decoding (without `VCALENDAR` wrapper, floating local time)
        let floatingStart = try XCTUnwrap(
            localCalendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 14, minute: 15, second: 0))
        )
        let floatingEnd = try XCTUnwrap(
            localCalendar.date(from: DateComponents(year: 2026, month: 11, day: 10, hour: 15, minute: 45, second: 0))
        )
        let bareVEvent = """
        BEGIN:VEVENT
        SUMMARY:Bare Event\\; স্টুডিও সেশন
        DTSTART:20261110T141500
        DTEND:20261110T154500
        LOCATION:Rajshahi\\, BD
        DESCRIPTION:Offline calendar QR
        END:VEVENT
        """
        let parsedBare = QRCodeService.parseRawPayload(bareVEvent)
        XCTAssertEqual(parsedBare.qrType, .event)
        XCTAssertEqual(
            parsedBare,
            .event(
                QREventPayload(
                    title: "Bare Event; স্টুডিও সেশন",
                    location: "Rajshahi, BD",
                    isAllDay: false,
                    startDate: floatingStart,
                    endDate: floatingEnd,
                    eventDescription: "Offline calendar QR"
                )
            )
        )
    }

    // MARK: - 18. `Location` (3 Map Formats, Bengali Labels, Validation & Normal URL Fallback)

    @MainActor
    func testLocationTemplateThreeFormatsBengaliLabelsValidationAndURLFallback() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .location

        // Verify exact Compatibility Info Strip copy for all 3 formats
        XCTAssertEqual(
            QRLocationFormat.googleMaps.compatibilitySummary,
            "Universal iOS & Android Camera Ready • Opens Google Maps"
        )
        XCTAssertEqual(
            QRLocationFormat.appleMaps.compatibilitySummary,
            "Best for iOS & macOS • Opens Apple Maps"
        )
        XCTAssertEqual(
            QRLocationFormat.geoURI.compatibilitySummary,
            "Native on Android • iOS Camera may not open geo: links"
        )

        let lat = "23.7340"
        let lon = "90.3928"
        let bengaliLabel = "ঢাকা বিশ্ববিদ্যালয় (TSC) & শাহবাগ"

        for format in QRLocationFormat.allCases {
            // A. Without place label
            vm.clearLocationFields()
            vm.locationFormat = format
            vm.locationLatitude = lat
            vm.locationLongitude = lon
            vm.locationLabel = ""

            XCTAssertNil(vm.locationCoordinateValidationMessage)
            XCTAssertTrue(vm.isPayloadValid)
            let unlabeledPayload = vm.payload

            switch format {
            case .googleMaps:
                XCTAssertEqual(unlabeledPayload, "https://maps.google.com/?q=23.7340,90.3928")
            case .appleMaps:
                XCTAssertEqual(unlabeledPayload, "https://maps.apple.com/?ll=23.7340,90.3928")
            case .geoURI:
                XCTAssertEqual(unlabeledPayload, "geo:23.7340,90.3928")
            }

            let parsedUnlabeled = QRCodeService.parseRawPayload(unlabeledPayload)
            XCTAssertEqual(parsedUnlabeled.qrType, .location)
            XCTAssertEqual(
                parsedUnlabeled,
                .location(QRLocationPayload(latitude: lat, longitude: lon, label: "", format: format))
            )

            // B. With spaced / parenthesized / Bengali UTF-8 place label
            vm.locationLabel = bengaliLabel
            XCTAssertTrue(vm.isPayloadValid)
            let labeledPayload = vm.payload
            XCTAssertFalse(labeledPayload.contains(" "))

            switch format {
            case .googleMaps:
                XCTAssertTrue(labeledPayload.hasPrefix("https://maps.google.com/?q=23.7340,90.3928("))
                XCTAssertTrue(labeledPayload.hasSuffix(")"))
            case .appleMaps:
                XCTAssertTrue(labeledPayload.hasPrefix("https://maps.apple.com/?ll=23.7340,90.3928&q="))
            case .geoURI:
                XCTAssertTrue(labeledPayload.hasPrefix("geo:23.7340,90.3928?q=23.7340,90.3928("))
                XCTAssertTrue(labeledPayload.hasSuffix(")"))
            }

            let parsedLabeled = QRCodeService.parseRawPayload(labeledPayload)
            XCTAssertEqual(parsedLabeled.qrType, .location)
            XCTAssertEqual(
                parsedLabeled,
                .location(QRLocationPayload(latitude: lat, longitude: lon, label: bengaliLabel, format: format)),
                "Location round-trip failed for format=\(format.rawValue)"
            )
        }

        // Verify `google.com/maps` coordinate link parses into `.location`
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://www.google.com/maps?q=23.8103,90.4125"),
            .location(QRLocationPayload(latitude: "23.8103", longitude: "90.4125", label: "", format: .googleMaps))
        )

        // Out-of-range & non-numeric coordinate rejection (`lat: 95`, `lon: 200` -> empty payload + inline warning)
        let invalidCoordinatePairs: [(lat: String, lon: String)] = [
            ("95", "90.4125"),
            ("23.8103", "200"),
            ("95", "200"),
            ("-90.01", "0"),
            ("0", "-180.01"),
            ("north", "90.4125")
        ]
        for pair in invalidCoordinatePairs {
            vm.locationLatitude = pair.lat
            vm.locationLongitude = pair.lon
            XCTAssertFalse(
                vm.isPayloadValid,
                "Expected out-of-range/invalid coordinates (\(pair.lat), \(pair.lon)) to be invalid"
            )
            XCTAssertEqual(
                vm.payload,
                "",
                "Expected empty payload for invalid coordinates (\(pair.lat), \(pair.lon))"
            )
            XCTAssertNotNil(
                vm.locationCoordinateValidationMessage,
                "Expected inline coordinate validation message for (\(pair.lat), \(pair.lon))"
            )
        }

        // Confirm normal non-map URLs (and non-coordinate search URLs) remain `.urlText`
        for normalURL in [
            "https://apple.com",
            "https://www.google.com/search?q=swift+macos",
            "https://pocketkit.app/?q=23.8103,90.4125",
            "https://maps.google.com/?q=Cupertino+CA"
        ] {
            let parsed = QRCodeService.parseRawPayload(normalURL)
            XCTAssertEqual(parsed.qrType, .urlText, "Normal URL must remain .urlText: \(normalURL)")
            XCTAssertEqual(parsed, .urlOrText(normalURL))
        }
    }

    // MARK: - 19. `WhatsApp` (`https://wa.me/...`) Production Round-Trip (`vm.payload` → `parseRawPayload`)

    @MainActor
    func testWhatsAppTemplateProductionRoundTripRFC3986BengaliAndURLGuards() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .whatsapp

        // Empty / non-digit phone must produce empty payload even when message is present
        vm.whatsappPhoneNumber = " + () -- "
        vm.whatsappMessage = "Hello!"
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        // Phone-only with punctuation strips to digits only and omits `?text=`
        vm.clearWhatsAppFields()
        vm.whatsappPhoneNumber = "+1 (555) 012-3456"
        XCTAssertTrue(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "https://wa.me/15550123456")
        XCTAssertFalse(vm.payload.contains("?"))
        XCTAssertEqual(vm.suggestedExportFileName(extension: "png"), "PocketKit-WhatsApp.png")
        XCTAssertEqual(
            QRCodeService.parseRawPayload(vm.payload),
            .whatsapp(QRWhatsAppPayload(phoneNumber: "+15550123456", message: ""))
        )

        // Leading `"00"` international prefix is stripped when length > 2
        vm.whatsappPhoneNumber = "00880 (1712) 345-678"
        vm.whatsappMessage = ""
        XCTAssertEqual(vm.payload, "https://wa.me/8801712345678")
        XCTAssertEqual(
            QRCodeService.parseRawPayload(vm.payload),
            .whatsapp(QRWhatsAppPayload(phoneNumber: "+8801712345678", message: ""))
        )

        // Full multi-line message with `& ? = # +` and Bengali UTF-8 round-trips preserving literal `+`
        let richMessage = "হ্যালো! অর্ডার #42?\nItem A+B = 100% & ডেলিভারি আজ!"
        vm.whatsappPhoneNumber = "+880 1712-345678"
        vm.whatsappMessage = richMessage

        XCTAssertTrue(vm.isPayloadValid)
        let productionPayload = vm.payload
        XCTAssertTrue(productionPayload.hasPrefix("https://wa.me/8801712345678?text="))
        XCTAssertFalse(productionPayload.contains(" "))
        XCTAssertFalse(productionPayload.contains("\n"))
        XCTAssertTrue(productionPayload.contains("%20"))
        XCTAssertTrue(productionPayload.contains("%0A"))
        XCTAssertTrue(productionPayload.contains("%26"))
        XCTAssertTrue(productionPayload.contains("%3F"))
        XCTAssertTrue(productionPayload.contains("%3D"))
        XCTAssertTrue(productionPayload.contains("%23"))
        XCTAssertTrue(productionPayload.contains("%2B"))

        let parsed = QRCodeService.parseRawPayload(productionPayload)
        XCTAssertEqual(parsed.qrType, .whatsapp)
        XCTAssertEqual(
            parsed,
            .whatsapp(QRWhatsAppPayload(phoneNumber: "+8801712345678", message: richMessage))
        )

        // Reverse-parsing `api.whatsapp.com/send?phone=...&text=...` preserves literal `+` and Bengali UTF-8
        let apiURL = "https://api.whatsapp.com/send?phone=8801712345678&text=Hello%20%2B%20%E0%A6%AC%E0%A6%BE%E0%A6%82%E0%A6%B2%E0%A6%BE"
        let parsedAPI = QRCodeService.parseRawPayload(apiURL)
        XCTAssertEqual(parsedAPI.qrType, .whatsapp)
        XCTAssertEqual(
            parsedAPI,
            .whatsapp(QRWhatsAppPayload(phoneNumber: "+8801712345678", message: "Hello + বাংলা"))
        )

        // Non-chat WhatsApp URLs must safely stay `.urlText`
        for guardedURL in [
            "https://whatsapp.com",
            "https://www.whatsapp.com/download",
            "https://web.whatsapp.com",
            "https://wa.me/message/ABC123XYZ"
        ] {
            let result = QRCodeService.parseRawPayload(guardedURL)
            XCTAssertEqual(result.qrType, .urlText, "Guarded WhatsApp URL must remain .urlText: \(guardedURL)")
            XCTAssertEqual(result, .urlOrText(guardedURL))
        }
    }

    // MARK: - 20. `Social` (9 Offline Platforms, Handle Normalization, Aliases & URL Guards)

    @MainActor
    func testSocialTemplateAllNinePlatformsNormalizationAliasesAndURLGuards() {
        // Strictly 9 platforms — NO TikTok
        XCTAssertEqual(
            QRSocialPlatform.allCases,
            [.linkedin, .github, .instagram, .x, .threads, .reddit, .youtube, .facebook, .telegram]
        )
        XCTAssertEqual(QRSocialPlatform.allCases.count, 9)
        for platform in QRSocialPlatform.allCases {
            XCTAssertFalse(platform.rawValue.localizedCaseInsensitiveContains("tiktok"))
            XCTAssertFalse(platform.exportFilenameSlug.localizedCaseInsensitiveContains("tiktok"))
            XCTAssertEqual(
                platform.compatibilitySummary,
                "iOS & Android Camera Ready • Opens \(platform.rawValue) profile"
            )
        }

        // Dynamic placeholder hints
        XCTAssertEqual(QRSocialPlatform.reddit.handlePlaceholder, "u/username")
        XCTAssertEqual(QRSocialPlatform.threads.handlePlaceholder, "@handle")
        XCTAssertEqual(QRSocialPlatform.youtube.handlePlaceholder, "@handle")
        XCTAssertEqual(QRSocialPlatform.github.handlePlaceholder, "username")
        XCTAssertEqual(QRSocialPlatform.linkedin.handlePlaceholder, "username")

        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .social

        // 1. Round-trip ALL 9 platforms through real `vm.payload` -> `parseRawPayload`
        let expectedURLsByPlatform: [(platform: QRSocialPlatform, handle: String, expectedURL: String)] = [
            (.linkedin, "jane-doe", "https://www.linkedin.com/in/jane-doe"),
            (.github, "pocketkit-app", "https://github.com/pocketkit-app"),
            (.instagram, "pocketkit.studio", "https://www.instagram.com/pocketkit.studio"),
            (.x, "pocketkit_mac", "https://x.com/pocketkit_mac"),
            (.threads, "pocketkit.app", "https://www.threads.com/@pocketkit.app"),
            (.reddit, "pocketkit_dev", "https://www.reddit.com/user/pocketkit_dev"),
            (.youtube, "PocketKitApp", "https://www.youtube.com/@PocketKitApp"),
            (.facebook, "pocketkit.official", "https://www.facebook.com/pocketkit.official"),
            (.telegram, "pocketkit_bot", "https://t.me/pocketkit_bot")
        ]

        for entry in expectedURLsByPlatform {
            vm.socialPlatform = entry.platform
            vm.socialHandle = entry.handle

            XCTAssertTrue(vm.isPayloadValid)
            let productionPayload = vm.payload
            XCTAssertEqual(productionPayload, entry.expectedURL)
            XCTAssertEqual(vm.encodedSocialPayload, entry.expectedURL)
            XCTAssertEqual(
                vm.suggestedExportFileName(extension: "png"),
                "PocketKit-\(entry.platform.exportFilenameSlug).png"
            )

            let parsed = QRCodeService.parseRawPayload(productionPayload)
            XCTAssertEqual(parsed.qrType, .social)
            XCTAssertEqual(
                parsed,
                .social(QRSocialPayload(platform: entry.platform, handle: entry.handle)),
                "Social round-trip failed for platform=\(entry.platform.rawValue)"
            )
        }

        // 2. Smart Handle Normalization (leading `@`, slashes, Reddit `u/` / `user/`, pasted platform URLs)
        let normalizationCases: [(platform: QRSocialPlatform, rawInput: String, expectedURL: String)] = [
            (.github, "  @octocat  ", "https://github.com/octocat"),
            (.github, "/octocat/", "https://github.com/octocat"),
            (.github, "https://github.com/octocat", "https://github.com/octocat"),
            (.github, "github.com/octocat/", "https://github.com/octocat"),
            (.linkedin, "in/jane-doe", "https://www.linkedin.com/in/jane-doe"),
            (.linkedin, "https://www.linkedin.com/in/jane-doe/", "https://www.linkedin.com/in/jane-doe"),
            (.linkedin, "linkedin.com/in/jane-doe", "https://www.linkedin.com/in/jane-doe"),
            (.threads, "@pocketkit", "https://www.threads.com/@pocketkit"),
            (.threads, "https://www.threads.net/@pocketkit", "https://www.threads.com/@pocketkit"),
            (.threads, "threads.com/@pocketkit/", "https://www.threads.com/@pocketkit"),
            (.reddit, "u/spez", "https://www.reddit.com/user/spez"),
            (.reddit, "U/spez", "https://www.reddit.com/user/spez"),
            (.reddit, "user/spez", "https://www.reddit.com/user/spez"),
            (.reddit, "https://www.reddit.com/u/spez", "https://www.reddit.com/user/spez"),
            (.reddit, "reddit.com/user/spez/", "https://www.reddit.com/user/spez"),
            (.youtube, "@PocketKitApp", "https://www.youtube.com/@PocketKitApp"),
            (.youtube, "https://www.youtube.com/@PocketKitApp", "https://www.youtube.com/@PocketKitApp"),
            (.telegram, "https://t.me/pocketkit_news", "https://t.me/pocketkit_news")
        ]

        for testCase in normalizationCases {
            vm.socialPlatform = testCase.platform
            vm.socialHandle = testCase.rawInput
            XCTAssertEqual(
                vm.payload,
                testCase.expectedURL,
                "Normalization failed for platform=\(testCase.platform.rawValue), input=\(testCase.rawInput)"
            )
            XCTAssertFalse(
                vm.payload.contains("https://github.com/https://"),
                "Normalized social URL must never double-prefix URLs"
            )
        }

        // Bare root URL or whitespace must emit empty payload
        vm.socialPlatform = .github
        vm.socialHandle = "https://github.com/"
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        vm.socialPlatform = .linkedin
        vm.socialHandle = "   "
        XCTAssertFalse(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "")

        // 3. Reverse-parser domain & path aliases
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://twitter.com/pocketkit"),
            .social(QRSocialPayload(platform: .x, handle: "pocketkit"))
        )
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://www.threads.net/@pocketkit"),
            .social(QRSocialPayload(platform: .threads, handle: "pocketkit"))
        )
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://www.threads.com/@pocketkit"),
            .social(QRSocialPayload(platform: .threads, handle: "pocketkit"))
        )
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://www.reddit.com/u/pocketkit"),
            .social(QRSocialPayload(platform: .reddit, handle: "pocketkit"))
        )
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://old.reddit.com/user/pocketkit/"),
            .social(QRSocialPayload(platform: .reddit, handle: "pocketkit"))
        )
        XCTAssertEqual(
            QRCodeService.parseRawPayload("https://telegram.me/pocketkit"),
            .social(QRSocialPayload(platform: .telegram, handle: "pocketkit"))
        )

        // 4. Strict Deep-Link / Content / Subreddit / Unsupported Platform Guards stay `.urlText`
        for nonProfileURL in [
            "https://github.com/apple/swift",
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            "https://x.com/pocketkit/status/1234567890",
            "https://www.instagram.com/p/Cxyz123/",
            "https://www.threads.com/@pocketkit/post/Cxyz123",
            "https://www.reddit.com/r/swift",
            "https://www.reddit.com/user/pocketkit/comments/abc123",
            "https://github.com",
            "https://www.tiktok.com/@pocketkit"
        ] {
            let parsed = QRCodeService.parseRawPayload(nonProfileURL)
            XCTAssertEqual(
                parsed.qrType,
                .urlText,
                "Non-profile / deep-link / unsupported URL must stay .urlText: \(nonProfileURL)"
            )
            XCTAssertEqual(parsed, .urlOrText(nonProfileURL))
        }
    }

    // MARK: - 21. History Backward Compatibility & All Templates Disk Persistence / Restoration

    @MainActor
    func testHistoryBackwardCompatibilityAndAllTemplatesPersistenceAndRestore() throws {
        // 1. Legacy `QRType` JSON strings (`"phone"`, `"sms"`) decode seamlessly into `.phoneSMS`
        let legacyModesJSON = Data(#"["phone", "sms", "Phone / SMS", "whatsapp", "social"]"#.utf8)
        let decodedModes = try JSONDecoder().decode([QRType].self, from: legacyModesJSON)
        XCTAssertEqual(decodedModes, [.phoneSMS, .phoneSMS, .phoneSMS, .whatsapp, .social])

        // 2. Legacy pre-Phase-1 History JSON without any new template keys decodes cleanly
        let legacyJSON = Data(
            #"""
            [
              {
                "schemaVersion": 1,
                "id": "11111111-2222-3333-4444-555555555555",
                "createdAt": "2026-12-01T10:00:00Z",
                "captionText": "Apple",
                "payload": {
                  "kind": "urlOrText",
                  "content": "https://apple.com"
                }
              },
              {
                "schemaVersion": 1,
                "id": "66666666-7777-8888-9999-AAAAAAAAAAAA",
                "createdAt": "2026-12-01T10:05:00Z",
                "payload": {
                  "kind": "wifi",
                  "ssid": "StudioNet",
                  "encryption": "WPA/WPA2",
                  "isHidden": false
                }
              }
            ]
            """#.utf8
        )
        let legacyDecoder = JSONDecoder()
        legacyDecoder.dateDecodingStrategy = .iso8601
        let decodedLegacy = try legacyDecoder.decode([QRHistoryEntry].self, from: legacyJSON)
        XCTAssertEqual(decodedLegacy.count, 2)
        XCTAssertEqual(decodedLegacy[0].payload, .urlOrText(content: "https://apple.com"))
        XCTAssertEqual(
            decodedLegacy[1].payload,
            .wifi(ssid: "StudioNet", encryption: "WPA/WPA2", isHidden: false)
        )

        // 3. Legacy `"sms"` and `"phone"` History JSON + sparse Phase 1 & Phase 2 History JSON decode cleanly
        let sparseAndLegacyTemplatesJSON = Data(
            #"""
            [
              { "payload": { "kind": "email", "to": "minimal@pocketkit.app" } },
              { "payload": { "kind": "sms", "phoneNumber": "+8801712345678", "message": "Legacy SMS" } },
              { "payload": { "kind": "phone", "phoneNumber": "+8801712345678" } },
              { "payload": { "kind": "location", "latitude": "23.8103", "longitude": "90.4125" } },
              { "payload": { "kind": "whatsapp", "phoneNumber": "+15550123456" } },
              { "payload": { "kind": "social", "socialPlatform": "GitHub", "socialHandle": "pocketkit-app" } }
            ]
            """#.utf8
        )
        let decodedSparse = try legacyDecoder.decode([QRHistoryEntry].self, from: sparseAndLegacyTemplatesJSON)
        XCTAssertEqual(decodedSparse.count, 6)
        XCTAssertEqual(decodedSparse[0].payload, .email(QREmailPayload(to: "minimal@pocketkit.app")))
        XCTAssertEqual(
            decodedSparse[1].payload,
            .phoneSMS(QRPhoneSMSPayload(action: .sms, phoneNumber: "+8801712345678", message: "Legacy SMS"))
        )
        XCTAssertEqual(
            decodedSparse[2].payload,
            .phoneSMS(QRPhoneSMSPayload(action: .call, phoneNumber: "+8801712345678", message: ""))
        )
        XCTAssertEqual(
            decodedSparse[3].payload,
            .location(QRLocationPayload(latitude: "23.8103", longitude: "90.4125", label: "", format: .googleMaps))
        )
        XCTAssertEqual(
            decodedSparse[4].payload,
            .whatsapp(QRWhatsAppPayload(phoneNumber: "+15550123456", message: ""))
        )
        XCTAssertEqual(
            decodedSparse[5].payload,
            .social(QRSocialPayload(platform: .github, handle: "pocketkit-app"))
        )

        // 4. Full History record -> disk reload -> clear -> restore round-trip for all Phase 1 & Phase 2 templates
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        let emailSample = QREmailPayload(
            to: "hello@pocketkit.app",
            cc: "team@pocketkit.app",
            bcc: "archive@pocketkit.app",
            subject: "বাংলা সাবজেক্ট",
            body: "Line 1\nLine 2"
        )
        let smsSample = QRPhoneSMSPayload(action: .sms, phoneNumber: "+8801712345678", message: "কোড: 42:99")
        let phoneSample = QRPhoneSMSPayload(action: .call, phoneNumber: "+8801712345678", message: "")
        let eventSample = QREventPayload(
            title: "PocketKit Launch",
            location: "Dhaka",
            isAllDay: false,
            startDate: Date(timeIntervalSince1970: 1_798_000_000),
            endDate: Date(timeIntervalSince1970: 1_798_003_600),
            eventDescription: "Offline templates launch"
        )
        let locationSample = QRLocationPayload(
            latitude: "23.8103",
            longitude: "90.4125",
            label: "ঢাকা",
            format: .appleMaps
        )
        let whatsappSample = QRWhatsAppPayload(
            phoneNumber: "+8801712345678",
            message: "হ্যালো WhatsApp!"
        )
        let socialSample = QRSocialPayload(
            platform: .reddit,
            handle: "pocketkit_dev"
        )

        vm.inputMode = .email
        vm.applyEmailPayload(emailSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .phoneSMS
        vm.applyPhoneSMSPayload(smsSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .phoneSMS
        vm.applyPhoneSMSPayload(phoneSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .event
        vm.applyEventPayload(eventSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .location
        vm.applyLocationPayload(locationSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .whatsapp
        vm.applyWhatsAppPayload(whatsappSample)
        vm.recordCurrentQRInHistory(force: true)

        vm.inputMode = .social
        vm.applySocialPayload(socialSample)
        vm.recordCurrentQRInHistory(force: true)

        XCTAssertEqual(vm.historyEntries.count, 7)

        // Reload fresh from disk store
        let reloadedStore = QRHistoryStore(baseDirectoryURL: vm.historyStore.baseDirectoryURL)
        let persisted = reloadedStore.loadEntries()
        XCTAssertEqual(persisted.count, 7)

        // Most-recent first: Social, WhatsApp, Location, Event, Phone (Call), Phone (SMS), Email
        XCTAssertEqual(persisted[0].displayTitle, "u/pocketkit_dev")
        XCTAssertTrue(persisted[0].displaySubtitle.contains("Reddit"))
        XCTAssertEqual(persisted[1].displayTitle, "+8801712345678")
        XCTAssertTrue(persisted[1].displaySubtitle.contains("হ্যালো WhatsApp!"))
        XCTAssertEqual(persisted[2].displayTitle, "ঢাকা")
        XCTAssertTrue(persisted[2].displaySubtitle.contains("Apple Maps"))
        XCTAssertEqual(persisted[3].displayTitle, "PocketKit Launch")
        XCTAssertEqual(persisted[4].displayTitle, "+8801712345678")
        XCTAssertEqual(persisted[5].displayTitle, "+8801712345678")
        XCTAssertTrue(persisted[5].displaySubtitle.contains("কোড: 42:99"))
        XCTAssertEqual(persisted[6].displayTitle, "hello@pocketkit.app")
        XCTAssertTrue(persisted[6].displaySubtitle.contains("বাংলা সাবজেক্ট"))

        // Clear all template forms and switch back to `.urlText`, then restore each entry
        vm.clearEmailFields()
        vm.clearPhoneSMSFields()
        vm.clearEventFields()
        vm.clearLocationFields()
        vm.clearWhatsAppFields()
        vm.clearSocialFields()
        vm.inputMode = .urlText

        vm.restoreHistoryEntry(persisted[6])
        XCTAssertEqual(vm.inputMode, .email)
        XCTAssertEqual(vm.currentEmailPayload, emailSample)

        vm.restoreHistoryEntry(persisted[5])
        XCTAssertEqual(vm.inputMode, .phoneSMS)
        XCTAssertEqual(vm.phoneActionMode, .sms)
        XCTAssertEqual(vm.currentPhoneSMSPayload, smsSample)

        vm.restoreHistoryEntry(persisted[4])
        XCTAssertEqual(vm.inputMode, .phoneSMS)
        XCTAssertEqual(vm.phoneActionMode, .call)
        XCTAssertEqual(vm.currentPhoneSMSPayload, phoneSample)

        vm.restoreHistoryEntry(persisted[3])
        XCTAssertEqual(vm.inputMode, .event)
        XCTAssertEqual(vm.currentEventPayload, eventSample)

        vm.restoreHistoryEntry(persisted[2])
        XCTAssertEqual(vm.inputMode, .location)
        XCTAssertEqual(vm.currentLocationPayload, locationSample)

        vm.restoreHistoryEntry(persisted[1])
        XCTAssertEqual(vm.inputMode, .whatsapp)
        XCTAssertEqual(vm.currentWhatsAppPayload, whatsappSample)

        vm.restoreHistoryEntry(persisted[0])
        XCTAssertEqual(vm.inputMode, .social)
        XCTAssertEqual(vm.currentSocialPayload, socialSample)
    }

    // MARK: - 22. Offline Saved QR Folders (Persistence, CRUD, Move & Full Restore Fidelity)

    @MainActor
    func testSavedQRFolderStoreDiskPersistenceAndCorruptFallback() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitFolderStoreTests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let fileURL = tempRoot.appendingPathComponent("qr-folders.json", isDirectory: false)
        let store = QRFolderStore(fileURL: fileURL)

        // Missing file loads cleanly as empty
        XCTAssertTrue(store.loadFolders().isEmpty)

        // Corrupt JSON recovers cleanly as empty
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        try Data("{ invalid json".utf8).write(to: fileURL, options: .atomic)
        XCTAssertTrue(store.loadFolders().isEmpty)

        // Atomic write & reload round-trip preserves folders and items
        let (vm, vmTempRoot, vmSuiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: vmTempRoot, suiteName: vmSuiteName) }

        let sampleEntry = QRHistoryEntry(
            payload: .urlOrText(content: "https://pocketkit.app"),
            captionText: "PocketKit",
            designSnapshot: vm.captureDesignSnapshot(includeCenterMark: false, logoAssetID: nil)
        )
        let item = QRSavedQRItem(
            title: "PocketKit Home",
            createdAt: Date(timeIntervalSince1970: 1_750_000_000),
            updatedAt: Date(timeIntervalSince1970: 1_750_000_100),
            entry: sampleEntry
        )
        let folder = QRFolder(
            name: "Launch Links",
            createdAt: Date(timeIntervalSince1970: 1_749_999_000),
            items: [item]
        )

        try store.saveFolders([folder])
        let reloaded = QRFolderStore(fileURL: fileURL).loadFolders()
        XCTAssertEqual(reloaded, [folder])
    }

    @MainActor
    func testSavedFoldersCRUDMoveReloadAndFullRestoreFidelity() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        // Whitespace-only folder names are rejected
        XCTAssertNil(vm.createFolder(name: "   \n\t  "))
        XCTAssertTrue(vm.folders.isEmpty)

        // Create and rename folders
        let cardsFolder = try XCTUnwrap(vm.createFolder(name: "  Business Cards  "))
        let wifiFolder = try XCTUnwrap(vm.createFolder(name: "Wi-Fi Spots"))
        XCTAssertEqual(cardsFolder.name, "Business Cards")
        XCTAssertEqual(vm.folders.count, 2)

        vm.renameFolder(id: cardsFolder.id, newName: "   ")
        XCTAssertEqual(vm.folders[0].name, "Business Cards")

        vm.renameFolder(id: cardsFolder.id, newName: "Client Profiles")
        XCTAssertEqual(vm.folders[0].name, "Client Profiles")

        // Customize a Social QR with custom color, dot modules, non-square eyes, caption, quiet zone, resolution & center logo
        let socialPayload = QRSocialPayload(platform: .github, handle: "pocketkit")
        let nonSquareEye = QRFinderEyeStyle.allCases.first(where: { $0 != .square }) ?? .square
        let customLogo = try makeProgrammaticLogoImage(size: 128)

        vm.selectedType = .social
        vm.applySocialPayload(socialPayload)
        vm.foregroundColor = Color(red: 0.14, green: 0.32, blue: 0.68)
        vm.moduleStyle = .dots
        vm.finderEyeStyle = nonSquareEye
        vm.captionText = "Follow @pocketkit"
        vm.margin = 4
        vm.outputDimension = 2048
        vm.logo = customLogo

        let savedSocial = try XCTUnwrap(
            vm.saveCurrentQR(toFolder: cardsFolder.id, customTitle: "GitHub Card")
        )
        XCTAssertEqual(savedSocial.title, "GitHub Card")
        XCTAssertEqual(savedSocial.qrType, .social)
        XCTAssertEqual(vm.folders[0].items.count, 1)
        XCTAssertNotNil(savedSocial.entry.designSnapshot.centerMark.logoAssetID)

        // Customize a Wi-Fi QR and verify smart default title + strict password privacy redaction
        vm.selectedType = .wifi
        vm.clearWiFiFields()
        vm.wifiSSID = "StudioGuest5G"
        vm.wifiPassword = "TopSecretFolderPassword!"
        vm.wifiSecurityType = .wpa3
        vm.wifiIsHidden = true
        vm.captionText = "Guest Wi-Fi"

        let savedWiFi = try XCTUnwrap(vm.saveCurrentQR(toFolder: wifiFolder.id))
        XCTAssertEqual(savedWiFi.title, "StudioGuest5G")
        XCTAssertEqual(savedWiFi.qrType, .wifi)
        XCTAssertEqual(vm.folders[1].items.count, 1)

        let rawFoldersJSON = try String(contentsOf: vm.folderStore.fileURL, encoding: .utf8)
        XCTAssertTrue(rawFoldersJSON.contains("StudioGuest5G"))
        XCTAssertFalse(
            rawFoldersJSON.contains("TopSecretFolderPassword!"),
            "Wi-Fi passwords must NEVER be serialized to qr-folders.json"
        )

        // Rename saved item and move it between folders
        vm.renameSavedQR(itemID: savedSocial.id, inFolder: cardsFolder.id, newTitle: "Official GitHub")
        XCTAssertEqual(vm.folders[0].items.first?.title, "Official GitHub")

        vm.moveSavedQR(itemID: savedSocial.id, from: cardsFolder.id, to: wifiFolder.id)
        XCTAssertTrue(vm.folders[0].items.isEmpty)
        XCTAssertEqual(vm.folders[1].items.count, 2)
        XCTAssertEqual(vm.folders[1].items.first?.id, savedSocial.id)

        // Clearing History must NEVER delete logo PNGs still referenced by saved folder items
        vm.clearAllHistory()

        // Reload fresh from disk into a brand new QRCodeViewModel
        let defaults = UserDefaults(suiteName: suiteName) ?? .standard
        let reloadedVM = QRCodeViewModel(
            presetStore: vm.presetStore,
            historyStore: vm.historyStore,
            folderStore: vm.folderStore,
            userDefaults: defaults
        )
        reloadedVM.isSuppressingGeneration = true
        reloadedVM.generationCounter &+= 1
        reloadedVM.verificationTask?.cancel()
        reloadedVM.verificationTask = nil

        XCTAssertEqual(reloadedVM.folders.count, 2)
        XCTAssertEqual(reloadedVM.folders[0].name, "Client Profiles")
        XCTAssertEqual(reloadedVM.folders[1].name, "Wi-Fi Spots")
        XCTAssertEqual(reloadedVM.folders[1].items.count, 2)

        let reloadedSocial = try XCTUnwrap(
            reloadedVM.folders[1].items.first(where: { $0.id == savedSocial.id })
        )
        let reloadedWiFi = try XCTUnwrap(
            reloadedVM.folders[1].items.first(where: { $0.id == savedWiFi.id })
        )

        // Reset reloadedVM to unrelated state, then restore the saved Social QR and verify full fidelity
        reloadedVM.selectedType = .urlText
        reloadedVM.inputText = "https://unrelated.example"
        reloadedVM.foregroundColor = .black
        reloadedVM.moduleStyle = .sharp
        reloadedVM.finderEyeStyle = .square
        reloadedVM.captionText = ""
        reloadedVM.margin = 2
        reloadedVM.outputDimension = 512

        reloadedVM.openSavedQR(reloadedSocial)
        XCTAssertEqual(reloadedVM.selectedType, .social)
        XCTAssertEqual(reloadedVM.currentSocialPayload, socialPayload)
        XCTAssertEqual(reloadedVM.moduleStyle, .dots)
        XCTAssertEqual(reloadedVM.finderEyeStyle, nonSquareEye)
        XCTAssertEqual(reloadedVM.captionText, "Follow @pocketkit")
        XCTAssertEqual(reloadedVM.margin, 4)
        XCTAssertEqual(reloadedVM.outputDimension, 2048)
        XCTAssertEqual(reloadedVM.centerMarkType, .image)
        XCTAssertNotNil(reloadedVM.activeCenterImage)

        let restoredColor = reloadedVM.captureDesignSnapshot(includeCenterMark: false, logoAssetID: nil).foregroundColor
        let expectedColor = savedSocial.entry.designSnapshot.foregroundColor
        XCTAssertEqual(restoredColor.red, expectedColor.red, accuracy: 0.01)
        XCTAssertEqual(restoredColor.green, expectedColor.green, accuracy: 0.01)
        XCTAssertEqual(restoredColor.blue, expectedColor.blue, accuracy: 0.01)

        // Restore the saved Wi-Fi QR and verify fields + redacted password reset
        reloadedVM.wifiPassword = "StalePassword"
        reloadedVM.openSavedQR(reloadedWiFi)
        XCTAssertEqual(reloadedVM.selectedType, .wifi)
        XCTAssertEqual(reloadedVM.wifiSSID, "StudioGuest5G")
        XCTAssertEqual(reloadedVM.wifiSecurityType, .wpa3)
        XCTAssertTrue(reloadedVM.wifiIsHidden)
        XCTAssertEqual(reloadedVM.wifiPassword, "")
        XCTAssertEqual(reloadedVM.captionText, "Guest Wi-Fi")

        // Delete item and folder, then verify disk state matches
        reloadedVM.deleteSavedQR(itemID: reloadedSocial.id, inFolder: wifiFolder.id)
        XCTAssertEqual(reloadedVM.folders[1].items.count, 1)

        reloadedVM.deleteFolder(id: cardsFolder.id)
        XCTAssertEqual(reloadedVM.folders.count, 1)

        let persistedAfterDelete = QRFolderStore(fileURL: reloadedVM.folderStore.fileURL).loadFolders()
        XCTAssertEqual(persistedAfterDelete.count, 1)
        XCTAssertEqual(persistedAfterDelete[0].id, wifiFolder.id)
        XCTAssertEqual(persistedAfterDelete[0].items.count, 1)
    }

    @MainActor
    func testSavedQRFolderWiFiAndEAPPrivacyZeroDiskThumbnailsAndLegacyCleanup() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        let storeBaseDirectory = vm.folderStore.fileURL.deletingLastPathComponent()

        // 1. Verify legacy `QRFolderThumbnails` directory is silently wiped on `loadFolders()`
        let legacyThumbnailsDir = storeBaseDirectory.appendingPathComponent(
            QRFolderStore.legacyThumbnailsDirectoryName,
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: legacyThumbnailsDir, withIntermediateDirectories: true)
        let stalePNGURL = legacyThumbnailsDir.appendingPathComponent("\(UUID().uuidString).png", isDirectory: false)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: stalePNGURL, options: .atomic)
        XCTAssertTrue(FileManager.default.fileExists(atPath: legacyThumbnailsDir.path))

        _ = vm.folderStore.loadFolders()
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: legacyThumbnailsDir.path),
            "QRFolderStore.loadFolders() must silently remove any legacy QRFolderThumbnails directory"
        )

        // 2. Save a Wi-Fi (WPA/WPA2) QR with a sensitive password into a folder
        let folder = try XCTUnwrap(vm.createFolder(name: "Private Networks"))

        let wpa2Password = "WPA2-UltraSecret-Pass!9876"
        vm.selectedType = .wifi
        vm.clearWiFiFields()
        vm.wifiSSID = "HomeWPA2Net"
        vm.wifiPassword = wpa2Password
        vm.wifiSecurityType = .wpa
        vm.wifiIsHidden = false
        vm.foregroundColor = Color(red: 0.08, green: 0.24, blue: 0.56)
        vm.moduleStyle = .rounded
        vm.captionText = "Home Wi-Fi"

        let savedWPA2 = try XCTUnwrap(vm.saveCurrentQR(toFolder: folder.id, customTitle: "Home WPA2"))

        // 3. Save a WPA2-Enterprise (EAP) QR with sensitive password & identities into the same folder
        let eapPassword = "EAP-SuperSecret-Cred#5432"
        let eapIdentity = "alice.secret@corp.example"
        let eapAnonIdentity = "outer.anon@corp.example"

        vm.clearWiFiFields()
        vm.wifiSSID = "CorpEAPNet"
        vm.wifiPassword = eapPassword
        vm.wifiSecurityType = .wpa2EAP
        vm.wifiEAPIdentity = eapIdentity
        vm.wifiEAPMethod = .peap
        vm.wifiEAPPhase2Method = .mschapv2
        vm.wifiEAPAnonymousIdentity = eapAnonIdentity
        vm.wifiIsHidden = true
        vm.moduleStyle = .dots
        vm.captionText = "Corp EAP"

        let savedEAP = try XCTUnwrap(vm.saveCurrentQR(toFolder: folder.id, customTitle: "Corp WPA-EAP"))

        // 4. Verify `qr-folders.json` contains ZERO occurrences of plaintext passwords or EAP identities
        let rawFoldersJSON = try String(contentsOf: vm.folderStore.fileURL, encoding: .utf8)
        XCTAssertTrue(rawFoldersJSON.contains("HomeWPA2Net"))
        XCTAssertTrue(rawFoldersJSON.contains("CorpEAPNet"))
        XCTAssertFalse(
            rawFoldersJSON.contains(wpa2Password),
            "WPA2 Wi-Fi password must NEVER be serialized to qr-folders.json"
        )
        XCTAssertFalse(
            rawFoldersJSON.contains(eapPassword),
            "WPA-EAP password must NEVER be serialized to qr-folders.json"
        )
        XCTAssertFalse(
            rawFoldersJSON.contains(eapIdentity),
            "WPA-EAP identity must NEVER be serialized to qr-folders.json"
        )
        XCTAssertFalse(
            rawFoldersJSON.contains(eapAnonIdentity),
            "WPA-EAP anonymous identity must NEVER be serialized to qr-folders.json"
        )

        // 5. Verify in-memory live thumbnail rendering succeeds and never encodes redacted credentials
        let wpa2Thumbnail = try XCTUnwrap(vm.savedQRThumbnailImage(for: savedWPA2))
        let eapThumbnail = try XCTUnwrap(vm.savedQRThumbnailImage(for: savedEAP))
        let decodedWPA2 = try XCTUnwrap(
            QRCodeService.decodeQRPayload(from: wpa2Thumbnail),
            "Expected in-memory saved WPA2 QR thumbnail to decode cleanly"
        )
        XCTAssertTrue(decodedWPA2.contains("HomeWPA2Net"))
        XCTAssertFalse(decodedWPA2.contains(wpa2Password))

        let decodedEAP = try XCTUnwrap(
            QRCodeService.decodeQRPayload(from: eapThumbnail),
            "Expected in-memory saved WPA2-EAP QR thumbnail to decode cleanly"
        )
        XCTAssertTrue(decodedEAP.contains("CorpEAPNet"))
        XCTAssertFalse(decodedEAP.contains(eapPassword))
        XCTAssertFalse(decodedEAP.contains(eapIdentity))
        XCTAssertFalse(decodedEAP.contains(eapAnonIdentity))

        // 6. Recursively verify the store directory contains ZERO `.png` thumbnail files
        //    and NO `QRFolderThumbnails` directory
        let enumerator = try XCTUnwrap(
            FileManager.default.enumerator(
                at: storeBaseDirectory,
                includingPropertiesForKeys: [.isDirectoryKey]
            )
        )
        var discoveredPNGFiles: [URL] = []
        var discoveredThumbnailDirs: [URL] = []
        while let fileURL = enumerator.nextObject() as? URL {
            if fileURL.pathExtension.caseInsensitiveCompare("png") == .orderedSame {
                discoveredPNGFiles.append(fileURL)
            }
            if fileURL.lastPathComponent == QRFolderStore.legacyThumbnailsDirectoryName {
                discoveredThumbnailDirs.append(fileURL)
            }
        }

        XCTAssertTrue(
            discoveredPNGFiles.isEmpty,
            "Saved QR folders must NEVER write .png thumbnail files to disk (found: \(discoveredPNGFiles))"
        )
        XCTAssertTrue(
            discoveredThumbnailDirs.isEmpty,
            "Saved QR folders must NEVER create a QRFolderThumbnails directory (found: \(discoveredThumbnailDirs))"
        )
    }

    @MainActor
    func testSavedQRFolderBatchDeletePersistsAtomicallyAndKeepsUnselectedItems() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        let folder = try XCTUnwrap(vm.createFolder(name: "Events"))

        vm.selectedType = .urlText
        vm.inputText = "https://pocketkit.example/one"
        let item1 = try XCTUnwrap(vm.saveCurrentQR(toFolder: folder.id, customTitle: "Event One"))

        vm.inputText = "https://pocketkit.example/two"
        let item2 = try XCTUnwrap(vm.saveCurrentQR(toFolder: folder.id, customTitle: "Event Two"))

        vm.inputText = "https://pocketkit.example/three"
        let item3 = try XCTUnwrap(vm.saveCurrentQR(toFolder: folder.id, customTitle: "Event Three"))

        XCTAssertEqual(vm.folders[0].items.count, 3)

        // Empty or unknown ID sets are safe no-ops
        vm.deleteSavedQRs(itemIDs: [], inFolder: folder.id)
        vm.deleteSavedQRs(itemIDs: [UUID()], inFolder: folder.id)
        XCTAssertEqual(vm.folders[0].items.count, 3)

        // Atomically delete two selected items while keeping the unselected middle item
        vm.deleteSavedQRs(itemIDs: [item1.id, item3.id], inFolder: folder.id)
        XCTAssertEqual(vm.folders[0].items.map(\.id), [item2.id])

        // Verify disk persistence after batch delete
        let persistedAfterBatch = QRFolderStore(fileURL: vm.folderStore.fileURL).loadFolders()
        XCTAssertEqual(persistedAfterBatch.count, 1)
        XCTAssertEqual(persistedAfterBatch[0].items.map(\.id), [item2.id])
        XCTAssertEqual(persistedAfterBatch[0].items.first?.title, "Event Two")

        // Delete remaining item via batch API and verify clean empty persistence
        vm.deleteSavedQRs(itemIDs: [item2.id], inFolder: folder.id)
        XCTAssertTrue(vm.folders[0].items.isEmpty)

        let persistedAfterFinalDelete = QRFolderStore(fileURL: vm.folderStore.fileURL).loadFolders()
        XCTAssertEqual(persistedAfterFinalDelete.count, 1)
        XCTAssertTrue(persistedAfterFinalDelete[0].items.isEmpty)
    }

    @MainActor
    func testSavedQRFolderCaseInsensitiveUniquenessAndExplicitReplacement() throws {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        let wifiFolder = try XCTUnwrap(vm.createFolder(name: "WiFi"))
        let workFolder = try XCTUnwrap(vm.createFolder(name: "Work"))
        XCTAssertEqual(vm.folders.count, 2)

        // Lookup detects case-insensitive & trimmed matches while respecting `excluding`
        XCTAssertEqual(vm.existingFolder(named: "wifi")?.id, wifiFolder.id)
        XCTAssertEqual(vm.existingFolder(named: "  WIFI  ")?.id, wifiFolder.id)
        XCTAssertNil(vm.existingFolder(named: "wifi", excluding: wifiFolder.id))
        XCTAssertEqual(vm.existingFolder(named: "wifi", excluding: workFolder.id)?.id, wifiFolder.id)

        // Duplicate creation and duplicate rename are strictly rejected
        XCTAssertNil(vm.createFolder(name: "wifi"))
        XCTAssertNil(vm.createFolder(name: "  WIFI  "))
        XCTAssertEqual(vm.folders.count, 2)

        vm.renameFolder(id: workFolder.id, newName: "wifi")
        XCTAssertEqual(vm.folders.first(where: { $0.id == workFolder.id })?.name, "Work")
        XCTAssertEqual(vm.folders.count, 2)

        // Case-only rename of the same folder succeeds cleanly
        vm.renameFolder(id: wifiFolder.id, newName: "wifi")
        XCTAssertEqual(vm.folders.first(where: { $0.id == wifiFolder.id })?.name, "wifi")
        vm.renameFolder(id: wifiFolder.id, newName: "WiFi")
        XCTAssertEqual(vm.folders.first(where: { $0.id == wifiFolder.id })?.name, "WiFi")

        // Populate both folders so replacement verifies destructive item cleanup
        vm.selectedType = .urlText
        vm.inputText = "https://pocketkit.example/old-wifi"
        _ = try XCTUnwrap(vm.saveCurrentQR(toFolder: wifiFolder.id, customTitle: "Old WiFi QR"))

        vm.inputText = "https://pocketkit.example/work-badge"
        let workItem = try XCTUnwrap(vm.saveCurrentQR(toFolder: workFolder.id, customTitle: "Work Badge"))

        // Explicit replaceFolder creates a fresh empty folder with the trimmed name
        let replacedWiFi = try XCTUnwrap(vm.replaceFolder(id: wifiFolder.id, withNewName: "  wifi  "))
        XCTAssertNotEqual(replacedWiFi.id, wifiFolder.id)
        XCTAssertEqual(replacedWiFi.name, "wifi")
        XCTAssertTrue(replacedWiFi.items.isEmpty)

        vm.inputText = "https://pocketkit.example/fresh-wifi"
        let freshWiFiItem = try XCTUnwrap(vm.saveCurrentQR(toFolder: replacedWiFi.id, customTitle: "Fresh WiFi"))

        let reloadedAfterReplace = QRFolderStore(fileURL: vm.folderStore.fileURL).loadFolders()
        XCTAssertEqual(reloadedAfterReplace.count, 2)
        XCTAssertEqual(
            Set(reloadedAfterReplace.map { $0.name.lowercased() }).count,
            reloadedAfterReplace.count,
            "Zero case-insensitive duplicate folder names may exist after replaceFolder"
        )
        let persistedReplaced = try XCTUnwrap(reloadedAfterReplace.first(where: { $0.id == replacedWiFi.id }))
        XCTAssertEqual(persistedReplaced.name, "wifi")
        XCTAssertEqual(persistedReplaced.items.map(\.id), [freshWiFiItem.id])

        // Explicit renameFolderReplacingDuplicate deletes conflicting folder and renames source atomically
        vm.renameFolderReplacingDuplicate(
            id: workFolder.id,
            newName: "  WIFI  ",
            replacingFolderID: replacedWiFi.id
        )

        let reloadedAfterRenameReplace = QRFolderStore(fileURL: vm.folderStore.fileURL).loadFolders()
        XCTAssertEqual(reloadedAfterRenameReplace.count, 1)
        XCTAssertEqual(
            Set(reloadedAfterRenameReplace.map { $0.name.lowercased() }).count,
            reloadedAfterRenameReplace.count,
            "Zero case-insensitive duplicate folder names may exist after renameFolderReplacingDuplicate"
        )
        XCTAssertEqual(reloadedAfterRenameReplace[0].id, workFolder.id)
        XCTAssertEqual(reloadedAfterRenameReplace[0].name, "WIFI")
        XCTAssertEqual(reloadedAfterRenameReplace[0].items.map(\.id), [workItem.id])
    }

    // MARK: - 23. Silent Temporary QR Share File Cleanup & Live GPS Location Label Reset

    func testCleanupTemporaryShareFilesRemovesOnlyPocketKitShareArtifacts() throws {
        let isolatedRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("PocketKitShareCleanupTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: isolatedRoot, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: isolatedRoot) }

        let fileManager = FileManager.default

        // 1. PocketKit share directory with nested exported QR PNGs (e.g. Wi-Fi, Contact)
        let shareDir = isolatedRoot.appendingPathComponent(
            QRCodeService.temporaryShareDirectoryName,
            isDirectory: true
        )
        try fileManager.createDirectory(at: shareDir, withIntermediateDirectories: true)
        let nestedWiFiPNG = shareDir.appendingPathComponent("PocketKit-WiFi.png", isDirectory: false)
        let nestedContactPNG = shareDir.appendingPathComponent("PocketKit-Contact.png", isDirectory: false)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: nestedWiFiPNG, options: .atomic)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: nestedContactPNG, options: .atomic)

        // 2. Top-level PocketKit-QR*.png files
        let directSharePNG = isolatedRoot.appendingPathComponent("PocketKit-QR.png", isDirectory: false)
        let suffixedSharePNG = isolatedRoot.appendingPathComponent("PocketKit-QR-12345.png", isDirectory: false)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: directSharePNG, options: .atomic)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: suffixedSharePNG, options: .atomic)

        // 3. Unrelated sibling files & subdirectories that MUST remain untouched
        let unrelatedPNG = isolatedRoot.appendingPathComponent("OtherApp-Export.png", isDirectory: false)
        let unrelatedText = isolatedRoot.appendingPathComponent("PocketKit-QR.txt", isDirectory: false)
        let unrelatedDir = isolatedRoot.appendingPathComponent("UnrelatedTempFolder", isDirectory: true)
        let unrelatedNestedPNG = unrelatedDir.appendingPathComponent("PocketKit-QR.png", isDirectory: false)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: unrelatedPNG, options: .atomic)
        try Data("keep me".utf8).write(to: unrelatedText, options: .atomic)
        try fileManager.createDirectory(at: unrelatedDir, withIntermediateDirectories: true)
        try Data([0x89, 0x50, 0x4E, 0x47]).write(to: unrelatedNestedPNG, options: .atomic)

        QRCodeService.cleanupTemporaryShareFiles(in: isolatedRoot)

        XCTAssertFalse(fileManager.fileExists(atPath: shareDir.path))
        XCTAssertFalse(fileManager.fileExists(atPath: nestedWiFiPNG.path))
        XCTAssertFalse(fileManager.fileExists(atPath: nestedContactPNG.path))
        XCTAssertFalse(fileManager.fileExists(atPath: directSharePNG.path))
        XCTAssertFalse(fileManager.fileExists(atPath: suffixedSharePNG.path))

        XCTAssertTrue(fileManager.fileExists(atPath: unrelatedPNG.path))
        XCTAssertTrue(fileManager.fileExists(atPath: unrelatedText.path))
        XCTAssertTrue(fileManager.fileExists(atPath: unrelatedDir.path))
        XCTAssertTrue(fileManager.fileExists(atPath: unrelatedNestedPNG.path))

        // Missing directory must be a safe silent no-op
        let missingDir = isolatedRoot.appendingPathComponent("DoesNotExist", isDirectory: true)
        QRCodeService.cleanupTemporaryShareFiles(in: missingDir)
    }

    @MainActor
    func testApplyCurrentLocationClearsStaleSampleLabelAndUpdatesCoordinates() {
        let (vm, tempRoot, suiteName) = makeIsolatedViewModel()
        defer { cleanupIsolatedViewModel(tempRoot: tempRoot, suiteName: suiteName) }

        vm.inputMode = .location
        vm.locationFormat = .appleMaps

        // Sample fills Dhaka coordinates + "Dhaka, Bangladesh" while preserving format
        vm.applySample()
        XCTAssertEqual(vm.locationLatitude, "23.8103")
        XCTAssertEqual(vm.locationLongitude, "90.4125")
        XCTAssertEqual(vm.locationLabel, "Dhaka, Bangladesh")
        XCTAssertEqual(vm.locationFormat, .appleMaps)
        XCTAssertTrue(vm.payload.contains("Dhaka"))

        // Applying live GPS coordinates updates lat/lon, clears stale label, and preserves format
        vm.applyCurrentLocation(latitude: 37.334606, longitude: -122.009102)
        XCTAssertEqual(vm.locationLatitude, "37.334606")
        XCTAssertEqual(vm.locationLongitude, "-122.009102")
        XCTAssertEqual(vm.locationLabel, "")
        XCTAssertEqual(vm.locationFormat, .appleMaps)
        XCTAssertTrue(vm.isPayloadValid)
        XCTAssertEqual(vm.payload, "https://maps.apple.com/?ll=37.334606,-122.009102")
        XCTAssertFalse(vm.payload.contains("Dhaka"))

        // Manual Place Label editing remains intact after locating
        vm.locationLabel = "Apple Park"
        XCTAssertEqual(vm.locationLabel, "Apple Park")
        XCTAssertEqual(vm.payload, "https://maps.apple.com/?ll=37.334606,-122.009102&q=Apple%20Park")

        // Subsequent live GPS locate also clears any previously entered custom label
        vm.locationFormat = .googleMaps
        vm.applyCurrentLocation(latitude: 51.507351, longitude: -0.127758)
        XCTAssertEqual(vm.locationLatitude, "51.507351")
        XCTAssertEqual(vm.locationLongitude, "-0.127758")
        XCTAssertEqual(vm.locationLabel, "")
        XCTAssertEqual(vm.locationFormat, .googleMaps)
        XCTAssertEqual(vm.payload, "https://maps.google.com/?q=51.507351,-0.127758")
        XCTAssertFalse(vm.payload.contains("Apple"))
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
