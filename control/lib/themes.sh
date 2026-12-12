# Part of OmaControl. Sourced by bin/omacontrol; not run on its own.

# --------------------------------------------------------------------- themes
#
# The pictures, not the names. A theme is a look, and a list of twenty-five
# words is the one description of a look that helps nobody.
#
# Which picture stands for a theme is Omarchy's own rule, lifted from
# `omarchy-theme-switcher`: a preview file at the theme's root, in any of the
# formats it accepts, and failing that the first of its backgrounds. A second
# rule here would show a different picture for the same theme in two places.
theme_preview() {
  local dir=$1 name

  for name in preview.png preview.jpg preview.jpeg preview.webp preview.gif preview.bmp; do
    local found
    found=$(find -L "$dir" -maxdepth 1 -type f -iname "$name" -print -quit 2>/dev/null)
    [[ -n $found ]] && { printf '%s\n' "$found"; return; }
  done

  [[ -d $dir/backgrounds ]] || return
  find -L "$dir/backgrounds" -maxdepth 1 -type f \
    \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' \
       -o -iname '*.bmp' -o -iname '*.webp' \) 2>/dev/null | sort | head -n1
}

# `omarchy-theme-list` prints display names — "Catppuccin Latte" — while every
# path is the slug the directory is actually called. The list command builds
# one from the other with a sed; this is that transformation run backwards.
theme_slug() {
  printf '%s\n' "${1,,}" | tr ' ' '-'
}

# Both homes of a theme, user first. `omarchy-theme-dir` answers with one or
# the other, and on this machine the user's copy of Catppuccin holds a single
# neovim.lua — a partial override — so asking it alone finds a theme with no
# colours and no backgrounds. Everything here reads the pair.
theme_dirs() {
  local slug=$1
  [[ -d $HOME_DIR/.config/omarchy/themes/$slug ]] && printf '%s\n' "$HOME_DIR/.config/omarchy/themes/$slug"
  [[ -d ${OMARCHY_PATH:-/usr/share/omarchy}/themes/$slug ]] && printf '%s\n' "${OMARCHY_PATH:-/usr/share/omarchy}/themes/$slug"
  return 0
}

