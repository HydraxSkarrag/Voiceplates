"""Prints the icon as HTML: "square" (Discord crops it to a circle) or "tile" (rounded, for macOS).

A nameplate with a picture and a voice, the same as in Sources/Voiceplates/MenuBarIcon.swift."""
import sys

grid = "".join(f'<path d="M{p} 0V1024M0 {p}H1024" stroke="#00c8ff" stroke-opacity="{.13 if (p - 512) % 128 == 0 else .05}" stroke-width="2"/>'
               for p in range(32, 1024, 32))
voice = "".join(f'<rect x="{x - 24}" y="{-h / 2}" width="48" height="{h}" rx="24"/>' for x, h in [(22, 96), (108, 210), (194, 120)])
art = f'''<rect width="1024" height="1024" fill="#040608"/>{grid}
<circle cx="512" cy="512" r="470" fill="url(#halo)"/>
<g filter="url(#glow)"><g transform="translate(512 512) scale(1.25)">
<rect x="-320" y="-180" width="640" height="360" rx="180" fill="#06121c" stroke="url(#voice)" stroke-width="34"/>
<g fill="url(#voice)"><circle cx="-140" r="86"/>{voice}</g></g></g>'''
defs = '''<radialGradient id="halo"><stop offset="0" stop-color="#00d4ff" stop-opacity=".22"/><stop offset="1" stop-color="#00d4ff" stop-opacity="0"/></radialGradient>
<linearGradient id="voice" gradientUnits="userSpaceOnUse" x1="-320" y1="0" x2="320" y2="0"><stop offset=".3" stop-color="#00d4ff"/><stop offset="1" stop-color="#2b85ff"/></linearGradient>
<filter id="glow" x="-20%" y="-30%" width="140%" height="160%"><feGaussianBlur in="SourceGraphic" stdDeviation="9" result="a"/><feGaussianBlur in="SourceGraphic" stdDeviation="30" result="b"/>
<feComponentTransfer in="b" result="b2"><feFuncA type="linear" slope=".6"/></feComponentTransfer><feMerge><feMergeNode in="b2"/><feMergeNode in="a"/><feMergeNode in="SourceGraphic"/></feMerge></filter>
<clipPath id="tile"><rect x="100" y="100" width="824" height="824" rx="185"/></clipPath>'''
if sys.argv[1] == "tile":
    art = (f'<g clip-path="url(#tile)"><g transform="translate(100 100) scale(.8047)">{art}</g></g>'
           '<rect x="102" y="102" width="820" height="820" rx="183" fill="none" stroke="#00aaff" stroke-opacity=".35" stroke-width="4"/>')
print(f'<!DOCTYPE html><style>*{{margin:0}}html{{background:transparent}}svg{{display:block}}</style>'
      f'<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024"><defs>{defs}</defs>{art}</svg>')
