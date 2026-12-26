#!/usr/bin/env bash
# Sourced only by install.sh's interactive entry point. No files/settings change here.
# Shared variables and the selected argument arrays are consumed by install.sh.
# shellcheck disable=SC2034

menu_read() {
    printf '%s ' "$1"
    if ! IFS= read -r MENU_REPLY; then
        printf '\nCancelled; no changes made.\n'
        exit 0
    fi
}

menu_number() {
    local maximum=$1 default=$2
    while true; do
        menu_read "Choose [${default}]:"
        MENU_REPLY=${MENU_REPLY:-$default}
        if [[ $MENU_REPLY =~ ^[0-9]{1,6}$ ]] && ((10#$MENU_REPLY <= maximum)); then
            MENU_NUMBER=$((10#$MENU_REPLY))
            return
        fi
        printf 'Enter a number from 0 to %s.\n' "$maximum"
    done
}

menu_yes() {
    local prompt=$1 default=${2:-n} hint='[y/N]'
    [[ $default != y ]] || hint='[Y/n]'
    while true; do
        menu_read "$prompt $hint"
        case ${MENU_REPLY,,} in
            y|yes) return 0 ;;
            n|no) return 1 ;;
            '') [[ $default == y ]]; return ;;
            *) printf 'Enter y for yes or n for no.\n' ;;
        esac
    done
}

guided_extras() {
    local i mark key
    local -a keys=(qt kitty alacritty bat nvim rofi zsh wallpaper icons) chosen=()
    local -a labels=('Qt palettes (select in qt5ct/qt6ct)' 'Kitty terminal theme'
        'Alacritty terminal theme' 'bat syntax theme' 'Neovim and Airline themes'
        'Rofi launcher theme' 'Zsh prompt/plugin colors' 'Wallpaper' 'Accent-colored Adwaita folders (requires Adwaita)')
    local -A selected=()
    while true; do
        printf '\nOptional extras: choose a number to toggle it.\n'
        for i in "${!keys[@]}"; do
            mark=' '; [[ ! ${selected[${keys[$i]}]+yes} ]] || mark=x
            printf '  %s. [%s] %s\n' "$((i+1))" "$mark" "${labels[$i]}"
        done
        printf '  10. Select all\n  0. Done\n'
        menu_number 10 0
        case $MENU_NUMBER in
            0) break ;;
            10) for key in "${keys[@]}"; do selected[$key]=1; done ;;
            *) key=${keys[$((MENU_NUMBER-1))]}
                if [[ ${selected[$key]+yes} ]]; then unset 'selected[$key]'; else selected[$key]=1; fi ;;
        esac
    done
    for key in "${keys[@]}"; do [[ ! ${selected[$key]+yes} ]] || chosen+=("$key"); done
    if ((${#chosen[@]})); then
        local joined
        joined=$(IFS=,; printf '%s' "${chosen[*]}")
        MENU_ARGS+=(--extras "$joined")
    fi
    printf 'Extras copy theme snippets; select/include them in each app afterward.\n'
    if [[ ${selected[icons]+yes} && ${MENU_ARGS[0]} != --remove ]]; then
        if ! $MENU_ICON_PICKED; then guided_icon_accent; fi
        MENU_ARGS+=(--icon-accent "$MENU_ICON_ACCENT")
        printf 'Selecting the icon theme also uses Adwaita application icons, with our colored folders.\n'
        local can_select_icons=false
        case ${DESKTOP^^} in
            *XFCE*) command -v xfconf-query >/dev/null && can_select_icons=true ;;
            *CINNAMON*|*MATE*|*GNOME*|*BUDGIE*) command -v gsettings >/dev/null && can_select_icons=true ;;
        esac
        if $can_select_icons; then
            if menu_yes 'Select the Adwaita-AMOLED icon theme for this desktop now?' n; then MENU_ARGS+=(--activate-icons); fi
        else printf 'Select Adwaita-AMOLED manually under Icons in your desktop Appearance settings.\n'; fi
    fi
}

