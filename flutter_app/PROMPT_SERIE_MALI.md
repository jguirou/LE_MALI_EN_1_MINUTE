# Recevoir un épisode illustré prêt pour Flutter

Le format de livraison est **un seul fichier projet .json à télécharger**. Il contient le script, les images et les informations de publication. Sur iPhone, enregistre-le dans **Fichiers**, puis ouvre-le dans le studio via **Créer → Mali : aux origines d’une nation → Ouvrir un fichier .json**.

## Prompt à copier dans ChatGPT

> Tu produis **Mali : aux origines d’une nation**, une série documentaire TikTok pour **Explorons le Mali**, en 12 saisons et 100 épisodes, de la préhistoire au Mali contemporain.
>
> Épisode à produire **[saison et numéro global]**, sujet **[titre dans le sommaire Flutter]**, épisode suivant **[titre ou « dernier épisode »]**, fin du précédent **[une phrase ou « premier épisode »]**. Pour une livraison quotidienne, reprends au premier épisode du sommaire dont le projet illustré n’a pas encore été livré.
>
> **Livre un seul fichier à télécharger nommé `mali-origines-S01-E01.json`**, avec le numéro de l’épisode courant. Génère ou récupère réellement une image par scène avant de fabriquer le fichier. Utilise tes outils de génération d’images et de création de fichiers. Le fichier doit s’ouvrir dans Flutter via **Ouvrir un fichier .json** et afficher immédiatement toutes les scènes avec leurs images.
>
> Écris 65 à 90 secondes de narration française, en 5 à 8 scènes. Une scène correspond à un paragraphe de texte à prononcer. Commence par un détail intrigant dès la première phrase. Fais progresser une question ou une découverte. Termine sur une question traitée dans l’épisode suivant ou, pour le dernier épisode, conclus la série.
>
> Vérifie les faits avec des sources consultables. Dans `sources`, indique les références, les URL directes et ce que chaque référence étaye. Présente la tradition orale comme telle et indique les interprétations discutées.
>
> Crée une image verticale 9:16 sans texte ni filigrane par scène. Nomme les fichiers `scene-01.jpg`, `scene-02.jpg`, etc. Si tu utilises PNG, WebP ou JPEG, emploie la véritable extension du fichier. Pour une archive ou une photo, note l’auteur, la collection, l’URL et la licence vérifiée dans `image_credit`. Identifie les illustrations créées par IA comme des reconstitutions. Pour une carte, indique ses sources et précise si les limites sont approximatives.
>
> Fabrique le fichier projet avec la structure suivante. Remplace tous les exemples par les données de l’épisode et répète les entrées de scène pour les 5 à 8 plans. La liste `images`, les paragraphes de `script` et les objets de `history_episode.scenes` suivent exactement le même ordre.
>
> ```json
> {
>   "app": "Explorons le Mali Studio",
>   "version": 3,
>   "title": "Quand le Sahara était vert",
>   "script": "Premier paragraphe de narration.\n\nDeuxième paragraphe de narration.",
>   "outro_card": false,
>   "images": ["scene-01.jpg", "scene-02.jpg"],
>   "embedded_images": {
>     "scene-01.jpg": "<octets du premier JPEG encodés en base64>",
>     "scene-02.jpg": "<octets du deuxième JPEG encodés en base64>"
>   },
>   "history_episode": {
>     "season": 1,
>     "number": 1,
>     "title": "Quand le Sahara était vert",
>     "cover_title": "Quand le Sahara était vert",
>     "music": "Ambiance instrumentale sobre, mystérieuse au début",
>     "tiktok_caption": "Description prête à publier",
>     "hashtags": ["#ExploronsLeMali", "#HistoireDuMali"],
>     "sources": ["Auteur, titre, année — URL directe — fait vérifié"],
>     "scenes": [
>       {
>         "image": "scene-01.jpg",
>         "image_kind": "reconstitution",
>         "visual": "Consigne visuelle utilisée pour le premier plan.",
>         "image_credit": "Reconstitution générée par IA."
>       },
>       {
>         "image": "scene-02.jpg",
>         "image_kind": "reconstitution",
>         "visual": "Consigne visuelle utilisée pour le deuxième plan.",
>         "image_credit": "Reconstitution générée par IA."
>       }
>     ]
>   }
> }
> ```
>
> Dans `embedded_images`, encode les octets réels de chaque image en base64 brut, sans préfixe `data:image/…`. Le champ `image_kind` vaut `archive`, `photo`, `carte` ou `reconstitution`. Utilise un titre de couverture court, sans numéro, et au maximum cinq hashtags.
>
> Avant de livrer, vérifie que le JSON est lisible, que chaque image se décode et qu’aucune scène ne reste vide. Donne le lien du fichier final dans ta réponse, sans afficher le base64 dans le chat. Si l’exécution n’a pas accès à la génération d’images ou aux fichiers produits, indique que la livraison est incomplète et n’avance pas au numéro suivant.

## Monter sur iPhone

1. Télécharge le projet dans **Fichiers**.
2. Dans **Créer → Mali : aux origines d’une nation**, touche **Ouvrir un fichier .json**, sélectionne le projet et vérifie que toutes les scènes sont illustrées.
3. Choisis ta voix, lance un aperçu puis génère le MP4. La rubrique **Couverture, TikTok, musique et sources** contient la description à copier et l’ambiance musicale à rechercher dans TikTok.

Si tu as déjà un brouillon en cours, utilise **Enregistrer** avant d’ouvrir l’épisode. Le studio garde un brouillon actif.
