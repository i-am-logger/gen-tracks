// A thin, differentially rotating disc. Integrate its emissivity at the
// intersections on the near side and at the two lensed images of the far side.
vec3 plasma(float radius, vec2 dir, float spread) {
    float falloff = smoothstep(0.71,0.86,radius)*(1.0-smoothstep(1.3,3.55,radius));
    float heat = sat(1.16/(radius+0.2));
    vec2 flow = spin(log(radius)*3.7-view.w*0.64+0.31*sin(view.w*0.92+radius*3.9))*dir;
    vec2 phase = vec2(radius*14.0,2.3*sin(view.w*0.12))+flow*vec2(0.82,4.3);
    float strand = cloud(phase+1.2*noise2(phase*0.76));
    strand += 0.58*(cloud(flow*8.0+phase*1.38)-0.5);
    float filament = noise2(phase*vec2(5.2,1.0)+strand*1.8);
    float fine = noise2(phase*vec2(15.0,4.0)+filament);
    float lines = mix(fine,0.5,sat(spread*70.0))*0.29+
                  mix(filament,0.5,sat(spread*28.0))*0.65;
    float power = exp2((strand-0.5)*4.2+(lines-0.45)*2.2);
    float beaming = 0.8-0.63*dir.x;
    vec3 red = vec3(1.0,0.075,0.025);
    vec3 gold = vec3(3.8,1.79,0.73);
    return mix(red,gold,sq(heat)*power/(0.65+power))*power*
           falloff*heat*heat*beaming*(0.74+0.45*music.y);
}

void main() {
    vec2 p = screen();
    p.y -= 0.036;
    p = spin(-0.18+0.037*sin(view.x*0.19))*p;
    float b = max(0.0001,length(p));
    vec2 ray = p/b;
    float horizon = 0.412+0.016*music.x+0.005*music.w;
    float tilt = 0.108+0.024*sin(view.x*0.27);
    float rim = b-horizon;
    float outside = smoothstep(-0.001,0.003,rim);
    float around = horizon/b;
    vec2 sky = p - ray*(0.81*horizon*around)+vec2(0.17*sin(0.049*view.x),0.03*cos(view.x*0.073));
    float haze = cloud(sky*2.8);
    float milky = exp(-sq((sky.x+sky.y*1.44+0.36*haze)/1.18));
    float dust = pow(max(haze,0.0),3.0)*(0.19+milky*1.45)*cloud(sky*14.0+2.0);
    vec3 col = vec3(0.00038,0.00068,0.0026)+dust*vec3(0.047,0.119,0.41);
    float star = stars(sky,43.,0.79) + stars(sky+7.,107.,0.91)*0.48;
    col += star*star*vec3(1.15,1.31,1.7)*(0.78+music.z);
    col *= outside;

    // Approximate first-order light bending in the ray's orbital plane.
    // The sign of the angle selects the visible side of the plane.
    float denom = inversesqrt(tilt*tilt+ray.y*ray.y);
    float sn = tilt*denom, cs = -ray.y*denom;
    float nearR = b/max(0.001,sn+0.217*around*sq(1.0-cs));
    float backR = b/max(0.001,-sn+0.217*around*sq(1.0+cs));
    float nearSpread = fwidth(nearR);
    float backSpread = fwidth(backR);
    vec2 dir = vec2(ray.x*sn,cs);
    if (backR<4.2 && outside>0.0)
        col += plasma(backR,-dir,backSpread)*0.67*outside;
    vec3 fire = vec3(1.45,0.42,0.086);
    float ring = abs(rim);
    col += fire*(0.46*exp(-ring*104.)+1.8*exp(-ring*490.))*
        (1.1-0.48*ray.x)*(0.73+0.52*music.x);
    col += vec3(0.55,0.119,0.022)*exp(-ring*8.5)*(0.12+0.88*outside);
    if (nearR<4.2) {
        float visibleSide = mix(outside,1.0,smoothstep(0.0,0.53,cs));
        col += plasma(nearR,dir,nearSpread)*visibleSide;
    }
    float height = p.y+0.093+0.044*abs(p.x);
    float flare = exp(-abs(height)*5.4) + 0.28*exp(-abs(height)*19.);
    col += (0.08+0.085*music.x+0.1*music.w)*vec3(1.0,0.25,0.041)*flare*
           (0.04+0.96*outside)*(1.0-0.42*p.x);
    col += vec3(0.052,0.009,0.002)*exp(-ring*2.6)*outside;
    float cloudlet = cloud(p*vec2(9.0,23.0)+2.7*haze+vec2(9.0*sin(0.056*view.w),0.0));
    float gas = sq(cloudlet)*exp(-abs(height)*7.0)*(1.0-0.38*p.x);
    col += vec3(1.52,0.25,0.04)*gas*(0.49+music.x*0.46);
    col *= 0.01+0.99*smoothstep(-0.09,0.024,max(rim,0.046-abs(height)*1.24));
    float glint = pow(0.5+0.5*cos(8.0*ray.x-3.2*ray.y+view.w*1.53),16.0);
    col += (0.17+glint*(0.56+music.w))*fire*exp(-ring*60.0);
    float flareX = p.x+0.54;
    float flareY = height-0.032;
    col += vec3(1.49,0.43,0.09)*(0.52+music.x+music.w)*
        (exp(-length(vec2(flareX*6.9,flareY*9.8))) + 0.23*exp(-abs(flareY)*207.0-abs(flareX)*1.7));
    finish(pow(1.0-exp(-col),vec3(0.51)));
}
