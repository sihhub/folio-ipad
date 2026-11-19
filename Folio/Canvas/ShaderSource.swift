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
  };

  struct QuadOut {
    float4 position [[position]];
    float2 uv;
  };

  constant float2 corners[4] = {float2(0, 0), float2(1, 0), float2(0, 1), float2(1, 1)};

  vertex QuadOut quadVertex(uint vid [[vertex_id]], constant View &view [[buffer(0)]],
                            constant Quad &quad [[buffer(1)]]) {
    float2 c = corners[vid];
    float2 p = mix(quad.rect.xy, quad.rect.zw, c);
    QuadOut out;
    out.position = float4(p * view.scale + view.offset, 0, 1);
    out.uv = p / view.canvasSize;
    return out;
  }

  fragment float4 solidFragment(QuadOut in [[stage_in]], constant float4 &color [[buffer(0)]]) {
    return color;
  }

  // 레이어는 미리 곱한 알파(premultiplied)로 담는다.
  fragment float4 layerFragment(QuadOut in [[stage_in]], texture2d<float> layer [[texture(0)]],
                                texture2d<float> stroke [[texture(1)]],
                                texture2d<float> prediction [[texture(2)]],
                                sampler s [[sampler(0)]],
                                constant LayerStyle &style [[buffer(0)]]) {
    float4 c = layer.sample(s, in.uv);
    if (style.strokeMode != 0) {
      float a = stroke.sample(s, in.uv).r;
      // 점이 획 버퍼에 쌓이는 식(1 - (1 - a)(1 - b))과 같게 겹친다 — 예측분이 진짜 입력으로 바뀔 때 모양이 튀지 않게.
      if (style.predicted != 0) a = 1 - (1 - a) * (1 - prediction.sample(s, in.uv).r);
      a *= style.strokeOpacity;
      c = style.strokeMode == 1 ? float4(style.strokeColor.rgb * a, a) + c * (1 - a) : c * (1 - a);
    }
    return c * style.opacity;
  }

  // 레이어와 획 버퍼는 크기가 같으므로 같은 픽셀을 그대로 읽는다(보간하지 않음).
  fragment float4 commitFragment(QuadOut in [[stage_in]], texture2d<float> stroke [[texture(0)]],
                                 constant LayerStyle &style [[buffer(0)]]) {
    float a = stroke.read(uint2(in.position.xy)).r * style.strokeOpacity;
    return float4(style.strokeColor.rgb * a, a);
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
    float2 p = s.center + (c - 0.5) * s.diameter;
    StampOut out;
    out.position = float4(p * view.scale + view.offset, 0, 1);
    out.uv = c;
    out.alpha = s.alpha;
    return out;
  }

  fragment float4 stampFragment(StampOut in [[stage_in]], texture2d<float> tip [[texture(0)]],
                                sampler s [[sampler(0)]]) {
    float a = tip.sample(s, in.uv).r * in.alpha;
    return float4(a);
  }
  """
