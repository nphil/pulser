#!/usr/bin/env python3
"""Build pulser-themes.json: Lucent roles from Stashify's generated CSS (+3 originals from Marquee), plus a backdrop block."""
import json, re, sys
CSS = "/data/home/stashify/web/src/styles/themes.generated.css"
MQ = "/data/home/marquee-ios/Resources/themes.json"
ROLES = "canvas sheet scrim glass glassRaised edge edgeRaised ink ink2 ink3 focus focusInk trackOff accent accentInk positive warning danger info live".split()
# id, display name, one-line mood, licence, source
DARK = [
 ("rose-pine","Rosé Pine","Dusky violet and rose; the house default","MIT","marquee"),
 ("rose-pine-moon","Rosé Pine Moon","Softer, lighter iris dusk","MIT","marquee"),
 ("catppuccin-mocha","Catppuccin Mocha","Warm mauve pastels on cocoa-navy","MIT","stashify"),
 ("catppuccin-macchiato","Catppuccin Macchiato","Mid-dark lavender-blue","MIT","stashify"),
 ("catppuccin-frappe","Catppuccin Frappé","Dusty, low-contrast blue-grey","MIT","stashify"),
 ("tokyo-night","Tokyo Night","Neon city, deep indigo","MIT","stashify"),
 ("tokyo-night-storm","Tokyo Night Storm","Stormier, lighter slate-blue","MIT","stashify"),
 ("dracula","Dracula","Vivid purple and pink on charcoal-violet","MIT","stashify"),
 ("nord","Nord","Arctic blue-grey, frosty accents","MIT","stashify"),
 ("gruvbox-dark","Gruvbox Dark","Retro warm brown, orange and cream","MIT","stashify"),
 ("everforest-dark","Everforest Dark","Soft forest green-grey","MIT","stashify"),
 ("kanagawa-wave","Kanagawa Wave","Ukiyo-e ink blue and persimmon","MIT","stashify"),
 ("one-dark","One Dark","Atom classic, calm blue-grey","MIT","stashify"),
 ("ayu-mirage","Ayu Mirage","Dusk blue with golden accent","MIT","stashify"),
 ("github-dark","GitHub Dark","Neutral, crisp, familiar","MIT","stashify"),
 ("nightfox","Nightfox","Deep blue-teal night","MIT","stashify"),
 ("material-palenight","Material Palenight","Purple-blue Material night","MIT","stashify"),
 ("solarized-dark","Solarized Dark","Deep teal, precision-tuned classic","MIT","stashify"),
 ("noir","Noir","True-black OLED, bone accent","original","marquee"),
 ("ember","Ember","Glowing orange on warm brown-black","original","marquee"),
]
LIGHT = [
 ("rose-pine-dawn","Rosé Pine Dawn","Warm parchment, iris accent","MIT","marquee"),
 ("catppuccin-latte","Catppuccin Latte","Creamy lavender light","MIT","stashify"),
 ("tokyo-night-day","Tokyo Night Day","Cool daylight blue-grey","MIT","stashify"),
 ("gruvbox-light","Gruvbox Light","Retro cream paper","MIT","stashify"),
 ("everforest-light","Everforest Light","Pale sage and straw","MIT","stashify"),
 ("solarized-light","Solarized Light","Warm cream, teal and orange","MIT","stashify"),
 ("one-light","One Light","Atom light, clean blue","MIT","stashify"),
 ("ayu-light","Ayu Light","Bright white, orange accent","MIT","stashify"),
 ("github-light","GitHub Light","Neutral, crisp, familiar","MIT","stashify"),
 ("kanagawa-lotus","Kanagawa Lotus","Washi paper and ink","MIT","stashify"),
 ("dayfox","Dayfox","Warm sand with teal-blue","MIT","stashify"),
 ("dawnfox","Dawnfox","Soft rose-lavender morning","MIT","stashify"),
 ("material-lighter","Material Lighter","Airy white, teal accent","MIT","stashify"),
 ("flexoki-light","Flexoki Light","Inky paper, warm and readable","MIT","stashify"),
 ("night-owl-light","Night Owl Light","Cool white, daylight owl","MIT","stashify"),
 ("papercolor-light","PaperColor Light","Print-like, muted red and blue","MIT","stashify"),
 ("selenized-light","Selenized Light","Tuned-contrast cream","MIT","stashify"),
 ("alucard","Alucard","Dracula's light twin, cream with purple","MIT","stashify"),
 ("oxocarbon-light","Oxocarbon Light","IBM Carbon cool white","Apache-2.0","stashify"),
 ("paper","Paper","Newsprint white, ink-blue accent","original","marquee"),
]
css = open(CSS).read()
def stash(i):
    m = re.search(r'\[data-theme="%s"\]\{([^}]*)\}' % re.escape(i), css)
    d = dict(p.split(":",1) for p in m.group(1).split(";") if p)
    camel = lambda k: re.sub(r"-(\w)", lambda x: x.group(1).upper(), k[6:])
    return {camel(k): v for k, v in d.items() if camel(k) in ROLES}
