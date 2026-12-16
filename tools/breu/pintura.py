"""Optional source paintings. The atlas itself only uses the checked-in art."""
import base64
import json
import os
from pathlib import Path
import sys
import tempfile
import urllib.error
import urllib.request

DIR = Path(__file__).resolve().parents[2] / '.local/breu'
SUBJECT = '''An entirely original dark fantasy manga illustration. A formidable human man of forty, a heavyweight with dark burnt copper brown skin, thick angular black eyebrows, both eyes open with a furious bright golden-yellow stare, broad nose, square jaw and a short sharply shaped solid black boxed beard. A bold golden yellow vertical stroke of paint below his eye across the cheek. His striking hair is bone WHITE: the sides are buzzed very short with two shaved slashes at the temple, the top is a mass of thick, short, chunky, windswept white dreadlocks swept horizontally back toward the LEFT. One thick brass hoop earring. No helmet. Masterful dynamic dry brush pen and ink, very graphic shapes, rich absolute black shadows, delicate scratchy parallel hatching in the lights. Limited screen print palette of rich near black, parchment ivory, burnt copper skin and an intense, almost fluorescent marigold yellow. Bold, graphic and legible, NOT gray muddy shading, NOT 3D, NOT airbrush. No letters, no writing, no logo, no border.'''
PROMPTS = {
    'bracos': '''For a cutout animation, square PARTS SHEET, not a character. NO HEAD, NO TORSO, NO LEGS, NO TEXT! Exactly four large drawings on a perfectly flat bright CYAN (#00ffff) background. Black outline, absolutely no cyan on the parts. Every limb segment drawn strictly VERTICAL, anatomically accurate, with rounded ends for joints, full side view facing the RIGHT. Equal size 2 by 2 grid with huge cyan gaps separating all parts, never touching. TOP LEFT: bare muscular upper arm shoulder to elbow, a big round copper deltoid with three thick curved jagged black tattoo stripes like talons and heavy bare biceps. Ends at elbow. TOP RIGHT: forearm from muscular elbow at top down to a tight clenched fist at bottom. Bare copper muscle at the top near elbow, wrapped tight in dark leather with two bright gold bands and ivory bindings at the wrist, bare knuckles in black fingerless glove. BOTTOM LEFT: huge asymmetrical black plate armor pauldron like a stack of three hooked beaks with thick, hammered bright silver edges, a few little golden rivets. Side view. BOTTOM RIGHT: an armored vertical forearm and clenched fist, blackened medieval steel segmented plates with hammered silver edges, gold rivets. Draw ONLY those four individual pieces as stickers, bold and VERY graphic, strong white highlights. No drop shadows.''',
    'pernas': '''For cutout animation, a square sheet of SEPARATE costume assets. NO head, NO arms, NO full body, NO text! Exactly four drawings arranged on a 2 by 2 grid with wide margins of pure flat vivid CYAN #00FFFF separating them. All items isolated like die-cut stickers with black outlines and never touching each other. No cyan in items. All drawings full right-facing SIDE view, vertical. TOP LEFT: one muscular THIGH in voluminous baggy black pants with big folds, dark hanging rectangular steel plates, a thick brown leather strap with a gold buckle. From hip at top to knee at bottom, no shin. TOP RIGHT: one shin in menacing blackened steel greave armor from round knee guard at top to ankle at bottom with NO FOOT. Segmented, sharp, hammered silver edges with gold metal rivets. BOTTOM LEFT: a low black medieval armored boot foot pointing RIGHT, ankle height only, no leg. Strong silhouette with silver edges, bronze heel and thick sole. BOTTOM RIGHT: belt with massive brass sun buckle, black tattered loincloth with yellow hem hanging down. Dry brushed edges on metal. Flat cyan background, no cast shadows.''',
    'torax': '''A SINGLE very graphic drawing of the COSTUME ONLY on an invisible mannequin for a cutout animation. No head, no neck, no legs, no arms, no shoulder pauldrons, no weapons. Just ONE massive stocky masculine V-shaped torso from shoulders to hips in a strict THREE QUARTER side view FACING RIGHT. Draw the entire torso of this very bulky man in battered near-black steel plate cuirass with hammered bright ivory silver edges, thick chocolate leather bandolier diagonal across the broad chest with a brass ring buckle and brass studs, indented layered abdominal plates. A bright brilliant marigold yellow scarf wrapped around the base of his neck. Wide leather belt with a brass buckle at his waist. Extremely strong chiaroscuro shadow shapes. Image fills the square but with all margins intact. Die cut sticker with thick black ink outline against absolutely pure flat vivid CYAN #00ffff background, no cyan in subject. No text.''',
    'busto': '''Single stunning square splash cover portrait. Close up from a low angle, huge shoulders, his face is the intense focal point in the UPPER CENTER, his golden eyes are ONE THIRD DOWN THE IMAGE. Three quarter view, head facing toward the RIGHT, looking fiercely at us from under his brows, with tightly bared teeth. A vivid solid golden yellow tattered scarf around the base of his thick neck whips behind towards the LEFT. On the right of the composition is a huge high blackened steel shoulder armor shaped like a stack of thick hooked beaks with hammered silver edges. On the left is his massive bare muscular shoulder tattooed with thick black jagged bands. Black asymmetrical plate harness. Behind him the diagonal of a long straight broad sword, huge splashes of jet black ink, explosive yellow brush strokes, flying cinders, ivory negative space. Bleed to edges. Make the face LARGE and beautifully worked.''',
    'rostos': '''A perfectly aligned 2 by 2 GRID of FOUR isolated equal-sized character head drawings for an animation, heads ONLY with NO neck, NO shoulders, no clothing. ALL FOUR are the exact same man FACING THE RIGHT EDGE in a strict right facing SIDE VIEW, showing only his left eye and ONE ear, with the nose pointing to the RIGHT. All four heads have exactly level gaze, upright. Each head including hair entirely within its own quarter of the sheet, generous margins of PURE FLAT VIVID CYAN #00FFFF between and around, no stray marks. CRISP bold black outline around entire hair and beard silhouette. Top left: stern intense frowning, mouth closed. Top right: angry gritted white teeth. Bottom left: furious battle roar, mouth open, eye glowing yellow. Bottom right: eyes shut grimacing in pain. Keep the FOUR different expressions on model. Each head is drawn large. Background is flat solid cyan, no cyan anywhere on the heads. No extra graphic elements of any sort.''',
}


