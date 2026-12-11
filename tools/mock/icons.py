#!/usr/bin/env python3
"""Pulser app-icon concepts as SVG (1024, full bleed, no rounded corners: iOS masks the icon).
python3 icons.py -> icon-<name>.svg + icons.html preview board."""
import math

DEFS = '''<defs>
<linearGradient id="bg" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#2B2250"/><stop offset=".55" stop-color="#1A1630"/><stop offset="1" stop-color="#110E1C"/></linearGradient>
<radialGradient id="glowA" cx=".22" cy=".16" r=".75"><stop offset="0" stop-color="#A79BF5" stop-opacity=".55"/><stop offset="1" stop-color="#A79BF5" stop-opacity="0"/></radialGradient>
<radialGradient id="glowB" cx=".92" cy=".95" r=".7"><stop offset="0" stop-color="#EB6F92" stop-opacity=".42"/><stop offset="1" stop-color="#EB6F92" stop-opacity="0"/></radialGradient>
<linearGradient id="ink" x1=".1" y1=".05" x2=".9" y2=".95"><stop offset="0" stop-color="#F4EEFF"/><stop offset=".45" stop-color="#C9BEFF"/><stop offset="1" stop-color="#A79BF5"/></linearGradient>
<linearGradient id="hot" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#FFB3C7"/><stop offset="1" stop-color="#EB6F92"/></linearGradient>
<filter id="soft" x="-30%" y="-30%" width="160%" height="160%"><feGaussianBlur stdDeviation="26"/></filter>
</defs>'''
BG = '<rect width="1024" height="1024" fill="url(#bg)"/><rect width="1024" height="1024" fill="url(#glowA)"/><rect width="1024" height="1024" fill="url(#glowB)"/>'

def svg(body): return f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="1024" height="1024">{DEFS}{BG}{body}</svg>'

def ripple():
    c = 512
    return svg(
      f'<circle cx="{c}" cy="{c}" r="380" fill="none" stroke="url(#ink)" stroke-width="30" opacity=".22"/>'
      f'<circle cx="{c}" cy="{c}" r="272" fill="none" stroke="url(#ink)" stroke-width="44" opacity=".5"/>'
      f'<circle cx="{c}" cy="{c}" r="96" fill="#A79BF5" opacity=".55" filter="url(#soft)"/>'
      f'<circle cx="{c}" cy="{c}" r="158" fill="none" stroke="url(#ink)" stroke-width="56"/>'
      f'<circle cx="{c}" cy="{c}" r="62" fill="url(#hot)"/>')

def beacon():
    cx, cy, r = 512, 536, 236
    a = math.radians(45); bx, by = cx + r * math.cos(a), cy - r * math.sin(a)
    return svg(
      f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="#A79BF5" stroke-width="96" opacity=".35" filter="url(#soft)"/>'
      f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="none" stroke="url(#ink)" stroke-width="96"/>'
      f'<circle cx="{bx:.0f}" cy="{by:.0f}" r="150" fill="#1D1836"/>'
      f'<circle cx="{bx:.0f}" cy="{by:.0f}" r="112" fill="#EB6F92" opacity=".6" filter="url(#soft)"/>'
      f'<circle cx="{bx:.0f}" cy="{by:.0f}" r="112" fill="url(#hot)"/>')

def beat():
    d = "M168 548 H352 L424 372 L540 716 L628 452 L676 548 H770"
    return svg(
      f'<path d="{d}" fill="none" stroke="#A79BF5" stroke-width="70" stroke-linecap="round" stroke-linejoin="round" opacity=".5" filter="url(#soft)"/>'
      f'<path d="{d}" fill="none" stroke="url(#ink)" stroke-width="70" stroke-linecap="round" stroke-linejoin="round"/>'
      f'<circle cx="846" cy="548" r="62" fill="#EB6F92" opacity=".6" filter="url(#soft)"/>'
      f'<circle cx="846" cy="548" r="56" fill="url(#hot)"/>')

OUT = {"ripple": ("Ripple", "A pulse spreading out from one point", ripple()),
       "beacon": ("Beacon", "A ring with one unread dot", beacon()),
       "beat": ("Beat", "A heartbeat line ending in a live dot", beat())}
cells = ""
for key, (name, sub, s) in OUT.items():
    open(f"icon-{key}.svg", "w").write(s)
    cells += (f'<div class="c"><div class="big">{s}</div><div class="row"><div class="sm">{s}</div><div class="xs">{s}</div>'
              f'<div><b>{name}</b><span>{sub}</span></div></div></div>')
open("icons.html", "w").write(f'''<!doctype html><meta charset="utf-8"><style>
@font-face{{font-family:Inter;src:url(InterVariable.woff2) format("woff2");font-weight:100 900}}
body{{margin:0;background:#0b0b10;font-family:Inter,sans-serif;color:#e9e6f5}}
.b{{display:flex;gap:44px;padding:44px;width:max-content}}
.c{{width:300px}}
.big svg{{width:300px;height:300px;border-radius:67px;display:block;box-shadow:0 20px 60px rgba(0,0,0,.6)}}
.row{{display:flex;align-items:center;gap:14px;margin-top:22px}}
.sm svg{{width:64px;height:64px;border-radius:14.5px;display:block}} .xs svg{{width:36px;height:36px;border-radius:8px;display:block}}
b{{display:block;font-size:19px;font-weight:650}} span{{font-size:13.5px;color:#9a97b0;display:block;margin-top:3px;line-height:1.3}}
</style><div class="b">{cells}</div>''')
