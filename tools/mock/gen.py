#!/usr/bin/env python3
"""Design mock boards (static HTML, rendered to PNG with headless Chromium). The app itself is SwiftUI;
the line icons here stand in for SF Symbols. Run from this folder:
  python3 gen.py rose-pine rose-pine-dawn        -> board-<id>.html and inbox-<id>.html
  chromium --headless=new --no-sandbox --hide-scrollbars --window-size=1346,1960 \
           --screenshot=board-rose-pine.png file://$PWD/board-rose-pine.html
The approved renders live in docs/design/mocks/."""
import json, sys, html
from pathlib import Path

T = {t["id"]: t for t in json.load(open(Path(__file__).resolve().parents[2] / "Resources/themes.json"))["themes"]}

def rgb(h):
    h = h.lstrip("#"); return tuple(int(h[i:i+2], 16) for i in (0, 2, 4))
def rgba(h, a=None):
    h = h.lstrip("#"); r, g, b = rgb(h)
    al = (int(h[6:8], 16) / 255 if len(h) == 8 else 1.0) if a is None else a
    return f"rgba({r},{g},{b},{al:.3f})"
def mix(a, b, t):
    ra, rb = rgb(a), rgb(b); return "#%02X%02X%02X" % tuple(round(x + (y - x) * t) for x, y in zip(ra, rb))

ICON = {
 "tray": '<path d="M3 13l2.5-7.5A2 2 0 0 1 7.4 4h9.2a2 2 0 0 1 1.9 1.5L21 13v5a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><path d="M3 13h5l1.5 3h5L16 13h5"/>',
 "grid": '<rect x="4" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="4" width="6.5" height="6.5" rx="1.6"/><rect x="4" y="13.5" width="6.5" height="6.5" rx="1.6"/><rect x="13.5" y="13.5" width="6.5" height="6.5" rx="1.6"/>',
 "gear": '<path d="M12.22 2h-.44a2 2 0 0 0-2 2v.18a2 2 0 0 1-1 1.73l-.43.25a2 2 0 0 1-2 0l-.15-.08a2 2 0 0 0-2.73.73l-.22.38a2 2 0 0 0 .73 2.73l.15.1a2 2 0 0 1 1 1.72v.51a2 2 0 0 1-1 1.74l-.15.09a2 2 0 0 0-.73 2.73l.22.38a2 2 0 0 0 2.73.73l.15-.08a2 2 0 0 1 2 0l.43.25a2 2 0 0 1 1 1.73V20a2 2 0 0 0 2 2h.44a2 2 0 0 0 2-2v-.18a2 2 0 0 1 1-1.73l.43-.25a2 2 0 0 1 2 0l.15.08a2 2 0 0 0 2.73-.73l.22-.39a2 2 0 0 0-.73-2.73l-.15-.08a2 2 0 0 1-1-1.74v-.5a2 2 0 0 1 1-1.74l.15-.09a2 2 0 0 0 .73-2.73l-.22-.38a2 2 0 0 0-2.73-.73l-.15.08a2 2 0 0 1-2 0l-.43-.25a2 2 0 0 1-1-1.73V4a2 2 0 0 0-2-2z"/><circle cx="12" cy="12" r="3"/>',
 "search": '<circle cx="11" cy="11" r="7"/><path d="M21 21l-4.35-4.35"/>',
 "bell": '<path d="M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/>',
 "belloff": '<path d="M8.7 3A6 6 0 0 1 18 8c0 2.6.5 4.5 1.1 5.9"/><path d="M6.3 6.3A6 6 0 0 0 6 8c0 7-3 9-3 9h14"/><path d="M10.3 21a1.94 1.94 0 0 0 3.4 0"/><path d="M3 3l18 18"/>',
 "bolt": '<path d="M13 2 3 14h9l-1 8 10-12h-9z"/>',
 "server": '<rect x="2.5" y="4" width="19" height="6.5" rx="2"/><rect x="2.5" y="13.5" width="19" height="6.5" rx="2"/><path d="M6.5 7.25h.01M6.5 16.75h.01"/>',
 "film": '<rect x="3" y="3" width="18" height="18" rx="4"/><path d="M10 8.5l5.5 3.5-5.5 3.5z"/>',
 "home": '<path d="M3 10.5 12 3l9 7.5V20a1 1 0 0 1-1 1h-5v-6H9v6H4a1 1 0 0 1-1-1z"/>',
 "shield": '<path d="M12 22s8-4 8-10V5l-8-3-8 3v7c0 6 8 10 8 10z"/>',
 "term": '<path d="M5 17l6-5-6-5"/><path d="M13 18h6"/>',
 "repeat": '<path d="M17 2l4 4-4 4"/><path d="M3 11v-1a4 4 0 0 1 4-4h14"/><path d="M7 22l-4-4 4-4"/><path d="M21 13v1a4 4 0 0 1-4 4H3"/>',
 "pulse": '<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>',
 "archive": '<rect x="3" y="4" width="18" height="4.5" rx="1.5"/><path d="M5 8.5V18a2 2 0 0 0 2 2h10a2 2 0 0 0 2-2V8.5"/><path d="M10 12.5h4"/>',
 "chevr": '<path d="M9 6l6 6-6 6"/>', "chevl": '<path d="M15 6l-6 6 6 6"/>',
 "plus": '<path d="M12 5v14M5 12h14"/>',
 "dots": '<circle cx="5" cy="12" r="1.4" fill="currentColor"/><circle cx="12" cy="12" r="1.4" fill="currentColor"/><circle cx="19" cy="12" r="1.4" fill="currentColor"/>',
 "filter": '<path d="M3 6h18M7 12h10M10 18h4"/>',
 "check": '<path d="M5 12.5l4.5 4.5L19 7.5"/>',
 "open": '<path d="M7 17 17 7"/><path d="M8 7h9v9"/>',
 "up2": '<path d="M6 11l6-6 6 6"/><path d="M6 18l6-6 6 6"/>',
 "down": '<path d="M12 5v14"/><path d="M6 13l6 6 6-6"/>',
 "pin": '<path d="M12 17v5"/><path d="M5 17h14l-2-4.5V6h1V3H6v3h1v6.5z"/>',
 "moon": '<path d="M20 14.5A8.5 8.5 0 1 1 9.5 4a7 7 0 0 0 10.5 10.5z"/>',
 "clock": '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
 "cart": '<path d="M3 4h2.5l2.2 10.5h10L20 7H7"/><circle cx="9.5" cy="19" r="1.5"/><circle cx="17" cy="19" r="1.5"/>',
 "drop": '<path d="M12 3s6 6.2 6 10.5a6 6 0 0 1-12 0C6 9.2 12 3 12 3z"/>',
 "cam": '<rect x="2.5" y="6" width="13" height="12" rx="3"/><path d="M15.5 10.5 21.5 7v10l-6-3.5z"/>',
 "wifi": '<path d="M2.5 9a14 14 0 0 1 19 0"/><path d="M6 12.7a9 9 0 0 1 12 0"/><path d="M9.3 16.2a4.2 4.2 0 0 1 5.4 0"/><path d="M12 19.5h.01"/>',
 "leaf": '<path d="M5 19c0-9 5-14 15-14 0 10-5 15-14 15"/><path d="M5 19c2-5 5-8 9-10"/>',
 "car": '<path d="M4 16v-3l2-5.5A2 2 0 0 1 7.9 6h8.2a2 2 0 0 1 1.9 1.5L20 13v3"/><path d="M3 16h18v2.5H3z"/><path d="M7 13h.01M17 13h.01"/>',
 "mail": '<rect x="3" y="5" width="18" height="14" rx="3"/><path d="M4 7.5 12 13l8-5.5"/>',
 "star": '<path d="M12 3.5l2.6 5.4 5.9.8-4.3 4.1 1 5.9-5.2-2.8-5.2 2.8 1-5.9L3.5 9.7l5.9-.8z"/>',
 "lock": '<rect x="5" y="11" width="14" height="9.5" rx="2.5"/><path d="M8 11V8a4 4 0 0 1 8 0v3"/>',
 "sun": '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2.5M12 19v2.5M2.5 12H5M19 12h2.5M5.2 5.2 7 7M17 17l1.8 1.8M5.2 18.8 7 17M17 7l1.8-1.8"/>',
 "flame": '<path d="M12 3c1 3.5 5 5.5 5 10.5a5 5 0 0 1-10 0c0-2 1-3.2 2-4 .2 1.6 1 2.5 2 2.5 0-3-1-5.500 1-9z"/>',
 "heart": '<path d="M12 20s-7-4.5-7-10a4 4 0 0 1 7-2.5A4 4 0 0 1 19 10c0 5.500-7 10-7 10z"/>',
}
def ic(name, size=20, sw=1.9, cls=""):
    return f'<svg class="ic {cls}" width="{size}" height="{size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="{sw}" stroke-linecap="round" stroke-linejoin="round">{ICON[name]}</svg>'

