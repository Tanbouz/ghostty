// Feature benchmark, enter: a magenta square in the middle if the cursor's last
// move started from the right part of the window.
//
// Benchmark: run without a frame rate cap, so that a frame is drawn while the
// cursor stops at the start of the line, as on enter. A cursor effect must
// not start from there.

void mainImage(out vec4 fragColor, in vec2 fragCoord) {
    fragColor = texture(iChannel0, fragCoord / iResolution.xy);
    vec2 d = abs(fragCoord - iResolution.xy * 0.5);
    bool rested = iPreviousCursor.x > iResolution.x * 0.3 &&
        iCurrentCursor.x < iResolution.x * 0.3;
    if (rested && max(d.x, d.y) < iResolution.y * 0.2) fragColor = vec4(1.0, 0.0, 1.0, 1.0);
}
