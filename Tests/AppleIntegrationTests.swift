#if os(iOS)
import SwiftData
import XCTest
@testable import PrePro

final class AppleIntegrationTests: XCTestCase {
    @MainActor func testJournalCommitAndRollback() throws {
        let schema = Schema(versionedSchema:DataV1.self)
        let config = ModelConfiguration(schema:schema,isStoredInMemoryOnly:true,cloudKitDatabase:.none)
        let container = try ModelContainer(for:schema,migrationPlan:Migrations.self,configurations:[config])
        let context = ModelContext(container)
        context.autosaveEnabled = false
        var db = Library()
        let row = Record(.task,"Review")
        try db.save(row)
        let stored = DataV1.Journal(data:try JSONEncoder().encode(db))
        context.insert(stored)
        try context.save()
        stored.data = Data()
        XCTAssertThrowsError(try Library.decode(stored.data))
        context.rollback()
        let other = ModelContext(container)
        let loaded = try XCTUnwrap(other.fetch(FetchDescriptor<DataV1.Journal>()).first)
        XCTAssertEqual(try Library.decode(loaded.data),db)
    }
    func testWidgetPrivacyAndFiltering() throws {
        var db = Library()
        var item = Record(.task,"Work")
        item.body = "Sensitive body"; item.notes = "Private note"; item.tags = "private"
        try db.save(item)
        try db.save(Record(.story,"Draft"))
        try db.save(Record(.note,"Note"))
        XCTAssertEqual(Snapshot.prepare(db,hidden:true).records.count,0)
        let shared = Snapshot.prepare(db,hidden:false)
        XCTAssertEqual(shared.records.count,2)
        XCTAssertTrue(shared.records.allSatisfy { $0.notes.isEmpty && $0.body.isEmpty && $0.tags.isEmpty })
        db.trash(item.id)
        XCTAssertFalse(Snapshot.prepare(db,hidden:false).records.contains { $0.id == item.id })
        XCTAssertEqual(Tile.allCases.count,15)
    }
    @MainActor func testWebInput() {
        XCTAssertNil(WebSession.url("http://example.com"))
        XCTAssertNil(WebSession.url("javascript:alert(1)"))
        XCTAssertEqual(WebSession.url("example.org")?.scheme,"https")
        XCTAssertEqual(WebSession.url("simple query")?.host,"duckduckgo.com")
    }
    func testSealedBackupRoundTrip() async throws {
        var db = Library()
        try db.save(Record(.note,"Keep private"))
        let key = "only-for-unit-testing"
        let data = try await Backup.export(db,passphrase:key)
        let restored = try await Backup.inspect(data,passphrase:key)
        XCTAssertEqual(db,restored)
        do { _ = try await Backup.inspect(data,passphrase:"wrong"); XCTFail() } catch {}
        let plain = try await Backup.export(db,passphrase:nil)
        let unwrapped = try await Backup.inspect(plain,passphrase:nil)
        XCTAssertEqual(unwrapped,db)
    }
    @MainActor func testLocalCredentialDerivation() async throws {
        let salt = Data(repeating:42,count:32)
        let a = try await Credential.derive("test-123456",salt:salt)
        let b = try await Credential.derive("test-123456",salt:salt)
        XCTAssertEqual(a,b)
        XCTAssertEqual(a.count,32)
    }
}
#endif
