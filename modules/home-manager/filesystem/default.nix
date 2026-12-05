{ lib, pkgs, ...}:
{
  home.activation.createDevDir = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    	mkdir -p "$HOME/dev/personal"
    	mkdir -p "$HOME/dev/work"
    	mkdir -p "$HOME/dev/third_party"
  '';

  # Non-fatal: the Rex pod runs activation on every start, and a failed clone
  # shouldn't take the rest of the home config down with it.
  home.activation.cloneDotfiles = lib.hm.dag.entryAfter [ "createDevDir" ] ''
    if [ ! -d "$HOME/dev/personal/.nix" ]; then
      ${pkgs.git}/bin/git clone https://github.com/Fomiller/.nix.git "$HOME/dev/personal/.nix" \
        || echo "cloneDotfiles: clone failed, ~/.claude links will stay broken until it succeeds" >&2
    fi
  '';

  home.activation.cloneNeovimConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ ! -d "$HOME/.config/nvim" ]; then
      ${pkgs.git}/bin/git clone https://github.com/Fomiller/nvim.git "$HOME/.config/nvim"
    fi
  '';
}
