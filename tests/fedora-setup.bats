#!/usr/bin/env bats
#
# Tests unitaires des fonctions pures de fedora-setup.sh (analyse des
# listes, des options, choix du pilote NVIDIA…). Le script est sourcé :
# grâce à la garde en fin de fichier, main() n'est pas exécutée.
#
# Usage : bats tests/          (sans sudo, aucune commande système lancée)
#
# Attention : le script définit sa propre fonction run(), qui remplace celle
# de bats une fois sourcé. Les codes de retour sont donc capturés à la main
# (« status=0; cmd || status=$? »), jamais avec le run de bats.

setup() {
    # shellcheck source=../fedora-setup.sh
    source "${BATS_TEST_DIRNAME}/../fedora-setup.sh"
    # Le script active « set -u », pour lequel bats n'est pas prévu.
    set +u
    TMP="$(mktemp -d)"
}

teardown() {
    rm -rf "$TMP"
}

# --- trim / parse_list --------------------------------------------------------

@test "trim retire les espaces aux deux extrémités" {
    [ "$(trim "   a b  ")" = "a b" ]
    [ "$(trim "")" = "" ]
}

@test "parse_list : add explicite, implicite, del, commentaires et blancs" {
    printf '  add:foo \n# commentaire\n\nbar\ndel: baz\n\t#indenté\nadd:qux' > "$TMP/l"
    local -a a d
    parse_list "$TMP/l" a d
    [ "${a[*]}" = "foo bar qux" ]
    [ "${d[*]}" = "baz" ]
}

@test "parse_list : liste vide" {
    : > "$TMP/l"
    local -a a d
    parse_list "$TMP/l" a d
    [ "${#a[@]}" -eq 0 ]
    [ "${#d[@]}" -eq 0 ]
}

# --- nvidia_branch ------------------------------------------------------------

@test "nvidia_branch : Pascal -> 580xx" {
    [ "$(nvidia_branch 'VGA: NVIDIA Corporation GP108GLM [Quadro P520]')" = "-580xx" ]
}

@test "nvidia_branch : Maxwell et Volta -> 580xx" {
    [ "$(nvidia_branch 'NVIDIA Corporation GM107 [GeForce GTX 750 Ti]')" = "-580xx" ]
    [ "$(nvidia_branch 'NVIDIA Corporation GV100GL [Tesla V100]')" = "-580xx" ]
}

@test "nvidia_branch : Kepler -> 470xx, Fermi -> 390xx" {
    [ "$(nvidia_branch 'NVIDIA Corporation GK208B [GeForce GT 730]')" = "-470xx" ]
    [ "$(nvidia_branch 'NVIDIA Corporation GF108 [GeForce GT 630]')" = "-390xx" ]
}

@test "nvidia_branch : Turing et plus récents -> pilote courant" {
    [ "$(nvidia_branch 'NVIDIA Corporation TU117M [GeForce GTX 1650 Mobile]')" = "" ]
    [ "$(nvidia_branch 'NVIDIA Corporation GA104 [GeForce RTX 3070]')" = "" ]
    [ "$(nvidia_branch 'NVIDIA Corporation AD107M [GeForce RTX 4060]')" = "" ]
    [ "$(nvidia_branch 'NVIDIA Corporation GB203 [GeForce RTX 5070]')" = "" ]
}

@test "nvidia_branch : puce trop ancienne ou illisible" {
    [ "$(nvidia_branch 'NVIDIA Corporation G92 [GeForce 9800 GT]')" = "unsupported" ]
    [ "$(nvidia_branch 'NVIDIA Corporation Device 2c02')" = "unknown" ]
}

# --- ask_choice / ask_yes_no avec --yes ---------------------------------------

@test "--yes valide une confirmation" {
    ASSUME_YES=1
    status=0; ask_yes_no "Installer ?" || status=$?
    [ "$status" -eq 0 ]
}

@test "--yes laisse « non » à un choix" {
    ASSUME_YES=1
    status=0; ask_choice "Remplacer ?" > /dev/null || status=$?
    [ "$status" -eq 1 ]
}

# --- run_batch ----------------------------------------------------------------

@test "run_batch : un échec de lot isole le paquet fautif" {
    VERBOSE=0
    fake() { local p; for p in "$@"; do [[ $p == bad ]] && return 1; done; return 0; }
    local -a pk=(a bad c)
    run_batch "Installation" pk fake > /dev/null || true
    [ "$COUNT_FAIL" -eq 1 ]
    [ "${FAILED_ACTIONS[*]}" = "Installation bad" ]
}

@test "run_batch : lot vide sans effet" {
    local -a pk=()
    run_batch "Installation" pk false
    [ "$COUNT_OK" -eq 0 ]
    [ "$COUNT_FAIL" -eq 0 ]
}

# --- parse_args ---------------------------------------------------------------

@test "parse_args : deux actions autonomes refusées" {
    status=0; output="$(parse_args --clean --memory 2>&1)" || status=$?
    [ "$status" -eq 1 ]
    [[ "$output" == *"Une seule action"* ]]
}

@test "parse_args : la même action répétée est acceptée" {
    parse_args --clean --clean
    [ "$ACTION" = "clean_system" ]
}

@test "parse_args : -r sans fichier refusé" {
    status=0; (parse_args -r) 2> /dev/null || status=$?
    [ "$status" -eq 1 ]
    status=0; (parse_args -r --yes) 2> /dev/null || status=$?
    [ "$status" -eq 1 ]
}

@test "parse_args : drapeaux transverses" {
    parse_args --dry-run --yes --quiet --no-gpu
    [ "$DRY_RUN" -eq 1 ]
    [ "$ASSUME_YES" -eq 1 ]
    [ "$VERBOSE" -eq 0 ]
    [ "$DO_GPU" -eq 0 ]
}

# --- real_user ----------------------------------------------------------------

@test "real_user refuse SUDO_USER=root" {
    status=0; SUDO_USER=root real_user 2> /dev/null || status=$?
    [ "$status" -eq 1 ]
}

@test "real_user renvoie l'utilisateur sudo" {
    [ "$(SUDO_USER=alice real_user)" = "alice" ]
}
