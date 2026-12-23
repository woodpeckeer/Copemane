import Foundation
import GRDB
import ImageIO
import Testing
@testable import HikidashiCore

@Suite struct ImageHistoryTests {
  let store: Store
  let recorder: HistoryRecorder

  init() throws {
    store = try Store.inMemory()
    recorder = HistoryRecorder(store: store)
  }

  private func time(_ seconds: Double) -> Date { Date(timeIntervalSince1970: seconds) }

  @discardableResult
  private func record(_ image: ImageContent, at seconds: Double = 0, rules: RecordingRules = .init()) throws -> RecordResult {
    try recorder.record(image, types: [], sourceBundleID: nil, rules: rules, now: time(seconds))
  }

  private var historySizes: [Int?] {
    get throws { try store.rows(in: .history, query: "").map { $0.image?.width } }
  }

  // MARK: - 読み込み

  @Test func pngIsKeptAsIs() throws {
    let png = TestImage.data(width: 30, height: 20)
    let image = try #require(ImageContent(png))
    #expect(image.png == png)
    #expect(image.width == 30)
    #expect(image.height == 20)
  }

  @Test func tiffIsConvertedToPNG() throws {
    let image = try #require(ImageContent(TestImage.data(width: 30, height: 20, type: "public.tiff", dpi: 144)))
    #expect(image.png.starts(with: [0x89, 0x50, 0x4E, 0x47]))
    #expect(image.width == 30)
    // 貼ったときの大きさが変わらないよう、解像度も残す。
    let source = try #require(CGImageSourceCreateWithData(image.png as CFData, nil))
    let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
    #expect((properties?[kCGImagePropertyDPIWidth] as? Double)?.rounded() == 144)
  }

  @Test func rotatedImageHasTheVisibleSize() throws {
    let image = try #require(ImageContent(TestImage.data(width: 300, height: 100, type: "public.tiff", orientation: 6)))
    let small = try #require(ImageContent(image.thumbnail))
    #expect(image.width == 100)
    #expect(image.height == 300)
    #expect(small.width < small.height)
  }

  @Test func thumbnailIsSmallerThanTheImage() throws {
    let image = try #require(ImageContent(TestImage.data(width: 1000, height: 500)))
    let small = try #require(ImageContent(image.thumbnail))
    #expect(small.width == ImageContent.thumbnailLength)
    #expect(small.height == ImageContent.thumbnailLength / 2)
  }

