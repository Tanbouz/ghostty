#include "common.glsl"

// Draws the output of a background custom shader (see the `background`
// option of `custom-shader`). If it ran at a fraction of the screen
// resolution, each of its pixels is enlarged to a block without
// smoothing. The texture holds colors exactly as the custom shader wrote
// them, so they're copied as they are, with the background opacity
// applied like it is to the background color.

layout(binding = 0) uniform sampler2D scene;

// Must declare this output for some versions of OpenGL.
layout(location = 0) out vec4 out_FragColor;

void main() {
    ivec2 size = textureSize(scene, 0);
    vec2 scale = max(round(screen_size / vec2(size)), vec2(1.0));
    ivec2 pos = min(ivec2(gl_FragCoord.xy / scale), size - 1);
    float bg_alpha = float(unpack4u8(bg_color_packed_4u8).a) / 255.0;
    out_FragColor = texelFetch(scene, pos, 0) * bg_alpha;
}
