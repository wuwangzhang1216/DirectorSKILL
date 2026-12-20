// The last biosphere. Units are the radius of the glass.
float wH(float2 p){
    uint2 x=as_type<uint2>(int2(p));
    uint v=(x.x*1597334677u)^(x.y*3812015801u);
    v^=v>>16; v*=0x7feb352du; v^=v>>15; v*=0x846ca68bu; v^=v>>16;
    return float(v)*2.32830643654e-10;
}
float wN(float2 p){
    float2 i=floor(p),f=fract(p);f=f*f*(3.-2.*f);
    return mix(mix(wH(i),wH(i+float2(1,0)),f.x),mix(wH(i+float2(0,1)),wH(i+1.),f.x),f.y);
}
float wF(float2 p){
    float f=0.,a=.514;
    for(int i=0;i<5;i++){f+=a*wN(p); p=float2(1.61*p.x-1.28*p.y,1.28*p.x+1.61*p.y)+10.2; a*=.5;}
    return f;
}
float2 wRot(float2 p,float a){float c=cos(a),s=sin(a);return float2(c*p.x-s*p.y,s*p.x+c*p.y);}
float wPow(float a,float b){return pow(max(a,.000001),b);}
float wL(float v,float step,float aa) {return 1.-smoothstep(step,step+aa,abs(v));}
float3 wSun(){return normalize(float3(.55,.15,.83));}
float3 wHaze(float3 dir){
    float sun=max(dot(dir,wSun()),0.);
    return float3(.151,.181,.23)+float3(1.,.54,.19)*(.28*wPow(sun,7.)+1.0*wPow(sun,42.)+1.1*wPow(sun,135.));
}
float3 wSky(float3 dir, float elev, float dt, float tm){
    float3 h=wHaze(dir);
    float3 light=normalize(float3(wSun().x,.065-dt,wSun().z));
    float disk=length(dir-light);
    float3 sunrays=float3(1.,.425,.099)*(49.*wL(disk,.022,.001)+3.1*exp(-disk*32.)+1.3*exp(-disk*10.));
    float sun=max(dot(dir,wSun()),0.);
    float3 col=mix(h,float3(.048,.097,.17),1.-exp(-4.*max(0.,elev)));
    // Multilevel canopies of vapor seen edge-on at the terminator.
    float2 p=dir.xz/(.11+max(elev,0.));
    float cl=wF(p*2.6+float2(.02*tm,.5))*.77+wN(p*.83)*.23;
    float mask=smoothstep(.39,.7,cl)*smoothstep(.015,.21,elev);
    float3 dark=float3(.07,.09,.135)+float3(1.,.55,.26)*wPow(sun,6.)*.12;
    col=mix(col,dark,mask*.98)+float3(1.,.52,.16)*wL(cl-.53,.013,.055)*mask*wPow(sun,9.)*.8;
    float high=wF(p*float2(2.,6.)+float2(tm*.04,4.));
    col+=sunrays*(1.-mask*.96);
    float cloud=wF(float2(atan2(dir.x,dir.z)*3.4,elev*24.)+float2(tm*.027,.02));
    float density=smoothstep(.36,.75,cloud)*smoothstep(.017,.07,elev);
    col=mix(col,float3(.062,.081,.118)+float3(1.,.42,.13)*exp(-5.*disk)*.77,density*.89);
    col+=float3(1.,.47,.175)*wL(cloud-.49,.011,.08)*smoothstep(.042,.09,elev)*exp(-4.*disk)*.5;
    col=mix(col,(float3(.056,.079,.133)+float3(.64,.31,.13)*exp(-disk*3.1)),smoothstep(.48,.75,high)*.79*smoothstep(.0,.094,elev));
    col*=float3(1.,.96,.92)*mix(1.,.39,smoothstep(.06,.44,elev));
    col+=float3(1.,.46,.17)*wL(high-.492,.011,.033)*smoothstep(.06,.14,elev)*exp(-10.*disk)*.67;
    return col;
}
float3 wMetal(float3 n,float3 rd,float3 tint,float rough){
    float3 r=reflect(rd,n);
    float fres=wPow(1.-abs(dot(n,rd)),4.);
    float3 diff=mix(float3(.15,.23,.34),float3(.45,.53,.62),n.y*.5+.5);
    float3 amb=mix(float3(.053,.058,.067),float3(.33,.4,.51),smoothstep(-.09,.13,r.y));
    float spec=wPow(max(dot(wSun(),r),0.),rough);
    float3 lit=float3(1.,.58,.23)*(max(dot(n,wSun()),0.)*1.57+spec*12.);
    return tint*(diff+lit+amb*(1.+fres))+float3(.05,.066,.079)*fres;
}
// A floodplain with a branching tidal channel, moss, deciduous crowns, and blue mist.
float wRiver(float2 p){
    return p.x-.04+.22*sin(p.y*3.9+.2)+.09*sin(p.y*8.6)+.054*sin(p.y*14.8+1.);
}
float wElev(float2 p){
    float ch=abs(wRiver(p));
    return (.006+wPow(wF(p*2.8+3.1),2.45)*.74)*smoothstep(.046,.33,ch);
}
float3 wGrove(float2 g,float3 rd,float tm,float d){
    float2 p=g;
    float h=0.;
    if (d<27.) {
        for(int i=0;i<3;i++){h=wElev(p)*(1.-smoothstep(15.,27.,d));p=g-rd.xz/max(.45,-rd.y)*h;}
    }
    float river=abs(wRiver(p));
    float branch=abs(wRiver(p)+.68*sin(p.y*2.3+1.9)+.03*sin(p.y*16.))*4.8;
    float wet=min(river,branch)+.052*(wF(p*26.)-.5);
    float band=.021+.016*wN(p*4.);
    float f=wF(p*8.2);
    float2 wind=float2(tm*.01,0.);
    float trees=wN(p*186.+wind);
    float leaf=wN(p*390.);
    float shade=wN((p+float2(.002,.004))*186.);
    float2 off=normalize(wSun().xz);
    float m=wElev(p+off*.028);
    float br=saturate(.46+(h-m)*19.+(trees-shade)*.81);
    float shadow=smoothstep(-.08,.016,h-wElev(p+off*.113));
    float3 alb=mix(float3(.008,.041,.014),float3(.116,.225,.071),saturate(f*1.62+trees*.35-.4));
    float3 land=alb*(float3(.28,.46,.55)+float3(1.,.82,.39)*br*shadow*1.36);
    land*=.35+.86*trees+.39*leaf;
    land+=float3(.45,.39,.16)*smoothstep(.685,.76,f)*(.1+br*.24);
    float waterrip=wN(p*float2(84.,340.)+float2(0,tm*3.));
    float3 water=mix(float3(.018,.082,.121),float3(.32,.55,.59),waterrip*.24+smoothstep(-.015,.0,wet-band)*.24);
    water+=float3(.72,.6,.36)*wPow(waterrip,8.)*.51;
    float3 col=mix(water,land,smoothstep(band-.005,band+.005,wet));
    col+=float3(.54,.68,.78)*smoothstep(.55,.78,wF(p*float2(2.4,8.3)+wind+6.))*.099;
    return col;
}
float3 wGlass(float3 q,float3 n,float3 rd,float tm,float d,float radius){
    float mu=saturate(-dot(n,rd));
    float f=.038+.96*wPow(1.-mu,3.15);
    float3 refr=refract(rd,n,.885);
    float2 g=q.xz-refr.xz*(q.y/max(.17,-refr.y));
    g=wRot(g,(1.-radius)*49.);
    float2 landPos=g*(1.4-radius*.4)+float2(1.-radius,.0);
    float3 ground;
    if(d<34.)ground=wGrove(landPos,refr,tm,d);
    else ground=float3(.012,.044,.027)*(.31+.63*wN(g*8.));
    ground*=mix(.035,.89,1.-smoothstep(.45,.988,length(g)))*mix(.31,1.,radius);
    ground=mix(ground,float3(.012,.044,.027)*(.31+.63*wN(g*8.)),smoothstep(20.,34.,d));
    float3 r=reflect(rd,n);
    float dt=max(0.,dot(r,wSun()));
    float3 sky=mix(float3(.011,.021,.026),float3(.145,.27,.42),smoothstep(-.04,.14,r.y));
    float layer=wF(r.xz*5.3+tm*.005);
    sky*=.34+.6*layer+3.1*smoothstep(.544,.672,layer)*smoothstep(.24,.5,r.y);
    sky+=float3(.72,.85,1.)*wL(r.y-.54,.01,.144)*.24;
    sky+=float3(.71,.67,.56)*wL(r.y-.055,.018,.32)*smoothstep(-.09,.14,r.y);
    sky+=float3(1.,.64,.28)*(1.56*wPow(dt,8.)+5.7*wPow(dt,75.)+155.*wPow(dt,1400.));
    ground*=float3(.68,.71,.89);
    float3 col=mix(ground,sky,f);
    col+=float3(.025,.048,.067)*pow(saturate(n.z+.5),2.)*.51;
    col+=float3(.006,.017,.021)+float3(.03,.08,.09)*wPow(1.-mu,2.4);
    // Titanium seams on a subdivided geodesic shell (stereographic mapping).
    float2 s=n.xz/(1.+n.y)*14.0;
    float3 st=float3(s.x,dot(s,float2(.5,.8660254)),dot(s,float2(.5,-.8660254)));
    float3 line=abs(fract(st+.5)-.5);
    float aa=clamp(.009*d/radius,.002,.25);
    float frame=wL(min(line.x,min(line.y,line.z)),.003,aa)*min(1.,.019/aa);
    float panel=wH(floor(st.xy));
    col*=.967+.055*panel;
    col=mix(col,wMetal(n,rd,float3(.18,.20,.22),20.),frame*.58);
    float rim=wL(q.y-.189,.004,.008);
    col*=1.-.79*rim;
    col+=float3(.19,.6,.94)*wL(q.y-.161,.002,.007)*.25;
    return col;
}
// Dark anodized clamps and the red inner seal.
float3 wRing(float3 q,float3 n,float3 rd,float tm,float d){
    float r=length(q.xz),a=atan2(q.z,q.x)/6.2831853+.5;
    float sector=floor(a*32.), u=fract(a*32.),v=abs(u-.5);
    float2 cuts=float2(a*128.,r*41.);
    float2 joints=abs(fract(cuts)-.5);
    float bits=wH(floor(cuts));
    float3 steel=mix(float3(.015,.017,.02),float3(.095,.099,.11),bits);
    steel*=.71+.29*smoothstep(.0,.046,min(joints.x,joints.y));
    if(r<1.049 || r>1.205)steel*=float3(.74,.61,.56)*.75;
    if(r>1.067 && r<1.196)steel*=float3(1.07,.32,.21);
    if(r>1.055 && r<1.087)steel*=.34;
    if(r>1.198 && r<1.216)steel*=.21;
    if(r>1.233 && r<1.246)steel*=.215;
    if(v>.446)steel*=.15;
    if(v<.279 && r>1.114 && r<1.186){
        float vent=abs(fract(a*464.)-.5);
        steel*=.14+.47*smoothstep(.29,.43,vent);
    }
    float scratched=.55+.42*wN(float2(r*830.,a*531.))+.28*wN(q.xz*354.);
    float3 col=wMetal(n,rd,steel,80.)*scratched;
    col+=float3(.172,.114,.091)*(.59+.41*sin(6.283185*a*81.))*wL(r-1.07,.001,.005);
    col+=float3(.09,.092,.112)*(.58+.42*sin(6.283185*a*48.))*wL(r-1.22,.001,.006);
    float3 red=float3(1.,.028,.006);
    col+=red*(.83*wL(r-1.028,.003,.006)+.24*wL(r-1.202,.003,.008))*(v<.416?1.:.04);
    col+=red*2.7*wL(r-1.087,.006,.005)*wL(v-.32,.036,.026);
    col+=float3(1.,.54,.24)*2.7*wL(r-1.231,.004,.005)*wL(v-.41,.025,.02);
    col+=red*.017*wL(r-1.08,.09,.06);
    return col;
}
struct wBase {
    float2 c;
    float r,seed;
};
wBase wCell(float2 i){
    wBase cell;
    float h=wH(i);
    cell.c=i*3.2+float2(wH(i+775.),wH(i-33.))-.5;
    cell.r=(.345+.516*wH(i-6.))*(h<.329?0.:1.);
    cell.seed=h;
    if(all(i==0.)){cell.c=0.;cell.r=1.;}
    return cell;
}
struct wHit {
    float t;
    float3 n;
    float3 p;
    float3 size;
    float seed;
    float rad;
    int id;
};
void wDome(thread wHit &hit,float3 ro,float3 rd,wBase tile){
    if(tile.r<.01)return;
    float r=tile.r;
    ro.xz-=tile.c;
    float3 c=float3(0.,-.27,0.)*r;
    float3 o=ro-c;
    float b=dot(o,rd);
    float3 proj=o-rd*b;
    float det=r*r*1.1369-dot(proj,proj);
    if(det>0.){
        float t=-b-sqrt(det);
        float3 pt=ro+rd*t;
        if(pt.y>.095*r && t<hit.t){
            hit.id=1;hit.t=t;hit.n=normalize(pt-c);hit.p=pt/r;hit.rad=r;
        }
    }
    float dd=dot(rd.xz,rd.xz);
    float B=dot(ro.xz,rd.xz)/max(1.e-9,dd);
    float2 close=ro.xz-B*rd.xz;
    float dist2=dot(close,close);
    if(dist2>=1.625*r*r)return;
    for(int k=0;k<4;k++){
        float2 layer=(k==0?float2(1.264,.061):k==1?float2(1.214,.096):k==2?float2(1.19,.129):float2(1.072,.15))*r;
        float t=(layer.y-ro.y)/rd.y;
        float3 pos=ro+rd*t;
        float3 nor=float3(0,1,0);
        if(length(pos.xz)>layer.x){
            float det=layer.x*layer.x-dist2;
            if(det<=0.) continue;
            t=-B-sqrt(det/dd);
            pos=ro+rd*t;
            if(pos.y<0.||pos.y>layer.y+.0001)continue;
            nor=normalize(float3(pos.x,0.,pos.z));
        }
        if(t<hit.t){
            hit.t=t;hit.p=pos/r;hit.n=nor;hit.id=2;hit.rad=r;
        }
    }
}
void wTower(thread wHit &hit,float3 ro,float3 rd,float3 inv,float2 id,wBase cell){
    float2 c=(id+.5)*.4-1.6;
    float wall=length(c-cell.c)-1.264*cell.r;
    if(wall<.145 && cell.r>0.)return;
    float h=wH(id*2.1+432.);
    if(h<.033)return;
    float2 dim=float2(.106,.112)+float2(wH(id+400.),wH(id+800.))*.092;
    float2 offset=(float2(wH(id+100.),wH(id+200.))-.5)*(.375-2.*dim);
    float tower=.58+.65*wH(floor(id*.5));
    float height=.052+.2*h+1.23*wPow(h,9.)*tower;
    height*=mix(.31,1.,smoothstep(.21,1.31,wall))*(cell.r<.001?1.15:.72);
    if(cell.r>.95)height*=.78;
    float3 size=float3(dim.x,height*.5,dim.y);
    float3 center=float3(c.x+offset.x,height*.5,c.y+offset.y);
    float3 q=(center-ro)*inv;
    float3 ext=abs(inv)*size;
    float3 nearp=q-ext, farp=q+ext;
    float t=max(nearp.x,max(nearp.y,nearp.z));
    if(t>hit.t||t>=min(farp.x,min(farp.y,farp.z)))return;
    hit.id=3;hit.t=t;hit.n=-sign(rd)*step(nearp.yzx,nearp)*step(nearp.zxy,nearp);
    hit.p=ro+rd*t-center;hit.size=size;hit.seed=wH(id);hit.rad=cell.r;
}
float3 wFacade(wHit hit,float3 rd,float tm,float d){
    float3 q=hit.p;
    float3 size=hit.size;
    float3 n=hit.n;
    float seed=hit.seed;
    bool roof=n.y>.5;
    float2 panel=roof?q.xz:float2(n.x!=0.?q.z:q.x,q.y);
    float2 uv=roof?q.xz/size.xz:float2(n.x!=0.?q.z/size.z:q.x/size.x,q.y/size.y);
    float2 tile=panel*float2(92.,174.)+43.7*seed;
    float block=wH(floor(tile*.21));
    float hash=wH(floor(tile));
    float2 ch=abs(fract(tile)-.5);
    float edge=1.-max(abs(uv.x),abs(uv.y));
    float3 steel=float3(.078,.094,.108)*(.56+seed*.64);
    steel*=.24+.72*block;
    float edgeL=wL(edge,.017,.03);
    steel*=1.+.8*edgeL;
    if(roof){
        float mask=(block>.61?1.:.5)*wL(length(uv-float2(.29,.44)),.31,.02);
        if(seed>.68){
            float2 rack=abs(fract(panel*26.)-.5);
            if(max(rack.x,rack.y)<.4)steel*=.185+.22*wL(rack.x,.12,.05);
        }else if(seed<.24){
            float vent=length(uv+float2(seed-.09,.19));
            steel*=.24+.75*smoothstep(.4,.43,vent)+.85*wL(vent-.55,.02,.023);
        }
        steel*=1.-mask*.79;
        steel+=float3(.047,.037,.023)*wL(edge-.24,.012,.047);
        steel*=.63+.74*hash;
    } else steel*=.4+.41*hash+.4*smoothstep(.285,.39,ch.x);
    float3 col=wMetal(n,rd,steel,87.);
    float win=step(.61,hash)*step(.54,block)*wL(ch.x,.143,.169)*wL(ch.y,.17,.22);
    float lights=.036+.401*wPow(seed,2.);
    if(!roof){
        col+=mix(float3(1.,.39,.09),float3(.43,.74,1.),step(.89,seed))*(win*lights);
        col*=smoothstep(-1.33,.6,uv.y)*.72+.28;
        col+=float3(.03,.035,.044)*wL(abs(uv.x)-.86,.03,.018);
        float stripe=abs(fract(uv.x*8.)-.5);
        col*=1.-.38*wL(stripe,.013,.15);
        col+=float3(.58,.123,.027)*(step(.93,block)*wL(ch.y-.38,.04,.08));
    }
    if(roof && seed>.34 && seed<.46){
        float strip=abs(fract(uv.x*8.)-.5);
        col*=.2+.49*wL(strip-.32,.07,.04);
    }
    if(roof&&size.y>.11)col+=float3(4.,.09,.015)*wL(length(uv-.85),.039,.042);
    return col;
}
float3 wFloor(float2 p,float3 rd,float t,wBase cell){
    float2 q=abs(fract((p+1.6)/.4)-.5);
    float2 track=abs(fract((p+1.6)/3.2+.5)-.5)*3.2;
    float a=min(track.x,track.y);
    float spec=wH(floor(p*75.));
    float3 col=float3(.034,.05,.065)*(.47+.78*spec)*(.55+max(q.x,q.y));
    float2 etched=p*18.;
    float2 slot=abs(fract(etched)-.5);
    float slotR=length(slot);
    float seg=wH(floor(etched));
    float2 inner=abs(fract(p*4.3)-.5);
    col*=.24+.57*seg+.43*wL(max(slot.x,slot.y)-.39,.015,.06);
    col+=float3(.12,.112,.099)*wL(slotR-.32,.012,.035)*step(.76,seg);
    col+=float3(.058,.068,.075)*wL(min(inner.x,inner.y)-.31,.006,.016);
    col+=float3(1.,.46,.09)*wL(min(inner.x,inner.y)-.255,.003,.01)*step(.964,seg);
    if(cell.r>0.){
        float rim=length(cell.c-p)/cell.r;
        float a=atan2(p.x-cell.c.x,p.y-cell.c.y)*.15915;
        float rib=abs(fract(a*144.)-.5);
        float ribId=wH(float2(213.,floor(a*144.)));
        if(rim<1.3+.13*ribId){
            col*=.12;
            col+=float3(.08,.09,.1)*wL(rib-.33,.017,.035);
            col+=float3(.012,.015,.018)*wL(rib-.21,.06,.085);
            col+=float3(.09,.017,.006)*step(.75,ribId);
        }
        col+=float3(.08,.071,.074)*wL(rim-1.368,.004,.003);
    }
    col+=float3(.035,.039,.045)*wL(a-.022,.002,.0035);
    float l=track.x<track.y?p.y:p.x;
    float cars=step(.85,wH(float2(floor(l*6.+t*.6),floor(p.y*3.))));
    col+=float3(.64,.28,.06)*(wL(a-.01,.001,.006)*cars*.36);
    return col;
}