guided_flatpaks() {
    local listing id name index mode selected_index
    local -a ids=() names=() modes=()
    local -A listed=()
    MENU_APP_ARGS=()
    if ! command -v flatpak >/dev/null; then printf 'Flatpak is not installed.\n'; return 1; fi
    if ! listing=$(flatpak list --app --columns=application,name 2>/dev/null); then
        printf 'Could not list installed Flatpak applications; nothing selected.\n'; return 1
    fi
    while IFS=$'\t' read -r id name; do
        [[ $id =~ ^[A-Za-z0-9_-]+(\.[A-Za-z0-9_-]+){2,}$ ]] || continue
        [[ ! ${listed[$id]+yes} ]] || continue
        listed[$id]=1
        ids+=("$id"); names+=("${name:-$id}"); modes+=('')
    done <<< "$listing"
    if ((${#ids[@]} == 0)); then printf 'No installed Flatpak applications found.\n'; return 1; fi
    while true; do
        printf '\nSelect an installed Flatpak application:\n'
        for index in "${!ids[@]}"; do
            printf '  %s. %s (%s)' "$((index+1))" "${names[$index]}" "${ids[$index]}"
            [[ -z ${modes[$index]} ]] || printf ' [selected: %s]' "${modes[$index]}"
            printf '\n'
        done
        printf '  0. Done\n'
        menu_number "${#ids[@]}" 0
        ((MENU_NUMBER != 0)) || break
        selected_index=$((MENU_NUMBER-1))
        printf '\nMatch this app runtime, which can differ from your desktop GTK version.\n'
        printf '  1. GTK3\n  2. GTK4 older than 4.16\n  3. GTK4 4.16 or newer\n  0. Skip / clear selection if unsure\n'
        menu_number 3 0
        case $MENU_NUMBER in 1) mode=gtk3 ;; 2) mode=legacy ;; 3) mode=modern ;; 0) mode='' ;; esac
        modes[selected_index]=$mode
    done
    for index in "${!ids[@]}"; do
        [[ -z ${modes[$index]} ]] || MENU_APP_ARGS+=(--flatpak "${ids[$index]}=${modes[$index]}")
    done
    ((${#MENU_APP_ARGS[@]} != 0))
}

guided_system() {
    if ((EUID != 0)); then
        command -v sudo >/dev/null || die 'Administrator setup needs sudo. Ask your administrator to run sudo ./install.sh --interactive.'
        printf '\nOpening shared theme setup. sudo may ask for your password.\n'
        exec sudo -- bash "$ROOT/install.sh" --interactive
    fi
    printf '\nShared system theme (administrator)\n'
    printf 'Copies theme files for all users; personal GTK4/app settings stay separate.\n'
    MENU_ACCENT=auto
    MENU_ICON_ACCENT=auto
    MENU_ICON_PICKED=false
    while true; do
        printf '  1. Install/update\n  2. Remove\n  3. Accent color (%s)\n  4. Folder icon color (%s)\n  0. Exit\n' "$MENU_ACCENT" "$MENU_ICON_ACCENT"
        menu_number 4 0
        case $MENU_NUMBER in
            0) printf 'Cancelled; no changes made.\n'; exit 0 ;;
            3) guided_accent ;;
            4) guided_icon_accent ;;
            *) MENU_ARGS=(--system --accent "$MENU_ACCENT"); [[ $MENU_NUMBER != 2 ]] || MENU_ARGS+=(--remove); break ;;
        esac
    done
    printf '\nSelect the theme location (use the original location when removing):\n'
    printf '  1. /usr/local/share/themes (recommended)\n  2. /usr/share/themes (real copy)\n  0. Exit\n'
    menu_number 2 1
    case $MENU_NUMBER in
        0) printf 'Cancelled; no changes made.\n'; exit 0 ;;
        2) MENU_ARGS+=(--dest /usr/share/themes) ;;
        1) printf 'GTK2 needs the shared theme exposed under /usr/share/themes.\n'
           if menu_yes 'Also manage a link under /usr/share/themes to this root-owned copy?' n; then
               MENU_ARGS+=(--link /usr/share/themes)
           fi ;;
    esac
    if menu_yes 'Also manage the accent-colored folder icon theme for all users?' n; then
        if ! $MENU_ICON_PICKED; then guided_icon_accent; fi
        MENU_ARGS+=(--icons --icon-accent "$MENU_ICON_ACCENT")
    fi
}

