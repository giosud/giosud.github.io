"""Genera le icone cartoon degli strumenti (SVG 64x64) per BandApp."""
import os, sys

OUT = sys.argv[1]
os.makedirs(OUT, exist_ok=True)

INK = "#2d2a32"
BRASS = "#f5b82e"
BRASS_HI = "#ffe08a"
SILVER = "#dfe3ea"
BLACKWOOD = "#3d3d52"
WOOD = "#c0743f"
WOOD_HI = "#e39a5f"
RED = "#e4572e"
SKIN = "#fff3d6"

BG = {"wood": "#dff0ff", "brass": "#fff1cc", "perc": "#ffe1dc", "string": "#ece3ff", "gen": "#e2f5e6"}


def svg(bg, body):
    return (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">'
            f'<circle cx="32" cy="32" r="31" fill="{BG[bg]}"/>'
            f'<g stroke="{INK}" stroke-width="2.2" stroke-linejoin="round" stroke-linecap="round">{body}</g></svg>')


def tube(d, w=8, color=BRASS):
    """Tubo in stile cartoon: contorno scuro + riempimento + riflesso."""
    return (f'<path d="{d}" fill="none" stroke="{INK}" stroke-width="{w + 4.4}"/>'
            f'<path d="{d}" fill="none" stroke="{color}" stroke-width="{w}"/>'
            f'<path d="{d}" fill="none" stroke="{BRASS_HI if color == BRASS else "#ffffff"}" stroke-width="{max(w / 4, 1.2)}" opacity=".7" transform="translate(-1 -1)"/>')


def keys(points, r=1.8):
    return "".join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="{SILVER}" stroke-width="1.4"/>' for x, y in points)


icons = {}

# --- Legni ---------------------------------------------------------------
icons["flauto"] = svg("wood", f'''
<g transform="rotate(-35 32 32)">
  <rect x="5" y="28.5" width="54" height="7" rx="3.5" fill="{SILVER}"/>
  <rect x="9" y="26" width="7" height="12" rx="2.5" fill="#c9ced8"/>
  <path d="M8 31 H56" stroke="#ffffff" stroke-width="1.4" opacity=".8"/>
  {keys([(24,32),(30,32),(36,32),(42,32),(48,32)], 2.2)}
</g>''')

icons["ottavino"] = svg("wood", f'''
<g transform="rotate(-35 32 32)">
  <rect x="13" y="28.5" width="38" height="7" rx="3.5" fill="{BLACKWOOD}"/>
  <rect x="16" y="27" width="6" height="10" rx="2.5" fill="{SILVER}"/>
  <rect x="44" y="28" width="7" height="8" rx="2" fill="{SILVER}"/>
  {keys([(28,32),(33,32),(38,32)], 2)}
</g>''')


def reed_body(bell_r, color, length=40, keys_on=True, mouth="reed"):
    top = 32 - length / 2
    bottom = 32 + length / 2
    body = (f'<path d="M29 {top + 4} L35 {top + 4} L{35 + 1} {bottom - 2} L{29 - 1} {bottom - 2} Z" fill="{color}"/>'
            f'<path d="M{29 - 1} {bottom - 3} Q32 {bottom - 6} {35 + 1} {bottom - 3} L{32 + bell_r} {bottom + 4} Q32 {bottom + 7} {32 - bell_r} {bottom + 4} Z" fill="{color}"/>')
    if mouth == "reed":
        body += f'<path d="M30.5 {top - 2} L33.5 {top - 2} L34 {top + 4} L30 {top + 4} Z" fill="#e8c27a"/>'
    else:  # bocchino di clarinetto con legatura
        body += (f'<path d="M30 {top - 4} Q32 {top - 6} 34 {top - 4} L35 {top + 4} L29 {top + 4} Z" fill="{BLACKWOOD}"/>'
                 f'<rect x="28.6" y="{top}" width="6.8" height="3" rx="1" fill="{SILVER}"/>')
    if keys_on:
        ys = [top + 10 + i * 5.5 for i in range(5)]
        body += keys([(32, y) for y in ys], 1.9)
        body += f'<path d="M35.5 {top + 9} V{top + 28}" stroke="{SILVER}" stroke-width="1.6"/>'
    return body


icons["oboe"] = svg("wood", f'<g transform="rotate(30 32 32)">{reed_body(4, BLACKWOOD, 42)}</g>')
icons["clarinetto"] = svg("wood", f'<g transform="rotate(30 32 32)">{reed_body(6.5, BLACKWOOD, 40, mouth="clar")}</g>')

