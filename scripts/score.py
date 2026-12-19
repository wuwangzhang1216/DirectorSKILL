"""Stereo timeline mixer, deterministic synthesized cues and local recordings."""
import subprocess
import wave
from math import pi
import numpy as np

RATE = 48000
KINDS = ('bell','pluck','pad','drop','air','sweep','file')


def voice(kind, t, hz, rng):
    q = 2*pi*t*hz
    d = len(t)/RATE
    if kind == 'drop':
        return np.sin(q*(1+.45*t/d))*np.exp(-8*t/d)
    if kind in ('bell','pluck'):
        a = 4 if kind=='bell' else 6
        partials = [(1,1),(2.01,.28),(3.94,.13),(5.41,.055)] if a==4 else [(1,1),(2,.37),(3,.21),(4,.11)]
        return sum(g*np.sin(q*r)*np.exp(-t*a*(r**.55)/d) for r,g in partials)
    if kind=='pad':
        return (.55*np.sin(q)+.33*np.sin(q*1.003)+.12*np.sin(2*q))*np.sin(pi*t/d)**1.5
    def filtered(width):
        cs = np.cumsum(np.r_[0.,rng.normal(0,1,len(t)+width-1)])
        return (cs[width:]-cs[:-width])/width**.5
    x = .45*filtered(54)+.18*filtered(9)+.31*filtered(470)
    if kind=='sweep':
        return x*np.sin(pi*(t/d)**1.5)**3
    return x*(.69+.15*np.sin(2.8*t)+.08*np.cos(4*t))


def mixdown(cues, seconds, root, dest, seed):
    mix = np.zeros((round(seconds*RATE),2))
    for j,c in enumerate(cues):
        a = round(c['at']*RATE)
        n = min(len(mix)-a,round(c.get('dur',seconds-c['at'])*RATE))
        if n<=0:
            raise ValueError(f"Empty cue {j}")
        kind=c['kind']
        if kind=='file':
            path = (root/c['src']).resolve()
            if not path.is_file() or root not in path.parents:
                raise ValueError('Use a project-local audio file')
            data = subprocess.check_output(['ffmpeg','-v','error','-nostdin','-protocol_whitelist','file,pipe',
                '-ss',str(c.get('start',0)), '-i',str(path),'-t',str(n/RATE),'-vn','-ac','2','-ar',str(RATE),'-f','f32le','-'])
            y = np.frombuffer(data,dtype='<f4').reshape(-1,2)[:n]
            n = len(y)
            if not n:
                raise ValueError(f'Empty audio in {path.name}')
        else:
            t = np.arange(n)/RATE
            y = voice(kind,t,c.get('hz',440),np.random.default_rng(seed+j))[:,None]
        env = np.ones(n)
        for edge, e in [('fade_in',env), ('fade_out',env[::-1])]:
            m = min(n, round(RATE*c.get(edge,.004 if edge=='fade_in' else .045)))
            if m>0:
                e[:m] *= np.linspace(0.,1.,m)
        pan=c.get('pan',0)
        mix[a:a+n] += y*env[:,None]*c.get('gain',.15)*np.sqrt([1-pan,1+pan])
    peak = np.max(np.abs(mix))
    if not np.isfinite(peak) or peak < 1e-7:
        raise ValueError('Invalid or silent soundtrack')
    mix *= min(1.,.88/peak)
    with wave.open(str(dest),'wb') as out:
        out.setparams((2,2,RATE,0,'NONE','not compressed'))
        out.writeframes((mix*32767).astype('<i2').tobytes())
