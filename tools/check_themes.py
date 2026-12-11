#!/usr/bin/env python3
"""python3 check_themes.py themes.json  -> exit 1 if any required composited-contrast rule fails (Lucent s3)."""
import json, re, sys, math
BODY, CTRL = 4.5, 3.0
def P(s):
    m = re.fullmatch(r"#([0-9A-Fa-f]{6})([0-9A-Fa-f]{2})?", s); assert m, s
    h = m.group(1); return [int(h[i:i+2], 16)/255 for i in (0,2,4)], int(m.group(2),16)/255 if m.group(2) else 1.0
def over(fg, under, a=None):                      # composite straight-alpha fg over opaque rgb
    (c, al) = fg; al = al if a is None else a
    return [x*al + u*(1-al) for x, u in zip(c, under)]
def lin(c): return c/12.92 if c <= .04045 else ((c+.055)/1.055)**2.4
def Y(c): return .2126*lin(c[0]) + .7152*lin(c[1]) + .0722*lin(c[2])
def ratio(a, b): hi, lo = sorted((Y(a), Y(b)), reverse=True); return (hi+.05)/(lo+.05)
# ---- shared recipes (the app mirrors these: App/Theme/Theme.swift, App/Theme/Backdrop.swift, InboxCore ChannelColour) ----
PILL = 0.14                     # priority pill fill (tone over the card)
CARD_LIGHT_FILL = 0.62          # light-theme card fill: the glass role, raised to at least this alpha (6.4: no shadow, a firmer fill)
WASH_DARK, WASH_LIGHT = 0.36, 0.24   # unread card wash, at its peak, before scaling by the theme's strength
TILE_DARK, TILE_LIGHT = 0.19, 0.16   # icon tile fill (channel colour over the card)
PAGE_WASH_DARK, PAGE_WASH_LIGHT = 0.16, 0.10   # the tint on a channel page, at its top edge
CHANNEL_HUES = [32, 55, 80, 118, 148, 180, 207, 240, 268, 298, 335, 5]   # OKLCH hue angle of the 12 named channel hues
CHANNEL_L = {"dark": 0.80, "light": 0.46}
CHANNEL_C = 0.13
def srgb_enc(v): v = max(0.0, min(1.0, v)); return 12.92*v if v <= .0031308 else 1.055*v**(1/2.4) - .055
def oklch_to_lin(L, C, h):
    a, b = C*math.cos(math.radians(h)), C*math.sin(math.radians(h))
    l_, m_, s_ = L + .3963377774*a + .2158037573*b, L - .1055613458*a - .0638541728*b, L - .0894841775*a - 1.2914855480*b
    l, m, s = l_**3, m_**3, s_**3
    return (4.0767416621*l - 3.3077115913*m + .2309699292*s, -1.2684380046*l + 2.6097574011*m - .3413193965*s, -.0041960863*l - .7034186147*m + 1.7076147010*s)
def channel_rgb(index, mode):
    """One of the 12 channel hues for a theme mode: fixed OKLCH lightness, chroma reduced until it fits sRGB."""
    L, h = CHANNEL_L[mode], CHANNEL_HUES[index % 12]
    lo, hi = 0.0, CHANNEL_C
    def fits(c): return all(-0.0005 <= v <= 1.0005 for v in oklch_to_lin(L, c, h))
    if fits(hi): c = hi
    else:
        for _ in range(24):
            mid = (lo + hi)/2
            if fits(mid): lo = mid
            else: hi = mid
        c = lo
    return [srgb_enc(v) for v in oklch_to_lin(L, c, h)]
def mixc(a, b, t): return [x + (y - x)*t for x, y in zip(a, b)]
def derived_text(tone, surface, ink, floor=BODY):
    """A tone as small text: the tone itself, else mixed toward ink in 5 % steps until it reads (App/Theme/Theme.swift `readable`)."""
    for step in range(21):
        c = mixc(tone, ink, step*.05)
        if ratio(c, surface) >= floor: return c
    return ink
