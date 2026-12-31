> Moteur historique de la version 1.0. L’application Flutter autonome 1.1 ne dépend plus de ce service. Voir `../flutter_app/README.md`.

# Moteur du studio Flutter

Lancer `python server.py --host 0.0.0.0 --port 8765` après installation de `requirements.txt`. Le [guide complet](../flutter_app/README.md) décrit les applications et la connexion réseau.

Le service utilise `ThreadingHTTPServer` (bibliothèque standard). Toutes les routes requièrent `Authorization: Bearer CLE`. Une clé aléatoire est affichée au démarrage ; `MALI_SERVER_TOKEN` permet d’en fournir une. Les données restent dans `data/` ou `MALI_DATA_DIR`. Le moteur ne dépend pas de Tkinter.

| Route | Usage |
| --- | --- |
| GET /health | Voix et styles disponibles |
| POST /upload | Corps binaire, nom via `X-Filename`, validation du média |
| GET /assets/identifiant | Lire un média ou un export |
| POST /split | Découpe courte de l’article en scènes |
| POST /search | Tâche de recherche Wikimedia par scène |
| POST /preview | Aperçu fixe d’une scène et d’un groupe de mots |
| POST /video-preview | Image avec découpe, vitesse, format, filtre et texte appliqués |
| POST /render | Tâche de création de vidéo, modes animé ou classique |
| POST /transform | Tâche de transformation d’une vidéo importée |
| GET /jobs/identifiant | État, message, progression et résultat |
| POST /ai | Script structuré ou conseils de montage selon `task` |
| POST /project/export | JSON v3 avec les images encodées en base64 |
| POST /project/import | Valider et restaurer un projet v1/v2/v3 |

`engine.py` reprend les fonctions graphiques, voix et montage de `../main.py`, ainsi que la recherche et le rendu classique de `../le_mali_en_1_minute_v2.py`. Ces fichiers d’origine restent indépendants. Les futures modifications du Python historique doivent être reportées dans le moteur si elles concernent le rendu. La reconstruction finale de la piste audio a été retirée dans le mode animé pour conserver les silences des durées manuelles.

Le moteur est prévu pour un studio personnel. Les clés IA sont uniquement reçues pour traiter la requête et ne sont pas persistées. Il n’y a pas d’historique des requêtes ni de journal des contenus. Les fichiers restent jusqu’à leur suppression manuelle dans le dossier des données ; il n’y a pas de nettoyage automatique susceptible de casser les brouillons.