guided_advanced() {
    while true; do
        printf '\nAdvanced options\n  1. Shared system theme (administrator)\n'
        printf '  2. Configure selected Flatpak apps\n  3. Remove styling from selected Flatpak apps\n  0. Back\n'
        menu_number 3 0
        case $MENU_NUMBER in
            0) return 1 ;;
            1) guided_system; return 0 ;;
            2) if guided_flatpaks; then MENU_ARGS=(install --accent "$MENU_ACCENT" "${MENU_APP_ARGS[@]}"); return 0; fi ;;
            3) if guided_flatpaks; then MENU_ARGS=(--remove --accent "$MENU_ACCENT" "${MENU_APP_ARGS[@]}"); return 0; fi ;;
        esac
    done
}

guided_user_themes_ready() {
    local extension=user-theme@gnome-shell-extensions.gcampax.github.com schemas
    local -a schema_args=()
    command -v gnome-extensions >/dev/null && command -v gsettings >/dev/null || return 1
    gnome-extensions info "$extension" >/dev/null 2>&1 || return 1
    for schemas in "$DATA/gnome-shell/extensions/$extension/schemas" "/usr/share/gnome-shell/extensions/$extension/schemas"; do
        if [[ -f $schemas/gschemas.compiled ]]; then schema_args=(--schemadir "$schemas"); break; fi
    done
    gsettings "${schema_args[@]}" get org.gnome.shell.extensions.user-theme name >/dev/null 2>&1 || return 1
    [[ $(gsettings get org.gnome.shell disable-user-extensions 2>/dev/null) == false ]]
}

guided_accent() {
    local -a names=(blue yellow gold purple green red orange pink white)
    local i
    printf '\nAccent color (AMOLED backgrounds are unchanged):\n'
    for i in "${!names[@]}"; do printf '  %s. %s\n' "$((i+1))" "${names[$i]}"; done
    printf '  0. Keep current choice (%s)\n' "$MENU_ACCENT"
    menu_number 9 0
    ((MENU_NUMBER == 0)) || MENU_ACCENT=${names[$((MENU_NUMBER-1))]}
    MENU_ACCENT_PICKED=true
    return 0
}

guided_icon_accent() {
    local -a names=(blue yellow gold purple green red orange pink white)
    local i
    printf '\nFolder icon color (independent of the theme accent):\n'
    printf '  1. Match theme accent (recommended)\n'
    for i in "${!names[@]}"; do printf '  %s. %s\n' "$((i+2))" "${names[$i]}"; done
    printf '  0. Keep current choice (%s)\n' "$MENU_ICON_ACCENT"
    menu_number 10 0
    case $MENU_NUMBER in
        0) ;;
        1) MENU_ICON_ACCENT=match ;;
        *) MENU_ICON_ACCENT=${names[$((MENU_NUMBER-2))]} ;;
    esac
    MENU_ICON_PICKED=true
}

