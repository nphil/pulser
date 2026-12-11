#!/usr/bin/env python3
"""python3 check_themes.py pulser-themes.json  -> exit 1 if any required composited-contrast rule fails (Lucent s3)."""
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
def check(t):
    R = {k: P(v) for k, v in t["colors"].items()}; bd = t["backdrop"]
    canvas = R["canvas"][0]; deep = P(bd["deep"])[0]
    # every backdrop the UI can sit on: flat canvas, deep, each glow at peak alpha (alone and all three stacked), mesh extremes
    grounds = {"canvas": canvas, "deep": deep}
    stack = canvas
    k = bd.get("strength", 1.0)                      # global multiplier the builder solved for (<= 1)
    for g in bd["glows"]:
        col = R[g["colour"]][0]
        grounds["glow:"+g["colour"]] = over((col, 1), canvas, g["alpha"]*k); stack = over((col, 1), stack, g["alpha"]*k)
    grounds["glow:all"] = stack
    for tok in bd["mesh"]["colours"]:
        n, _, a = tok.partition("/")
        if n in R and a: grounds["mesh:"+tok] = over((R[n][0], 1), canvas, float(a)*k)
    fails, worst, warns = [], {}, []
    def need(name, r, floor):
        worst[name] = min(worst.get(name, 99), r)
        if r < floor: fails.append(f"{name} {r:.2f}<{floor}")
    for gn, g in grounds.items():
        surf = {"ground": g, "sheet": over(R["sheet"], g), "glass": over(R["glass"], g),
                "raised": over(R["glassRaised"], over(R["glass"], g))}          # raised card sits on a glass card
        for sn, s in surf.items():
            for ink in ("ink", "ink2"): need(f"{ink}/{sn}", ratio(over(R[ink], s), s), BODY)
            if gn not in ("canvas", "deep"): continue                                        # controls sit on flat surfaces
            need(f"track/{sn}", ratio(over(R["ink"], s, .60), s), CTRL)                       # readable slider track
            need(f"accent/{sn}", ratio(over(R["accent"], s), s), CTRL)                        # accent as a control/glyph
            need(f"focus/{sn}", ratio(over(R["focus"], s), s), CTRL) if sn == "ground" else None
            for kk in ("positive", "warning", "danger", "info", "live"):                      # advisory: use derived *Text for words
                r = ratio(over(R[kk], s), s); warns.append(f"{kk}/{sn} {r:.2f}") if r < CTRL else None
    acc = over(R["accent"], canvas)
    need("accentInk/accent", ratio(over(R["accentInk"], acc), acc), BODY)
    foc = over(R["focus"], canvas); need("focusInk/focus", ratio(over(R["focusInk"], foc), foc), BODY)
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
    print(f"RESULT: {'PASS' if not bad else 'FAIL'} ({len(th)} themes, {bad} failing)"); return 1 if bad else 0
if __name__ == "__main__": sys.exit(main(sys.argv[1] if len(sys.argv) > 1 else "pulser-themes.json"))
