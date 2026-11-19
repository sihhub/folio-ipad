import CoreGraphics
import Foundation
import Testing

@testable import FolioCore

@Suite("체형·과장 (명세 「가이드 그림체」)")
struct BuildTests {
  private static let exaggerations = [0.0, 0.5, 1]

  @Test(arguments: Format.headsOptions)
  func 모든_체형과_과장의_기본값이_3단계_규칙을_지킨다(heads: Double) {
    for build in ProportionSet.Build.allCases {
      for e in Self.exaggerations {
        let p = ProportionSet.defaults(heads: heads, build: build, exaggeration: e)
        #expect(p.build == build && p.exaggeration == e && p.heads == heads)
        // 범위는 체형과 상관없이 「보통」 기본값 기준이라, 체형 정보가 없는 proportions.json 검사와 같다.
        #expect(p.violations.isEmpty, "\(build) \(e)")
        #expect(p.isDefault)
        for measure in ProportionSet.Measure.allCases {
          #expect(p.allowedRange(measure).contains(p[measure]), "\(build) \(e) \(measure)")
        }
      }
    }
  }

  @Test func 보통_과장_0은_0단계_기본값과_같다() {
    for heads in Format.headsOptions {
      #expect(
        ProportionSet.defaults(heads: heads, build: .standard, exaggeration: 0)
          == ProportionSet.defaults(heads: heads))
    }
  }

  @Test(arguments: [3.0, 7, 9])
  func 과장은_어깨와_손발을_키우고_다리를_늘린다(heads: Double) {
    for build in ProportionSet.Build.allCases {
      let calm = ProportionSet.defaults(heads: heads, build: build, exaggeration: 0)
      let wild = ProportionSet.defaults(heads: heads, build: build, exaggeration: 1)
      #expect(wild.shoulderWidth >= calm.shoulderWidth)
      #expect(wild.hand > calm.hand && wild.foot > calm.foot)
      #expect(wild.crotch > calm.crotch, "\(build): 다리가 길어진다")
      #expect(wild.shoulder == calm.shoulder)
    }
    // 근육형은 보통보다 어깨가 넓고, 여성형은 골반이 넓고 어깨가 좁다.
    let standard = ProportionSet.defaults(heads: heads)
    #expect(
      ProportionSet.defaults(heads: heads, build: .muscular).shoulderWidth > standard.shoulderWidth)
    let feminine = ProportionSet.defaults(heads: heads, build: .feminine)
    #expect(
      feminine.hipWidth > standard.hipWidth && feminine.shoulderWidth < standard.shoulderWidth)
  }

  @Test func 과장은_0에서_1_사이로_끌어당기고_숫자가_아니면_무시한다() {
    var p = ProportionSet.defaults(heads: 7, build: .muscular)
    p.setExaggeration(2)
    #expect(p.exaggeration == 1)
    p.setExaggeration(-1)
    #expect(p.exaggeration == 0)
    p.setExaggeration(.nan)
    #expect(p.exaggeration == 0)
    #expect(ProportionSet.defaults(heads: 7, build: .slim, exaggeration: 5).exaggeration == 1)
  }

  @Test func 체형과_과장을_바꿔도_고친_만큼은_남는다() {
    var p = ProportionSet.defaults(heads: 7)
    p.set(.crotch, to: p.crotch - 0.2)
    p.set(.hand, to: p.hand + 0.05)
    p.setBuild(.muscular)
    let muscular = ProportionSet.defaults(heads: 7, build: .muscular)
    #expect(p.build == .muscular)
    #expect(abs(p.crotch - (muscular.crotch - 0.2)) < 1e-12)
    #expect(abs(p.hand - (muscular.hand + 0.05)) < 1e-12)
    // 고치지 않은 값은 새 기본값 그대로다.
    #expect(p.shoulderWidth == muscular.shoulderWidth)
    #expect(!p.isDefault)
    p.setExaggeration(0.5)
    let half = ProportionSet.defaults(heads: 7, build: .muscular, exaggeration: 0.5)
    #expect(abs(p.crotch - (half.crotch - 0.2)) < 1e-12)
    // 고치지 않았으면 체형을 바꿔도 기본값 그대로라 isDefault가 참이다.
    var q = ProportionSet.defaults(heads: 5)
    q.setBuild(.heavy)
    q.setExaggeration(0.7)
    #expect(q == ProportionSet.defaults(heads: 5, build: .heavy, exaggeration: 0.7))
    #expect(q.isDefault)
  }

  @Test func 등신을_바꾸거나_기본값으로_돌려도_체형과_과장은_그대로다() {
    var p = ProportionSet.defaults(heads: 7, build: .feminine, exaggeration: 0.4)
    p.set(.shoulder, to: p.shoulder - 0.3)
    p.resetToDefaults()
    #expect(p == ProportionSet.defaults(heads: 7, build: .feminine, exaggeration: 0.4))
    p.changeHeads(to: 4)
    #expect(p == ProportionSet.defaults(heads: 4, build: .feminine, exaggeration: 0.4))
  }

  @Test func 옛_저장본은_보통_과장_0으로_읽는다() throws {
    let old = """
      {"heads": 6, "shoulder": 4.65, "crotch": 2.82, "knee": 1.41, "shoulderWidth": 1.35,
       "hipWidth": 0.63, "armReach": 1.89, "hand": 0.6, "foot": 0.71}
      """
    let p = try JSONDecoder().decode(ProportionSet.self, from: Data(old.utf8))
    #expect(p.build == .standard && p.exaggeration == 0)
    #expect(p.shoulder == 4.65 && p.hand == 0.6)
    // 모르는 체형 이름(나중 버전)도 거절하지 않고 보통으로 읽는다. 범위 밖 과장은 끌어당긴다.
    let future = """
      {"heads": 6, "shoulder": 4.65, "crotch": 2.82, "knee": 1.41, "shoulderWidth": 1.35,
       "hipWidth": 0.63, "armReach": 1.89, "hand": 0.6, "foot": 0.71, "build": "robot",
       "exaggeration": 3}
      """
    let q = try JSONDecoder().decode(ProportionSet.self, from: Data(future.utf8))
    #expect(q.build == .standard && q.exaggeration == 1)
  }

  @Test func 체형과_과장은_저장했다_읽어도_같고_프리셋에도_들어간다() throws {
    var p = ProportionSet.defaults(heads: 5.5, build: .deformed, exaggeration: 0.3)
    p.set(.foot, to: p.foot + 0.02)
    let again = try JSONDecoder().decode(ProportionSet.self, from: JSONEncoder().encode(p))
    #expect(again == p)

    var library = PresetLibrary()
    let added = library.add(name: "데포르메", proportions: p)
    let preset = try #require(added)
    let loaded = try JSONDecoder().decode(PresetLibrary.self, from: JSONEncoder().encode(library))
    #expect(loaded.apply(preset.id)?.build == .deformed)
    #expect(loaded.apply(preset.id)?.exaggeration == 0.3)
  }

  @Test func proportions_json_형식은_체형이_있어도_그대로다() throws {
    let p = ProportionSet.defaults(heads: 7, build: .muscular, exaggeration: 1)
    let data = try ProportionsFile.encode(id: "hero", p)
    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
    #expect(
      Set(json?.keys.map { $0 } ?? []) == ["format", "version", "id", "heads", "lines", "widths"])
    // 나온 선·폭 값은 그대로 다시 읽힌다(체형 없이 「보통」 기준 범위로 검사해도 통과한다).
    let read = try ProportionsFile.decode(data).proportions
    #expect(abs(read.shoulderWidth - p.shoulderWidth) < 0.0006)
    #expect(abs(read.crotch - p.crotch) < 0.0006)
  }

  @Test func 데포르메는_머리_원이_크고_손발이_뭉툭하다() {
    let standard = Skeleton(proportions: .defaults(heads: 7))
    let deformed = Skeleton(proportions: .defaults(heads: 7, build: .deformed))
    #expect(deformed.headRadius > standard.headRadius)
    #expect(deformed.detailHeads < standard.detailHeads)
    #expect(
      HandAnatomy(deformed.handSize).breadth / deformed.handSize.length
        > HandAnatomy(standard.handSize).breadth / standard.handSize.length)
  }

  // 모든 체형 × 3~9등신: 설정화 세 칸과 장면 마네킹(모션 둘, 방향 둘)의 점이 모두 유한하다.
  @Test(arguments: ProportionSet.Build.allCases)
  func 모든_체형과_등신에서_점이_유한하다(build: ProportionSet.Build) {
    for heads in Format.headsOptions {
      for e in [0.0, 1] {
        let p = ProportionSet.defaults(heads: heads, build: build, exaggeration: e)
        let figures = sheetFigures(proportions: p)
        for view in PanelView.allCases {
          let strokes = figures[view] ?? []
          #expect(!strokes.isEmpty)
          #expect(strokes.allSatisfy { $0.points.allSatisfy { $0.x.isFinite && $0.y.isFinite } })
          let b = bounds(of: strokes)
          #expect(abs(b.maxY - heads) < 1e-9 && b.minY == 0, "\(build) \(heads) \(view)")
        }
        for (motion, yaw) in [(Motion.run, 40.0), (.jumpReady, 200)] {
          let guide = sceneGuide(SceneSettings(motion: motion, direction: yaw), proportions: p)
          #expect(guide.strokes.contains { $0.kind == .head })
          #expect(
            guide.strokes.allSatisfy { s in
              s.points.count >= 2 && s.points.allSatisfy { $0.x.isFinite && $0.y.isFinite }
            })
        }
      }
    }
  }

  // MARK: 과장 규칙 (명세 「과장」의 세 줄)

  /// 정면 설정화 실루엣에서 잰 폭: 어깨 바깥(어깨세모근까지), 허리(허리 보조선 높이), 머리 원.
  private func silhouette(_ p: ProportionSet) -> (shoulder: Double, waist: Double, head: Double) {
    let figure = sheetFigure(view: .front, proportions: p)
    let l = p.lines
    let torso = l.shoulder - l.crotch
    let upperArm = p.armReach * Limbs.upperArmShare
    func widest(_ kinds: [GuideStroke.Kind], _ keep: (CGPoint) -> Bool) -> Double {
      let xs = figure.filter { kinds.contains($0.kind) }.flatMap(\.points).filter(keep).map {
        abs(Double($0.x))
      }
      return 2 * (xs.max() ?? 0)
    }
    // A자 팔은 어깨에서 비스듬히 내려가므로 어깨세모근이 있는 위팔 윗부분까지만 본다.
    let shoulder = widest([.limb, .torso]) { Double($0.y) >= l.shoulder - 0.15 * upperArm }
    let waist = widest([.torso]) { abs(Double($0.y) - l.guide.waist) < 0.02 * torso }
    let head = widest([.head]) { _ in true }
    return (shoulder, waist, head)
  }

  @Test func 과장_100에서_가랑이가_키의_55에서_57퍼센트다() {
    // 다리 몫을 줄인 체형(육중형·데포르메)은 짧은 다리가 체형의 성격이라 이 범위 밖이다.
    for build in [ProportionSet.Build.standard, .slim, .muscular, .feminine] {
      for heads in [7.0, 7.5, 8, 8.5, 9] {
        let p = ProportionSet.defaults(heads: heads, build: build, exaggeration: 1)
        let ratio = p.crotch / p.heads
        #expect(ratio >= 0.55 && ratio <= 0.57, "\(build) \(heads): \(ratio)")
      }
    }
    // 모든 체형·등신에서 과장할수록 다리가 길어진다(가랑이가 올라가고 어깨선은 그대로).
    for build in ProportionSet.Build.allCases {
      for heads in Format.headsOptions {
        let ratios = [0.0, 0.25, 0.5, 0.75, 1].map {
          ProportionSet.defaults(heads: heads, build: build, exaggeration: $0).crotch
        }
        for (a, b) in zip(ratios, ratios.dropFirst()) { #expect(b > a, "\(build) \(heads)") }
      }
    }
  }

  @Test(arguments: ProportionSet.Build.allCases)
  func 모든_체형에서_과장할수록_어깨와_허리의_대비가_커진다(build: ProportionSet.Build) {
    for heads in [3.0, 4, 5, 7, 9] {
      let contrast = [0.0, 0.5, 1].map { e -> Double in
        let m = silhouette(.defaults(heads: heads, build: build, exaggeration: e))
        return m.shoulder / m.waist
      }
      #expect(
        contrast[1] > contrast[0] && contrast[2] > contrast[1], "\(build) \(heads): \(contrast)")
    }
  }

  @Test func 데포르메_3_4등신은_어깨가_머리_폭을_넘지_않는다() {
    for heads in [3.0, 3.5, 4] {
      for e in [0.0, 0.5, 1] {
        let m = silhouette(.defaults(heads: heads, build: .deformed, exaggeration: e))
        #expect(m.shoulder <= m.head, "\(heads) \(e): 어깨 \(m.shoulder) 머리 \(m.head)")
      }
    }
    // 5등신부터는 체형 몫 그대로라 어깨가 머리보다 넓다(어린이·소년 비율).
    let five = silhouette(.defaults(heads: 5, build: .deformed))
    #expect(five.shoulder > five.head)
  }

  @Test func 폭_비율_w와_허용_범위는_그대로다() {
    // proportions.json의 허용 범위가 w에서 나오므로(약속) 체형·과장을 고쳐도 바뀌지 않는다.
    for heads in Format.headsOptions {
      let w = min(1, 0.6 + 0.1 * (heads - 3))
      #expect(widthScale(heads) == w)
      let base = ProportionSet.defaults(heads: heads)
      #expect(abs(base.shoulderWidth - 1.5 * w) < 1e-12 && abs(base.hipWidth - 0.7 * w) < 1e-12)
      for build in ProportionSet.Build.allCases {
        let p = ProportionSet.defaults(heads: heads, build: build, exaggeration: 1)
        #expect(p.allowedRange(.shoulderWidth) == base.allowedRange(.shoulderWidth))
        #expect(p.allowedRange(.hipWidth) == base.allowedRange(.hipWidth))
      }
    }
  }
}
