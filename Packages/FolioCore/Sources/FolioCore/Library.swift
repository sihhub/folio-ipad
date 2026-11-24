import Foundation

// 명세 「서재와 책」. 책 하나가 작품(세계) 하나다. 형식은 앱 내부용이라 약속에 들지 않는다.

/// 책 표지 색. 빈티지 색 다섯 가지 — 화면이 이 위에 가죽·종이 질감과 금박을 얹는다.
public enum CoverColor: String, CaseIterable, Codable, Sendable {
  case rust, olive, cream, navy, ink

  public var label: String {
    switch self {
    case .rust: "녹슨 주황"
    case .olive: "올리브"
    case .cream: "크림"
    case .navy: "남색"
    case .ink: "먹색"
    }
  }
}

public struct Book: Codable, Equatable, Identifiable, Sendable {
  /// 앱 안에서 책을 가리키는 값. 제목을 바꿔도 그대로다.
  public var id: String
  public var title: String
  public var cover: CoverColor
  public var createdAt: Date
  /// 캐릭터 문서는 책과 상관없이 `Characters/<id>/`에 있고, 책은 id로 가리키기만 한다 —
  /// 그래야 책을 만들거나 옮겨도 그림 파일과 교환 폴더 경로가 바뀌지 않는다.
  public var characterIDs: [String]
  /// 세계관 스케치(`Worlds/<id>/`).
  public var worldIDs: [String]
  /// 장면 스케치(`Stories/<id>/`). 캐릭터와 떨어져 있어 캐릭터를 지우거나 이름을 바꿔도 그대로다.
  public var storyIDs: [String]
  /// 물건 설정(옛 메카·소품 설정, `Designs/<id>/`). 분류와 놓이는 곳은 문서(`DesignDocument`)가 안다.
  public var designIDs: [String] = []
  /// 모작 문서(`Studies/<id>/`). 어느 탭에 놓이는지는 문서(`StudyDocument.kind`)가 안다.
  public var studyIDs: [String] = []

  public init(
    id: String = Book.makeID(), title: String, cover: CoverColor, createdAt: Date,
    characterIDs: [String] = [], worldIDs: [String] = [], storyIDs: [String] = []
  ) {
    self.id = id
    self.title = title
    self.cover = cover
    self.createdAt = createdAt
    self.characterIDs = characterIDs
    self.worldIDs = worldIDs
    self.storyIDs = storyIDs
  }

  private enum CodingKeys: String, CodingKey {
    case id, title, cover, createdAt, characterIDs, worldIDs, storyIDs
    case designIDs, studyIDs
  }

  /// 나중에 들어온 목록이 빠진 파일도 읽는다 — 서재를 못 읽으면 책 구성을 통째로 잃는다.
  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    title = try c.decode(String.self, forKey: .title)
    cover = (try? c.decode(CoverColor.self, forKey: .cover)) ?? .rust
    createdAt =
      try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    characterIDs = try c.decodeIfPresent([String].self, forKey: .characterIDs) ?? []
    worldIDs = try c.decodeIfPresent([String].self, forKey: .worldIDs) ?? []
    storyIDs = try c.decodeIfPresent([String].self, forKey: .storyIDs) ?? []
    designIDs = try c.decodeIfPresent([String].self, forKey: .designIDs) ?? []
    studyIDs = try c.decodeIfPresent([String].self, forKey: .studyIDs) ?? []
  }

  public static func makeID() -> String { UUID().uuidString.lowercased() }
}

/// 서재: 책 목록. 놓인 순서대로 보인다.
public struct Library: Codable, Equatable, Sendable {
  public static let fileName = "library.json"
  public static let firstBookTitle = "첫 번째 책"
  public static let version = 1

  public var version: Int
  public var books: [Book]

  public init(books: [Book] = []) {
    self.version = Self.version
    self.books = books
  }

  /// 서재가 없을 때(처음 실행, 또는 읽지 못한 서재를 치워 둔 뒤): 이미 있는 캐릭터·미술·장면 스케치와 물건 설정·모작 문서를
  /// 「첫 번째 책」 하나에 담는다. 담을 것이 없으면 빈 서재다.
  public static func firstLaunch(
    characterIDs: [String], worldIDs: [String] = [], storyIDs: [String] = [],
    designIDs: [String] = [], studyIDs: [String] = [], now: Date
  ) -> Library {
    guard
      !characterIDs.isEmpty || !worldIDs.isEmpty || !storyIDs.isEmpty || !designIDs.isEmpty
        || !studyIDs.isEmpty
    else {
      return Library()
    }
    var first = Book(
      title: firstBookTitle, cover: .rust, createdAt: now, characterIDs: characterIDs,
      worldIDs: worldIDs, storyIDs: storyIDs)
    first.designIDs = designIDs
    first.studyIDs = studyIDs
    return Library(books: [first])
  }

