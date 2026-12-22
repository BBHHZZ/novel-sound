#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uProgress;
uniform float uForward;
uniform float uOriginY;
uniform vec3 uPaperColor;
uniform sampler2D uOutgoing;
uniform sampler2D uIncoming;
out vec4 fragColor;

float hash(vec2 p) {
  p = fract(p * vec2(123.34, 456.21));
  p += dot(p, p + 45.32);
  return fract(p.x * p.y);
}
float noise(vec2 p) {
  vec2 i = floor(p), f = fract(p);
  f = f * f * (3.0 - 2.0 * f);
  return mix(mix(hash(i), hash(i + vec2(1, 0)), f.x),
             mix(hash(i + vec2(0, 1)), hash(i + vec2(1)), f.x), f.y);
}

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float x = mix(1.0 - uv.x, uv.x, uForward);
  // The front enters and leaves at the screen edges. Taper its softness
  // near either endpoint so resting pages never show a ghost of the other.
  float edge = clamp(min(uProgress, 1.0 - uProgress) * 16.0, 0.001, 1.0);
  float envelope = sin(uProgress * 3.14159265);
  // A convex front anchored at the user's touch height. Limit the arc on
  // tall displays so the far corners catch up before the turn completes.
  float dy = (uv.y - uOriginY) * min(2.2, uSize.y / uSize.x) * 1.8;
  float arc = 0.26 * (1.0 - inversesqrt(1.0 + dy * dy));
  float d = x - (1.0 - uProgress) - arc * envelope;
  float lobes = noise(vec2(uv.y * 9.0, uProgress * 1.2))
              - noise(vec2(uOriginY * 9.0, uProgress * 1.2));
  d += lobes * 0.072 * envelope;
  vec4 oldPage = texture(uOutgoing, uv);
  vec4 newPage = texture(uIncoming, uv);
  float reveal = smoothstep(-0.030 * edge, 0.030 * edge, d);
  float fog = exp(-d * d / 0.0025) * envelope;
  if (fog > 0.01) {
    float clouds = noise(vec2(x * 22.0 - uProgress, uv.y * 30.0)) * 0.7
                 + noise(vec2(x * 51.0, uv.y * 63.0 + uProgress)) * 0.3;
    float anchoredClouds = noise(vec2(x * 22.0 - uProgress, uOriginY * 30.0)) * 0.7
                         + noise(vec2(x * 51.0, uOriginY * 63.0 + uProgress)) * 0.3;
    reveal = smoothstep(-0.028 * edge, 0.028 * edge, d + (clouds - anchoredClouds) * 0.045 * envelope);
    fog *= 0.55 + clouds * 0.45;
  }
  // Fog softens text by opacity, without the ink mode's refractive flow.
  fragColor = mix(oldPage, newPage, reveal);
  fragColor.rgb = mix(fragColor.rgb, uPaperColor, fog * 0.18);
  float rim = exp(-((d + 0.030) * (d + 0.030)) / 0.0008);
  fragColor.rgb *= 1.0 - rim * 0.045 * envelope;
  if (uProgress <= 0.0) fragColor = oldPage;
  else if (uProgress >= 1.0) fragColor = newPage;
}