icons["clarinetto-basso"] = svg("wood", f'''
<g transform="rotate(12 32 32)">
  {tube("M30 12 Q30 6 36 6 L40 7", 3.5, SILVER)}
  <rect x="27" y="11" width="8" height="34" rx="2" fill="{BLACKWOOD}"/>
  {keys([(31,18),(31,24),(31,30),(31,36)], 2)}
  <path d="M27 43 Q27 54 36 55 Q44 55 45 47 L40 46 Q39 50 36 50 Q33 50 33 45 Z" fill="{SILVER}"/>
  <ellipse cx="42.5" cy="46.5" rx="3.2" ry="1.6" fill="#b9bfca" transform="rotate(10 42.5 46.5)"/>
</g>''')

icons["fagotto"] = svg("wood", f'''
<g transform="rotate(18 32 32)">
  <rect x="24" y="9" width="8" height="46" rx="3" fill="{WOOD}"/>
  <rect x="32" y="16" width="7" height="39" rx="3" fill="{WOOD_HI}"/>
  <rect x="23" y="7" width="10" height="5" rx="2" fill="{SILVER}"/>
  <rect x="23" y="50" width="17" height="7" rx="3" fill="{SILVER}"/>
  {tube("M35 18 Q36 10 44 9 L48 11", 2.4, SILVER)}
  <path d="M47 9 L52 8 L52.5 11.5 L48 12.5 Z" fill="#e8c27a"/>
  {keys([(28,22),(28,30),(35.5,28),(35.5,36)], 2)}
</g>''')

# --- Sax -------------------------------------------------------------------
icons["sax"] = svg("brass", f'''
  {tube("M26 12 L28 40 Q30 52 39 51 Q46 50 46 42 L45 36", 9)}
  <path d="M38.5 33 Q45 29 51.5 33 L50 39 Q45 36.5 40 39 Z" fill="{BRASS}"/>
  <ellipse cx="45" cy="34" rx="6.2" ry="2.3" fill="#c98d16" transform="rotate(-8 45 34)"/>
  {tube("M26 12 Q25 6 19 7", 3.2)}
  <path d="M19.5 5 L14 6.5 L14.5 9.5 L20 8.6 Z" fill="{BLACKWOOD}"/>
  {keys([(27.5,20),(28,27),(28.6,34),(31.5,43)], 2.3)}
''')

icons["sax-soprano"] = svg("brass", f'''
<g transform="rotate(32 32 32)">
  <path d="M30.2 9 L33.8 9 L37 47 L27 47 Z" fill="{BRASS}"/>
  <path d="M27 46 Q32 44 37 46 L41 54 Q32 57 23 54 Z" fill="{BRASS}"/>
  <ellipse cx="32" cy="54" rx="9" ry="2.6" fill="#c98d16"/>
  <path d="M30.5 4 L33.5 4 L33.8 9.5 L30.2 9.5 Z" fill="{BLACKWOOD}"/>
  <path d="M31 12 L31.6 44" stroke="{BRASS_HI}" stroke-width="1.4"/>
  {keys([(32,18),(32.4,25),(32.8,32),(33.2,39)], 2.2)}
</g>''')

# --- Ottoni ------------------------------------------------------------------
icons["tromba"] = svg("brass", f'''
  {tube("M10 30 L40 30", 4)}
  {tube("M22 30 L22 40 Q22 44 26 44 L38 44 Q42 44 42 40 L42 34", 4)}
  <path d="M39 26.5 Q46 27 50 21 L54 21 L54 39 L50 39 Q46 33 39 33.5 Z" fill="{BRASS}"/>
  <ellipse cx="54" cy="30" rx="2.8" ry="9" fill="#c98d16"/>
  <rect x="25" y="22" width="4" height="15" rx="1.5" fill="{BRASS}"/>
  <rect x="30.5" y="22" width="4" height="15" rx="1.5" fill="{BRASS}"/>
  <rect x="36" y="22" width="4" height="15" rx="1.5" fill="{BRASS}"/>
  <rect x="24.2" y="18.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <rect x="29.7" y="18.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <rect x="35.2" y="18.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <path d="M7 27.5 L11 28.5 L11 31.5 L7 32.5 Z" fill="{SILVER}"/>
''')

icons["flicorno"] = svg("brass", f'''
  {tube("M10 34 L22 34", 4)}
  {tube("M22 34 L22 44 Q22 48 27 48 L36 48 Q40 48 40 44 L40 38", 5)}
  <path d="M33 32 Q37 30 41 20 L50 14 Q56 22 54 28 L45 34 Q40 37 35 37 Z" fill="{BRASS}"/>
  <ellipse cx="50.5" cy="20.5" rx="4.5" ry="8.5" fill="#c98d16" transform="rotate(-38 50.5 20.5)"/>
  <rect x="23" y="26" width="4.2" height="14" rx="1.5" fill="{BRASS}"/>
  <rect x="28.5" y="26" width="4.2" height="14" rx="1.5" fill="{BRASS}"/>
  <rect x="22.3" y="22.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <rect x="27.8" y="22.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <path d="M7 31.5 L11 32.5 L11 35.5 L7 36.5 Z" fill="{SILVER}"/>
''')