CSS = r"""
@font-face{font-family:Inter;src:url(InterVariable.woff2) format("woff2");font-weight:100 900}
@font-face{font-family:Manrope;src:url(Manrope.ttf);font-weight:200 800}
*{box-sizing:border-box;margin:0;padding:0}
body{font-family:Inter,"Liberation Sans",sans-serif;background:#0b0b10;color:#fff;-webkit-font-smoothing:antialiased;font-feature-settings:"cv11","ss03";letter-spacing:-.01em}
.board{display:grid;grid-template-columns:repeat(3,390px);gap:44px 44px;padding:44px;width:max-content}
.cell{display:flex;flex-direction:column;gap:14px}
.cap{font:600 15px/1.2 Inter;color:#d9d6e6;letter-spacing:0}
.cap small{display:block;font-weight:400;color:#8a87a0;margin-top:3px;font-size:12.5px}
.frame{position:relative;width:390px;height:844px;border-radius:48px;overflow:hidden;background:VAR_BG;color:VAR_INK;box-shadow:0 0 0 1px rgba(255,255,255,.08),0 30px 80px rgba(0,0,0,.5)}
.frame.tint::after{content:"";position:absolute;inset:0;z-index:0;pointer-events:none;background:radial-gradient(ellipse 120% 46% at 50% -4%,var(--ch-wash),transparent 72%)}
.status{position:absolute;top:0;left:0;right:0;height:54px;display:flex;align-items:flex-end;justify-content:space-between;padding:0 34px 8px 40px;font:600 16px/1 Inter;z-index:5}
.status .r{display:flex;gap:6px;align-items:center}
.batt{width:25px;height:12px;border-radius:4px;border:1.3px solid currentColor;opacity:.9;position:relative}
.batt::after{content:"";position:absolute;inset:1.5px;right:5px;border-radius:2px;background:currentColor}
.island{position:absolute;top:11px;left:50%;transform:translateX(-50%);width:122px;height:35px;border-radius:20px;background:#000;z-index:6}
.homebar{position:absolute;bottom:8px;left:50%;transform:translateX(-50%);width:138px;height:5px;border-radius:3px;background:VAR_INK;opacity:.85;z-index:9}
.content{position:absolute;inset:54px 0 0 0;padding:6px 16px 120px;z-index:1}
.bar{display:flex;align-items:center;justify-content:space-between;height:44px;margin-bottom:2px}
.gbtn{height:44px;min-width:44px;padding:0 12px;border-radius:22px;display:inline-flex;align-items:center;justify-content:center;gap:14px;color:VAR_INK;background:VAR_GLASSCTL;border:1px solid VAR_GLASSEDGE;box-shadow:inset 0 1px 0 VAR_GLASSHI,0 4px 14px rgba(0,0,0,VAR_SHADOW);backdrop-filter:blur(22px) saturate(1.7)}
.gbtn.txt{font:600 16px/1 Inter;padding:0 16px}
.lt{font:600 34px/40px Manrope;letter-spacing:-.025em;margin:4px 0 3px}
.sub{font:400 15px/20px Inter;color:VAR_INK2;margin-bottom:14px}
.seg{display:flex;padding:4px;border-radius:22px;background:VAR_WELL;border:1px solid VAR_HAIR;margin-bottom:18px}
.seg div{flex:1;height:36px;border-radius:18px;display:flex;align-items:center;justify-content:center;gap:7px;font:600 14.5px/1 Inter;color:VAR_INK2}
.seg div.on{background:VAR_RAISED;color:VAR_INK;box-shadow:inset 0 1px 0 VAR_GLASSHI,0 2px 8px rgba(0,0,0,VAR_SHADOW)}
.cnt{font:600 12px/1 Inter;padding:3px 7px;border-radius:9px;background:VAR_COUNTBG;color:VAR_INK}
.seg .on .cnt{background:VAR_ACCENT;color:VAR_ACCENTINK}
.sect{display:flex;justify-content:space-between;align-items:baseline;font:600 13px/1 Inter;color:VAR_INK3;letter-spacing:.02em;margin:18px 4px 10px;text-transform:uppercase}
.sect:first-of-type{margin-top:4px}
.card{position:relative;border-radius:24px;padding:14px 14px 14px;background:VAR_GLASS;margin-bottom:12px;box-shadow:0 VAR_CSY VAR_CSB rgba(0,0,0,VAR_CSA)}
.card::before{content:"";position:absolute;inset:0;border-radius:inherit;padding:1px;background:linear-gradient(165deg,VAR_EDGETOP,VAR_EDGEMID 38%,VAR_EDGELOW);-webkit-mask:linear-gradient(#000 0 0) content-box,linear-gradient(#000 0 0);-webkit-mask-composite:xor;mask-composite:exclude;pointer-events:none}
.card.lit{background:radial-gradient(ellipse 105% 190% at -10% 18%,var(--glow),transparent 68%),VAR_GLASS}
.card.read .title{color:VAR_INK2;font-weight:500}
.card.read .body{color:VAR_INK3}
.row{display:flex;gap:12px;align-items:flex-start}
.tile{flex:none;width:40px;height:40px;border-radius:12px;display:flex;align-items:center;justify-content:center;background:var(--tile);color:var(--ch);position:relative}
.tile.lg{width:64px;height:64px;border-radius:19px}
.tile.sm{width:30px;height:30px;border-radius:9px}
.dot{position:absolute;top:-3px;left:-3px;width:11px;height:11px;border-radius:6px;background:VAR_ACCENT;box-shadow:0 0 0 2.5px VAR_DOTRING}
.col{flex:1;min-width:0}
.meta{display:flex;align-items:center;gap:6px;font:600 13px/18px Inter;color:VAR_INK2;height:20px}
.meta .t{font-weight:400;color:VAR_INK3}
.meta .sp{flex:1}
.pill{display:inline-flex;align-items:center;gap:4px;height:22px;padding:0 8px 0 6px;border-radius:11px;font:600 12px/1 Inter;letter-spacing:0}
.pill.urgent{background:VAR_DANGERBG;color:VAR_DANGERTX}
.pill.high{background:VAR_WARNBG;color:VAR_WARNTX}
.pill.quiet{color:VAR_INK3;padding:0}
.title{font:600 16px/21px Inter;letter-spacing:-.012em;margin-top:2px}
.body{font:400 14.5px/20px Inter;color:VAR_INK2;margin-top:2px}
.acts{display:flex;gap:8px;margin-top:12px;flex-wrap:wrap}
.abtn{height:36px;padding:0 14px;border-radius:18px;display:inline-flex;align-items:center;gap:6px;font:600 14px/1 Inter;background:VAR_BTN;color:VAR_INK;border:1px solid VAR_HAIR}
.abtn.pri{background:VAR_ACCENT;color:VAR_ACCENTINK;border-color:transparent}
.stack{position:relative;margin-bottom:22px}
.stack .card{margin-bottom:0;z-index:2}
.stack::before,.stack::after{content:"";position:absolute;left:10px;right:10px;height:30px;border-radius:0 0 22px 22px;background:VAR_GLASS;border:1px solid VAR_HAIR;border-top:0}
.stack::before{bottom:-7px;z-index:1;opacity:.85}
.stack::after{left:22px;right:22px;bottom:-13px;z-index:0;opacity:.55}
.more{display:flex;align-items:center;justify-content:space-between;margin-top:12px;padding-top:11px;border-top:1px solid VAR_HAIR;font:500 13.5px/1 Inter;color:VAR_INK2}
.more b{font-weight:600;color:VAR_INK}
.thumb{margin-top:10px;height:118px;border-radius:14px;background:linear-gradient(135deg,#2b3a55,#4a2f52 60%,#7a4a3a);position:relative;overflow:hidden}
.thumb span{position:absolute;left:10px;bottom:9px;font:600 11.5px/1 Inter;color:#fff;background:rgba(0,0,0,.45);padding:5px 8px;border-radius:9px}
.tabwrap{position:absolute;left:16px;right:16px;bottom:24px;display:flex;gap:10px;z-index:8;align-items:center}
.tabbar{flex:1;height:62px;border-radius:31px;display:flex;padding:4px;background:VAR_GLASSCTL;border:1px solid VAR_GLASSEDGE;box-shadow:inset 0 1px 0 VAR_GLASSHI,0 10px 30px rgba(0,0,0,VAR_SHADOW2);backdrop-filter:blur(26px) saturate(1.8)}
.tab{flex:1;border-radius:27px;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:3px;font:600 10.5px/1 Inter;color:VAR_INK;letter-spacing:0}
.tab.on{background:VAR_TABON;color:VAR_ACCENTTX}
.tabround{width:62px;height:62px;border-radius:31px;display:flex;align-items:center;justify-content:center;background:VAR_GLASSCTL;border:1px solid VAR_GLASSEDGE;box-shadow:inset 0 1px 0 VAR_GLASSHI,0 10px 30px rgba(0,0,0,VAR_SHADOW2);backdrop-filter:blur(26px) saturate(1.8)}
.tiles{display:grid;grid-template-columns:1fr 1fr;gap:12px;margin-bottom:6px}
.big{position:relative;border-radius:24px;padding:14px;background:radial-gradient(ellipse 130% 120% at 0% 0%,var(--glow),transparent 66%),VAR_GLASS;min-height:132px;display:flex;flex-direction:column;justify-content:space-between;box-shadow:0 VAR_CSY VAR_CSB rgba(0,0,0,VAR_CSA)}
.big::before{content:"";position:absolute;inset:0;border-radius:inherit;padding:1px;background:linear-gradient(165deg,VAR_EDGETOP,VAR_EDGEMID 38%,VAR_EDGELOW);-webkit-mask:linear-gradient(#000 0 0) content-box,linear-gradient(#000 0 0);-webkit-mask-composite:xor;mask-composite:exclude}
.big .top{display:flex;justify-content:space-between;align-items:flex-start}
.big .nm{font:600 17px/22px Inter;letter-spacing:-.015em}
.big .ls{font:400 13px/17px Inter;color:VAR_INK2;margin-top:1px;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden}
.group{position:relative;border-radius:24px;background:VAR_GLASS;box-shadow:0 VAR_CSY VAR_CSB rgba(0,0,0,VAR_CSA);margin-bottom:12px}
.group::before{content:"";position:absolute;inset:0;border-radius:inherit;padding:1px;background:linear-gradient(165deg,VAR_EDGETOP,VAR_EDGEMID 38%,VAR_EDGELOW);-webkit-mask:linear-gradient(#000 0 0) content-box,linear-gradient(#000 0 0);-webkit-mask-composite:xor;mask-composite:exclude;pointer-events:none}
.li{display:flex;align-items:center;gap:12px;padding:11px 14px;min-height:62px;position:relative}
.li+.li::before{content:"";position:absolute;top:0;left:66px;right:14px;height:1px;background:VAR_HAIR}
.li .nm{font:600 16px/21px Inter;letter-spacing:-.012em}
.li .ls{font:400 13.5px/18px Inter;color:VAR_INK2;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}
.li .tr{display:flex;flex-direction:column;align-items:flex-end;gap:6px;font:400 12.5px/1 Inter;color:VAR_INK3;flex:none}
.li .val{font:400 15px/1 Inter;color:VAR_INK2;display:flex;align-items:center;gap:4px}
.badge{min-width:22px;height:22px;padding:0 7px;border-radius:11px;background:VAR_ACCENT;color:VAR_ACCENTINK;font:700 12.5px/22px Inter;text-align:center}
.badge.q{background:VAR_COUNTBG;color:VAR_INK}
.hero{display:flex;flex-direction:column;align-items:center;text-align:center;padding:6px 0 16px}
.hero .nm{font:650 28px/34px Manrope;letter-spacing:-.02em;margin-top:12px}
.hero .ad{font:500 12.5px/18px ui-monospace,"DejaVu Sans Mono",monospace;color:VAR_INK3;margin-top:2px;letter-spacing:0}
.chips{display:flex;gap:8px;margin-top:12px;flex-wrap:wrap;justify-content:center}
.chip{height:32px;padding:0 12px 0 10px;border-radius:16px;display:inline-flex;align-items:center;gap:6px;font:600 13.5px/1 Inter;background:VAR_BTN;border:1px solid VAR_HAIR;color:VAR_INK}
.scrim{position:absolute;inset:0;background:VAR_SCRIM;z-index:10}
.sheet{position:absolute;left:8px;right:8px;bottom:8px;top:96px;border-radius:38px;background:VAR_SHEET;z-index:11;padding:8px 16px 20px;border:1px solid VAR_GLASSEDGE;box-shadow:0 -10px 50px rgba(0,0,0,VAR_SHADOW2);backdrop-filter:blur(30px) saturate(1.6)}
.grab{width:36px;height:5px;border-radius:3px;background:VAR_INK3;margin:0 auto 8px}
.shbar{display:flex;justify-content:space-between;align-items:center;height:44px;margin-bottom:10px}
.shbar .ttl{font:600 17px/1 Inter}
.lbl{font:600 13px/1 Inter;color:VAR_INK3;text-transform:uppercase;letter-spacing:.02em;margin:16px 4px 8px}
.field{height:50px;border-radius:16px;background:VAR_WELL;border:1px solid VAR_HAIR;display:flex;align-items:center;padding:0 14px;font:500 17px/1 Inter;justify-content:space-between}
.field small{font:400 13px/1 ui-monospace,monospace;color:VAR_INK3}
.icons{display:grid;grid-template-columns:repeat(7,1fr);gap:8px}
.icons div{aspect-ratio:1;border-radius:13px;display:flex;align-items:center;justify-content:center;background:VAR_WELL;color:VAR_INK2}
.icons div.on{background:var(--tile);color:var(--ch);box-shadow:0 0 0 2px var(--ch)}
.sw{display:flex;gap:10px;justify-content:space-between}
.sw i{width:34px;height:34px;border-radius:17px;display:block;position:relative}
.sw i.on{box-shadow:0 0 0 2.5px VAR_SHEETSOLID,0 0 0 5px currentColor}
.toggle{width:51px;height:31px;border-radius:16px;background:VAR_ACCENT;position:relative;flex:none}
.toggle::after{content:"";position:absolute;top:2px;right:2px;width:27px;height:27px;border-radius:14px;background:#fff;box-shadow:0 2px 5px rgba(0,0,0,.25)}
.toggle.off{background:VAR_TRACK}.toggle.off::after{right:auto;left:2px}
.themes{display:grid;grid-template-columns:repeat(3,1fr);gap:12px 12px}
.tw{min-width:0}
.tw .tn{font:500 12px/1.2 Inter;color:VAR_INK2;margin-top:6px;text-align:center;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;letter-spacing:0}
.th{border-radius:16px;height:70px;position:relative;overflow:hidden;border:1px solid VAR_HAIR}
.th .mini{position:absolute;left:9px;right:9px;top:10px;height:28px;border-radius:9px}
.th .ac{position:absolute;left:10px;bottom:12px;width:26px;height:6px;border-radius:3px}
.th .l2{position:absolute;left:42px;bottom:12px;width:40px;height:6px;border-radius:3px;opacity:.5}
.th.on{box-shadow:0 0 0 2.5px VAR_ACCENT}
.th.on::after{content:"";position:absolute;right:6px;top:6px;width:16px;height:16px;border-radius:8px;background:VAR_ACCENT}
.lock .clock{font:600 92px/1 Inter;letter-spacing:-.04em;text-align:center;margin-top:34px;color:VAR_INK;opacity:.95}
.lock .date{font:600 20px/1 Inter;text-align:center;color:VAR_INK;opacity:.8;margin-top:30px}
.note{border-radius:26px;padding:13px 14px;background:VAR_NOTE;border:1px solid VAR_GLASSEDGE;box-shadow:inset 0 1px 0 VAR_GLASSHI,0 8px 24px rgba(0,0,0,VAR_SHADOW);backdrop-filter:blur(30px) saturate(1.8);margin-bottom:10px}
.note .title{font-size:15.5px;margin-top:0}.note .body{font-size:14.5px}
.note .meta{font-size:13px}
.note .tile{border-radius:50%;background:color-mix(in srgb,var(--ch) 74%,#000);color:#fff}
.appb{position:absolute;right:-5px;bottom:-5px;width:19px;height:19px;border-radius:6px;background:linear-gradient(140deg,#2a2346,#15121f);border:1.5px solid VAR_NOTESOLID;display:flex;align-items:center;justify-content:center}
.appb i{width:7px;height:7px;border-radius:4px;background:VAR_ACCENT;display:block;box-shadow:0 0 0 2.5px rgba(167,155,245,.35)}
.nacts{display:flex;gap:8px;margin-top:8px}
.nacts div{flex:1;height:46px;border-radius:23px;background:VAR_NOTE;border:1px solid VAR_GLASSEDGE;display:flex;align-items:center;justify-content:center;font:600 15px/1 Inter;backdrop-filter:blur(30px) saturate(1.8)}
.ic{flex:none}
"""

