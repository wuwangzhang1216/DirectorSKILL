"""Frame-addressable motion primitives. Angles in radians, y points down."""
from dataclasses import dataclass
from math import atan2, cos, hypot, sin, exp
from pathlib import Path
from random import Random


def clamp(x, lo=0., hi=1.):
    return max(lo, min(hi, x))


def smooth(x):
    x = clamp(x)
    return x*x*(3-2*x)


def span(t, a, b):
    return smooth((t-a)/(b-a))


def mix(a, b, u):
    if isinstance(a, (list, tuple)):
        if len(a) != len(b):
            raise ValueError("Track vector dimensions differ")
        return tuple(mix(x, y, u) for x, y in zip(a, b))
    return a + (b-a)*u


EASE = {'linear': lambda u: u, 'smooth': smooth, 'in': lambda u: u**3,
        'out': lambda u: 1-(1-u)**3, 'hold': lambda u: 0,
        'quint': lambda u: u**3*(10-15*u+6*u*u)}


def track(t, keys):
    """[time, number or vector, optional outgoing ease]. Hold endpoints."""
    if t <= keys[0][0]:
        return keys[0][1]
    for a, b in zip(keys, keys[1:]):
        if t < b[0]:
            return mix(a[1], b[1], EASE[a[2] if len(a)>2 else 'smooth']((t-a[0])/(b[0]-a[0])))
    return keys[-1][1]


def cubic(u, a, b, c, d):
    ab, bc, cd = mix(a,b,u), mix(b,c,u), mix(c,d,u)
    return mix(mix(ab,bc,u),mix(bc,cd,u),u)


def spring(t, frequency=11, decay=5):
    t = max(t, 0)
    return 1-exp(-decay*t)*(cos(frequency*t)+decay/frequency*sin(frequency*t))


def arc(a, b, u, height):
    x, y = mix(a, b, u)
    return x, y-4*height*u*(1-u)


def joint(root, goal, upper, lower, side=1):
    """Two-link IK. Return hinge and reachable tip. Keep side fixed per limb."""
    x, y = root
    dx, dy = goal[0]-x, goal[1]-y
    theta = atan2(dy, dx)
    r = clamp(hypot(dx,dy), max(1e-7,abs(upper-lower)), upper+lower)
    a = (upper*upper-lower*lower+r*r)/(2*r)
    h = side*max(0,upper*upper-a*a)**.5
    c, s = cos(theta), sin(theta)
    return (x+c*a-s*h, y+s*a+c*h), (x+c*r,y+s*r)


@dataclass(frozen=True)
class Frame:
    w: int
    h: int
    i: int
    n: int
    fps: int
    shot: dict
    root: Path
    seed: int

    @property
    def t(self):
        return self.i/self.fps

    @property
    def time(self):
        return self.t+self.shot.get('offset', 0)

    @property
    def u(self):
        return self.i/max(1, self.n-1)

    @property
    def p(self):
        return self.shot.get('params', {})

    def rng(self, label):
        return Random(f'{self.seed}:{label}')

    def key(self, name, default=None):
        keys = self.shot.get('tracks', {}).get(name)
        return default if keys is None else track(self.t, keys)

    def camera(self, height=1080):
        """Return world-to-screen function and scale for [cx, cy, zoom, roll]."""
        x, y, z, a = self.key('camera', (0,0,1,0))
        k = self.h/height*z
        c, s = k*cos(a), k*sin(a)
        def project(X,Y):
            return self.w/2+c*(X-x)+s*(Y-y), self.h/2-s*(X-x)+c*(Y-y)
        return project, k


def sequence(frame, pattern='frames/%04d.png', first=1):
    """Adapter for pre-rendered RGB frames from a DCC app. Preserve aspect."""
    from PIL import Image, ImageOps
    with Image.open(frame.root/(pattern % (frame.i+first))) as src:
        if abs(src.width/src.height-frame.w/frame.h)>.01:
            raise ValueError("Reframe the source sequence to the delivery aspect")
        return ImageOps.fit(src.convert('RGB'), (frame.w,frame.h), Image.Resampling.LANCZOS)
