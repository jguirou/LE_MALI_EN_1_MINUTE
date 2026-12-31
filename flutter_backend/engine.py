"""Headless rendering engine ported from main.py; no Tk dependency."""
import asyncio

import json

import os

import random

import re

import sys

import tempfile

import urllib.request

import urllib.error

from pathlib import Path

import edge_tts

import numpy as np

from PIL import Image, ImageDraw, ImageFont

from moviepy import (
    ImageClip,
    AudioFileClip,
    concatenate_audioclips,
    concatenate_videoclips,
    VideoFileClip,
    CompositeVideoClip,
)

APP_NAME = "EXPLORONS LE MALI"

WATERMARK_TEXT = "@ExploronsMali"

WIDTH, HEIGHT, FPS = 1080, 1920, 30

LOGO_FILE = "logo_explorons_mali.png"

VOICE_OPTIONS = {
    "Henri – voix masculine française": "fr-FR-HenriNeural",
    "Remy – voix masculine française": "fr-FR-RemyMultilingualNeural",
    "Denise – voix féminine française": "fr-FR-DeniseNeural",
}

def resource_path(filename):
    base = getattr(sys, "_MEIPASS", os.path.dirname(os.path.abspath(__file__)))
    return os.path.join(base, filename)

def split_script(text):
    """Un paragraphe séparé par une ligne vide correspond à une scène."""
    return [p.strip() for p in re.split(r"\n\s*\n", text.strip()) if p.strip()]

def split_sentences(paragraph):
    return [s.strip() for s in re.split(r"(?<=[.!?])\s+", paragraph.strip()) if s.strip()]

def get_font(size, bold=False):
    candidates = (
        [
            "C:/Windows/Fonts/arialbd.ttf",
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/Library/Fonts/Arial Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ]
        if bold
        else [
            "C:/Windows/Fonts/arial.ttf",
            "/System/Library/Fonts/Supplemental/Arial.ttf",
            "/Library/Fonts/Arial.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",
        ]
    )
    for candidate in candidates:
        if Path(candidate).exists():
            try:
                return ImageFont.truetype(candidate, size)
            except OSError:
                pass
    return ImageFont.load_default()

def wrap_text(draw, text, font, max_width):
    words = text.split()
    lines, current = [], ""
    for word in words:
        candidate = f"{current} {word}".strip()
        box = draw.textbbox((0, 0), candidate, font=font)
        if box[2] - box[0] <= max_width:
            current = candidate
        else:
            if current:
                lines.append(current)
            current = word
    if current:
        lines.append(current)
    return lines

def cover_image(image_path):
    image = Image.open(image_path).convert("RGB")
    ratio = max(WIDTH / image.width, HEIGHT / image.height)
    size = (int(image.width * ratio), int(image.height * ratio))
    image = image.resize(size, Image.Resampling.LANCZOS)
    left = (image.width - WIDTH) // 2
    top = (image.height - HEIGHT) // 2
    return image.crop((left, top, left + WIDTH, top + HEIGHT))

VISUAL_STYLES = [
    {
        "name": "Or & forêt",
        "dark": (12, 35, 27, 218),
        "accent": (246, 202, 105, 255),
        "text": (255, 255, 255, 255),
        "layout": "bottom",
    },
    {
        "name": "Sable & nuit",
        "dark": (31, 28, 24, 220),
        "accent": (255, 174, 92, 255),
        "text": (255, 250, 238, 255),
        "layout": "left",
    },
    {
        "name": "Bleu documentaire",
        "dark": (9, 34, 62, 220),
        "accent": (105, 210, 231, 255),
        "text": (255, 255, 255, 255),
        "layout": "top",
    },
    {
        "name": "Rouge reportage",
        "dark": (55, 17, 22, 222),
        "accent": (255, 112, 102, 255),
        "text": (255, 255, 255, 255),
        "layout": "band",
    },
    {
        "name": "Minimal lumineux",
        "dark": (245, 240, 220, 225),
        "accent": (20, 85, 62, 255),
        "text": (24, 34, 30, 255),
        "layout": "minimal",
    },
]

def draw_text_block(draw, text, x, y, width, style, font_size=43, max_lines=5):
    font = get_font(font_size, bold=True)
    lines = wrap_text(draw, text, font, width)[:max_lines]
    line_height = int(font_size * 1.32)
    height = max(130, len(lines) * line_height + 75)
    return lines, font, line_height, height