def theme_vars(t):
    c = t["colors"]; bd = t["backdrop"]; dark = t["mode"] == "dark"; k = bd.get("strength", 1.0)
    canvas = c["canvas"][:7]
    base = mix(bd["deep"], c["accent"][:7], .15) if dark else mix(canvas, c["accent"][:7], .05)
    layers = []
    if dark: layers.append(f"linear-gradient(to bottom,transparent 0%,{rgba(bd['deep'],.16)} 45%,{rgba(bd['deep'],.55)} 100%)")
    else: layers.append(f"radial-gradient(ellipse 120% 90% at 50% 45%,{rgba(canvas,.45)},transparent 75%)")
    for g in bd["glows"]:
        col = c[g["colour"]][:7]; a = min(1, g["alpha"] * k * (1.9 if dark else 1.25))
        layers.append(f"radial-gradient(ellipse {g['rx']*100:.0f}% {g['ry']*100:.0f}% at {g['x']*100:.0f}% {g['y']*100:.0f}%,{rgba(col,a)},transparent 72%)")
    bg = ",".join(layers) + "," + base
    acc = c["accent"][:7]
    v = {
     "BG": bg, "INK3": rgba(c["ink3"]), "INK2": rgba(c["ink2"]), "INK": c["ink"][:7],
     "ACCENTINK": c["accentInk"][:7], "ACCENTTX": (acc if dark else mix(acc, c["ink"][:7], .35)), "ACCENT": acc,
     "GLASSCTL": "rgba(255,255,255,.085)" if dark else "rgba(255,255,255,.58)",
     "GLASSEDGE": "rgba(255,255,255,.16)" if dark else "rgba(255,255,255,.9)",
     "GLASSHI": "rgba(255,255,255,.14)" if dark else "rgba(255,255,255,.95)",
     "SHADOW2": ".38" if dark else ".14", "SHADOW": ".22" if dark else ".08",
     "GLASS": rgba(c["glass"]) if dark else "rgba(255,255,255,.60)",
     "RAISED": "rgba(255,255,255,.13)" if dark else "rgba(255,255,255,.95)",
     "WELL": "rgba(0,0,0,.26)" if dark else rgba(c["ink"][:7], .055),
     "HAIR": "rgba(255,255,255,.075)" if dark else rgba(c["ink"][:7], .08),
     "BTN": "rgba(255,255,255,.10)" if dark else rgba(c["ink"][:7], .06),
     "COUNTBG": "rgba(255,255,255,.14)" if dark else rgba(c["ink"][:7], .10),
     "EDGETOP": rgba(mix(acc, "#FFFFFF", .35), .50) if dark else "rgba(255,255,255,1)",
     "EDGEMID": "rgba(255,255,255,.07)" if dark else "rgba(255,255,255,.75)",
     "EDGELOW": "rgba(255,255,255,.03)" if dark else rgba(c["ink"][:7], .06),
     "CSY": "0" if dark else "3px", "CSB": "0" if dark else "10px", "CSA": "0" if dark else ".07",
     "DOTRING": mix(base, "#000000", .15) if dark else "#FFFFFF",
     "DANGERBG": rgba(c["danger"][:7], .18), "DANGERTX": c["danger"][:7] if dark else mix(c["danger"][:7], c["ink"][:7], .25),
     "WARNBG": rgba(c["warning"][:7], .18), "WARNTX": c["warning"][:7] if dark else mix(c["warning"][:7], c["ink"][:7], .35),
     "TABON": "rgba(255,255,255,.13)" if dark else rgba(c["ink"][:7], .07),
     "SCRIM": "rgba(8,6,14,.55)" if dark else "rgba(40,30,50,.28)",
     "SHEETSOLID": mix(canvas, "#FFFFFF", .04) if dark else mix(canvas, "#FFFFFF", .5),
     "SHEET": rgba(mix(canvas, acc, .06), .90) if dark else rgba(mix(canvas, "#FFFFFF", .5), .92),
     "TRACK": "rgba(255,255,255,.16)" if dark else rgba(c["ink"][:7], .14),
     "NOTESOLID": mix(base, "#FFFFFF", .10) if dark else "#FFFFFF",
     "NOTE": "rgba(255,255,255,.10)" if dark else "rgba(255,255,255,.66)",
    }
    return v

