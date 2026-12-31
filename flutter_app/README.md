# Explorons le Mali — Studio Flutter

Application Flutter de montage vidéo pour iPhone/iPad, macOS et Windows. Le montage et l’export s’exécutent sur l’appareil.

## Série historique

Dans **Créer**, la rubrique **Mali : aux origines d’une nation** contient le sommaire des 100 épisodes. Ouvre un épisode illustré avec **Ouvrir un fichier .json**. Le [prompt de préparation des épisodes](PROMPT_SERIE_MALI.md) demande à ChatGPT de livrer un projet portable contenant le script, les images et les crédits.

## Voix personnalisées hors ligne

L’app utilise FluidAudio et PocketTTS en local sur iOS 17+ et macOS 14+. Le paquet Flutter est conservé dans `packages/fluidaudio_dart` et configuré pour le modèle français PocketTTS. À la première préparation, le modèle est téléchargé puis mis en cache par l’appareil. Après cette étape, les voix personnalisées peuvent être générées sans connexion réseau.

Les enregistrements et profils restent dans le stockage privé de l’appareil et ne sont pas joints aux projets vidéo. Pour déplacer un profil, réimporte son fichier audio sur l’autre appareil et crée un nouveau profil. L’application n’a besoin ni d’un Mac serveur, ni d’une adresse LAN, ni d’un jeton.

Pour créer un profil, ouvre « Gérer les voix personnalisées », importe un WAV/MP3/M4A ou enregistre un échantillon propre d’une voix dont tu as l’autorisation. L’app prépare une référence WAV mono 24 kHz sur l’appareil, puis la passe au moteur Apple pour le clonage. Une génération vocale personnalisée requiert actuellement iOS 17+ ou macOS 14+.

Les autres fonctionnalités en ligne restent distinctes : les voix standard, Wikimedia et l’assistant IA peuvent nécessiter Internet. L’assistant IA envoie les requêtes au fournisseur configuré.

## Installer et lancer sur iPhone

Depuis le dossier `flutter_app`, avec Flutter et Xcode installés :

```sh
flutter pub get
flutter devices
flutter run --release -d <IDENTIFIANT_IPHONE>
```

Remplace `<IDENTIFIANT_IPHONE>` par l’identifiant affiché par `flutter devices`. Pour produire un IPA de distribution :

```sh
flutter build ipa --release
```

Pour installer directement par câble depuis Xcode, ouvre `ios/Runner.xcworkspace`, sélectionne l’iPhone, configure une équipe Apple dans **Signing & Capabilities**, puis lance l’app. Une signature de développement gratuite expire généralement après sept jours ; pour éviter ce renouvellement, il faut une signature de distribution valide, par exemple via un compte Apple Developer payant et TestFlight. Aucun réglage Flutter ne peut supprimer cette expiration de signature.

## Développement

```sh
flutter analyze
flutter test
```

Ces commandes sont des instructions pour le développeur ; elles n’ont pas été lancées pendant cette modification.