def caption_chunks(sentence, words_per_chunk=3):
    """Découpe une phrase en petits groupes pour des sous-titres animés."""
    words = sentence.split()
    if not words:
        return [sentence]
    return [
        " ".join(words[i:i + words_per_chunk])
        for i in range(0, len(words), words_per_chunk)
    ]

def add_slow_zoom(clip, duration):
    """Ajoute un léger zoom documentaire, sans modifier le format final."""
    if duration <= 0.25:
        return clip
    try:
        zoomed = clip.resized(lambda t: 1.0 + 0.035 * min(t / duration, 1.0))
        return zoomed.cropped(
            width=WIDTH, height=HEIGHT,
            x_center=WIDTH / 2, y_center=HEIGHT / 2
        )
    except Exception:
        # Compatibilité de secours si une version de MoviePy ne gère pas
        # le redimensionnement animé.
        return clip

def make_scene_image(image_path, subtitle, opening_title=None, style=None):
    """Crée une scène verticale. Le style est tiré au sort pour chaque scène."""
    style = style or random.choice(VISUAL_STYLES)
    image = cover_image(image_path).convert("RGBA")
    overlay = Image.new("RGBA", (WIDTH, HEIGHT), (0, 0, 0, 0))
    draw = ImageDraw.Draw(overlay)

    dark = style["dark"]
    accent = style["accent"]
    text_color = style["text"]
    layout = style["layout"]

    # Léger dégradé sombre en bas pour garder le texte lisible.
    for y in range(HEIGHT - 700, HEIGHT):
        alpha = int(5 + 125 * ((y - (HEIGHT - 700)) / 700))
        draw.line((0, y, WIDTH, y), fill=(0, 0, 0, alpha))

    # Filigrane dont la position varie avec le style.
    watermark_font = get_font(30, bold=True)
    watermark_box = draw.textbbox((0, 0), WATERMARK_TEXT, font=watermark_font)
    wm_w = watermark_box[2] - watermark_box[0]
    wm_h = watermark_box[3] - watermark_box[1]
    wx = 48 if layout == "left" else WIDTH - wm_w - 55
    wy = 55 if layout != "bottom" else 95
    draw.rounded_rectangle(
        (wx - 16, wy - 10, wx + wm_w + 16, wy + wm_h + 18),
        radius=18, fill=dark, outline=accent, width=2
    )
    draw.text((wx, wy - watermark_box[1]), WATERMARK_TEXT,
              font=watermark_font, fill=text_color)

    # Titre de la vidéo uniquement sur la première scène.
    if opening_title:
        title_font = get_font(58, bold=True)
        title_lines = wrap_text(draw, opening_title, title_font, 850)[:3]
        title_y = 235
        title_h = max(190, len(title_lines) * 75 + 80)
        draw.rounded_rectangle(
            (48, 190, 1032, 190 + title_h),
            radius=30, fill=dark, outline=accent, width=3
        )
        for line in title_lines:
            draw.text((88, title_y), line, font=title_font,
                      fill=accent, stroke_width=2, stroke_fill=(0, 0, 0, 180))
            title_y += 75

    # La position, la forme et la couleur du bandeau changent automatiquement.
    lines, font, line_height, block_height = draw_text_block(
        draw, subtitle, 880, 0, 880, style, font_size=42, max_lines=5
    )
    if layout == "top":
        box = (45, 1330, 1035, 1330 + block_height)
        text_x, text_y = 85, 1365
    elif layout == "left":
        box = (42, 1370, 850, 1855)
        text_x, text_y = 78, 1410
    elif layout == "band":
        box = (0, 1450, WIDTH, 1920)
        text_x, text_y = 70, 1500
    elif layout == "minimal":
        box = (55, 1450, 1025, 1860)
        text_x, text_y = 90, 1490
    else:
        box = (45, 1430, 1035, 1865)
        text_x, text_y = 85, 1470

    radius = 0 if layout == "band" else 28
    draw.rounded_rectangle(box, radius=radius, fill=dark, outline=accent, width=2)

    label_font = get_font(27, bold=True)
    label = APP_NAME
    draw.text((text_x, text_y), label, font=label_font, fill=accent)
    y = text_y + 55
    for line in lines:
        draw.text((text_x, y), line, font=font, fill=text_color,
                  stroke_width=1, stroke_fill=(0, 0, 0, 150))
        y += line_height

    return np.array(Image.alpha_composite(image, overlay).convert("RGB"))