def chan(t, key):
    """channel colour set per theme: (colour, tile bg, glow)"""
    c = t["colors"]; dark = t["mode"] == "dark"
    table = {"love": c["danger"], "gold": c["warning"], "foam": c["info"], "iris": c["accent"], "pine": c["positive"],
             "rose": "#EBBCBA" if dark else "#D7827E", "leaf": "#A6D189" if dark else "#5E8D4E", "sky": "#8CAAEE" if dark else "#4A6FB5"}
    col = table[key][:7]
    if not dark: col = mix(col, c["ink"][:7], .12)
    return f"--ch:{col};--tile:{rgba(col,.19 if dark else .16)};--glow:{rgba(col,.36 if dark else .24)};--ch-wash:{rgba(col,.30 if dark else .22)}"

def status():
    return f'<div class="island"></div><div class="status"><span>9:41</span><span class="r">{ic("wifi",17,2.2)}<span class="batt"></span></span></div>'
def tabbar(on):
    tabs = [("tray", "Inbox"), ("grid", "Channels"), ("gear", "Settings")]
    h = "".join(f'<div class="tab{" on" if n == on else ""}">{ic(i,23,2.0)}<span>{n}</span></div>' for i, n in tabs)
    return f'<div class="tabwrap"><div class="tabbar">{h}</div><div class="tabround">{ic("search",24,2.1)}</div></div><div class="homebar"></div>'