guided_setup() {
    MENU_ARGS=()
    if [[ -n ${SUDO_USER:-} ]] && ((EUID == 0)); then guided_system; return; fi
    local existing=false default=y version='' output name select_desktop=false gnome_desktop=false
    MENU_ACCENT=$(installed_accent "$DEST/$THEME")
    MENU_ICON_ACCENT=$(installed_icon_accent "$DEST/$THEME")
    MENU_ACCENT_PICKED=false
    MENU_ICON_PICKED=false
    while true; do
        printf '\nAdwaita-AMOLED setup\n\n  1. Install/update for this user (recommended)\n'
        printf '  2. Remove for this user\n  3. Help\n  4. Advanced options\n  5. Accent color (%s)\n  6. Folder icon color (%s)\n  7. Change installed colors (refresh existing app themes and icons)\n  0. Exit\n' "$MENU_ACCENT" "$MENU_ICON_ACCENT"
        menu_number 7 1
        case $MENU_NUMBER in
            0) printf 'Cancelled; no changes made.\n'; exit 0 ;;
            1) MENU_ARGS=(install); break ;;
            2) MENU_ARGS=(--remove); break ;;
            3) printf '\nSetup shows a review before changing anything. Choose Preview to print operations only.\nGTK4/libadwaita styles modern GNOME apps through user CSS. Existing overrides are replaced only if selected.\nExtras need selection in each app. Root/shared and selected-app Flatpak setup are under Advanced options.\nFor command-line options, run ./install.sh --help.\n' ;;
            4) if guided_advanced; then return; fi ;;
            5) guided_accent ;;
            6) guided_icon_accent ;;
            7)
                if ! $MENU_ACCENT_PICKED; then guided_accent; fi
                if [[ -d $ICON_DEST/$THEME ]] && ! $MENU_ICON_PICKED; then guided_icon_accent; fi
                MENU_ARGS=(--recolor --accent "$MENU_ACCENT" --icon-accent "$MENU_ICON_ACCENT")
                return ;;
        esac
    done
    if [[ ${MENU_ARGS[0]} != --remove ]] && ! $MENU_ACCENT_PICKED; then guided_accent; fi
    MENU_ARGS+=(--accent "$MENU_ACCENT")
    printf '\nDesktop: %s\nTheme files: %s/%s\n' "${DESKTOP:-not detected}" "$DEST" "$THEME"
    if [[ ${MENU_ARGS[0]} == --remove ]]; then
        printf "Native GTK4 links pointing to this theme are removed automatically. Custom replacement CSS is kept.\n"
        if menu_yes 'Also remove selected copied app themes or wallpaper?' n; then guided_extras; fi
        printf 'Flatpak styling is separate: remove it under Advanced options before deleting the shared theme files.\n'
        return
    fi
    for name in gtk.css gtk-dark.css libadwaita-tweaks.css assets; do
        [[ ! -e $CONFIG/gtk-4.0/$name && ! -L $CONFIG/gtk-4.0/$name ]] || existing=true
    done
    printf '\nGTK4/libadwaita setup replaces gtk.css, gtk-dark.css, libadwaita-tweaks.css and assets\nunder %s/gtk-4.0, without backups. Other settings are kept.\n' "$CONFIG"
    if $existing; then default=n; printf 'Existing override paths found; replacement is optional.\n'; fi
    if menu_yes 'Apply the theme to native GTK4/libadwaita apps too?' "$default"; then MENU_ARGS+=(-l); fi
    case ${DESKTOP^^} in
        *XFCE*)
            if command -v xfconf-query >/dev/null; then
                if menu_yes 'Select Adwaita-AMOLED in Xfce now?' y; then select_desktop=true; fi
            else printf 'xfconf is unavailable; select the theme in Appearance settings afterward.\n'; fi ;;
        *GNOME*|*BUDGIE*|*CINNAMON*|*MATE*)
            if command -v gsettings >/dev/null; then
                if menu_yes 'Select Adwaita-AMOLED for this desktop now?' y; then select_desktop=true; fi
            else printf 'gsettings is unavailable; select the theme in Appearance settings afterward.\n'; fi ;;
        *) printf 'Select Adwaita-AMOLED manually in your desktop Appearance settings afterward.\n' ;;
    esac
    if $select_desktop; then MENU_ARGS+=(--activate); fi
    case ${DESKTOP^^} in
        *BUDGIE*|*CINNAMON*|*MATE*|*XFCE*) ;; # These sessions may also include :GNOME.
        *GNOME*) gnome_desktop=true ;;
    esac
    if $gnome_desktop && command -v gnome-shell >/dev/null; then
        output=$(gnome-shell --version 2>/dev/null || :)
        [[ ! $output =~ ([0-9]+)\. ]] || version=${BASH_REMATCH[1]}
        if [[ $version == 46 || $version == 51 ]]; then
            if $select_desktop && guided_user_themes_ready; then
                printf 'User Themes is available. GDM/login screens are separate.\n'
                if menu_yes 'Apply the matching GNOME Shell theme with User Themes too?' n; then MENU_ARGS+=(--shell); fi
            else
                printf 'The matching Shell files are included. To apply them, install/allow User Themes and select Adwaita-AMOLED there, or rerun setup with desktop selection.\n'
            fi
        else printf 'Shell styling is verified only for GNOME 46/51; continuing with GTK/app themes.\n'; fi
    fi
    if menu_yes 'Copy optional application themes or wallpaper?' n; then guided_extras; fi
    if command -v flatpak >/dev/null && menu_yes 'Configure selected Flatpak apps too?' n; then
        if guided_flatpaks; then MENU_ARGS+=("${MENU_APP_ARGS[@]}"); fi
    fi
}