themes_list() {
  local current names name slug dir dirs preview rows=""
  current=$(capture omarchy-theme-current)
  # Read the whole list before looping. Commands run inside a `while read`
  # loop share its stdin and eat the rest of the list — which is why the first
  # version returned exactly one theme.
  names=$(capture omarchy-theme-list)

  while IFS= read -r name; do
    [[ -n $name ]] || continue
    slug=$(theme_slug "$name")
    dirs=$(theme_dirs "$slug")
    [[ -n $dirs ]] || continue

    preview=""
    local isTheme=false first=""
    while IFS= read -r dir; do
      [[ -n $dir ]] || continue
      [[ -z $first ]] && first=$dir
      [[ -f $dir/colors.toml ]] && isTheme=true
      [[ -z $preview ]] && preview=$(theme_preview "$dir")
    done <<<"$dirs"

    # A directory in the themes folder is not a theme unless it says what the
    # colours are; both folders collect other things.
    [[ $isTheme == true ]] || continue
    rows+="$name"$'\t'"$first"$'\t'"$preview"$'\n'
  done <<<"$names"

  jq -R -s -c --arg current "$current" --arg userPrefix "$HOME_DIR/.config/omarchy/themes/" 'split("\n")
    | map(select(length > 0) | split("\t")
      | { name: .[0], dir: .[1], preview: (.[2] // ""),
          userInstalled: (.[1] | startswith($userPrefix)),
          current: (.[0] == $current) })' <<<"$rows"
}

# Exactly the two places `omarchy-theme-bg-next` looks, in its order: the
# wallpapers you dropped in for this theme, then the theme's own. And the one
# in force is read off the symlink rather than matched by name —
# `omarchy-theme-bg-current` prints a prettified title, which is a string to
# show a person, not a key to compare paths against.
themes_backgrounds() {
  local scope="${1:-local}"
  local theme slug mine mine_slug theirs user_walls current
  theme=$(capture omarchy-theme-current)
  slug=$(theme_slug "$theme")
  mine="$HOME_DIR/.config/omarchy/backgrounds/$theme"
  mine_slug="$HOME_DIR/.config/omarchy/backgrounds/$slug"
  theirs="$HOME_DIR/.local/state/omarchy/current/theme/backgrounds"
  user_walls="$HOME_DIR/Pictures/Wallpapers"
  mkdir -p "$user_walls"
  current=$(readlink -f "$HOME_DIR/.local/state/omarchy/current/background" 2>/dev/null || true)

  local -a search_dirs=("$mine" "$mine_slug" "$theirs" "$user_walls")
  if [[ $scope == "all" ]]; then
    local d
    for d in "$HOME_DIR/.config/omarchy/backgrounds"/* "$HOME_DIR/.config/omarchy/themes"/*/backgrounds "${OMARCHY_PATH:-/usr/share/omarchy}/themes"/*/backgrounds; do
      [[ -d $d ]] && search_dirs+=("$d")
    done
  fi

  local -A seen_real=()
  local -A seen_base=()
  local rows="" f real_f base_f is_curr folder_name
  while IFS= read -r f; do
    [[ -n $f ]] || continue
    real_f=$(readlink -f "$f" 2>/dev/null || printf '%s' "$f")
    base_f=$(basename "$real_f")
    [[ -n ${seen_real[$real_f]:-} ]] && continue
    if [[ $scope != "all" && -n ${seen_base[$base_f]:-} ]]; then
      continue
    fi
    seen_real[$real_f]=1
    seen_base[$base_f]=1
    is_curr="false"
    [[ $real_f == "$current" || $f == "$current" ]] && is_curr="true"
    folder_name=$(basename "$(dirname "$f")")
    [[ $folder_name == "backgrounds" ]] && folder_name=$(basename "$(dirname "$(dirname "$f")")")
    rows+="$f"$'\t'"$is_curr"$'\t'"$folder_name"$'\n'
  done < <(
    find -L "${search_dirs[@]}" -maxdepth 1 -type f \
      \( -iname '*.jpg' -o -iname '*.jpeg' -o -iname '*.png' -o -iname '*.gif' \
         -o -iname '*.bmp' -o -iname '*.webp' \) 2>/dev/null
  )

  jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t"))
    | map({ path: .[0],
            title: (.[0] | split("/") | last | sub("\\.[^.]+$"; "")
                      | sub("^[0-9]+[-_ ]*"; "") | gsub("[-_]"; " ")
                      | split(" ") | map(select(length > 0)
                      | (.[0:1] | ascii_upcase) + .[1:]) | join(" ")),
            current: (.[1] == "true"),
            folder: .[2] })' <<<"$rows"
}

themes_open_folder() {
  local target="${1:-wallpapers}"
  local dir="$HOME_DIR/Pictures/Wallpapers"
  mkdir -p "$dir"
  case "$target" in
    wallpapers|all)
      dir="$HOME_DIR/Pictures/Wallpapers"
      ;;
    theme)
      if [[ -d "$HOME_DIR/.local/state/omarchy/current/theme/backgrounds" ]]; then
        dir=$(readlink -f "$HOME_DIR/.local/state/omarchy/current/theme/backgrounds" 2>/dev/null || printf '%s' "$HOME_DIR/.local/state/omarchy/current/theme/backgrounds")
      fi
      ;;
    omarchy)
      dir="$HOME_DIR/.config/omarchy/backgrounds"
      mkdir -p "$dir"
      ;;
  esac
  if command -v nautilus >/dev/null 2>&1; then
    setsid -f nautilus "$dir" >/dev/null 2>&1
  else
    setsid -f xdg-open "$dir" >/dev/null 2>&1
  fi
  jq -cn --arg dir "$dir" '{ok: true, dir: $dir}'
}

# ------------------------------------------------------------- unlock screens
#
# Plymouth, which Omarchy dresses from a theme: every theme that has one ships
# a `preview-unlock.png` beside its colours, and the shipped default has one
# under `default/plymouth`. So the same rule the Theme page follows applies
# here — the picture is the choice, and a list of names is the one description
# of a look that helps nobody.
#
# `omarchy-plymouth-switcher` builds exactly this list to hand to its own
# picker; it is read rather than run, since running it opens that picker.
unlock_list() {
  local current rows="" name dir preview
  current=$(capture omarchy-plymouth-current)
  [[ -n $current ]] || current=default

  preview="${OMARCHY_PATH:-/usr/share/omarchy}/default/plymouth/preview-unlock.png"
  [[ -f $preview ]] && rows+="default"$'\t'"Default"$'\t'"$preview"$'\n'

  while IFS= read -r name; do
    [[ -n $name ]] || continue
    while IFS= read -r dir; do
      [[ -n $dir ]] || continue
      [[ -f $dir/preview-unlock.png ]] || continue
      rows+="$name"$'\t'"$(theme_title "$name")"$'\t'"$dir/preview-unlock.png"$'\n'
      break
    done < <(theme_dirs "$name")
  done < <(capture omarchy-plymouth-list)

  jq -R -s -c --arg current "$current" 'split("\n")
    | map(select(length > 0) | split("\t")
      | { name: .[0], title: .[1], preview: .[2], current: (.[0] == $current) })' <<<"$rows"
}

# The slug back into words: plymouth deals in directory names, and the rest of
# this window shows a theme as "Tokyo Night".
theme_title() {
  printf '%s\n' "$1" | tr '-' ' ' \
    | awk '{ for (i = 1; i <= NF; i++) $i = toupper(substr($i, 1, 1)) substr($i, 2); print }'
}

# Setting it needs root — plymouth lives in /usr/share and the initramfs has to
# be rebuilt — so it goes to a terminal with its own password prompt and its
# own output, the way every other privileged flow in this window does. That is
# also exactly what the menu entry does.
unlock_set() {
  local name=${1:-}
  [[ -n $name ]] || die "no unlock screen given"
  if [[ $name == default ]]; then
    setsid -f omarchy-launch-floating-terminal-with-presentation \
      "omarchy-plymouth-reset" >/dev/null 2>&1
  else
    capture omarchy-plymouth-list | grep -qxF -- "$name" \
      || die "'$name' is not an unlock screen"
    setsid -f omarchy-launch-floating-terminal-with-presentation \
      "omarchy-plymouth-set-by-theme $(printf %q "$name")" >/dev/null 2>&1
  fi
}

# ------------------------------------------------------------- user themes
#
# A theme you can edit is a theme you own: `create` forks one into
# ~/.config/omarchy/themes/<slug>, the user half of the pair theme_dirs reads.
# Copied, never symlinked -- an Omarchy update rewrites the shipped copy, and a
# fork has to survive that. The source is the shipped copy when it exists (it is
# the complete one), else the user's own, which may already be a hand-made fork.
theme_create() {
  local name=${1:-} from=${2:-} slug src dest sys_src usr_src
  [[ -n $name ]] || die "no theme name given"
  slug=$(printf '%s' "${name,,}" | tr ' _' '--' | tr -cd 'a-z0-9-')
  slug=${slug##-}
  slug=${slug%%-}
  [[ -n $slug ]] || die "the theme name needs at least one letter or digit"
  dest="$HOME_DIR/.config/omarchy/themes/$slug"
  [[ -e $dest ]] && die "a theme named '$slug' already exists"

  if [[ -n $from ]]; then
    from=$(theme_slug "$from")
  else
    from=$(theme_slug "$(capture omarchy-theme-current)")
  fi
  [[ -n $from ]] || die "no source theme to copy; name one with --from"

  sys_src="${OMARCHY_PATH:-/usr/share/omarchy}/themes/$from"
  usr_src="$HOME_DIR/.config/omarchy/themes/$from"
  if [[ -d $sys_src ]]; then
    src=$sys_src
  elif [[ -d $usr_src ]]; then
    src=$usr_src
  else
    die "no theme named '$from'"
  fi

  mkdir -p "$dest" || die "could not create $dest"
  cp -a "$src/." "$dest/" || die "could not copy $src"
  jq -cn --arg name "$(theme_title "$slug")" --arg slug "$slug" \
    --arg dir "$dest" --arg from "$from" \
    '{ok: true, name: $name, slug: $slug, dir: $dir, from: $from}'
}

themes_cmd() {
  local action=${1:-}
  case $action in
    list) themes_list ;;
    set)
      [[ -n ${2:-} ]] || die "no theme given"
      local intro_toggle="$HOME_DIR/.local/state/omarchy/toggles/background-intros-off"
      local created_toggle=0
      if [[ ! -f $intro_toggle ]]; then
        mkdir -p "$(dirname "$intro_toggle")"
        touch "$intro_toggle"
        created_toggle=1
      fi
      local rc=0
      omarchy-theme-set "$2" >/dev/null 2>&1 || rc=$?
      [[ $created_toggle -eq 1 ]] && rm -f "$intro_toggle"
      [[ $rc -eq 0 ]] || die "could not apply theme '$2'" ;;
    install)
      [[ -n ${2:-} ]] || die "no git URL given"
      omarchy-theme-install "$2" >/dev/null 2>&1 || die "could not install theme from '$2'" ;;
    remove)
      [[ -n ${2:-} ]] || die "no theme given"
      omarchy-theme-remove "$2" >/dev/null 2>&1 || die "could not remove theme '$2'" ;;
    create)
      shift || true
      local cname=${1:-} cfrom=""
      shift || true
      while [[ $# -gt 0 ]]; do
        case $1 in
          --from) cfrom=${2:-}; shift 2 || shift ;;
          *) shift ;;
        esac
      done
      theme_create "$cname" "$cfrom" ;;
    unlock-list) unlock_list ;;
    unlock) shift; unlock_set "${1:-}" ;;
    backgrounds) shift || true; themes_backgrounds "${1:-local}" ;;
    bg-next)
      omarchy-theme-bg-next >/dev/null 2>&1 || die "could not cycle background" ;;
    bg)
      [[ -n ${2:-} ]] || die "no background given"
      [[ -f $2 ]] || die "no such image"
      local theme slug real_src dest_link
      theme=$(capture omarchy-theme-current)
      slug=$(theme_slug "$theme")
      if [[ -n $slug ]]; then
        mkdir -p "$HOME_DIR/.config/omarchy/backgrounds/$slug"
        real_src=$(readlink -f "$2" 2>/dev/null || printf '%s' "$2")
        dest_link="$HOME_DIR/.config/omarchy/backgrounds/$slug/$(basename "$real_src")"
        [[ -e $dest_link || -L $dest_link ]] || ln -s "$real_src" "$dest_link" 2>/dev/null || true
      fi
      omarchy-theme-bg-set "$2" >/dev/null 2>&1 || die "could not set the background" ;;
    open-folder)
      shift || true
      themes_open_folder "${1:-wallpapers}" ;;
    generate)
      shift || true
      "$HOME_DIR/.local/bin/omarchy-theme-generate" "$@" ;;
    online-search)
      shift || true
      "$HOME_DIR/.local/bin/omarchy-wallpapers-online" search "$@" ;;
    online-download)
      shift || true
      "$HOME_DIR/.local/bin/omarchy-wallpapers-online" download "$@" ;;
    branding-get)
      branding_state ;;
    branding-set)
      local kind=${2:-} text=${3:-}
      [[ $kind == screensaver || $kind == about ]] || die "expected screensaver or about"
      mkdir -p "$HOME_DIR/.config/omarchy/branding"
      printf '%s\n' "$text" > "$HOME_DIR/.config/omarchy/branding/$kind.txt" ;;
    screensaver-preview)
      setsid -f omarchy-launch-screensaver >/dev/null 2>&1 ;;
    *) die "unknown theme action '$action'" ;;
  esac
}