async def create_voice(text, output_path, voice):
    tts = edge_tts.Communicate(
        text=text, voice=voice, rate="+0%", volume="+0%"
    )
    await tts.save(str(output_path))

def build_video(script, images, output, voice, progress, video_title,
                scene_settings=None, automatic_mode=True):
    clips, audios = [], []
    scene_settings = scene_settings or [{} for _ in script]
    final_video = None
    narration_audio = None

    with tempfile.TemporaryDirectory() as temp_dir:
        temp_dir = Path(temp_dir)
        try:
            total_sentences = sum(len(split_sentences(p)) for p in script)
            completed = 0

            for scene_index, (paragraph, image_path) in enumerate(zip(script, images)):
                sentences = split_sentences(paragraph)
                settings = scene_settings[scene_index] if scene_index < len(scene_settings) else {}
                requested_style = None if automatic_mode else settings.get("style")
                scene_style = next(
                    (item for item in VISUAL_STYLES if item["name"] == requested_style),
                    random.choice(VISUAL_STYLES)
                )
                scene_start_duration = sum(a.duration for a in audios)
                last_visual = None

                for sentence_index, sentence in enumerate(sentences):
                    completed += 1
                    progress(
                        f"Voix et sous-titres : {completed}/{total_sentences}",
                        int(completed / max(1, total_sentences) * 60),
                    )

                    audio_path = temp_dir / f"voice_{scene_index:03d}_{sentence_index:03d}.mp3"
                    asyncio.run(create_voice(sentence, audio_path, voice))
                    audio = AudioFileClip(str(audio_path))
                    audios.append(audio)

                    # Les sous-titres changent par petits groupes de mots.
                    # La durée est répartie selon la longueur des groupes :
                    # c'est une synchronisation estimée, pas un alignement phonétique.
                    chunks = caption_chunks(sentence, words_per_chunk=3)
                    weights = [max(1, len(chunk.replace(" ", ""))) for chunk in chunks]
                    total_weight = sum(weights)
                    sentence_clips = []

                    title = video_title if scene_index == 0 and sentence_index == 0 else None
                    for chunk_index, (chunk, weight) in enumerate(zip(chunks, weights)):
                        chunk_duration = audio.duration * weight / total_weight
                        frame = make_scene_image(
                            image_path, chunk, title if chunk_index == 0 else None,
                            style=scene_style
                        )
                        visual = ImageClip(frame).with_duration(chunk_duration)
                        visual = add_slow_zoom(visual, chunk_duration)
                        sentence_clips.append(visual)

                    sentence_video = concatenate_videoclips(sentence_clips, method="compose")
                    sentence_video = sentence_video.with_audio(audio)
                    clips.append(sentence_video)
                    last_visual = sentence_clips[-1]

                # En mode manuel, la durée choisie est une durée minimale :
                # la narration n'est jamais coupée si elle est plus longue.
                target_duration = None if automatic_mode else settings.get("duration")
                spoken_duration = sum(a.duration for a in audios) - scene_start_duration
                if target_duration and target_duration > spoken_duration and last_visual is not None:
                    extra = float(target_duration) - spoken_duration
                    still_frame = last_visual.get_frame(max(0, last_visual.duration - 0.05))
                    clips.append(ImageClip(still_frame).with_duration(extra))

            if not clips:
                raise ValueError("Le script ne contient aucune phrase exploitable.")

            progress("Assemblage des scènes…", 75)
            final_video = concatenate_videoclips(clips, method="compose")

            # La vidéo exportée contient uniquement la narration.
            # La musique pourra être ajoutée directement dans TikTok.
            # Preserve each scene audio and intentional silent padding.
            # Replacing this with concatenated narration would shift later scenes.

            progress("Export de la vidéo MP4…", 90)
            output = os.path.abspath(os.path.expanduser(output))
            os.makedirs(os.path.dirname(output) or ".", exist_ok=True)
            temp_audio = str(temp_dir / "audio_temp.m4a")
            final_video.write_videofile(
                output, fps=FPS, codec="libx264", audio_codec="aac",
                temp_audiofile=temp_audio, remove_temp=True, logger=None,
            )
            progress("Vidéo terminée !", 100)

        finally:
            for item in [final_video, narration_audio]:
                if item is not None:
                    try:
                        item.close()
                    except Exception:
                        pass
            for clip in clips:
                try:
                    clip.close()
                except Exception:
                    pass
            for audio in audios:
                try:
                    audio.close()
                except Exception:
                    pass