icons["corno"] = svg("brass", f'''
  {tube("M32 14 A16 16 0 1 0 47 37", 5.5)}
  {tube("M32 22 A8.5 8.5 0 1 1 25 34", 3.5)}
  <path d="M43 34 Q50 40 51 50 L59 47 Q58 37 47 30 Z" fill="{BRASS}"/>
  <ellipse cx="55" cy="48.5" rx="4.4" ry="2.4" fill="#c98d16" transform="rotate(-20 55 48.5)"/>
  <rect x="29" y="27" width="10" height="4" rx="1.5" fill="{SILVER}"/>
  {tube("M32 14 L22 12", 2.6)}
  <path d="M22 10.2 L17.5 11 L17.5 14 L22 13.8 Z" fill="{SILVER}"/>
''')

icons["trombone"] = svg("brass", f'''
  {tube("M8 40 L46 40 Q52 40 52 34 Q52 28 46 28 L22 28", 3.2)}
  {tube("M22 28 L22 22", 3.2)}
  {tube("M14 34 L36 34", 3.2)}
  <path d="M20 23 Q20 18 17 12 L10 6 L4 14 L12 18 Q16 21 16 24 Z" fill="{BRASS}"/>
  <ellipse cx="7" cy="10" rx="2.8" ry="6.5" fill="#c98d16" transform="rotate(42 7 10)"/>
  <rect x="44" y="37" width="4" height="6" rx="1.2" fill="{SILVER}"/>
  <path d="M5 37.5 L9 38.5 L9 41.5 L5 42.5 Z" fill="{SILVER}"/>
''')

icons["euphonium"] = svg("brass", f'''
  {tube("M26 50 Q18 50 18 40 L18 28 Q18 22 24 22", 6)}
  <path d="M30 46 L34 14 Q34 9 30 6 L50 6 Q44 10 42 14 L40 46 Q40 54 30 54 Q24 54 24 48 Z" fill="{BRASS}"/>
  <ellipse cx="40" cy="6.5" rx="10" ry="2.8" fill="#c98d16"/>
  <path d="M36 18 L33.5 44" stroke="{BRASS_HI}" stroke-width="1.6"/>
  <rect x="21" y="30" width="4" height="12" rx="1.5" fill="{BRASS}"/>
  <rect x="26" y="30" width="4" height="12" rx="1.5" fill="{BRASS}"/>
  <rect x="20.2" y="26.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <rect x="25.2" y="26.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  {tube("M24 22 L14 18", 2.6)}
  <path d="M14.4 16 L10 15.6 L9.6 18.6 L13.8 19.6 Z" fill="{SILVER}"/>
''')

icons["tuba"] = svg("brass", f'''
  {tube("M22 54 Q12 54 12 43 L12 30 Q12 24 18 24", 7)}
  <path d="M26 50 L30 16 Q30 10 24 5 L54 5 Q44 10 42 16 L40 50 Q40 58 28 58 Q21 58 21 51 Z" fill="{BRASS}"/>
  <ellipse cx="39" cy="5.5" rx="15" ry="3.4" fill="#c98d16"/>
  <path d="M34 20 L31 48" stroke="{BRASS_HI}" stroke-width="1.8"/>
  <rect x="15" y="32" width="4.2" height="13" rx="1.5" fill="{BRASS}"/>
  <rect x="20.2" y="32" width="4.2" height="13" rx="1.5" fill="{BRASS}"/>
  <rect x="14.3" y="28.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  <rect x="19.5" y="28.5" width="5.6" height="3.5" rx="1.5" fill="{SILVER}"/>
  {tube("M18 24 L10 19", 2.6)}
  <path d="M10.6 17 L6.4 16.2 L5.8 19.2 L9.8 20.4 Z" fill="{SILVER}"/>
''')

# --- Archi -----------------------------------------------------------------
icons["contrabbasso"] = svg("string", f'''
<g transform="rotate(-18 32 32)">
  <path d="M32 26 Q22 26 22 33 Q22 37 25 39 Q18 42 19 50 Q21 59 32 59 Q43 59 45 50 Q46 42 39 39 Q42 37 42 33 Q42 26 32 26 Z" fill="{WOOD}"/>
  <path d="M27 44 Q29 46 27 49 M37 44 Q35 46 37 49" fill="none" stroke-width="1.8"/>
  <rect x="30" y="6" width="4" height="30" rx="1.5" fill="{BLACKWOOD}"/>
  <path d="M30 6 Q28 2 32 1.5 Q36 2 34 6 Z" fill="{WOOD}"/>
  <rect x="28" y="51" width="8" height="2.6" rx="1" fill="{BLACKWOOD}"/>
  <path d="M31 8 V52 M33 8 V52" stroke="#f4e9c8" stroke-width=".9"/>
</g>''')

