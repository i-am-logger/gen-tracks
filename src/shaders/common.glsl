#version 440
// Shared Qt Quick material contract. Both clocks stop when playback stops.
layout(location = 0) in vec2 qt_TexCoord0;
layout(location = 0) out vec4 fragColor;
layout(std140, binding = 0) uniform buf {
    mat4 qt_Matrix;
    float qt_Opacity;
    vec4 view;   // seconds, aspect ratio, reciprocal height, integrated travel
    vec4 music;  // sub / bass, midrange, air, positive bass transient
};

const float PI = 3.14159265;
const float TAU = 6.28318531;

float sat(float x) { return clamp(x, 0.0, 1.0); }
float sq(float x) { return x*x; }
vec2 screen() { return (qt_TexCoord0 - 0.5)*vec2(2.0*view.y, -2.0); }
mat2 spin(float a) {
    float s = sin(a), c = cos(a);
    return mat2(c, s, -s, c);
}
float hash21(vec2 p) {
    vec3 q = fract(p.xyx*vec3(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yzx+33.33);
    return fract((q.x+q.y)*q.z);
}
float noise2(vec2 p) {
    vec2 cell = floor(p), t = fract(p);
    t = t*t*(3.0-2.0*t);
    return mix(mix(hash21(cell), hash21(cell+vec2(1,0)), t.x),
               mix(hash21(cell+vec2(0,1)), hash21(cell+1.0), t.x), t.y);
}
float cloud(vec2 p) {
    const mat2 twist = mat2(1.6,1.2,-1.2,1.6);
    float n = 0.0, weight = 0.52;
    for (int i = 0; i < 5; ++i) {
        n += weight*noise2(p);
        p = twist*p + 3.23;
        weight *= 0.5;
    }
    return n;
}
// Sparse stars with a bright core, soft halo and randomized twinkle.
float stars(vec2 p, float scale, float density) {
    vec2 c = floor(p*scale);
    float a = hash21(c);
    vec2 d = fract(p*scale)-0.15-0.7*vec2(hash21(c+0.4),hash21(c+17.0));
    float light = sq(sat((a-density)/(1.0-density)));
    float r = dot(d,d)*sq(0.5/(scale*max(view.z, 0.00068)));
    return light*(exp(-r*1.55) + 0.09*exp(-r*0.052))*
        (0.76+0.24*cos(a*245.0+view.x*1.65));
}
void finish(vec3 color) {
    // Shared soft vignette plus a fraction of a display code to break up banding.
    vec2 edge = 2.0*qt_TexCoord0-1.0;
    color *= 1.0 - 0.22*dot(edge, edge);
    color += (hash21(gl_FragCoord.xy)-0.5)/205.0;
    fragColor = vec4(clamp(color, 0.0, 1.0), 1.0)*qt_Opacity;
}
