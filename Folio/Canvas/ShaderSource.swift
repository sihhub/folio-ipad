// 셰이더는 앱이 시작할 때 컴파일한다 — 빌드에 Metal 툴체인(별도 내려받기)이 필요 없게 하기 위해.
let shaderSource = """
  #include <metal_stdlib>
  using namespace metal;

  // Swift 쪽 구조체(Renderer.swift)와 배치가 같아야 한다.
  struct View {
    float2 scale;
    float2 offset;
    float2 canvasSize;
    float2 pad;
  };

  struct Quad {
    float4 rect;  // x0, y0, x1, y1 (캔버스 px)
  };

  struct StampInstance {
    float2 center;
    float diameter;
    float alpha;
  };

  struct LayerStyle {
    float4 strokeColor;
    float opacity;
    float strokeOpacity;
    int strokeMode;  // 0 없음, 1 칠하기, 2 지우기
    int predicted;   // 1이면 예측 버퍼도 얹는다
    float4 clipRect;  // 칠할 영역 마스크가 놓인 캔버스 px(x, y, 폭, 높이). 폭이 0이면 자르지 않는다.
    float4 holeRect;  // 떼어 낸 자리 마스크(옮기기). 폭이 0이면 없다.
    float4 pencilRect;  // 보기 ②·③: 그림 레이어의 펜슬 자리(원본 사각형) 캔버스 px. 폭이 0이면 레이어 그대로.
  };

  struct QuadOut {
    float4 position [[position]];
    float2 uv;
    float2 canvas;  // 캔버스 px
  };

  constant float2 corners[4] = {float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 1)};

  vertex QuadOut quadVertex(uint vid [[vertex_id]], constant View &view [[buffer(0)]],
                            constant Quad &quad [[buffer(1)]]) {
    float2 c = corners[vid];
    float2 p = mix(quad.rect.xy, quad.rect.zw, c);
    QuadOut out;
    out.position = float4(p * view.scale + view.offset, 0, 1);
    out.uv = p / view.canvasSize;
    out.canvas = p;
    return out;
  }

  // 마스크 사각형 밖은 0이다(샘플러가 clampToZero).
  float maskAt(texture2d<float> mask, sampler m, float4 rect, float2 p) {
    return mask.sample(m, (p - rect.xy) / rect.zw).r;
  }

  fragment float4 solidFragment(QuadOut in [[stage_in]], constant float4 &color [[buffer(0)]]) {
    return color;
  }

  // 레이어는 미리 곱한 알파(premultiplied)로 담는다.
  fragment float4 layerFragment(QuadOut in [[stage_in]], texture2d<float> layer [[texture(0)]],
                                texture2d<float> stroke [[texture(1)]],
                                texture2d<float> prediction [[texture(2)]],
                                texture2d<float> clip [[texture(3)]],
                                texture2d<float> hole [[texture(4)]],
                                texture2d<float> pencil [[texture(5)]],
                                texture2d<float> original [[texture(6)]],
                                sampler s [[sampler(0)]], sampler m [[sampler(1)]],
                                constant LayerStyle &style [[buffer(0)]]) {
    float4 c = layer.sample(s, in.uv);
    // 보기 ②·③(명세 9단계): 원본 사각형 안에서는 펜슬 자리(펜슬이 놓은 알파)와 원본을 함께 읽는다. 사각형 밖은 모두 펜슬이다.
    bool pencilOnly = style.pencilRect.z > 0;
    float2 q = (in.canvas - style.pencilRect.xy) / max(style.pencilRect.zw, float2(1));
    bool marked = pencilOnly && all(q >= 0) && all(q <= 1);
    // 밉맵을 고르는 미분이 갈림길 안에서 틀어지지 않게 늘 읽고 나서 고른다.
    float p = pencil.sample(s, q).r;
    float4 o = original.sample(s, q);
    // 옮기는 동안 떼어 낸 자리는 화면에서만 비운다 — 레이어는 「놓기」 때 한 번에 고친다.
    if (style.holeRect.z > 0) {
      float keep = 1 - maskAt(hole, m, style.holeRect, in.canvas);
      c *= keep;
      p *= keep;
    }
    if (style.strokeMode != 0) {
      float a = stroke.sample(s, in.uv).r;
      // 점이 획 버퍼에 쌓이는 식(1 - (1 - a)(1 - b))과 같게 겹친다 — 예측분이 진짜 입력으로 바뀔 때 모양이 튀지 않게.
      if (style.predicted != 0) a = 1 - (1 - a) * (1 - prediction.sample(s, in.uv).r);
      a *= style.strokeOpacity;
      // 칠할 영역(명세 10단계): 그리는 중에도 합칠 때와 같은 모양으로 잘려 보인다.
      if (style.clipRect.z > 0) a *= maskAt(clip, m, style.clipRect, in.canvas);
      c = style.strokeMode == 1 ? float4(style.strokeColor.rgb * a, a) + c * (1 - a) : c * (1 - a);
      // 펜슬 자리도 합칠 때(`pencilCommitFragment`)와 같은 식으로 — 그리는 중에도 ②에 그대로 보인다.
      p = style.strokeMode == 1 ? a + p * (1 - a) : p * (1 - a);
    }
    // 그림 레이어 픽셀은 늘 「펜슬이 놓은 것 + 원본 × 남은 비율」이다. 펜슬 알파로 남은 비율을 알아 원본을 빼면 펜슬 색만 남는다
    // (FolioCore `PencilMarks.pencilOnly`와 같은 식).
    if (marked) {
      float remaining = o.a > 0.002 ? clamp((c.a - p) / o.a, 0.0, 1.0) : 0.0;
      c = max(c - o * remaining, float4(0));
      c.rgb = min(c.rgb, float3(c.a));
    }
    return c * style.opacity;
  }

  // 레이어와 획 버퍼는 크기가 같으므로 같은 픽셀을 그대로 읽는다(보간하지 않음).
  fragment float4 commitFragment(QuadOut in [[stage_in]], texture2d<float> stroke [[texture(0)]],
                                 texture2d<float> clip [[texture(1)]],
                                 constant LayerStyle &style [[buffer(0)]]) {
    uint2 p = uint2(in.position.xy);
    float a = stroke.read(p).r * style.strokeOpacity;
    if (style.clipRect.z > 0) {
      int2 q = int2(p) - int2(style.clipRect.xy);
      bool inside = q.x >= 0 && q.y >= 0 && q.x < int(style.clipRect.z) && q.y < int(style.clipRect.w);
      a *= inside ? clip.read(uint2(q)).r : 0;
    }
    return float4(style.strokeColor.rgb * a, a);
  }

  // 펜슬 자리(한 채널, 원본 사각형 크기)에 획을 합칠 때. 레이어와 같은 알파를 쌓거나(칠하기) 줄인다(지우기) — 블렌딩이 식을 맡는다.
  // 대상 픽셀이 펜슬 자리 좌표라, 획 버퍼·칠할 영역은 캔버스 px(`in.canvas`)로 읽는다.
  fragment float4 pencilCommitFragment(QuadOut in [[stage_in]], texture2d<float> stroke [[texture(0)]],
                                       texture2d<float> clip [[texture(1)]],
                                       constant LayerStyle &style [[buffer(0)]]) {
    uint2 p = uint2(in.canvas);
    float a = stroke.read(p).r * style.strokeOpacity;
    if (style.clipRect.z > 0) {
      int2 q = int2(p) - int2(style.clipRect.xy);
      bool inside = q.x >= 0 && q.y >= 0 && q.x < int(style.clipRect.z) && q.y < int(style.clipRect.w);
      a *= inside ? clip.read(uint2(q)).r : 0;
    }
    return float4(a);
  }

  // 옮기기·복제로 붙인 그림의 알파를 펜슬 자리에 쌓는다(붙인 자리는 펜슬이 놓은 것이다).
  fragment float4 pencilPasteFragment(QuadOut in [[stage_in]], texture2d<float> picture [[texture(0)]],
                                      constant float2 &origin [[buffer(0)]]) {
    return float4(picture.read(uint2(in.canvas - origin)).a);
  }

  // 보기 ③의 옅은 원본. 원본은 `rect`(캔버스 px) 크기로만 들고 있다.
  fragment float4 originalFragment(QuadOut in [[stage_in]], texture2d<float> original [[texture(0)]],
                                   sampler s [[sampler(0)]], constant float4 &rect [[buffer(0)]],
                                   constant float &opacity [[buffer(1)]]) {
    return original.sample(s, (in.canvas - rect.xy) / rect.zw) * opacity;
  }

  // 떼어 낸 그림을 구운 것(미리 곱한 RGBA)을 그 자리에 그대로 얹는다. `origin`은 그 그림의 캔버스 px 왼쪽 위.
  fragment float4 pasteFragment(QuadOut in [[stage_in]], texture2d<float> picture [[texture(0)]],
                                constant float2 &origin [[buffer(0)]]) {
    return picture.read(uint2(in.position.xy - origin));
  }

  struct StampOut {
    float4 position [[position]];
    float2 uv;
    float alpha;
  };

  vertex StampOut stampVertex(uint vid [[vertex_id]], uint iid [[instance_id]],
                              constant View &view [[buffer(0)]],
                              const device StampInstance *stamps [[buffer(1)]]) {
    StampInstance s = stamps[iid];
    float2 c = corners[vid];
    // 지름이 음수면 좌우 대칭으로 반대쪽에 찍는 점 — 끝 모양을 좌우로 뒤집는다.
    float2 p = s.center + (c - 0.5) * abs(s.diameter);
    StampOut out;
    out.position = float4(p * view.scale + view.offset, 0, 1);
    out.uv = s.diameter < 0 ? float2(1 - c.x, c.y) : c;
    out.alpha = s.alpha;
    return out;
  }

  fragment float4 stampFragment(StampOut in [[stage_in]], texture2d<float> tip [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    float a = tip.sample(s, in.uv).r * in.alpha;
    return float4(a);
  }
  """
