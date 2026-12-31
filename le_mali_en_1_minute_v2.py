"""LE MALI EN 1 MINUTE — Studio V2



Version de démarrage : génération de narration Edge TTS, recherche automatique

 d'illustrations sur Wikimedia Commons, sous-titres intégrés et export vertical.

Les images sont mises en cache et doivent être vérifiées avant publication.

"""



from __future__ import annotations



import asyncio

import os

import queue

import re

import threading

import tempfile

import textwrap

import unicodedata

from pathlib import Path

from typing import Callable



import customtkinter as ctk

from tkinter import filedialog, messagebox

import edge_tts

import numpy as np

import requests

from PIL import Image, ImageDraw, ImageFont, ImageOps

from moviepy import ImageClip, AudioFileClip, concatenate_videoclips



# ----------------------------- Configuration -----------------------------

APP_NAME = "LE MALI EN 1 MINUTE"

INTRO = "Bienvenue dans Le Mali en une minute !"

WIDTH, HEIGHT, FPS = 1080, 1920, 30

ROOT = Path.home() / "Developer" / "tech_support" / "LE_MALI_EN_1_MINUTE"

CACHE_DIR = ROOT / "images_cache"

OUTPUT_DIR = ROOT / "videos"

CACHE_DIR.mkdir(parents=True, exist_ok=True)

OUTPUT_DIR.mkdir(parents=True, exist_ok=True)



GREEN = (10, 35, 25)

GOLD = (230, 190, 85)

WHITE = (255, 255, 255)



VOICE_OPTIONS = {

    "Vivienne — voix féminine française": "fr-FR-VivienneNeural",

    "Eloïse — voix féminine française": "fr-FR-EloiseNeural",

    "Remy — voix masculine française": "fr-FR-RemyMultilingualNeural",

}



COMMONS_API = "https://commons.wikimedia.org/w/api.php"

HEADERS = {"User-Agent": "LeMaliEn1MinuteStudio/2.0 (personal video production)"}



# ------------------------------- Texte ------------------------------------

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



# ---------------------------- Voix et visuels -----------------------------

async def create_voice(text: str, output_path: Path, voice: str) -> None:

    tts = edge_tts.Communicate(text=text, voice=voice, rate="+0%", volume="+0%")

    await tts.save(str(output_path))





def get_font(size: int, bold: bool = False):

    candidates = []

    if os.name == "nt":

        candidates += [r"C:\Window&#x73;**\F**ont&#x73;**\a**rialbd.ttf" if bold else r"C:\Window&#x73;**\F**ont&#x73;**\a**rial.ttf"]

    candidates += [

        "/System/Library/Fonts/Supplemental/Arial Bold.ttf" if bold else "/System/Library/Fonts/Supplemental/Arial.ttf",

        "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf" if bold else "/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf",

    ]

    for candidate in candidates:

        if Path(candidate).exists():

            try:

                return ImageFont.truetype(candidate, size)

            except OSError:

                pass

    return ImageFont.load_default()





def wrap_text(draw: ImageDraw.ImageDraw, text: str, font, max_width: int) -> list[str]:

    words = text.split()

    lines, current = [], ""

    for word in words:

        trial = f"{current} {word}".strip()

        if draw.textbbox((0, 0), trial, font=font)[2] <= max_width:

            current = trial

        else:

            if current:

                lines.append(current)

            current = word

    if current:

        lines.append(current)

    return lines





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



# ------------------------------- Montage ----------------------------------