mq = {t["id"]: t["colors"] for t in json.load(open(MQ))["themes"]}
def hx(h): return [int(h[i:i+2],16) for i in (1,3,5)]
def mix(a,b,t): return "#%02X%02X%02X" % tuple(round(x+(y-x)*t) for x,y in zip(hx(a),hx(b)))
def backdrop(c, dark):
    can = c["canvas"][:7]
    deep = mix(can, "#000000", .35) if dark else mix(can, "#FFFFFF", .0)
    a = (.22,.12,.12) if dark else (.30,.16,.16)
    return {"deep": deep,
      "glows": [{"colour":"accent","x":.06,"y":-.10,"rx":1.1,"ry":.60,"alpha":a[0]},
                {"colour":"live","x":1.04,"y":0.0,"rx":.9,"ry":.55,"alpha":a[1]},
                {"colour":"info","x":.50,"y":1.25,"rx":1.0,"ry":.70,"alpha":a[2]}],
      "mesh": {"cols":3,"rows":3,"colours":["accent/.55","info/.40","deep","live/.30","accent/.34","info/.26","deep","accent/.30","deep"]},
      "veil": {"top":0.0,"mid":.28,"bottom":.8} if dark else {"radial":.45},
      "card": {"radius":24,"fillBlur":0,"stroke":"edge","shadow":[0,6,18,.25] if dark else [0,2,4,.12]},
      "motion": {"driftSeconds":40,"fps":10}}
sys.path.insert(0, __import__("os").path.dirname(__file__) or ".")
import check_themes as ck
def fix_focus(c):          # light palettes ship a white focus ring (1.0:1 on cream); use ink instead (as Marquee did for Dawn)
    can = ck.P(c["canvas"])[0]
    if ck.ratio(ck.over(ck.P(c["focus"]), can), can) < 3: c["focus"], c["focusInk"] = c["ink"][:7] + "FA", c["canvas"][:7]
def solve(t):              # largest backdrop.strength in (0,1] whose composited worst case passes; 0 if none
    for k in [1 - i*0.025 for i in range(0, 38)]:
        t["backdrop"]["strength"] = round(k, 3)
        if not ck.check(t)[0]: return
    t["backdrop"]["strength"] = 0
out = {"schema":"lucent-colour-roles/1+pulser-backdrop/1","default":"rose-pine","roles":ROLES,"themes":[]}
for mode, lst in (("dark",DARK),("light",LIGHT)):
    for i,n,mood,lic,src in lst:
        c = stash(i) if src=="stashify" else mq[i]
        c = {r:c[r] for r in ROLES}
        fix_focus(c)
        t = {"id":i,"name":n,"mode":mode,"mood":mood,"licence":lic,"colors":c,"backdrop":backdrop(c, mode=="dark")}
        solve(t); out["themes"].append(t)
json.dump(out, open(sys.argv[1] if len(sys.argv)>1 else "pulser-themes.json","w"), ensure_ascii=False, indent=1)
print(len(out["themes"]), "themes")
