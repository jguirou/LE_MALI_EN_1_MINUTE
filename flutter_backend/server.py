"""Authenticated local/LAN render service. Run: python flutter_backend/server.py."""
from __future__ import annotations
import argparse
import asyncio
import base64
from concurrent.futures import ThreadPoolExecutor
from functools import partial
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
import io
import json
import mimetypes
import os
import random
from pathlib import Path
import secrets
import threading
from types import SimpleNamespace
import uuid

import engine
from PIL import Image

ROOT = Path(__file__).resolve().parent
DATA = Path(os.environ.get('MALI_DATA_DIR', ROOT / 'data')).resolve()
DATA.mkdir(parents=True, exist_ok=True)
TOKEN = os.environ.get('MALI_SERVER_TOKEN', '') or secrets.token_urlsafe(24)
POOL = ThreadPoolExecutor(max_workers=1)  # Bound memory during 1080p rendering.
JOBS: dict[str, dict] = {}
LOCK = threading.Lock()
VOICES = {**engine.VOICE_OPTIONS, 'Vivienne — voix féminine française': 'fr-FR-VivienneNeural', 'Eloïse — voix féminine française': 'fr-FR-EloiseNeural'}


def asset(value):
    if not isinstance(value, str) or Path(value).name != value or value.startswith('.'):
        raise ValueError('Identifiant de fichier invalide.')
    path = DATA / value
    if not path.is_file():
        raise ValueError('Fichier introuvable. Réimporte le média dans ce service.')
    return path


def store(raw, suffix):
    name = uuid.uuid4().hex + suffix
    (DATA / name).write_bytes(raw)
    return name


def scene_settings(values, count):
    result = []
    for i in range(count):
        item = values[i] if i < len(values) else {}
        style = item.get('style')
        if style not in [s['name'] for s in engine.VISUAL_STYLES]:
            style = None
        duration = item.get('duration')
        if duration is not None:
            duration = float(duration)
            if not 1 <= duration <= 300:
                raise ValueError('La durée de scène doit être comprise entre 1 et 300 secondes.')
        result.append(dict(style=style, duration=duration))
    return result


def settings(data, duration):
    start, end = float(data.get('start', 0)), float(data.get('end') or duration)
    speed = float(data.get('speed', 1))
    if not 0 <= start < end <= duration + .001:
        raise ValueError(f'La plage doit être comprise entre 0 et {duration:.2f} secondes.')
    if speed not in (.5, .75, 1, 1.25, 1.5, 2):
        raise ValueError('Vitesse invalide.')
    result = dict(start=start, end=end, speed=speed, target_duration=data.get('target_duration'),
                  format=data.get('format', 'Vertical 9:16'), filter=data.get('filter', 'Aucun'),
                  text=str(data.get('text', ''))[:2000], text_position=data.get('text_position', 'Bas'))
    if result['target_duration'] not in (None, 30, 60, 90, 180):
        raise ValueError('Durée maximale invalide.')
    for key, lo, hi in [('brightness', .5, 1.8), ('contrast', .5, 1.8), ('saturation', 0, 2)]:
        result[key] = float(data.get(key, 1))
        if not lo <= result[key] <= hi:
            raise ValueError('Réglage couleur invalide.')
    if result['format'] not in ('Vertical 9:16', 'Carré 1:1', 'Paysage 16:9', 'Original'):
        raise ValueError('Format invalide.')
    if result['filter'] not in ('Aucun', 'Noir et blanc', 'Sépia', 'Chaud', 'Froid'):
        raise ValueError('Filtre invalide.')
    if result['text_position'] not in ('Bas', 'Centre', 'Haut'):
        raise ValueError('Position invalide.')
    return result


def submit(function):
    job_id = uuid.uuid4().hex
    with LOCK:
        JOBS[job_id] = dict(state='queued', progress=0, message='Dans la file de rendu…')
    def update(message, progress):
        with LOCK:
            JOBS[job_id].update(message=message, progress=progress)
    def run():
        with LOCK:
            JOBS[job_id]['state'] = 'running'
        try:
            result = function(update)
            with LOCK:
                JOBS[job_id].update(state='done', progress=100, message='Terminé', result=result)
        except Exception as exc:
            with LOCK:
                JOBS[job_id].update(state='error', message=str(exc))
    POOL.submit(run)
    return dict(job=job_id)


