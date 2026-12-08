#!/usr/bin/env bash
#===============================================================================
#
#  FICHIER      : tools/check-packages.sh
#
#  USAGE        : ./tools/check-packages.sh     (Fedora, RPM Fusion activé)
#
#  DESCRIPTION  : Vérifie que chaque paquet que fedora-setup.sh peut
#                 installer existe encore dans les dépôts Fedora et
#                 RPM Fusion de la version courante.
#
#                 Le mode simulation n'exécute jamais dnf : un paquet
#                 renommé (nvidia-vaapi-driver -> libva-nvidia-driver) ou
#                 supprimé (mesa-vdpau-drivers-freeworld) y passe inaperçu,
#                 alors qu'en réel dnf5 refuse toute la transaction. Ce
#                 contrôle comble ce manque, en CI sur chaque version de
#                 Fedora testée.
#
#  SOURCES      : - paquets littéraux des commandes « dnf install -y » du
#                   script (y compris sur plusieurs lignes) ;
#                 - entrées add: actives de rpm.list.example ;
#                 - noms construits dynamiquement (branches NVIDIA…),
#                   listés ci-dessous : à tenir à jour avec le script.
#                 Les paquets du dépôt Docker CE ne sont pas vérifiés (dépôt
#                 tiers, absent de la CI).
#
#===============================================================================

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="${ROOT}/fedora-setup.sh"

# Paquets dont le nom est calculé à l'exécution (variables, boucles).
DYNAMIC_PACKAGES=(
    akmod-nvidia akmod-nvidia-580xx akmod-nvidia-470xx
    xorg-x11-drv-nvidia-cuda xorg-x11-drv-nvidia-580xx-cuda xorg-x11-drv-nvidia-470xx-cuda
    rpmfusion-free-release-tainted rpmfusion-nonfree-release-tainted
    ffmpeg tuned-ppd power-profiles-daemon dnf5-plugin-automatic
)

# Groupes installés par « dnf group install ».
GROUPS_TO_CHECK=(multimedia sound-and-video)

# Commandes « dnf install -y … » du script, continuations « \ » rejointes,
# réduites aux noms de paquets littéraux (ni option, ni variable, ni URL).
script_packages() {
    awk '{ buf = cont ? buf " " $0 : $0; cont = /\\$/; if (!cont) print buf }' "$SCRIPT" \
        | grep -oE 'dnf (install|swap) -y[^;|&]*' \
        | sed -E 's/^dnf (install|swap) -y//; s/\\//g' \
        | tr ' ' '\n' | tr -d '"' \
        | grep -vE '^$|^-|\$|^https?:' || true
}

list_packages() {
    sed -nE 's/^[[:space:]]*add:[[:space:]]*([^[:space:]#]+).*/\1/p' "${ROOT}/rpm.list.example"
}

mapfile -t packages < <(
    { script_packages; list_packages; printf '%s\n' "${DYNAMIC_PACKAGES[@]}"; } | sort -u
)

echo "Fedora $(rpm -E %fedora) : vérification de ${#packages[@]} paquets et ${#GROUPS_TO_CHECK[@]} groupes"

# Une seule requête pour tous les noms : beaucoup plus rapide qu'une par
# paquet (les métadonnées ne sont chargées qu'une fois).
mapfile -t found < <(dnf repoquery -q --qf '%{name}\n' "${packages[@]}" 2> /dev/null | sort -u)

missing=()
for p in "${packages[@]}"; do
    if ! printf '%s\n' "${found[@]}" | grep -qxF -- "$p"; then
        missing+=("$p")
    fi
done

for g in "${GROUPS_TO_CHECK[@]}"; do
    if ! dnf group info "$g" &> /dev/null; then
        missing+=("@${g}")
    fi
done

if [[ ${#missing[@]} -gt 0 ]]; then
    for p in "${missing[@]}"; do
        echo "::error::Paquet introuvable dans les dépôts : ${p}"
    done
    exit 1
fi

echo "Tous les paquets existent."