float3 wVapour(float3 col,float3 eye,float3 rd,float travel,float tm){
    // A thick lower shelf of condensation sitting over the heat outlets.
    float2 sunDir=normalize(wSun().xz);
    float3 sunGlow=normalize(float3(sunDir.x,-.26,sunDir.y));
    float glow=pow(saturate(dot(rd,sunGlow)),18.);

    for(int i=0;i<9;i++){
        float stepAlt=.39+float(i)*.71;
        if(stepAlt>eye.y) break;
        float t=(eye.y-stepAlt)/max(.028,-rd.y);
        if(t>travel+1.||t>94.) continue;
        float2 xz=eye.xz+rd.xz*t;
        float2 drift=tm*float2(.038,-.017);
        float2 lookup=float2(.141,.188)*(xz+drift)+float2(3.44,80.94);
        float n=wN(lookup)*.72+wN(lookup*3.14)*.28;
        float center=stepAlt-2.28-2.38*n;
        float envelope=1.-.072*center*center;
        float low=saturate(1.-stepAlt*.49);
        float2 pos=lookup*1.7+stepAlt*float2(.044,.034);
        float value=.26*n+.56*wF(pos)+.18*wF(pos*3.2);
        float field=.68*envelope+.86*value+.136*low-1.034;
        float attenuation=mix(.23,.394,smoothstep(10.,42.,travel));
        float opacity=smoothstep(.013,.19,field)*attenuation;
        opacity*=smoothstep(-.53,.64,(travel-t)*max(.22,-rd.y));
        opacity*=mix(.22,1.,smoothstep(.34,2.87,stepAlt));
        opacity*=mix(.41,1.,smoothstep(3.8,9.,eye.y));
        float warm=saturate(.36+.22*center+.31*wN(pos*2.));
        float3 scatter=mix(float3(.022,.041,.063),float3(.167,.213,.28),warm);
        scatter+=float3(1.,.522,.16)*glow*(.36+warm)*.64;
        scatter*=.78+.32*wN(pos*13.);
        opacity*=smoothstep(.06,1.57,t)*(1.-smoothstep(49.,106.,t));
        col=mix(col,scatter,opacity);
    }
    return col;
}
float3 world(float2 uv,float t){
    float p=saturate(t*.2),s=p*p*(3.-2.*p);
    float alt=3.79*exp(1.29*(p*.65+s*.35));
    float radius=555.;
    float dip=sqrt(2.*alt/radius);
    float tilt=1.112*(s*.75+p*.25);
    float angle=-.105+.34*s;
    float2 dir=float2(sin(angle),cos(angle));
    float2 cam=-dir*(tan(tilt)*alt*(1.-.65*s));
    float3 ro=float3(cam.x,alt,cam.y);
    float3 forward=float3(dir.x*sin(tilt),-cos(tilt),dir.y*sin(tilt));
    float3 up=float3(dir.x*cos(tilt),sin(tilt),dir.y*cos(tilt));
    float3 right=float3(dir.y,0.,-dir.x);
    float3 rd=normalize(forward*.989+right*uv.x+up*uv.y+float3(.0000001,0.,.0000001));
    float3 realEye=ro,realDir=rd;
    float k=dot(rd.xz,rd.xz)/radius;
    float disc=rd.y*rd.y-2.*alt*k;
    float elev=rd.y+dip;
    float3 haze=wHaze(normalize(float3(rd.x,0.,rd.z)));
    if(disc<=.000001||rd.y>=0.){
        float3 sky=wSky(rd,elev,dip,t);
        return mix(haze,sky,smoothstep(-.005,.018,elev));
    }
    float D=2.*alt/(sqrt(disc)-rd.y);
    // Tangent approximation at the ray intersection. Curvature preserved at long range.
    rd.y+=k*D;
    float ratio=length(rd);
    rd/=ratio;
    float T=D*ratio;
    ro.y=-rd.y*T;
    wHit hit;
    hit.id=0;hit.t=T;
    float3 inv=1./rd;
    float T0=max(.0,T+1.7*inv.y);
    float2 x=(ro.xz+rd.xz*T0+1.6)/.4;
    float2 id=floor(x), inc=sign(rd.xz);
    float2 stepT=abs(inv.xz)*.4;
    float2 next=T0+(id+max(inc,0.)-x)*.4*inv.xz;
    float2 major=float2(-1.e6);
    wBase cell;
    for(int i=0;i<68;i++){
        float2 ci=floor(id*.125);
        if(any(ci!=major)){
            major=ci;
            cell=wCell(ci);
            wDome(hit,ro,rd,cell);
        }
        wTower(hit,ro,rd,inv,id,cell);
        if(min(next.x,next.y)>hit.t)break;
        if(next.x<next.y){next.x+=stepT.x;id.x+=inc.x;}
        else{next.y+=stepT.y;id.y+=inc.y;}
    }
    float3 col;
    if(hit.id==1)col=wGlass(hit.p,hit.n,rd,t,D,hit.rad);
    else if(hit.id==2)col=wRing(hit.p,hit.n,rd,t,D);
    else if(hit.id==3)col=wFacade(hit,rd,t,D);
    else col=wFloor(ro.xz+rd.xz*T,rd,t,cell);
    float3 ph=ro+rd*hit.t;
    float air=max(0.,D-3.);
    float2 G=ph.xz;
    float casting=wF(G*.16+4.4+t*.001);
    float damp=.71+.35*smoothstep(.21,.68,casting);
    col*=damp;
    float2 dgroove=G-cell.c;
    float fogBank=wF(G*float2(.078,.16)+float2(4.2+t*.011,101.6));
    float smog=smoothstep(.44,.77,fogBank)*smoothstep(.45,.76,casting);
    float3 aerial=normalize(float3(rd.x,-.1,rd.z));
    float spark=pow(saturate(dot(aerial,wSun())),12.);
    float3 shaft=float3(.225,.265,.295)+float3(1.,.61,.31)*spark*.58;
    col=mix(col,shaft,.44*smog*mix(.43,1.,smoothstep(7.,27.,D)));
    float dark=1.-smoothstep(.2,1.,length(dgroove)-cell.r);
    if(hit.id>=3||hit.id==0)col*=1.-.62*dark;
    float fog=1.-exp(-.0051*air*(1.+air*.0059));
    float3 atten=exp(-float3(.009,.013,.018)*air);
    col=wVapour(col,realEye,realDir,hit.t/ratio,t);
    col=col*atten+haze*fog*(.17+.75*smoothstep(22.,112.,air));
    col+=float3(.009,.012,.021)*pow(saturate(1.-dot(-rd,float3(0,1,0))),1.56);
    col=mix(col,haze,smoothstep(99.,124.,air));
    float glint=saturate(dot(normalize(float3(wSun().x,-.37,wSun().z)),realDir));
    col+=float3(1.,.46,.127)*wPow(glint,58.)*.115;
    col*=mix(1.,.84,smoothstep(.35,.94,s));
    return col;
}