def render(data, progress):
    scenes = engine.split_script(data.get('script', ''))
    images = data.get('images', [])
    if not scenes or len(scenes) != len(images):
        raise ValueError('Il faut exactement une image par scène et un script non vide.')
    paths = [str(asset(name)) for name in images]
    opts = scene_settings(data.get('scene_settings', []), len(scenes))
    voice = VOICES.get(data.get('voice'), data.get('voice'))
    if voice not in VOICES.values():
        raise ValueError('Voix inconnue.')
    out = uuid.uuid4().hex + '.mp4'
    if data.get('render_mode') == 'Classique V2':
        engine.build_classic_video(scenes, [Path(p) for p in paths], DATA / out, voice, str(data.get('title', '')), progress)
        return dict(file=out)
    engine.build_video(scenes, paths, str(DATA / out), voice, progress, str(data.get('title', '')), opts, bool(data.get('automatic_mode', True)))
    return dict(file=out)


def transform(data, progress):
    path = asset(data['source'])
    with engine.VideoFileClip(str(path)) as video:
        opts = settings(data, video.duration)
    out = uuid.uuid4().hex + '.mp4'
    progress('Transformation et export H.264…', 15)
    engine.transform_video(str(path), str(DATA / out), opts, progress)
    return dict(file=out)


def search(data, progress):
    scenes = engine.split_script(data.get('script', ''))
    results, avoided = [], set()
    for i, text in enumerate(scenes):
        progress(f'Recherche Wikimedia {i+1}/{len(scenes)}', int(i / max(1, len(scenes)) * 100))
        info, note = engine.find_commons_image(text, avoided)
        if info:
            avoided.add(info['title'])
            name = uuid.uuid4().hex + '.jpg'
            engine.download_image(info, DATA / name)
            info['file'] = name
        else:
            # Editorial conclusion card or no sufficiently relevant image.
            image = Image.new('RGB', (1080, 1920), '#17372d')
            b = io.BytesIO(); image.save(b, 'JPEG')
            info = dict(file=store(b.getvalue(), '.jpg'), title='Carte éditoriale', license='', artist='', page='')
        results.append(dict(**info, note=note))
    return dict(images=results)


def ai(data):
    endpoint = str(data.get('endpoint', ''))
    if not endpoint.startswith(('https://', 'http://')) or not data.get('key') or not data.get('model'):
        raise ValueError('Renseigne l’adresse API, le modèle et la clé dans les réglages.')
    config = SimpleNamespace(ai_endpoint=endpoint, ai_model=data['model'], ai_api_key=data['key'])
    if data.get('task') == 'edit':
        payload = dict(model=data['model'], messages=[dict(role='system', content="Tu es un assistant de montage vidéo. Propose des réglages pratiques à partir du texte fourni. Tu ne vois pas la vidéo : ne prétends jamais l’avoir analysée. N’invente pas d’images source."), dict(role='user', content=data['prompt'])], temperature=.7)
        request = engine.urllib.request.Request(endpoint, data=json.dumps(payload).encode(), headers={'Content-Type':'application/json', 'Authorization':f"Bearer {data['key']}"})
        with engine.urllib.request.urlopen(request, timeout=120) as response:
            result = json.load(response)
        return dict(text=result['choices'][0]['message']['content'])
    return engine.request_ai_script(config, data['topic'], data.get('duration', '60 secondes'), data.get('style', 'Documentaire'), data.get('pace', 'Dynamique'))


