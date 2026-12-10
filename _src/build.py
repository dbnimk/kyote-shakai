#!/usr/bin/env python3
"""GitHub Pages 用のサイトを out/ に組み立てる。
使い方: python3 build.py [出力先]
- 科目ページ: <key>.html（アプリ本体の前に設定を差し込む）
- index.html: 科目選択
- config.js: Supabase の URL と公開キー（空なら記録は端末だけ）
"""
import json, os, shutil, sys
HERE = os.path.dirname(os.path.abspath(__file__))
SCR = os.path.dirname(HERE)
OUT = sys.argv[1] if len(sys.argv) > 1 else os.path.join(HERE, 'out')

SUBJECTS = [  # key, 表示名, アプリ本体のパス（無ければ準備中）
    ('rinri', '公共，倫理', os.path.join(SCR, 'rinri', 'rinri-quiz.html')),
    ('seikei', '公共，政治・経済', os.path.join(SCR, 'seikei', 'app.html')),
    ('nihon', '歴史総合，日本史探究', os.path.join(SCR, 'nihon', 'app.html')),
    ('sekai', '歴史総合，世界史探究', os.path.join(SCR, 'sekai', 'app.html')),
    ('chiri', '地理総合，地理探究', os.path.join(SCR, 'chiri', 'app.html')),
    ('sougou', '地理総合，歴史総合，公共', os.path.join(SCR, 'sougou', 'app.html')),
]
NAMES = {k: n.split('，')[-1] if k != 'sougou' else '地歴公共' for k, n, _ in SUBJECTS}
NAMES['seikei'] = '政経'; NAMES['nihon'] = '日本史'; NAMES['sekai'] = '世界史'; NAMES['chiri'] = '地理'
ready = [k for k, _, p in SUBJECTS if os.path.exists(p)]

os.makedirs(OUT, exist_ok=True)
head = ('<!doctype html>\n<html lang="ja"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">\n')
for k, name, p in SUBJECTS:
    if k not in ready:
        continue
    body = open(p, encoding='utf-8').read()
    cfg = ('<script src="config.js"></script>\n<script>window.SUBJ_KEY=%s;window.HUB="index.html#pick";'
           'window.SUBJ_NAMES=%s;try{localStorage.setItem("kyote-subj",%s)}catch(e){}</script>\n'
           % (json.dumps(k), json.dumps(NAMES, ensure_ascii=False), json.dumps(k)))
    open(os.path.join(OUT, k + '.html'), 'w', encoding='utf-8').write(head + cfg + body)
    img = os.path.join(os.path.dirname(p), 'img')
    if os.path.isdir(img):
        shutil.copytree(img, os.path.join(OUT, 'img'), dirs_exist_ok=True)

hub = open(os.path.join(HERE, 'hub.html'), encoding='utf-8').read()
hub = hub.replace("var ok={'rinri':1};", 'var ok=%s;' % json.dumps({k: 1 for k in ready}))
for k, name, _ in SUBJECTS:
    on = 'true' if k in ready else 'false'
    hub = hub.replace("['%s','%s'," % (k, name), "['%s','%s'," % (k, name), 1)
    # 4番目（公開済みか）を書き換える
    i = hub.find("['%s','%s'," % (k, name))
    j = hub.find(']', i)
    parts = hub[i:j].split(',')
    parts[3] = on
    if k in ready and parts[4] == "'準備中'":
        parts[4] = "'問題・図解・模試'"
    hub = hub[:i] + ','.join(parts) + hub[j:]
open(os.path.join(OUT, 'index.html'), 'w', encoding='utf-8').write(hub)

cfgp = os.path.join(OUT, 'config.js')
if not os.path.exists(cfgp):
    open(cfgp, 'w', encoding='utf-8').write(
        '/* Supabase の Project URL と Publishable key（公開してよいキー）を入れる。\n'
        '   空のままなら、アカウントとランキングは使えず、記録はこの端末にだけ保存される。\n'
        '   secret key / service_role key は絶対に入れない。 */\n'
        'window.KYOTE_SB = { url: "", key: "" };\n')
shutil.copytree(os.path.join(HERE, 'supabase'), os.path.join(OUT, 'supabase'), dirs_exist_ok=True)
open(os.path.join(OUT, '.nojekyll'), 'w').write('')
print('built', ready, '->', OUT)
