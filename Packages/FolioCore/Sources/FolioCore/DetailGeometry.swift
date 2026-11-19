import Foundation
import simd

// 마네킹 세부(손·발·머리)와 몸 덩어리의 3D 모양. 모두 장면 3D 좌표(머리 배수, x = 캐릭터의 왼쪽, y = 위, z = 캐릭터의 앞)다.
// 세부 함수는 뼈 원점·월드 회전(`PosedBody.origin`·`rotation`)과 크기만 받는 순수 함수라, 카메라·투영과 따로 검사할 수 있다.
// 설정화와 장면은 이 3D 모양을 각자의 보는 쪽(정사영·원근)으로 그린다 — 두 가이드가 같은 해부 구조와 같은 선을 쓰게.

struct DetailSphere: Sendable, Equatable {
  enum Role: Sendable {
    /// 관절 표시(작은 원).
    case joint
    /// 머리 구처럼 윤곽을 긋는 덩어리.
    case mass
    /// 긋지 않고 뒤의 선만 가리는 덩어리(목 선이 턱 뒤로 들어가는 곳을 자르려고).
    case occluder
  }
  let center: Vec3
  let radius: Double
  let role: Role
  /// 어떤 선으로 그을지(관절 원). nil이면 담긴 묶음의 종류를 따른다.
  var kind: GuideStroke.Kind? = nil
}

struct DetailCurve: Sendable, Equatable {
  let points: [Vec3]
  let closed: Bool
  /// 점마다 그 점이 놓인 겉면의 바깥 방향(월드). 보는 사람 반대쪽을 보는 점은 가려진 선으로 그린다 —
  /// 귀·눈·가운데선처럼 덩어리 겉에 붙은 선이 몸 뒤로 돌아가도 실선으로 엉키지 않게. nil이면 줄기 단위로만 판정한다.
  let normals: [Vec3]?
  /// 어떤 선으로 그을지. nil이면 담긴 묶음의 종류를 따른다.
  let kind: GuideStroke.Kind?

  init(points: [Vec3], closed: Bool, normals: [Vec3]? = nil, kind: GuideStroke.Kind? = nil) {
    self.points = points
    self.closed = closed
    self.normals = normals
    self.kind = kind
  }
}

/// 머리카락 부피: 머리 구보다 한 겹 큰 구의 윤곽 가운데 `cut` 면 위쪽만 점선으로 긋는다(얼굴을 덮지 않게).
struct HairShell: Sendable, Equatable {
  let center: Vec3
  let radius: Double
  let cutPoint: Vec3
  let cutUp: Vec3
}

struct DetailShapes: Sendable, Equatable {
  /// 윤곽을 긋는 면.
  var surfaces: [SurfaceGrid] = []
  var spheres: [DetailSphere] = []
  var curves: [DetailCurve] = []
  var hair: [HairShell] = []

  var joints: [DetailSphere] { spheres.filter { $0.role == .joint } }

  mutating func append(_ other: DetailShapes) {
    surfaces += other.surfaces
    spheres += other.spheres
    curves += other.curves
    hair += other.hair
  }

  /// 모든 점. 유한한지·어디까지 닿는지 검사할 때 쓴다.
  var allPoints: [Vec3] {
    surfaces.flatMap(\.allPoints) + spheres.map(\.center) + curves.flatMap(\.points)
      + hair.map(\.center)
  }

  var isFinite: Bool {
    let vectors =
      allPoints + curves.flatMap { $0.normals ?? [] }
      + surfaces.flatMap {
        $0.normals.flatMap { $0 }
      }
    return vectors.allSatisfy { $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }
      && spheres.allSatisfy { $0.radius.isFinite } && hair.allSatisfy { $0.radius.isFinite }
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

  /// `normals`는 점마다의 겉면 바깥 방향(로컬). 하나만 주면 모든 점에 같이 쓴다.
  func curve(
    _ local: [Vec3], closed: Bool = false, normals: [Vec3]? = nil, kind: GuideStroke.Kind? = nil
  ) -> DetailCurve {
    let world = normals.map { n in
      (n.count == 1 ? Array(repeating: n[0], count: local.count) : n).map {
        normalize(direction($0))
      }
    }
    return DetailCurve(points: local.map(point), closed: closed, normals: world, kind: kind)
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