def portable(data, restore=False):
    """Embed media for portable JSON, while retaining the original v1/v2/v3 schema."""
    if data.get('app') != 'Explorons le Mali Studio' or data.get('version') not in (1, 2, 3):
        raise ValueError('Projet Explorons le Mali v1, v2 ou v3 attendu.')
    if not isinstance(data.get('title', ''), str) or not isinstance(data.get('script', ''), str):
        raise ValueError('Le titre et le script doivent être du texte.')
    if not isinstance(data.get('images', []), list) or not all(isinstance(v, str) for v in data.get('images', [])):
        raise ValueError('Liste des images invalide.')
    if not isinstance(data.get('automatic_mode', True), bool) or not isinstance(data.get('scene_settings', []), list):
        raise ValueError('Réglages des scènes invalides.')
    if not all(isinstance(v, dict) for v in data.get('scene_settings', [])):
        raise ValueError('Réglages des scènes invalides.')
    if not isinstance(data.get('embedded_images', {}), dict):
        raise ValueError('Médias embarqués invalides.')
    result = dict(data)
    result['scene_settings'] = scene_settings(data.get('scene_settings', []), len(data.get('images', [])))
    result['image_credits'] = [v if isinstance(v, dict) else {} for v in data.get('image_credits', [])] if isinstance(data.get('image_credits', []), list) else []
    for key in ('topic','preparation_mode','ai_duration','ai_style','ai_pace','ai_extras','voice','render_mode'):
        if key in result and not isinstance(result[key], str):
            raise ValueError('Champ de projet invalide : ' + key)
    if restore:
        embedded = data.get('embedded_images', {})
        images, missing = [], []
        for index, name in enumerate(data.get('images', [])):
            if name in embedded:
                raw = base64.b64decode(embedded[name], validate=True)
                with Image.open(io.BytesIO(raw)) as im: im.verify()
                images.append(store(raw, '.png' if raw.startswith(b'\x89PNG') else '.jpg'))
                continue
            try:
                images.append(asset(name).name)
            except ValueError:
                # Legacy projects may reference media within the original workspace.
                path = Path(name).resolve()
                workspace = ROOT.parent
                if path.is_relative_to(workspace) and path.is_file() and path.suffix.lower() in ('.png','.jpg','.jpeg','.webp','.bmp','.tif','.tiff'):
                    images.append(store(path.read_bytes(), path.suffix.lower()))
                else:
                    images.append(''); missing.append(index + 1)
        result.update(images=images, missing_images=missing)
        result.pop('embedded_images', None)
    else:
        result['embedded_images'] = {name:base64.b64encode(asset(name).read_bytes()).decode() for name in data.get('images', []) if name}
    return result


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, fmt, *args):
        pass  # Never log credentials or project text.
    def reply(self, data, status=200, kind='application/json; charset=utf-8'):
        body = json.dumps(data, ensure_ascii=False).encode() if not isinstance(data, bytes) else data
        self.send_response(status); self.send_header('Content-Type', kind)
        self.send_header('Content-Length', str(len(body))); self.end_headers(); self.wfile.write(body)
    def authenticated(self):
        if not secrets.compare_digest(self.headers.get('Authorization', ''), 'Bearer ' + TOKEN):
            self.reply(dict(error='Clé de connexion incorrecte.'), 401)
            self.close_connection = True
            return False
        return True
    def do_GET(self):
        if not self.authenticated(): return
        try:
            route = self.path.split('?')[0]
            if route == '/health':
                return self.reply(dict(app='Explorons le Mali', voices=VOICES, styles=[s['name'] for s in engine.VISUAL_STYLES]))
            if route.startswith('/jobs/'):
                with LOCK:
                    result = dict(JOBS.get(route[6:], dict(state='error', message='Tâche introuvable après redémarrage du service.')))
                return self.reply(result)
            if route.startswith('/assets/'):
                path = asset(route[8:])
                self.send_response(200); self.send_header('Content-Type', mimetypes.guess_type(path.name)[0] or 'application/octet-stream')
                self.send_header('Content-Length', str(path.stat().st_size)); self.end_headers()
                with path.open('rb') as handle:
                    while chunk := handle.read(1024 * 1024): self.wfile.write(chunk)
                return
            self.reply(dict(error='Route inconnue.'), 404)
        except (ValueError, KeyError, OSError) as exc: self.reply(dict(error=str(exc)), 400)
    def do_POST(self):
        if not self.authenticated(): return
        try:
            length = int(self.headers.get('Content-Length', 0))
            if not 0 < length <= 1024 * 1024 * 1024:
                raise ValueError('Fichier vide ou supérieur à 1 Go.')
            raw = self.rfile.read(length)
            if self.path == '/upload':
                suffix = Path(self.headers.get('X-Filename', 'image.jpg')).suffix.lower()
                if suffix not in ('.png', '.jpg', '.jpeg', '.webp', '.bmp', '.tif', '.tiff', '.mp4', '.mov', '.mkv', '.avi', '.m4v'):
                    raise ValueError('Type de média non pris en charge.')
                name = store(raw, suffix)
                try:
                    if suffix in ('.png', '.jpg', '.jpeg', '.webp', '.bmp', '.tif', '.tiff'):
                        with Image.open(DATA / name) as im: im.verify()
                        return self.reply(dict(file=name))
                    with engine.VideoFileClip(str(DATA / name)) as video:
                        return self.reply(dict(file=name, duration=video.duration, width=video.w, height=video.h))
                except Exception:
                    (DATA / name).unlink(missing_ok=True)
                    raise
            data = json.loads(raw)
            if self.path == '/render': return self.reply(submit(partial(render, data)), 202)
            if self.path == '/transform': return self.reply(submit(partial(transform, data)), 202)
            if self.path == '/search': return self.reply(submit(partial(search, data)), 202)
            if self.path == '/ai': return self.reply(ai(data))
            if self.path == '/project/export': return self.reply(portable(data))
            if self.path == '/project/import': return self.reply(portable(data, True))
            if self.path == '/split': return self.reply(dict(scenes=engine.split_into_scenes(data.get('script', ''))))
            if self.path == '/preview':
                style = random.choice(engine.VISUAL_STYLES) if data.get('automatic_mode', True) else next((s for s in engine.VISUAL_STYLES if s['name'] == data.get('style')), random.choice(engine.VISUAL_STYLES))
                chunks = [c for sentence in engine.split_sentences(str(data.get('text', ''))) for c in engine.caption_chunks(sentence)] or ['']
                chunk = max(0, min(int(data.get('chunk', 0)), len(chunks)-1))
                if data.get('render_mode') == 'Classique V2':
                    frame = engine.make_frame(asset(data['image']), str(data.get('text', '')), data.get('title'))
                else:
                    frame = engine.make_scene_image(str(asset(data['image'])), chunks[chunk], data.get('title') if chunk == 0 else None, style)
                image = Image.fromarray(frame); image.thumbnail((432, 768))
                b = io.BytesIO(); image.save(b, 'JPEG', quality=88)
                return self.reply(dict(file=store(b.getvalue(), '.jpg')))
            if self.path == '/video-preview':
                path = asset(data['source'])
                with engine.VideoFileClip(str(path)) as video:
                    opts = settings(data, video.duration)
                frame = engine.transform_video(str(path), '', opts, lambda *_:None, preview_time=float(data.get('preview_time', 0)))
                image = Image.fromarray(frame); image.thumbnail((720, 720))
                b = io.BytesIO(); image.save(b, 'JPEG', quality=88)
                return self.reply(dict(file=store(b.getvalue(), '.jpg')))
            self.reply(dict(error='Route inconnue.'), 404)
        except Exception as exc:
            self.reply(dict(error=str(exc)), 400)


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--host', default='127.0.0.1'); parser.add_argument('--port', type=int, default=8765)
    args = parser.parse_args()
    print(f'Explorons le Mali — service prêt : http://{args.host}:{args.port}', flush=True)
    print(f'Clé de connexion : {TOKEN}', flush=True)
    print('Sur téléphone : utilise l’adresse IP locale de cet ordinateur et cette clé dans Réglages.', flush=True)
    ThreadingHTTPServer((args.host, args.port), Handler).serve_forever()