def backdrop_grounds(t):
    """The backdrop recipe of PLAN 6.4 at its worst for text: dark veil and light centre lift only help, so they are left out."""
    R = {k: P(v) for k, v in t["colors"].items()}; bd = t["backdrop"]; dark = t["mode"] == "dark"
    k = bd.get("strength", 1.0); mult = 1.9 if dark else 1.25
    acc = R["accent"][0]; canvas = R["canvas"][0]; deep = P(bd["deep"])[0]
    base = mixc(deep, acc, .15) if dark else mixc(canvas, acc, .05)
    g = {"base": base}; stack = base
    for gl in bd["glows"]:
        a = min(1.0, gl["alpha"]*k*mult); col = R[gl["colour"]][0]
        g["glow:"+gl["colour"]] = over((col, 1), base, a); stack = over((col, 1), stack, a)
    return g
def card_fill(R, dark):
    c, a = R["glass"]
    return (c, a) if dark else ((1, 1, 1), max(a, CARD_LIGHT_FILL)) if False else ([1.0, 1.0, 1.0], max(a, CARD_LIGHT_FILL))
# ---- distinctness (ported from Marquee): no two themes of one mode share a lightness/chroma recipe; hue is ignored ----
TOL = {"Lc": 0.03, "Cc": 0.02, "lift": 0.02, "La": 0.06, "Ca": 0.05, "Li": 0.03, "Ci": 0.015}
MIN_GAP = 1.0
def oklab(rgb):
    r, g, b = (lin(c) for c in rgb)
    l = .4122214708*r + .5363325363*g + .0514459929*b; m = .2119034982*r + .6806995451*g + .1073969566*b
    s = .0883024619*r + .2817188376*g + .6299787005*b
    l, m, s = (math.copysign(abs(x)**(1/3), x) for x in (l, m, s))
    return (.2104542553*l + .7936177850*m - .0040720468*s, 1.9779984951*l - 2.4285922050*m + .4505937099*s,
            .0259040371*l + .7827717662*m - .8086757660*s)
def oklch(rgb):
    L, a, b = oklab(rgb); return L, math.hypot(a, b)
def structure(t):
    R = {k: P(v) for k, v in t["colors"].items()}; canvas = R["canvas"][0]
    sheet = over(R["sheet"], canvas); Lc, Cc = oklch(canvas); Ls, _ = oklch(sheet)
    La, Ca = oklch(over(R["accent"], canvas)); Li, Ci = oklch(over(R["ink"], canvas))
    return {"Lc": Lc, "Cc": Cc, "lift": Ls - Lc, "La": La, "Ca": Ca, "Li": Li, "Ci": Ci}
