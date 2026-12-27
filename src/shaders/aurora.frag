// Ice, sky and water use the same viewing ray. Below the horizon the
// reflected ray is perturbed by waves with different wavelengths and speeds.
float ridge(float x, float seed) {
    vec2 p = vec2(x,seed);
    float n = 0.0, a = 0.58;
    for (int i=0; i<7; ++i) {
        n += a*abs(noise2(p)-0.52);
        p = p*2.18+vec2(0.25,3.04);
        a *= 0.57;
    }
    return n;
}

vec3 curtains(vec2 p) {
    vec3 light = vec3(0.0);
    float t = view.w*0.23;
    for (int i=0; i<3; ++i) {
        float k = float(i);
        float x = (p.x+0.15*p.y)*1.22+0.21*sin(0.86*t+k*2.24);
        float base = 0.44+0.19*k+0.125*x+0.05*sin(2.06*x-t*0.78)+0.043*music.x;
        float fold = sin(x*2.44-0.56*t+2.8*k) + 0.42*cos(x*6.4+t*0.6+0.45*k);
        float warp = x+0.23*sin(x*3.4+t*0.8+3.2*k)+0.10*cos(5.2*x+t*0.72+1.3*k);
        float edge = base+0.14*fold+0.079*noise2(vec2(warp*4.1,t*0.51+k));
        float offset = p.y-edge;
        float width = 0.227+0.123*music.y+0.153*noise2(vec2(t,k+x));
        float rays = noise2(vec2(x*73.0+fold*2.4+t,0.36*t+k));
        float detail = noise2(vec2(x*186.0+3.0*fold,0.49*t+k));
        float silk = 0.61+0.64*noise2(vec2(warp*8.2-t,0.38*t+k))+0.46*rays+0.2*detail;
        float energy = (0.61+0.39*cos(2.25*warp-0.74*t+2.6*k))*(1.0-0.27*k);
        float intensity = silk*silk*energy*(0.58+0.62*music.x);
        float elevation = max(0.0,offset)/width;
        float body = smoothstep(-0.043,0.096,offset)*exp(-elevation*1.75);
        float curtain = body+0.23*exp(-abs(offset)*20.0)+0.14*exp(-abs(offset)*5.0);
        vec3 green = vec3(0.009,1.29,0.46);
        vec3 blue = vec3(0.068,0.53,1.1);
        vec3 violet = vec3(0.58,0.014,0.82);
        vec3 bottom = mix(green,blue,0.14+0.22*k+0.22*sin(warp*2.44+1.5*k+0.34*t));
        light += mix(bottom,violet,smoothstep(0.23,0.96,elevation))*intensity*curtain;
    }
    return light;
}

vec3 mountains(vec2 p, vec3 sky) {
    vec3 mist = vec3(0.036,0.072,0.14);
    for (int i=0; i<3; ++i) {
        float k = float(i);
        float x = p.x*(1.38+0.67*k)+4.14*k;
        float peaks = ridge(x,2.37+4.18*k);
        float terrain = 0.122-0.073*k+0.127*abs(p.x+0.07*sin(x*1.7))+0.042*cos(p.x*7.7+k*1.95);
        float height = terrain + (peaks-0.27)*0.44;
        float depth = height-p.y;
        vec3 rock = vec3(0.001,0.003,0.012)*(2.4-k)+mist*0.19*sq(1.0-0.5*k);
        float snow = cloud(vec2(42.0*(p.x-0.7*p.y),5.0*p.y)+1.27*peaks);
        float frost = sat((p.y-0.11)*4.1 + snow*1.73-1.08-2.16*depth);
        rock += vec3(0.34,0.64,1.0)*frost*(1.0-k*0.48)*0.51;
        rock += mist*(0.28+0.31*sq(1.0-k*0.5))*exp(-p.y*18.0);
        sky = mix(sky,rock,smoothstep(-0.001,0.002,depth));
    }
    return sky;
}

void main() {
    vec2 uv = screen();
    uv.y += 0.224;
    vec2 p = vec2(uv.x,abs(uv.y));
    float time = view.x;
    float wave = 0.0;
    if (uv.y<0.0) {
        vec2 plane = vec2(uv.x,1.0)/(0.24-uv.y);
        float longWave = noise2(plane*vec2(4,24)+vec2(0.16,-0.82)*time);
        float shortWave = noise2(plane*vec2(20,93)+vec2(-0.39,1.14)*time);
        float ripple = noise2(plane*vec2(14,59)-time*0.49+longWave*0.85);
        wave = longWave*0.37+shortWave*0.25+ripple*0.38-0.50;
        p.x += (shortWave-0.5)*p.y*0.061;
        p.y = abs(p.y+wave*(0.04+pow(p.y,0.77)*(0.94+0.34*music.x)));
    }
    vec3 high = vec3(0.0017,0.0032,0.023);
    vec3 sky = high + vec3(0.066,0.13,0.25)*exp(-p.y*3.8);
    float haze = cloud(p*2.0+vec2(view.x*0.011,0));
    sky += vec3(0.092,0.031,0.154)*haze*haze*exp(-sq((p.x-0.62)*1.09));
    float star = stars(p,52.,0.78)+0.36*stars(p+1.8,114.,0.93)+0.12*stars(p-1.05,188.,0.71);
    sky += vec3(0.86,0.95,1.42)*star*star*(0.74+music.z);
    sky += curtains(p);
    float moon = length(p-vec2(0.86,0.498));
    sky += vec3(0.46,0.62,1.0)*exp(-10.0*moon);
    sky += vec3(1.0,0.93,0.81)*(1.0-smoothstep(0.067,0.071,moon))*
           (0.98+3.86*cloud(p*39.0));
    vec3 col = mountains(p,sky);
    if (uv.y<0.0) {
        float sparkle = exp(-abs(p.x-0.86+wave*0.21)*14.0)*pow(sat(wave+0.68),9.0);
        col *= (0.79+0.63*wave)*exp(uv.y*0.71);
        col += vec3(0.56,0.72,1.0)*sparkle*(0.82+music.z);
    }
    finish(pow(1.0-exp(-col),vec3(0.52)));
}
