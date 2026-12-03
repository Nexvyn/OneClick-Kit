#!/usr/bin/env bash
# Debloat for Linux: turns off news, ads and crash/data sharing, removes a few
# preinstalled extras and stops welcome apps starting at login. Yes items run by
# default. Ask items are one numbered list: you pick the ones to apply. --auto and
# --dry-run keep them all.
# CUPS, Avahi, Bluetooth and ModemManager are never touched.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/../lib/common.sh"

usage() {
  printf '%s\n' 'Usage: debloat_linux.sh [--auto] [--dry-run]'
  printf '%s\n' '  --auto     skip Ask items (they stay as they are)'
  printf '%s\n' '  --dry-run  print what would change, change nothing'
}
parse_args "$@"

# Sets PICKS to the chosen numbers (1..count). Returns 1 and sets BAD_TOKEN when the text is not understood.
parse_picks() {
  local text="$1" count="$2" token from to n nums=""
  PICKS=()
  BAD_TOKEN=""
  text="${text#"${text%%[![:space:]]*}"}"
  text="${text%"${text##*[![:space:]]}"}"
  [[ -z "$text" ]] && return 0
  if [[ "${text,,}" == a || "${text,,}" == all ]]; then
    for ((n = 1; n <= count; n++)); do PICKS+=("$n"); done
    return 0
  fi
  set -f
  for token in ${text//,/ }; do
    if [[ $token =~ ^[0-9]{1,6}$ ]]; then
      from=$((10#$token)); to=$from
    elif [[ $token =~ ^([0-9]{1,6})-([0-9]{1,6})$ ]]; then
      from=$((10#${BASH_REMATCH[1]})); to=$((10#${BASH_REMATCH[2]}))
    else
      BAD_TOKEN="$token"; set +f; return 1
    fi
    if (( from < 1 || to > count || from > to )); then
      BAD_TOKEN="$token"; set +f; return 1
    fi
    for ((n = from; n <= to; n++)); do nums+=" $n"; done
  done
  set +f
  for n in $(printf '%s\n' $nums | sort -nu); do PICKS+=("$n"); done
  return 0
}

# Lists the Ask items found, then asks once. Sets CHOSEN_KEYS to the items the owner picked.
choose_ask_items() {
  local count=${#ask_keys[@]} i width num pad answer confirm picked_here
  printf '\n== Optional: you choose these ==\n'
  if (( count == 0 )); then
    info 'Nothing optional found.'
    return 0
  fi
  width=${#count}
  for ((i = 0; i < count; i++)); do
    printf -v num '%*d' "$width" $((i + 1))
    printf -v pad '%*s' $((3 + width)) ''
    printf '   %s. %s\n' "$num" "${ask_labels[$i]}"
    printf '%sfound: %s\n' "$pad" "${ask_found[$i]}"
  done
  if (( DRY_RUN )); then
    info 'When you run it, you type the numbers you want (for example 1 4 7), A for all, or Enter to keep everything.'
    return 0
  fi
  if (( AUTO )) || [[ ! -t 0 ]]; then
    info 'kept all optional items (no console to ask)'
    return 0
  fi
  while true; do
    answer=""
    read -rp "Type the numbers to remove or turn off (for example 1 4 7), A for all, or press Enter to keep everything: " answer || answer=""
    if ! parse_picks "$answer" "$count"; then
      info "Not understood: $BAD_TOKEN. Try again."
      continue
    fi
    if (( ${#PICKS[@]} == 0 )); then
      info 'kept all optional items'
      return 0
    fi
    info 'You picked:'
    for num in "${PICKS[@]}"; do info "  ${ask_labels[$((num - 1))]}"; done
    confirm=""
    read -rp "Is this right? [Y/n] " confirm || confirm=""
    case "${confirm,,}" in n|no) continue ;; esac
    break
  done
  CHOSEN_KEYS=()
  for ((i = 0; i < count; i++)); do
    picked_here=0
    for num in "${PICKS[@]}"; do
      if [[ $num -eq $((i + 1)) ]]; then picked_here=1; fi
    done
    if (( picked_here )); then
      CHOSEN_KEYS+=("${ask_keys[$i]}")
      info "picked: ${ask_labels[$i]}"
    else
      info "kept: ${ask_labels[$i]}"
    fi
  done
}

ask_is_chosen() {
  local key
  for key in ${CHOSEN_KEYS[@]+"${CHOSEN_KEYS[@]}"}; do
    [[ $key == "$1" ]] && return 0
  done
  return 1
}

pkg_installed() {
  case "$(detect_pm)" in
    apt) dpkg -s "$1" >/dev/null 2>&1 ;;
    dnf|zypper) rpm -q "$1" >/dev/null 2>&1 ;;
    pacman) pacman -Q "$1" >/dev/null 2>&1 ;;
    *) return 1 ;;
  esac
}

remove_packages() {
  case "$(detect_pm)" in
    apt) as_root apt-get remove -y "$@" ;;
    dnf) as_root dnf remove -y "$@" ;;
    pacman) as_root pacman -R --noconfirm "$@" ;;
    zypper) as_root zypper --non-interactive remove "$@" ;;
    *) return 1 ;;
  esac
}

# [1/8] Ubuntu APT news and Pro ads
step 1 8 "Ubuntu APT news and Pro ads"
if have pro; then
  as_root pro config set apt_news=false || fail "could not turn off APT news"
else
  info "Ubuntu Pro tool not found, skipped"
fi

# [2/8] MOTD news at login
step 2 8 "MOTD news at login"
motd=/etc/default/motd-news
if [[ ! -f "$motd" ]]; then
  info "$motd not found, skipped"
elif grep -q '^ENABLED=0' "$motd"; then
  info "MOTD news already off"
elif grep -q '^ENABLED=' "$motd"; then
  as_root sed -i 's/^ENABLED=.*/ENABLED=0/' "$motd" || fail "could not change $motd"
else
  info "No ENABLED line in $motd, skipped"
fi

# [3/8] Ubuntu data sharing (Insights and Report)
step 3 8 "Ubuntu data sharing (Insights and Report)"
if have ubuntu-report; then
  run ubuntu-report -f send no || fail "ubuntu-report could not opt out"
fi
if have ubuntu-insights; then
  run ubuntu-insights consent -s=false || fail "ubuntu-insights could not opt out"
fi
if ! have ubuntu-report && ! have ubuntu-insights; then
  info "No Ubuntu data-sharing tool found, skipped"
fi

# [4/8] Popularity Contest
step 4 8 "Popularity Contest"
if have dpkg && pkg_installed popularity-contest; then
  as_root apt-get remove -y popularity-contest || fail "could not remove popularity-contest"
else
  info "popularity-contest not installed, skipped"
fi

# Ask items found on this system, then one numbered list (before steps 5 and 6 act on them).
ask_keys=()
ask_labels=()
ask_found=()
CHOSEN_KEYS=()
if [[ -f /etc/default/apport ]]; then
  ask_keys+=(apport)
  ask_labels+=("Apport crash-report popups")
  ask_found+=("/etc/default/apport")
fi
if have abrt-auto-reporting; then
  ask_keys+=(abrt)
  ask_labels+=("ABRT automatic crash reporting")
  ask_found+=("abrt-auto-reporting")
fi
games=()
for pkg in aisleriot gnome-mines gnome-sudoku gnome-mahjongg kmines kpat; do
  if pkg_installed "$pkg"; then games+=("$pkg"); fi
done
if [[ ${#games[@]} -gt 0 ]]; then
  ask_keys+=(games)
  ask_labels+=("Preinstalled games")
  ask_found+=("${games[*]}")
fi
choose_ask_items

# [5/8] Crash-report popups (Ask)
step 5 8 "Crash-report popups"
if [[ -f /etc/default/apport ]]; then
  if ask_is_chosen apport; then
    as_root systemctl disable --now apport || fail "could not disable apport"
    as_root sed -i 's/^enabled=.*/enabled=0/' /etc/default/apport || fail "could not change /etc/default/apport"
  fi
else
  info "Apport not found, skipped"
fi
if have abrt-auto-reporting && ask_is_chosen abrt; then
  as_root abrt-auto-reporting disabled || fail "could not turn off ABRT reporting"
fi

# [6/8] Preinstalled games (Ask)
step 6 8 "Preinstalled games"
if [[ ${#games[@]} -eq 0 ]]; then
  info "No preinstalled games found, skipped"
elif ask_is_chosen games; then
  remove_packages "${games[@]}" || fail "could not remove the preinstalled games"
fi

# [7/8] Welcome apps at login (turned off, app kept)
step 7 8 "Welcome apps at login (turned off, app kept)"
found_welcome=0
for name in mintwelcome manjaro-hello welcome eos-welcome zorin-welcome; do
  src="/etc/xdg/autostart/$name.desktop"
  dst="$HOME/.config/autostart/$name.desktop"
  if [[ ! -f "$src" ]]; then continue; fi
  found_welcome=1
  if [[ -f "$dst" ]] && grep -q '^Hidden=true' "$dst"; then
    info "$name autostart already off"
    continue
  fi
  if [[ $DRY_RUN -eq 1 ]]; then
    info "[dry run] would turn off autostart for $name"
    continue
  fi
  mkdir -p "$HOME/.config/autostart" || { fail "could not create ~/.config/autostart"; break; }
  if sed -e '/^Hidden=/d' -e '/^\[Desktop Entry\]/a Hidden=true' "$src" > "$dst"; then
    info "turned off autostart for $name (the app stays installed)"
  else
    fail "could not write $dst"
  fi
done
if [[ $found_welcome -eq 0 ]]; then info "No welcome app autostart found, skipped"; fi

# [8/8] Summary
step 8 8 "Done"
if [[ $DRY_RUN -eq 1 ]]; then
  info 'Dry run finished. Nothing was changed.'
else
  info 'Debloat finished. Ask items you kept are unchanged. Restart the session to see the login changes.'
fi
exit "$RESULT"