# --- Percussioni -----------------------------------------------------------
icons["timpani"] = svg("perc", f'''
  <path d="M12 26 L52 26 Q52 48 32 49 Q12 48 12 26 Z" fill="#d9844a"/>
  <path d="M16 31 Q30 36 47 31" fill="none" stroke="#f2b07e" stroke-width="2"/>
  <ellipse cx="32" cy="26" rx="20" ry="6" fill="{SKIN}"/>
  <path d="M22 48 L17 58 M42 48 L47 58 M32 49 V58" stroke-width="2.6"/>
  <path d="M40 18 L52 6" stroke-width="2.4"/><circle cx="39" cy="19" r="3.4" fill="#ffffff"/>
''')

icons["tamburo"] = svg("perc", f'''
  <path d="M13 28 L13 44 Q13 51 32 51 Q51 51 51 44 L51 28 Z" fill="{RED}"/>
  <path d="M13 34 L20 46 L27 34 L34 46 L41 34 L48 46" fill="none" stroke="#ffd166" stroke-width="2"/>
  <ellipse cx="32" cy="28" rx="19" ry="6.5" fill="{SKIN}"/>
  <path d="M13 44 Q13 51 32 51 Q51 51 51 44" fill="none" stroke-width="2.2"/>
  <path d="M20 23 L46 6" stroke="#c0743f" stroke-width="3.4"/>
  <path d="M44 23 L18 6" stroke="#c0743f" stroke-width="3.4"/>
  <circle cx="46.5" cy="5.6" r="2.4" fill="#e39a5f"/><circle cx="17.5" cy="5.6" r="2.4" fill="#e39a5f"/>
''')

bars = ["#ff6b6b", "#ffa94d", "#ffd43b", "#69db7c", "#4dabf7", "#9775fa"]
bar_svg = ""
for i, c in enumerate(bars):
    x = 10 + i * 7.5
    h = 30 - i * 2.6
    bar_svg += f'<rect x="{x}" y="{24 + (30 - h) / 2}" width="6" height="{h}" rx="2" fill="{c}"/>'
icons["glockenspiel"] = svg("perc", f'''
  <path d="M7 26 L56 32 M7 52 L56 46" stroke-width="2.4"/>
  {bar_svg}
  <path d="M36 18 L50 4" stroke-width="2.4"/><circle cx="35" cy="19" r="3.4" fill="#ffffff"/>
''')

icons["grancassa"] = svg("perc", f'''
  <ellipse cx="32" cy="34" rx="20" ry="20" fill="{RED}"/>
  <ellipse cx="32" cy="34" rx="15" ry="15" fill="{SKIN}"/>
  <path d="M32 19 V49 M17 34 H47" stroke="#ffd166" stroke-width="1.6" opacity=".9"/>
  <path d="M22 56 L26 50 M42 56 L38 50" stroke-width="2.6"/>
  <path d="M50 10 L40 22" stroke="#c0743f" stroke-width="3.4"/><circle cx="39" cy="23.5" r="4" fill="#ffffff"/>
''')

icons["piatti"] = svg("perc", f'''
  <ellipse cx="22" cy="30" rx="15" ry="5.5" fill="{BRASS}" transform="rotate(-25 22 30)"/>
  <ellipse cx="42" cy="30" rx="15" ry="5.5" fill="{BRASS}" transform="rotate(25 42 30)"/>
  <circle cx="22" cy="30" r="2.4" fill="#c98d16"/><circle cx="42" cy="30" r="2.4" fill="#c98d16"/>
  <path d="M14 20 L18 16 M50 20 L46 16 M10 30 L5 30 M54 30 L59 30" stroke-width="2"/>
  <path d="M32 36 V54 M26 54 H38" stroke-width="2.6"/>
''')

icons["arpa"] = svg("string", f'''
  <path d="M16 56 L16 12 Q22 6 30 12 Q42 22 50 24 L52 30 Z" fill="none" stroke="{INK}" stroke-width="7"/>
  <path d="M16 56 L16 12 Q22 6 30 12 Q42 22 50 24 L52 30" fill="none" stroke="{WOOD}" stroke-width="4"/>
  <path d="M16 56 L52 30" stroke="{INK}" stroke-width="7"/><path d="M16 56 L52 30" stroke="{WOOD_HI}" stroke-width="4"/>
  <path d="M22 13 V51 M28 15 V47 M34 18 V43 M40 21 V39 M46 23.5 V34.5" stroke="#f4e9c8" stroke-width="1.2"/>
  <rect x="11" y="54" width="12" height="5" rx="2" fill="{WOOD}"/>
''')

