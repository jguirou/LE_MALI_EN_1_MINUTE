
#!/bin/bash

cd "$(dirname "$0")"

echo "=========================================="
echo " LE MALI EN 1 MINUTE"
echo " VERSION EXPLORONSMALI"
echo "=========================================="

APP_FILE="main.py"
APP_ICON="logo_explorons_mali.icns"
APP_NAME="LE MALI EN 1 MINUTE"

# Vérifier le fichier principal
if [ ! -f "$APP_FILE" ]; then
    echo "ERREUR : main.py introuvable."
    read -p "Appuie sur Entree pour fermer..."
    exit 1
fi

# Vérifier requirements.txt
if [ ! -f "requirements.txt" ]; then
    echo "ERREUR : requirements.txt introuvable."
    read -p "Appuie sur Entree pour fermer..."
    exit 1
fi

echo ""
echo "Installation des dependances..."
python3 -m pip install -r requirements.txt

if [ $? -ne 0 ]; then
    echo "ERREUR lors de l'installation."
    read -p "Appuie sur Entree pour fermer..."
    exit 1
fi

echo ""
echo "Installation de PyInstaller..."
python3 -m pip install --upgrade pyinstaller

if [ $? -ne 0 ]; then
    echo "ERREUR PyInstaller."
    read -p "Appuie sur Entree pour fermer..."
    exit 1
fi

echo ""
echo "Construction de l'application Mac..."

# CONVERSION DU LOGO PNG EN ICNS
echo "Conversion du logo en icone Mac..."

if [ -f "logo_explorons_mali.png" ]; then
    mkdir -p logo.iconset

    sips -z 16 16 logo_explorons_mali.png --out logo.iconset/icon_16x16.png
    sips -z 32 32 logo_explorons_mali.png --out logo.iconset/icon_16x16@2x.png
    sips -z 32 32 logo_explorons_mali.png --out logo.iconset/icon_32x32.png
    sips -z 64 64 logo_explorons_mali.png --out logo.iconset/icon_32x32@2x.png
    sips -z 128 128 logo_explorons_mali.png --out logo.iconset/icon_128x128.png
    sips -z 256 256 logo_explorons_mali.png --out logo.iconset/icon_128x128@2x.png
    sips -z 256 256 logo_explorons_mali.png --out logo.iconset/icon_256x256.png
    sips -z 512 512 logo_explorons_mali.png --out logo.iconset/icon_256x256@2x.png
    sips -z 512 512 logo_explorons_mali.png --out logo.iconset/icon_512x512.png

    iconutil -c icns logo.iconset -o logo_explorons_mali.icns
    if [ $? -ne 0 ]; then
        echo "ERREUR : impossible de creer le fichier ICNS."
        rm -rf logo.iconset
        read -p "Appuie sur Entree pour fermer..."
        exit 1
    fi 

    rm -rf logo.iconset
else
    echo "Logo PNG introuvable."
    exit 1
fi

# Préparer les options de compilation
ICON_OPTION=()

if [ -f "$APP_ICON" ]; then
    echo "Icone detectee : $APP_ICON"
    ICON_OPTION=(--icon="$APP_ICON")
else
    echo "ATTENTION : logo_explorons_mali.icns introuvable."
    echo "L'application sera construite sans icone personnalisee."
fi

# Supprimer les anciennes constructions
rm -rf build dist

python3 -m PyInstaller \
    --noconfirm \
    --clean \
    --windowed \
    --onedir \
    --name "$APP_NAME" \
    "${ICON_OPTION[@]}" \
    --collect-all customtkinter \
    --collect-all edge_tts \
    --collect-all moviepy \
    --collect-all imageio_ffmpeg \
    --collect-all PIL \
    "$APP_FILE"

if [ $? -ne 0 ]; then
    echo "ERREUR pendant la construction."
    read -p "Appuie sur Entree pour fermer..."
    exit 1
fi

echo ""
echo "=========================================="
echo " CONSTRUCTION TERMINEE !"
echo "=========================================="

echo "Application disponible dans dist."

open dist

read -p "Appuie sur Entree pour fermer..."
