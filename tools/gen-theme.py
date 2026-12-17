#!/usr/bin/env python3
# Builds assets/theme.js from assets/theme.src.js + the bundled woff2 fonts. Created by aning with the help of Claude.
import base64, json, os
A = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'assets')
def face(fam, f, w):
    b = base64.b64encode(open(os.path.join(A, 'fonts', f), 'rb').read()).decode()
    return "@font-face{font-family:'%s';font-weight:%s;font-display:swap;src:url(data:font/woff2;base64,%s) format('woff2')}" % (fam, w, b)
faces = (face('Chats Inter', 'inter-latin-400-normal.woff2', '300 500') + face('Chats Inter', 'inter-latin-600-normal.woff2', '600 800') +
         face('Chats Mono', 'jetbrains-mono-latin-400-normal.woff2', '300 500') + face('Chats Mono', 'jetbrains-mono-latin-700-normal.woff2', '600 800'))
src = open(os.path.join(A, 'theme.src.js')).read()
assert src.count('__FACES__') == 1
open(os.path.join(A, 'theme.js'), 'w').write(src.replace('__FACES__', json.dumps(faces)))
print('assets/theme.js', os.path.getsize(os.path.join(A, 'theme.js')), 'bytes')