white = "".join(f'<rect x="{10 + i * 6.3}" y="30" width="6.3" height="20" rx="1" fill="#ffffff" stroke-width="1.6"/>' for i in range(7))
black = "".join(f'<rect x="{14.2 + i * 6.3}" y="30" width="3.6" height="11" rx="1" fill="{INK}" stroke-width="1"/>' for i in (0, 1, 3, 4, 5))
icons["pianoforte"] = svg("gen", f'''
  <path d="M8 22 Q8 14 16 14 L48 14 Q56 14 56 22 L56 30 L8 30 Z" fill="{BLACKWOOD}"/>
  <rect x="8" y="28" width="48" height="24" rx="3" fill="{BLACKWOOD}"/>
  {white}{black}
''')

icons["chitarra"] = svg("string", f'''
<g transform="rotate(35 32 32)">
  <path d="M32 30 Q24 30 24 36 Q24 39 26.5 41 Q21 44 22 50 Q24 58 32 58 Q40 58 42 50 Q43 44 37.5 41 Q40 39 40 36 Q40 30 32 30 Z" fill="#e8a33d"/>
  <circle cx="32" cy="44" r="3.6" fill="{INK}"/>
  <rect x="30.2" y="6" width="3.6" height="32" rx="1.2" fill="{WOOD}"/>
  <rect x="28.5" y="2" width="7" height="7" rx="2" fill="{BLACKWOOD}"/>
  <rect x="28.5" y="51" width="7" height="2.4" rx="1" fill="{BLACKWOOD}"/>
  <path d="M31.2 8 V52 M32.8 8 V52" stroke="#ffffff" stroke-width=".7"/>
</g>''')

icons["voce"] = svg("gen", f'''
  <rect x="24" y="8" width="16" height="26" rx="8" fill="{SILVER}"/>
  <path d="M24 18 H40 M24 24 H40" stroke-width="1.4" opacity=".6"/>
  <path d="M18 28 Q18 42 32 42 Q46 42 46 28" fill="none" stroke-width="2.6"/>
  <path d="M32 42 V52 M23 54 H41" stroke-width="2.8"/>
  <path d="M50 14 Q54 18 50 22 M54 10 Q61 18 54 26" fill="none" stroke="#43c463" stroke-width="2.4"/>
''')

icons["bacchetta"] = svg("gen", f'''
  <path d="M14 50 Q12 44 18 40 L48 12" fill="none" stroke="{INK}" stroke-width="5.5" stroke-linecap="round"/>
  <path d="M18 40 L48 12" stroke="#ffffff" stroke-width="2.6" stroke-linecap="round"/>
  <path d="M10 54 L20 38 Q22 35 25 37 L27 39 Q29 42 26 44 L14 56 Q11 58 10 54 Z" fill="{WOOD}"/>
  <path d="M38 50 Q44 46 50 50 M42 56 Q47 53 52 56" fill="none" stroke="#43c463" stroke-width="2.4"/>
  <path d="M52 20 l2 -5 l2 5 l5 2 l-5 2 l-2 5 l-2 -5 l-5 -2 Z" fill="{BRASS}" stroke-width="1.4"/>
''')

# --- Archi e corde -------------------------------------------------------
BODY = "M32 28 Q23 28 23 35 Q23 39 26 41 Q21 44 22 50 Q23 58 32 58 Q41 58 42 50 Q43 44 38 41 Q41 39 41 35 Q41 28 32 28 Z"


def fiddle(color, scale, rot, bow=True, endpin=False):
    cx, cy = 32, 43
    t = f'translate({cx} {cy}) scale({scale}) translate({-cx} {-cy})'
    body = (f'<g transform="rotate({rot} 32 32)"><g transform="{t}"><path d="{BODY}" fill="{color}"/>'
            f'<path d="M28 44 Q29.5 46 28 49 M36 44 Q34.5 46 36 49" fill="none" stroke-width="1.6"/>'
            f'<rect x="28" y="52" width="8" height="2.4" rx="1" fill="{BLACKWOOD}"/></g>'
            f'<rect x="{32 - 2 * scale}" y="{43 - 37 * scale}" width="{4 * scale}" height="{30 * scale}" rx="1.4" fill="{BLACKWOOD}"/>'
            f'<circle cx="32" cy="{43 - 39 * scale}" r="{3.4 * scale}" fill="{color}"/>')
    if endpin:
        body += f'<path d="M32 {43 + 15 * scale} V{43 + 21 * scale}" stroke-width="2"/>'
    body += '</g>'
    if bow:
        body += '<path d="M10 56 L56 14" stroke="#7a4a1d" stroke-width="2.6"/><path d="M13 53.5 L53 17.5" stroke="#ffffff" stroke-width="1" opacity=".9"/>'
    return body


