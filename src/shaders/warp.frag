// A light train inside an octagonal tunnel. Each layer intersects the
// same camera ray so that the rails, lights and ribs move in perspective.
float tube(vec2 p) {
    vec2 a = abs(p);
    return max(max(a.x,a.y),dot(a,vec2(0.70710678)));
}

float line(float d, float width) {
    return exp(-abs(d)/width);
}

vec3 lamps(vec2 p, float shift) {
    float side = 0.5 + 0.5*sin(shift+2.5*p.x-0.63*p.y);
    return mix(vec3(0.018,0.63,1.0),vec3(1.0,0.008,0.19),smoothstep(0.26,0.74,side));
}

vec3 tunnel(vec2 p, float dist, float run) {
    float z = dist+run;
    float angle = atan(p.y,p.x)/TAU;
    float sector = angle*8.0;
    float bevel = abs(fract(sector+0.5)-0.5);
    float row = mod(z,1.35)-0.675;
    float column = floor(z/1.35);
    vec3 paint = lamps(p,0.8*sin(0.19*view.w));
    // Inlaid plates, struts, gasket seams, light piping.
    float tile = hash21(vec2(floor(sector*12.0),column));
    vec2 grooves = abs(fract(vec2(sector*12.0,z/0.45))-0.5);
    float trim = 1.0-smoothstep(0.43,0.499,max(grooves.x,grooves.y));
    float grit = noise2(vec2(sector*134.0,z*2.3));
    vec3 col = vec3(0.004,0.001,0.019)+vec3(0.021,0.016,0.069)*grit*trim;
    col += paint*(0.024+0.21*tile)*trim*line(row,0.27);
    float rail = line(bevel-0.4,0.0045)+0.62*line(bevel-0.421,0.002);
    float lamp = line(row,0.024)*smoothstep(0.065,0.11,bevel);
    col += paint*(0.36*line(bevel-0.41,0.053)+0.9*line(row,0.076));
    col += (paint+0.056)*(rail+lamp)*(3.6+1.7*music.y);
    col += (paint+0.3)*line(row-0.075,0.007)*2.4;
    // Overhead paths of staggered running lights.
    float dash = max(0.0,1.0-7.3*abs(row+0.25));
    float flicker = hash21(vec2(floor(sector*15.0),floor(z*3.0)));
    col += vec3(1.0,0.53,0.41)*dash*12.0*line(bevel-0.025,0.0065);
    col += (paint+0.081)*sq(flicker)*trim*line(grooves.x,0.109)*0.55;
    return col;
}

void main() {
    vec2 q = screen();
    float now = view.w;
    vec2 focus = vec2(0.19*sin(0.44*now),0.04+0.08*cos(0.31*now));
    vec2 p = spin(0.169*sin(0.35*now)+0.071*cos(0.24*now))*(q-focus);
    float lens = 1.48-0.075*music.x;
    float travel = now*1.93;
    float r = max(tube(p),0.0001);
    float wall = lens/r;
    float floorPlane = lens*0.57/max(-p.y,0.0001);
    float dist = min(wall,floorPlane);
    float ripple = 0.0;
    vec2 uv = p/r;
    vec3 col;
    if (wall<=floorPlane) {
        col = tunnel(uv,min(48.0,wall),travel);
    } else {
        float x = p.x*floorPlane/lens;
        float z = min(54.0,floorPlane)+travel;
        float noise = noise2(vec2(x*74.0,z*44.0))*0.45 + noise2(vec2(x*27.0,z*18.0))*0.45;
        // The wet road reflects the opposite wall and light rails.
        ripple = noise-0.45;
        vec2 rp = vec2(p.x,-p.y)+0.138*ripple;
        float rw = max(0.0001,tube(rp));
        col = tunnel(rp/rw,min(48.0,lens/rw),travel)*(0.027+0.078*noise);
        vec3 paint = lamps(vec2(1.5*x,0),0.8*sin(0.19*now));
        float lanes = abs(x);
        float arc = line(lanes-0.72,0.008)+line(lanes-0.79,0.015)+0.51*line(lanes-0.39,0.005);
        col += paint*line(lanes-0.78,0.12)*(0.45+noise);
        col += (paint+0.08)*arc*5.5;
        col += paint*line(lanes-0.48,0.18)*noise*0.23;
        col *= 0.82+0.36*noise;
    }
    // Light gates move independently from the wall to give a parallax cue.
    for (int i=0; i<8; ++i) {
        float hop = float(i)+1.0-fract(travel/2.7);
        float distance = hop*2.7;
        float gate = r*distance/lens;
        float d = gate-0.785;
        if (d<0.30 && distance<dist+0.32) {
            float cut = smoothstep(-0.57,-0.55,p.y*distance/lens)*(1.0-smoothstep(0.03,0.27,d));
            vec3 light = lamps(uv,1.2+0.56*cos(distance+travel));
            float power = (0.56+0.86*music.x+0.4*music.w)*cut*exp(-distance*0.132);
            col += (light+0.062)*power*(line(d,0.011)*7.6+line(d,0.085)*1.14);
            col += light*power*line(d+0.045,0.003)*2.9;
        }
        if (floorPlane<wall && distance>dist) {
            vec2 reflection = vec2(p.x,-p.y)*distance/lens-vec2(0.0,1.14)+0.17*ripple;
            float offset = tube(reflection)-0.785;
            float shine = line(offset,0.055)*0.67+line(offset,0.155)*0.32;
            col += lamps(reflection/0.785,1.2+0.56*cos(distance+travel))*
                   shine*exp(-distance*0.14)*(0.52+ripple);
        }
    }
    // Slower sparks travel through the interior.
    float a = atan(p.y,p.x)/TAU;
    float seed = hash21(vec2(floor(a*235.0),3.1));
    float span = fract(a*235.0);
    float trails = line(span-0.5,0.09)*line(fract(0.8*seed/r+1.12*now+seed*4.0)-0.5,0.068);
    col += lamps(uv,2.4)*sq(seed)*trails*(1.35+music.z*4.4);
    vec3 mist = vec3(0.134,0.031,0.39)+vec3(0.45,0.31,0.72)*exp(-5.3*r);
    col = mix(mist,col,exp(-0.069*dist));
    col += vec3(0.45,0.69,1.0)*exp(-abs(p.y)*40.-abs(p.x)*2.5)*(0.7+music.x);
    col += vec3(1.2,1.45,1.78)*exp(-14.0*r)*(1.6+music.w);
    finish(pow(1.0-exp(-col),vec3(0.62)));
}
