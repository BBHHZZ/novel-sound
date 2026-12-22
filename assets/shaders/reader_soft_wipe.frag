#include <flutter/runtime_effect.glsl>

uniform vec2 uSize;
uniform float uProgress;
uniform float uForward;
uniform float uOriginY;
uniform vec3 uPaperColor;
uniform sampler2D uOutgoing;
uniform sampler2D uIncoming;
out vec4 fragColor;

void main() {
  vec2 uv = FlutterFragCoord().xy / uSize;
  float x = mix(1.0 - uv.x, uv.x, uForward);
  // The front enters and leaves at the screen edges. Taper its softness
  // near either endpoint so resting pages never show a ghost of the other.
  float edge = clamp(min(uProgress, 1.0 - uProgress) * 16.0, 0.001, 1.0);
  float d = x - (1.0 - uProgress);
  float envelope = sin(uProgress * 3.14159265);
  // Reference 2: a straight vertical band. Neither page is displaced or blurred.
  vec4 oldPage = texture(uOutgoing, uv);
  vec4 newPage = texture(uIncoming, uv);
  fragColor = mix(oldPage, newPage, smoothstep(-0.020 * edge, 0.020 * edge, d));
  float shadow = exp(-((d + 0.022) * (d + 0.022)) / 0.0010);
  float light = exp(-((d - 0.010) * (d - 0.010)) / 0.0009);
  fragColor.rgb *= 1.0 - shadow * 0.035 * envelope;
  fragColor.rgb = mix(fragColor.rgb, uPaperColor, light * 0.045 * envelope);
  if (uProgress <= 0.0) fragColor = oldPage;
  else if (uProgress >= 1.0) fragColor = newPage;
}