  @Test(arguments: [Data(), Data("画像ではない".utf8), TestImage.data(width: 30, height: 20).prefix(20)])
  func brokenDataIsNotAnImage(_ data: Data) { #expect(ImageContent(data) == nil) }

  @Test func tooLargeImageIsRejected() {
    let png = TestImage.data(width: 30, height: 20)
    #expect(ImageContent(png, maxByteCount: png.count) != nil)
    #expect(ImageContent(png, maxByteCount: png.count - 1) == nil)
    #expect(ImageContent.maxByteCount == 10_000_000)
  }

  // MARK: - 記録

  @Test func imageIsRecorded() throws {
    let image = TestImage.content(width: 30)
    #expect(try record(image) != .skipped)
    let row = try #require(try store.rows(in: .history, query: "").first)
    #expect(row.image == ItemImage(width: 30, height: 20, byteCount: image.png.count))
    #expect(row.name.isEmpty)
    #expect(try store.imageData(row.id) == image.png)
    #expect(try store.thumbnail(row.id) == image.thumbnail)
  }

  @Test func sameImageMovesToTop() throws {
    try record(TestImage.content(width: 30), at: 1)
    try record(TestImage.content(width: 40), at: 2)
    try record(TestImage.content(width: 30), at: 3)
    #expect(try historySizes == [30, 40])
  }

  @Test func differentImagesOfTheSameSizeAreBothKept() throws {
    try record(TestImage.content(width: 30, red: 0.8), at: 1)
    try record(TestImage.content(width: 30, red: 0.4), at: 2)
    #expect(try historySizes == [30, 30])
  }

  @Test func registeredImageIsNotRecordedAgain() throws {
    let image = TestImage.content(width: 30)
    try store.addImage(image, name: "図", to: ItemGroup.ungroupedID)
    #expect(try record(image) == .skipped)
  }

  @Test func pausedRecordingSkipsImages() throws {
    #expect(try record(TestImage.content(width: 30), rules: .init(isPaused: true)) == .skipped)
  }

  @Test func oldImagesAreRemovedOverTheTotal() throws {
    let images = [30, 40, 50].map { TestImage.content(width: $0) }
    let registered = TestImage.content(width: 60)
    try store.addImage(registered, name: "図", to: ItemGroup.ungroupedID)
    _ = try recorder.record(CopiedText(text: "文字", types: [], sourceBundleID: nil), rules: .init(), now: time(0))
    let limit = images[1].png.count + images[2].png.count
    for (index, image) in images.enumerated() { try record(image, at: Double(index + 1), rules: .init(imageBytes: limit)) }
    #expect(try historySizes == [50, 40, nil])
    #expect(try store.rows(in: .all, query: "").count == 1)
    try recorder.trimImages(to: limit - 1)
    #expect(try historySizes == [50, nil])
  }

  @Test func countLimitAlsoRemovesTheImageData() throws {
    try record(TestImage.content(width: 30), at: 1, rules: .init(limit: 1))
    try record(TestImage.content(width: 40), at: 2, rules: .init(limit: 1))
    #expect(try historySizes == [40])
    #expect(try store.queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM itemImage") } == 1)
  }

  // MARK: - 登録と名前

  @Test func registeringNamesTheImageByItsSize() throws {
    try record(TestImage.content(width: 30))
    let id = try #require(try store.rows(in: .history, query: "").first?.id)
    let before = try store.move([id], to: ItemGroup.ungroupedID, now: time(1))
    #expect(try store.item(id)?.name == "30 × 20")
    let registered = try store.move([id], to: ItemGroup.unregisteredID, now: time(2))
    #expect(try store.item(id)?.name == "")
    try store.restore(registered)
    #expect(try store.item(id)?.name == "30 × 20")
    try store.restore(before)
    #expect(try store.item(id)?.name == "")
    #expect(try store.imageData(id) != nil)
  }

  @Test func renamingKeepsTheImage() throws {
    let image = TestImage.content(width: 30)
    let id = try store.addImage(image, name: "図", to: ItemGroup.ungroupedID).id
    try store.updateItem(id, name: "構成図", body: "")
    #expect(try store.item(id)?.name == "構成図")
    try store.updateItem(id, name: " ", body: "")
    #expect(try store.item(id)?.name == "30 × 20")
    #expect(try store.imageData(id) == image.png)
  }

  @Test(arguments: ["構成", "画像", "IMAGE", "30x20", "30 × 20"])
  func imageIsFound(by query: String) throws {
    try store.addImage(TestImage.content(width: 30), name: "構成図", to: ItemGroup.ungroupedID)
    try store.addItem(name: "別", body: "文字", to: ItemGroup.ungroupedID)
    #expect(try store.rows(in: .all, query: query).map(\.name) == ["構成図"])
  }

  @Test(arguments: [("a", 1), ("30", 1), ("99", 0)])
  func shortQueriesAlsoMatchTheSize(query: String, count: Int) throws {
    try store.addImage(TestImage.content(width: 30), name: "図", to: ItemGroup.ungroupedID)
    #expect(try store.rows(in: .all, query: query).count == count)
  }

  @Test func removingTheLatestDeletesTheImage() throws {
    try record(TestImage.content(width: 30), at: 1)
    try record(TestImage.content(width: 40), at: 2)
    #expect(try recorder.removeLatest() != nil)
    #expect(try historySizes == [30])
    #expect(try store.queue.read { try Int.fetchOne($0, sql: "SELECT COUNT(*) FROM itemImage") } == 1)
  }

  @Test func deletedImageDoesNotStayInTheFile() throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: folder) }
    let store = try Store(path: folder.appending(path: "data.sqlite").path)
    let image = ImageContent(png: Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31 >> 3) }), thumbnail: Data(), width: 30, height: 20)
    let part = image.png.subdata(in: 100_000..<100_040)
    func remains() throws -> Bool {
      try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).contains { try Data(contentsOf: $0).range(of: part) != nil }
    }
    let id = try store.addImage(image, name: "図", to: ItemGroup.ungroupedID).id
    #expect(try remains())
    try store.delete([id])
    #expect(try !remains())
  }

  @Test func imagesAreSortedByNameWithText() throws {
    try store.addItem(name: "C", body: "文字", to: ItemGroup.ungroupedID)
    try store.addImage(TestImage.content(width: 30), name: "B", to: ItemGroup.ungroupedID)
    try store.addItem(name: "A", body: "文字", to: ItemGroup.ungroupedID)
    try store.setSortMode(.name, for: .group(ItemGroup.ungroupedID))
    #expect(try store.rows(in: .group(ItemGroup.ungroupedID), query: "").map(\.name) == ["A", "B", "C"])
  }

  // MARK: - 取り消し

  @Test func deletedImageIsRestoredWithItsData() throws {
    let image = TestImage.content(width: 30)
    let id = try store.addImage(image, name: "図", to: ItemGroup.ungroupedID).id
    let deleted = try store.delete([id])
    #expect(try store.imageData(id) == nil)
    try store.restore(deleted)
    #expect(try store.imageData(id) == image.png)
    #expect(try store.thumbnail(id) == image.thumbnail)
  }

  @Test func imageWithoutItsDataIsNotRestoredAsText() throws {
    let id = try store.addImage(TestImage.content(width: 30), name: "図", to: ItemGroup.ungroupedID).id
    let withoutData = try #require(try store.item(id))
    try store.delete([id])
    #expect(throws: StoreError.missingImage) { try self.store.restore([withoutData]) }
    #expect(try store.item(id) == nil)
  }

  @Test func imageTrimmedAfterUnregisteringIsRestored() throws {
    let image = TestImage.content(width: 30)
    let id = try store.addImage(image, name: "図", to: ItemGroup.ungroupedID).id
    let before = try store.move([id], to: ItemGroup.unregisteredID, now: time(1))
    try recorder.trimImages(to: 0)
    try store.restore(before)
    #expect(try store.item(id)?.groupID == ItemGroup.ungroupedID)
    #expect(try store.imageData(id) == image.png)
  }

  // MARK: - 前の版のデータ

  @Test func dataFromBeforeImagesIsKept() throws {
    let queue = try DatabaseQueue()
    try Store.migrator.migrate(queue, upTo: "最初の形")
    try queue.write {
      try $0.execute(sql: """
        INSERT INTO item (groupID, name, position, useCount, copiedAt, lineCount, bodyHash, preview, searchText, body)
        VALUES (1, '', 0, 0, 0, 1, x'00', '前の中身', '前の中身', '前の中身')
        """)
    }
    let old = try Store(queue: queue)
    let row = try #require(try old.rows(in: .all, query: "").first)
    #expect(row.name == "前の中身")
    #expect(row.image == nil)
  }

  @Test func dataFromTheVersionJustBeforeImagesIsKept() throws {
    let queue = try DatabaseQueue()
    try Store.migrator.migrate(queue, upTo: "名前の無い項目に名前を付ける")
    try queue.write { db in
      try db.execute(sql: "INSERT INTO itemGroup (id, name, icon, position) VALUES (10, '仕事', 'tray', 0)")
      for (group, name, position) in [(10, "二", 1), (10, "一", 0), (1, "分類なし", 0), (ItemGroup.unregisteredID, "", 0)] {
        try db.execute(
          sql: """
            INSERT INTO item (groupID, name, position, useCount, copiedAt, lineCount, bodyHash, preview, searchText, body)
            VALUES (?, ?, ?, 3, 0, 1, ?, ?, ?, ?)
            """,
          arguments: [group, name, position, Data("\(group)\(position)".utf8), name + "の値", name + "の値", name + "の値"])
      }
    }
    let new = try Store(queue: queue)
    #expect(try new.groups().map(\.name) == ["仕事"])
    #expect(try new.rows(in: .group(10), query: "").map(\.name) == ["一", "二"])
    #expect(try new.rows(in: .group(ItemGroup.ungroupedID), query: "").map(\.preview) == ["分類なしの値"])
    #expect(try new.rows(in: .history, query: "").map(\.preview) == ["の値"])
    #expect(try new.rows(in: .all, query: "").allSatisfy { $0.useCount == 3 && $0.image == nil })
  }
}
