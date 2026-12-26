"""Prints the icon as HTML: "square" (Discord crops it to a circle) or "tile" (rounded, for macOS)."""
import math, sys

def arc(r, side, half):
    a = math.radians(half)
    x, y = 512 + side * r * math.cos(a), r * math.sin(a)
    return f'M{x:.1f} {512 - y:.1f}A{r} {r} 0 0 {1 if side > 0 else 0} {x:.1f} {512 + y:.1f}'

grid = "".join(f'<path d="M{p} 0V1024M0 {p}H1024" stroke="#00c8ff" stroke-opacity="{.13 if (p - 512) % 128 == 0 else .05}" stroke-width="2"/>'
               for p in range(32, 1024, 32))
waves = "".join(f'<path d="{arc(r, s, h)}" stroke="{c}"/>'
                for r, h, c in [(338, 40, "#00d4ff"), (418, 33, "#1a75ff")] for s in (-1, 1))
art = f'''<rect width="1024" height="1024" fill="#040608"/>{grid}
<circle cx="512" cy="512" r="440" fill="url(#halo)"/>
<g filter="url(#glow)"><g fill="none" stroke-linecap="round" stroke-width="30">{waves}</g>
<image href="knot.png" x="252" y="256" width="520" height="520"/></g>'''
defs = '''<radialGradient id="halo"><stop offset="0" stop-color="#00d4ff" stop-opacity=".22"/><stop offset="1" stop-color="#00d4ff" stop-opacity="0"/></radialGradient>
<filter id="glow" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur in="SourceGraphic" stdDeviation="9" result="a"/><feGaussianBlur in="SourceGraphic" stdDeviation="30" result="b"/>
<feComponentTransfer in="b" result="b2"><feFuncA type="linear" slope=".6"/></feComponentTransfer><feMerge><feMergeNode in="b2"/><feMergeNode in="a"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>'''
if sys.argv[1] == "tile":
    art = (f'<g clip-path="url(#tile)"><g transform="translate(100 100) scale(.8047)">{art}</g></g>'
           '<rect x="102" y="102" width="820" height="820" rx="183" fill="none" stroke="#00aaff" stroke-opacity=".35" stroke-width="4"/>')
print(f'<!DOCTYPE html><style>*{{margin:0}}html{{background:transparent}}svg{{display:block}}</style>'
      f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024"><defs>{defs}</defs>{art}</svg>')