def pill(kind):
    return {"urgent": f'<span class="pill urgent">{ic("bolt",12,2.4)}Urgent</span>', "high": f'<span class="pill high">{ic("up2",12,2.6)}High</span>',
            "low": f'<span class="pill quiet">{ic("down",13,2.2)}</span>', "": ""}[kind]
def msg(t, ch, icon, name, when, title, body="", pr="", unread=True, acts=None, extra="", cls=""):
    a = ""
    if acts: a = '<div class="acts">' + "".join(f'<span class="abtn{" pri" if i == 0 else ""}">{x}</span>' for i, x in enumerate(acts)) + "</div>"
    d = '<span class="dot"></span>' if unread else ""
    b = f'<div class="body">{body}</div>' if body else ""
    return (f'<div class="card {"lit" if unread else "read"} {cls}" style="{chan(t,ch)}"><div class="row"><div class="tile">{ic(icon,21,2.0)}{d}</div>'
            f'<div class="col"><div class="meta"><span>{name}</span><span class="t">· {when}</span><span class="sp"></span>{pill(pr)}</div>'
            f'<div class="title">{title}</div>{b}{extra}{a}</div></div></div>')

def f_inbox(t):
    m = [
     '<div class="bar"><span></span><span class="gbtn">' + ic("filter",21,2.1) + ic("dots",21) + '</span></div>',
     '<div class="lt">Inbox</div><div class="sub">4 unread · 2 need attention</div>',
     '<div class="seg"><div class="on">All</div><div>Unread <span class="cnt">4</span></div><div>Important <span class="cnt">2</span></div></div>',
     '<div class="sect"><span>Today</span></div>',
     msg(t, "love", "pulse", "Uptime", "now", "Plex is down", "No answer from plex.nateshome.net for 2 minutes.", "urgent", True, ["Restart Plex", "Open status"]),
     msg(t, "foam", "server", "BeastNAS", "12 min", "Disk 3 is running hot", "52 °C, above your 50 °C warning level.", "high", True),
     '<div class="stack">' + msg(t, "gold", "film", "Media", "25 min", "The Bear · S04E03 is ready", "", "low", True,
         extra='<div class="more"><span><b>5 more</b> from Media</span>' + ic("chevr",16,2.2) + '</div>') + '</div>',
     msg(t, "iris", "term", "Cody", "1 h", "Reply finished · Pulser plan", "", "", False),
    ]
    return f'<div class="frame">{status()}<div class="content">{"".join(m)}</div>{tabbar("Inbox")}</div>'

