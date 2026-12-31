#!/usr/bin/env bash
# install.sh - install wgse-flow for the current user.
#
#   ./install.sh            copy the tool to ~/.wgse-flow (default) and verify it runs
#   ./install.sh --dir DIR  install into DIR instead
#   ./install.sh --system   additionally write a launcher into $(git --exec-path);
#                           usually needs administrator rights on Windows
#
# The verified install layout on Windows (see probe-windows.ps1) is: the directory that
# contains `git-wgse-flow` sits on PATH; git.exe then runs it as `git wgse-flow`.

set -euo pipefail
cd "$(dirname "$0")"

target="${WF_INSTALL_DIR:-$HOME/.wgse-flow}"
system=0
for a in "$@"; do
  case $a in
    --system) system=1 ;;
    --dir) echo "install.sh: --dir needs a value in the next argument (use --dir=DIR or WF_INSTALL_DIR)" >&2; exit 2 ;;
    --dir=*) target=${a#--dir=} ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "install.sh: unknown option '$a'" >&2; exit 2 ;;
  esac
done

mkdir -p "$target"
cp -f git-wgse-flow "$target/git-wgse-flow"
rm -rf "$target/lib" "$target/templates"
cp -r lib templates "$target/"
chmod +x "$target/git-wgse-flow"

echo "installed: $target"
# On Windows (Git Bash/MSYS) the directory has to reach PowerShell in Windows form, and
# the PATH edit must keep the registry value's REG_EXPAND_SZ kind: plain
# SetEnvironmentVariable('Path', ...) flattens it and loses %VAR% entries.
win_target=$target
if command -v cygpath >/dev/null 2>&1; then win_target=$(cygpath -w "$target"); fi
case ":$PATH:" in
  *":$target:"*) : ;;
  *)
    echo "NOTE: '$target' is not on your PATH yet. Add it, then run: git wgse-flow --version"
    echo "  PowerShell (User scope; open a NEW window afterwards):"
    echo "    \$k=[Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment',\$true); \$p=\$k.GetValue('Path','','DoNotExpandEnvironmentNames'); \$k.SetValue('Path',\"\$p;$win_target\",'ExpandString'); \$k.Close()"
    echo "  bash (~/.bashrc):  export PATH=\"\$HOME/.wgse-flow:\$PATH\""
    ;;
esac

if PATH="$target:$PATH" git wgse-flow --version >/dev/null 2>&1; then
  echo "verified: git wgse-flow --version runs (version $(PATH="$target:$PATH" git wgse-flow --version 2>/dev/null))"
else
  echo "ERROR: 'git wgse-flow --version' did not run with $target on PATH" >&2
  exit 1
fi

if [[ $system -eq 1 ]]; then
  exec_path="$(git --exec-path)"
  if printf '#!/usr/bin/env bash\nexec bash "%s/git-wgse-flow" "$@"\n' "$target" > "$exec_path/git-wgse-flow" 2>/dev/null; then
    chmod +x "$exec_path/git-wgse-flow"
    echo "system launcher written: $exec_path/git-wgse-flow"
  else
    echo "WARNING: could not write into $exec_path (needs admin); the PATH install above still works" >&2
  fi
fi
