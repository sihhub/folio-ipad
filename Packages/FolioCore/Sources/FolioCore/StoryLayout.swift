import CoreGraphics
import Foundation

// 명세 7단계 「보기」 — 마인드맵과 스토리 흐름의 자리 계산. 좌표는 화면 점(pt) 단위이고, 원점은 마인드맵의 작품 제목 / 흐름의 첫 카드다.

/// 마인드맵: 가운데 작품 제목, 좌우로 장, 장 바깥쪽에 그 장의 에피소드가 세로로 쌓인다. 글자가 늘 가로로 읽히게 둥글게 돌리지 않는다.
public struct StoryMindMap: Equatable, Sendable {
  public enum Side: Equatable, Sendable { case left, right }

  public struct Metrics: Equatable, Sendable {
    /// 에피소드 한 줄의 높이.
    public var rowHeight: CGFloat = 46
    /// 장과 장 사이.
    public var chapterGap: CGFloat = 26
    /// 가운데에서 장 점까지.
    public var chapterX: CGFloat = 236
    /// 가운데에서 에피소드 점까지.
    public var episodeX: CGFloat = 372
    /// 가운데 제목·장 이름·에피소드 이름이 차지하는 폭(자리 계산과 화면이 같이 쓴다).
    public var rootWidth: CGFloat = 220
    public var chapterWidth: CGFloat = 200
    public var episodeWidth: CGFloat = 280
    public init() {}
  }

  public struct ChapterNode: Equatable, Sendable {
    public var chapterID: Int
    public var side: Side
    public var point: CGPoint
  }

  public struct EpisodeNode: Equatable, Sendable {
    public var episodeID: Int
    public var chapterID: Int
    public var side: Side
    public var point: CGPoint
  }

  public var metrics: Metrics
  /// 장이 「장 없음」 하나뿐이면 장을 건너뛰고 에피소드를 가운데에 바로 잇는다.
  public var showsChapters: Bool
  public var chapters: [ChapterNode]
  public var episodes: [EpisodeNode]
  /// 글자 자리까지 담은 테두리.
  public var bounds: CGRect

  public init(_ outline: StoryOutline, metrics: Metrics = Metrics()) {
    self.metrics = metrics
    showsChapters = !(outline.chapters.count == 1 && outline.chapters[0].isUntitled)

    // 묶음: 장마다 하나, 또는 (장을 건너뛰면) 에피소드마다 하나.
    struct Group {
      var chapterID: Int
      var episodeIDs: [Int]
      var weight: Int { max(1, episodeIDs.count) }
    }
    let groups: [Group] =
      showsChapters
      ? outline.chapters.map { Group(chapterID: $0.id, episodeIDs: $0.episodeIDs) }
      : outline.episodes.map { Group(chapterID: $0.chapterID, episodeIDs: [$0.id]) }

    // 앞 묶음부터 오른쪽에 두다가 무게가 반을 넘으면 왼쪽에. 위에서 아래로 읽는 순서는 양쪽 모두 문서 순서다.
    let total = groups.reduce(0) { $0 + $1.weight }
    var right: [Group] = []
    var left: [Group] = []
    var rightWeight = 0
    for group in groups {
      if right.isEmpty
        || (left.isEmpty && Double(rightWeight) + Double(group.weight) / 2 <= Double(total) / 2)
      {
        right.append(group)
        rightWeight += group.weight
      } else {
        left.append(group)
      }
    }

    let m = metrics
    let shows = showsChapters
    var chapterNodes: [ChapterNode] = []
    var episodeNodes: [EpisodeNode] = []
    func place(_ side: Side, _ list: [Group]) {
      let sign: CGFloat = side == .right ? 1 : -1
      let heights = list.map { CGFloat($0.weight) * m.rowHeight }
      let height = heights.reduce(0, +) + m.chapterGap * CGFloat(max(0, list.count - 1))
      var top = -height / 2
      for (group, blockHeight) in zip(list, heights) {
        if shows {
          chapterNodes.append(
            ChapterNode(
              chapterID: group.chapterID, side: side,
              point: CGPoint(x: sign * m.chapterX, y: top + blockHeight / 2)))
        }
        let x = sign * (shows ? m.episodeX : m.chapterX)
        for (row, id) in group.episodeIDs.enumerated() {
          episodeNodes.append(
            EpisodeNode(
              episodeID: id, chapterID: group.chapterID, side: side,
              point: CGPoint(x: x, y: top + (CGFloat(row) + 0.5) * m.rowHeight)))
        }
        top += blockHeight + m.chapterGap
      }
    }
    place(.right, right)
    place(.left, left)
    chapters = chapterNodes
    episodes = episodeNodes

    // 장 이름은 점 둘레(가운데), 에피소드 이름은 점 바깥쪽으로 적힌다.
    var box = CGRect(
      x: -metrics.rootWidth / 2, y: -metrics.rowHeight, width: metrics.rootWidth,
      height: metrics.rowHeight * 2)
    for node in chapterNodes {
      box = box.union(
        CGRect(
          x: node.point.x - metrics.chapterWidth / 2, y: node.point.y - metrics.rowHeight / 2,
          width: metrics.chapterWidth, height: metrics.rowHeight))
    }
    for node in episodeNodes {
      let x = node.side == .right ? node.point.x : node.point.x - metrics.episodeWidth
      box = box.union(
        CGRect(
          x: x, y: node.point.y - metrics.rowHeight / 2, width: metrics.episodeWidth,
          height: metrics.rowHeight))
    }
    bounds = box
  }