def f_channels(t):
    def big(ch, icon, name, last, n, pr=""):
        return (f'<div class="big" style="{chan(t,ch)}"><div class="top"><div class="tile">{ic(icon,21,2.0)}</div>'
                f'{"<span class=badge>%d</span>" % n if n else ""}</div><div><div class="nm">{name}</div><div class="ls">{last}</div></div></div>')
    def li(ch, icon, name, last, when, n=0, muted=False):
        tr = f'<span>{when}</span>' + (f'<span class="badge q">{n}</span>' if n else (ic("belloff",16,2.0) if muted else ""))
        return (f'<div class="li" style="{chan(t,ch)}"><div class="tile">{ic(icon,21,2.0)}</div><div class="col"><div class="nm">{name}</div>'
                f'<div class="ls">{last}</div></div><div class="tr">{tr}</div></div>')
    m = [
     '<div class="bar"><span></span><span class="gbtn">' + ic("plus",22,2.2) + ic("dots",21) + '</span></div>',
     '<div class="lt">Channels</div><div class="sub">8 channels · 2 muted</div>',
     '<div class="sect"><span>Pinned</span></div>',
     '<div class="tiles">' + big("love", "pulse", "Uptime", "Plex is down", 1) + big("foam", "server", "BeastNAS", "Disk 3 is running hot", 1) + '</div>',
     '<div class="sect"><span>All channels</span></div>',
     '<div class="group">' + li("gold", "film", "Media", "The Bear · S04E03 is ready", "25 min", 6)
       + li("rose", "repeat", "Reprise", "Elfen Lied S1: 3 to look at", "48 min", 2)
       + li("iris", "term", "Cody", "Reply finished · Pulser plan", "1 h", 0, True)
       + li("leaf", "home", "Home", "Furnace filter due in 3 days", "Tue")
       + li("sky", "archive", "Backups", "Backup ran: documents", "Mon", 0, True) + '</div>',
    ]
    return f'<div class="frame">{status()}<div class="content">{"".join(m)}</div>{tabbar("Channels")}</div>'

