"""A minimal motion study. Replace render(), or set params.layers for local artwork."""
from functools import lru_cache
from math import sin, cos, pi
from PIL import Image, ImageDraw
from motion import arc, clamp, track, spring


@lru_cache(maxsize=16)
def art(path):
    with Image.open(path) as im:
        return im.convert('RGBA')


def layers(f, canvas):
    """Composite authored RGBA layers, with pivot in normalized image coordinates."""
    project,k=f.camera()
    roll=f.key('camera',(0,0,1,0))[3]
    for item in f.p['layers']:
        src=art(f.root/item['src'])
        x,y,width,angle,opacity=f.key(item['track'])
        if width<=0 or opacity<=0:
            continue
        px,py=project(x,y)
        ax,ay=item.get('pivot',[.5,.5])
        r=angle-roll
        inv=src.width/(width*k)
        c,s=cos(r)*inv,sin(r)*inv
        mat=(c,s,ax*src.width-c*px-s*py,-s,c,ay*src.height+s*px-c*py)
        layer=src.transform(canvas.size,Image.Transform.AFFINE,mat,Image.Resampling.BICUBIC)
        alpha=layer.getchannel('A').point(lambda a:round(a*clamp(opacity)))
        canvas.paste(layer,(0,0),alpha)
    return canvas


def render(f):
    canvas=Image.new('RGB',(f.w,f.h),f.p.get('sky','#14213b'))
    if 'layers' in f.p:
        return layers(f,canvas)
    point,k=f.camera()
    t=f.time
    d=ImageDraw.Draw(canvas)
    def oval(x,y,w,h,fill):
        u,v=point(x,y)
        d.ellipse((u-w*k,v-h*k,u+w*k,v+h*k),fill)
    for x in (-420,420):
        d.polygon([point(x+dx,y) for dx,y in [(-169,340),(169,340),(169,970),(-169,970)]],'#426181')
        oval(x,340,169,30,'#95c4cb')
    u=clamp((t-.6)/1.2)
    x,y=arc((-420,340),(420,340),u,510)
    h=track(t,[[0,1],[.4,.62],[.6,1.15],[1.14,1],[1.79,1.12],[1.86,.63]])
    if t>=1.86:
        h=.63+.37*spring(t-1.86,19,6)
    oval(x,340,130*abs(1-2*u)**2,17,'#395775')
    oval(x,y-92*h,92/h,92*h,f.p.get('ball','#ff8651'))
    oval(x-38/h,y-135*h,16/h,14*h,'#fff5d2')
    for j in range(9):
        v=clamp((t-1.8)/.56)
        a=pi*(.08+.84*j/8)
        r=9*sin(pi*v)
        oval(420+(106+185*v)*cos(a),340-240*4*v*(1-v)*sin(a),r,r,'#ffdb99')
    return canvas
