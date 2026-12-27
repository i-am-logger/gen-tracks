// The two cross sections of a (2,3) torus knot swap places every turn.
// Evaluate the half angle algebraically to keep the distance field seamless.
float shape(vec3 p) {
    float r = max(length(p.xy),0.00001);
    vec2 d = p.xy/r;
    float third = d.x*(4.0*d.x*d.x-3.0);
    float sin3 = d.y*(3.0-4.0*d.y*d.y);

    vec2 q = vec2(r-0.675,p.z*0.72);
    float gap = 0.291+0.022*music.y;
    float along = 0.5*(dot(q,q) + third*(q.x*q.x-q.y*q.y)) + sin3*q.x*q.y;
    float section = sqrt(abs(dot(q,q) + gap*gap-2.0*gap*sqrt(abs(along))));
    float flow = sin(dot(p,vec3(3.5,2.4,-1.0))+view.w*1.1)*sin(p.z*4.0-view.w*0.76);
    float sdf = section-0.203-0.044*music.x-0.031*flow;
    // Reduce the step size around the inner turns, where the
    // angular field grows fast relative to Cartesian distance.
    return sdf*mix(0.34,1.0,smoothstep(0.15,0.64,r));
}

vec3 normalAt(vec3 p) {
    const vec2 h = vec2(0.0014,-0.0014);
    return normalize(h.xyy*shape(p+h.xyy)+h.yyx*shape(p+h.yyx)+
                     h.yxy*shape(p+h.yxy)+h.xxx*shape(p+h.xxx));
}

vec3 enamel(vec3 n, vec3 v, vec3 pos, float occlusion) {
    vec3 r = reflect(v,n);
    float rim = 1.0-sat(-dot(n,v));
    float pigment = 0.74*rim + 0.29*r.x - 0.15*r.y + pos.y*0.18 + view.w*0.054;
    vec3 tint = 0.56+0.44*cos(TAU*(pigment+vec3(0.28,0.10,-0.11)));
    vec3 col = vec3(0.001,0.0018,0.007) + 0.068*tint*tint;
    float roof = smoothstep(0.19,0.62,r.y);
    col += vec3(0.75,0.93,1.43)*roof*(0.94-0.86*smoothstep(0.65,0.82,r.y));
    col += vec3(0.37,0.12,0.62)*(1.0-smoothstep(-0.95,-0.59,r.y));
    float ribbons = 0.32 - r.x*0.44 + 0.15*r.z;
    col += vec3(1.40,3.2,4.8)*exp(-sq((r.y-ribbons)/0.084));
    col += vec3(2.3,1.7,1.46)*exp(-sq((r.y-ribbons+0.185)/0.016));
    float fill = abs(r.x-0.58*r.z);
    col += vec3(0.18,0.50,2.0)*0.26/(0.09+sq(fill*5.5));
    col += vec3(2.3,0.52,0.34)*exp(-sq((r.y+0.6+r.x*0.25)/0.106));
    col += vec3(1.2,0.75,2.6)*exp(-sq((r.y+0.19-r.x*0.40)/0.024));
    col *= 0.22+1.40*tint;
    col += vec3(3.8,5.3,6.0)*(0.7+music.z)*
        pow(sat(dot(r,normalize(vec3(-0.5,0.7,0.75)))),40.0);
    col *= 0.19+0.81*occlusion;
    col += (0.5+0.5*tint)*vec3(0.88,1.26,2.2)*pow(rim,4.0);
    return col;
}

void main() {
    vec2 uv = screen();
    uv.y -= 0.05;
    vec2 p = uv*1.37;
    float spinTime = view.w*0.25;
    mat2 roll = spin(0.46+spinTime);
    mat2 nod = spin(0.31+0.60*sin(0.63*spinTime));
    mat2 yaw = spin(-0.26+0.4*cos(0.87*spinTime));
    vec3 ro = vec3(0.0,0.0,4.3);
    vec3 rd = normalize(vec3(p,-4.3));
    vec3 eye = ro, ray = rd;
    eye.yz = nod*eye.yz;
    ray.yz = nod*ray.yz;
    eye.xz = yaw*eye.xz;
    ray.xz = yaw*ray.xz;
    eye.xy = roll*eye.xy;
    ray.xy = roll*ray.xy;
    float b = dot(eye,ray);
    float disc = b*b-dot(eye,eye)+2.50;
    float entry = -b-sqrt(max(disc,0.0));
    float distance = entry;
    float edge = 10.0;
    float h = 1.0;
    if (disc>0.0) {
        for (int i=0; i<96; ++i) {
            h = shape(eye+ray*distance);
            edge = min(edge,h);
            if (h<0.00045 || distance>-2.0*b-entry) break;
            distance += h*0.65;
        }
    }
    vec3 col = mix(vec3(0.025,0.009,0.16),vec3(0.037,0.15,0.38),sat(uv.x*0.49+0.46));
    col *= exp(-sq(uv.y+0.19)*3.0-uv.x*uv.x*0.48);
    col += vec3(0.19,0.054,0.21)*exp(-sq(uv.y+0.47)*8.0-0.94*sq(uv.x+0.45));
    col += vec3(0.48,0.33,0.62)*exp(-abs(uv.y+0.64)*7.0-0.65*sq(uv.x));
    col *= 1.0-0.94*exp(-sq(uv.y+0.89)*28.0-1.86*sq(uv.x));
    // The blurred reflection and splash of light stay on the cyclorama.
    float floorDepth = max(uv.y+1.12,0.0);
    float pool = length(vec2(uv.x,(uv.y+0.89)*5.6));
    col += vec3(0.14,0.16,0.4)*exp(-sq(4.0*(pool-0.58-0.06*music.x)))*
        (0.08+0.64*floorDepth)*(0.68+0.3*sin(uv.x*6.0+view.w));
    col += vec3(0.42,0.46,0.89)*exp(-sq((uv.y+0.89)*12.5)-1.84*sq(uv.x))*
        (0.1+0.08*music.x)*(1.0+0.67*sin(9.0*uv.x-view.w*1.27));
    col += vec3(0.076,0.14,0.32)*exp(-40.0*edge)*(0.48+music.y);
    if (h<0.00045) {
        vec3 hit = eye+ray*distance;
        vec3 n = normalAt(hit);
        float occ = sat(shape(hit+n*0.34)*3.27);
        n.xy = n.xy*roll;
        n.xz = n.xz*yaw;
        n.yz = n.yz*nod;
        col = enamel(n,rd,hit,occ);
    }
    // Suspended drops act as tiny convex mirrors in the same lighting rig.
    for (int i=0; i<14; ++i) {
        float id = float(i);
        float phase = id*3.39 + view.w*(0.095+0.032*sin(id));
        float depth = sin(phase+1.7*id);
        float radius = 0.007 + 0.034*sq(0.5+0.5*cos(id*1.69));
        vec2 center = (1.07 + 0.34*sin(id*4.8)+0.085*music.x)*
                      vec2(1.23*cos(phase),0.68*sin(phase));
        vec2 delta = (uv-center)/radius;
        float d2 = dot(delta,delta);
        if (d2<1.0 && (h>=0.00045 || depth>0.36)) {
            vec3 n = vec3(delta,sqrt(1.0-d2));
            vec3 drop = enamel(n,rd,vec3(center,depth),1.0);
            col = mix(col,drop,sat((1.0-d2)*radius*0.4/view.z));
        }
    }
    finish(pow(1.0-exp(-col),vec3(0.54)));
}