def request_ai_script(self, topic, duration, style, pace):
    system_prompt = "Tu es un scénariste et documentaliste francophone spécialisé dans le Mali. Tu rédiges un contenu TikTok clair, vivant et respectueux. N'invente jamais de dates, citations, faits historiques ou chiffres. Si un fait est incertain, formule-le prudemment ou signale-le dans les notes. Retourne exclusivement un objet JSON valide, sans markdown."
    user_prompt = f"""\nPrépare une vidéo TikTok sur le sujet suivant : {topic}\n\nContraintes :\n- Durée visée : {duration}.\n- Style : {style}.\n- Rythme : {pace}.\n- Public francophone, ton accessible et captivant.\n- Prévois 3 propositions d'accroche courtes.\n- Rédige une introduction, puis des scènes distinctes et faciles à illustrer.\n- Termine par une conclusion avec un appel à commenter et à s'abonner à Explorons le Mali.\n- La narration doit être adaptée à la durée choisie, sans dépasser inutilement.\n- Pour chaque scène, donne une suggestion d'image réaliste et précise.\n- Prépare aussi une description TikTok et 5 à 8 hashtags pertinents.\n- Le texte des scènes doit être directement exploitable pour une narration orale.\n- N'ajoute pas de musique.\n\nStructure JSON obligatoire :\n{{\n  "title": "titre court",\n  "hooks": ["accroche 1", "accroche 2", "accroche 3"],\n  "intro": "texte d'introduction",\n  "scenes": [\n    {{"text": "texte narratif de la scène", "image_prompt": "description de l'image"}},\n    {{"text": "texte narratif de la scène", "image_prompt": "description de l'image"}}\n  ],\n  "conclusion": "conclusion et appel à l'action",\n  "tiktok_description": "description",\n  "hashtags": ["#..."],\n  "notes": "éventuelles précautions factuelles, sinon chaîne vide"\n}}\n"""
    payload = {'model': self.ai_model, 'messages': [{'role': 'system', 'content': system_prompt}, {'role': 'user', 'content': user_prompt}], 'temperature': 0.7, 'response_format': {'type': 'json_object'}}
    request = urllib.request.Request(self.ai_endpoint, data=json.dumps(payload, ensure_ascii=False).encode('utf-8'), headers={'Authorization': f'Bearer {self.ai_api_key}', 'Content-Type': 'application/json'}, method='POST')
    try:
        with urllib.request.urlopen(request, timeout=120) as response:
            response_data = json.loads(response.read().decode('utf-8'))
    except urllib.error.HTTPError as error:
        detail = error.read().decode('utf-8', errors='replace')[:1200]
        raise RuntimeError(f'Le service IA a répondu HTTP {error.code}.\n{detail}') from error
    except urllib.error.URLError as error:
        raise RuntimeError(f'Connexion au service IA impossible : {error.reason}') from error
    try:
        content = response_data['choices'][0]['message']['content']
        data = json.loads(content)
    except (KeyError, IndexError, TypeError, json.JSONDecodeError) as error:
        raise RuntimeError("La réponse du service IA n'est pas au format JSON attendu.") from error
    scenes = data.get('scenes')
    if not isinstance(scenes, list) or not scenes:
        raise RuntimeError("L'IA n'a pas fourni de scènes exploitables.")
    scene_texts = []
    image_ideas = []
    intro = str(data.get('intro', '')).strip()
    if intro:
        scene_texts.append(intro)
    for index, scene in enumerate(scenes, start=1):
        if not isinstance(scene, dict):
            continue
        text = str(scene.get('text', '')).strip()
        if text:
            scene_texts.append(text)
        prompt = str(scene.get('image_prompt', '')).strip()
        if prompt:
            image_ideas.append(f'Scène {index} : {prompt}')
    conclusion = str(data.get('conclusion', '')).strip()
    if conclusion:
        scene_texts.append(conclusion)
    if not scene_texts:
        raise RuntimeError('Le script généré est vide.')
    hooks = data.get('hooks', [])
    hooks_text = '\n'.join((f'• {str(item).strip()}' for item in hooks[:3] if str(item).strip())) if isinstance(hooks, list) else ''
    hashtags = data.get('hashtags', [])
    hashtags_text = ' '.join((str(tag).strip() for tag in hashtags if str(tag).strip())) if isinstance(hashtags, list) else ''
    extras = ['ACCROCHES PROPOSÉES', hooks_text or 'Aucune accroche fournie.', '', "SUGGESTIONS D'IMAGES", '\n'.join(image_ideas) or 'Aucune suggestion fournie.', '', 'DESCRIPTION TIKTOK', str(data.get('tiktok_description', '')).strip(), '', 'HASHTAGS', hashtags_text]
    notes = str(data.get('notes', '')).strip()
    if notes:
        extras.extend(['', 'NOTES DE VÉRIFICATION', notes])
    return {'title': str(data.get('title', topic)).strip() or topic, 'script': '\n\n'.join(scene_texts), 'extras': '\n'.join(extras), 'scene_count': len(scene_texts)}

