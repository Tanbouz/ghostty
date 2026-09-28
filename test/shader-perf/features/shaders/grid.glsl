// Feature benchmark, grid: faint lines, and a square in the top left corner that
// blinks once a second.
//
// Benchmark: the still layer, run as `background:true,downscale:6,fps:1`. It
// should run once a second, which the square shows. The square is only in the
// top left corner if the scene isn't upside down.

// Ghostty runs custom shaders with y pointing down on macOS (Metal) and up
// on OpenGL. The scene is drawn with y up, so set this to 0 on OpenGL.
#define Y_DOWN 1

vec2 sceneCoord(vec2 fragCoord) {
    return Y_DOWN == 1 ? vec2(fragCoord.x, iResolution.y - fragCoord.y) : fragCoord;
}

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    vec2 p = sceneCoord(fragCoord);
    float cell = max(1.0, floor(iResolution.y / 8.0));

    // Lines one pixel of this layer wide.
    vec2 q = mod(p, cell);
    float line = min(q.x, q.y) < 1.0 ? 0.20 : 0.0;
    vec3 col = mix(iBackgroundColor, iPalette[4], line);

    vec2 corner = vec2(p.x, iResolution.y - p.y) / cell;
    bool on = mod(floor(iTime), 2.0) < 1.0;
    if (on && corner.x > 0.25 && corner.y > 0.25 && corner.x < 0.75 && corner.y < 0.75) {
        col = mix(iBackgroundColor, iForegroundColor, 0.32);
    }

    fragColor = vec4(col, 1.0);
}
