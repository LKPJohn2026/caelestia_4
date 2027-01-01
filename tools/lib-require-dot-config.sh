# shellcheck shell=bash
# caelestia4: sourced by the tools that install into the config. The desktop's own files look in ~/.config (Hyprland's Lua
# config, hyprlock's includes): anywhere else it wouldn't start, or a tool would stop halfway.
if [[ -n "${XDG_CONFIG_HOME:-}" && "$(realpath -m -- "$XDG_CONFIG_HOME")" != "$(realpath -m -- "$HOME/.config")" ]]; then
  echo "XDG_CONFIG_HOME is $XDG_CONFIG_HOME: this desktop only works with its config in ~/.config. Nothing was changed." >&2
  echo "Unset it for this command and for the session (or make it point at ~/.config), then run this again." >&2
  exit 1
fi

# refuse_linked_config <clone>: says what to do and returns 1 when a folder the install replaces is a link. The copy would
# follow it and delete the files behind it, in a dotfiles repository say, and the backup would hold only the link. The link
# isn't replaced by a folder either: that would quietly cut such a repository off from the live config.
# ~/.config or ~/.config/quickshell as a link is fine (the folder replaced is a real one behind it, so its files are in
# the backup), and so is a link to the same folder of the clone itself, where there is nothing to replace.
# It also stops at a link to a folder that's gone (a repository that moved, a disk that isn't mounted) where the copy
# would stop half way: the folder is the person's to bring back, and a default one in its place would hide that it's missing
refuse_linked_config() {
  local cfg="${XDG_CONFIG_HOME:-$HOME/.config}" dir links=() gone=()
  for dir in hypr quickshell/ii matugen; do
    if [[ -L "$cfg/$dir" && ! "$cfg/$dir" -ef "$1/dots/.config/$dir" ]]; then links+=("$cfg/$dir"); fi
  done
  for dir in quickshell hypr/custom; do
    if [[ -L "$cfg/$dir" && ! -d "$cfg/$dir" ]]; then gone+=("$cfg/$dir"); fi
  done
  ((${#links[@]} + ${#gone[@]})) || return 0
  {
    if ((${#links[@]})); then
      echo "This install replaces these folders, and they are links:"
      for dir in "${links[@]}"; do echo "  $dir -> $(realpath -m -- "$dir")"; done
      echo "Going on would delete your files behind them, so it stopped. No config was changed."
      echo "Take each link away (rm LINK, without a slash at the end; or stow -D PACKAGE), which leaves the files where they"
      echo "are, then run this again: it makes a real folder there. Your own Hyprland settings go in ~/.config/hypr/custom/,"
      echo "which every install keeps and which may be a link."
    fi
    if ((${#gone[@]})); then
      echo "These links lead to a folder that isn't there, so this install stopped. No config was changed."
      for dir in "${gone[@]}"; do echo "  $dir -> $(realpath -m -- "$dir")"; done
      echo "Bring the folder back (or point the link at where it is now), or take the link away (rm LINK) to get a new one,"
      echo "then run this again."
    fi
  } >&2
  return 1
}