def transform_video(source_path, output, settings, progress, preview_time=None):
    rendered = text_clip = source = None
    try:
        from moviepy import VideoFileClip, CompositeVideoClip, ImageClip
        from PIL import ImageEnhance, ImageOps, ImageDraw, ImageFont
        source = VideoFileClip(source_path)
        start = settings['start']
        end = settings['end']
        rendered = source.subclipped(start, end)
        speed = settings['speed']
        if speed != 1:
            rendered = rendered.with_speed_scaled(speed)
        target = settings['target_duration']
        if target is not None and rendered.duration > target:
            rendered = rendered.subclipped(0, target)
        formats = {'Vertical 9:16': (1080, 1920), 'Carré 1:1': (1080, 1080), 'Paysage 16:9': (1920, 1080)}
        output_size = formats.get(settings['format'])
        if output_size:
            target_w, target_h = output_size
            source_ratio = rendered.w / rendered.h
            target_ratio = target_w / target_h
            if source_ratio > target_ratio:
                resized = rendered.resized(height=target_h)
            else:
                resized = rendered.resized(width=target_w)
            x_center = resized.w / 2
            y_center = resized.h / 2
            x1 = max(0, x_center - target_w / 2)
            y1 = max(0, y_center - target_h / 2)
            rendered = resized.cropped(x1=x1, y1=y1, width=target_w, height=target_h)
        brightness = settings['brightness']
        contrast = settings['contrast']
        saturation = settings['saturation']
        filter_name = settings['filter']

        def adjust_frame(frame):
            image = Image.fromarray(frame).convert('RGB')
            if filter_name == 'Noir et blanc':
                image = ImageOps.grayscale(image).convert('RGB')
            elif filter_name == 'Sépia':
                gray = ImageOps.grayscale(image)
                image = ImageOps.colorize(gray, black='#382719', white='#E8C99A').convert('RGB')
            elif filter_name == 'Chaud':
                r, g, b = image.split()
                image = Image.merge('RGB', (r.point(lambda p: min(255, int(p * 1.08))), g.point(lambda p: min(255, int(p * 1.02))), b.point(lambda p: int(p * 0.92))))
            elif filter_name == 'Froid':
                r, g, b = image.split()
                image = Image.merge('RGB', (r.point(lambda p: int(p * 0.92)), g.point(lambda p: int(p * 1.0)), b.point(lambda p: min(255, int(p * 1.1)))))
            image = ImageEnhance.Brightness(image).enhance(brightness)
            image = ImageEnhance.Contrast(image).enhance(contrast)
            image = ImageEnhance.Color(image).enhance(saturation)
            return np.array(image)
        rendered = rendered.image_transform(adjust_frame)
        overlay_text = settings['text']
        if overlay_text:
            width = int(rendered.w)
            height = int(rendered.h)
            overlay = Image.new('RGBA', (width, height), (0, 0, 0, 0))
            draw = ImageDraw.Draw(overlay)
            font_size = max(28, int(width * 0.055))
            try:
                font = get_font(font_size, bold=True)
            except Exception:
                font = ImageFont.load_default()
            max_text_width = int(width * 0.88)
            words = overlay_text.split()
            lines = []
            current_line = ''
            for word in words:
                candidate = f'{current_line} {word}'.strip()
                box = draw.textbbox((0, 0), candidate, font=font)
                if box[2] - box[0] <= max_text_width:
                    current_line = candidate
                else:
                    if current_line:
                        lines.append(current_line)
                    current_line = word
            if current_line:
                lines.append(current_line)
            line_height = int(font_size * 1.35)
            text_height = line_height * len(lines)
            padding = int(font_size * 0.55)
            if settings['text_position'] == 'Haut':
                text_y = int(height * 0.1)
            elif settings['text_position'] == 'Centre':
                text_y = (height - text_height) // 2
            else:
                text_y = int(height * 0.78) - text_height // 2
            text_y = max(padding, min(text_y, height - text_height - padding))
            for index, line in enumerate(lines):
                box = draw.textbbox((0, 0), line, font=font)
                line_width = box[2] - box[0]
                x = (width - line_width) // 2
                y = text_y + index * line_height
                draw.text((x + 3, y + 3), line, font=font, fill=(0, 0, 0, 180), stroke_width=2, stroke_fill=(0, 0, 0, 180))
                draw.text((x, y), line, font=font, fill=(255, 255, 255, 255), stroke_width=2, stroke_fill=(20, 40, 30, 255))
            text_clip = ImageClip(np.array(overlay)).with_duration(rendered.duration)
            text_clip = text_clip.with_position(('center', 'center'))
            rendered = CompositeVideoClip([rendered, text_clip], size=(width, height))
        if preview_time is not None:
            return rendered.get_frame(max(0, min(float(preview_time), rendered.duration - 0.001)))
        rendered.write_videofile(output, codec='libx264', audio_codec='aac', fps=30, preset='medium', threads=4, logger=None)
    finally:
        for item in (text_clip, rendered, source):
            if item is not None:
                try:
                    item.close()
                except Exception:
                    pass