guided_gtk_mode() {
    printf '\nCould not detect native GTK4. Check the GTK package version, not the GNOME version.\n'
    printf '  1. GTK4 older than 4.16\n  2. GTK4 4.16 or newer\n  0. Skip GTK4 overrides if unsure\n'
    menu_number 2 0
    case $MENU_NUMBER in 1) GTK_MODE=legacy ;; 2) GTK_MODE=modern ;; 0) LIBADWAITA=false ;; esac
}

guided_extra_help() {
    local extra
    if $REMOVE; then
        printf '\nRemoval uses the destinations listed above. Personal app settings are not rewritten; remove any includes of deleted snippets yourself.\n'
        printf 'Removal and configuration details: %s/INSTALLING.md\n\n' "$ROOT"
        return
    fi
    printf '\nAbout the selected extras (destinations are listed above):\n'
    for extra in "${EXTRAS[@]}"; do
        case $extra in
            qt) printf 'Qt: open qt5ct/qt6ct and select Adwaita-AMOLED under Appearance. The QSS scrollbar style is optional.\n' ;;
            kitty) printf 'Kitty: include the installed themes/adwaita-amoled.conf file from your kitty.conf.\n' ;;
            alacritty) printf 'Alacritty: add the installed theme file to [general].import in your active TOML config.\n' ;;
            bat) printf 'bat: select with --theme=adwaita-amoled. The cache is rebuilt if bat is installed.\n' ;;
            nvim) printf 'Neovim: select colorscheme adwaita-amoled in your init.lua/init.vim. The optional Airline theme is adwaita_amoled.\n' ;;
            rofi) printf 'Rofi: use -theme with the installed file path, or import it from config.rasi.\n' ;;
            zsh) printf 'Zsh: source the installed snippet from your existing .zshrc; review it first because it also changes the prompt.\n' ;;
            wallpaper) printf 'Wallpaper: choose the copied blackmount.png in your desktop Background settings. It is not selected automatically.\n' ;;
        esac
    done
    if $ICONS; then
        printf 'Folder icons: %s. Select Adwaita-AMOLED under Icons in Appearance settings. Other icons inherit Adwaita; application icons may change too.\n' "$ICON_TARGET"
        printf 'Qt applications need their Qt SVG icon engine for the colored folder artwork; see the guide for packages.\n'
    fi
    printf 'Missing folders are created. Extras do not install applications or rewrite personal app settings.\n'
    printf 'Full paths and configuration examples: %s/INSTALLING.md (Every extra and destination).\n\n' "$ROOT"
}