icons["violino"] = svg("string", fiddle("#e0883e", 0.82, 28))
icons["viola"] = svg("string", fiddle("#b8652e", 0.92, 28))
icons["violoncello"] = svg("string", fiddle("#c0743f", 1.0, 0, bow=False, endpin=True) + '<path d="M50 8 L50 52" stroke="#7a4a1d" stroke-width="2.6"/><path d="M52 10 L52 50" stroke="#ffffff" stroke-width="1" opacity=".9"/>')

icons["mandolino"] = svg("string", f'''
<g transform="rotate(32 32 32)">
  <ellipse cx="32" cy="45" rx="13" ry="15" fill="{WOOD_HI}"/>
  <circle cx="32" cy="45" r="4.2" fill="{INK}"/>
  <rect x="29.8" y="6" width="4.4" height="26" rx="1.5" fill="{BLACKWOOD}"/>
  <rect x="28" y="2.5" width="8" height="6" rx="2" fill="{WOOD}"/>
  <rect x="27" y="52" width="10" height="2.6" rx="1" fill="{BLACKWOOD}"/>
  <path d="M30.8 8 V52 M33.2 8 V52" stroke="#f4e9c8" stroke-width=".8"/>
</g>''')

icons["banjo"] = svg("string", f'''
<g transform="rotate(32 32 32)">
  <circle cx="32" cy="45" r="13" fill="{SKIN}"/>
  <circle cx="32" cy="45" r="13" fill="none" stroke="{SILVER}" stroke-width="3"/>
  <circle cx="32" cy="45" r="13" fill="none" stroke-width="1.6"/>
  <rect x="29.8" y="4" width="4.4" height="29" rx="1.5" fill="{WOOD}"/>
  <rect x="28" y="1.5" width="8" height="6" rx="2" fill="{BLACKWOOD}"/>
  <rect x="26" y="45" width="12" height="2.6" rx="1" fill="{BLACKWOOD}"/>
</g>''')


def electric(body_color, long_neck=False):
    neck_top = 1 if long_neck else 5
    return (f'<g transform="rotate(35 32 32)">'
            f'<path d="M32 32 Q22 30 22 38 Q22 42 25 44 Q20 49 24 55 Q28 60 32 58 Q36 60 40 55 Q44 49 39 44 Q42 42 42 38 Q42 30 32 32 Z" fill="{body_color}"/>'
            f'<rect x="30.2" y="{neck_top}" width="3.6" height="34" rx="1.2" fill="{WOOD}"/>'
            f'<rect x="28.6" y="{neck_top - 3}" width="6.8" height="6.5" rx="2" fill="{BLACKWOOD}"/>'
            f'<rect x="27" y="44" width="10" height="2.4" rx="1" fill="{SILVER}"/><rect x="27" y="49" width="10" height="2.4" rx="1" fill="{SILVER}"/>'
            f'<path d="M31.2 {neck_top + 3} V48 M32.8 {neck_top + 3} V48" stroke="#ffffff" stroke-width=".7"/></g>')


icons["chitarra-elettrica"] = svg("string", electric("#e4572e"))
icons["basso-elettrico"] = svg("string", electric("#2f7de1", True))

# --- Tastiere ------------------------------------------------------------
icons["fisarmonica"] = svg("gen", f'''
  <rect x="7" y="16" width="12" height="32" rx="3" fill="{RED}"/>
  <rect x="45" y="16" width="12" height="32" rx="3" fill="{RED}"/>
  <path d="M19 18 L45 18 L45 46 L19 46 Z" fill="#f3e7d0"/>
  <path d="M23 18 V46 M27 18 V46 M31 18 V46 M35 18 V46 M39 18 V46 M43 18 V46" stroke-width="1.8"/>
  <circle cx="13" cy="24" r="2" fill="{SKIN}"/><circle cx="13" cy="31" r="2" fill="{SKIN}"/><circle cx="13" cy="38" r="2" fill="{SKIN}"/>
  <rect x="49" y="20" width="4" height="24" rx="1" fill="{SKIN}"/>
''')

pipes = "".join(f'<rect x="{9 + i * 7.2}" y="{46 - h}" width="5.6" height="{h}" rx="2" fill="{SILVER}"/><ellipse cx="{11.8 + i * 7.2}" cy="{46 - h + 5}" rx="1.6" ry="1.1" fill="{INK}"/>'
                for i, h in enumerate([20, 28, 34, 38, 34, 28, 20]))
icons["organo"] = svg("gen", f'''
  {pipes}
  <rect x="7" y="44" width="50" height="9" rx="2.5" fill="{WOOD}"/>
''')

# --- Legni e fiati vari --------------------------------------------------
icons["flauto-dolce"] = svg("wood", f'''
<g transform="rotate(-35 32 32)">
  <path d="M6 28.5 L18 28 L18 36 L6 35.5 Z" fill="{WOOD_HI}"/>
  <rect x="17" y="27" width="40" height="9" rx="3" fill="{WOOD}"/>
  <rect x="14.5" y="26" width="5" height="11" rx="2" fill="{WOOD_HI}"/>
  {keys([(26,31.5),(32,31.5),(38,31.5),(44,31.5),(50,31.5)], 1.9).replace(SILVER, INK)}
</g>''')