import requests
from typing import Callable
import unicodedata
COMMONS_API = "https://commons.wikimedia.org/w/api.php"
HEADERS = {"User-Agent": "ExploronsMaliFlutter/1.0 (video studio)"}

def clean_text(value: str) -> str:
    value = value.replace("\r", "\n")
    value = re.sub(r"[ \t]+", " ", value)
    value = re.sub(r"\n{3,}", "\n\n", value)
    return value.strip()

def split_into_scenes(article: str, max_words: int = 24) -> list[str]:

    """Découpe le texte en scènes courtes sans imposer un paragraphe par image."""

    text = clean_text(article)

    if not text:

        return []

    # Une phrase par unité, puis regroupement des phrases trop courtes.

    sentences = [s.strip() for s in re.split(r"(?<=[.!?])\s+", text) if s.strip()]

    scenes: list[str] = []

    current: list[str] = []

    count = 0

    for sentence in sentences:

        words = len(sentence.split())

        if current and count + words > max_words:

            scenes.append(" ".join(current))

            current, count = [], 0

        current.append(sentence)

        count += words

    if current:

        scenes.append(" ".join(current))

    return scenes

def _normalise_search_text(value: str) -> str:
    return unicodedata.normalize("NFKD", value).encode("ascii", "ignore").decode("ascii").lower()

def image_search_plan(scene: str) -> tuple[str | None, str]:
    """
    Produit une seule requête ciblée par scène.
    Les mots-clés sont testés comme des mots/expressions, jamais comme de simples
    sous-chaînes (ce qui faisait détecter 'or' dans 'améliorer', par exemple).
    """
    text = _normalise_search_text(scene)

    def has(*terms: str) -> bool:
        return any(re.search(r"(?<![a-z0-9])" + re.escape(_normalise_search_text(t)) +
                             r"(?![a-z0-9])", text) for t in terms)

    # Les scènes de conclusion/CTA ne doivent pas recevoir une photo arbitraire.
    if has("abonnez-vous", "abonnez", "dites-nous", "commentaire", "votre avis", "c'etait"):
        return None, "carte de conclusion aux couleurs de l'application"

    # Priorité au sujet précis avant le thème minier général.
    if has("informatique", "systeme informatique", "donnees", "numerique", "logiciel", "gestion"):
        return "geographic information system GIS computer spatial data mining", "système informatique et données géologiques"

    if has("cartographie", "cartographier", "geologique", "geologie", "carte geologique"):
        return "Mali geological map mineral resources geological survey", "cartographie et géologie du Mali"

    if has("russie", "russe", "rosgeologia", "cooperation", "accord"):
        return "Mali Russia mining cooperation flags official meeting", "coopération Mali-Russie"

    if has("cout", "calendrier", "modalites", "projet", "annonce", "contrat"):
        return "Mali gold mining project mine industrial operations", "projet minier au Mali"

    if has("or", "mine", "minier", "miniere", "minieres", "exploitation", "ressources naturelles"):
        return "Mali gold mine Sadiola open pit mining", "exploitation de l'or au Mali"

    if has("ressources", "enjeu", "valoriser", "richesses"):
        return "Mali mineral resources geological survey mining map", "ressources minérales du Mali"

    return "Mali mining geology gold mine", "actualité minière au Mali"

