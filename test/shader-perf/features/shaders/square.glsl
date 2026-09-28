// Feature benchmark, square: a square that crosses the grid (iChannel0) in steps.
//
// Benchmark: the middle layer, run as `background:true,downscale:3,fps:8`. It
// should run 8 times a second, a step each. Its pixels are half the size of the
// grid's, so a wrong size of either layer shows as well.

// Ghostty runs custom shaders with y pointing down on macOS (Metal) and up
// on OpenGL. The scene is drawn with y up, so set this to 0 on OpenGL.
#define Y_DOWN 1

vec2 sceneCoord(vec2 fragCoord) {
    return Y_DOWN == 1 ? vec2(fragCoord.x, iResolution.y - fragCoord.y) : fragCoord;
}

// The pixel of the layer below at fragCoord, without smoothing.
vec3 below(vec2 fragCoord) {
    vec2 size = vec2(textureSize(iChannel0, 0));
    vec2 scale = max(round(iResolution.xy / size), 1.0);
    return texelFetch(iChannel0, ivec2(min(fragCoord / scale, size - 1.0)), 0).rgb;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 res = iResolution.xy;
    vec2 p = sceneCoord(fragCoord);
    vec3 col = below(fragCoord);

    float size = res.y / 16.0;
    float step_size = res.y / 64.0;
    float x = mod(floor(iTime * 8.0) * step_size, res.x + 2.0 * size) - size;
    vec2 d = abs(p - vec2(x, res.y * 0.375));
    if (max(d.x, d.y) < size) col = mix(iBackgroundColor, iPalette[4], 0.60);

    fragColor = vec4(col, 1.0);
}