guided_review() {
    local path extra directory executable
    printf '\nReview selected changes\n'
    if ! $REMOVE; then printf 'Accent color: %s\n' "$ACCENT"; fi
    if $REMOVE && ((${#FLATPAKS[@]})); then
        printf 'Remove selected Flatpak styling; installed theme files will be kept.\n'
    else
        if $REMOVE; then printf 'Remove theme files:\n'; else printf 'Install/update theme files:\n'; fi
        printf '  %s\n' "${TARGETS[@]}"
    fi
    [[ -z $LINK_PATH ]] || printf 'Shared link: %s -> %s\n' "$LINK_PATH" "$TARGET"
    [[ -z $GTK2_LINK ]] || printf 'GTK2 compatibility link: %s -> %s\n' "$GTK2_LINK" "$TARGET"
    if $ICONS; then
        printf 'Folder icon theme (%s; choice: %s): %s (inherits Adwaita; other application icons may change)\n' "$ICON_COLOR" "$ICON_ACCENT" "$ICON_TARGET"
        if $ACTIVATE_ICONS; then printf 'Select the icon theme for: %s\n' "$DESKTOP"; fi
    fi
    if $LIBADWAITA || { $REMOVE && ! $SYSTEM && ((${#FLATPAKS[@]} == 0)); }; then
        if $REMOVE; then printf 'Unlink only this theme\047s GTK4 overrides in %s/gtk-4.0\n' "$CONFIG"
        else
            printf 'GTK4 overrides (%s): %s/gtk-4.0\n' "$GTK_MODE" "$CONFIG"
            printf 'Replace gtk.css, gtk-dark.css, libadwaita-tweaks.css and assets without backups.\n'
            for path in gtk.css gtk-dark.css libadwaita-tweaks.css assets; do
                [[ ! -e $CONFIG/gtk-4.0/$path && ! -L $CONFIG/gtk-4.0/$path ]] || printf '  Existing: %s/gtk-4.0/%s\n' "$CONFIG" "$path"
            done
        fi
    fi
    for extra in "${EXTRAS[@]}"; do
        case $extra in
            qt) printf 'Qt colors/QSS: %s/qt5ct and %s/qt6ct\n' "$CONFIG" "$CONFIG" ;;
            kitty) printf 'Kitty snippet: %s/themes/adwaita-amoled.conf\n' "${KITTY_CONFIG_DIRECTORY:-$CONFIG/kitty}" ;;
            alacritty) printf 'Alacritty snippet: %s/alacritty/themes/adwaita-amoled.toml\n' "$CONFIG" ;;
            bat) directory=${BAT_CONFIG_PATH:+$(dirname -- "$BAT_CONFIG_PATH")}; directory=${directory:-$CONFIG/bat}
                executable=$(command -v bat || command -v batcat || :)
                if [[ -n $executable && -z ${BAT_CONFIG_PATH:-} ]]; then directory=$("$executable" --config-dir); fi
                printf 'bat theme: %s/themes/adwaita-amoled.tmTheme (rebuild cache if installed)\n' "$directory" ;;
            nvim) printf 'Neovim colors/Airline: %s/%s\n' "$CONFIG" "${NVIM_APPNAME:-nvim}" ;;
            rofi) printf 'Rofi snippet: %s/rofi/themes/adwaita-amoled.rasi\n' "$CONFIG" ;;
            zsh) printf 'Zsh snippet: %s/zsh/adwaita-amoled.zsh\n' "$CONFIG" ;;
            wallpaper) printf 'Wallpaper: %s/backgrounds/%s/blackmount.png\n' "$DATA" "$THEME" ;;
        esac
    done
    for path in "${FLATPAKS[@]}"; do
        printf 'Flatpak %s: %s (per-app override; GTK4 modes also manage links in %s/.var/app/%s/config/gtk-4.0)\n' "${path%=*}" "${path#*=}" "$HOME" "${path%=*}"
    done
    if $SHELL_THEME; then printf 'GNOME Shell stylesheet: %s\n' "$SHELL_VERSION"; fi
    if $ACTIVATE; then printf 'Select desktop theme for: %s\n' "$DESKTOP"; fi
    if ((${#DARK_SETTINGS[@]})); then
        printf 'Prefer dark appearance in supporting applications:\n'
        for path in "${DARK_SETTINGS[@]}"; do printf '  %s color-scheme = prefer-dark\n' "$path"; done
        printf 'This user preference is separate from the theme and remains selected after removal. Firefox must use System theme — auto to follow it.\n'
    fi
    if $REMOVE; then printf 'Removed files and earlier desktop preferences are not restored.\n'; fi
    if ((${#EXTRAS[@]})); then printf 'Personal app settings stay unchanged; select/include installed snippets in each app.\n'; fi
    printf '\n'
    while true; do
        menu_read 'Apply these changes? [y/N/p=preview/d=details]'
        case ${MENU_REPLY,,} in
            y|yes) return ;;
            p|preview) DRY_RUN=true; return ;;
            d|details) guided_extra_help ;;
            ''|n|no|0) printf 'Cancelled; no changes made.\n'; exit 0 ;;
            *) printf 'Enter y to apply, n to cancel, p to preview or d for setup details.\n' ;;
        esac
    done
}