def f_channel(t):
    m = [
     '<div class="bar"><span class="gbtn">' + ic("chevl",22,2.3) + '</span><span class="gbtn">' + ic("bell",21,2.0) + ic("dots",21) + '</span></div>',
     f'<div class="hero" style="{chan(t,"love")}"><div class="tile lg">{ic("pulse",33,2.0)}</div><div class="nm">Uptime</div>'
     '<div class="ad">beastnas-server · ntfy.nateshome.net</div>'
     f'<div class="chips"><span class="chip">{ic("bell",15,2.2)}High and urgent</span><span class="chip">{ic("clock",15,2.2)}Breaks through Focus</span></div></div>',
     '<div class="sect"><span>Today</span><span>3</span></div>',
     msg(t, "love", "pulse", "Uptime", "now", "Plex is down", "No answer from plex.nateshome.net for 2 minutes.", "urgent", True, ["Restart Plex", "Open status"]),
     msg(t, "love", "pulse", "Uptime", "07:14", "Scrypted is back up", "Down for 3 minutes.", "", False),
     msg(t, "love", "pulse", "Uptime", "07:11", "Scrypted is down", "", "urgent", False),
    ]
    return f'<div class="frame tint" style="{chan(t,"love")}">{status()}<div class="content">{"".join(m)}</div>{tabbar("Channels")}</div>'

