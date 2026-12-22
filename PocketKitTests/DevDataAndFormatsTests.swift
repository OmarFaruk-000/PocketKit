//
//  DevDataAndFormatsTests.swift
//  PocketKitTests
//
//  Comprehensive deterministic unit test suite for PocketKit v0.4 Phase 4.2
//  Data & Formats Engine:
//  - JSON Studio Pro (`DeveloperToolService+JSONPro.swift`)
//  - Bidirectional Format Converter (`DevFormatConverterService.swift`)
//  - Diff Inspector (`DevDiffService.swift`)
//  - SQL & Text Studio (`DevSQLAndTextService.swift`)
//

import Foundation
import Testing
@testable import PocketKitCore

// MARK: - 1. JSON Studio Pro Tests (21 Tests)

@Suite("JSON Studio Pro")
struct JSONStudioProTests {
    private var service: DeveloperToolService { DeveloperToolService.shared }

    @Test("Formats JSON with 2 Spaces, 4 Spaces, and Tab indentation")
    func formatJSONIndentStyles() throws {
        let input = #"{"a":1,"nested":{"b":[true,false]}}"#

        let twoSpaces = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .twoSpaces, sortKeys: false, escapeSlashes: false)
        )
        #expect(
            twoSpaces == """
            {
              "a": 1,
              "nested": {
                "b": [
                  true,
                  false
                ]
              }
            }
            """
        )

        let fourSpaces = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .fourSpaces, sortKeys: false, escapeSlashes: false)
        )
        #expect(
            fourSpaces == """
            {
                "a": 1,
                "nested": {
                    "b": [
                        true,
                        false
                    ]
                }
            }
            """
        )

        let tabs = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .tab, sortKeys: false, escapeSlashes: false)
        )
        #expect(
            tabs == "{\n\t\"a\": 1,\n\t\"nested\": {\n\t\t\"b\": [\n\t\t\ttrue,\n\t\t\tfalse\n\t\t]\n\t}\n}"
        )
    }

    @Test("Toggles forward-slash escaping during JSON formatting")
    func formatJSONEscapeSlashesToggle() throws {
        let input = #"{"url":"https://pocketkit.dev/docs/v0.4"}"#

        let unescaped = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .twoSpaces, sortKeys: false, escapeSlashes: false)
        )
        #expect(unescaped.contains(#""https://pocketkit.dev/docs/v0.4""#))

        let escaped = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .twoSpaces, sortKeys: false, escapeSlashes: true)
        )
        #expect(escaped.contains(#""https:\/\/pocketkit.dev\/docs\/v0.4""#))
    }

    @Test("Preserves original key order when sortKeys is false")
    func formatJSONPreservesKeyOrder() throws {
        let input = #"{"zebra":1,"alpha":{"second":2,"first":1},"middle":3}"#
        let formatted = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .twoSpaces, sortKeys: false)
        )

        #expect(
            formatted == """
            {
              "zebra": 1,
              "alpha": {
                "second": 2,
                "first": 1
              },
              "middle": 3
            }
            """
        )
    }

    @Test("Sorts keys recursively when sortKeys is true")
    func formatJSONSortsKeysRecursively() throws {
        let input = #"{"zebra":1,"alpha":{"second":2,"first":1},"middle":3}"#
        let formatted = try service.formatJSON(
            input,
            options: JSONFormatOptions(indent: .twoSpaces, sortKeys: true)
        )

        #expect(
            formatted == """
            {
              "alpha": {
                "first": 1,
                "second": 2
              },
              "middle": 3,
              "zebra": 1
            }
            """
        )
    }

    @Test("Preserves exact numeric lexemes without floating-point precision loss")
    func formatJSONPreservesExactNumericLexemes() throws {
        let input = #"{"bigInt":9007199254740993,"price":1.00,"sci":-3.14e-10}"#
        let parsed = try service.parseJSONValue(input)
        let expected: DevJSONValue = .object([
            (key: "bigInt", value: .number("9007199254740993")),
            (key: "price", value: .number("1.00")),
            (key: "sci", value: .number("-3.14e-10"))
        ])
        #expect(parsed == expected)

        let formatted = try service.formatJSON(input, options: JSONFormatOptions())
        #expect(formatted.contains(#""bigInt": 9007199254740993"#))
        #expect(formatted.contains(#""price": 1.00"#))
        #expect(formatted.contains(#""sci": -3.14e-10"#))
    }

    @Test("Strictly rejects RFC 8259 syntax violations with accurate line and column")
    func parseJSONRejectsStrictRFC8259Violations() {
        // 1. Trailing comma on line 2 -> unexpected '}' on line 3, col 1
        do {
            _ = try service.parseJSONValue("{\n  \"a\": 1,\n}")
            Issue.record("Expected trailing comma to fail strict RFC 8259 parsing")
        } catch let error as JSONSyntaxError {
            #expect(error.line == 3)
            #expect(error.column == 1)
            #expect(!error.description.isEmpty)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        // 2. Single-quoted key on line 1, col 2
        do {
            _ = try service.parseJSONValue("{'a': 1}")
            Issue.record("Expected single quotes to fail strict RFC 8259 parsing")
        } catch let error as JSONSyntaxError {
            #expect(error.line == 1)
            #expect(error.column == 2)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        // 3. Unquoted key on line 2, col 3
        do {
            _ = try service.parseJSONValue("{\n  name: \"Ada\"\n}")
            Issue.record("Expected unquoted key to fail strict RFC 8259 parsing")
        } catch let error as JSONSyntaxError {
            #expect(error.line == 2)
            #expect(error.column == 3)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }

        // 4. Unclosed string reaching EOF on line 1, col 13
        do {
            _ = try service.parseJSONValue(#"{"a": "hello"#)
            Issue.record("Expected unclosed string to fail strict RFC 8259 parsing")
        } catch let error as JSONSyntaxError {
            #expect(error.line == 1)
            #expect(error.column == 13)
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }

    @Test("Repairs UTF-8 BOM and comments while preserving URLs inside strings")
    func repairJSONStripsBOMAndCommentsPreservingURLs() throws {
        let dirty = """
        \u{FEFF}{
          // Line comment above URL
          "homepage": "https://example.com/a//b/*not-a-comment*/",
          /* Multi-line
             block comment */
          "version": 4
        }
        """

        let result = try service.repairJSON(dirty)
        #expect(result.isValid)
        #expect(result.appliedFixes.contains("Stripped UTF-8 BOM"))
        #expect(result.appliedFixes.contains("Removed comments"))

        let parsed = try service.parseJSONValue(result.repairedJSON)
        let expected: DevJSONValue = .object([
            (key: "homepage", value: .string("https://example.com/a//b/*not-a-comment*/")),
            (key: "version", value: .number("4"))
        ])
        #expect(parsed == expected)
    }

    @Test("Repairs curly/smart quotes and single-quoted strings with embedded double quotes")
    func repairJSONNormalizesSmartAndSingleQuotes() throws {
        let dirty = #"{“greeting”: ‘hello’, 'quote': 'say "hi"', 'apostrophe': 'it\'s ok'}"#

        let result = try service.repairJSON(dirty)
        #expect(result.isValid)
        #expect(result.appliedFixes.contains("Normalized smart quotes"))
        #expect(result.appliedFixes.contains("Converted single-quoted strings"))

        let parsed = try service.parseJSONValue(result.repairedJSON)
        let expected: DevJSONValue = .object([
            (key: "greeting", value: .string("hello")),
            (key: "quote", value: .string(#"say "hi""#)),
            (key: "apostrophe", value: .string("it's ok"))
        ])
        #expect(parsed == expected)
    }

    @Test("Repairs unquoted keys, Python/JS literals, and trailing commas")
    func repairJSONUnquotedKeysLiteralsAndTrailingCommas() throws {
        let dirty = """
        {
          user_name: "Ada",
          max-retries: 3,
          active: True,
          archived: False,
          meta: None,
          extra: undefined,
          tags: ["swift", "json",],
        }
        """

        let result = try service.repairJSON(dirty)
        #expect(result.isValid)
        #expect(result.appliedFixes.contains("Quoted unquoted keys"))
        #expect(result.appliedFixes.contains("Normalized Python/JS literals"))
        #expect(result.appliedFixes.contains("Removed trailing commas"))

        let parsed = try service.parseJSONValue(result.repairedJSON)
        let expected: DevJSONValue = .object([
            (key: "user_name", value: .string("Ada")),
            (key: "max-retries", value: .number("3")),
            (key: "active", value: .bool(true)),
            (key: "archived", value: .bool(false)),
            (key: "meta", value: .null),
            (key: "extra", value: .null),
            (key: "tags", value: .array([.string("swift"), .string("json")]))
        ])
        #expect(parsed == expected)
    }

    @Test("Throws cleanly when repairing structurally unrecoverable JSON")
    func repairJSONThrowsOnUnrecoverableInput() {
        #expect(throws: JSONSyntaxError.self) {
            _ = try service.repairJSON(#"{"a": [1, 2}"#)
        }
    }

    @Test("Builds collapsible JSON tree with canonical paths, kinds, counts, and previews")
    func buildJSONTreeMetadataAndPaths() throws {
        let input = """
        {
          "user": {
            "name": "Ada",
            "active": true
          },
          "items": [10, null],
          "empty": {}
        }
        """

        let root = try service.buildJSONTree(from: input)
        #expect(root.id == "$")
        #expect(root.key == nil)
        #expect(root.kind == .object)
        #expect(root.childCount == 3)
        #expect(root.valuePreview == "{3 keys}")

        let userNode = try #require(root.children.first { $0.key == "user" })
        #expect(userNode.id == "$.user")
        #expect(userNode.kind == .object)
        #expect(userNode.childCount == 2)
        #expect(userNode.valuePreview == "{2 keys}")

        let nameNode = try #require(userNode.children.first { $0.key == "name" })
        #expect(nameNode.id == "$.user.name")
        #expect(nameNode.kind == .string)
        #expect(nameNode.childCount == 0)
        #expect(nameNode.valuePreview == #""Ada""#)

        let activeNode = try #require(userNode.children.first { $0.key == "active" })
        #expect(activeNode.id == "$.user.active")
        #expect(activeNode.kind == .bool)
        #expect(activeNode.valuePreview == "true")

        let itemsNode = try #require(root.children.first { $0.key == "items" })
        #expect(itemsNode.id == "$.items")
        #expect(itemsNode.kind == .array)
        #expect(itemsNode.childCount == 2)
        #expect(itemsNode.valuePreview == "[2 items]")
        #expect(itemsNode.children[0].id == "$.items[0]")
        #expect(itemsNode.children[0].key == "[0]")
        #expect(itemsNode.children[0].kind == .number)
        #expect(itemsNode.children[0].valuePreview == "10")
        #expect(itemsNode.children[1].id == "$.items[1]")
        #expect(itemsNode.children[1].kind == .null)
        #expect(itemsNode.children[1].valuePreview == "null")

        let emptyNode = try #require(root.children.first { $0.key == "empty" })
        #expect(emptyNode.childCount == 0)
        #expect(emptyNode.valuePreview == "{0 keys}")
    }

    @Test("Evaluates JSONPath root, dot keys, and bracketed keys with dots")
    func queryJSONPathRootAndKeys() throws {
        let json = #"{"user":{"name":"Ada"},"key.with.dots":42}"#

        let rootMatches = try service.queryJSONPath("$", in: json)
        #expect(rootMatches.count == 1)
        #expect(rootMatches[0].path == "$")

        let nameMatches = try service.queryJSONPath("$.user.name", in: json)
        #expect(nameMatches.count == 1)
        #expect(nameMatches[0].path == "$.user.name")
        #expect(nameMatches[0].value == .string("Ada"))

        let dottedMatches = try service.queryJSONPath("$['key.with.dots']", in: json)
        #expect(dottedMatches.count == 1)
        #expect(dottedMatches[0].path == #"$["key.with.dots"]"#)
        #expect(dottedMatches[0].value == .number("42"))
    }

    @Test("Evaluates JSONPath wildcards and positive/negative array indices")
    func queryJSONPathWildcardsAndIndices() throws {
        let json = #"{"meta":{"a":1,"b":2},"items":["zero","one","two","three"]}"#

        let objectWildcard = try service.queryJSONPath("$.meta.*", in: json)
        #expect(objectWildcard.map(\.path) == ["$.meta.a", "$.meta.b"])
        #expect(objectWildcard.map(\.value) == [.number("1"), .number("2")])

        let arrayWildcard = try service.queryJSONPath("$.items[*]", in: json)
        #expect(arrayWildcard.count == 4)
        #expect(arrayWildcard.map(\.value) == [.string("zero"), .string("one"), .string("two"), .string("three")])

        let first = try service.queryJSONPath("$.items[0]", in: json)
        #expect(first.count == 1)
        #expect(first[0].path == "$.items[0]")
        #expect(first[0].value == .string("zero"))

        let last = try service.queryJSONPath("$.items[-1]", in: json)
        #expect(last.count == 1)
        #expect(last[0].path == "$.items[3]")
        #expect(last[0].value == .string("three"))
    }

    @Test("Evaluates JSONPath slices and index/key unions")
    func queryJSONPathSlicesAndUnions() throws {
        let json = #"{"letters":{"a":1,"b":2,"c":3},"nums":[10,20,30,40]}"#

        let sliceRange = try service.queryJSONPath("$.nums[0:2]", in: json)
        #expect(sliceRange.map(\.value) == [.number("10"), .number("20")])

        let sliceFrom = try service.queryJSONPath("$.nums[1:]", in: json)
        #expect(sliceFrom.map(\.value) == [.number("20"), .number("30"), .number("40")])

        let sliceTo = try service.queryJSONPath("$.nums[:2]", in: json)
        #expect(sliceTo.map(\.value) == [.number("10"), .number("20")])

        let indexUnion = try service.queryJSONPath("$.nums[0,2]", in: json)
        #expect(indexUnion.map(\.path) == ["$.nums[0]", "$.nums[2]"])
        #expect(indexUnion.map(\.value) == [.number("10"), .number("30")])

        let keyUnion = try service.queryJSONPath("$.letters['a','b']", in: json)
        #expect(keyUnion.map(\.path) == ["$.letters.a", "$.letters.b"])
        #expect(keyUnion.map(\.value) == [.number("1"), .number("2")])
    }

    @Test("Evaluates JSONPath recursive descent for named keys and wildcards")
    func queryJSONPathRecursiveDescent() throws {
        let json = """
        {
          "id": 1,
          "group": {
            "id": 2,
            "members": [
              {"id": 3, "name": "A"},
              {"id": 4, "name": "B"}
            ]
          }
        }
        """

        let allIDs = try service.queryJSONPath("$..id", in: json)
        let expectedIDPaths: [String] = [
            "$.id",
            "$.group.id",
            "$.group.members[0].id",
            "$.group.members[1].id"
        ]
        let expectedIDValues: [DevJSONValue] = [.number("1"), .number("2"), .number("3"), .number("4")]
        #expect(allIDs.map(\.path) == expectedIDPaths)
        #expect(allIDs.map(\.value) == expectedIDValues)

        let allDescendants = try service.queryJSONPath("$..*", in: json)
        #expect(allDescendants.count == 10)
        #expect(allDescendants.contains { $0.path == "$.group.members[1].name" && $0.value == .string("B") })
    }

    @Test("Evaluates JSONPath filter predicates for all comparison operators")
    func queryJSONPathFilterComparisons() throws {
        let json = """
        {
          "products": [
            {"sku": "A", "price": 10, "inStock": true},
            {"sku": "B", "price": 20, "inStock": false},
            {"sku": "C", "price": 30, "inStock": true}
          ]
        }
        """

        let eqString = try service.queryJSONPath("$.products[?(@.sku == 'B')].sku", in: json)
        #expect(eqString.map(\.value) == [.string("B")])

        let eqNumber = try service.queryJSONPath("$.products[?(@.price == 20)].sku", in: json)
        #expect(eqNumber.map(\.value) == [.string("B")])

        let eqBool = try service.queryJSONPath("$.products[?(@.inStock == true)].sku", in: json)
        #expect(eqBool.map(\.value) == [.string("A"), .string("C")])

        let notEq = try service.queryJSONPath("$.products[?(@.sku != 'B')].sku", in: json)
        #expect(notEq.map(\.value) == [.string("A"), .string("C")])

        let gt = try service.queryJSONPath("$.products[?(@.price > 20)].sku", in: json)
        #expect(gt.map(\.value) == [.string("C")])

        let gte = try service.queryJSONPath("$.products[?(@.price >= 20)].sku", in: json)
        #expect(gte.map(\.value) == [.string("B"), .string("C")])

        let lt = try service.queryJSONPath("$.products[?(@.price < 20)].sku", in: json)
        #expect(lt.map(\.value) == [.string("A")])

        let lte = try service.queryJSONPath("$.products[?(@.price <= 20)].sku", in: json)
        #expect(lte.map(\.value) == [.string("A"), .string("B")])
    }

    @Test("Evaluates JSONPath existence filter predicate")
    func queryJSONPathFilterExistence() throws {
        let json = """
        {
          "items": [
            {"id": 1, "tag": "featured"},
            {"id": 2},
            {"id": 3, "tag": "sale"}
          ]
        }
        """

        let matches = try service.queryJSONPath("$.items[?(@.tag)].id", in: json)
        #expect(matches.map(\.path) == ["$.items[0].id", "$.items[2].id"])
        #expect(matches.map(\.value) == [.number("1"), .number("3")])
    }

    @Test("Rejects invalid JSONPath expressions with JSONPathError.invalidSyntax")
    func queryJSONPathRejectsInvalidSyntax() {
        let json = #"{"items":[1,2,3]}"#
        let invalidExpressions = ["", "items[0]", "$.items[", "$.."]

        for expr in invalidExpressions {
            do {
                _ = try service.queryJSONPath(expr, in: json)
                Issue.record("Expected invalid JSONPath '\(expr)' to throw")
            } catch let error as JSONPathError {
                if case .invalidSyntax(let message) = error {
                    #expect(!message.isEmpty)
                } else {
                    Issue.record("Unexpected JSONPathError case for '\(expr)'")
                }
            } catch {
                Issue.record("Unexpected error type for '\(expr)': \(error)")
            }
        }
    }

    @Test("Generates Swift Codable Sendable struct with CodingKeys and escaped keywords")
    func generateModelsSwiftSnakeCaseCodingKeysAndKeywords() throws {
        let json = """
        {
          "user_id": 42,
          "display_name": "Ada",
          "type": "admin",
          "default": true,
          "score": 98.5
        }
        """

        let code = try service.generateModels(
            from: json,
            options: JSONCodegenOptions(
                language: .swiftCodable,
                rootName: "User",
                makeSwiftSendable: true,
                useSwiftLet: true,
                allOptional: false
            )
        )

        #expect(code.contains("struct User: Codable, Sendable {"))
        #expect(code.contains("    let userId: Int"))
        #expect(code.contains("    let displayName: String"))
        #expect(code.contains("    let `type`: String"))
        #expect(code.contains("    let `default`: Bool"))
        #expect(code.contains("    let score: Double"))
        #expect(code.contains("    enum CodingKeys: String, CodingKey {"))
        #expect(code.contains(#"        case userId = "user_id""#))
        #expect(code.contains(#"        case displayName = "display_name""#))
        #expect(code.contains("        case `type`"))
        #expect(code.contains("        case `default`"))
        #expect(code.contains("        case score"))
    }

    @Test("Generates Swift models with heterogeneous array merging, var toggle, and allOptional")
    func generateModelsSwiftHeterogeneousArrayAndOptions() throws {
        let json = """
        [
          {"id": 1, "title": "First", "note": null},
          {"id": 2, "title": "Second", "rating": 4.5, "note": "Good"}
        ]
        """

        let defaultSwift = try service.generateModels(
            from: json,
            options: JSONCodegenOptions(
                language: .swiftCodable,
                rootName: "Book",
                makeSwiftSendable: true,
                useSwiftLet: true,
                allOptional: false
            )
        )
        #expect(defaultSwift.contains("typealias Book = [BookItem]"))
        #expect(defaultSwift.contains("struct BookItem: Codable, Sendable {"))
        #expect(defaultSwift.contains("    let id: Int"))
        #expect(defaultSwift.contains("    let title: String"))
        #expect(defaultSwift.contains("    let note: String?"))
        #expect(defaultSwift.contains("    let rating: Double?"))

        let mutableOptionalSwift = try service.generateModels(
            from: json,
            options: JSONCodegenOptions(
                language: .swiftCodable,
                rootName: "Book",
                makeSwiftSendable: false,
                useSwiftLet: false,
                allOptional: true
            )
        )
        #expect(mutableOptionalSwift.contains("struct BookItem: Codable {"))
        #expect(!mutableOptionalSwift.contains("Sendable"))
        #expect(mutableOptionalSwift.contains("    var id: Int?"))
        #expect(mutableOptionalSwift.contains("    var title: String?"))
        #expect(mutableOptionalSwift.contains("    var note: String?"))
        #expect(mutableOptionalSwift.contains("    var rating: Double?"))
    }

    @Test("Generates TypeScript interfaces with quoted hyphenated keys, arrays, and nullability")
    func generateModelsTypeScriptInterfaces() throws {
        let json = """
        {
          "content-type": "application/json",
          "tags": ["swift", "macos"],
          "items": [
            {"id": 1, "label": "A", "note": null},
            {"id": 2, "note": "ok"}
          ]
        }
        """

        let ts = try service.generateModels(
            from: json,
            options: JSONCodegenOptions(
                language: .typeScript,
                rootName: "Payload",
                allOptional: false
            )
        )

        #expect(ts.contains("export interface Payload {"))
        #expect(ts.contains(#"    "content-type": string;"#))
        #expect(ts.contains("    tags: string[];"))
        #expect(ts.contains("    items: Item[];"))
        #expect(ts.contains("export interface Item {"))
        #expect(ts.contains("    id: number;"))
        #expect(ts.contains("    label?: string;"))
        #expect(ts.contains("    note: string | null;"))
    }
}

// MARK: - 2. Bidirectional Format Converter Tests (17 Tests)

@Suite("Bidirectional Format Converter")
struct DevFormatConverterTests {
    private var converter: DevFormatConverterService { DevFormatConverterService.shared }
    private var jsonService: DeveloperToolService { DeveloperToolService.shared }

    @Test("Throws emptyInput for empty and whitespace-only inputs")
    func emptyAndWhitespaceThrowsEmptyInput() {
        for input in ["", "   ", "\n\t\r\n"] {
            #expect(throws: DevFormatConversionError.emptyInput) {
                _ = try converter.convert(input, from: .json, to: .yaml)
            }
            #expect(throws: DevFormatConversionError.emptyInput) {
                _ = try converter.parse(input, format: .csv)
            }
        }
    }

    @Test("Round-trips JSON -> YAML -> JSON preserving types and strings requiring quotes")
    func jsonToYamlToJsonRoundTrip() throws {
        let originalJSON = """
        {
          "name": "PocketKit",
          "version": 4,
          "pi": 3.14,
          "enabled": true,
          "deprecated": false,
          "empty": null,
          "quotedStrings": {
            "boolLike": "true",
            "numLike": "123",
            "colon": "a: b",
            "commentLike": "#comment"
          },
          "list": [1, "two", false, null]
        }
        """

        let yaml = try converter.convert(originalJSON, from: .json, to: .yaml)
        #expect(yaml.contains(#"boolLike: "true""#))
        #expect(yaml.contains(#"numLike: "123""#))
        #expect(yaml.contains(#"colon: "a: b""#))
        #expect(yaml.contains(##"commentLike: "#comment""##))

        let roundTrippedJSON = try converter.convert(yaml, from: .yaml, to: .json)
        let originalAST = try jsonService.parseJSONValue(originalJSON)
        let roundTrippedAST = try jsonService.parseJSONValue(roundTrippedJSON)
        #expect(originalAST == roundTrippedAST)
    }

    @Test("Parses YAML nested maps, block sequences, and list-of-objects")
    func yamlParsesNestedMapsSequencesAndListOfObjects() throws {
        let yaml = """
        project:
          name: PocketKit
          targets:
            - macOS
            - Tests
          authors:
            - name: Ada
              role: Lead
            - name: Grace
              role: Core
        """

        let ast = try converter.parse(yaml, format: .yaml)
        let ada: DevJSONValue = .object([(key: "name", value: .string("Ada")), (key: "role", value: .string("Lead"))])
        let grace: DevJSONValue = .object([(key: "name", value: .string("Grace")), (key: "role", value: .string("Core"))])
        let project: DevJSONValue = .object([
            (key: "name", value: .string("PocketKit")),
            (key: "targets", value: .array([.string("macOS"), .string("Tests")])),
            (key: "authors", value: .array([ada, grace]))
        ])
        let expected: DevJSONValue = .object([(key: "project", value: project)])
        #expect(ast == expected)
    }

    @Test("Parses YAML inline flow collections, comments, nulls, and quoted strings")
    func yamlParsesFlowCommentsNullsAndQuotes() throws {
        let yaml = """
        # Full-line comment
        ---
        tags: [swift, 42, true] # inline comment
        meta: {env: prod, retries: 3}
        emptyTilde: ~
        emptyNull: null
        single: 'it''s fine'
        double: "line1\\nline2"
        """

        let ast = try converter.parse(yaml, format: .yaml)
        let meta: DevJSONValue = .object([(key: "env", value: .string("prod")), (key: "retries", value: .number("3"))])
        let expected: DevJSONValue = .object([
            (key: "tags", value: .array([.string("swift"), .number("42"), .bool(true)])),
            (key: "meta", value: meta),
            (key: "emptyTilde", value: .null),
            (key: "emptyNull", value: .null),
            (key: "single", value: .string("it's fine")),
            (key: "double", value: .string("line1\nline2"))
        ])
        #expect(ast == expected)
    }

    @Test("Round-trips CSV -> JSON -> CSV with RFC 4180 quotes, escaped quotes, commas, and newlines")
    func csvToJsonToCsvRoundTripRFC4180() throws {
        let originalCSV = """
        name,note,count,active
        "Smith, Alice","Said ""Hello""
        on two lines",12,true
        Bob,"Simple, value",7,false
        """

        let json = try converter.convert(originalCSV, from: .csv, to: .json)
        let firstAST = try jsonService.parseJSONValue(json)

        let aliceRow: DevJSONValue = .object([
            (key: "name", value: .string("Smith, Alice")),
            (key: "note", value: .string("Said \"Hello\"\non two lines")),
            (key: "count", value: .number("12")),
            (key: "active", value: .bool(true))
        ])
        let bobRow: DevJSONValue = .object([
            (key: "name", value: .string("Bob")),
            (key: "note", value: .string("Simple, value")),
            (key: "count", value: .number("7")),
            (key: "active", value: .bool(false))
        ])
        let expectedAST: DevJSONValue = .array([aliceRow, bobRow])
        #expect(firstAST == expectedAST)

        let regeneratedCSV = try converter.convert(json, from: .json, to: .csv)
        #expect(regeneratedCSV.contains(#""Smith, Alice""#))
        #expect(regeneratedCSV.contains(#"Said ""Hello"""#))

        let reparsedAST = try converter.parse(regeneratedCSV, format: .csv)
        #expect(reparsedAST == firstAST)
    }

    @Test("Parses and serializes CSV with custom semicolon and tab delimiters")
    func csvCustomDelimitersSemicolonAndTab() throws {
        let semiOptions = DevFormatConverterOptions(csvDelimiter: ";")
        let semiCSV = "id;city\n1;Dhaka\n2;Tokyo"
        let semiJSON = try converter.convert(semiCSV, from: .csv, to: .json, options: semiOptions)
        let semiBack = try converter.convert(semiJSON, from: .json, to: .csv, options: semiOptions)
        #expect(semiBack == semiCSV)

        let tabOptions = DevFormatConverterOptions(csvDelimiter: "\t")
        let tabCSV = "key\tvalue\nalpha\t100\nbeta\t200"
        let tabJSON = try converter.convert(tabCSV, from: .csv, to: .json, options: tabOptions)
        let tabBack = try converter.convert(tabJSON, from: .json, to: .csv, options: tabOptions)
        #expect(tabBack == tabCSV)
    }

    @Test("Serializes a single JSON object into a 1-row CSV")
    func csvSingleObjectToOneRowCSV() throws {
        let singleObjectJSON = #"{"id":99,"name":"PocketKit","verified":true}"#

        let withHeader = try converter.convert(singleObjectJSON, from: .json, to: .csv)
        #expect(withHeader == "id,name,verified\n99,PocketKit,true")

        let withoutHeader = try converter.convert(
            singleObjectJSON,
            from: .json,
            to: .csv,
            options: DevFormatConverterOptions(csvIncludeHeader: false)
        )
        #expect(withoutHeader == "99,PocketKit,true")
    }

    @Test("Round-trips XML -> JSON -> XML with nested elements, repeated siblings, and XML header")
    func xmlToJsonToXmlNestedAndRepeatedSiblings() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <catalog>
          <book>
            <title>Swift</title>
            <pages>320</pages>
          </book>
          <book>
            <title>Algorithms</title>
            <pages>450</pages>
          </book>
        </catalog>
        """

        let json = try converter.convert(xml, from: .xml, to: .json)
        let ast = try jsonService.parseJSONValue(json)

        let book1: DevJSONValue = .object([(key: "title", value: .string("Swift")), (key: "pages", value: .number("320"))])
        let book2: DevJSONValue = .object([(key: "title", value: .string("Algorithms")), (key: "pages", value: .number("450"))])
        let catalog: DevJSONValue = .object([(key: "book", value: .array([book1, book2]))])
        let expected: DevJSONValue = .object([(key: "catalog", value: catalog)])
        #expect(ast == expected)

        let regeneratedXML = try converter.convert(
            json,
            from: .json,
            to: .xml,
            options: DevFormatConverterOptions(xmlRootElementName: "catalog")
        )
        #expect(regeneratedXML.hasPrefix(#"<?xml version="1.0" encoding="UTF-8"?>"#))
        #expect(regeneratedXML.contains("<catalog>"))
        #expect(regeneratedXML.contains("<title>Swift</title>"))

        let reparsedAST = try converter.parse(regeneratedXML, format: .xml)
        #expect(reparsedAST == ast)
    }

    @Test("Round-trips XML attributes and entity escaping/unescaping")
    func xmlAttributesAndEntitiesRoundTrip() throws {
        let xml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <note id="n1" label="A &amp; B &quot;C&quot;">
          <body>5 &lt; 10 &amp; 20 &gt; 15</body>
        </note>
        """

        let json = try converter.convert(xml, from: .xml, to: .json)
        let ast = try jsonService.parseJSONValue(json)

        let noteBody: DevJSONValue = .object([
            (key: "@id", value: .string("n1")),
            (key: "@label", value: .string(#"A & B "C""#)),
            (key: "body", value: .string("5 < 10 & 20 > 15"))
        ])
        let expected: DevJSONValue = .object([(key: "note", value: noteBody)])
        #expect(ast == expected)

        let regeneratedXML = try converter.convert(
            json,
            from: .json,
            to: .xml,
            options: DevFormatConverterOptions(xmlRootElementName: "note")
        )
        #expect(regeneratedXML.contains(#"label="A &amp; B &quot;C&quot;""#))
        #expect(regeneratedXML.contains("<body>5 &lt; 10 &amp; 20 &gt; 15</body>"))

        let reparsedAST = try converter.parse(regeneratedXML, format: .xml)
        #expect(reparsedAST == ast)
    }

    @Test("Round-trips Plist -> JSON -> Plist keeping CFBoolean strictly boolean and preserving types")
    func plistToJsonToPlistPreservesCFBooleanAndTypes() throws {
        let plistXML = """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <plist version="1.0">
        <dict>
            <key>active</key>
            <true/>
            <key>archived</key>
            <false/>
            <key>count</key>
            <integer>42</integer>
            <key>name</key>
            <string>PocketKit</string>
            <key>ratio</key>
            <real>2.5</real>
            <key>tags</key>
            <array>
                <string>dev</string>
                <integer>1</integer>
                <false/>
            </array>
        </dict>
        </plist>
        """

        let json = try converter.convert(plistXML, from: .plist, to: .json)
        let ast = try jsonService.parseJSONValue(json)
        let expected: DevJSONValue = .object([
            (key: "active", value: .bool(true)),
            (key: "archived", value: .bool(false)),
            (key: "count", value: .number("42")),
            (key: "name", value: .string("PocketKit")),
            (key: "ratio", value: .number("2.5")),
            (key: "tags", value: .array([.string("dev"), .number("1"), .bool(false)]))
        ])
        #expect(ast == expected)

        let roundTrippedPlist = try converter.convert(json, from: .json, to: .plist)
        #expect(roundTrippedPlist.contains("<true/>"))
        #expect(roundTrippedPlist.contains("<false/>"))

        let reparsedAST = try converter.parse(roundTrippedPlist, format: .plist)
        #expect(reparsedAST == ast)
    }

    @Test("Serializes JSON null safely to XML Plist without crashing PropertyListSerialization")
    func plistSerializesNullSafely() throws {
        let jsonWithNull = #"{"name":"PocketKit","optionalField":null,"nested":{"missing":null}}"#

        let plist = try converter.convert(jsonWithNull, from: .json, to: .plist)
        #expect(plist.contains("<plist"))

        let reparsed = try converter.parse(plist, format: .plist)
        let nested: DevJSONValue = .object([(key: "missing", value: .string(""))])
        let expected: DevJSONValue = .object([
            (key: "name", value: .string("PocketKit")),
            (key: "nested", value: nested),
            (key: "optionalField", value: .string(""))
        ])
        #expect(reparsed == expected)
    }

    @Test("Converts YAML directly to CSV")
    func crossFormatYamlToCsv() throws {
        let yaml = """
        - id: 1
          name: Alpha
        - id: 2
          name: Beta
        """

        let csv = try converter.convert(yaml, from: .yaml, to: .csv)
        #expect(csv == "id,name\n1,Alpha\n2,Beta")
    }

    @Test("Converts CSV directly to XML")
    func crossFormatCsvToXml() throws {
        let csv = "id,role\n1,admin\n2,editor"
        let xml = try converter.convert(csv, from: .csv, to: .xml)

        #expect(xml.hasPrefix(#"<?xml version="1.0" encoding="UTF-8"?>"#))
        #expect(xml.contains("<root>"))
        #expect(xml.contains("<role>admin</role>"))
        #expect(xml.contains("<role>editor</role>"))

        let parsed = try converter.parse(xml, format: .xml)
        let item1: DevJSONValue = .object([(key: "id", value: .number("1")), (key: "role", value: .string("admin"))])
        let item2: DevJSONValue = .object([(key: "id", value: .number("2")), (key: "role", value: .string("editor"))])
        let rootValue: DevJSONValue = .object([(key: "item", value: .array([item1, item2]))])
        let expected: DevJSONValue = .object([(key: "root", value: rootValue)])
        #expect(parsed == expected)
    }

    @Test("Converts XML directly to YAML")
    func crossFormatXmlToYaml() throws {
        let xml = """
        <config>
          <host>localhost</host>
          <port>8080</port>
          <tls>true</tls>
        </config>
        """

        let yaml = try converter.convert(xml, from: .xml, to: .yaml)
        let reparsed = try converter.parse(yaml, format: .yaml)
        let configBody: DevJSONValue = .object([
            (key: "host", value: .string("localhost")),
            (key: "port", value: .number("8080")),
            (key: "tls", value: .bool(true))
        ])
        let expected: DevJSONValue = .object([(key: "config", value: configBody)])
        #expect(reparsed == expected)
    }

    @Test("Converts JSON directly to Plist")
    func crossFormatJsonToPlist() throws {
        let json = #"{"bundle":"com.pocketkit.app","build":42,"debug":false}"#
        let plist = try converter.convert(json, from: .json, to: .plist)

        #expect(plist.contains("<key>bundle</key>"))
        #expect(plist.contains("<string>com.pocketkit.app</string>"))
        #expect(plist.contains("<integer>42</integer>"))
        #expect(plist.contains("<false/>"))
    }

    @Test("Throws parseFailed cleanly for malformed inputs across all formats")
    func malformedInputsThrowParseFailed() {
        let malformedCases: [(DevDataFormat, String)] = [
            (.json, #"{"broken": }"#),
            (.yaml, "a:\n\tb: 1"),
            (.csv, "a,b\n\"unterminated,2"),
            (.xml, "<root><child></root>"),
            (.plist, "<not-a-valid-plist")
        ]

        for (format, payload) in malformedCases {
            do {
                _ = try converter.parse(payload, format: format)
                Issue.record("Expected malformed \(format.rawValue) to throw parseFailed")
            } catch let error as DevFormatConversionError {
                if case .parseFailed(let reportedFormat, let reason) = error {
                    #expect(reportedFormat == format)
                    #expect(!reason.isEmpty)
                } else {
                    Issue.record("Expected .parseFailed for \(format.rawValue), got \(error)")
                }
            } catch {
                Issue.record("Unexpected error type for \(format.rawValue): \(error)")
            }
        }
    }

    @Test("Throws unsupportedConversion when serializing a scalar JSON value to CSV")
    func csvRejectsScalarTopLevelValue() {
        do {
            _ = try converter.convert("42", from: .json, to: .csv)
            Issue.record("Expected scalar JSON to CSV to throw unsupportedConversion")
        } catch let error as DevFormatConversionError {
            if case .unsupportedConversion(let reason) = error {
                #expect(!reason.isEmpty)
            } else {
                Issue.record("Expected .unsupportedConversion, got \(error)")
            }
        } catch {
            Issue.record("Unexpected error type: \(error)")
        }
    }
}

// MARK: - 3. Diff Inspector Tests (15 Tests)

@Suite("Diff Inspector")
struct DevDiffServiceTests {
    private var diffService: DevDiffService { DevDiffService.shared }

    @Test("Reports identical summary and empty patch for empty inputs and CRLF vs LF")
    func diffTextIdenticalEmptyAndLineEndings() {
        let empty = diffService.diffText(left: "", right: "")
        #expect(empty.summary.isIdentical)
        #expect(empty.rows.isEmpty)
        #expect(empty.unifiedPatch.isEmpty)

        let normalized = diffService.diffText(left: "alpha\r\nbeta\r\n", right: "alpha\nbeta")
        #expect(normalized.summary.isIdentical)
        #expect(normalized.summary.unchangedLines == 2)
        #expect(normalized.summary.addedLines == 0)
        #expect(normalized.summary.removedLines == 0)
        #expect(normalized.summary.modifiedLines == 0)
        #expect(normalized.unifiedPatch.isEmpty)
    }

    @Test("Detects pure additions with accurate line numbers and summary")
    func diffTextPureAdditions() {
        let result = diffService.diffText(left: "one\ntwo", right: "one\ntwo\nthree\nfour")

        #expect(!result.summary.isIdentical)
        #expect(result.summary.unchangedLines == 2)
        #expect(result.summary.addedLines == 2)
        #expect(result.summary.removedLines == 0)
        #expect(result.summary.modifiedLines == 0)

        let addedRows = result.rows.filter { $0.kind == .added }
        #expect(addedRows.count == 2)
        #expect(addedRows[0].leftLineNumber == nil)
        #expect(addedRows[0].rightLineNumber == 3)
        #expect(addedRows[0].rightText == "three")
        #expect(addedRows[1].leftLineNumber == nil)
        #expect(addedRows[1].rightLineNumber == 4)
        #expect(addedRows[1].rightText == "four")
        #expect(result.unifiedPatch.contains("+three"))
        #expect(result.unifiedPatch.contains("+four"))
    }

    @Test("Detects pure removals with accurate line numbers and summary")
    func diffTextPureRemovals() {
        let result = diffService.diffText(left: "one\ntwo\nthree", right: "one")

        #expect(!result.summary.isIdentical)
        #expect(result.summary.unchangedLines == 1)
        #expect(result.summary.removedLines == 2)
        #expect(result.summary.addedLines == 0)
        #expect(result.summary.modifiedLines == 0)

        let removedRows = result.rows.filter { $0.kind == .removed }
        #expect(removedRows.count == 2)
        #expect(removedRows[0].leftLineNumber == 2)
        #expect(removedRows[0].rightLineNumber == nil)
        #expect(removedRows[0].leftText == "two")
        #expect(removedRows[1].leftLineNumber == 3)
        #expect(removedRows[1].rightLineNumber == nil)
        #expect(removedRows[1].leftText == "three")
        #expect(result.unifiedPatch.contains("-two"))
        #expect(result.unifiedPatch.contains("-three"))
    }

    @Test("Pairs adjacent deletions and insertions into modified rows plus leftover rows")
    func diffTextPairedModifiedRowsAndSummaryCounts() {
        let left = "header\noldA\noldB\nfooter"
        let right = "header\nnewA\nfooter"

        let result = diffService.diffText(left: left, right: right)
        #expect(result.summary.unchangedLines == 2)
        #expect(result.summary.modifiedLines == 1)
        #expect(result.summary.removedLines == 1)
        #expect(result.summary.addedLines == 0)

        #expect(result.rows.count == 4)
        #expect(result.rows[0].kind == .unchanged)
        #expect(result.rows[1].kind == .modified)
        #expect(result.rows[1].leftLineNumber == 2)
        #expect(result.rows[1].rightLineNumber == 2)
        #expect(result.rows[1].leftText == "oldA")
        #expect(result.rows[1].rightText == "newA")
        #expect(result.rows[2].kind == .removed)
        #expect(result.rows[2].leftLineNumber == 3)
        #expect(result.rows[2].rightLineNumber == nil)
        #expect(result.rows[3].kind == .unchanged)
        #expect(result.rows[3].leftLineNumber == 4)
        #expect(result.rows[3].rightLineNumber == 3)
    }

    @Test("Computes inline word/token diff segments isolating changed words")
    func diffTextInlineWordTokenHighlighting() throws {
        let result = diffService.diffText(
            left: "let timeout = 30 // seconds",
            right: "let timeout = 60 // seconds"
        )

        #expect(result.rows.count == 1)
        let row = try #require(result.rows.first)
        #expect(row.kind == .modified)

        let leftKinds: [InlineDiffSegmentKind] = row.leftInlineSegments.map(\.kind)
        let leftTexts: [String] = row.leftInlineSegments.map(\.text)
        let expectedLeftKinds: [InlineDiffSegmentKind] = [.unchanged, .removed, .unchanged]
        let expectedLeftTexts: [String] = ["let timeout = ", "30", " // seconds"]
        #expect(leftKinds == expectedLeftKinds)
        #expect(leftTexts == expectedLeftTexts)

        let rightKinds: [InlineDiffSegmentKind] = row.rightInlineSegments.map(\.kind)
        let rightTexts: [String] = row.rightInlineSegments.map(\.text)
        let expectedRightKinds: [InlineDiffSegmentKind] = [.unchanged, .added, .unchanged]
        let expectedRightTexts: [String] = ["let timeout = ", "60", " // seconds"]
        #expect(rightKinds == expectedRightKinds)
        #expect(rightTexts == expectedRightTexts)
    }

    @Test("Respects ignoreWhitespace option in text diff")
    func diffTextIgnoreWhitespaceOption() {
        let left = "  let   x = 1  "
        let right = "let x = 1"

        let strict = diffService.diffText(left: left, right: right, options: TextDiffOptions(ignoreWhitespace: false))
        #expect(!strict.summary.isIdentical)
        #expect(strict.summary.modifiedLines == 1)

        let ignored = diffService.diffText(left: left, right: right, options: TextDiffOptions(ignoreWhitespace: true))
        #expect(ignored.summary.isIdentical)
        #expect(ignored.summary.unchangedLines == 1)
    }

    @Test("Respects ignoreCase option in text diff")
    func diffTextIgnoreCaseOption() {
        let left = "Hello PocketKit"
        let right = "hello pocketkit"

        let strict = diffService.diffText(left: left, right: right, options: TextDiffOptions(ignoreCase: false))
        #expect(!strict.summary.isIdentical)

        let ignored = diffService.diffText(left: left, right: right, options: TextDiffOptions(ignoreCase: true))
        #expect(ignored.summary.isIdentical)
    }

    @Test("Respects trimTrailingWhitespace option without ignoring leading indentation")
    func diffTextTrimTrailingWhitespaceOption() {
        let trailingOnly = diffService.diffText(
            left: "hello   \t",
            right: "hello",
            options: TextDiffOptions(trimTrailingWhitespace: true)
        )
        #expect(trailingOnly.summary.isIdentical)

        let leadingIndentDiff = diffService.diffText(
            left: "  hello  ",
            right: "hello",
            options: TextDiffOptions(trimTrailingWhitespace: true)
        )
        #expect(!leadingIndentDiff.summary.isIdentical)
        #expect(leadingIndentDiff.summary.modifiedLines == 1)
    }

    @Test("Formats unified diff patch headers and respects contextLines")
    func diffTextUnifiedPatchHeadersAndContextLines() {
        let left = "line1\nline2\nline3\nline4\nline5"
        let right = "line1\nline2\nLINE3\nline4\nline5"

        let patchContext1 = diffService.diffText(
            left: left,
            right: right,
            options: TextDiffOptions(contextLines: 1),
            leftLabel: "a/file.txt",
            rightLabel: "b/file.txt"
        ).unifiedPatch

        #expect(
            patchContext1 == """
            --- a/file.txt
            +++ b/file.txt
            @@ -2,3 +2,3 @@
             line2
            -line3
            +LINE3
             line4
            """
        )

        let patchContext0 = diffService.diffText(
            left: left,
            right: right,
            options: TextDiffOptions(contextLines: 0),
            leftLabel: "a/file.txt",
            rightLabel: "b/file.txt"
        ).unifiedPatch

        #expect(
            patchContext0 == """
            --- a/file.txt
            +++ b/file.txt
            @@ -3,1 +3,1 @@
            -line3
            +LINE3
            """
        )
    }

    @Test("Performs key-order-independent semantic JSON equality")
    func diffJSONKeyOrderIndependentEquality() throws {
        let left = #"{"a":1,"b":2,"nested":{"x":true,"y":null}}"#
        let right = #"{"nested":{"y":null,"x":true},"b":2,"a":1}"#

        let result = try diffService.diffJSON(left: left, right: right)
        #expect(result.isSemanticallyEqual)
        #expect(result.entries.isEmpty)
        #expect(result.addedCount == 0)
        #expect(result.removedCount == 0)
        #expect(result.modifiedCount == 0)
        #expect(result.typeChangedCount == 0)
    }

    @Test("Detects added, removed, and modified JSON values with canonical JSONPaths")
    func diffJSONDetectsAddedRemovedModified() throws {
        let left = """
        {
          "user": {"name": "Ada", "role": "viewer", "legacy": true},
          "items": [{"price": 10}, {"price": 20}]
        }
        """
        let right = """
        {
          "user": {"name": "Ada", "role": "admin", "team": "core"},
          "items": [{"price": 10}, {"price": 25}]
        }
        """

        let result = try diffService.diffJSON(left: left, right: right)
        #expect(!result.isSemanticallyEqual)
        #expect(result.addedCount == 1)
        #expect(result.removedCount == 1)
        #expect(result.modifiedCount == 2)
        #expect(result.typeChangedCount == 0)

        let expectedEntries: [SemanticJSONDiffEntry] = [
            SemanticJSONDiffEntry(path: "$.items[1].price", kind: .modified, leftValue: "20", rightValue: "25"),
            SemanticJSONDiffEntry(path: "$.user.legacy", kind: .removed, leftValue: "true", rightValue: nil),
            SemanticJSONDiffEntry(path: "$.user.role", kind: .modified, leftValue: #""viewer""#, rightValue: #""admin""#),
            SemanticJSONDiffEntry(path: "$.user.team", kind: .added, leftValue: nil, rightValue: #""core""#)
        ]
        #expect(result.entries == expectedEntries)
    }

    @Test("Detects typeChanged entries when JSON types diverge")
    func diffJSONDetectsTypeChanged() throws {
        let left = #"{"id":"1","flag":true,"empty":null}"#
        let right = #"{"id":1,"flag":"true","empty":0}"#

        let result = try diffService.diffJSON(left: left, right: right)
        #expect(!result.isSemanticallyEqual)
        #expect(result.typeChangedCount == 3)
        #expect(result.modifiedCount == 0)

        let expectedEntries: [SemanticJSONDiffEntry] = [
            SemanticJSONDiffEntry(path: "$.empty", kind: .typeChanged, leftValue: "null", rightValue: "0"),
            SemanticJSONDiffEntry(path: "$.flag", kind: .typeChanged, leftValue: "true", rightValue: #""true""#),
            SemanticJSONDiffEntry(path: "$.id", kind: .typeChanged, leftValue: #""1""#, rightValue: "1")
        ]
        #expect(result.entries == expectedEntries)
    }

    @Test("Respects numericEquivalence option for 1 vs 1.0")
    func diffJSONNumericEquivalenceOption() throws {
        let left = #"{"amount":1,"scale":100}"#
        let right = #"{"amount":1.0,"scale":1e2}"#

        let equivalent = try diffService.diffJSON(
            left: left,
            right: right,
            options: SemanticJSONDiffOptions(numericEquivalence: true)
        )
        #expect(equivalent.isSemanticallyEqual)

        let strict = try diffService.diffJSON(
            left: left,
            right: right,
            options: SemanticJSONDiffOptions(numericEquivalence: false)
        )
        #expect(!strict.isSemanticallyEqual)
        #expect(strict.modifiedCount == 2)
        #expect(strict.entries.map(\.path) == ["$.amount", "$.scale"])
    }

    @Test("Respects ignoreArrayOrder option for reordered arrays and multisets")
    func diffJSONIgnoreArrayOrderOption() throws {
        let left = #"{"nums":[1,2,3]}"#
        let right = #"{"nums":[3,1,2]}"#

        let unordered = try diffService.diffJSON(
            left: left,
            right: right,
            options: SemanticJSONDiffOptions(ignoreArrayOrder: true)
        )
        #expect(unordered.isSemanticallyEqual)

        let ordered = try diffService.diffJSON(
            left: left,
            right: right,
            options: SemanticJSONDiffOptions(ignoreArrayOrder: false)
        )
        #expect(!ordered.isSemanticallyEqual)
        #expect(ordered.modifiedCount == 3)

        // Multiset counts must still be honored when ignoreArrayOrder is true
        let multisetDiff = try diffService.diffJSON(
            left: #"{"nums":[1,1,2]}"#,
            right: #"{"nums":[1,2,2]}"#,
            options: SemanticJSONDiffOptions(ignoreArrayOrder: true)
        )
        #expect(!multisetDiff.isSemanticallyEqual)
        #expect(multisetDiff.removedCount == 1)
        #expect(multisetDiff.addedCount == 1)
    }

    @Test("Throws JSONSyntaxError on invalid JSON in diffJSON")
    func diffJSONThrowsOnInvalidJSON() {
        #expect(throws: JSONSyntaxError.self) {
            _ = try diffService.diffJSON(left: "{invalid}", right: "{}")
        }
        #expect(throws: JSONSyntaxError.self) {
            _ = try diffService.diffJSON(left: "{}", right: "[1, 2")
        }
    }
}

// MARK: - 4. SQL & Text Studio Tests (16 Tests)

@Suite("SQL & Text Studio")
struct DevSQLAndTextServiceTests {
    private var service: DevSQLAndTextService { DevSQLAndTextService.shared }

    @Test("Formats multi-clause SELECT query with JOIN, ON, WHERE, AND, GROUP BY, ORDER BY, and LIMIT")
    func formatSQLMultiClauseQuery() {
        let input = """
        select u.id, u.name from users u inner join orders o on u.id = o.user_id \
        where u.active = true and o.total > 100 group by u.id, u.name order by u.id desc limit 10
        """

        let formatted = service.formatSQL(input)
        #expect(
            formatted == """
            SELECT
              u.id,
              u.name
            FROM users u
            INNER JOIN orders o
              ON u.id = o.user_id
            WHERE u.active = TRUE
              AND o.total > 100
            GROUP BY u.id, u.name
            ORDER BY u.id DESC
            LIMIT 10
            """
        )
    }

    @Test("Respects uppercase, lowercase, and preserve SQL keyword casing")
    func formatSQLKeywordCasingOptions() {
        let input = "Select id From users Where active = True"

        let upper = service.formatSQL(input, options: SQLFormatOptions(keywordCase: .uppercase))
        #expect(upper == "SELECT\n  id\nFROM users\nWHERE active = TRUE")

        let lower = service.formatSQL(input, options: SQLFormatOptions(keywordCase: .lowercase))
        #expect(lower == "select\n  id\nfrom users\nwhere active = true")

        let preserved = service.formatSQL(input, options: SQLFormatOptions(keywordCase: .preserve))
        #expect(preserved == "Select\n  id\nFrom users\nWhere active = True")
    }

    @Test("Respects custom indentSpaces and separates multi-statement SQL with blank lines")
    func formatSQLCustomIndentAndMultiStatements() {
        let input = "select a, b from t1; delete from t2 where id = 1;"
        let formatted = service.formatSQL(
            input,
            options: SQLFormatOptions(indentSpaces: 4, keywordCase: .uppercase)
        )

        #expect(
            formatted == """
            SELECT
                a,
                b
            FROM t1;

            DELETE FROM t2
            WHERE id = 1;
            """
        )
    }

    @Test("Preserves content inside single quotes, double quotes, and backticks during formatSQL and minifySQL")
    func sqlPreservesQuotedLiteralsAndIdentifiers() {
        let input = """
        select "select", `from`, 'It''s a SELECT -- not a comment /* nope */' from users where name = 'O''Brien'
        """

        let formatted = service.formatSQL(input)
        #expect(formatted.contains(#""select""#))
        #expect(formatted.contains("`from`"))
        #expect(formatted.contains("'It''s a SELECT -- not a comment /* nope */'"))
        #expect(formatted.contains("'O''Brien'"))

        let minified = service.minifySQL(input)
        #expect(minified.contains(#""select""#))
        #expect(minified.contains("`from`"))
        #expect(minified.contains("'It''s a SELECT -- not a comment /* nope */'"))
        #expect(minified.contains("'O''Brien'"))
    }

    @Test("Minifies SQL while stripping line and block comments cleanly")
    func minifySQLStripsCommentsCleanly() {
        let input = """
        -- Fetch active count
        SELECT
          COUNT(id), /* inline block comment */
          status
        FROM users -- trailing comment
        WHERE active = TRUE;
        """

        let minified = service.minifySQL(input)
        #expect(!minified.contains("--"))
        #expect(!minified.contains("/*"))
        #expect(minified == "SELECT COUNT(id),status FROM users WHERE active = TRUE;")
    }

    @Test("Converts text across all 12 TextCaseStyle variants")
    func convertCaseAllTwelveStyles() {
        let input = "user_profile_name"

        #expect(service.convertCase(input, to: .camelCase) == "userProfileName")
        #expect(service.convertCase(input, to: .pascalCase) == "UserProfileName")
        #expect(service.convertCase(input, to: .snakeCase) == "user_profile_name")
        #expect(service.convertCase(input, to: .screamingSnakeCase) == "USER_PROFILE_NAME")
        #expect(service.convertCase(input, to: .kebabCase) == "user-profile-name")
        #expect(service.convertCase(input, to: .trainCase) == "User-Profile-Name")
        #expect(service.convertCase(input, to: .dotCase) == "user.profile.name")
        #expect(service.convertCase(input, to: .pathCase) == "user/profile/name")
        #expect(service.convertCase(input, to: .titleCase) == "User Profile Name")
        #expect(service.convertCase(input, to: .sentenceCase) == "User profile name")
        #expect(service.convertCase(input, to: .uppercase) == "USER_PROFILE_NAME")
        #expect(service.convertCase("User_Profile_Name", to: .lowercase) == "user_profile_name")
    }

    @Test("Handles acronym boundaries accurately when tokenizing and converting case")
    func convertCaseAcronymBoundaries() {
        #expect(service.tokenizeIdentifierWords("XMLHttpRequest") == ["XML", "Http", "Request"])
        #expect(service.tokenizeIdentifierWords("getURLPath") == ["get", "URL", "Path"])

        #expect(service.convertCase("XMLHttpRequest", to: .snakeCase) == "xml_http_request")
        #expect(service.convertCase("XMLHttpRequest", to: .kebabCase) == "xml-http-request")
        #expect(service.convertCase("XMLHttpRequest", to: .camelCase) == "xmlHttpRequest")
        #expect(service.convertCase("getURLPath", to: .snakeCase) == "get_url_path")
        #expect(service.convertCase("getURLPath", to: .screamingSnakeCase) == "GET_URL_PATH")
        #expect(service.convertCase("getURLPath", to: .pascalCase) == "GetUrlPath")
    }

    @Test("Supports perLine toggle and convertAllCases returning all 12 styles")
    func convertCasePerLineAndConvertAllCases() {
        let multiline = "first_line\nsecond_line"

        #expect(service.convertCase(multiline, to: .camelCase, perLine: true) == "firstLine\nsecondLine")
        #expect(service.convertCase(multiline, to: .camelCase, perLine: false) == "firstLineSecondLine")

        let all = service.convertAllCases("hello_world")
        let allStyles: [TextCaseStyle] = all.map { $0.style }
        #expect(all.count == 12)
        #expect(allStyles == TextCaseStyle.allCases)
        #expect(all.first { $0.style == .kebabCase }?.value == "hello-world")
        #expect(all.first { $0.style == .titleCase }?.value == "Hello World")
    }

    @Test("Applies all 5 sorting line transforms including natural sort")
    func transformLinesSortingOperations() {
        #expect(service.transformLines("banana\napple\ncherry", operation: .sortAscending) == "apple\nbanana\ncherry")
        #expect(service.transformLines("banana\napple\ncherry", operation: .sortDescending) == "cherry\nbanana\napple")
        #expect(service.transformLines("b\nA\nc", operation: .sortCaseInsensitive) == "A\nb\nc")
        #expect(service.transformLines("item10\nitem2\nitem1\nitem20", operation: .sortNatural) == "item1\nitem2\nitem10\nitem20")
        #expect(service.transformLines("medium\na\nlongerword\nbb", operation: .sortByLength) == "a\nbb\nmedium\nlongerword")
    }

    @Test("Deduplicates lines while preserving first-seen order")
    func transformLinesDeduplicatePreservesOrder() {
        let input = "zeta\nalpha\nzeta\nbeta\nalpha\ngamma"
        #expect(service.transformLines(input, operation: .deduplicate) == "zeta\nalpha\nbeta\ngamma")
    }

    @Test("Removes empty lines, trims whitespace, and reverses line order")
    func transformLinesEmptyTrimAndReverse() {
        let withEmpties = "first\n\n   \nsecond\n\t\nthird"
        #expect(service.transformLines(withEmpties, operation: .removeEmptyLines) == "first\nsecond\nthird")

        let padded = "  alpha  \n\tbeta\t\n gamma"
        #expect(service.transformLines(padded, operation: .trimWhitespace) == "alpha\nbeta\ngamma")

        #expect(service.transformLines("one\ntwo\nthree", operation: .reverseLines) == "three\ntwo\none")
    }

    @Test("Adds and strips line numbers while preserving ISO dates and decimals")
    func transformLinesNumberAndStripLineNumbers() {
        let numbered = service.transformLines("Alpha\nBeta\nGamma", operation: .numberLines)
        #expect(numbered == "1. Alpha\n2. Beta\n3. Gamma")

        let mixed = "1. Alpha\n02) Beta\n3: Gamma\n4 | Delta\n5 - Epsilon\n6\tZeta\n2026-12-22\n3.14"
        let stripped = service.transformLines(mixed, operation: .stripLineNumbers)
        #expect(stripped == "Alpha\nBeta\nGamma\nDelta\nEpsilon\nZeta\n2026-12-22\n3.14")
    }

    @Test("Joins lines with custom separator and skipEmpty option")
    func joinLinesOptions() {
        let input = "alpha\n\n  \nbeta\ngamma"

        #expect(service.joinLines(input, separator: ", ", skipEmpty: true) == "alpha, beta, gamma")
        #expect(service.joinLines("a\n\nb", separator: "|", skipEmpty: false) == "a||b")
    }

    @Test("Splits text by delimiter with and without trimming")
    func splitTextWithAndWithoutTrimming() {
        let input = "one , two ,  three"

        #expect(service.splitText(input, by: ",", trimParts: true) == "one\ntwo\nthree")
        #expect(service.splitText(input, by: ",", trimParts: false) == "one \n two \n  three")
    }

    @Test("Analyzes empty and multi-line text with exact counts and reading time")
    func analyzeTextEmptyAndMultiLine() {
        let empty = service.analyzeText("")
        #expect(empty.characters == 0)
        #expect(empty.charactersWithoutSpaces == 0)
        #expect(empty.words == 0)
        #expect(empty.lines == 0)
        #expect(empty.nonEmptyLines == 0)
        #expect(empty.uniqueLines == 0)
        #expect(empty.utf8Bytes == 0)
        #expect(empty.utf16Units == 0)
        #expect(empty.estimatedReadingSeconds == 0)

        let text = "Hello world\n\nHello world\nSwift"
        let stats = service.analyzeText(text)
        #expect(stats.characters == 30)
        #expect(stats.charactersWithoutSpaces == 25)
        #expect(stats.words == 5)
        #expect(stats.lines == 4)
        #expect(stats.nonEmptyLines == 3)
        #expect(stats.uniqueLines == 3)
        #expect(stats.utf8Bytes == 30)
        #expect(stats.utf16Units == 30)
        #expect(stats.estimatedReadingSeconds >= 1)
    }

    @Test("Analyzes multi-byte Unicode, emoji, and Bengali text accurately")
    func analyzeTextMultiByteUnicodeEmojiAndBengali() {
        let bengaliAndEmoji = "বাংলা 🚀"
        let stats = service.analyzeText(bengaliAndEmoji)

        #expect(stats.characters == bengaliAndEmoji.count)
        #expect(stats.charactersWithoutSpaces == bengaliAndEmoji.count - 1)
        #expect(stats.words == 2)
        #expect(stats.lines == 1)
        #expect(stats.nonEmptyLines == 1)
        #expect(stats.uniqueLines == 1)
        #expect(stats.utf8Bytes == 20)
        #expect(stats.utf16Units == 8)
        #expect(stats.utf8Bytes > stats.characters)
        #expect(stats.utf16Units > stats.characters)
        #expect(stats.estimatedReadingSeconds == 1)

        let accentedAndEmoji = "caf\u{00E9} \u{1F680}"
        let accentedStats = service.analyzeText(accentedAndEmoji)
        #expect(accentedStats.characters == 6)
        #expect(accentedStats.charactersWithoutSpaces == 5)
        #expect(accentedStats.utf8Bytes == 10)
        #expect(accentedStats.utf16Units == 7)
    }
}
