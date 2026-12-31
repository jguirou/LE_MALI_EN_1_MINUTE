import asyncio
import json
import os
import queue
import random
import re
import sys
import tempfile
import threading
import urllib.request
import urllib.error
import random
from pathlib import Path
import tkinter as tk
from tkinter import filedialog, messagebox

import customtkinter as ctk
import edge_tts
import numpy as np
from PIL import Image, ImageDraw, ImageFont

# from moviepy import ImageClip, AudioFileClip, concatenate_audioclips, concatenate_videoclips

from moviepy import (
    ImageClip,
    AudioFileClip,
    concatenate_audioclips,
    concatenate_videoclips,
    VideoFileClip,
    CompositeVideoClip,
)


# ============================================================
# CONFIGURATION
# ============================================================

APP_NAME = "EXPLORONS LE MALI"
WATERMARK_TEXT = "@ExploronsMali"
WIDTH, HEIGHT, FPS = 1080, 1920, 30
LOGO_FILE = "logo_explorons_mali.png"

VOICE_OPTIONS = {
    "Henri – voix masculine française": "fr-FR-HenriNeural",
    "Remy – voix masculine française": "fr-FR-RemyMultilingualNeural",
    "Denise – voix féminine française": "fr-FR-DeniseNeural",
}

ctk.set_appearance_mode("light")
ctk.set_default_color_theme("green")