  /// 앱 안 스토리를 문서 순서의 개요로 바꿔 놓는다(`Story.outlined`의 자리와 같다).
  public init(_ story: Story, metrics: Metrics = Metrics()) {
    self.init(story.outlined().outline, metrics: metrics)
  }

  public func episode(_ id: Int) -> EpisodeNode? { episodes.first { $0.episodeID == id } }

  public func chapter(_ id: Int) -> ChapterNode? { chapters.first { $0.chapterID == id } }
}

/// 스토리 흐름: 흐름 순서대로 왼쪽에서 오른쪽으로 열(층)을 쌓고, 한 열 안에서는 위아래로 갈래를 놓는다.
public struct StoryFlowMap: Equatable, Sendable {
  public struct Metrics: Equatable, Sendable {
    public var cardSize = CGSize(width: 220, height: 92)
    public var columnGap: CGFloat = 132
    public var rowGap: CGFloat = 40
    /// 흐름 아래 따로 놓는 줄과의 사이.
    public var detachedGap: CGFloat = 110
    public var detachedColumns = 6
    public init() {}
  }

  public struct Card: Equatable, Sendable {
    public var episodeID: Int
    public var frame: CGRect
    /// 흐름 밖(맨 아래 줄)이면 nil.
    public var column: Int?
  }

  public struct Edge: Equatable, Sendable {
    public var link: StoryLink
    /// 앞쪽(같거나 왼쪽 열)으로 되돌아가는 화살표.
    public var isBackward: Bool
    /// 열을 건너뛰는 화살표가 사이 카드들 위로 넘어갈 높이(가장 높은 점의 y). 바로 옆 열로 가면 nil.
    public var arcY: CGFloat?
  }

  public var metrics: Metrics
  /// 에피소드 id 순서(= `outline.episodes` 자리).
  public var cards: [Card]
  public var edges: [Edge]
  public var bounds: CGRect
  /// 따로 놓은 줄의 위쪽 y. 없으면 nil.
  public var detachedTop: CGFloat?

