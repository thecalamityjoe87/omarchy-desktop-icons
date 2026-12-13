#!/usr/bin/env bash
# Resolve theme icon names to real files, printing "<name>\t<path>" lines.
#
# Qt's theme lookup (Quickshell.iconPath / image://icon) picks a fixed-size
# PNG over the theme's scalable SVG, often the 16x16 one, which then gets
# upscaled and looks blurry on the desktop. This walks the same theme chain
# (Omarchy's icon set, then the Qt icon theme, what it inherits, then
# hicolor) and prefers an SVG, or
# else the largest PNG. A theme whose best match is a PNG under 48px only
# wins if no later theme has anything better.
#
# QtSvg misrenders many theme SVGs (masks, filters, nested clipPaths draw as
# black boxes or get cropped), so each chosen SVG is rasterized once with
# librsvg (rsvg-convert, the renderer GTK uses for the same icons) to a
# 256px PNG under the cache dir, and redone only when the source changes.
# Without rsvg-convert the SVG path is printed as-is, and
# application-x-executable, whose SVG QtSvg is known to break, takes the
# largest PNG instead.
#
# Usage: icon-index.sh <theme-or-empty> <icon-name>...
set -u

theme=${1:-}
shift
(( $# )) || exit 0

if [[ -z $theme ]]; then
  cfg="${XDG_CONFIG_HOME:-$HOME/.config}/qtengine/config.json"
  [[ -r $cfg ]] && theme=$(sed -n 's/.*"iconTheme"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$cfg" | head -n1)
fi
[[ -n $theme ]] || theme=$(gsettings get org.gnome.desktop.interface icon-theme 2>/dev/null | tr -d "'")
[[ -n $theme ]] || theme=hicolor

dirs=("$HOME/.icons" "${XDG_DATA_HOME:-$HOME/.local/share}/icons")
IFS=: read -ra xdg_dirs <<< "${XDG_DATA_DIRS:-/usr/local/share:/usr/share}"
for d in "${xdg_dirs[@]}"; do [[ -n $d ]] && dirs+=("$d/icons"); done
dirs+=("/usr/share/icons")

# Theme chain: the theme, then its Inherits= entries breadth-first, then hicolor.
chain=()
queue=("$theme")
while (( ${#queue[@]} )); do
  t=${queue[0]}
  queue=("${queue[@]:1}")
  [[ -z $t || " ${chain[*]} " == *" $t "* ]] && continue
  chain+=("$t")
  for b in "${dirs[@]}"; do
    if [[ -f $b/$t/index.theme ]]; then
      inherits=$(sed -n 's/^Inherits=//p' "$b/$t/index.theme" | head -n1)
      IFS=, read -ra more <<< "$inherits"
      queue+=("${more[@]}")
      break
    fi
  done
done
[[ " ${chain[*]} " == *" hicolor "* ]] || chain+=("hicolor")

# One find per theme directory, matching every requested name at once.
patterns=()
for n in "$@"; do
  (( ${#patterns[@]} )) && patterns+=(-o)
  patterns+=(-name "$n.svg" -o -name "$n.png")
done

no_rsvg=0
command -v rsvg-convert >/dev/null 2>&1 || no_rsvg=1
cache="${XDG_CACHE_HOME:-$HOME/.cache}/omarchy/desktop-icons/icons"

# Omarchy's icon set (Papercraft by default), drawn in the current theme's
# colors, comes before the GTK icon theme: it is what the rest of the desktop
# shows. Its templates live in $OMARCHY_PATH/icons/<set> and
# ~/.config/omarchy/icons/<set>; omarchy-theme-set-icons renders them here.
omarchy_icons="${XDG_STATE_HOME:-$HOME/.local/state}/omarchy/current/icons"

rank=1
{
[[ -d $omarchy_icons ]] && find -L "$omarchy_icons" -maxdepth 1 \( "${patterns[@]}" \) -print 2>/dev/null \
  | sed "s/^/0\t/"
for t in "${chain[@]}"; do
  seen=()
  for b in "${dirs[@]}"; do
    dir=$b/$t
    [[ -d $dir ]] || continue
    real=$(realpath -q "$dir") || continue
    [[ " ${seen[*]-} " == *" $real "* ]] && continue
    seen+=("$real")
    find -L "$dir" \( "${patterns[@]}" \) -not -path '*/symbolic/*' -print 2>/dev/null \
      | sed "s/^/$rank\t/"
  done
  rank=$((rank + 1))
done
} | awk -F '\t' -v no_rsvg="$no_rsvg" '
{
  rank = $1; path = $2
  name = path; sub(/^.*\//, "", name); is_svg = (name ~ /\.svg$/); sub(/\.[^.]+$/, "", name)
  if (is_svg && no_rsvg && name == "application-x-executable") next
  size = 0
  if (!is_svg) {
    if (match(path, /\/[0-9]+x[0-9]+(@[0-9]+)?\//)) size = substr(path, RSTART + 1) + 0
    else if (match(path, /\/[0-9]+\//)) size = substr(path, RSTART + 1) + 0
  }
  q = is_svg ? 100000 : size
  good = is_svg || size >= 48
  if (good && (!(name in grank) || rank < grank[name] || (rank == grank[name] && q > gq[name]))) {
    grank[name] = rank; gq[name] = q; gpath[name] = path
  }
  if (!(name in aq) || q > aq[name]) { aq[name] = q; apath[name] = path }
}
END {
  for (n in apath) print n "\t" ((n in gpath) ? gpath[n] : apath[n])
}' | while IFS=$'\t' read -r name path; do
  if [[ $no_rsvg == 0 && $path == *.svg ]]; then
    mkdir -p "$cache"
    out="$cache/$name-$(printf '%s' "$path" | md5sum | cut -c1-12).png"
    if [[ ! -s $out || $path -nt $out ]] \
        && rsvg-convert -w 256 -h 256 -a "$path" -o "$out.tmp" 2>/dev/null; then
      mv -f "$out.tmp" "$out"
    fi
    rm -f "$out.tmp"
    [[ -s $out ]] && path=$out
  fi
  printf '%s\t%s\n' "$name" "$path"
done
