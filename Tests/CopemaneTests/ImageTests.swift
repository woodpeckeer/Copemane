import AppKit
@testable import CopemaneCore
import Testing
@testable import Copemane

@MainActor
@Suite struct ImageTests {
  let pasteboard = NSPasteboard.withUniqueName()
  let store: Store
  let model: MainModel
  let panel: PanelController
  let monitor: ClipboardMonitor
  var controller: MainViewController { panel.controller }

  init() throws {
    store = try Store.inMemory()
    model = MainModel(store: store, writer: ClipboardWriter(), pasteboard: pasteboard)
    panel = PanelController(model: model, defaults: MemoryDefaults())
    monitor = ClipboardMonitor(pasteboard: pasteboard, recorder: HistoryRecorder(store: store), rules: { .init() }, frontmostApp: { nil })
  }

  private func image(width: Int = 30, height: Int = 20, _ type: NSBitmapImageRep.FileType = .png) -> Data {
    let bitmap = NSBitmapImageRep(
      bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
      colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.setColor(.red, atX: 1, y: 1)
    return bitmap.representation(using: type, properties: [:])!
  }
  private func copy(_ contents: [NSPasteboard.PasteboardType: Data]) {
    let item = NSPasteboardItem()
    for (type, data) in contents { item.setData(data, forType: type) }
    pasteboard.clearContents()
    pasteboard.writeObjects([item])
    monitor.check()
  }
  private var history: [ItemRow] { get throws { try store.rows(in: .history, query: "") } }

  @discardableResult
  private func register(width: Int = 30, name: String = "図") throws -> Int64 {
    let id = try store.addImage(#require(ImageContent(image(width: width))), name: name, to: ItemGroup.ungroupedID).id
    model.resetForOpening()
    return id
  }

  // MARK: - 検知

  @Test(arguments: [[NSPasteboard.PasteboardType.png], [.tiff], [.png, .tiff]])
  func copiedImageIsRecorded(as types: [NSPasteboard.PasteboardType]) throws {
    copy(Dictionary(uniqueKeysWithValues: types.map { ($0, image($0 == .png ? .png : .tiff)) }))
    #expect(try history.map { $0.image?.width } == [30])
  }

  @Test func textWinsOverTheImage() throws {
    copy([.png: image(), .string: Data("表の文字".utf8)])
    #expect(try history.map(\.preview) == ["表の文字"])
  }

  @Test func imageWithBlankTextIsRecorded() throws {
    copy([.png: image(), .string: Data(" \n".utf8)])
    #expect(try history.map { $0.image?.width } == [30])
  }

  @Test func iconOfACopiedFileIsNotRecorded() throws {
    copy([.png: image(), .fileURL: Data("file:///tmp/a.png".utf8)])
    #expect(try history.isEmpty)
  }

  @Test func concealedImageIsNotRecorded() throws {
    copy([.png: image(), .init("org.nspasteboard.ConcealedType"): Data()])
    #expect(try history.isEmpty)
  }

  @Test(arguments: [RecordingRules(ignoredApps: ["com.example.secret"]), .init(recordsUniversalClipboard: false), .init(isPaused: true)])
  func excludedImageIsNotRecorded(_ rules: RecordingRules) throws {
    let monitor = ClipboardMonitor(
      pasteboard: pasteboard, recorder: HistoryRecorder(store: store), rules: { rules }, frontmostApp: { "com.example.secret" })
    pasteboard.clearContents()
    let item = NSPasteboardItem(), provider = ImageReadCounter(image: image())
    item.setDataProvider(provider, forTypes: [.png])
    item.setData(Data(), forType: .init("com.apple.is-remote-clipboard"))
    pasteboard.writeObjects([item])
    monitor.check()
    #expect(provider.reads == 0)
    #expect(try history.isEmpty)
    #expect(pasteboard.data(forType: .png) != nil)
    #expect(provider.reads == 1)
  }

  @Test func brokenImageIsNotRecorded() throws {
    copy([.png: Data("画像ではない".utf8)])
    #expect(try history.isEmpty)
  }

  @Test(arguments: [("public.jpeg", NSBitmapImageRep.FileType.jpeg), ("com.compuserve.gif", .gif)])
  func otherImageFormatsAreRecordedAsPNG(type: String, format: NSBitmapImageRep.FileType) throws {
    copy([.init(type): image(width: 30, format)])
    let id = try #require(try history.first).id
    #expect(try history.first?.image?.width == 30)
    #expect(try store.imageData(id)?.starts(with: [0x89, 0x50, 0x4E, 0x47]) == true)
  }

  // MARK: - コピー

  @Test(arguments: [Command.use, .useNth(1), .copyKeepingOpen])
  func everyCopyCommandWritesTheImage(_ command: Command) throws {
    let id = try register()
    model.perform(command)
    #expect(try pasteboard.data(forType: .png) == store.imageData(id))
    #expect(pasteboard.data(forType: .tiff) != nil)
    #expect(pasteboard.string(forType: .string) == nil)
    monitor.check()
    #expect(try history.isEmpty)
    #expect(try store.item(id)?.useCount == 1)
  }

  @Test func imagesAreCopiedOneByOne() throws {
    try register()
    try store.addItem(name: "文", body: "文字", to: ItemGroup.ungroupedID)
    model.reload()
    let before = pasteboard.changeCount
    model.perform(.selectAll)
    model.perform(.use)
    #expect(pasteboard.changeCount == before)
    #expect(model.status == .init(text: L10n.text("status.imagesOneByOne"), isError: true))
  }

  // MARK: - 登録の解除

  @Test func imagesOverTheHistoryTotalStayRegistered() throws {
    let ids = try [30, 40].map { try register(width: $0) }
    let sizes = try ids.map { try #require(try store.imageData($0)).count }
    model.historyImageBytes = { sizes.reduce(0, +) - 1 }
    model.select(scope: .all); model.perform(.selectAll)
    model.moveSelection(to: ItemGroup.unregisteredID)
    #expect(model.rows.count == 2)
    #expect(model.status?.isError == true)
    model.historyImageBytes = { sizes.reduce(0, +) }
    model.moveSelection(to: ItemGroup.unregisteredID)
    #expect(try store.rows(in: .history, query: "").count == 2)
  }

  // MARK: - 編集

  @Test func onlyTheNameIsEdited() throws {
    let id = try register()
    model.perform(.editBody)
    #expect(model.editing == .item(id, .name))
    model.perform(.switchEditField)
    #expect(model.editing == .item(id, .name))
    controller.items.editor.nameField.stringValue = "構成図"
    model.perform(.commitEdit)
    #expect(try store.item(id)?.name == "構成図")
    #expect(try store.imageData(id) != nil)
    #expect(!model.actionEntries().contains { $0.title == L10n.text("action.editBody") })
  }

  @Test func leavingTheEditSavesTheName() throws {
    let id = try register()
    model.perform(.editName)
    controller.items.editor.nameField.stringValue = "構成図"
    model.select(scope: .history)
    #expect(try store.item(id)?.name == "構成図")
  }

  @Test func textCanBeEditedAfterAnImage() throws {
    let id = try register()
    let text = try store.addItem(name: "文", body: "文字", to: ItemGroup.ungroupedID).id
    model.reload()
    func editorHeight(_ id: Int64) throws -> CGFloat {
      model.select(rowID: id)
      model.perform(.editName)
      controller.view.layoutSubtreeIfNeeded()
      return controller.items.table.rect(ofRow: try #require(controller.items.tableRow(for: id))).height
    }
    let before = try editorHeight(text)
    model.perform(.cancelEdit)
    _ = try editorHeight(id)
    #expect(controller.items.editor.bodyView.isHiddenOrHasHiddenAncestor)
    model.perform(.cancelEdit)
    #expect(try editorHeight(text) == before)
    #expect(!controller.items.editor.bodyView.isHiddenOrHasHiddenAncestor)
    #expect(controller.items.editor.bodyView.string == "文字")
  }

  @Test func doubleClickingTheImageDoesNotEditTheValue() throws {
    try register()
    controller.view.layoutSubtreeIfNeeded()
    let table = controller.items.table
    let row = try #require(controller.items.tableRow(for: model.rows[0].id))
    let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true) as? ItemCell)
    cell.layoutSubtreeIfNeeded()
    for x in stride(from: CGFloat(5), to: cell.bounds.width, by: 20) {
      controller.items.handleClick(row: row, at: table.convert(NSPoint(x: x, y: cell.bounds.midY), from: cell))
      controller.items.handleDoubleClick()
      #expect(model.editing == nil || model.editing == .item(model.rows[0].id, .name))
      model.perform(.cancelEdit)
    }
  }

  // MARK: - 取り消し

  @Test func oldImageDeletionsAreForgottenOverTheLimit() throws {
    let ids = try [30, 40, 50].map { try register(width: $0) }
    let size = try #require(try store.imageData(ids[2])).count
    model.undoImageBytes = size * 2 + size / 2
    for id in ids {
      model.select(rowID: id)
      model.perform(.deleteSelection)
    }
    for _ in 0..<3 { model.perform(.undo) }
    #expect(try ids.map { try store.imageData($0) != nil } == [false, true, true])
  }

  @Test func theLastDeletionCanAlwaysBeUndone() throws {
    let id = try register()
    model.undoImageBytes = 1
    model.perform(.deleteSelection)
    model.perform(.undo)
    #expect(try store.imageData(id) != nil)
  }

  // MARK: - 表示

  @Test func imageRowIsTallAndReusedCellsAreCleared() throws {
    try register()
    try store.addItem(name: "文", body: "文字", to: ItemGroup.ungroupedID)
    model.reload()
    let table = controller.items.table
    controller.view.layoutSubtreeIfNeeded()
    let row = try #require(controller.items.tableRow(for: model.rows[0].id))
    #expect(table.rect(ofRow: row).height == 48)
    #expect(table.rect(ofRow: row + 1).height == 30)
    let cell = try #require(table.view(atColumn: 0, row: row, makeIfNecessary: true) as? ItemCell)
    #expect(cell.thumbnail != nil)
    cell.show(model.rows[1], thumbnail: nil, spokenLabel: "")
    #expect(cell.thumbnail == nil)
  }

  @Test func spokenLabelTellsTheSize() throws {
    try register()
    #expect(model.spokenLabel(for: model.rows[0]).hasPrefix("図, " + L10n.text("item.image.spoken", 30, 20)))
    try register(width: 40, name: "")
    #expect(!model.spokenLabel(for: model.rows[1]).contains("×"))
  }
}

/// アプリが画像のデータを読んだ回数を数える。
private final class ImageReadCounter: NSObject, NSPasteboardItemDataProvider {
  nonisolated(unsafe) var reads = 0
  private let image: Data
  init(image: Data) { self.image = image }

  func pasteboard(_ pasteboard: NSPasteboard?, item: NSPasteboardItem, provideDataForType type: NSPasteboard.PasteboardType) {
    reads += 1
    item.setData(image, forType: type)
  }
}