def build_video(scenes: list[str], image_paths: list[Path | None], output: Path,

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



# -------------------------------- Interface -------------------------------

class MaliStudio(ctk.CTk):

    def __init__(self):

        super().__init__()

        self.title("Le Mali en 1 Minute — Studio V2")

        self.geometry("1080x900")

        self.minsize(900, 760)

        self.configure(fg_color="#F3F1E9")

        self.events: queue.Queue = queue.Queue()

        self.scenes: list[str] = []

        self.image_paths: list[Path | None] = []

        self.image_credits: list[str] = []

        self.busy = False

        self._build_ui()

        self.after(150, self._poll_events)



    def _build_ui(self):

        header = ctk.CTkFrame(self, fg_color="#17372D", corner_radius=18)

        header.pack(fill="x", padx=20, pady=(18, 10))

        ctk.CTkLabel(header, text="🇲🇱  LE MALI EN 1 MINUTE", font=("Arial", 27, "bold"), text_color="#F1C76A").pack(anchor="w", padx=22, pady=(16, 2))

        ctk.CTkLabel(header, text="STUDIO AUTOMATIQUE • VERSION 2.0", font=("Arial", 12), text_color="#E3E8DF").pack(anchor="w", padx=23, pady=(0, 15))



        body = ctk.CTkFrame(self, fg_color="transparent")

        body.pack(fill="both", expand=True, padx=20, pady=4)

        ctk.CTkLabel(body, text="1 — TON ACTUALITÉ", font=("Arial", 16, "bold"), text_color="#17372D").pack(anchor="w", pady=(4, 6))

        self.article = ctk.CTkTextbox(body, height=220, fg_color="white", text_color="#172B23", font=("Arial", 14), corner_radius=12)

        self.article.pack(fill="x")

        self.article.insert("1.0", INTRO + "\n\nColle ton actualité ici. L'application découpera le texte en scènes automatiquement.")



        row = ctk.CTkFrame(body, fg_color="transparent")

        row.pack(fill="x", pady=10)

        ctk.CTkButton(row, text="① Préparer les scènes et rechercher les images", command=self.prepare_project, fg_color="#1D5945", hover_color="#164333").pack(side="left", padx=(0, 8))

        ctk.CTkButton(row, text="Vider", command=lambda: self.article.delete("1.0", "end"), fg_color="#8D743B", hover_color="#725D30", width=90).pack(side="left")



        ctk.CTkLabel(body, text="2 — APERÇU DES SCÈNES ET DES IMAGES", font=("Arial", 16, "bold"), text_color="#17372D").pack(anchor="w", pady=(6, 6))

        self.preview = ctk.CTkTextbox(body, height=190, fg_color="white", text_color="#253B30", font=("Arial", 12), corner_radius=12)

        self.preview.pack(fill="both", expand=True)

        self.preview.insert("1.0", "Les scènes et les crédits des images apparaîtront ici après préparation.\nVérifie toujours la pertinence des images avant publication.")



        controls = ctk.CTkFrame(body, fg_color="transparent")

        controls.pack(fill="x", pady=(10, 4))

        ctk.CTkLabel(controls, text="Voix :", text_color="#17372D").pack(side="left", padx=(0, 6))

        self.voice = ctk.CTkOptionMenu(controls, values=list(VOICE_OPTIONS.keys()), fg_color="#1D5945", button_color="#17372D", width=260)

        self.voice.set("Vivienne — voix féminine française")

        self.voice.pack(side="left")

        ctk.CTkLabel(controls, text="Titre :", text_color="#17372D").pack(side="left", padx=(16, 6))

        self.title_entry = ctk.CTkEntry(controls, placeholder_text="Titre affiché au début", width=330, fg_color="white", text_color="#17372D")

        self.title_entry.pack(side="left", fill="x", expand=True)



        self.generate_btn = ctk.CTkButton(body, text="② GÉNÉRER LA VIDÉO MP4", command=self.start_render, height=48, font=("Arial", 16, "bold"), fg_color="#D2A63E", hover_color="#B88C2C", text_color="#17372D")

        self.generate_btn.pack(fill="x", pady=(10, 6))

        self.progress = ctk.CTkProgressBar(body, progress_color="#1D5945")

        self.progress.pack(fill="x")

        self.progress.set(0)

        self.status = ctk.CTkLabel(body, text="Prêt. Colle une actualité pour commencer.", text_color="#526359")

        self.status.pack(anchor="w", pady=6)

        ctk.CTkLabel(body, text="Images : Wikimedia Commons • vérification humaine recommandée • export 9:16 / 1080×1920 / 30 FPS", font=("Arial", 10), text_color="#68736B").pack(anchor="w", pady=(0, 5))



    def _set_busy(self, busy: bool):

        self.busy = busy

        self.generate_btn.configure(state="disabled" if busy else "normal")



    def prepare_project(self):

        if self.busy:

            return

        raw = clean_text(self.article.get("1.0", "end"))

        if not raw or raw.startswith(INTRO + "\n\nColle"):

            messagebox.showwarning("Actualité manquante", "Colle d'abord le texte de ton actualité.")

            return

        if not raw.lower().startswith(INTRO.lower()):

            raw = INTRO + "\n\n" + raw

        self.scenes = split_into_scenes(raw)

        if not self.scenes:

            messagebox.showwarning("Texte vide", "Aucune scène n'a pu être créée.")

            return

        self._set_busy(True)

        self.preview.delete("1.0", "end")

        self.preview.insert("end", f"{len(self.scenes)} scènes détectées. Recherche automatique des images…\n\n")

        threading.Thread(target=self._image_worker, daemon=True).start()



    def _image_worker(self):
        paths: list[Path | None] = []
        credits: list[str] = []
        used_titles: set[str] = set()
        for i, scene in enumerate(self.scenes):
            try:
                info, search_detail = find_commons_image(scene, avoid_titles=used_titles)
                if info:
                    used_titles.add(info["title"])
                    import hashlib
                    url_hash = hashlib.sha256(info["url"].encode("utf-8")).hexdigest()[:12]
                    destination = CACHE_DIR / f"scene_{i:03d}_{url_hash}.jpg"
                    if not destination.exists():
                        download_image(info, destination)
                    paths.append(destination)
                    credit = f"{info['title']} | {info['license'] or 'Licence à vérifier'} | {info['page']}"
                    if info["artist"]:
                        credit += f" | Auteur : {info['artist']}"
                    credits.append(credit)
                    self.events.put(("preview", f"SCÈNE {i+1}\n{scene}\n{search_detail}\nImage trouvée : {info['title']}\nLicence : {info['license'] or 'à vérifier'}\nLien : {info['page']}\n\n"))
                else:
                    paths.append(None)
                    credits.append(f"Aucune image trouvée : {search_detail}")
                    self.events.put(("preview", f"SCÈNE {i+1}\n{scene}\nAucune image trouvée. Détail : {search_detail}\nVisuel de secours prévu.\n\n"))
            except Exception as exc:
                paths.append(None)
                credits.append(f"Recherche impossible : {type(exc).__name__}: {exc}")
                self.events.put(("preview", f"SCÈNE {i+1}\n{scene}\nErreur de recherche/téléchargement : {type(exc).__name__}: {exc}\nVisuel de secours prévu.\n\n"))
        self.events.put(("prepared", paths, credits))


    def start_render(self):

        if self.busy:

            return

        if not self.scenes or len(self.image_paths) != len(self.scenes):

            messagebox.showinfo("Préparation nécessaire", "Clique d'abord sur « Préparer les scènes et rechercher les images ».")

            return

        output = filedialog.asksaveasfilename(

            title="Enregistrer la vidéo", initialdir=str(OUTPUT_DIR),

            initialfile="le_mali_en_1_minute.mp4", defaultextension=".mp4",

            filetypes=[("Vidéo MP4", "*.mp4")],

        )

        if not output:

            return

        title = self.title_entry.get().strip() or "LE MALI EN 1 MINUTE"

        voice = VOICE_OPTIONS[self.voice.get()]

        self._set_busy(True)

        self.progress.set(0)

        threading.Thread(target=self._render_worker, args=(Path(output), voice, title), daemon=True).start()



    def _render_worker(self, output: Path, voice: str, title: str):

        try:

            build_video(self.scenes, self.image_paths, output, voice, title,

                        lambda msg, pct: self.events.put(("progress", msg, pct)))

            credits_file = output.with_suffix(".credits.txt")

            credit_lines = ["CRÉDITS DES ILLUSTRATIONS — LE MALI EN 1 MINUTE", "",

                            "Vérifier les conditions de chaque licence avant toute republication.", ""]

            credit_lines.extend(f"Scène {i + 1} : {credit}" for i, credit in enumerate(self.image_credits))

            credits_file.write_text("\n".join(credit_lines), encoding="utf-8")

            self.events.put(("success", str(output)))

        except Exception as exc:

            self.events.put(("error", str(exc)))



    def _poll_events(self):

        try:

            while True:

                event = self.events.get_nowait()

                kind = event[0]

                if kind == "preview":

                    self.preview.insert("end", event[1])

                    self.preview.see("end")

                elif kind == "prepared":

                    self.image_paths, self.image_credits = event[1], event[2]

                    self._set_busy(False)

                    found = sum(p is not None for p in self.image_paths)

                    self.status.configure(text=f"Préparation terminée : {found}/{len(self.image_paths)} images trouvées. Vérifie les visuels et les licences.")

                    self.preview.insert("end", "\n--- FIN DE LA PRÉPARATION ---\nVérifie les images et leurs licences avant de lancer le rendu.\n")

                elif kind == "progress":

                    self.status.configure(text=event[1])

                    self.progress.set(event[2] / 100)

                elif kind == "success":

                    self._set_busy(False)

                    self.progress.set(1)

                    self.status.configure(text="Vidéo prête !")

                    messagebox.showinfo("Export terminé", f"Ta vidéo a été créée :\n{event[1]}\n\nLes crédits des images sont affichés dans l'aperçu.")

                elif kind == "error":

                    self._set_busy(False)

                    self.status.configure(text="Une erreur est survenue.")

                    messagebox.showerror("Erreur", event[1])

        except queue.Empty:

            pass

        self.after(150, self._poll_events)





if __name__ == "__main__":

    ctk.set_appearance_mode("light")

    ctk.set_default_color_theme("green")

    app = MaliStudio()

    app.mainloop()