  public init(_ outline: StoryOutline, metrics: Metrics = Metrics()) {
    self.metrics = metrics
    let count = outline.episodes.count
    let detached = (0..<count).map { outline.isDetached($0) }
    var successors = [[Int]](repeating: [], count: count)
    for link in outline.links { successors[link.from].append(link.to) }

    // 되돌아가는 화살표: 문서 순서로 깊이 우선 탐색을 하며, 아직 탐색 중인(조상) 에피소드로 가는 것.
    var state = [UInt8](repeating: 0, count: count)  // 0 처음, 1 탐색 중, 2 끝
    var backward = Set<[Int]>()
    for start in 0..<count where state[start] == 0 && !detached[start] {
      var stack: [(node: Int, next: Int)] = [(start, 0)]
      state[start] = 1
      while var top = stack.popLast() {
        if top.next < successors[top.node].count {
          let target = successors[top.node][top.next]
          top.next += 1
          stack.append(top)
          switch state[target] {
          case 0:
            state[target] = 1
            stack.append((target, 0))
          case 1:
            backward.insert([top.node, target])
          default:
            break
          }
        } else {
          state[top.node] = 2
        }
      }
    }

    // 열: 들어오는(되돌아가지 않는) 화살표의 가장 긴 길이.
    var predecessors = [[Int]](repeating: [], count: count)
    var indegree = [Int](repeating: 0, count: count)
    for link in outline.links where !backward.contains([link.from, link.to]) {
      predecessors[link.to].append(link.from)
      indegree[link.to] += 1
    }
    var column = [Int](repeating: 0, count: count)
    var ready = (0..<count).filter { indegree[$0] == 0 && !detached[$0] }
    var remaining = indegree
    while !ready.isEmpty {
      ready.sort()
      let node = ready.removeFirst()
      for target in successors[node] where !backward.contains([node, target]) {
        column[target] = max(column[target], column[node] + 1)
        remaining[target] -= 1
        if remaining[target] == 0 { ready.append(target) }
      }
    }

    // 열 안의 순서: 문서 순서에서 시작해 이웃 열의 평균 자리로 몇 번 맞춘다(화살표가 덜 엇갈리게).
    let flowNodes = (0..<count).filter { !detached[$0] }
    let columnCount = (flowNodes.map { column[$0] }.max() ?? -1) + 1
    var layers = [[Int]](repeating: [], count: columnCount)
    for node in flowNodes { layers[column[node]].append(node) }
    var position = [Double](repeating: 0, count: count)
    func renumber() {
      for layer in layers {
        for (index, node) in layer.enumerated() { position[node] = Double(index) }
      }
    }
    renumber()
    let forwardSuccessors = (0..<count).map { node in
      successors[node].filter { !backward.contains([node, $0]) }
    }
    for pass in 0..<8 {
      let down = pass % 2 == 0
      let order =
        down ? Array(1..<max(1, columnCount)) : Array((0..<max(0, columnCount - 1)).reversed())
      for c in order where c < columnCount {
        let neighbors = down ? predecessors : forwardSuccessors
        let keyed = layers[c].map { node -> (node: Int, key: Double) in
          let around = neighbors[node]
          guard !around.isEmpty else { return (node, position[node]) }
          return (node, around.map { position[$0] }.reduce(0, +) / Double(around.count))
        }
        // 같은 값이면 지금 순서를 지킨다.
        layers[c] = keyed.enumerated().sorted {
          $0.element.key != $1.element.key ? $0.element.key < $1.element.key : $0.offset < $1.offset
        }.map(\.element.node)
        for (index, node) in layers[c].enumerated() { position[node] = Double(index) }
      }
    }

    // 자리: 열마다 위아래 가운데를 맞춘다 — 갈래가 없으면 한 줄로 곧게 간다.
    let size = metrics.cardSize
    var frames = [CGRect](repeating: .zero, count: count)
    for (c, layer) in layers.enumerated() {
      let height =
        CGFloat(layer.count) * size.height + CGFloat(max(0, layer.count - 1)) * metrics.rowGap
      let x = CGFloat(c) * (size.width + metrics.columnGap)
      for (row, node) in layer.enumerated() {
        frames[node] = CGRect(
          x: x, y: -height / 2 + CGFloat(row) * (size.height + metrics.rowGap), width: size.width,
          height: size.height)
      }
    }
    var box =
      flowNodes.isEmpty
      ? CGRect.null : flowNodes.map { frames[$0] }.reduce(CGRect.null) { $0.union($1) }

    let loose = (0..<count).filter { detached[$0] }
    if loose.isEmpty {
      detachedTop = nil
    } else {
      let top = (box.isNull ? 0 : box.maxY) + metrics.detachedGap
      detachedTop = top
      for (index, node) in loose.enumerated() {
        let row = index / metrics.detachedColumns
        let col = index % metrics.detachedColumns
        frames[node] = CGRect(
          x: CGFloat(col) * (size.width + metrics.columnGap / 2),
          y: top + CGFloat(row) * (size.height + metrics.rowGap), width: size.width,
          height: size.height)
        box = box.union(frames[node])
      }
    }

    cards = (0..<count).map {
      Card(episodeID: $0, frame: frames[$0], column: detached[$0] ? nil : column[$0])
    }
    // 열을 건너뛰는 화살표는 사이 카드 뒤로 숨지 않게 그 카드들 위로 넘긴다.
    var columnTops = [CGFloat](repeating: .infinity, count: columnCount)
    for node in flowNodes {
      columnTops[column[node]] = min(columnTops[column[node]], frames[node].minY)
    }
    edges = outline.links.map { link in
      let isBackward =
        backward.contains([link.from, link.to]) || column[link.to] <= column[link.from]
      var arcY: CGFloat?
      let (a, b) = (column[link.from], column[link.to])
      if !isBackward, b - a > 1 {
        let top = columnTops[(a + 1)..<b].min() ?? .infinity
        if top.isFinite { arcY = top - metrics.rowGap }
      }
      return Edge(link: link, isBackward: isBackward, arcY: arcY)
    }
    for edge in edges {
      if let arcY = edge.arcY {
        box = box.union(CGRect(x: box.minX, y: arcY - 24, width: 1, height: 1))
      }
    }
    bounds = box.isNull ? .zero : box
  }

  /// 앱 안 스토리를 문서 순서의 개요로 바꿔 놓는다(`Story.outlined`의 자리와 같다).
  public init(_ story: Story, metrics: Metrics = Metrics()) {
    self.init(story.outlined().outline, metrics: metrics)
  }
}