icons["cornamusa"] = svg("wood", f'''
  <path d="M30 6 V28 M38 4 V28 M46 8 V30" stroke-width="3.4" fill="none"/>
  <ellipse cx="30" cy="40" rx="17" ry="12" fill="#8a5a2b" transform="rotate(-12 30 40)"/>
  <path d="M18 36 Q30 32 42 38 M17 43 Q30 40 44 45" fill="none" stroke="#c98d56" stroke-width="1.8"/>
  <path d="M14 46 L7 58" stroke-width="4"/>
  <circle cx="9" cy="55" r="1.4" fill="{SKIN}"/>
''')

icons["armonica"] = svg("wood", f'''
  <rect x="8" y="22" width="48" height="20" rx="4" fill="{SILVER}"/>
  <path d="M14 27 V37 M21 27 V37 M28 27 V37 M35 27 V37 M42 27 V37 M49 27 V37" stroke-width="1.8"/>
  <rect x="6" y="20" width="6" height="24" rx="2" fill="#c9ced8"/><rect x="52" y="20" width="6" height="24" rx="2" fill="#c9ced8"/>
''')

# --- Percussioni ---------------------------------------------------------
icons["triangolo"] = svg("perc", f'''
  <path d="M32 12 L52 46 L12 46 Z" fill="none" stroke="{INK}" stroke-width="8"/>
  <path d="M32 12 L52 46 L12 46 Z" fill="none" stroke="{SILVER}" stroke-width="4"/>
  <path d="M32 12 L32 4" stroke-width="2"/>
  <path d="M42 22 L58 14" stroke="{WOOD}" stroke-width="3"/>
''')

icons["tamburello"] = svg("perc", f'''
  <circle cx="32" cy="32" r="21" fill="{WOOD_HI}"/>
  <circle cx="32" cy="32" r="15" fill="{SKIN}"/>
  <circle cx="32" cy="11" r="4" fill="{BRASS}"/><circle cx="53" cy="32" r="4" fill="{BRASS}"/><circle cx="32" cy="53" r="4" fill="{BRASS}"/><circle cx="11" cy="32" r="4" fill="{BRASS}"/>
  <circle cx="47" cy="17" r="3.4" fill="{BRASS}"/><circle cx="17" cy="47" r="3.4" fill="{BRASS}"/>
''')

icons["maracas"] = svg("perc", f'''
  <ellipse cx="22" cy="23" rx="11" ry="14" fill="{RED}" transform="rotate(-25 22 23)"/>
  <ellipse cx="44" cy="23" rx="11" ry="14" fill="{BRASS}" transform="rotate(25 44 23)"/>
  <path d="M16 36 L8 56 M48 36 L56 56" stroke="{WOOD}" stroke-width="4"/>
  <path d="M17 16 q3 -3 6 0 M41 16 q3 -3 6 0" fill="none" stroke="#ffffff" stroke-width="1.6"/>
''')

icons["gong"] = svg("perc", f'''
  <path d="M8 56 V10 H56 V56" fill="none" stroke="{WOOD}" stroke-width="5"/>
  <path d="M8 10 H56" stroke="{WOOD}" stroke-width="5"/>
  <circle cx="32" cy="34" r="17" fill="{BRASS}"/>
  <circle cx="32" cy="34" r="7" fill="#c98d16"/>
  <path d="M32 10 V17" stroke-width="2"/>
''')

icons["campanaccio"] = svg("perc", f'''
  <path d="M22 14 L42 14 L50 46 L14 46 Z" fill="{BRASS}"/>
  <rect x="26" y="8" width="12" height="7" rx="2" fill="#c98d16"/>
  <ellipse cx="32" cy="47" rx="18" ry="4.5" fill="#c98d16"/>
  <circle cx="32" cy="52" r="4" fill="{INK}"/>
''')

icons["batteria"] = svg("perc", f'''
  <circle cx="32" cy="40" r="15" fill="{RED}"/><circle cx="32" cy="40" r="10" fill="{SKIN}"/>
  <ellipse cx="14" cy="30" rx="8" ry="3.6" fill="{SKIN}"/><path d="M6 30 V38 Q14 43 22 38 V30" fill="{RED}" stroke-width="1.8"/><ellipse cx="14" cy="30" rx="8" ry="3.6" fill="{SKIN}"/>
  <ellipse cx="50" cy="30" rx="8" ry="3.6" fill="{SKIN}"/><path d="M42 30 V38 Q50 43 58 38 V30" fill="{RED}" stroke-width="1.8"/><ellipse cx="50" cy="30" rx="8" ry="3.6" fill="{SKIN}"/>
  <path d="M8 14 L22 18 M56 14 L42 18" stroke="{BRASS}" stroke-width="3.4"/>
''')

