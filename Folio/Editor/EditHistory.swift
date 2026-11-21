import FolioCore
import Foundation

/// 문서에 넣거나 뺀 레이어 한 장. 빠져 있는 동안에는 그 텍스처를 `pixels`에 들고 있다.
struct LayerSlot {
  /// 다시 넣을 때 쓸 이름·불투명도·보이기. 뺄 때마다 그때 값으로 새로 떠 둔다.
  var info: LayerInfo
  /// 넣을 자리(아래 → 위).
  var index: Int
  /// 뺄 때 고른 레이어였으면, 다시 넣을 때 다시 고른다.
  var wasActive: Bool
  var pixels: Renderer.DetachedLayer?
}

/// 되돌리기·다시 하기 한 칸(명세 1단계: 획, 올가미로 지우기·옮기기·복제 한 번, 그림 넣기 한 번, 레이어 추가·삭제·순서 바꾸기).
/// 그림 넣기는 그림을 구운 레이어 하나를 넣은 것이라 `addLayer`로 적는다 — 되돌리면 텍스처째 빼 두었다가 다시 하기에 그대로 넣는다.
enum Edit {
  /// 획(대칭 획은 두 쪽 함께)과 올가미로 지우기·옮기기·복제: 바꾼 영역들의 전후 픽셀.
  case stroke(Renderer.StrokeSnapshot)
  case addLayer(LayerSlot)
  case deleteLayer(LayerSlot)
  case moveLayer(id: UUID, from: Int, to: Int)

  var bytes: Int {
    switch self {
    case .stroke(let s): s.bytes
    case .addLayer(let slot), .deleteLayer(let slot): slot.pixels?.bytes ?? 0
    case .moveLayer: 0
    }
  }
}

/// 획과 레이어 조작을 한 줄로 쌓는다 — 되돌리는 순서가 한 일의 거꾸로가 되게.
struct EditHistory {
  private(set) var undoStack: [Edit] = []
  private(set) var redoStack: [Edit] = []
  /// 기록(지운 레이어 텍스처 포함)이 메모리를 다 먹지 않게, 넘치면 오래된 것부터 버린다.
  let budgetBytes: Int

  init(budgetBytes: Int = 512 * 1024 * 1024) {
    self.budgetBytes = budgetBytes
  }

  var canUndo: Bool { !undoStack.isEmpty }
  var canRedo: Bool { !redoStack.isEmpty }
  var bytes: Int { (undoStack + redoStack).reduce(0) { $0 + $1.bytes } }

  /// 새로 한 일. 다시 하기 기록은 더는 이어지지 않으므로 버린다.
  /// 되돌리기·다시 하기는 기록 사이에서 옮기기만 해서 합이 늘지 않으니, 한도는 여기서만 본다.
  mutating func record(_ edit: Edit) {
    redoStack.removeAll()
    undoStack.append(edit)
    var total = bytes
    while total > budgetBytes, undoStack.count > 1 {
      total -= undoStack.removeFirst().bytes
    }
  }

  mutating func popUndo() -> Edit? { undoStack.popLast() }
  mutating func popRedo() -> Edit? { redoStack.popLast() }
  mutating func pushUndo(_ edit: Edit) { undoStack.append(edit) }
  mutating func pushRedo(_ edit: Edit) { redoStack.append(edit) }

  mutating func removeAll() {
    undoStack.removeAll()
    redoStack.removeAll()
  }
}