# ============================================================
# RESSOURCES ET OUTILS TEXTE
# ============================================================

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
            "/System/Library/Fonts/Supplemental/Arial Bold.ttf",
            "/Library/Fonts/Arial Bold.ttf",
            "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf",
        ]
        if bold
        else [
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


# ============================================================
# HABILLAGES VISUELS : UN STYLE EST CHOISI AUTOMATIQUEMENT
# ============================================================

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


# ============================================================
# NARRATION ET CONSTRUCTION VIDÉO
# ============================================================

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

            # La narration est reconstruite en une seule piste continue.
            narration_audio = concatenate_audioclips(audios)
            # La vidéo exportée contient uniquement la narration.
            # La musique pourra être ajoutée directement dans TikTok.
            final_video = final_video.with_audio(narration_audio)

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


# ============================================================
# INTERFACE
# ============================================================

class MaliStudio(ctk.CTk):
    def __init__(self):
        super().__init__()
        self.title("Explorons le Mali — Studio Vidéo")
        self.geometry("1050x850")
        self.minsize(760, 650)

        self.images = []
        self.scene_settings = []  # style/durée spécifiques à chaque scène
        self.drag_start_index = None
        self.events = queue.Queue()
        self.logo_image = None
        self.is_generating = False
        self.project_path = None
        self.ai_api_key = os.environ.get("OPENAI_API_KEY", "")
        self.ai_endpoint = os.environ.get(
            "OPENAI_BASE_URL", "https://api.openai.com/v1/chat/completions"
        )
        self.ai_model = os.environ.get("OPENAI_MODEL", "gpt-4.1-mini")
        self.is_ai_generating = False

        self.configure(fg_color="#F3F1E9")
        self.create_interface()
        self.after(150, self.check_events)

    def create_interface(self):
        header = ctk.CTkFrame(self, fg_color="#17372D", corner_radius=18)
        header.pack(fill="x", padx=16, pady=(14, 8))

        logo_path = resource_path(LOGO_FILE)
        if os.path.exists(logo_path):
            try:
                logo = Image.open(logo_path).convert("RGBA")
                self.logo_image = ctk.CTkImage(
                    light_image=logo, dark_image=logo, size=(78, 78)
                )
                ctk.CTkLabel(header, image=self.logo_image, text="").pack(
                    side="left", padx=12, pady=8
                )
            except Exception as error:
                print("Erreur chargement logo :", error)

        header_text = ctk.CTkFrame(header, fg_color="transparent")
        header_text.pack(side="left", fill="both", expand=True, pady=12)
        ctk.CTkLabel(
            header_text, text="🇲🇱 EXPLORONS LE MALI",
            font=("Arial", 24, "bold"), text_color="#F1C76A"
        ).pack(anchor="w")
        ctk.CTkLabel(
            header_text, text="STUDIO AUTOMATIQUE DE CRÉATION VIDÉO",
            font=("Arial", 11), text_color="#E3E8DF"
        ).pack(anchor="w", pady=(4, 0))

        main = ctk.CTkScrollableFrame(
            self, fg_color="transparent",
            scrollbar_button_color="#1D5945",
            scrollbar_button_hover_color="#D2A63E",
        )
        main.pack(fill="both", expand=True, padx=16, pady=(4, 12))

                # Nouveau module indépendant : transformation d'une vidéo existante
        transform_frame = ctk.CTkFrame(
            main, fg_color="#E7EDE7", corner_radius=12
        )
        transform_frame.pack(fill="x", pady=(4, 12))

        ctk.CTkLabel(
            transform_frame,
            text="🎬 TRANSFORMER UNE VIDÉO EXISTANTE",
            font=("Arial", 15, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=14, pady=(12, 4))

        ctk.CTkLabel(
            transform_frame,
            text="Importe un MP4 ou MOV, ajuste son cadrage et son rendu, puis exporte une nouvelle vidéo.",
            font=("Arial", 11),
            text_color="#526359",
            wraplength=700,
            justify="left",
        ).pack(anchor="w", padx=14, pady=(0, 10))

        ctk.CTkButton(
            transform_frame,
            text="✂️ OUVRIR LE TRANSFORMATEUR VIDÉO",
            command=self.open_video_transformer,
            height=42,
            fg_color="#1D5945",
            hover_color="#17372D",
            font=("Arial", 13, "bold"),
        ).pack(fill="x", padx=14, pady=(0, 12))

        project_row = ctk.CTkFrame(main, fg_color="transparent")
        project_row.pack(fill="x", pady=(4, 10))
        ctk.CTkButton(
            project_row, text="💾 Enregistrer le projet",
            command=self.save_project, height=38,
            fg_color="#1D5945", hover_color="#17372D"
        ).pack(side="left", padx=(0, 7))
        ctk.CTkButton(
            project_row, text="📂 Ouvrir un projet",
            command=self.load_project, height=38,
            fg_color="#8D743B", hover_color="#705C30"
        ).pack(side="left")
        self.project_label = ctk.CTkLabel(
            project_row, text="Projet non enregistré",
            font=("Arial", 10), text_color="#6B746D"
        )
        self.project_label.pack(side="right", padx=4)

        ctk.CTkLabel(
            main, text="TITRE PRINCIPAL DE LA VIDÉO",
            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(8, 7))

        self.video_title = ctk.CTkEntry(
            main, height=42, corner_radius=10,
            placeholder_text="Ex. : À LA DÉCOUVERTE DE BAMAKO",
            fg_color="#FFFFFF", text_color="#17372D"
        )
        self.video_title.pack(fill="x", pady=(0, 14))

        # Préparation du contenu : rédaction manuelle ou assistance IA.
        ctk.CTkLabel(
            main, text="PRÉPARER LE CONTENU",
            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(2, 7))

        prep_panel = ctk.CTkFrame(
            main, fg_color="#FFFFFF", corner_radius=12,
            border_width=1, border_color="#D7D5C9"
        )
        prep_panel.pack(fill="x", pady=(0, 14))

        prep_top = ctk.CTkFrame(prep_panel, fg_color="transparent")
        prep_top.pack(fill="x", padx=12, pady=(12, 6))
        ctk.CTkLabel(
            prep_top, text="Mode de préparation :",
            font=("Arial", 11, "bold"), text_color="#17372D"
        ).pack(side="left")
        self.preparation_mode = ctk.CTkOptionMenu(
            prep_top, values=["Manuel", "IA — à partir d'un sujet"],
            width=230, fg_color="#1D5945", button_color="#17372D"
        )
        self.preparation_mode.set("Manuel")
        self.preparation_mode.pack(side="left", padx=10)

        ctk.CTkLabel(
            prep_panel, text="Sujet de la vidéo (pour le mode IA)",
            font=("Arial", 11, "bold"), text_color="#17372D"
        ).pack(anchor="w", padx=12, pady=(5, 4))
        self.topic_entry = ctk.CTkEntry(
            prep_panel, height=38, placeholder_text="Ex. : Les mystères de Tombouctou",
            fg_color="#FAFAF7", text_color="#17372D"
        )
        self.topic_entry.pack(fill="x", padx=12)

        options_row = ctk.CTkFrame(prep_panel, fg_color="transparent")
        options_row.pack(fill="x", padx=12, pady=8)
        ctk.CTkLabel(options_row, text="Durée :", text_color="#17372D").pack(side="left")
        self.ai_duration = ctk.CTkOptionMenu(
            options_row, values=["30 secondes", "60 secondes", "90 secondes", "3 minutes"],
            width=135, fg_color="#1D5945", button_color="#17372D"
        )
        self.ai_duration.set("60 secondes")
        self.ai_duration.pack(side="left", padx=(6, 14))
        ctk.CTkLabel(options_row, text="Style :", text_color="#17372D").pack(side="left")
        self.ai_style = ctk.CTkOptionMenu(
            options_row,
            values=["Documentaire", "Historique", "Éducatif", "Narratif"],
            width=135, fg_color="#1D5945", button_color="#17372D"
        )
        self.ai_style.set("Documentaire")
        self.ai_style.pack(side="left", padx=6)

        pace_row = ctk.CTkFrame(prep_panel, fg_color="transparent")
        pace_row.pack(fill="x", padx=12, pady=(0, 8))
        ctk.CTkLabel(pace_row, text="Rythme de narration :", text_color="#17372D").pack(side="left")
        self.ai_pace = ctk.CTkOptionMenu(
            pace_row, values=["Dynamique", "Calme et posé"],
            width=160, fg_color="#1D5945", button_color="#17372D"
        )
        self.ai_pace.set("Dynamique")
        self.ai_pace.pack(side="left", padx=8)

        ai_actions = ctk.CTkFrame(prep_panel, fg_color="transparent")
        ai_actions.pack(fill="x", padx=12, pady=(0, 12))
        ctk.CTkButton(
            ai_actions, text="✨ Configurer la connexion IA",
            command=self.configure_ai, fg_color="#8D743B",
            hover_color="#705C30", height=36
        ).pack(side="left", padx=(0, 8))
        self.ai_button = ctk.CTkButton(
            ai_actions, text="Générer le contenu à partir du sujet",
            command=self.generate_ai_content, fg_color="#1D5945",
            hover_color="#17372D", height=36
        )
        self.ai_button.pack(side="left")
        ctk.CTkLabel(
            prep_panel,
            text="L'IA prépare le titre, l'accroche, les scènes, les idées d'images et le texte TikTok. "
                 "Tu gardes la main pour modifier le script et choisir tes images.",
            font=("Arial", 10), text_color="#6B746D", wraplength=850,
            justify="left"
        ).pack(anchor="w", padx=12, pady=(0, 10))

        ctk.CTkLabel(
            main, text="01 — TON SCRIPT (un paragraphe = une scène)",
            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(4, 8))

        self.script_box = ctk.CTkTextbox(
            main, height=170, corner_radius=12,
            fg_color="#FFFFFF", text_color="#172B23",
            font=("Arial", 14), border_width=1, border_color="#D7D5C9"
        )
        self.script_box.pack(fill="x")
        ctk.CTkLabel(
            main,
            text="Sépare les scènes par une ligne vide. Prévois une image par scène.",
            font=("Arial", 11), text_color="#6B746D"
        ).pack(anchor="w", pady=(5, 14))

        ctk.CTkLabel(
            main, text="CONTENUS COMPLÉMENTAIRES (GÉNÉRÉS PAR L'IA)",
            font=("Arial", 13, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(0, 6))
        self.ai_extras = ctk.CTkTextbox(
            main, height=115, corner_radius=10, fg_color="#FFFFFF",
            text_color="#172B23", font=("Arial", 11),
            border_width=1, border_color="#D7D5C9"
        )
        self.ai_extras.pack(fill="x", pady=(0, 6))
        ctk.CTkLabel(
            main, text="Tu peux y retrouver les suggestions visuelles, la description TikTok et les hashtags.",
            font=("Arial", 10), text_color="#6B746D"
        ).pack(anchor="w", pady=(0, 12))

        ctk.CTkLabel(
            main, text="02 — TES IMAGES, DANS L'ORDRE",
            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(0, 8))

        image_panel = ctk.CTkFrame(
            main, fg_color="#FFFFFF", corner_radius=12,
            border_width=1, border_color="#D7D5C9"
        )
        image_panel.pack(fill="both", expand=True)

        list_frame = ctk.CTkFrame(image_panel, fg_color="transparent")
        list_frame.pack(fill="both", expand=True, padx=10, pady=10)

        self.image_list = tk.Listbox(
            list_frame, height=7, selectmode=tk.EXTENDED,
            activestyle="dotbox", exportselection=False,
            font=("Arial", 11), bg="#FFFFFF", fg="#253B30",
            selectbackground="#1D5945", selectforeground="#FFFFFF",
            relief="flat", highlightthickness=1,
            highlightbackground="#D7D5C9",
        )
        scrollbar = tk.Scrollbar(list_frame, orient="vertical", command=self.image_list.yview)
        self.image_list.configure(yscrollcommand=scrollbar.set)
        self.image_list.pack(side="left", fill="both", expand=True)
        scrollbar.pack(side="right", fill="y")
        self.image_list.bind("<Button-1>", self.begin_scene_drag, add="+")
        self.image_list.bind("<ButtonRelease-1>", self.finish_scene_drag, add="+")

        image_buttons = ctk.CTkFrame(main, fg_color="transparent")
        image_buttons.pack(fill="x", pady=8)

        buttons = [
            ("＋ Ajouter", self.add_images, "#1D5945"),
            ("↑ Monter", lambda: self.move_image(-1), "#8D743B"),
            ("↓ Descendre", lambda: self.move_image(1), "#8D743B"),
            ("Retirer sélection", self.remove_selected_images, "#A34C43"),
            ("Tout retirer", self.remove_all_images, "#843D36"),
        ]
        for label, command, color in buttons:
            ctk.CTkButton(
                image_buttons, text=label, command=command,
                fg_color=color, hover_color="#17372D",
                height=34, font=("Arial", 11, "bold")
            ).pack(side="left", padx=(0, 5), pady=3)

        self.image_count = ctk.CTkLabel(
            main, text="0 image", font=("Arial", 11), text_color="#526359"
        )
        self.image_count.pack(anchor="w", pady=(0, 8))

        ctk.CTkButton(
            main, text="👁  PRÉVISUALISER MES SCÈNES",
            command=self.preview_scenes, height=42,
            fg_color="#D2A63E", hover_color="#B88C2C",
            text_color="#17372D", font=("Arial", 13, "bold")
        ).pack(anchor="w", pady=(0, 12))
        editor_row = ctk.CTkFrame(main, fg_color="transparent")
        editor_row.pack(fill="x", pady=(0, 12))
        self.automatic_mode = tk.BooleanVar(value=True)
        ctk.CTkCheckBox(
            editor_row, text="Mode automatique (styles et durées automatiques)",
            variable=self.automatic_mode, onvalue=True, offvalue=False,
            text_color="#17372D", fg_color="#1D5945", hover_color="#17372D",
            font=("Arial", 11, "bold")
        ).pack(side="left", padx=(0, 12))
        ctk.CTkButton(
            editor_row, text="✏️ OUVRIR L'ÉDITEUR DE SCÈNES",
            command=self.open_scene_editor, height=40,
            fg_color="#1D5945", hover_color="#17372D",
            font=("Arial", 12, "bold")
        ).pack(side="left")

        ctk.CTkLabel(
            main, text="03 — VOIX DE NARRATION",
            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(8, 7))

        self.voice_choice = ctk.CTkOptionMenu(
            main, values=list(VOICE_OPTIONS.keys()),
            fg_color="#1D5945", button_color="#17372D", width=300
        )
        self.voice_choice.set("Henri – voix masculine française")
        self.voice_choice.pack(anchor="w")

        ctk.CTkLabel(
            main, text="04 — FORMAT DE SORTIE",

            font=("Arial", 15, "bold"), text_color="#17372D"
        ).pack(anchor="w", pady=(14, 7))

        ctk.CTkLabel(
            main, text="Vertical 9:16 • 1080 × 1920 • 30 FPS • MP4 • Sous-titres animés • Zoom doux",
            font=("Arial", 12), text_color="#526359"
        ).pack(anchor="w")

        action_row = ctk.CTkFrame(main, fg_color="transparent")
        action_row.pack(fill="x", pady=(18, 10))

        self.generate_button = ctk.CTkButton(
            action_row, text="▶  GÉNÉRER MA VIDÉO",
            command=self.start_generation, height=50,
            corner_radius=12, font=("Arial", 16, "bold"),
            fg_color="#D2A63E", hover_color="#B88C2C",
            text_color="#17372D"
        )
        self.generate_button.pack(side="left", fill="x", expand=True, padx=(0, 7))

        self.reset_button = ctk.CTkButton(
            action_row, text="↺ NOUVELLE VIDÉO",
            command=self.reset_project, height=50,
            corner_radius=12, font=("Arial", 13, "bold"),
            fg_color="#A34C43", hover_color="#843D36"
        )
        self.reset_button.pack(side="left")

        self.progress = ctk.CTkProgressBar(main, progress_color="#1D5945")
        self.progress.pack(fill="x")
        self.progress.set(0)

        ctk.CTkLabel(
            main,
            text="Astuce : ajoute ta musique directement dans TikTok après l’export.",
            font=("Arial", 11), text_color="#1D5945",
            wraplength=700, justify="left"
        ).pack(anchor="w", pady=(0, 8))

        self.status = ctk.CTkLabel(
            main, text="Bienvenue dans Explorons le Mali !",
            font=("Arial", 12), text_color="#526359"
        )
        self.status.pack(anchor="w", pady=(8, 18))

        # ========================================================
    # NOUVEAU MODULE : TRANSFORMER UNE VIDÉO EXISTANTE
    # ========================================================

        def _transformer_auto_differentiate(self):
            """
            Applique automatiquement un profil de présentation
            à la vidéo importée et propose immédiatement son export.
            """

            clip = getattr(self, "transformer_video", None)

            if clip is None:
                messagebox.showwarning(
                    "Aucune vidéo",
                    "Importe d'abord une vidéo.",
                    parent=self.transformer_window,
                )
                return

            # Profils éditoriaux de présentation.
            profiles = [
                {
                    "name": "Documentaire chaleureux",
                    "format": "Vertical 9:16",
                    "filter": "Chaud",
                    "brightness": 1.05,
                    "contrast": 1.08,
                    "saturation": 1.08,
                    "speed": "1x",
                },
                {
                    "name": "Documentaire naturel",
                    "format": "Vertical 9:16",
                    "filter": "Aucun",
                    "brightness": 1.02,
                    "contrast": 1.05,
                    "saturation": 1.0,
                    "speed": "1x",
                },
                {
                    "name": "Ambiance cinématographique",
                    "format": "Vertical 9:16",
                    "filter": "Froid",
                    "brightness": 0.98,
                    "contrast": 1.12,
                    "saturation": 0.95,
                    "speed": "1x",
                },
                {
                    "name": "Style patrimoine",
                    "format": "Vertical 9:16",
                    "filter": "Sépia",
                    "brightness": 1.05,
                    "contrast": 1.08,
                    "saturation": 0.9,
                    "speed": "1x",
                },
                {
                    "name": "Style réseaux sociaux",
                    "format": "Vertical 9:16",
                    "filter": "Aucun",
                    "brightness": 1.08,
                    "contrast": 1.12,
                    "saturation": 1.15,
                    "speed": "1x",
                },
            ]

            # Choix automatique d'un profil.
            profile = random.choice(profiles)

            # Appliquer les paramètres à l'interface.
            self.transformer_format.set(profile["format"])
            self.transformer_filter.set(profile["filter"])
            self.transformer_speed.set(profile["speed"])

            self.transformer_brightness.set(profile["brightness"])
            self.transformer_contrast.set(profile["contrast"])
            self.transformer_saturation.set(profile["saturation"])

            # Conserver toute la vidéo : aucun contenu n'est inventé
            # et aucune séquence n'est supprimée automatiquement.
            self.transformer_start.delete(0, tk.END)
            self.transformer_start.insert(0, "0")

            self.transformer_end.delete(0, tk.END)
            self.transformer_end.insert(0, str(round(clip.duration, 2)))

            self.transformer_status.configure(
                text=f"Profil appliqué : {profile['name']}. Préparation de l'export..."
            )

            # Afficher un récapitulatif avant l'export.
            messagebox.showinfo(
                "Personnalisation automatique",
                f"Le profil « {profile['name']} » a été appliqué.\n\n"
                f"Format : {profile['format']}\n"
                f"Filtre : {profile['filter']}\n"
                f"Luminosité : {profile['brightness']}\n"
                f"Contraste : {profile['contrast']}\n"
                f"Saturation : {profile['saturation']}\n\n"
                "Tu peux maintenant exporter cette variante.",
                parent=self.transformer_window,
            )

            # Lancer l'export avec les paramètres appliqués.
            self._transformer_export()

    def open_video_transformer(self):
        """Ouvre un éditeur vidéo indépendant du module de création."""

        if not hasattr(self, "transformer_window") or not self.transformer_window.winfo_exists():
            self.transformer_window = ctk.CTkToplevel(self)
            self.transformer_window.title("Explorons le Mali Studio — Transformer une vidéo")
            self.transformer_window.geometry("1120x850")
            self.transformer_window.minsize(900, 700)
            self.transformer_window.configure(fg_color="#F3F1E9")

            self.transformer_video = None
            self.transformer_path = None
            self.transformer_preview_image = None
            self.transformer_busy = False

            self._build_transformer_interface()

        self.transformer_window.deiconify()
        self.transformer_window.lift()
        self.transformer_window.focus_force()

    def _build_transformer_interface(self):
        """Construit l'interface du transformateur."""

        win = self.transformer_window

        header = ctk.CTkFrame(win, fg_color="#17372D", corner_radius=12)
        header.pack(fill="x", padx=14, pady=12)

        ctk.CTkLabel(
            header,
            text="🎬 TRANSFORMER UNE VIDÉO",
            font=("Arial", 22, "bold"),
            text_color="#F1C76A",
        ).pack(anchor="w", padx=16, pady=(12, 3))

        ctk.CTkLabel(
            header,
            text="Montage, cadrage vertical, couleurs et export MP4",
            font=("Arial", 11),
            text_color="#E3E8DF",
        ).pack(anchor="w", padx=16, pady=(0, 12))

        body = ctk.CTkScrollableFrame(
            win,
            fg_color="transparent",
            scrollbar_button_color="#1D5945",
        )
        body.pack(fill="both", expand=True, padx=14, pady=(0, 10))

        # Fichier source
        source_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        source_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            source_frame,
            text="1. VIDÉO SOURCE",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 5))

        source_row = ctk.CTkFrame(source_frame, fg_color="transparent")
        source_row.pack(fill="x", padx=12, pady=(0, 10))

        ctk.CTkButton(
            source_row,
            text="📂 Importer une vidéo",
            command=self._transformer_import,
            fg_color="#1D5945",
            hover_color="#17372D",
        ).pack(side="left", padx=(0, 8))

        self.transformer_file_label = ctk.CTkLabel(
            source_row,
            text="Aucune vidéo importée",
            text_color="#65736A",
            anchor="w",
        )
        self.transformer_file_label.pack(side="left", fill="x", expand=True)

        # Aperçu
        preview_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        preview_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            preview_frame,
            text="2. APERÇU",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 5))

        self.transformer_preview = ctk.CTkLabel(
            preview_frame,
            text="Importe une vidéo pour afficher l'aperçu.",
            width=320,
            height=300,
            fg_color="#202820",
            text_color="white",
            corner_radius=8,
        )
        self.transformer_preview.pack(padx=12, pady=(0, 10))

        preview_controls = ctk.CTkFrame(
            preview_frame, fg_color="transparent"
        )
        preview_controls.pack(fill="x", padx=12, pady=(0, 10))

        ctk.CTkLabel(
            preview_controls,
            text="Position (secondes) :",
            text_color="#17372D",
        ).pack(side="left")

        self.transformer_preview_time = ctk.CTkEntry(
            preview_controls, width=90
        )
        self.transformer_preview_time.insert(0, "0")
        self.transformer_preview_time.pack(side="left", padx=8)

        ctk.CTkButton(
            preview_controls,
            text="Afficher l'image",
            command=self._transformer_update_preview,
            fg_color="#8D743B",
            hover_color="#705C30",
        ).pack(side="left")

        # Montage et durée
        edit_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        edit_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            edit_frame,
            text="3. MONTAGE ET DURÉE",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 6))

        trim_row = ctk.CTkFrame(edit_frame, fg_color="transparent")
        trim_row.pack(fill="x", padx=12, pady=4)

        ctk.CTkLabel(
            trim_row, text="Début (s)", text_color="#17372D"
        ).pack(side="left")

        self.transformer_start = ctk.CTkEntry(trim_row, width=85)
        self.transformer_start.insert(0, "0")
        self.transformer_start.pack(side="left", padx=(6, 18))

        ctk.CTkLabel(
            trim_row, text="Fin (s)", text_color="#17372D"
        ).pack(side="left")

        self.transformer_end = ctk.CTkEntry(trim_row, width=85)
        self.transformer_end.insert(0, "")
        self.transformer_end.pack(side="left", padx=6)

        duration_row = ctk.CTkFrame(edit_frame, fg_color="transparent")
        duration_row.pack(fill="x", padx=12, pady=5)

        ctk.CTkLabel(
            duration_row,
            text="Durée maximale de sortie :",
            text_color="#17372D",
        ).pack(side="left")

        self.transformer_duration = ctk.CTkOptionMenu(
            duration_row,
            values=["Originale", "30 secondes", "60 secondes",
                    "90 secondes", "3 minutes"],
            fg_color="#1D5945",
            button_color="#17372D",
        )
        self.transformer_duration.set("Originale")
        self.transformer_duration.pack(side="left", padx=8)

        speed_row = ctk.CTkFrame(edit_frame, fg_color="transparent")
        speed_row.pack(fill="x", padx=12, pady=5)

        ctk.CTkLabel(
            speed_row,
            text="Vitesse de lecture :",
            text_color="#17372D",
        ).pack(side="left")

        self.transformer_speed = ctk.CTkOptionMenu(
            speed_row,
            values=["0.5x", "0.75x", "1x", "1.25x", "1.5x", "2x"],
            fg_color="#1D5945",
            button_color="#17372D",
        )
        self.transformer_speed.set("1x")
        self.transformer_speed.pack(side="left", padx=8)

        # Cadrage
        crop_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        crop_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            crop_frame,
            text="4. FORMAT ET CADRAGE",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 6))

        self.transformer_format = ctk.CTkOptionMenu(
            crop_frame,
            values=["Vertical 9:16", "Carré 1:1", "Paysage 16:9", "Original"],
            fg_color="#1D5945",
            button_color="#17372D",
        )
        self.transformer_format.set("Vertical 9:16")
        self.transformer_format.pack(anchor="w", padx=12, pady=(0, 10))

        # Couleurs
        color_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        color_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            color_frame,
            text="5. COULEURS ET FILTRES",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 6))

        self.transformer_filter = ctk.CTkOptionMenu(
            color_frame,
            values=[
                "Aucun",
                "Noir et blanc",
                "Sépia",
                "Chaud",
                "Froid",
            ],
            fg_color="#1D5945",
            button_color="#17372D",
        )
        self.transformer_filter.set("Aucun")
        self.transformer_filter.pack(anchor="w", padx=12, pady=5)

        self.transformer_brightness = self._transformer_add_slider(
            color_frame, "Luminosité", 0.5, 1.8, 1.0
        )
        self.transformer_contrast = self._transformer_add_slider(
            color_frame, "Contraste", 0.5, 1.8, 1.0
        )
        self.transformer_saturation = self._transformer_add_slider(
            color_frame, "Saturation", 0.0, 2.0, 1.0
        )

        # Texte incrusté
        text_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        text_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            text_frame,
            text="6. TEXTE À L'ÉCRAN",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 5))

        self.transformer_text = ctk.CTkEntry(
            text_frame,
            placeholder_text="Ex. : Découvrez les merveilles du Mali",
            height=38,
        )
        self.transformer_text.pack(fill="x", padx=12, pady=(0, 8))

        self.transformer_text_position = ctk.CTkOptionMenu(
            text_frame,
            values=["Bas", "Centre", "Haut"],
            fg_color="#1D5945",
            button_color="#17372D",
        )
        self.transformer_text_position.set("Bas")
        self.transformer_text_position.pack(anchor="w", padx=12, pady=(0, 10))

        # Assistance IA
        ai_frame = ctk.CTkFrame(body, fg_color="#E7EDE7", corner_radius=12)
        ai_frame.pack(fill="x", pady=(0, 10))

        ctk.CTkLabel(
            ai_frame,
            text="7. ASSISTANT IA DE MONTAGE",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 5))

        ctk.CTkLabel(
            ai_frame,
            text="Décris ton objectif. L'IA proposera des réglages et des idées de montage, sans analyser directement les images de la vidéo.",
            text_color="#526359",
            wraplength=850,
            justify="left",
        ).pack(anchor="w", padx=12, pady=(0, 5))

        self.transformer_ai_prompt = ctk.CTkTextbox(
            ai_frame, height=75
        )
        self.transformer_ai_prompt.pack(fill="x", padx=12, pady=5)

        self.transformer_ai_result = ctk.CTkTextbox(
            ai_frame, height=100
        )
        self.transformer_ai_result.pack(fill="x", padx=12, pady=5)

        ctk.CTkButton(
            ai_frame,
            text="✨ Obtenir des suggestions IA",
            command=self._transformer_ai_suggestions,
            fg_color="#8D743B",
            hover_color="#705C30",
        ).pack(anchor="w", padx=12, pady=(5, 12))


        ctk.CTkButton(
            export_frame,
            text="✨ DIFFÉRENCIER AUTOMATIQUEMENT",
            command=self._transformer_auto_differentiate,
            height=46,
            fg_color="#1D5945",
            hover_color="#17372D",
            font=("Arial", 13, "bold"),
        ).pack(fill="x", padx=12, pady=(8, 4))

        # Export
        export_frame = ctk.CTkFrame(body, fg_color="white", corner_radius=12)
        export_frame.pack(fill="x", pady=(0, 15))

        ctk.CTkLabel(
            export_frame,
            text="8. EXPORTER LA NOUVELLE VIDÉO",
            font=("Arial", 14, "bold"),
            text_color="#17372D",
        ).pack(anchor="w", padx=12, pady=(10, 5))

        self.transformer_progress = ctk.CTkProgressBar(
            export_frame, progress_color="#1D5945"
        )
        self.transformer_progress.pack(fill="x", padx=12, pady=8)
        self.transformer_progress.set(0)

        self.transformer_status = ctk.CTkLabel(
            export_frame,
            text="En attente d'une vidéo.",
            text_color="#526359",
        )
        self.transformer_status.pack(anchor="w", padx=12, pady=4)

        self.transformer_export_button = ctk.CTkButton(
            export_frame,
            text="🎥 EXPORTER EN MP4",
            command=self._transformer_export,
            height=46,
            fg_color="#D2A63E",
            hover_color="#B88C2C",
            text_color="#17372D",
            font=("Arial", 14, "bold"),
        )
        self.transformer_export_button.pack(
            fill="x", padx=12, pady=(8, 12)
        )

    def _transformer_add_slider(self, parent, label, minimum, maximum, initial):
        """Ajoute un curseur de réglage et retourne sa variable."""

        row = ctk.CTkFrame(parent, fg_color="transparent")
        row.pack(fill="x", padx=12, pady=4)

        ctk.CTkLabel(
            row, text=label, width=120, anchor="w",
            text_color="#17372D"
        ).pack(side="left")

        slider = ctk.CTkSlider(
            row,
            from_=minimum,
            to=maximum,
            number_of_steps=50,
            width=250,
        )
        slider.set(initial)
        slider.pack(side="left", padx=8)

        value_label = ctk.CTkLabel(
            row, text=f"{initial:.2f}", width=55,
            text_color="#526359"
        )
        value_label.pack(side="left")

        slider.configure(
            command=lambda value: value_label.configure(
                text=f"{float(value):.2f}"
            )
        )
        return slider

    def _transformer_import(self):
        """Charge un fichier vidéo."""

        path = filedialog.askopenfilename(
            title="Choisir une vidéo",
            filetypes=[
                ("Vidéos", "*.mp4 *.mov *.m4v *.avi *.mkv"),
                ("Tous les fichiers", "*.*"),
            ],
        )
        if not path:
            return

        try:
            from moviepy import VideoFileClip

            new_clip = VideoFileClip(path)

            old_clip = getattr(self, "transformer_video", None)
            if old_clip is not None:
                try:
                    old_clip.close()
                except Exception:
                    pass

            self.transformer_video = new_clip
            self.transformer_path = path

            self.transformer_file_label.configure(
                text=os.path.basename(path)
            )
            self.transformer_end.delete(0, tk.END)
            self.transformer_end.insert(0, str(round(new_clip.duration, 2)))

            self.transformer_status.configure(
                text=f"Vidéo chargée — {new_clip.w} × {new_clip.h} — "
                     f"{new_clip.duration:.1f} secondes"
            )

            self.transformer_preview_time.delete(0, tk.END)
            self.transformer_preview_time.insert(0, "0")
            self._transformer_update_preview()

        except Exception as error:
            messagebox.showerror(
                "Import impossible",
                f"Impossible d'ouvrir cette vidéo :\n\n{error}",
                parent=self.transformer_window,
            )

    def _transformer_update_preview(self):
        """Affiche une image de la vidéo dans la fenêtre."""

        clip = getattr(self, "transformer_video", None)
        if clip is None:
            messagebox.showwarning(
                "Aucune vidéo",
                "Importe d'abord une vidéo.",
                parent=self.transformer_window,
            )
            return

        try:
            position = float(self.transformer_preview_time.get().strip())
            position = max(0, min(position, max(0, clip.duration - 0.05)))

            frame = clip.get_frame(position)
            image = Image.fromarray(frame).convert("RGB")
            image.thumbnail((360, 360))

            from PIL import ImageTk

            self.transformer_preview_image = ImageTk.PhotoImage(image)
            self.transformer_preview.configure(
                image=self.transformer_preview_image,
                text="",
            )

        except ValueError:
            messagebox.showerror(
                "Position incorrecte",
                "Saisis une position en secondes valide.",
                parent=self.transformer_window,
            )
        except Exception as error:
            messagebox.showerror(
                "Erreur d'aperçu",
                str(error),
                parent=self.transformer_window,
            )

    def _transformer_get_settings(self):
        """Récupère et vérifie les réglages avant le rendu."""

        clip = self.transformer_video
        if clip is None:
            raise ValueError("Importe une vidéo avant de lancer l'export.")

        try:
            start = float(self.transformer_start.get().strip() or "0")
            end = float(self.transformer_end.get().strip() or str(clip.duration))
        except ValueError:
            raise ValueError("Les temps de début et de fin doivent être numériques.")

        if start < 0 or end > clip.duration or end <= start:
            raise ValueError(
                f"La plage doit être comprise entre 0 et {clip.duration:.2f} secondes, "
                "avec une fin supérieure au début."
            )

        speed = float(self.transformer_speed.get().replace("x", ""))
        target_duration = {
            "Originale": None,
            "30 secondes": 30,
            "60 secondes": 60,
            "90 secondes": 90,
            "3 minutes": 180,
        }[self.transformer_duration.get()]

        return {
            "start": start,
            "end": end,
            "speed": speed,
            "target_duration": target_duration,
            "format": self.transformer_format.get(),
            "filter": self.transformer_filter.get(),
            "brightness": float(self.transformer_brightness.get()),
            "contrast": float(self.transformer_contrast.get()),
            "saturation": float(self.transformer_saturation.get()),
            "text": self.transformer_text.get().strip(),
            "text_position": self.transformer_text_position.get(),
        }

    def _transformer_ai_suggestions(self):
        """Demande des idées de montage à l'API Chat Completions configurée."""

        prompt = self.transformer_ai_prompt.get("1.0", "end").strip()
        if not prompt:
            messagebox.showwarning(
                "Consigne manquante",
                "Décris le résultat que tu souhaites obtenir.",
                parent=self.transformer_window,
            )
            return

        if not self.ai_api_key:
            messagebox.showwarning(
                "IA non configurée",
                "Configure d'abord ta connexion IA dans le module principal.",
                parent=self.transformer_window,
            )
            return

        self.transformer_status.configure(
            text="L'assistant IA prépare ses suggestions..."
        )

        def worker():
            try:
                payload = {
                    "model": self.ai_model,
                    "messages": [
                        {
                            "role": "system",
                            "content": (
                                "Tu es un assistant de montage vidéo. "
                                "Propose des réglages pratiques et des idées "
                                "de montage à partir de la description fournie. "
                                "Tu ne peux pas voir la vidéo et ne dois jamais "
                                "prétendre l'avoir analysée. Ne propose pas "
                                "d'inventer ou de remplacer les images source."
                            ),
                        },
                        {"role": "user", "content": prompt},
                    ],
                    "temperature": 0.7,
                }

                request = urllib.request.Request(
                    self.ai_endpoint,
                    data=json.dumps(payload).encode("utf-8"),
                    headers={
                        "Content-Type": "application/json",
                        "Authorization": f"Bearer {self.ai_api_key}",
                    },
                    method="POST",
                )

                with urllib.request.urlopen(request, timeout=90) as response:
                    data = json.loads(response.read().decode("utf-8"))

                result = data["choices"][0]["message"]["content"]
                self.transformer_window.after(
                    0, lambda: self._transformer_show_ai_result(result)
                )

            except Exception as error:
                self.transformer_window.after(
                    0,
                    lambda err=str(error): messagebox.showerror(
                        "Erreur IA", err, parent=self.transformer_window
                    ),
                )

        threading.Thread(target=worker, daemon=True).start()

    def _transformer_show_ai_result(self, result):
        self.transformer_ai_result.delete("1.0", tk.END)
        self.transformer_ai_result.insert("1.0", result)
        self.transformer_status.configure(
            text="Suggestions IA reçues. Choisis les réglages que tu souhaites appliquer."
        )

    def _transformer_export(self):
        """Prépare les réglages et lance le rendu dans un thread."""

        if getattr(self, "transformer_busy", False):
            return

        try:
            settings = self._transformer_get_settings()
        except Exception as error:
            messagebox.showerror(
                "Réglages incorrects",
                str(error),
                parent=self.transformer_window,
            )
            return

        output = filedialog.asksaveasfilename(
            title="Enregistrer la vidéo transformée",
            defaultextension=".mp4",
            initialfile="explorons_mali_video_transformee.mp4",
            filetypes=[("Vidéo MP4", "*.mp4")],
        )
        if not output:
            return

        if os.path.abspath(output) == os.path.abspath(self.transformer_path):
            messagebox.showerror(
                "Fichier source protégé",
                "Choisis un nouveau nom de fichier. La vidéo source ne sera jamais écrasée.",
                parent=self.transformer_window,
            )
            return

        self.transformer_busy = True
        self.transformer_export_button.configure(state="disabled")
        self.transformer_progress.set(0)
        self.transformer_status.configure(text="Préparation du rendu...")

        source_path = self.transformer_path

        def worker():
            rendered = None
            text_clip = None
            source = None

            try:
                from moviepy import VideoFileClip, CompositeVideoClip, ImageClip
                from PIL import ImageEnhance, ImageOps, ImageDraw, ImageFont

                source = VideoFileClip(source_path)

                start = settings["start"]
                end = settings["end"]

                rendered = source.subclipped(start, end)

                # Vitesse de lecture
                speed = settings["speed"]
                if speed != 1:
                    rendered = rendered.with_speed_scaled(speed)

                # Limite de durée : ne crée jamais de contenu artificiel.
                target = settings["target_duration"]
                if target is not None and rendered.duration > target:
                    rendered = rendered.subclipped(0, target)

                # Format et cadrage
                formats = {
                    "Vertical 9:16": (1080, 1920),
                    "Carré 1:1": (1080, 1080),
                    "Paysage 16:9": (1920, 1080),
                }

                output_size = formats.get(settings["format"])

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

                    rendered = resized.cropped(
                        x1=x1,
                        y1=y1,
                        width=target_w,
                        height=target_h,
                    )

                # Réglages de couleur et filtres.
                brightness = settings["brightness"]
                contrast = settings["contrast"]
                saturation = settings["saturation"]
                filter_name = settings["filter"]

                def adjust_frame(frame):
                    image = Image.fromarray(frame).convert("RGB")

                    if filter_name == "Noir et blanc":
                        image = ImageOps.grayscale(image).convert("RGB")

                    elif filter_name == "Sépia":
                        gray = ImageOps.grayscale(image)
                        image = ImageOps.colorize(
                            gray,
                            black="#382719",
                            white="#E8C99A",
                        ).convert("RGB")

                    elif filter_name == "Chaud":
                        r, g, b = image.split()
                        image = Image.merge(
                            "RGB",
                            (
                                r.point(lambda p: min(255, int(p * 1.08))),
                                g.point(lambda p: min(255, int(p * 1.02))),
                                b.point(lambda p: int(p * 0.92)),
                            ),
                        )

                    elif filter_name == "Froid":
                        r, g, b = image.split()
                        image = Image.merge(
                            "RGB",
                            (
                                r.point(lambda p: int(p * 0.92)),
                                g.point(lambda p: int(p * 1.00)),
                                b.point(lambda p: min(255, int(p * 1.10))),
                            ),
                        )

                    image = ImageEnhance.Brightness(image).enhance(brightness)
                    image = ImageEnhance.Contrast(image).enhance(contrast)
                    image = ImageEnhance.Color(image).enhance(saturation)

                    return np.array(image)

                rendered = rendered.image_transform(adjust_frame)

                # Texte incrusté : rendu avec Pillow, puis superposition vidéo.
                overlay_text = settings["text"]

                if overlay_text:
                    width = int(rendered.w)
                    height = int(rendered.h)

                    overlay = Image.new("RGBA", (width, height), (0, 0, 0, 0))
                    draw = ImageDraw.Draw(overlay)

                    font_size = max(28, int(width * 0.055))
                    try:
                        font = get_font(font_size, bold=True)
                    except Exception:
                        font = ImageFont.load_default()

                    max_text_width = int(width * 0.88)
                    words = overlay_text.split()
                    lines = []
                    current_line = ""

                    for word in words:
                        candidate = f"{current_line} {word}".strip()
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

                    if settings["text_position"] == "Haut":
                        text_y = int(height * 0.10)
                    elif settings["text_position"] == "Centre":
                        text_y = (height - text_height) // 2
                    else:
                        text_y = int(height * 0.78) - text_height // 2

                    text_y = max(padding, min(text_y, height - text_height - padding))

                    for index, line in enumerate(lines):
                        box = draw.textbbox((0, 0), line, font=font)
                        line_width = box[2] - box[0]
                        x = (width - line_width) // 2
                        y = text_y + index * line_height

                        draw.text(
                            (x + 3, y + 3),
                            line,
                            font=font,
                            fill=(0, 0, 0, 180),
                            stroke_width=2,
                            stroke_fill=(0, 0, 0, 180),
                        )
                        draw.text(
                            (x, y),
                            line,
                            font=font,
                            fill=(255, 255, 255, 255),
                            stroke_width=2,
                            stroke_fill=(20, 40, 30, 255),
                        )

                    text_clip = ImageClip(np.array(overlay)).with_duration(
                        rendered.duration
                    )
                    text_clip = text_clip.with_position(("center", "center"))

                    rendered = CompositeVideoClip(
                        [rendered, text_clip],
                        size=(width, height),
                    )

                # Audio conservé par défaut ; codec vidéo H.264.
                rendered.write_videofile(
                    output,
                    codec="libx264",
                    audio_codec="aac",
                    fps=30,
                    preset="medium",
                    threads=4,
                    logger=None,
                )

                self.transformer_window.after(
                    0,
                    lambda: self._transformer_export_finished(output, None),
                )

            except Exception as error:
                error_text = str(error)
                self.transformer_window.after(
                    0,
                    lambda err=error_text: self._transformer_export_finished(None, err),
                )

            finally:
                for item in (text_clip, rendered, source):
                    if item is not None:
                        try:
                            item.close()
                        except Exception:
                            pass

        threading.Thread(target=worker, daemon=True).start()

    def _transformer_export_finished(self, output, error):
        """Met à jour l'interface après le rendu."""

        self.transformer_busy = False
        self.transformer_export_button.configure(state="normal")

        if error:
            self.transformer_progress.set(0)
            self.transformer_status.configure(text="Échec de l'export.")
            messagebox.showerror(
                "Erreur d'export",
                error,
                parent=self.transformer_window,
            )
            return

        self.transformer_progress.set(1)
        self.transformer_status.configure(text="Export terminé !")
        messagebox.showinfo(
            "Vidéo exportée",
            f"La nouvelle vidéo a été enregistrée ici :\n\n{output}",
            parent=self.transformer_window,
        )

    # --------------------------------------------------------
    # ASSISTANCE IA : CRÉATION D'UN SCRIPT À PARTIR D'UN SUJET
    # --------------------------------------------------------

    def configure_ai(self):
        win = ctk.CTkToplevel(self)
        win.title("Connexion au service IA")
        win.geometry("680x430")
        win.minsize(580, 390)
        win.transient(self)
        win.grab_set()
        win.configure(fg_color="#F3F1E9")

        ctk.CTkLabel(
            win, text="CONFIGURER LA CONNEXION IA",
            font=("Arial", 19, "bold"), text_color="#17372D"
        ).pack(anchor="w", padx=18, pady=(18, 8))
        ctk.CTkLabel(
            win,
            text="Compatible avec une API au format OpenAI Chat Completions. "
                 "La clé n'est jamais enregistrée dans le projet vidéo.",
            font=("Arial", 11), text_color="#526359", wraplength=620,
            justify="left"
        ).pack(anchor="w", padx=18, pady=(0, 14))

        fields = ctk.CTkFrame(win, fg_color="#FFFFFF", corner_radius=12)
        fields.pack(fill="both", expand=True, padx=18, pady=(0, 12))

        ctk.CTkLabel(fields, text="Adresse de l'API", text_color="#17372D").pack(
            anchor="w", padx=12, pady=(12, 4)
        )
        endpoint = ctk.CTkEntry(fields, height=36)
        endpoint.pack(fill="x", padx=12)
        endpoint.insert(0, self.ai_endpoint)

        ctk.CTkLabel(fields, text="Nom du modèle", text_color="#17372D").pack(
            anchor="w", padx=12, pady=(10, 4)
        )
        model = ctk.CTkEntry(fields, height=36)
        model.pack(fill="x", padx=12)
        model.insert(0, self.ai_model)

        ctk.CTkLabel(fields, text="Clé API (elle reste en mémoire pour cette session)", text_color="#17372D").pack(
            anchor="w", padx=12, pady=(10, 4)
        )
        api_key = ctk.CTkEntry(fields, height=36, show="•")
        api_key.pack(fill="x", padx=12, pady=(0, 12))
        api_key.insert(0, self.ai_api_key)

        def save_settings():
            new_endpoint = endpoint.get().strip()
            new_model = model.get().strip()
            new_key = api_key.get().strip()
            if not new_endpoint.startswith(("https://", "http://")):
                messagebox.showerror("Adresse invalide", "L'adresse de l'API doit commencer par http:// ou https://.", parent=win)
                return
            if not new_model or not new_key:
                messagebox.showerror("Configuration incomplète", "Indique le modèle et la clé API.", parent=win)
                return
            self.ai_endpoint = new_endpoint
            self.ai_model = new_model
            self.ai_api_key = new_key
            win.destroy()
            self.status.configure(text="Connexion IA configurée pour cette session.")

        footer = ctk.CTkFrame(win, fg_color="transparent")
        footer.pack(fill="x", padx=18, pady=(0, 16))
        ctk.CTkButton(
            footer, text="Annuler", command=win.destroy,
            fg_color="#A34C43", hover_color="#843D36"
        ).pack(side="right", padx=(8, 0))
        ctk.CTkButton(
            footer, text="Enregistrer pour cette session", command=save_settings,
            fg_color="#1D5945", hover_color="#17372D"
        ).pack(side="right")

    def generate_ai_content(self):
        if self.is_generating or self.is_ai_generating:
            return
        if self.preparation_mode.get() != "IA — à partir d'un sujet":
            messagebox.showinfo(
                "Mode manuel sélectionné",
                "Choisis « IA — à partir d'un sujet » pour préparer automatiquement un script."
            )
            return
        topic = self.topic_entry.get().strip()
        if not topic:
            messagebox.showerror("Sujet manquant", "Indique le sujet de ta vidéo.")
            return
        if not self.ai_api_key:
            messagebox.showwarning(
                "Connexion IA non configurée",
                "Clique sur « Configurer la connexion IA » et renseigne ton adresse API, ton modèle et ta clé."
            )
            return

        duration_map = {
            "30 secondes": "30 secondes",
            "60 secondes": "60 secondes",
            "90 secondes": "90 secondes",
            "3 minutes": "3 minutes",
        }
        duration = duration_map.get(self.ai_duration.get(), "60 secondes")
        style = self.ai_style.get()
        pace = self.ai_pace.get()
        self.is_ai_generating = True
        self.ai_button.configure(state="disabled", text="Création du script…")
        self.status.configure(text="L'IA prépare le contenu à partir de ton sujet…")

        def worker():
            try:
                result = self.request_ai_script(topic, duration, style, pace)
                self.events.put(("ai_success", result))
            except Exception as error:
                self.events.put(("ai_error", str(error)))

        threading.Thread(target=worker, daemon=True).start()

    def request_ai_script(self, topic, duration, style, pace):
        system_prompt = (
            "Tu es un scénariste et documentaliste francophone spécialisé dans le Mali. "
            "Tu rédiges un contenu TikTok clair, vivant et respectueux. "
            "N'invente jamais de dates, citations, faits historiques ou chiffres. "
            "Si un fait est incertain, formule-le prudemment ou signale-le dans les notes. "
            "Retourne exclusivement un objet JSON valide, sans markdown."
        )
        user_prompt = f"""
Prépare une vidéo TikTok sur le sujet suivant : {topic}

Contraintes :
- Durée visée : {duration}.
- Style : {style}.
- Rythme : {pace}.
- Public francophone, ton accessible et captivant.
- Prévois 3 propositions d'accroche courtes.
- Rédige une introduction, puis des scènes distinctes et faciles à illustrer.
- Termine par une conclusion avec un appel à commenter et à s'abonner à Explorons le Mali.
- La narration doit être adaptée à la durée choisie, sans dépasser inutilement.
- Pour chaque scène, donne une suggestion d'image réaliste et précise.
- Prépare aussi une description TikTok et 5 à 8 hashtags pertinents.
- Le texte des scènes doit être directement exploitable pour une narration orale.
- N'ajoute pas de musique.

Structure JSON obligatoire :
{{
  "title": "titre court",
  "hooks": ["accroche 1", "accroche 2", "accroche 3"],
  "intro": "texte d'introduction",
  "scenes": [
    {{"text": "texte narratif de la scène", "image_prompt": "description de l'image"}},
    {{"text": "texte narratif de la scène", "image_prompt": "description de l'image"}}
  ],
  "conclusion": "conclusion et appel à l'action",
  "tiktok_description": "description",
  "hashtags": ["#..."],
  "notes": "éventuelles précautions factuelles, sinon chaîne vide"
}}
"""
        payload = {
            "model": self.ai_model,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_prompt},
            ],
            "temperature": 0.7,
            "response_format": {"type": "json_object"},
        }
        request = urllib.request.Request(
            self.ai_endpoint,
            data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
            headers={
                "Authorization": f"Bearer {self.ai_api_key}",
                "Content-Type": "application/json",
            },
            method="POST",
        )
        try:
            with urllib.request.urlopen(request, timeout=120) as response:
                response_data = json.loads(response.read().decode("utf-8"))
        except urllib.error.HTTPError as error:
            detail = error.read().decode("utf-8", errors="replace")[:1200]
            raise RuntimeError(f"Le service IA a répondu HTTP {error.code}.\n{detail}") from error
        except urllib.error.URLError as error:
            raise RuntimeError(f"Connexion au service IA impossible : {error.reason}") from error

        try:
            content = response_data["choices"][0]["message"]["content"]
            data = json.loads(content)
        except (KeyError, IndexError, TypeError, json.JSONDecodeError) as error:
            raise RuntimeError("La réponse du service IA n'est pas au format JSON attendu.") from error

        scenes = data.get("scenes")
        if not isinstance(scenes, list) or not scenes:
            raise RuntimeError("L'IA n'a pas fourni de scènes exploitables.")
        scene_texts = []
        image_ideas = []
        intro = str(data.get("intro", "")).strip()
        if intro:
            scene_texts.append(intro)
        for index, scene in enumerate(scenes, start=1):
            if not isinstance(scene, dict):
                continue
            text = str(scene.get("text", "")).strip()
            if text:
                scene_texts.append(text)
            prompt = str(scene.get("image_prompt", "")).strip()
            if prompt:
                image_ideas.append(f"Scène {index} : {prompt}")
        conclusion = str(data.get("conclusion", "")).strip()
        if conclusion:
            scene_texts.append(conclusion)
        if not scene_texts:
            raise RuntimeError("Le script généré est vide.")

        hooks = data.get("hooks", [])
        hooks_text = "\n".join(
            f"• {str(item).strip()}" for item in hooks[:3]
            if str(item).strip()
        ) if isinstance(hooks, list) else ""
        hashtags = data.get("hashtags", [])
        hashtags_text = " ".join(str(tag).strip() for tag in hashtags if str(tag).strip()) if isinstance(hashtags, list) else ""
        extras = [
            "ACCROCHES PROPOSÉES",
            hooks_text or "Aucune accroche fournie.",
            "",
            "SUGGESTIONS D'IMAGES",
            "\n".join(image_ideas) or "Aucune suggestion fournie.",
            "",
            "DESCRIPTION TIKTOK",
            str(data.get("tiktok_description", "")).strip(),
            "",
            "HASHTAGS",
            hashtags_text,
        ]
        notes = str(data.get("notes", "")).strip()
        if notes:
            extras.extend(["", "NOTES DE VÉRIFICATION", notes])
        return {
            "title": str(data.get("title", topic)).strip() or topic,
            "script": "\n\n".join(scene_texts),
            "extras": "\n".join(extras),
            "scene_count": len(scene_texts),
        }

    def apply_ai_content(self, result):
        self.video_title.delete(0, tk.END)
        self.video_title.insert(0, result["title"])
        self.script_box.delete("1.0", "end")
        self.script_box.insert("1.0", result["script"])
        self.ai_extras.delete("1.0", "end")
        self.ai_extras.insert("1.0", result["extras"])
        self.images.clear()
        self.scene_settings.clear()
        self.refresh_images()
        self.project_path = None
        self.project_label.configure(text="Contenu IA — projet à enregistrer")
        self.status.configure(
            text=f"Script IA prêt : {result['scene_count']} scène(s). Ajoute une image par scène."
        )
        messagebox.showinfo(
            "Contenu IA prêt",
            f"Le titre et le script ont été ajoutés.\n"
            f"{result['scene_count']} scène(s) sont prêtes.\n\n"
            "Ajoute maintenant une image par scène, puis vérifie les faits et le texte avant l'export."
        )

    # --------------------------------------------------------
    # ÉDITEUR MANUEL DES SCÈNES + MODE AUTOMATIQUE
    # --------------------------------------------------------

    def clean_scene_settings(self, value):
        if not isinstance(value, dict):
            return {"style": None, "duration": None}
        style = value.get("style")
        valid_styles = {item["name"] for item in VISUAL_STYLES}
        if style not in valid_styles:
            style = None
        duration = value.get("duration")
        try:
            duration = float(duration) if duration not in (None, "") else None
            if duration is not None and not 1 <= duration <= 300:
                duration = None
        except (TypeError, ValueError):
            duration = None
        return {"style": style, "duration": duration}

    def normalized_scene_settings(self, count):
        result = [self.clean_scene_settings(item) for item in self.scene_settings[:count]]
        result.extend({"style": None, "duration": None} for _ in range(count - len(result)))
        return result

    def open_scene_editor(self):
        if self.is_generating:
            messagebox.showwarning("Génération en cours", "Attends la fin de la génération avant de modifier les scènes.")
            return

        paragraphs = split_script(self.script_box.get("1.0", "end"))
        records = []
        count = max(len(paragraphs), len(self.images))
        settings = self.normalized_scene_settings(count)
        for i in range(count):
            records.append({
                "text": paragraphs[i] if i < len(paragraphs) else "",
                "image": self.images[i] if i < len(self.images) else "",
                **settings[i],
            })

        win = ctk.CTkToplevel(self)
        win.title("Éditeur de montage — Explorons le Mali")
        win.geometry("1000x760")
        win.minsize(820, 650)
        win.transient(self)
        win.grab_set()
        win.configure(fg_color="#F3F1E9")

        ctk.CTkLabel(win, text="ÉDITEUR DE SCÈNES", font=("Arial", 21, "bold"),
                     text_color="#17372D").pack(anchor="w", padx=18, pady=(16, 3))
        ctk.CTkLabel(win, text="Réorganise, modifie, ajoute ou supprime tes scènes. Le mode automatique reste disponible.",
                     font=("Arial", 11), text_color="#526359").pack(anchor="w", padx=18, pady=(0, 12))

        body = ctk.CTkFrame(win, fg_color="transparent")
        body.pack(fill="both", expand=True, padx=16, pady=4)
        left = ctk.CTkFrame(body, fg_color="#FFFFFF", corner_radius=12, width=300)
        left.pack(side="left", fill="y", padx=(0, 12))
        left.pack_propagate(False)
        ctk.CTkLabel(left, text="ORDRE DES SCÈNES", font=("Arial", 13, "bold"),
                     text_color="#17372D").pack(anchor="w", padx=10, pady=(10, 6))
        scene_list = tk.Listbox(left, selectmode=tk.SINGLE, font=("Arial", 11),
                                bg="#FFFFFF", fg="#253B30", selectbackground="#1D5945",
                                relief="flat", highlightthickness=1, highlightbackground="#D7D5C9")
        scene_list.pack(fill="both", expand=True, padx=10, pady=(0, 8))

        list_actions = ctk.CTkFrame(left, fg_color="transparent")
        list_actions.pack(fill="x", padx=8, pady=(0, 10))
        ctk.CTkButton(list_actions, text="＋ Ajouter", command=lambda: add_record(),
                      fg_color="#1D5945", width=90).pack(side="left", padx=2)
        ctk.CTkButton(list_actions, text="Supprimer", command=lambda: delete_record(),
                      fg_color="#A34C43", width=90).pack(side="left", padx=2)
        ctk.CTkButton(list_actions, text="↑", command=lambda: move_record(-1),
                      fg_color="#8D743B", width=38).pack(side="left", padx=2)
        ctk.CTkButton(list_actions, text="↓", command=lambda: move_record(1),
                      fg_color="#8D743B", width=38).pack(side="left", padx=2)

        right = ctk.CTkScrollableFrame(body, fg_color="#FFFFFF", corner_radius=12)
        right.pack(side="left", fill="both", expand=True)
        ctk.CTkLabel(right, text="TEXTE DE LA SCÈNE", font=("Arial", 13, "bold"),
                     text_color="#17372D").pack(anchor="w", padx=12, pady=(12, 6))
        text_editor = ctk.CTkTextbox(right, height=170, fg_color="#FAFAF7",
                                     text_color="#172B23", font=("Arial", 13))
        text_editor.pack(fill="x", padx=12)
        image_name = ctk.CTkLabel(right, text="Aucune image", text_color="#526359",
                                  font=("Arial", 11))
        image_name.pack(anchor="w", padx=12, pady=(12, 4))
        image_button = ctk.CTkButton(right, text="Choisir / remplacer l'image",
                                     command=lambda: choose_image(), fg_color="#1D5945")
        image_button.pack(anchor="w", padx=12, pady=(0, 12))

        ctk.CTkLabel(right, text="STYLE GRAPHIQUE", font=("Arial", 13, "bold"),
                     text_color="#17372D").pack(anchor="w", padx=12, pady=(4, 5))
        style_names = ["Automatique"] + [item["name"] for item in VISUAL_STYLES]
        style_choice = ctk.CTkOptionMenu(right, values=style_names, width=260,
                                         fg_color="#1D5945", button_color="#17372D")
        style_choice.set("Automatique")
        style_choice.pack(anchor="w", padx=12, pady=(0, 12))

        ctk.CTkLabel(right, text="DURÉE MINIMALE DE LA SCÈNE (secondes)",
                     font=("Arial", 13, "bold"), text_color="#17372D").pack(anchor="w", padx=12, pady=(4, 5))
        duration_entry = ctk.CTkEntry(right, width=180, placeholder_text="Auto ou ex. 8")
        duration_entry.pack(anchor="w", padx=12)
        ctk.CTkLabel(right, text="Auto = durée de la narration. En manuel, la scène reste affichée au moins le nombre de secondes indiqué ; la narration ne sera jamais coupée.",
                     font=("Arial", 10), text_color="#6B746D", wraplength=560,
                     justify="left").pack(anchor="w", padx=12, pady=(5, 12))

        current = {"index": None}

        def refresh_list(select_index=0):
            scene_list.delete(0, tk.END)
            for i, record in enumerate(records):
                name = Path(record["image"]).name if record["image"] else "Image à choisir"
                preview = (record["text"].replace("\n", " ")[:34] or "Texte à saisir")
                scene_list.insert(tk.END, f"{i + 1:02d}. {preview} — {name}")
            if records:
                select_index = max(0, min(select_index, len(records) - 1))
                scene_list.selection_set(select_index)
                scene_list.activate(select_index)
                load_record(select_index)
            else:
                current["index"] = None
                text_editor.delete("1.0", "end")
                image_name.configure(text="Aucune image")
                style_choice.set("Automatique")
                duration_entry.delete(0, "end")

        def save_current():
            index = current["index"]
            if index is None or not 0 <= index < len(records):
                return
            records[index]["text"] = text_editor.get("1.0", "end-1c").strip()
            chosen_style = style_choice.get()
            records[index]["style"] = None if chosen_style == "Automatique" else chosen_style
            raw_duration = duration_entry.get().strip().lower().replace(",", ".")
            if raw_duration in ("", "auto", "automatique"):
                records[index]["duration"] = None
            else:
                try:
                    value = float(raw_duration)
                    if not 1 <= value <= 300:
                        raise ValueError
                    records[index]["duration"] = value
                except ValueError:
                    messagebox.showerror("Durée invalide", "Indique Auto ou une durée entre 1 et 300 secondes.", parent=win)
                    return False
            return True

        def load_record(index):
            if current["index"] is not None and not save_current():
                return
            current["index"] = index
            record = records[index]
            text_editor.delete("1.0", "end")
            text_editor.insert("1.0", record["text"])
            image_name.configure(text=Path(record["image"]).name if record["image"] else "Aucune image sélectionnée")
            style_choice.set(record["style"] or "Automatique")
            duration_entry.delete(0, "end")
            if record["duration"] is not None:
                duration_entry.insert(0, str(record["duration"]))

        def selected_index():
            selected = scene_list.curselection()
            return selected[0] if selected else None

        def choose_image():
            index = current["index"]
            if index is None:
                return
            path = filedialog.askopenfilename(parent=win, title="Choisir l'image de cette scène",
                filetypes=[("Images", "*.jpg *.jpeg *.png *.webp *.bmp *.tif *.tiff")])
            if path:
                records[index]["image"] = path
                image_name.configure(text=Path(path).name)
                refresh_list(index)

        def add_record():
            if current["index"] is not None and not save_current():
                return
            records.append({"text": "", "image": "", "style": None, "duration": None})
            refresh_list(len(records) - 1)

        def delete_record():
            index = selected_index()
            if index is None:
                return
            if not messagebox.askyesno("Supprimer la scène", f"Supprimer la scène {index + 1} ?", parent=win):
                return
            if current["index"] is not None and not save_current():
                return
            del records[index]
            refresh_list(min(index, len(records) - 1))

        def move_record(direction):
            index = selected_index()
            if index is None or not 0 <= index + direction < len(records):
                return
            if current["index"] is not None and not save_current():
                return
            target = index + direction
            records[index], records[target] = records[target], records[index]
            refresh_list(target)

        def on_select(_event=None):
            index = selected_index()
            if index is not None and index != current["index"]:
                load_record(index)

        def commit_and_close():
            if current["index"] is not None and not save_current():
                return
            if not records:
                if not messagebox.askyesno("Aucune scène", "Enregistrer un projet sans scène ?", parent=win):
                    return
            empty_text = [i + 1 for i, item in enumerate(records) if not item["text"].strip()]
            empty_image = [i + 1 for i, item in enumerate(records) if not item["image"] or not os.path.isfile(item["image"])]
            if empty_text or empty_image:
                details = []
                if empty_text:
                    details.append("Texte manquant : " + ", ".join(map(str, empty_text)))
                if empty_image:
                    details.append("Image manquante : " + ", ".join(map(str, empty_image)))
                if not messagebox.askyesno("Scènes incomplètes", "Certaines scènes sont incomplètes :\n" + "\n".join(details) + "\n\nEnregistrer quand même ?", parent=win):
                    return
            self.images = [item["image"] for item in records]
            self.scene_settings = [{"style": item["style"], "duration": item["duration"]} for item in records]
            self.script_box.delete("1.0", "end")
            self.script_box.insert("1.0", "\n\n".join(item["text"] for item in records))
            self.project_path = None
            self.project_label.configure(text="Projet modifié — à enregistrer")
            self.refresh_images()
            self.status.configure(text=f"Éditeur fermé : {len(records)} scène(s) mise(s) à jour.")
            win.destroy()

        scene_list.bind("<<ListboxSelect>>", on_select)
        footer = ctk.CTkFrame(win, fg_color="transparent")
        footer.pack(fill="x", padx=18, pady=14)
        ctk.CTkButton(footer, text="Annuler", command=win.destroy,
                      fg_color="#A34C43", hover_color="#843D36").pack(side="right", padx=(8, 0))
        ctk.CTkButton(footer, text="✓ Enregistrer les scènes", command=commit_and_close,
                      fg_color="#1D5945", hover_color="#17372D").pack(side="right")
        refresh_list(0)

    def begin_scene_drag(self, event):
        self.drag_start_index = self.image_list.nearest(event.y)

    def finish_scene_drag(self, event):
        if self.drag_start_index is None:
            return
        old = self.drag_start_index
        self.drag_start_index = None
        new = self.image_list.nearest(event.y)
        if old == new or not (0 <= old < len(self.images) and 0 <= new < len(self.images)):
            return
        paragraphs = split_script(self.script_box.get("1.0", "end"))
        if len(paragraphs) == len(self.images):
            paragraphs[old], paragraphs[new] = paragraphs[new], paragraphs[old]
            self.script_box.delete("1.0", "end")
            self.script_box.insert("1.0", "\n\n".join(paragraphs))
        while len(self.scene_settings) < len(self.images):
            self.scene_settings.append({"style": None, "duration": None})
        self.images[old], self.images[new] = self.images[new], self.images[old]
        self.scene_settings[old], self.scene_settings[new] = self.scene_settings[new], self.scene_settings[old]
        self.refresh_images([new])

    # --------------------------------------------------------
    # PRÉVISUALISATION DES SCÈNES
    # --------------------------------------------------------

    def preview_scenes(self):
        if self.is_generating:
            messagebox.showwarning(
                "Génération en cours",
                "Attends la fin de la génération avant d'ouvrir l'aperçu."
            )
            return

        script = split_script(self.script_box.get("1.0", "end"))
        if not script:
            messagebox.showinfo("Script manquant", "Ajoute d'abord ton texte, avec une ligne vide entre chaque scène.")
            return
        if not self.images:
            messagebox.showinfo("Images manquantes", "Ajoute au moins une image pour prévisualiser les scènes.")
            return
        if len(script) != len(self.images):
            messagebox.showwarning(
                "Scènes et images différentes",
                f"Ton script contient {len(script)} scène(s), mais tu as {len(self.images)} image(s).\n\n"
                "Pour avoir un aperçu fidèle, ajoute ou retire des images afin d'obtenir une image par scène."
            )
            return

        missing = [path for path in self.images if not os.path.isfile(path)]
        if missing:
            messagebox.showerror(
                "Image introuvable",
                "Une ou plusieurs images ont été déplacées ou supprimées. Réajoute-les avant l'aperçu."
            )
            return

        paragraphs = script
        image_paths = self.images.copy()
        title = self.video_title.get().strip() or APP_NAME
        preview_styles = []
        for index in range(len(paragraphs)):
            settings = self.scene_settings[index] if index < len(self.scene_settings) else {}
            requested = None if self.automatic_mode.get() else settings.get("style")
            preview_styles.append(next(
                (item for item in VISUAL_STYLES if item["name"] == requested),
                random.choice(VISUAL_STYLES)
            ))

        window = ctk.CTkToplevel(self)
        window.title("Aperçu des scènes — Explorons le Mali")
        window.geometry("760x850")
        window.minsize(620, 700)
        window.transient(self)
        window.grab_set()

        shell = ctk.CTkFrame(window, fg_color="#F3F1E9", corner_radius=0)
        shell.pack(fill="both", expand=True, padx=14, pady=14)

        ctk.CTkLabel(
            shell, text="APERÇU AVANT GÉNÉRATION",
            font=("Arial", 20, "bold"), text_color="#17372D"
        ).pack(anchor="w", padx=14, pady=(12, 4))
        ctk.CTkLabel(
            shell,
            text="Vérifie le cadrage, le titre et le rendu des sous-titres. L'aperçu est une image fixe.",
            font=("Arial", 11), text_color="#526359", wraplength=680, justify="left"
        ).pack(anchor="w", padx=14, pady=(0, 12))

        controls = ctk.CTkFrame(shell, fg_color="transparent")
        controls.pack(fill="x", padx=14, pady=(0, 10))
        ctk.CTkLabel(controls, text="Scène :", text_color="#17372D").pack(side="left")
        scene_values = [f"Scène {i + 1}" for i in range(len(paragraphs))]
        scene_choice = ctk.CTkOptionMenu(
            controls, values=scene_values, width=150,
            fg_color="#1D5945", button_color="#17372D"
        )
        scene_choice.set(scene_values[0])
        scene_choice.pack(side="left", padx=(8, 18))

        ctk.CTkLabel(controls, text="Sous-titre :", text_color="#17372D").pack(side="left")
        caption_choice = ctk.CTkOptionMenu(
            controls, values=["Groupe 1"], width=130,
            fg_color="#8D743B", button_color="#705C30"
        )
        caption_choice.pack(side="left", padx=8)

        preview_area = ctk.CTkFrame(shell, fg_color="#17372D", corner_radius=16)
        preview_area.pack(fill="both", expand=True, padx=14, pady=(0, 10))
        image_label = ctk.CTkLabel(preview_area, text="Préparation de l'aperçu…")
        image_label.pack(expand=True, padx=12, pady=12)

        info_label = ctk.CTkLabel(
            shell, text="", font=("Arial", 11), text_color="#526359"
        )
        info_label.pack(anchor="w", padx=14, pady=(0, 8))

        # Références conservées par la fenêtre pour éviter la libération de l'image.
        window.preview_ctk_image = None

        def selected_scene_index():
            try:
                return scene_values.index(scene_choice.get())
            except ValueError:
                return 0

        def update_caption_options(*_):
            scene_index = selected_scene_index()
            sentences = split_sentences(paragraphs[scene_index])
            chunks = []
            for sentence in sentences:
                chunks.extend(caption_chunks(sentence, words_per_chunk=3))
            if not chunks:
                chunks = [paragraphs[scene_index]]
            labels = [f"Groupe {i + 1}" for i in range(len(chunks))]
            caption_choice.configure(values=labels)
            caption_choice.set(labels[0])
            render_preview()

        def render_preview(*_):
            scene_index = selected_scene_index()
            sentences = split_sentences(paragraphs[scene_index])
            chunks = []
            for sentence in sentences:
                chunks.extend(caption_chunks(sentence, words_per_chunk=3))
            if not chunks:
                chunks = [paragraphs[scene_index]]

            try:
                chunk_index = int(caption_choice.get().split()[-1]) - 1
            except (ValueError, IndexError):
                chunk_index = 0
            chunk_index = max(0, min(chunk_index, len(chunks) - 1))

            opening_title = title if scene_index == 0 and chunk_index == 0 else None
            try:
                frame = make_scene_image(
                    image_paths[scene_index], chunks[chunk_index],
                    opening_title, style=preview_styles[scene_index]
                )
                pil_image = Image.fromarray(frame).resize((360, 640), Image.Resampling.LANCZOS)
                window.preview_ctk_image = ctk.CTkImage(
                    light_image=pil_image, dark_image=pil_image, size=(360, 640)
                )
                image_label.configure(image=window.preview_ctk_image, text="")
                style_name = preview_styles[scene_index]["name"]
                settings = self.scene_settings[scene_index] if scene_index < len(self.scene_settings) else {}
                duration_text = "Auto" if self.automatic_mode.get() or not settings.get("duration") else f"min. {settings['duration']:g} s"
                info_label.configure(
                    text=f"{scene_values[scene_index]} sur {len(paragraphs)}  •  {Path(image_paths[scene_index]).name}  •  Style : {style_name}  •  Durée : {duration_text}  •  {chunk_index + 1}/{len(chunks)}"
                )
            except Exception as error:
                image_label.configure(image=None, text=f"Impossible de créer l'aperçu :\n{error}")
                info_label.configure(text="Vérifie que le fichier image est lisible.")

        scene_choice.configure(command=update_caption_options)
        caption_choice.configure(command=render_preview)
        update_caption_options()

        ctk.CTkButton(
            shell, text="Fermer l'aperçu", command=window.destroy,
            fg_color="#A34C43", hover_color="#843D36", height=40
        ).pack(anchor="e", padx=14, pady=(0, 10))

    # --------------------------------------------------------
    # SAUVEGARDE ET OUVERTURE DES PROJETS
    # --------------------------------------------------------

    def save_project(self):
        if self.is_generating:
            messagebox.showwarning(
                "Génération en cours",
                "Attends la fin de la génération avant d'enregistrer le projet."
            )
            return

        initial_name = Path(self.project_path).name if self.project_path else "mon_projet_explorons_mali.json"
        destination = filedialog.asksaveasfilename(
            title="Enregistrer le projet",
            defaultextension=".json",
            initialfile=initial_name,
            filetypes=[("Projet Explorons le Mali", "*.json")],
        )
        if not destination:
            return

        data = {
            "app": "Explorons le Mali Studio",
            "version": 3,
            "title": self.video_title.get().strip(),
            "script": self.script_box.get("1.0", "end-1c"),
            "images": [os.path.abspath(path) for path in self.images],
            "voice": self.voice_choice.get(),
            "automatic_mode": bool(self.automatic_mode.get()),
            "scene_settings": self.normalized_scene_settings(len(self.images)),
            "topic": self.topic_entry.get().strip(),
            "preparation_mode": self.preparation_mode.get(),
            "ai_duration": self.ai_duration.get(),
            "ai_style": self.ai_style.get(),
            "ai_pace": self.ai_pace.get(),
            "ai_extras": self.ai_extras.get("1.0", "end-1c"),
        }

        try:
            with open(destination, "w", encoding="utf-8") as project_file:
                json.dump(data, project_file, ensure_ascii=False, indent=2)
            self.project_path = destination
            self.project_label.configure(text=Path(destination).name)
            self.status.configure(text="Projet enregistré.")
            messagebox.showinfo("Projet enregistré", f"Ton projet a été sauvegardé :\n\n{destination}")
        except OSError as error:
            messagebox.showerror("Enregistrement impossible", str(error))

    def load_project(self):
        if self.is_generating:
            messagebox.showwarning(
                "Génération en cours",
                "Attends la fin de la génération avant d'ouvrir un autre projet."
            )
            return

        source = filedialog.askopenfilename(
            title="Ouvrir un projet",
            filetypes=[("Projet Explorons le Mali", "*.json"), ("Tous les fichiers", "*.*")],
        )
        if not source:
            return

        try:
            with open(source, "r", encoding="utf-8") as project_file:
                data = json.load(project_file)

            if not isinstance(data, dict) or data.get("app") != "Explorons le Mali Studio":
                raise ValueError("Ce fichier ne semble pas être un projet Explorons le Mali Studio.")
            if data.get("version") not in (1, 2, 3):
                raise ValueError("La version de ce projet n'est pas prise en charge par cette application.")

            title = data.get("title", "")
            script = data.get("script", "")
            images = data.get("images", [])
            voice = data.get("voice", list(VOICE_OPTIONS.keys())[0])
            saved_settings = data.get("scene_settings", []) if data.get("version") >= 2 else []
            automatic_mode = data.get("automatic_mode", True)
            if not isinstance(saved_settings, list) or not isinstance(automatic_mode, bool):
                raise ValueError("Les réglages de scènes du projet sont invalides.")
            if not isinstance(title, str) or not isinstance(script, str) or not isinstance(images, list):
                raise ValueError("Le contenu du projet est invalide.")
            if not all(isinstance(path, str) for path in images):
                raise ValueError("La liste des images dans ce projet est invalide.")

            original_images = list(images)
            original_paragraphs = split_script(script)
            missing_indices = [i for i, path in enumerate(original_images) if not os.path.isfile(path)]
            if missing_indices:
                message = (
                    f"{len(missing_indices)} image(s) du projet sont introuvables.\n\n"
                    "Veux-tu quand même ouvrir le projet ? Les images manquantes devront être ajoutées à nouveau."
                )
                if not messagebox.askyesno("Images introuvables", message):
                    return
                keep_indices = [i for i in range(len(original_images)) if i not in missing_indices]
                images = [original_images[i] for i in keep_indices]
                if len(original_paragraphs) == len(original_images):
                    script = "\n\n".join(original_paragraphs[i] for i in keep_indices)
                if saved_settings and len(saved_settings) == len(original_images):
                    saved_settings = [saved_settings[i] for i in keep_indices]

            self.video_title.delete(0, tk.END)
            self.video_title.insert(0, title)
            self.topic_entry.delete(0, tk.END)
            self.topic_entry.insert(0, data.get("topic", "") if isinstance(data.get("topic", ""), str) else "")
            self.ai_extras.delete("1.0", tk.END)
            self.ai_extras.insert("1.0", data.get("ai_extras", "") if isinstance(data.get("ai_extras", ""), str) else "")
            prep_mode = data.get("preparation_mode", "Manuel")
            self.preparation_mode.set(
                prep_mode if prep_mode in ("Manuel", "IA — à partir d'un sujet") else "Manuel"
            )
            if data.get("ai_duration") in ("30 secondes", "60 secondes", "90 secondes", "3 minutes"):
                self.ai_duration.set(data["ai_duration"])
            if data.get("ai_style") in ("Documentaire", "Historique", "Éducatif", "Narratif"):
                self.ai_style.set(data["ai_style"])
            if data.get("ai_pace") in ("Dynamique", "Calme et posé"):
                self.ai_pace.set(data["ai_pace"])
            self.script_box.delete("1.0", tk.END)
            self.script_box.insert("1.0", script)
            self.images = images
            self.scene_settings = [
                self.clean_scene_settings(item) for item in saved_settings[:len(images)]
            ]
            self.scene_settings.extend({"style": None, "duration": None}
                                       for _ in range(len(images) - len(self.scene_settings)))
            self.automatic_mode.set(automatic_mode)
            self.refresh_images()
            self.voice_choice.set(voice if voice in VOICE_OPTIONS else list(VOICE_OPTIONS.keys())[0])
            self.project_path = source
            self.project_label.configure(text=Path(source).name)
            self.progress.set(0)
            self.status.configure(text="Projet chargé. Tu peux continuer sa préparation.")
            messagebox.showinfo("Projet ouvert", "Ton projet a été chargé avec succès.")

        except (OSError, json.JSONDecodeError, ValueError) as error:
            messagebox.showerror("Ouverture impossible", str(error))

    # --------------------------------------------------------
    # GESTION DES IMAGES
    # --------------------------------------------------------

    def refresh_images(self, selected_indices=None):
        self.image_list.delete(0, tk.END)
        for index, image in enumerate(self.images, start=1):
            self.image_list.insert(tk.END, f"{index:02d}   {Path(image).name}")
        for index in selected_indices or []:
            if 0 <= index < len(self.images):
                self.image_list.selection_set(index)
        count = len(self.images)
        self.image_count.configure(text=f"{count} image(s) sélectionnée(s) au total")

    def add_images(self):
        selected = filedialog.askopenfilenames(
            title="Choisir les images de ta vidéo",
            filetypes=[("Images", "*.jpg *.jpeg *.png *.webp *.bmp *.tif *.tiff")],
        )
        if selected:
            existing = set(self.images)
            additions = [path for path in selected if path not in existing]
            self.images.extend(additions)
            self.scene_settings.extend({"style": None, "duration": None} for _ in additions)
            self.refresh_images()

    def selected_image_indices(self):
        return list(self.image_list.curselection())

    def remove_selected_images(self):
        indices = self.selected_image_indices()
        if not indices:
            messagebox.showinfo("Sélection", "Sélectionne une ou plusieurs images dans la liste.")
            return
        paragraphs = split_script(self.script_box.get("1.0", "end"))
        scripts_aligned = len(paragraphs) == len(self.images)
        for index in reversed(indices):
            del self.images[index]
            if index < len(self.scene_settings):
                del self.scene_settings[index]
            if scripts_aligned:
                del paragraphs[index]
        if scripts_aligned:
            self.script_box.delete("1.0", "end")
            self.script_box.insert("1.0", "\n\n".join(paragraphs))
        self.refresh_images()

    def remove_all_images(self):
        if not self.images:
            return
        if messagebox.askyesno("Retirer toutes les images", "Retirer toutes les images du projet ?"):
            self.images.clear()
            self.scene_settings.clear()
            self.refresh_images()

    def move_image(self, direction):
        indices = self.selected_image_indices()
        if len(indices) != 1:
            messagebox.showinfo("Sélection", "Sélectionne une seule image pour la déplacer.")
            return
        index = indices[0]
        new_index = index + direction
        if not 0 <= new_index < len(self.images):
            return
        self.images[index], self.images[new_index] = self.images[new_index], self.images[index]
        while len(self.scene_settings) < len(self.images):
            self.scene_settings.append({"style": None, "duration": None})
        self.scene_settings[index], self.scene_settings[new_index] = self.scene_settings[new_index], self.scene_settings[index]
        paragraphs = split_script(self.script_box.get("1.0", "end"))
        if len(paragraphs) == len(self.images):
            paragraphs[index], paragraphs[new_index] = paragraphs[new_index], paragraphs[index]
            self.script_box.delete("1.0", "end")
            self.script_box.insert("1.0", "\n\n".join(paragraphs))
        self.refresh_images([new_index])

    # --------------------------------------------------------
    # RÉINITIALISATION DU PROJET
    # --------------------------------------------------------

    def reset_project(self):
        if self.is_generating:
            messagebox.showwarning("Génération en cours", "Attends la fin de la génération avant de réinitialiser.")
            return
        if not messagebox.askyesno(
            "Nouvelle vidéo",
            "Effacer le titre, le script et toutes les images pour commencer une nouvelle vidéo ?"
        ):
            return

        self.video_title.delete(0, tk.END)
        self.script_box.delete("1.0", tk.END)
        self.topic_entry.delete(0, tk.END)
        self.ai_extras.delete("1.0", tk.END)
        self.preparation_mode.set("Manuel")
        self.images.clear()
        self.scene_settings.clear()
        self.automatic_mode.set(True)
        self.refresh_images()
        self.voice_choice.set("Henri – voix masculine française")
        self.project_path = None
        self.project_label.configure(text="Projet non enregistré")
        self.progress.set(0)
        self.status.configure(text="Projet réinitialisé. Tu peux préparer une nouvelle vidéo.")
        self.image_list.selection_clear(0, tk.END)

    # --------------------------------------------------------
    # GÉNÉRATION
    # --------------------------------------------------------

    def start_generation(self):
        if self.is_generating:
            return

        script = split_script(self.script_box.get("1.0", "end"))
        if not script:
            messagebox.showerror("Script manquant", "Colle d'abord le texte de ta vidéo.")
            return
        if not self.images:
            messagebox.showerror("Images manquantes", "Ajoute les images de ta vidéo.")
            return
        if len(script) != len(self.images):
            messagebox.showerror(
                "Nombre de scènes incorrect",
                f"Ton script contient {len(script)} scènes mais tu as ajouté {len(self.images)} images.\n\n"
                "Il faut une image par paragraphe.",
            )
            return

        # Vérifie que les images sont encore accessibles avant de lancer le traitement.
        missing = [path for path in self.images if not os.path.isfile(path)]
        if missing:
            messagebox.showerror("Image introuvable", "Un ou plusieurs fichiers image ont été déplacés ou supprimés.")
            return

        output = filedialog.asksaveasfilename(
            title="Enregistrer la vidéo",
            defaultextension=".mp4",
            initialfile="video_explorons_mali.mp4",
            filetypes=[("Vidéo MP4", "*.mp4")],
        )
        if not output:
            return

        voice = VOICE_OPTIONS[self.voice_choice.get()]
        video_title = self.video_title.get().strip() or APP_NAME
        images_snapshot = self.images.copy()
        settings_snapshot = self.normalized_scene_settings(len(images_snapshot))
        automatic_snapshot = bool(self.automatic_mode.get())
        self.is_generating = True
        self.generate_button.configure(state="disabled", text="GÉNÉRATION EN COURS…")
        self.reset_button.configure(state="disabled")
        self.progress.set(0)
        self.status.configure(text="Préparation de la vidéo…")

        def worker():
            try:
                def update_status(text, percent):
                    self.events.put(("progress", text, percent))

                build_video(
                    script, images_snapshot, output, voice, update_status,
                    video_title, settings_snapshot, automatic_snapshot
                )
                self.events.put(("success", output))
            except Exception as error:
                self.events.put(("error", str(error)))

        threading.Thread(target=worker, daemon=True).start()

    def check_events(self):
        try:
            while True:
                event = self.events.get_nowait()
                if event[0] == "progress":
                    _, text, percent = event
                    self.status.configure(text=text)
                    self.progress.set(percent / 100)

                elif event[0] == "success":
                    _, output = event
                    self.is_generating = False
                    self.generate_button.configure(state="normal", text="▶  GÉNÉRER MA VIDÉO")
                    self.reset_button.configure(state="normal")
                    self.progress.set(1)
                    self.status.configure(text="Ta vidéo est prête !")
                    messagebox.showinfo("Vidéo terminée", f"Ta vidéo a été créée avec succès :\n\n{output}")

                elif event[0] == "error":
                    _, error = event
                    self.is_generating = False
                    self.generate_button.configure(state="normal", text="▶  GÉNÉRER MA VIDÉO")
                    self.reset_button.configure(state="normal")
                    self.status.configure(text="Une erreur est survenue.")
                    messagebox.showerror("Erreur de génération", error)

                elif event[0] == "ai_success":
                    _, result = event
                    self.is_ai_generating = False
                    self.ai_button.configure(state="normal", text="Générer le contenu à partir du sujet")
                    self.apply_ai_content(result)

                elif event[0] == "ai_error":
                    _, error = event
                    self.is_ai_generating = False
                    self.ai_button.configure(state="normal", text="Générer le contenu à partir du sujet")
                    self.status.configure(text="La génération IA a échoué.")
                    messagebox.showerror("Erreur de génération IA", error)
        except queue.Empty:
            pass
        self.after(150, self.check_events)


if __name__ == "__main__":
    app = MaliStudio()
    app.mainloop()








