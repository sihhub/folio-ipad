import Foundation
import simd

// 장면 마네킹의 세부(손·발·머리) 모양. 모두 장면 3D 좌표(머리 배수, x = 캐릭터의 왼쪽, y = 위, z = 캐릭터의 앞)다.
// 세부 함수는 뼈 원점·월드 회전(`PosedBody.origin`·`rotation`)과 크기만 받는 순수 함수라, 카메라·투영과 따로 검사할 수 있다.
// 설정화 실루엣도 같은 비율(`HandAnatomy`·`FootAnatomy`·`HeadAnatomy`)을 읽는다 — 두 그림의 손발이 같은 모양으로 보이게.

/// 팔다리 마디처럼 굵기가 변하는 원통. 양 끝은 마디 중심(관절 구의 중심)이다.
struct DetailCylinder: Sendable, Equatable {
  let from: Vec3
  let to: Vec3
  let fromRadius: Double
  let toRadius: Double
}

struct DetailSphere: Sendable, Equatable {
  enum Role: Sendable { case joint, tip, mass }
  let center: Vec3
  let radius: Double
  /// 관절 원으로 그릴 것, 손가락 끝처럼 원통 끝을 둥글게 막는 것, 머리 구 같은 덩어리를 나눈다.
  let role: Role
}

/// 꼭짓점 8개: 아래 면 0–3, 위 면 4–7, 같은 자리끼리(0–4, 1–5 …) 세로 모서리로 잇는다.
/// 마주 보는 면이 평행하지 않아도 된다 — 손바닥·발등처럼 한쪽이 좁아지는 덩어리를 담으려고.
struct DetailBox: Sendable, Equatable {
  let corners: [Vec3]

  static let edges: [(Int, Int)] =
    [(0, 1), (1, 2), (2, 3), (3, 0), (4, 5), (5, 6), (6, 7), (7, 4)] + (0..<4).map { ($0, $0 + 4) }
}

struct DetailCurve: Sendable, Equatable {
  let points: [Vec3]
  let closed: Bool
  /// 점마다 그 점이 놓인 겉면의 바깥 방향(월드). 카메라 반대쪽을 보는 점은 가려진 선으로 그린다 —
  /// 귀·턱선·주먹 앞면 선처럼 덩어리 겉에 붙은 선이 몸 뒤로 돌아가도 실선으로 엉키지 않게. nil이면 줄기 단위로만 판정한다.
  let normals: [Vec3]?

  init(points: [Vec3], closed: Bool, normals: [Vec3]? = nil) {
    self.points = points
    self.closed = closed
    self.normals = normals
  }
}

struct DetailShapes: Sendable, Equatable {
  var cylinders: [DetailCylinder] = []
  var spheres: [DetailSphere] = []
  var boxes: [DetailBox] = []
  var curves: [DetailCurve] = []

  var joints: [DetailSphere] { spheres.filter { $0.role == .joint } }

  mutating func append(_ other: DetailShapes) {
    cylinders += other.cylinders
    spheres += other.spheres
    boxes += other.boxes
    curves += other.curves
  }

  /// 모든 점. 유한한지·어디까지 닿는지 검사할 때 쓴다.
  var allPoints: [Vec3] {
    cylinders.flatMap { [$0.from, $0.to] } + spheres.map(\.center) + boxes.flatMap(\.corners)
      + curves.flatMap(\.points)
  }

  var isFinite: Bool {
    (allPoints + curves.flatMap { $0.normals ?? [] }).allSatisfy {
      $0.x.isFinite && $0.y.isFinite && $0.z.isFinite
    }
      && cylinders.allSatisfy { $0.fromRadius.isFinite && $0.toRadius.isFinite }
      && spheres.allSatisfy { $0.radius.isFinite }
  }
}

/// 세부 모양의 로컬 좌표(세 축)를 뼈에 붙여 월드 좌표로 옮긴다.
/// `axes`는 쉬는 자세에서 로컬 축이 가리키는 월드 방향이다 — 그 위에 뼈의 월드 회전을 씌우면 자세를 따른다.
struct DetailFrame: Sendable {
  let origin: Vec3
  let rotation: Rotation
  let axes: (Vec3, Vec3, Vec3)

  func point(_ local: Vec3) -> Vec3 {
    origin + direction(local)
  }

  /// 방향(옮기지 않고 돌리기만).
  func direction(_ local: Vec3) -> Vec3 {
    rotation * (axes.0 * local.x + axes.1 * local.y + axes.2 * local.z)
  }

  func box(_ local: [Vec3]) -> DetailBox { DetailBox(corners: local.map(point)) }

  /// `normals`는 점마다의 겉면 바깥 방향(로컬). 하나만 주면 모든 점에 같이 쓴다.
  func curve(_ local: [Vec3], closed: Bool = false, normals: [Vec3]? = nil) -> DetailCurve {
    let world = normals.map { n in
      (n.count == 1 ? Array(repeating: n[0], count: local.count) : n).map {
        normalize(direction($0))
      }
    }
    return DetailCurve(points: local.map(point), closed: closed, normals: world)
  }
}

/// 데포르메 정도: 3등신 1 → 7등신 이상 0. 등신이 낮을수록 손가락을 짧고 통통하게, 얼굴을 아래로 모은다 —
/// 사람 비율을 그대로 줄이면 낮은 등신에서 손이 거미처럼 가늘어 보인다.
func stylization(heads: Double) -> Double {
  min(max((7 - heads) / 4, 0), 1)
}

/// `axis` 둘레로 `angle`(라디안)만큼 돌린다(로드리게스 공식). 축은 단위 벡터여야 한다.
func rotate(_ v: Vec3, around axis: Vec3, by angle: Double) -> Vec3 {
  let (c, s) = (cos(angle), sin(angle))
  return v * c + cross(axis, v) * s + axis * (dot(axis, v) * (1 - c))
}

func degrees(_ value: Double) -> Double { value * .pi / 180 }