def _candidate_text(page: dict, meta: dict) -> str:
    bits = [page.get("title", "")]
    for key in ("ImageDescription", "ObjectName", "Categories"):
        value = meta.get(key, {}).get("value", "")
        if isinstance(value, str):
            bits.append(re.sub(r"<[^>]+>", " ", value))
    return _normalise_search_text(" ".join(bits))

def _candidate_score(page: dict, meta: dict, query: str, avoid_titles: set[str]) -> int:
    title = page.get("title", "")
    if title in avoid_titles:
        return -100
    text = _candidate_text(page, meta)
    q_words = [w for w in _normalise_search_text(query).split()
               if len(w) >= 4 and w not in {"with", "from", "into", "mali"}]
    score = sum(3 if re.search(r"(?<![a-z0-9])" + re.escape(w) + r"(?![a-z0-9])",
                               _normalise_search_text(title)) else
                1 if w in text else 0 for w in q_words)
    # Écarte les images manifestement génériques ou hors sujet.
    bad = ("blue marble", "earth from space", "planet earth", "boulangerie",
           "bakery", "historic wall map", "18th century map")
    if any(term in text for term in bad):
        score -= 12
    return score

def search_commons_image(query: str, timeout: int = 25,
                         avoid_titles: set[str] | None = None) -> dict | None:
    """Cherche plusieurs candidats Commons et choisit le titre/métadonnées les plus proches."""
    import time

    avoid_titles = avoid_titles or set()
    params = {
        "action": "query",
        "format": "json",
        "formatversion": 2,
        "generator": "search",
        "gsrsearch": f"filetype:bitmap {query}",
        "gsrnamespace": 6,
        "gsrlimit": 20,
        "prop": "imageinfo",
        "iiprop": "url|extmetadata",
        "iiurlwidth": 1400,
    }

    # Respecte les limites de Wikimedia et retente les réponses 429/503.
    response = None
    for attempt in range(4):
        response = requests.get(COMMONS_API, params=params, headers=HEADERS, timeout=timeout)
        if response.status_code not in (429, 503):
            break
        retry_after = response.headers.get("Retry-After")
        try:
            wait = min(20, max(2, int(retry_after))) if retry_after else 2 ** (attempt + 1)
        except ValueError:
            wait = 2 ** (attempt + 1)
        time.sleep(wait)
    response.raise_for_status()

    data = response.json()
    if "error" in data:
        raise RuntimeError(f"Erreur API Wikimedia : {data['error'].get('info', data['error'])}")
    pages = data.get("query", {}).get("pages", [])
    if isinstance(pages, dict):
        pages = list(pages.values())

    ranked = []
    for page in pages:
        info = (page.get("imageinfo") or [{}])[0]
        url = info.get("thumburl") or info.get("url")
        if not url:
            continue
        meta = info.get("extmetadata", {})
        score = _candidate_score(page, meta, query, avoid_titles)
        if score >= 2:
            ranked.append((score, page, info, meta))

    if not ranked:
        return None

    ranked.sort(key=lambda item: item[0], reverse=True)
    _, page, info, meta = ranked[0]

    def plain(key: str) -> str:
        raw = meta.get(key, {}).get("value", "")
        return re.sub(r"<[^>]+>", "", str(raw)).strip()

    title = page.get("title", "Image Wikimedia Commons")
    return {
        "title": title,
        "url": info.get("thumburl") or info.get("url"),
        "page": "https://commons.wikimedia.org/wiki/" + title.replace(" ", "_"),
        "artist": plain("Artist"),
        "license": plain("LicenseShortName"),
        "credit": plain("Credit"),
    }

def find_commons_image(scene: str, avoid_titles: set[str] | None = None) -> tuple[dict | None, str]:
    """Recherche une image ciblée. Préfère l'absence d'image à une illustration hors sujet."""
    import time

    query, topic = image_search_plan(scene)
    if query is None:
        return None, f"Scène éditoriale : {topic}; aucune photo arbitraire recherchée."
    try:
        result = search_commons_image(query, avoid_titles=avoid_titles)
        if result:
            return result, f"Recherche ciblée ({topic}) : {query}"
        return None, f"Aucun résultat suffisamment pertinent pour : {query}"
    except requests.RequestException as exc:
        return None, f"Erreur réseau Wikimedia pour « {query} » : {type(exc).__name__}: {exc}"
    finally:
        # Une seule requête par scène + pause pour limiter les réponses HTTP 429.
        time.sleep(1.5)