def f_custom(t):
    names = ["pulse","server","film","home","shield","term","repeat","archive","bell","bolt","cart","drop","cam","wifi","leaf","car","mail","star","lock","sun","flame"]
    icons = "".join(f'<div class="{"on" if n == "pulse" else ""}">{ic(n,21,2.0)}</div>' for n in names)
    keys = ["love","gold","rose","leaf","pine","foam","sky","iris"]
    sw = "".join(f'<i class="{"on" if k == "love" else ""}" style="{chan(t,k)};background:var(--ch);color:var(--ch)"></i>' for k in keys)
    under = f_channels(t).replace('<div class="frame">', '').rsplit("</div>", 1)[0]
    sheet = (f'<div class="scrim"></div><div class="sheet" style="{chan(t,"love")}"><div class="grab"></div>'
      '<div class="shbar"><span class="gbtn txt">Cancel</span><span class="ttl">Customise</span><span class="gbtn txt" style="background:VAR_ACCENT;color:VAR_ACCENTINK;border-color:transparent">Done</span></div>'
      + msg(t, "love", "pulse", "Uptime", "now", "Plex is down", "This is how messages from this channel look.", "urgent", True)
      + '<div class="lbl">Name</div><div class="field"><span>Uptime</span><small>beastnas-server</small></div>'
      + f'<div class="lbl">Icon</div><div class="icons">{icons}</div>'
      + f'<div class="lbl">Colour</div><div class="sw">{sw}</div>'
      + '<div class="lbl">Notifications</div><div class="field" style="height:54px"><span style="font-size:16px">Show this icon on alerts</span><span class="toggle"></span></div></div>')
    return f'<div class="frame">{under}{sheet}</div>'

def f_appearance(t, dark_ids, light_ids):
    def sw(tid, on):
        x = T[tid]; c = x["colors"]; v = theme_vars(x)
        return (f'<div class="tw"><div class="th{" on" if on else ""}" style="background:{v["BG"]}"><div class="mini" style="background:{v["GLASS"]};border:1px solid {v["EDGEMID"]}"></div>'
                f'<div class="ac" style="background:{c["accent"][:7]}"></div><div class="l2" style="background:{c["ink"][:7]}"></div></div><div class="tn">{html.escape(x["name"])}</div></div>')
    cur = t["id"]
    m = [
     '<div class="bar"><span class="gbtn">' + ic("chevl",22,2.3) + '</span><span></span></div>',
     '<div class="lt" style="font-size:30px">Appearance</div><div class="sub">One theme for dark, one for light.</div>',
     '<div class="seg"><div class="on">Match system</div><div>Light</div><div>Dark</div></div>',
     f'<div class="sect"><span>Dark theme</span><span>20</span></div><div class="themes">{"".join(sw(i, i == cur or (t["mode"]=="light" and i=="rose-pine")) for i in dark_ids[:6])}</div>',
     f'<div class="sect"><span>Light theme</span><span>20</span></div><div class="themes">{"".join(sw(i, i == cur or (t["mode"]=="dark" and i=="rose-pine-dawn")) for i in light_ids[:3])}</div>',
     '<div class="sect"><span>Look</span></div><div class="group">'
     '<div class="li" style="min-height:54px"><div class="col"><div class="nm">Channel glow on cards</div></div><span class="toggle"></span></div>'
     '</div>',
    ]
    return f'<div class="frame">{status()}<div class="content">{"".join(m)}</div>{tabbar("Settings")}</div>'

def f_lock(t):
    def note(ch, icon, name, when, title, body, pr=""):
        return (f'<div class="note" style="{chan(t,ch)}"><div class="row"><div class="tile">{ic(icon,21,2.0)}<span class="appb"><i></i></span></div>'
                f'<div class="col"><div class="meta"><span>{name}</span><span class="sp"></span><span class="t">{when}</span></div><div class="title">{title}</div><div class="body">{body}</div></div></div></div>')
    m = ['<div class="lock"><div class="date">Thursday, 10 December</div><div class="clock">9:41</div></div><div style="height:150px"></div>',
         note("love", "pulse", "Uptime", "now", "Plex is down", "No answer from plex.nateshome.net for 2 minutes."),
         '<div class="nacts"><div>Restart Plex</div><div>Open status</div></div><div style="height:10px"></div>',
         note("foam", "server", "BeastNAS", "12 min ago", "Disk 3 is running hot", "52 °C, above your 50 °C warning level.")]
    return f'<div class="frame">{status()}<div class="content" style="padding:0 12px">{"".join(m)}</div><div class="homebar"></div></div>'

def board(tid):
    t = T[tid]; v = theme_vars(t)
    dark_ids = [x["id"] for x in T.values() if x["mode"] == "dark"]; light_ids = [x["id"] for x in T.values() if x["mode"] == "light"]
    cells = [("Inbox", "Unread cards are lit by their channel's colour; read ones go quiet.", f_inbox(t)),
             ("Channels", "Friendly names, icons and colours. Pinned ones are big tiles.", f_channels(t)),
             ("One channel", "The page takes the channel's colour.", f_channel(t)),
             ("Customise a channel", "Name, icon and colour with a live preview.", f_custom(t)),
             ("Appearance", "20 dark and 20 light themes, one slot each.", f_appearance(t, dark_ids, light_ids)),
             ("Lock screen", "The channel's icon on the alert, with its action buttons.", f_lock(t))]
    body = "".join(f'<div class="cell"><div class="cap">{a}<small>{b}</small></div>{c}</div>' for a, b, c in cells)
    doc = f'<!doctype html><meta charset="utf-8"><style>{CSS}</style><div class="board">{body}</div>'
    for k in sorted(v, key=len, reverse=True): doc = doc.replace("VAR_" + k, v[k])
    open(f"board-{tid}.html", "w").write(doc)
    one = f'<!doctype html><meta charset="utf-8"><style>{CSS}body{{background:transparent}}.board{{grid-template-columns:390px;padding:20px}}</style><div class="board"><div class="cell">{f_inbox(t)}</div></div>'
    for k in sorted(v, key=len, reverse=True): one = one.replace("VAR_" + k, v[k])
    open(f"inbox-{tid}.html", "w").write(one)

for tid in sys.argv[1:]: board(tid)