def recipe_gap(a, b): return max(abs(a[k] - b[k])/TOL[k] for k in TOL)
def check(t):
    R = {k: P(v) for k, v in t["colors"].items()}; bd = t["backdrop"]; dark = t["mode"] == "dark"; mode = t["mode"]
    canvas = R["canvas"][0]; k = bd.get("strength", 1.0)
    grounds = {"canvas": canvas}
    grounds.update(backdrop_grounds(t))
    fails, worst, warns = [], {}, []
    def need(name, r, floor):
        worst[name] = min(worst.get(name, 99), r)
        if r < floor: fails.append(f"{name} {r:.2f}<{floor}")
    ink_c = R["ink"][0]
    for gn, g in grounds.items():
        card = over(card_fill(R, dark), g)
        surf = {"ground": g, "sheet": over(R["sheet"], g), "glass": over(R["glass"], g), "card": card,
                "raised": over(R["glassRaised"], over(R["glass"], g))}          # raised card sits on a glass card
        for sn, s in surf.items():
            for ink in ("ink", "ink2"): need(f"{ink}/{sn}", ratio(over(R[ink], s), s), BODY)
            if gn != "canvas": continue                                                      # controls sit on flat surfaces
            need(f"track/{sn}", ratio(over(R["ink"], s, .60), s), CTRL)                       # readable slider track
            need(f"accent/{sn}", ratio(over(R["accent"], s), s), CTRL)                        # accent as a control/glyph
            need(f"focus/{sn}", ratio(over(R["focus"], s), s), CTRL) if sn == "ground" else None
            for kk in ("positive", "warning", "danger", "info", "live"):                      # advisory: use derived *Text for words
                r = ratio(over(R[kk], s), s); warns.append(f"{kk}/{sn} {r:.2f}") if r < CTRL else None
    acc = over(R["accent"], canvas)
    need("accentInk/accent", ratio(over(R["accentInk"], acc), acc), BODY)
    foc = over(R["focus"], canvas); need("focusInk/focus", ratio(over(R["focusInk"], foc), foc), BODY)
    # channel wash (6.6): text over the strongest unread wash, every hue, on the brightest backdrop; glyph over its tile
    wash_a = (WASH_DARK if dark else WASH_LIGHT) * max(.25, min(1.0, k/.6))
    page_a = (PAGE_WASH_DARK if dark else PAGE_WASH_LIGHT) * max(.25, min(1.0, k/.6))
    for gn in [n for n in grounds if n != "canvas"]:
        g = grounds[gn]; card = over(card_fill(R, dark), g)
        for i in range(12):
            col = channel_rgb(i, mode)
            washed = over((col, 1), card, wash_a)
            for ink in ("ink", "ink2"): need(f"{ink}/wash", ratio(over(R[ink], washed), washed), BODY)
            tile = over((col, 1), washed, TILE_DARK if dark else TILE_LIGHT)
            need("glyph/tile", ratio(col, tile), CTRL)
            page = over((col, 1), g, page_a)
            for ink in ("ink", "ink2"): need(f"{ink}/pagewash", ratio(over(R[ink], page), page), BODY)
            # priority pills: the tone as words on its own 18 % fill over the (washed) card
            for tone in ("danger", "warning"):
                fill = over((R[tone][0], 1), washed, PILL)
                need(f"{tone}Text/pill", ratio(derived_text(over(R[tone], washed), fill, ink_c), fill), BODY)
    return fails, worst, sorted(set(warns))
def main(path):
    d = json.load(open(path)); th = d["themes"]; bad = 0
    ids = [t["id"] for t in th]; assert len(set(ids)) == len(ids), "duplicate id"
    nd = sum(t["mode"] == "dark" for t in th); nl = sum(t["mode"] == "light" for t in th)
    if (nd, nl) != (20, 20) or d["default"] != "rose-pine": print(f"COVERAGE FAIL dark={nd} light={nl} default={d['default']}"); bad += 1
    for t in th:
        assert list(t["colors"]) == d["roles"], f"{t['id']}: roles must be exactly the 20 Lucent names, in order"
        f, w, wr = check(t); bad += bool(f)
        print(f"{'FAIL' if f else 'ok  '} {t['id']:<22} {t['mode']:<5} ink {w['ink/ground']:.1f} ink2 {w['ink2/sheet']:.1f} acc {w['accent/sheet']:.1f}" + (f"  !! {'; '.join(f[:4])}" if f else "") + (f"  [advisory {len(wr)}]" if wr else "") + f"  k={t['backdrop'].get('strength',1):.2f}")
    for mode in ("dark", "light"):
        ts = [t for t in th if t["mode"] == mode]; st = {t["id"]: structure(t) for t in ts}
        pairs = sorted((recipe_gap(st[a["id"]], st[b["id"]]), a["id"], b["id"]) for i, a in enumerate(ts) for b in ts[i+1:])
        print(f"{mode}: closest pairs " + ", ".join(f"{x}~{y} {d:.2f}" for d, x, y in pairs[:3]))
        for d, x, y in pairs:
            if d < MIN_GAP: print(f"SAME RECIPE {x} ~ {y} {d:.2f}"); bad += 1
    print(f"RESULT: {'PASS' if not bad else 'FAIL'} ({len(th)} themes, {bad} failing)"); return 1 if bad else 0
if __name__ == "__main__": sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "themes.json"))