def download_image(info: dict, destination: Path) -> Path:
    response = requests.get(info["url"], headers=HEADERS, timeout=35)
    response.raise_for_status()
    destination.parent.mkdir(parents=True, exist_ok=True)
    destination.write_bytes(response.content)
    try:
        with Image.open(destination) as im:
            im.verify()
    except Exception:
        destination.unlink(missing_ok=True)
        raise ValueError("Le fichier téléchargé n'est pas une image valide.")
    return destination

from PIL import ImageOps
GREEN = (10,35,25)
GOLD = (230,190,85)
WHITE = (255,255,255)

def make_frame(image_path: Path | None, subtitle: str, opening_title: str | None = None) -> np.ndarray:

    if image_path and image_path.exists():

        with Image.open(image_path) as source:

            image = ImageOps.fit(source.convert("RGB"), (WIDTH, HEIGHT), method=Image.Resampling.LANCZOS)

    else:

        # Visuel de secours aux couleurs de la marque si aucune image pertinente n'est trouvée.

        image = Image.new("RGB", (WIDTH, HEIGHT), (22, 55, 43))

        d = ImageDraw.Draw(image)

        d.ellipse((650, 100, 1250, 700), fill=(35, 82, 62))

        d.ellipse((-250, 1050, 450, 1750), fill=(28, 70, 52))

        d.rectangle((0, 0, WIDTH, 18), fill=GOLD)

    draw = ImageDraw.Draw(image, "RGBA")



    # Bandeau de titre au début de la vidéo.

    if opening_title:

        draw.rounded_rectangle((48, 155, 1032, 500), radius=30, fill=(*GREEN, 225), outline=(*GOLD, 255), width=4)

        title_font = get_font(57, True)

        lines = wrap_text(draw, opening_title.upper(), title_font, 850)[:3]

        y = 225

        for line in lines:

            draw.text((88, y), line, font=title_font, fill=(*GOLD, 255), stroke_width=2, stroke_fill=(0, 0, 0, 255))

            y += 78



    # Bandeau de sous-titres dans la zone sûre des formats verticaux.

    draw.rounded_rectangle((42, 1370, 1038, 1848), radius=28, fill=(5, 18, 13, 218), outline=(*GOLD, 210), width=3)

    draw.text((82, 1410), APP_NAME, font=get_font(30, True), fill=(*GOLD, 255))

    lines = wrap_text(draw, subtitle, get_font(43, True), 880)

    lines = lines[:5]

    line_height = 66

    y = 1490 + max(0, (300 - len(lines) * line_height) // 2)

    for line in lines:

        draw.text((82, y), line, font=get_font(43, True), fill=(*WHITE, 255), stroke_width=2, stroke_fill=(0, 0, 0, 255))

        y += line_height

    return np.asarray(image)

def build_classic_video(scenes: list[str], image_paths: list[Path | None], output: Path,

                voice: str, title: str, progress: Callable[[str, int], None]) -> None:

    clips, audio_handles = [], []

    with tempfile.TemporaryDirectory(prefix="mali_studio_") as tmp:

        tmp_path = Path(tmp)

        try:

            for index, scene in enumerate(scenes):

                progress(f"Narration et scène {index + 1}/{len(scenes)}…", int(index / max(1, len(scenes)) * 75))

                audio_path = tmp_path / f"audio_{index:03d}.mp3"

                asyncio.run(create_voice(scene, audio_path, voice))

                audio = AudioFileClip(str(audio_path))

                audio_handles.append(audio)

                frame = make_frame(image_paths[index], scene, title if index == 0 else None)

                clip = ImageClip(frame).with_duration(audio.duration).with_audio(audio)

                clips.append(clip)

            progress("Assemblage et export MP4…", 85)

            final = concatenate_videoclips(clips, method="compose")

            final.write_videofile(

                str(output), fps=FPS, codec="libx264", audio_codec="aac",

                preset="medium", threads=max(1, (os.cpu_count() or 2) - 1),

                logger=None,

            )

            final.close()

            progress("Vidéo terminée !", 100)

        finally:

            for clip in clips:

                try: clip.close()

                except Exception: pass

            for audio in audio_handles:

                try: audio.close()

                except Exception: pass
