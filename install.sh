#!/bin/sh
# install.sh — install the agentic-sdlc program on a person's yes, then
# bootstrap the current repository with it (PRD-17, docs/specs/distribution.md
# R6 to R11, ADR-0050).
#
# Run it from a new, empty git repository — the project-to-be:
#
#   sh install.sh [bootstrap.sh's options] [name [description]]
#
# It detects the platform, asks GitHub for the newest release, and prints the
# platform, the release, the file it will download and the install directory.
# Then it reads one answer from standard input and downloads nothing unless
# that answer is exactly `yes`. On a yes it downloads the platform's file and
# the release's SHA256SUMS with curl over HTTPS, checks the file against its
# line there, installs it as $HOME/.local/bin/agentic-sdlc and runs
# `agentic-sdlc bootstrap` with this script's arguments, unchanged. A checksum
# that does not match deletes the download and installs nothing.
#
# Exit: 0 installed and bootstrapped; 1 refused (no yes, an unsupported
# platform, a checksum mismatch, a failed download); otherwise bootstrap's own.
#
# Kit-only: bootstrap.sh's KIT_ONLY list deletes it from a stamped project.

set -u

REPO='agranado2k/agentic-sdlc'
LATEST_API="https://api.github.com/repos/$REPO/releases/latest"
DOWNLOAD="https://github.com/$REPO/releases/download"
PLATFORMS='linux-x86_64 linux-aarch64 macos-x86_64 macos-aarch64'
INSTALL_DIR="${HOME:?install.sh needs HOME set}/.local/bin"
PROGRAM='agentic-sdlc'

say() { printf '%s\n' "$*"; }
die() {
	printf 'install.sh: %s\n' "$*" >&2
	exit 1
}

# fetch <url> <out> — one HTTPS download with curl, failing on an HTTP error.
fetch() {
	curl -fsSL --proto '=https' --tlsv1.2 -o "$2" "$1"
}

# platform — this machine's platform in the release's names, or nothing.
platform() {
	case "$(uname -s)" in
	Linux) _os=linux ;;
	Darwin) _os=macos ;;
	*) return 0 ;;
	esac
	case "$(uname -m)" in
	x86_64 | amd64) _arch=x86_64 ;;
	aarch64 | arm64) _arch=aarch64 ;;
	*) return 0 ;;
	esac
	say "$_os-$_arch"
}

# newest_tag — the newest release's tag, from the API's "tag_name"; nothing on
# a failed query. Release metadata only: no file of the release is fetched.
newest_tag() {
	curl -fsSL --proto '=https' --tlsv1.2 -H 'Accept: application/vnd.github+json' "$LATEST_API" 2>/dev/null |
		sed -n 's/^[[:space:]]*"tag_name":[[:space:]]*"\(v[0-9][0-9.]*[0-9]\)".*/\1/p' | head -1
}

# sha256 <file> — the file's SHA-256, hex; nothing when no tool computes one.
sha256() {
	if command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" | cut -d' ' -f1
	elif command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" | cut -d' ' -f1
	fi
}

# on_path <dir> — the directory is one of PATH's entries.
on_path() {
	case ":$PATH:" in
	*":$1:"* | *":$1/:"*) return 0 ;;
	esac
	return 1
}

PLATFORM=$(platform)
TAG=$(newest_tag)

if [ -z "$PLATFORM" ]; then
	{
		say "install.sh: this platform, $(uname -s) $(uname -m), has no published agentic-sdlc program."
		say "The supported platforms:"
		for p in $PLATFORMS; do say "  $p"; done
		say "Build it from source instead, with Rust's cargo:"
		say "  cargo install --git https://github.com/$REPO --tag ${TAG:-<release tag>} $PROGRAM"
	} >&2
	exit 1
fi
[ -n "$TAG" ] || die "could not resolve the newest release from $LATEST_API — check the network and run it again."

FILE="$PROGRAM-$PLATFORM"
say "install.sh will install the agentic-sdlc program:"
say "  platform:          $PLATFORM"
say "  release:           $TAG"
say "  file:              $DOWNLOAD/$TAG/$FILE"
say "  checked against:   $DOWNLOAD/$TAG/SHA256SUMS"
say "  install directory: $INSTALL_DIR"
say "Then it runs '$PROGRAM bootstrap' in $(pwd)."
printf 'Answer yes to download and install, anything else to stop: '

answer=''
IFS= read -r answer || :
printf '\n'
if [ "$answer" != yes ]; then
	say "install.sh: no yes given — nothing downloaded, nothing installed." >&2
	exit 1
fi

WORK=$(mktemp -d "${TMPDIR:-/tmp}/agentic-sdlc-install.XXXXXX") || die "could not make a download directory"
trap 'rm -rf "$WORK"' EXIT
trap 'exit 1' HUP INT TERM

fetch "$DOWNLOAD/$TAG/$FILE" "$WORK/$FILE" || die "could not download $FILE from $DOWNLOAD/$TAG — nothing installed."
fetch "$DOWNLOAD/$TAG/SHA256SUMS" "$WORK/SHA256SUMS" || die "could not download SHA256SUMS from $DOWNLOAD/$TAG — nothing installed."

want=$(sed -n "s/^\([0-9a-fA-F]\{64\}\)[[:space:]][[:space:]*]*$FILE\$/\1/p" "$WORK/SHA256SUMS" | head -1)
got=$(sha256 "$WORK/$FILE")
[ -n "$got" ] || die "no sha256sum or shasum to check $FILE with — nothing installed."
if [ -z "$want" ] || [ "$(printf '%s' "$want" | tr 'A-F' 'a-f')" != "$got" ]; then
	rm -f "$WORK/$FILE"
	die "the checksum of $FILE does not match its line in SHA256SUMS — download deleted, nothing installed."
fi

mkdir -p "$INSTALL_DIR" || die "could not create $INSTALL_DIR"
chmod 755 "$WORK/$FILE"
mv -f "$WORK/$FILE" "$INSTALL_DIR/$PROGRAM" || die "could not install $INSTALL_DIR/$PROGRAM"
say "Installed $INSTALL_DIR/$PROGRAM ($TAG, $PLATFORM)."

"$INSTALL_DIR/$PROGRAM" bootstrap "$@"
rc=$?

if ! on_path "$INSTALL_DIR"; then
	say ""
	say "$INSTALL_DIR is not on your PATH. Add it with this line, in your shell's profile:"
	say "  export PATH=\"$INSTALL_DIR:\$PATH\""
fi
exit "$rc"
