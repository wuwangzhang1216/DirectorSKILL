// optic. All dimensions in lens radii. +z towards camera.
constant float etau=6.28318530718;
constant float3 ecool=float3(.42,.73,1.);
constant float3 egold=float3(1.,.57,.24);
constant float3 ered=float3(1.,.038,.006);
float ehash(float2 v){
    float3 p=fract(v.xyx*float3(.1031,.1030,.0973));
    p+=dot(p,p.yzx+33.33);
    return fract((p.x+p.y)*p.z);
}
float enoise(float2 v){
    float2 ip=floor(v),f=fract(v); f=f*f*(3.-2.*f);
    return mix(mix(ehash(ip),ehash(ip+float2(1,0)),f.x),mix(ehash(ip+float2(0,1)),ehash(ip+1.),f.x),f.y);
}
float2 erot(float2 p,float a){ float2 d=float2(cos(a),sin(a));return float2(dot(p,float2(d.x,-d.y)),dot(p,d.yx)); }
float ev(float x,float w){return exp2(-x*x/(w*w));}
float ebox(float2 p,float2 b,float r){
    float2 q=abs(p)-b+r;
    return length(max(q,float2(0)))+min(max(q.x,q.y),0.)-r;
}
float elight(float3 r,float3 d,float2 wh, float blur){
    d=normalize(d);float3 x=normalize(cross(d,float3(0,1,0)));
    float2 p=float2(dot(x,r),dot(cross(x,d),r));
    float box=ebox(p,wh,min(wh.x,wh.y)*.37);
    return max(0.,dot(d,r))*(1.-smoothstep(-blur,blur,box));
}
float3 eenv(float3 r,float b,float t){
    float3 l=float3(.003,.006,.011);
    l+=ecool*(.065+.14*b)*smoothstep(.2,.93,r.y-.3*r.x);
    l+=float3(.68,.86,1.)*(3.1*elight(r,float3(-.60,.68,.55),float2(.40,.043),b)+
        1.15*elight(r,float3(-.60,.55,.58),float2(.4,.015),b*.8));
    l+=ecool*1.5*elight(r,float3(-.89,-.35,.14),float2(.04,.43),b);
    l+=float3(.87,.94,1.)*4.*elight(r,float3(.93,.16,.12+t*.05),float2(.024,.32),b);
    l+=egold*.45*elight(r,float3(.76,-.64,.11),float2(.18,.060),b);
    l+=float3(.15,.23,.32)*elight(r,float3(.80,.12,.68),float2(.55,.48),b+.25);
    l+=ecool*.18*elight(r,float3(.11,-.85,.31),float2(.27,.035),b);
    l+=.33*ered*elight(r,float3(.32,-.7,.54),float2(.34,.051),b+.12)*smoothstep(1.7,2.6,t);
    return l;
}
float3 elens(float2 p,float3 D, float t,float z){
    float2 q=p/(.54*z);
    float d=min(dot(q,q),1.);
    float3 N=normalize(float3(q*.54,sqrt(max(.01,1.-.29*d))));
    float3 R=reflect(D,N);
    float3 l=eenv(R,.045,t)*.13;
    l+=ecool*.17*elight(R,float3(.26,.2,.92),float2(.19,.052),.035);
    l+=float3(.22,.4,.54)*.37*elight(R,float3(-.11,.85,.21),float2(.5,.03),.08);
    float arc=length(q+float2(.19,-.15))-.79;
    l+=float3(.18,.48,.86)*(.23*ev(arc,.014)+.075*ev(arc,.067))*max(0.,dot(q,float2(.32,-.8)));
    l+=float3(.44,.18,.05)*.12*ev(arc+.052,.023)*max(0.,-q.y);
    return l;
}
float3 ecore(float2 p,float3 D,float t,float flick){
    float r=length(p);
    float a=atan2(p.y,p.x)/etau+.5;
    float3 col=float3(.002,.004,.008);
    float k=clamp(r/.26,0.,1.);
    float h=enoise(float2(511.*a+sin(44.*r+8.*a),r*6.));
    float grain=enoise(float2(1264.*a+h*2.,38.*r));
    float strand=h*.7+grain*.32;
    float stem=.098+strand*.07;
    float iris=smoothstep(stem-.033,stem+.001,r)*(1.-smoothstep(.26,.35,r));
    float grid=abs(fract((a-.031*t)*92.)-.5);
    float organ=pow(strand,3.)*(.65+1.34*ev(r-.162,.053))+.016;
    float3 fiber=mix(float3(.06,.34,.46),ered*3.2,flick);
    col+=iris*organ*fiber;
    col+=ecool*.067*ev(r-.25,.02)*grain;
    col+=float3(.89,.96,1.)*(1.-flick)*(.3*ev(r-.267,.002)+.75*ev(r-.264,.001));
    col+=flick*ered*(.22*ev(r-.188,.071)+.56*ev(r-.204,.003)*grain);
    col+=flick*ered*(.34*ev(r-.273,.016)+3.6*ev(r-.272,.002)*(.31+grain)+2.6*ev(r-.105,.004));
    col+=ev(r-.268,.011)*smoothstep(.325,.34,grid)*fiber;
    float ring=length(p*float2(.985,1.))-.102;
    float3 redhot=mix(ered,float3(1.,.36,.068),.22);
    col+=redhot*flick*(2.2*ev(ring,.0024)+1.95*ev(r-.096,.001)+.76*ev(r-.128,.014)*strand);
    float pupil=smoothstep(.109,.098,r);
    col=mix(col,float3(.0009,.0016,.0038)+redhot*flick*(.04*ev(r-.07,.043)+.23*ev(r-.051,.002)+.39*ev(r-.046,.0007)),pupil);
    float2 pin=p+float2(.002,0.);
    col+=flick*(ered*(.56*ev(r,.043)+.29*ev(pin.y,.0018)*ev(pin.x,.2))+float3(22,3.,.4)*ev(r,.012));
    col+=elens(p,D,t,.60)*(.47+.03*flick);
    return col;
}
float3 eblade(float2 p,float3 D,float rad,float t,float shutter){
    float r=length(p);
    float a=atan2(p.y,p.x)/etau+.5;
    float bend=sqrt(max(0.,r*r-rad*rad));
    float local=fract(12.*(a-.095*shutter+.24*bend)+.13);
    float lines=abs(sin(609.*bend+sin(a*etau*12.)*6.));
    float h=ev(local-.023,.006)+.44*ev(local-.05,.004);
    float3 col=mix(float3(.013,.015,.021),float3(.025,.038,.046),local);
    col*=.57+.34*lines+.6*enoise(p*53.)+.4*enoise(p*312.);
    float2 side=normalize(p+float2(.0001));
    float3 N=normalize(float3(side.y,-side.x,5.));
    col+=eenv(reflect(D,N),.22,t)*.064;
    col*=.30+.67*smoothstep(.0,.44,local);
    col+=ecool*h*.15*(.5+.5*side.y);
    col*=.44+.56*smoothstep(0.,.135,abs(local-.96));
    col+=float3(.24,.30,.34)*ev(local-.962,.009)*(.27+.7*side.y*side.y);
    col+=float3(.22,.32,.42)*.38*ev(r-rad,.0026);
    col+=ered*.19*smoothstep(1.9,2.54,t)*ev(r-rad,.052);
    return col;
}
// Intersect bevelled annular housings at different depths. Microgeometry is in tangential coordinates.
float3 ering(float2 p,float3 D,float t,float lo,float hi,int i,float spin,float wake){
    float r=length(p);
    float dr=min(r-lo,hi-r);
    float w=hi-lo;
    float u=(r-lo)/w;
    float2 unit=p/max(r,.001);
    float a=atan2(p.y,p.x)/etau+.5+spin;
    float x=(r-(lo+hi)*.5);
    float bevel=min(.006,w*.18);
    float3 rd=float3(unit,0),tang=float3(-unit.y,unit.x,0);
    float radial=(1.-smoothstep(0.,bevel,dr))*sign(x);
    float rough=.067;
    float br=enoise(float2(r*1420.,a*13.));
    float dust=enoise(p*441.);
    float level=.41;
    float3 tint=float3(.73,.82,.94);
    float3 lit=0.;
    float ao=.28+.72*smoothstep(.00005,bevel*1.2,dr);
    float side=0.;
    float n=24.;
    if(i==1 || i==5 || i==8) n=64.;
    if(i==6) n=10.;
    if(i==10) n=40.;
    float2 q=float2((fract(a*n)-.5)*r*etau/n,x);
    float l=r*etau/n;
    float random=ehash(float2(floor(a*n),float(i)));
    if(i==0 || i==3 || i==7 || i==11){
        level=(i==0 || i==7)?.81:.42;
        rough=.042;
        if(i==7) tint=egold;
        radial+=.31*sin(u*3.15+1.75);
        level*=1.-.83*ev(u-.25,.03)-.62*ev(u-.7,.03);
        if(i==0) lit+=wake*ered*(.26*ev(u-.12,.25)+2.2*ev(u-.14,.047));
    }else if(i==1 || i==8){
        float fine=fract(a*n*4.);
        side+=.6*cos(fine*etau);
        level=.24;
        level*=.34+.66*smoothstep(.1,.21,fine);
        lit+=ecool*max(0.,1.-wake)*ev(u-.61,.122)*(.18+.82*step(.68,fine));
        if(i==1) lit+=ered*wake*ev(u-.68,.32)*(.24+step(.25,fine)*1.8);
    }else if(i==2 || i==9){
        n=i==2 ? 32.:60.;
        float b=(fract(a*n)-.5);
        float2 z=float2(b*r*etau/n,x);
        float notch=ebox(z,float2(r*2.8/n,w*.346),.0038);
        float2 sub=float2(z.x*.9,z.y);
        level=.52;
        if(notch<0.){
            float grooves=fract((z.x+w*.5)*160.);
            level=.095*(.1+.9*step(.43,grooves));
            side+=.46*cos(grooves*etau);
            ao*=.3+.7*smoothstep(0.,.007,-notch);
        }
        radial+=.77*ev(notch,.0024)*sign(x);
        side+=.5*ev(notch,.003)*sign(z.x);
    }else if(i==4 || i==10){
        level=.42;
        float3 shift=float3(.12,.13,.14)*random;
        tint=tint-.025+shift;
        float2 tile=float2(l*.476,w*.455);
        float slot=ebox(q,tile,.007);
        if(slot>0.) level=.05;
        radial+=.76*ev(slot,.004)*sign(x);
        side+=.78*ev(slot,.004)*sign(q.x);
        float2 h=float2(abs(q.x)-l*.355,x+.003);
        float bolt=length(h)-min(w*.142,.009);
        if(bolt<.003){
            float ang=atan2(h.y,h.x)+random*.24;
            level*=.13+.8*ev(bolt,.0018)+.9*step(.004,length(h));
            float hex=length(h)*cos(fract(ang*6./etau)*1.047-.524)-.0037;
            if(hex<0.)level=.018;
            radial+=sin(ang)*ev(bolt,.003)*.8;
            side+=cos(ang)*ev(bolt,.003)*.85;
        }
        if(abs(q.x)<l*.255 && abs(x)<w*.25){
            float eta=fract((q.x+.024)*225.);
            float bin=ehash(float2(floor((q.x+.024)*225.),random));
            level+=.35*step(.28,eta)*step(.18,bin)*step(abs(x),.007+bin*.006);
            if(i==4 && random>.8)lit+=egold*ev(x,.0015)*.67;
        }
    }else if(i==5){
        level=.15;
        float mask=smoothstep(.0,.06,.47-abs(q.x)/l);
        float pulse=pow(max(0.,cos(3.*etau*a+t*1.2)),6.);
        lit+=mix(ecool,ered,wake)*mask*(5.*pulse+.25)*ev(u-.45,.13);
        level*=mask; radial+=.45*sin(etau*u);
    }else if(i==6){
        float slot=ebox(q,float2(l*.489,w*.467),.016);
        float band=abs(x+.028+sin(q.x*4.5)*.024);
        float b=length(float2(abs(q.x)-l*.415,x-.023));
        level=.29;
        if(slot>0.)level=.02;
        radial+=.63*ev(slot,.009)*sign(x);
        side+=.60*ev(slot,.007)*sign(q.x);
        level*=1.-.8*ev(band-.037,.003);
        if(b<.021){
            level=.16+ev(b-.016,.002)*.8;
            if(b<.008)level=.034;
            radial+=.78*ev(b-.016,.003);
        }
        rough=.24;
        float2 dd=q-float2(-.017,.004);
        float diag=ebox(dd,float2(.115,.034),.005);
        if(diag<.0){
            level=.18;
            if(random>.63){
                float cells=fract(dd.x*38.);
                lit+=ecool*ev(dd.y,.0012)*(.01+step(.23,cells))*1.1;
            }
        }
        side+=.57*ev(diag,.004)*sign(dd.x);
        radial+=.58*ev(diag,.004)*sign(dd.y);
        side+=.24*sin(q.x*2.);
    }else{
        float h=fract((r-.07)*33.);
        level=.235*(.48+br);
        radial+=.74*cos(h*etau);
        side+=.53*sin(a*etau*23.);
    }
    rough+=.16*br+.056*dust;
    float3 N=normalize(float3(0,0,1)+rd*(radial+.11*(br-.5)) +tang*(side+.047*(dust-.5)));
    float3 R=reflect(D,N);
    float3 lgt=eenv(R,rough,t)*.87+ecool*.04*(1.+dot(N,normalize(float3(-.5,.8,.2))));
    float sheen=.49+.6*br+.24*dust;
    float color=1.+.36*cos(3.*atan2(p.y,p.x)+.12*t);
    float reflections=(.7+.29*sin(16.*unit.x+7.*unit.y+.12*t));
    float3 outc=lgt*tint*level*ao*sheen*color*reflections;
    outc+=wake*ered*(.28*ev(r-.473,.078)+.04*ev(r-.70,.14))*(.35+.56*br);
    return lit+outc;
}
float3 eye(float2 uv,float t){
    float k=clamp(t/3.5,0.,1.);
    float tilt=1.-smoothstep(.01,1.06,k);
    float2 focal=uv;
    float dd=dot(uv,uv);
    focal*=1.+dd*.068;
    float z=2.70-1.08*k+.055*sin(4.*k);
    float3 cam=float3(1.22*tilt-.047*sin(3.*k),.22*tilt,z);
    float3 target=float3(-.42*tilt,-.135*tilt,0.);
    float3 forward=normalize(target-cam);
    float3 X=normalize(cross(forward,float3(0,1,0)));
    float3 Y=normalize(cross(X,forward));
    float2 rot=erot(focal,.077-.20*k);
    float3 D=normalize(forward+rot.x*X+rot.y*Y);
    float shutter=smoothstep(.26,1.81,t)*.63+.37*smoothstep(1.88,2.41,t);
    float flash=ev(t-2.32,.068);
    float flick=clamp(smoothstep(1.92,2.35,t)*(.96+.018*sin(t*68.))+.26*ev(t-2.06,.021),0.,1.);
    float wake=flick+.28*flash;
    float3 col=float3(0);
    float radius=0.;
    bool hit=false;
    float spin=.094*shutter+.04*t;
    float2 p=float2(0.);
    float hitZ=0.;
    float radii[14]={.503,.542,.608,.687,.709,.788,.824,1.038,1.066,1.14,1.316,1.493,1.60,24.0};
    float depths[13]={.008,.041,.014,.078,.062,.039,.121,.165,.136,.208,.301,.278,.425};
    // Foreground housings occult the recessed mechanisms.
    for(int i=12;i>=0;i--){
        float z0=depths[i];
        float2 q=cam.xy+D.xy*((z0-cam.z)/D.z);
        float r=length(q),lo=radii[i],hi=radii[i+1];
        if(r<lo)continue;
        if(r>hi+.1)continue;
        float ang=(i==4 || i==3 || i==1 || i==8 || i==11)?spin*(i==4?-.94:.23): (i==6 || i==9 ? .045*shutter:-.014*t);
        float tall=0.;
        if(r>hi){tall=r-hi;q*=((hi-.005)/r);}
        p=q;
        col=ering(p,D,t,lo,hi,i,ang,wake)*mix(1.,.25,smoothstep(0.,.035,tall));
        hit=true;hitZ=z0;radius=r;break;
    }
    if(!hit){
        float2 q=cam.xy+D.xy*((-.078-cam.z)/D.z);
        float2 lens=cam.xy+D.xy*((.008-cam.z)/D.z);
        q*=1.-.081*dot(lens,lens);
        float r=length(q);float a=atan2(q.y,q.x);
        float rad=.004+.32*shutter;
        float aperture=rad/cos((fract(a/etau*12.+.24-1.14*shutter)-.5)*.5236);
        float2 center=cam.xy+D.xy*((-.177-cam.z)/D.z);
        float3 iris=ecore(center,D,t,wake);
        float3 plate=eblade(q,D,rad,t,shutter);
        float rim=length(lens);
        col=mix(iris,plate,smoothstep(-.0012,.0012,r-aperture));
        col*=.13+.87*(1.-smoothstep(.372,.501,rim));
        col+=elens(lens,D,t,1.)*(.54+tilt);
        col+=ecool*(.047*ev(rim-.481,.002)+.087*ev(rim-.496,.0016)+.032*ev(rim-.487,.012));
        col+=egold*.1*ev(rim-.498,.004)*smoothstep(.40,.48,lens.y);
        col+=ered*wake*.12*ev(rim-.504,.057);
        p=lens;radius=rim;
    }
    float dust=ehash(floor(p*710.));
    col+=smoothstep(.9983,1.,dust)*.096*ecool;
    float2 glint=cam.xy+D.xy*((-.176-cam.z)/D.z);
    float fl=.41*ev(glint.y,.004)*ev(glint.x,.7)+.17*ev(glint.y,.023)*ev(glint.x,1.1)+.50*ev(length(glint),.29);
    col+=ered*(fl*(.118*flick+1.4*flash));
    float inner=1.-smoothstep(.61,1.71,radius);
    float edge=clamp(1.-dd*.84,0.,1.);
    float gal=.11*ev(length(uv-float2(-.39,.41)),.30)*(.5+tilt);
    col=col*(.48+.52*inner)*edge*(.69+.44*smoothstep(0.,1.3,t));
    col+=ecool*gal;
    return col*mix(.02,1.,smoothstep(.0,.43,t));
}
