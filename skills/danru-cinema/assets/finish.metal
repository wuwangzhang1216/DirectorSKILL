float fh(float2 p){
    uint2 i=uint2(p);
    uint v= (i.x*22695477u) ^ (i.y*747796405u);
    v^=v>>16; v*=0x7feb352du; v^=v>>15; v*=0x846ca68bu; v^=v>>16;
    return float(v)*2.32830643654e-10;
}
kernel void trace(texture2d<half,access::write> out [[texture(0)]], constant float4 &v [[buffer(0)]],uint2 p [[thread_position_in_grid]]){
    float3 rgb=0;
    int n=int(v.w);
    float2 phase=fract(float2(fh(float2(p)),fh(float2(p.yx)+211.))+.22);
    float2 at=(float2(p)+.5-v.xy*.5)*float2(1.,-1.)/v.y;
    float r=length(at);
    for(int j=0;j<n;j++){
        float tt=(float(j)+.5)/float(n)-.5;
        float t=v.z+tt*.018;
        float2 s=fract(float2(.75487766,.56984029)*float(j)+phase);
        float2 uv=at+(s-.5)/v.y;
#ifdef MECHANISM
        // Defocus grows as the lens falls away from the focal plane.
        float off=length(at-float2(.14,.02)*(1.-smoothstep(0.,2.6,t)));
        float aperture=(.00012+.0067*smoothstep(.245,.87,off))*(1.25-.42*smoothstep(.8,3.,t));
        float phi=2.399963*float(j)+6.283*phase.x;
        float radius=sqrt(tt+.5);
        uv+=float2(cos(phi),sin(phi))*radius*aperture;
#endif
        float time=clamp(t,0.,SHOT_END);
        float3 c=shot(uv,time,time/SHOT_END);
        if(!all(isfinite(c))) c=float3(0.);
        rgb+=clamp(c,0.,55.);
    }
    out.write(half4(half3(rgb/float(n)),half(1.)),p);
}
constexpr sampler fsamp(coord::normalized, address::clamp_to_edge, filter::linear);
kernel void shrink(texture2d<half,access::sample> tex [[texture(0)]],texture2d<half,access::write> dst [[texture(1)]],uint2 p [[thread_position_in_grid]]){
    float2 dim=float2(dst.get_width(),dst.get_height());
    float2 uv=(float2(p)+.5)/dim;
    half3 blur=half3(0.);
    for(int x=-1;x<=1;x++)for(int y=-1;y<=1;y++){
        float2 offset=float2(x,y)*.42/dim;
        half w=half((2-abs(x))*(2-abs(y)))*.0625h;
        blur+=tex.sample(fsamp,uv+offset).rgb*w;
    }
    dst.write(half4(blur,1.h),p);
}
float3 fc(float3 c){
    float3 x=max(0.,c-.00052);
    float3 r=x*(2.51*x+.03)/(x*(2.43*x+.59)+.14);
    return pow(saturate(r),float3(.454545));
}
kernel void develop(device uchar4 *buff [[buffer(0)]],constant float4 &v [[buffer(1)]],
    texture2d<half,access::sample> tex [[texture(0)]],texture2d<half,access::sample> m1 [[texture(1)]],
    texture2d<half,access::sample> m2 [[texture(2)]],texture2d<half,access::sample> m3 [[texture(3)]],
    texture2d<half,access::sample> m4 [[texture(4)]],texture2d<half,access::sample> m5 [[texture(5)]],
    texture2d<half,access::sample> m6 [[texture(6)]],uint2 p [[thread_position_in_grid]]){
    float2 screen=(float2(p)+.5)/v.xy;
    float2 off=screen-.5;
    float2 pos=off*float2(v.x/v.y,1.);
    float r2=dot(pos,pos);
    float2 aberration=off*(.00019+r2*.00088);
    float3 base=float3(tex.sample(fsamp,screen).rgb);
    base.r=tex.sample(fsamp,screen-aberration).r;
    base.b=tex.sample(fsamp,screen+aberration).b;
    float3 b1=float3(m1.sample(fsamp,screen).rgb);
    float3 b2=float3(m2.sample(fsamp,screen).rgb);
    float3 b3=float3(m3.sample(fsamp,screen).rgb);
    float3 b4=float3(m4.sample(fsamp,screen).rgb);
    float3 b5=float3(m5.sample(fsamp,screen).rgb);
    float3 b6=float3(m6.sample(fsamp,screen).rgb);
    float3 bloom=.042*b1+.045*b2+.041*b3+.038*b4+.033*b5+.028*b6;
    float3 halation=float3(1.,.36,.095)*.22*max(0.,b3.r-.65);
    float3 lin=base*.89+bloom+halation;
    lin*=1.-r2*.44;
#ifdef MECHANISM
    lin*=float3(1.05,1.0,.96);
    float3 streak=0.;
    for(int i=-14;i<=14;i++){
        float2 ij=screen+float2(.009*i,0.);
        streak+=max(float3(m3.sample(fsamp,ij).rgb)-.66,0.)*.0036;
    }
    lin+=streak;
#else
    lin*=float3(.98,.992,1.);
#endif
    float3 col=fc(lin);
    float l=dot(col,float3(.2126,.7152,.0722));
    col=mix(float3(l),col, .93);
    col=(col-.31)*1.035+.316;
    float g=fh(float2(p)+floor(v.z*24.)*137.)-.5;
    float grain2=fh(float2(p.yx)+floor(v.z*24.)*383.1+3.5)-.5;
    col+=(g+grain2)*(.011+.028*l*(1.-l));
    buff[p.x+p.y*uint(v.x)]=uchar4(uchar3(saturate(col)*255.+.5),255);
}