icons["bongo"] = svg("perc", f'''
  <path d="M6 24 L10 52 Q16 56 22 52 L26 24 Z" fill="{WOOD}"/><ellipse cx="16" cy="24" rx="10" ry="4" fill="{SKIN}"/>
  <path d="M30 28 L34 54 Q40 58 46 54 L50 28 Z" fill="{WOOD_HI}"/><ellipse cx="40" cy="28" rx="10" ry="4" fill="{SKIN}"/>
  <path d="M10 36 H22 M34 40 H46" stroke="{BRASS}" stroke-width="2"/>
''')

icons["castagnette"] = svg("perc", f'''
  <circle cx="22" cy="38" r="13" fill="{WOOD}"/><circle cx="42" cy="38" r="13" fill="{WOOD_HI}"/>
  <circle cx="22" cy="38" r="5" fill="{RED}"/><circle cx="42" cy="38" r="5" fill="{RED}"/>
  <path d="M22 25 Q32 6 42 25" fill="none" stroke="{RED}" stroke-width="2.6"/>
''')

BARS_W = "".join(f'<rect x="{8 + i * 6.8}" y="{26 - (6 - abs(i - 3)) * 0 }" width="5.6" height="{30 - abs(i - 3) * 3 * 1.0}" rx="1.6" fill="{c}"/>'
                 for i, c in enumerate(["#e39a5f", "#d98a4e", "#c0743f", "#b4672f", "#c0743f", "#d98a4e", "#e39a5f"]))
icons["xilofono"] = svg("perc", f'''
  {BARS_W}
  <path d="M52 8 L38 24" stroke="{WOOD}" stroke-width="3.2"/><circle cx="52.5" cy="7.5" r="3" fill="{RED}"/>
  <path d="M6 58 H58" stroke="{WOOD}" stroke-width="3"/>
''')

BARS_M = "".join(f'<rect x="{8 + i * 6.8}" y="{24 + abs(i - 3) * 2}" width="5.6" height="{28 - abs(i - 3) * 4}" rx="1.6" fill="{SILVER}"/>' for i in range(7))
TUBES = "".join(f'<rect x="{9.4 + i * 6.8}" y="{54 - (10 - abs(i - 3) * 2)}" width="2.8" height="{10 - abs(i - 3) * 2}" rx="1" fill="#9aa3b2" stroke-width="1.2"/>' for i in range(7))
icons["vibrafono"] = svg("perc", f'''
  {BARS_M}{TUBES}
  <path d="M54 6 L42 22" stroke="{WOOD}" stroke-width="3.2"/><circle cx="54.5" cy="5.5" r="3" fill="#4a90e2"/>
''')

CAMP = "".join(f'<rect x="{12 + i * 8}" y="8" width="5" height="{44 - i * 4 if i < 4 else 32 + (i - 3) * 4}" rx="2.4" fill="{SILVER}"/>' for i in range(6))
icons["campane"] = svg("perc", f'''
  <path d="M6 8 H58" stroke="{WOOD}" stroke-width="4"/>
  {CAMP}
''')

icons["claves"] = svg("perc", f'''
  <path d="M12 46 L46 12" stroke="{INK}" stroke-width="10"/><path d="M12 46 L46 12" stroke="{WOOD_HI}" stroke-width="6"/>
  <path d="M18 14 L52 48" stroke="{INK}" stroke-width="10"/><path d="M18 14 L52 48" stroke="{WOOD}" stroke-width="6"/>
''')

# --- Generico --------------------------------------------------------------
icons["generico"] = svg("gen", f'''
  <path d="M26 44 L26 14 L48 9 L48 39" fill="none" stroke-width="3"/>
  <path d="M26 14 L48 9 L48 16 L26 21 Z" fill="{INK}"/>
  <ellipse cx="20.5" cy="45" rx="7" ry="5.5" fill="#43c463" transform="rotate(-18 20.5 45)"/>
  <ellipse cx="42.5" cy="40" rx="7" ry="5.5" fill="#43c463" transform="rotate(-18 42.5 40)"/>
''')

for name, content in icons.items():
    with open(os.path.join(OUT, f"{name}.svg"), "w", encoding="utf-8") as f:
        f.write(" ".join(content.split()) + "\n")

# Foglio di anteprima
with open(os.path.join(OUT, "..", "_anteprima_icone.html"), "w", encoding="utf-8") as f:
    f.write("<html><body style='font-family:sans-serif;display:flex;flex-wrap:wrap;gap:16px;padding:16px'>")
    for name in icons:
        f.write(f"<div style='text-align:center;width:120px'><img src='strumenti/{name}.svg' width='96'><br>{name}</div>")
    f.write("</body></html>")
print(len(icons), "icone")
