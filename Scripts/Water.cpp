// Optical pass over the stationary environment plate. No texture displacement.
// A periodic spectrum of travelling gravity waves provides surface normals
// and a moving refracted light field over the submerged part of the scene.
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <dispatch/dispatch.h>
#include <vector>

namespace {
constexpr int W = 1536, H = 1024, N = 288;
constexpr float tau = 6.28318530718f;
constexpr int L = 8192;
std::array<float,L> wave;
inline float sine(float angle) {
    return wave[int(angle * (L / tau)) & (L - 1)];
}
inline float unit(float a) {return std::clamp(a,0.f,1.f);}
inline float smooth(float x) {x = unit(x);return x*x*(3-2*x);}
inline float sq(float x) {return x*x;}
inline float bell(float x) {return 1/(1+x*x);}
struct V {float x,y,z;};
struct Component {float kx, kz, amplitude, rate, phase;};
struct Sea {
    std::array<Component,10> modes;
    Sea() {
        for(int i=0;i<10;i++) {
            const float k = 1.6f*std::pow(1.48f,float(i));
            const float direction = (i%2 == 0 ? 1.f : -1.f)*(.22f + .37f*std::sin(i*43.f));
            // Round to a complete number of cycles for a seamless loop.
            modes[i] = {k*std::sin(direction),k*std::cos(direction),.085f/(1+i*.12f),
                        std::round(std::sqrt(9.81f*k)*12.f/tau)*.5f,3.7f*i};
            modes[i].rate=std::max(1.f,std::round(modes[i].rate));
        }
    }
    V normal(float x, float z, float t) const {
        float dx=0,dz=0;
        for(auto w:modes) {
            float c = sine(w.kx*x+w.kz*z-w.rate*t+w.phase);
            float slope=c*w.amplitude/std::sqrt(sq(w.kx)+sq(w.kz));
            dx+=slope*w.kx; dz+=slope*w.kz;
        }
        float k=1/std::sqrt(1+dx*dx+dz*dz);
        return {-dx*k,k,-dz*k};
    }
};
struct Pixel {uint8_t r,g,b;};
static_assert(sizeof(Pixel)==3);
struct Field {
    Sea sea;
    bool night;
    float time;
    std::vector<Pixel> base, frame;
    explicit Field(bool n):night(n),base(W*H),frame(W*H){}
    void line(int row) {
        const float y=(row+.5f)/H;
        const float t=time;
        for(int col=0;col<W;col++){
            const int i=row*W+col;
            auto p=base[i];
            const float x=(col+.5f)/W;
            const float crest=.507f+.017f*sine(8*x)-.104f*std::exp(-sq((x-.82f)/.207f));
            const float horizon=.39f-.064f*std::exp(-sq((x-.805f)/.135f));
            float shimmer=0,blue=0;
            if(y>horizon-.02f && y<crest+.05f) {
                const float v=(y-horizon)/(crest-horizon);
                const float depth=1/(.3f+std::max(-.1f,v));
                const float planeX=(x-.5f)*8*depth;
                const V n=sea.normal(planeX,depth,t);
                const float alignment=sq(n.x-.10f*(x-.82f))+sq(n.z-.105f+.105f*v);
                const float facet=bell(5400*alignment);
                const float mask=smooth((v+.04f)*9)*smooth((1.1f-v)*7);
                const float lum=unit((float(p.g)+float(p.b)-110.f)/285.f);
                const float fresnel=.02f+.98f*std::pow(1-unit(.08f+.12f*v+n.z),5.f);
                shimmer=mask*(.2f+lum)*(facet*(.68f+.32f*fresnel)*93+18*n.z+12*(fresnel-.55f));
                shimmer+=bell((y-crest)*270)*10*(.6f+sine(14*x-2*t));
            }
            if(y>crest-.025f) {
                float d=y-crest;
                // Follow the light back toward the surface along oblique shafts.
                float u=x+.34f*d;
                float a=0;
                for(int j=0;j<4;j++) {
                    float h=(.8f+.4f*j)*d;
                    float q=u+.016f*sine(34*u+2*t+h)+.008f*sine(47*u-3*t+2*h);
                    float intensity=.5f+.5f*sine(q*117+2.3f*h+1.3f*sine(23*q+t));
                    a+=sq(sq(intensity))*.25f;
                }
                const float fade=smooth((d+.015f)*24)*smooth((.45f-d)*2.9f);
                const float location=bell((u-.81f)*3.6f);
                blue=fade*(a*36+6*sine(24*u-2*t))*location;
                shimmer+=fade*location*(a*6+1.8f*sine(96*u+3*t));
            } else if(night && p.b>90 && p.r>68 && y<.3f) {
                shimmer=14*sine(9*t+col+row);
            }
            const float light=night?.74f:1;
            auto clip=[](float c){return uint8_t(std::clamp(c+.5f,0.f,255.f));};
            frame[i]={clip(p.r+shimmer*light),clip(p.g+(shimmer+blue*.65f)*light),clip(p.b+(shimmer*.89f+blue)*light)};
        }
    }
};
void scanline(void *data,size_t row) {static_cast<Field*>(data)->line(int(row));}
}
int main(int argc,char**argv) {
    if(argc!=2)return 2;
    for(int i=0;i<L;i++)wave[i]=std::sin(i*(tau/L));
    Field field(atoi(argv[1])!=0);
    if(fread(field.base.data(),sizeof(Pixel),W*H,stdin)!=W*H)return 3;
    for(int f=0;f<N;f++){
        field.time=f*(tau/N);
        dispatch_apply_f(H,dispatch_get_global_queue(QOS_CLASS_UTILITY,0),&field,scanline);
        if(fwrite(field.frame.data(),sizeof(Pixel),W*H,stdout)!=W*H)return 4;
    }
}
