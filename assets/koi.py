"""Jade Nocturne. Procedural, articulated overhead koi with a growing lotus."""
from math import sin, cos, pi, atan2, sqrt, tau
from functools import lru_cache
from random import Random
import numpy as np
from PIL import Image, ImageDraw, ImageChops, ImageFilter
from motion import clamp, smooth, span

GOLD=(255,211,110)
PEARL=(255,246,211)
RED=(231,59,22)
INK=(17,40,51)
def tint(a,b,l):
    u=clamp(l)
    return tuple(round(i+(j-i)*u) for i,j in zip(a,b))


def line(draw,points,c,w=1):
    draw.line(points,c,max(1,round(w)),joint='curve')


def disk(draw,x,y,r,c):
    draw.ellipse((x-r,y-r,x+r,y+r),c)


@lru_cache(maxsize=6)
def grid(w,h):
    return np.meshgrid(np.linspace(-1,1,w,dtype='f'),np.linspace(-1,1,h,dtype='f'))


def pool(w,h,t,k,center,theta,open_amt):
    nx,ny=grid(w//3,h//3)
    u,v=nx*w*.5/k,ny*h*.5/k
    x=(u*cos(theta)-v*sin(theta)+center[0])*.008
    y=(u*sin(theta)+v*cos(theta)+center[1])*.008
    s=np.sin
    a=x+.5*s(1.4*y+t)+.3*s(2*x+.6*y-.6*t)
    b=y+.6*s(.6*x-t*.5)+.47*s(1.5*y+1.4*x+.7*t)
    waves=s(a*1.6+b*1.1+t*.8)+s(b*1.86-.7*a-t*.7)+.4*s(2.9*a+b*3.1+t*.8)
    net=(.045/(.05+waves*waves))*(.5+.5*s(.7*x+.8*y+t*.6))
    g=np.exp(-.018*(x*x+y*y))
    light=np.clip(1-.43*nx**2-.41*ny**2,0,1)
    l=(.3+.54*g+.17*s(.5*a+.8*b+t*.24)+.09*s(1.7*b-a*.5)+.04*waves+.21*net)*light
    gleam=np.exp(-.40*(x*x+y*y))*(.16+open_amt*.67)
    water=np.stack([2+8*l+gleam*145,12+101*l+gleam*70,26+99*l+gleam*5],2)
    return Image.fromarray(np.clip(water,0,255).astype('uint8')).resize((w,h),Image.Resampling.BILINEAR)


def leaf(d,x,y,r,angle,bright,seed):
    rng=Random(seed)
    def at(a,l):
        R=l*r*(.97+.019*sin(7*a)+.018*sin(13*a+1.4)+.021*sin(4*a+2))
        return x+R*cos(angle+a), y+R*sin(angle+a)*.91
    pts=[(x,y)]+[at(.15+(tau-.3)*i/88,1) for i in range(89)]
    d.polygon([(u+.05*r,v+.09*r) for u,v in pts],(3,27,41))
    d.polygon(pts,tint((11,52,66),(63,154,128),bright))
    for j in range(16):
        a=.15+j*(tau-.30)/16
        b=.15+(j+1)*(tau-.30)/16
        col=tint((6,33,52),(37,139,115),bright*(.58+.24*cos(a+angle+2)+.17*rng.random()))
        d.polygon([(x,y)]+[at(a+(b-a)*i/9,.983) for i in range(10)],col)
        vein=tint(col,(158,197,126),.12+.19*bright)
        line(d,[at(a,.02),at(a+.08,.57),at(a,.98)],vein,.009*r)
        for i in range(3):
            line(d,[at(a+.055,.36+i*.19),at(a+.22,.62+i*.16)],vein,.004*r)
    line(d,pts[9:41],tint((34,120,122),(209,203,123),bright),.011*r)
    for j in range(5):
        u,v=at(1+4*rng.random(),.15+.68*rng.random())
        z=r*rng.uniform(.01,.046)
        disk(d,u,v,z*1.14,(7,46,56))
        disk(d,u,v,z,(70,150,137))
        disk(d,u-z*.35,v-z*.4,z*.37,(231,255,216))


def petal(d,x,y,r,a,width,hue=0):
    c,s=cos(a),sin(a)
    def at(u,v):
        return (x+r*(u*c-v*s),y+r*(u*s+v*c))
    base=tint((173,46,74),(233,124,77),hue)
    mid=tint((253,144,147),(255,199,133),hue)
    for side in (-1,1):
        for j in range(7):
            m=1-j/7
            pts=[at(u,side*width*m*(sin(pi*u)**.82)*(.76+.38*u)+u*u*.065) for u in [i/15 for i in range(16)]]
            pts.extend(at(u,.065*u*u) for u in [1,.75,.5,.25,0])
            d.polygon(pts,tint(base,mid,1-m*.6+.15*side))
            if not j:
                line(d,pts[7:16],(255,226,189),r*.011)
    line(d,[at(u,.065*u*u) for u in [.2,.45,.75,1]],(255,217,172),r*.009)


def lotus(d,x,y,r,t,opening):
    if r<1:
        return
    for j in range(3):
        count=12-j*2
        for i in range(count):
            a=t*.061+tau*i/count+.27*j
            length=r*(1-.21*j)*(.2+.8*smooth(opening*1.55-j*.24))*(1+.07*sin(i*19+j))
            petal(d,x,y,length,a,.224+.026*j,j*.3)
    disk(d,x,y,.134*r,(223,124,40))
    for i in range(36):
        a=2.4*i
        z=sqrt(i/36)*r*.19
        disk(d,x+z*cos(a),y+z*sin(a),.024*r,tint(GOLD,PEARL,i%4*.3))


def fish(scene,t,x,y,heading,k,curvature,dark,seed):
    """Integrate local vertebra angles, then build fins and scale arcs in body space."""
    L=k*(471 if dark else 492)
    phase=6.9*t+2.1*dark+.52*sin(t*2.2)
    dx,dy=0.,0.
    joints=[]
    for j in range(171):
        u=j/100
        bend=(.042+.398*u**1.67)*sin(phase-6.65*u)
        a=heading-curvature*(u if u<1 else 1+.6*(u-1))+bend
        joints.append((dx,dy,cos(a),sin(a)))
        dx-=L*.01*cos(a)
        dy-=L*.01*sin(a)
    xs,ys=zip(*[v[:2] for v in joints])
    margin=L*.46+4
    left,top=int(x+min(xs)-margin),int(y+min(ys)-margin)
    W,H=int(max(xs)-min(xs)+2*margin),int(max(ys)-min(ys)+2*margin)
    if left>scene.width or top>scene.height or left+W<0 or top+H<0:
        return
    im=Image.new('RGBA',(W,H))
    d=ImageDraw.Draw(im)
    def P(u,v=0):
        b=clamp(u*100,0,169.999)
        i=int(b)
        r=b-i
        X,Y,C,S=joints[i]
        U,V,A,B=joints[i+1]
        return (x-left+X+r*(U-X)-L*v*(S+r*(B-S)),y-top+Y+r*(V-Y)+L*v*(C+r*(A-C)))
    def rad(u):
        return .175*sqrt(max(0,1-((u-.273)/.28)**2)) if u<.273 else .041+.134*(.5+.5*cos(pi*(u-.273)/.74))
    def rayfan(base,side,tail=False,size=1):
        basecol=(28,67,83) if dark else (242,111,62)
        for j in range(30):
            def ray(m,l):
                if tail:
                    length=.33+.26*sin(m*pi*.71)+.039*sin(4.5*m*pi+side+phase*.28)
                    u=base+length*l
                    v=.036*m+(.055+.2*m)*l**1.5+.038*sin(phase-3*l+m*3)*l-.084*(1-m)*l
                else:
                    beat=.86+.16*sin(phase*.75+side*.73)
                    u=base+size*(.13*m+l*(.19+.16*sin(m*pi*.72)))
                    v=rad(base)*.68+beat*size*l*(.267-.19*m+.055*sin(l*pi+m*4+phase*.5))
                return P(u,v*side)
            m=j/30
            r1=[ray(m,i/17) for i in range(18)]
            r2=[ray(m+1/30,i/17) for i in range(18)]
            c=tint(basecol,(217,182,119) if dark else (255,236,185),.14+.35*m+.12*sin(m*23+phase*.43))
            d.polygon(r1+r2[::-1],(*c,192 if tail else 180))
            line(d,r1,(*tint(c,PEARL,.37+.12*sin(j*3.4)),212),L*.00155)
            line(d,[r1[-1],r2[-1]],(*GOLD,225),L*.0035)
            if j%6==0:
                line(d,r1[10:],(*PEARL,229),L*.0027)
    for side in (-1,1):
        rayfan(.939,side,True)
        rayfan(.645,side,size=.48)
        rayfan(.224,side)
    def edge(u,v):
        return P(u,rad(u)*v)
    path=[i/100 for i in range(101)]
    shade=(9,27,41) if dark else (189,112,63)
    core=(40,64,74) if dark else (255,248,214)
    for j in range(22):
        m=1-j/22
        d.polygon([edge(u,m) for u in path]+[edge(u,-m) for u in path[::-1]],tint(shade,core,sqrt(1-m**2)))
    def mark(u,v):
        f=1.08*sin(17*u+1.2*v+1.4)+.64*sin(28*u-4*v)+.43*sin(39*u+6*v)+.17*sin(99*u+3*v)
        if dark:
            return f>.96
        return f>.12
    verm=(247,158,39) if dark else RED
    for j in range(20,74):
        u=j/80
        for h in range(-10,10):
            v=h*.1
            if mark(u+.006,v+.05):
                col=tint(verm,(103,41,25),v*v*.41)
                d.polygon([edge(u,v),edge(u,v+.115),edge(min(1,u+.014),v+.115),edge(min(1,u+.014),v)],col)
    # Paint a curved crest in head space.
    for i in range(14):
        f=1-i/14
        pts=[]
        for j in range(95):
            a=tau*j/95
            noise=1+.045*cos(a*5+dark)+.036*sin(a*8)
            if dark:
                noise*=1+.18*cos(a*4)
            pts.append(P(.125+.085*cos(a)*noise*f,.088*sin(a)*noise*f))
        d.polygon(pts,tint(verm,PEARL,.24*(1-f)))
    for j in range(8):
        a=.36+j*.22
        disk(d,*P(.125+.075*cos(a),.076*sin(a)),L*(.0018+.0008*sin(j*21)),GOLD)
    # Overlapping rows with highlights carried by the turning flank.
    rng=Random(seed)
    for j in range(27,-1,-1):
        u=.259+.026*j
        for b in range(-6,7):
            v=(b+.5*(j%2))*.148
            if abs(v)>.915:
                continue
            patch=mark(u,v)
            col=verm if patch else core
            shine=(.5+.5*sin(13*u+2.7*v-phase*.42))**5
            col=tint(col,shade,v*v*.6+.14*rng.random())
            col=tint(col,PEARL,shine*(.1+.23*rng.random()))
            pts=[edge(u+.021*sin(pi*i/8),v+.094*cos(pi*i/8)) for i in range(9)]
            d.polygon(pts+[edge(u-.014,v)],col)
            line(d,pts,tint(col,GOLD if dark or patch else (173,118,63),.28+.32*shine),L*.0015)
            if rng.random()<.16:
                disk(d,*pts[4],L*.0029,PEARL)
    for side in (1,-1):
        line(d,[edge(u,side) for u in path],GOLD,L*.0037)
        line(d,[edge(.194+.061*sin(i*pi/25),side*(.2+.79*i/20)) for i in range(21)],(208,136,63),L*.0047)
        line(d,[edge(.213+.049*sin(i*pi/25),side*(.24+.68*i/20)) for i in range(21)],PEARL,L*.0023)
        line(d,[P(.019+.09*u*u,side*(.057+.148*u+.02*sin(u*5+phase)*u)) for u in [i/24 for i in range(25)]],GOLD,L*.0044)
        for u,r,c in [(.112,.029,(99,57,27)),(.111,.024,GOLD),(.108,.018,(6,22,30)),(.1,.0065,PEARL)]:
            disk(d,*edge(u,side*.878),L*r,c)
        for i in range(5):
            disk(d,*edge(.148+.032*rng.random(),side*(.4+.32*rng.random())),L*.0034,GOLD)
    line(d,[edge(.012-.01*cos(a*pi/18),a/32) for a in range(-9,10)],(179,87,40),L*.005)
    for j in range(19):
        u=.37+j*.019
        v=sin((u-.37)*pi/.38)*(.16+.11*sin(phase-8*u))
        line(d,[edge(u,0),edge(u+.085,v)],(*tint(PEARL,GOLD,j/18),201),L*.004)
    line(d,[edge(u,0) for u in path[36:78]],(*GOLD,207),L*.004)
    # A soft, displaced shadow separates the animal from the pool floor.
    a=im.getchannel('A').resize((max(1,W//6),max(1,H//6)))
    a=a.filter(ImageFilter.GaussianBlur(max(.8,L*.008))).point(lambda x:x*.49)
    scene.paste((1,15,27),(left+int(20*k),top+int(34*k),left+int(20*k)+W,top+int(34*k)+H),a.resize((W,H)))
    scene.paste(im,(left,top),im)


def swim(t,other):
    a=-2.54+.94*t+.16*sin(1.53*t)+pi*other
    r=348+31*sin(t*1.78)-67*span(t,3,5.5)+92*span(t,6.2,9.5)
    dr=31*1.78*cos(t*1.78)
    return r*cos(a),r*sin(a),a+pi/2-atan2(dr,r*.95),r


def render(f):
    t=f.time
    ss=2 if max(f.w,f.h)<1500 else 1.55
    w,h=round(f.w*ss),round(f.h*ss)
    x0,y0,z,roll=f.key('camera')
    if 'follow' in f.p:
        x,y,a,r=swim(t,f.p['follow'])
        a=atan2(y,x)+roll
        x0,y0=x0+r*cos(a),y0+r*sin(a)
        roll=a+pi/2+f.key('tilt',0)
    k=z*h/1080
    def pt(x,y):
        return w*.5+k*((x-x0)*cos(roll)+(y-y0)*sin(roll)), h*.5+k*((y-y0)*cos(roll)-(x-x0)*sin(roll))
    bloom=span(t,5.92,8.61)
    im=pool(w,h,t,k,(x0,y0),roll,bloom)
    d=ImageDraw.Draw(im)
    rng=f.rng('river')
    # Pearl eddies and water filaments move in world coordinates.
    for j in range(610):
        x=rng.uniform(-1180,1180)
        y=rng.uniform(-870,870)
        l=rng.random()
        px,py=pt(x+18*sin(t*.61+j*21),y+16*cos(t*.5+j))
        if -10<px<w+10 and -10<py<h+10:
            bright=(.5+.5*sin(j*163+t*(1.5+l)))**2
            disk(d,px,py,k*(.46+1.9*l*l),tint((14,82,96),GOLD if j%3 else (149,253,232),bright))
    for side in [0,1]:
        for j in range(66):
            lag=1.51+j/55
            x,y,a,r=swim(t-lag,side)
            q=rng.uniform(-60,60)
            u,v=pt(x+cos(a+pi/2)*q,y+sin(a+pi/2)*q)
            disk(d,u,v,rng.uniform(.45,2.2)*k,tint((22,105,110),GOLD,(1-j/66)*rng.random()))
    for side in (1,0):
        x,y,head,r=swim(t,side)
        fish(im,t,*pt(x,y),head-roll,k,(471 if side else 492)/r,side,f.seed+side)
    # A thin, moving caustic on the surface, before the floating leaves.
    gx,gy=grid(w//4,h//4)
    U,V=gx*w/(2*k),gy*h/(2*k)
    a=(U*cos(roll)-V*sin(roll)+x0)*.014
    b=(U*sin(roll)+V*cos(roll)+y0)*.014
    sx=a+np.sin(b*1.5+.8*t)*.58+.23*np.cos(a*2.7-t)
    sy=b+np.sin(a*1.3-.6*t)*.44+.31*np.cos(b*2.1+.53*t)
    r=np.sin(sx+sy*1.6+t)+np.cos(1.38*sx-.9*sy-t*.96)+np.cos(sy*1.87+t*.38)
    glint=(.021/(.021+r*r))*(.5+.5*np.sin(sx*.72+sy+t))**3
    sheen=Image.fromarray(np.stack([glint*25,glint*33,glint*29],2).astype('uint8'))
    im=ImageChops.screen(im,sheen.resize(im.size,Image.Resampling.BILINEAR))
    d=ImageDraw.Draw(im,'RGBA')
    cx,cy=pt(0,0)
    for j in range(7):
        u=(t*.41+j/7)%1
        r=(20+820*u)*k
        alpha=int((1-u)**2*(64+44*bloom))
        d.arc((cx-r,cy-r,cx+r,cy+r),j*83+t*16,j*83+247+t*16,(*GOLD,alpha),max(1,int(1.8*k)))
    for j in range(4):
        u=clamp((t-5.86-j*.19)/2.18)
        if 0<u<1:
            r=k*(8+555*(1-(1-u)**2))
            d.ellipse((cx-r,cy-r,cx+r,cy+r),outline=(*PEARL,int(150*(1-u))),width=max(1,round(3*k)))
    # Two orbiting wisps lead the fish, then merge into the flower.
    for j in range(2):
        for i in range(89,-1,-1):
            v=t-i*.0047
            x,y,_,r=swim(v+.4,j)
            a=atan2(y,x)+span(v,4.15,6.3)*2.35
            rr=(r-18)*(1-span(v,3.68,6.12))
            u,b=pt(rr*cos(a),rr*sin(a))
            q=(1-i/90)*(1-span(t,6.08,6.5))
            if q>0:
                disk(d,u,b,(2+5*q)*k,(*GOLD,int(q*199)))
                if i==0:
                    for rad,alpha in [(56,6),(46,9),(40,12),(34,13),(29,17),(23,24),(19,36),(15,56),(12,100),(9,171),(6,255)]:
                        disk(d,u,b,rad*k*q,(*PEARL,alpha))
    d=ImageDraw.Draw(im)
    for j in range(72):
        R=rng.uniform(548,1180)
        a=rng.uniform(0,tau)
        x,y=R*cos(a)*1.34,R*sin(a)
        u,v=pt(x+5*cos(j+t*.7),y+6*sin(j+t*.6))
        r=k*rng.uniform(61,174)
        if -r<u<w+r and -r<v<h+r:
            leaf(d,u,v,r,j*1.2-roll+.052*cos(t+j),.13+.74*(1-(R-548)/632),j)
    for x,y,r in [(-755,267,86),(727,-315,72),(806,-221,40),(-665,352,35)]:
        lotus(d,*pt(x,y),r*k,t-roll/.061,1)
    lotus(d,cx,cy,k*(12+132*bloom),t-roll/.061,span(t,5.96,8.27))
    for j in range(40):
        a=j*2.4+t*.15
        r=110+(j*47%1030)
        x,y=pt(r*cos(a)*1.1+15*sin(j+t),r*sin(a)+22*cos(2*j+t*.68))
        l=(10+j%5*4)*k
        if j%4==0:
            l*=1.39
        if -l<x<w+l and -l<y<h+l:
            petal(d,x,y,l,a*3-roll+t*.17,.21+.09*sin(j+.6*t),.3)
    if t>5.9:
        d=ImageDraw.Draw(im,'RGBA')
        for j in range(243):
            u=clamp((t-5.9-(j%43)*.037)/2.95)
            if 0<u<1:
                a=j*2.4+.85*u
                r=11+(127+j%37*10)*(1-(1-u)**2)
                x,y=pt(r*cos(a),r*sin(a))
                l=(1.4+j%6*.69)*k*sin(pi*u)
                disk(d,x,y,l,(*GOLD,int(240*sin(pi*u))))
                if j%11==0:
                    line(d,[(x-l*3,y),(x+l*3,y)],PEARL,k)
                    line(d,[(x,y-l*3),(x,y+l*3)],PEARL,k)
    im=im.resize((f.w,f.h),Image.Resampling.LANCZOS)
    glow=im.resize((f.w//6,f.h//6)).point(lambda a:max(0,a-132)*1.66)
    glow=glow.filter(ImageFilter.GaussianBlur(f.h/168)).resize(im.size)
    return ImageChops.screen(im,glow)
