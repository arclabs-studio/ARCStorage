import Foundation
import Testing
@testable import ARCStorage

/// The oracle is the Mach-O / CS_SuperBlob layout, rather than a value produced by the parser.
@Suite(.tags(.unit, .critical))
struct CloudKitEntitlementsRegressionTests {
    @Test("CodeDirectory before XML entitlements preserves both FavRes production containers")
    func signedSlotOrder_returnsBothProductionContainers() throws {
        // Given: the production app's two entitlement values, with CodeDirectory in slot zero.
        let image = try SignedMachOFixture.signedImage()
        let sut = makeSUT()

        // When
        let identifiers = sut.containerIdentifiers(inMachOImage: image)

        // Then
        #expect(identifiers == ["iCloud.com.arclabs.favres", "iCloud.com.arclabs.favres.photos"])
    }

    @Test("A fat image finds XML entitlements after an unsigned slice") func fatImage_skipsUnsignedSlice() throws {
        // Given
        let image = try SignedMachOFixture.fat(slices: [SignedMachOFixture.unsignedImage(),
                                                        SignedMachOFixture.signedImage()])
        let sut = makeSUT()

        // When
        let identifiers = sut.containerIdentifiers(inMachOImage: image)

        // Then
        #expect(identifiers == ["iCloud.com.arclabs.favres", "iCloud.com.arclabs.favres.photos"])
    }

    @Test("Malformed bounds cannot borrow otherwise valid entitlements from adjacent bytes",
          arguments: ["short-load-command",
                      "short-command-table",
                      "empty-signature-range",
                      "short-signature-range",
                      "short-superblob",
                      "zero-blob-count",
                      "oversized-index",
                      "payload-outside-superblob",
                      "payload-outside-signature",
                      "payload-outside-slice",
                      "slice-outside-image"])
    func malformedBounds_returnsNoContainers(condition: String) throws {
        // Given: a complete XML payload still exists in the file, outside a declared enclosing range.
        let image = try SignedMachOFixture.malformed(condition)
        let sut = makeSUT()

        // When
        let identifiers = sut.containerIdentifiers(inMachOImage: image)

        // Then
        #expect(identifiers.isEmpty)
    }

    @Test("Unsigned, DER-only and truncated images fall back without declaring containers",
          arguments: ["unsigned", "der-only", "truncated-header", "truncated-signature", "invalid-plist"])
    func unsupportedOrTruncated_returnsNoContainers(condition: String) throws {
        // Given
        let image = try SignedMachOFixture.unsupported(condition)
        let sut = makeSUT()

        // When
        let identifiers = sut.containerIdentifiers(inMachOImage: image)

        // Then
        #expect(identifiers.isEmpty)
    }

    private func makeSUT() -> CloudKitEntitlements.Type {
        CloudKitEntitlements.self
    }
}

extension Tag {
    @Tag static var unit: Self
    @Tag static var critical: Self
}
