#!/usr/bin/env bash
# Debloat for Linux: turns off news, ads and crash/data sharing, removes a few
# preinstalled extras and stops welcome apps starting at login. Every item found
# is in one numbered list. Yes items start ticked, Ask items start unticked. You
# switch items by number. --auto and --dry-run use the defaults and ask nothing.
# CUPS, Avahi, Bluetooth and ModemManager are never touched.
set -uo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
. "$SCRIPT_DIR/../lib/common.sh"

usage() {
  printf '%s\n' 'Usage: debloat_linux.sh [--auto] [--dry-run]'
  printf '%s\n' '  --auto     ask nothing: use the default choices (Yes items on, Ask items off)'
  printf '%s\n' '  --dry-run  show the list with the defaults, change nothing'
}
parse_args "$@"

# Sets PICKS to the numbers (1..count) typed as numbers and ranges (3, 1-2, 1,4).
# Returns 1 and sets BAD_TOKEN when a token is not understood.
parse_picks() {
  local text="$1" count="$2" token from to n nums=""
  PICKS=()
  BAD_TOKEN=""
  text="${text#"${text%%[![:space:]]*}"}"
  text="${text%"${text##*[![:space:]]}"}"
  [[ -z "$text" ]] && return 0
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

# Items found on this system (read only). Parallel arrays: key, label, what was found,
# default (1 = Yes, starts on; 0 = Ask, starts off) and the current on/off state.
item_keys=()
item_labels=()
item_found=()
item_default=()
item_on=()
games=()
welcome_names=()

add_item() {
  # add_item KEY DEFAULT LABEL FOUND
  item_keys+=("$1")
  item_default+=("$2")
  item_labels+=("$3")
  item_found+=("$4")
}

find_items() {
  if have pro; then
    add_item apt-news 1 "Ubuntu APT news and Pro ads" "Ubuntu Pro tool (pro config)"
  fi
  if [[ -f /etc/default/motd-news ]] && grep -q '^ENABLED=' /etc/default/motd-news && ! grep -q '^ENABLED=0' /etc/default/motd-news; then
    add_item motd-news 1 "MOTD news at login" "/etc/default/motd-news"
  fi
  if have ubuntu-report || have ubuntu-insights; then
    add_item ubuntu-data 1 "Ubuntu Insights / Ubuntu Report data sharing" "ubuntu-report or ubuntu-insights"
  fi
  if have dpkg && pkg_installed popularity-contest; then
    add_item popularity-contest 1 "Popularity Contest" "popularity-contest package"
  fi
  local name src dst
  for name in mintwelcome manjaro-hello welcome eos-welcome zorin-welcome; do
    src="/etc/xdg/autostart/$name.desktop"
    dst="$HOME/.config/autostart/$name.desktop"
    if [[ ! -f "$src" ]]; then continue; fi
    if [[ -f "$dst" ]] && grep -q '^Hidden=true' "$dst"; then continue; fi
    welcome_names+=("$name")
  done
  if [[ ${#welcome_names[@]} -gt 0 ]]; then
    add_item welcome-autostart 1 "Welcome apps at login (turned off, app kept)" "${welcome_names[*]}"
  fi
  if [[ -f /etc/default/apport ]]; then
    add_item apport 0 "Apport crash-report popups" "/etc/default/apport"
  fi
  if have abrt-auto-reporting; then
    add_item abrt 0 "ABRT automatic crash reporting" "abrt-auto-reporting"
  fi
  local pkg
  for pkg in aisleriot gnome-mines gnome-sudoku gnome-mahjongg kmines kpat; do
    if pkg_installed "$pkg"; then games+=("$pkg"); fi
  done
  if [[ ${#games[@]} -gt 0 ]]; then
    add_item games 0 "Preinstalled games" "${games[*]}"
  fi
}

# Echoes the index of an item key. Returns 1 when the key is not in the list.
item_index() {
  local i
  for ((i = 0; i < ${#item_keys[@]}; i++)); do
    if [[ ${item_keys[$i]} == "$1" ]]; then echo "$i"; return 0; fi
  done
  return 1
}

# Echoes on, off, or none (the item was not found on this system).
item_state() {
  local i
  if ! i=$(item_index "$1"); then echo none; return 0; fi
  if (( item_on[i] )); then echo on; else echo off; fi
}

count_on() {
  local n=0 i
  for ((i = 0; i < ${#item_on[@]}; i++)); do
    if (( item_on[i] )); then n=$((n + 1)); fi
  done
  echo "$n"
}

# Prints the numbered list. [x] = will be done, [ ] = kept.
show_items() {
  local count=${#item_keys[@]} i width num mark pad
  printf '\n== Choose what to remove or turn off ==\n'
  info '[x] = will be done.  [ ] = kept.'
  width=${#count}
  printf -v pad '%*s' $((9 + width)) ''
  for ((i = 0; i < count; i++)); do
    printf -v num '%*d' "$width" $((i + 1))
    mark='[ ]'
    if (( item_on[i] )); then mark='[x]'; fi
    printf '   %s. %s %s\n' "$num" "$mark" "${item_labels[$i]}"
    printf '%sfound: %s\n' "$pad" "${item_found[$i]}"
  done
}

# Applies one typed answer: A = all on, N = all off, numbers and ranges switch items.
# Returns 1 and sets BAD_TOKEN when the answer is not understood.
apply_answer() {
  local text="$1" count=${#item_keys[@]} i num
  text="${text#"${text%%[![:space:]]*}"}"
  text="${text%"${text##*[![:space:]]}"}"
  case "${text,,}" in
    a|all) for ((i = 0; i < count; i++)); do item_on[i]=1; done; return 0 ;;
    n|none) for ((i = 0; i < count; i++)); do item_on[i]=0; done; return 0 ;;
  esac
  parse_picks "$text" "$count" || return 1
  for num in ${PICKS[@]+"${PICKS[@]}"}; do
    i=$((num - 1))
    item_on[i]=$((1 - item_on[i]))
  done
  return 0
}

# Shows the list and lets the owner switch items. Sets item_on. Dry run and --auto keep the defaults.
choose_items() {
  local count=${#item_keys[@]} i answer confirm on_count
  if (( count == 0 )); then
    info 'Nothing to choose: nothing was found.'
    return 0
  fi
  for ((i = 0; i < count; i++)); do item_on[i]=${item_default[$i]}; done
  show_items
  if (( DRY_RUN )); then
    info 'When you run it, you switch items on or off by number, then press Enter.'
    return 0
  fi
  if (( AUTO )) || [[ ! -t 0 ]]; then
    info 'Using the default choices (no console to ask).'
    info "Will do $(count_on) of $count items."
    return 0
  fi
  while true; do
    answer=""
    read -rp "Type numbers to switch items on or off (for example 3 7 10-12), A = all on, N = all off, Enter = go with the list as shown: " answer || answer=""
    if [[ -z "${answer//[[:space:]]/}" ]]; then
      on_count=$(count_on)
      if (( on_count == 0 )); then
        info 'Nothing picked. Nothing will be changed.'
        return 0
      fi
      info "Will do $on_count of $count items."
      confirm=""
      read -rp "Go ahead? [Y/n] " confirm || confirm=""
      case "${confirm,,}" in n|no) continue ;; esac
      return 0
    fi
    if ! apply_answer "$answer"; then
      info "Not understood: $BAD_TOKEN. Try again."
      continue
    fi
    show_items
  done
}

find_items
choose_items

# [1/8] Ubuntu APT news and Pro ads
step 1 8 "Ubuntu APT news and Pro ads"
case "$(item_state apt-news)" in
  on) as_root pro config set apt_news=false || fail "could not turn off APT news" ;;
  off) info "kept (not chosen)" ;;
  *) info "Ubuntu Pro tool not found, skipped" ;;
esac

# [2/8] MOTD news at login
step 2 8 "MOTD news at login"
case "$(item_state motd-news)" in
  on) as_root sed -i 's/^ENABLED=.*/ENABLED=0/' /etc/default/motd-news || fail "could not change /etc/default/motd-news" ;;
  off) info "kept (not chosen)" ;;
  *) info "MOTD news already off or not set, skipped" ;;
esac

# [3/8] Ubuntu data sharing (Insights and Report)
step 3 8 "Ubuntu data sharing (Insights and Report)"
case "$(item_state ubuntu-data)" in
  on)
    if have ubuntu-report; then
      run ubuntu-report -f send no || fail "ubuntu-report could not opt out"
    fi
    if have ubuntu-insights; then
      run ubuntu-insights consent -s=false || fail "ubuntu-insights could not opt out"
    fi
    ;;
  off) info "kept (not chosen)" ;;
  *) info "No Ubuntu data-sharing tool found, skipped" ;;
esac

# [4/8] Popularity Contest
step 4 8 "Popularity Contest"
case "$(item_state popularity-contest)" in
  on) as_root apt-get remove -y popularity-contest || fail "could not remove popularity-contest" ;;
  off) info "kept (not chosen)" ;;
  *) info "popularity-contest not installed, skipped" ;;
esac

# [5/8] Crash-report popups (Ask)
step 5 8 "Crash-report popups"
case "$(item_state apport)" in
  on)
    as_root systemctl disable --now apport || fail "could not disable apport"
    as_root sed -i 's/^enabled=.*/enabled=0/' /etc/default/apport || fail "could not change /etc/default/apport"
    ;;
  off) info "Apport kept (not chosen)" ;;
  *) info "Apport not found, skipped" ;;
esac
case "$(item_state abrt)" in
  on) as_root abrt-auto-reporting disabled || fail "could not turn off ABRT reporting" ;;
  off) info "ABRT kept (not chosen)" ;;
  *) info "ABRT not found, skipped" ;;
esac

# [6/8] Preinstalled games (Ask)
step 6 8 "Preinstalled games"
case "$(item_state games)" in
  on) remove_packages "${games[@]}" || fail "could not remove the preinstalled games" ;;
  off) info "kept (not chosen)" ;;
  *) info "No preinstalled games found, skipped" ;;
esac

# [7/8] Welcome apps at login (turned off, app kept)
step 7 8 "Welcome apps at login (turned off, app kept)"
case "$(item_state welcome-autostart)" in
  on)
    for name in "${welcome_names[@]}"; do
      src="/etc/xdg/autostart/$name.desktop"
      dst="$HOME/.config/autostart/$name.desktop"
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
    ;;
  off) info "kept (not chosen)" ;;
  *) info "No welcome app autostart found, skipped" ;;
esac

# [8/8] Summary
step 8 8 "Done"
if [[ $DRY_RUN -eq 1 ]]; then
  info 'Dry run finished. Nothing was changed.'
else
  info 'Debloat finished. Items you kept are unchanged. Restart the session to see the login changes.'
fi
exit "$RESULT"