  public func book(_ id: String) -> Book? { books.first { $0.id == id } }

  public func book(containingCharacter id: String) -> Book? {
    books.first { $0.characterIDs.contains(id) }
  }

  public func book(containingWorld id: String) -> Book? {
    books.first { $0.worldIDs.contains(id) }
  }

  public func book(containingStory id: String) -> Book? {
    books.first { $0.storyIDs.contains(id) }
  }

  public func book(containingDesign id: String) -> Book? {
    books.first { $0.designIDs.contains(id) }
  }

  public func book(containingStudy id: String) -> Book? {
    books.first { $0.studyIDs.contains(id) }
  }

  /// 앞뒤 공백을 뺀 제목. 비면 nil.
  public static func cleanedTitle(_ title: String) -> String? {
    let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
    return trimmed.isEmpty ? nil : trimmed
  }

  @discardableResult
  public mutating func addBook(title: String, cover: CoverColor, now: Date) -> Book? {
    guard let title = Self.cleanedTitle(title) else { return nil }
    let book = Book(title: title, cover: cover, createdAt: now)
    books.append(book)
    return book
  }

  @discardableResult
  public mutating func renameBook(_ id: String, to title: String) -> Bool {
    guard let title = Self.cleanedTitle(title), let i = index(id) else { return false }
    books[i].title = title
    return true
  }

  @discardableResult
  public mutating func setCover(_ id: String, to cover: CoverColor) -> Bool {
    guard let i = index(id) else { return false }
    books[i].cover = cover
    return true
  }

  @discardableResult
  public mutating func removeBook(_ id: String) -> Book? {
    guard let i = index(id) else { return nil }
    return books.remove(at: i)
  }

  /// 캐릭터 id는 앱 전체에서 하나라, 이미 다른 책에 있으면 넣지 않는다.
  @discardableResult
  public mutating func addCharacter(_ characterID: String, to bookID: String) -> Bool {
    guard book(containingCharacter: characterID) == nil, let i = index(bookID) else { return false }
    books[i].characterIDs.append(characterID)
    return true
  }

  public mutating func removeCharacter(_ characterID: String) {
    for i in books.indices { books[i].characterIDs.removeAll { $0 == characterID } }
  }

  /// 책 안의 자리는 그대로 두고 id만 바꾼다.
  public mutating func renameCharacter(_ old: String, to new: String) {
    for i in books.indices {
      books[i].characterIDs = books[i].characterIDs.map { $0 == old ? new : $0 }
    }
  }

  @discardableResult
  public mutating func addWorld(_ worldID: String, to bookID: String) -> Bool {
    guard book(containingWorld: worldID) == nil, let i = index(bookID) else { return false }
    books[i].worldIDs.append(worldID)
    return true
  }

  public mutating func removeWorld(_ worldID: String) {
    for i in books.indices { books[i].worldIDs.removeAll { $0 == worldID } }
  }

  /// 이미 어느 책에 있으면 넣지 않는다 — 옛 장면을 옮기다 멈춘 뒤 다시 옮길 때 목록에 두 번 들어가지 않게.
  @discardableResult
  public mutating func addStory(_ storyID: String, to bookID: String) -> Bool {
    guard book(containingStory: storyID) == nil, let i = index(bookID) else { return false }
    books[i].storyIDs.append(storyID)
    return true
  }

  public mutating func removeStory(_ storyID: String) {
    for i in books.indices { books[i].storyIDs.removeAll { $0 == storyID } }
  }

  @discardableResult
  public mutating func addDesign(_ designID: String, to bookID: String) -> Bool {
    guard book(containingDesign: designID) == nil, let i = index(bookID) else { return false }
    books[i].designIDs.append(designID)
    return true
  }

  public mutating func removeDesign(_ designID: String) {
    for i in books.indices { books[i].designIDs.removeAll { $0 == designID } }
  }

  @discardableResult
  public mutating func addStudy(_ studyID: String, to bookID: String) -> Bool {
    guard book(containingStudy: studyID) == nil, let i = index(bookID) else { return false }
    books[i].studyIDs.append(studyID)
    return true
  }

  public mutating func removeStudy(_ studyID: String) {
    for i in books.indices { books[i].studyIDs.removeAll { $0 == studyID } }
  }

  private func index(_ id: String) -> Int? { books.firstIndex { $0.id == id } }
}