def make(key):
    DIR.mkdir(parents=True, exist_ok=True)
    output = Path(tempfile.mkdtemp(prefix=key + '-', dir=DIR)) / 'fonte.png'
    request = urllib.request.Request(os.environ['NINEROUTER_URL'].rstrip('/') + '/v1/images/generations',
        data=json.dumps(dict(model='cx/gpt-image-2.6-sunburst', prompt=(SUBJECT if key in ('busto', 'rostos') else 'Original dark fantasy manga art. ' + SUBJECT[SUBJECT.index('Masterful'):]) + '\n' + PROMPTS[key],
                             quality='high', size='1024x1024', response_format='b64_json')).encode(),
        headers={'Authorization': 'Bearer ' + os.environ['NINEROUTER_KEY'], 'Content-Type': 'application/json'})
    try:
        with urllib.request.urlopen(request, timeout=350) as response:
            raw = base64.b64decode(json.load(response)['data'][0]['b64_json'], validate=True)
    except urllib.error.HTTPError as exc:
        raise SystemExit('Gerador indisponível: ' + str(exc.code)) from None
    assert raw.startswith((b'\x89PNG\r\n\x1a\n', b'\xff\xd8', b'RIFF'))
    output.write_bytes(raw)
    print(output, flush=True)


if __name__ == '__main__':
    make(sys.argv[1])
