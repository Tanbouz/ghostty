// Feature benchmark, dots: rows of small dots that drift over the layers below
// (iChannel0), every other row the other way.
//
// Benchmark: the motion layer, run as `background:true,fps:15`, at full size. It
// should run 15 to 17 times a second whatever the terminal does. The dots are
// sharp, which shows that a background without `downscale` isn't enlarged.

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
    vec2 p = sceneCoord(fragCoord);
    float gap = iResolution.y / 16.0;
    float way = mod(floor(p.y / gap), 2.0) < 1.0 ? 1.0 : -1.0;
    p.x -= way * iTime * gap * 0.5;

    float d = length(mod(p, gap) - gap * 0.5) - iResolution.y * 0.002;
    float dot_ink = 0.45 * smoothstep(0.7, -0.7, d);
    fragColor = vec4(mix(below(fragCoord), iForegroundColor, dot_ink), 1.0);
}
