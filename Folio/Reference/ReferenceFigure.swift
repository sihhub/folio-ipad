import FolioCore
import SwiftUI

// 장면 참고 큰 그림의 사람 뼈대(명세 6단계 「사람 읽기(장면)」).

/// 좌우를 다른 빛으로 갈라 그림 속 사람의 왼쪽·오른쪽을 헷갈리지 않게 한다(카드 그림과 같은 빛).
enum FigureColors {
  static func of(_ joint: PoseJoint) -> Color { ReferenceInk.color(ReferenceInk.of(joint)) }

  static func bone(_ a: PoseJoint, _ b: PoseJoint) -> Color {
    ReferenceInk.color(ReferenceInk.bone(a, b))
  }
}

/// 장면 참고의 사람 뼈대 — 보기만 한다(찾은 관절과 손으로 옮긴 관절만).
struct PeopleOverlayCanvas: View {
  let figures: [DrawnFigure]
  let imageRect: CGRect

  var body: some View {
    Canvas { ctx, _ in
      let map = ReferenceMapping(rect: imageRect)
      for figure in figures {
        for (a, b) in PoseJoint.bones {
          guard let p = figure.joints[a], let q = figure.joints[b] else { continue }
          var path = Path()
          path.move(to: map.view(p))
          path.addLine(to: map.view(q))
          ctx.stroke(
            path, with: .color(.black.opacity(0.45)),
            style: SwiftUI.StrokeStyle(lineWidth: 4.5, lineCap: .round))
          ctx.stroke(
            path, with: .color(FigureColors.bone(a, b).opacity(0.9)),
            style: SwiftUI.StrokeStyle(lineWidth: 2.5, lineCap: .round))
        }
      }
    }
    .allowsHitTesting(false)
  }
}
