# Sourced by Scripts/release.sh and Scripts/release-keys.sh: where things are, and how to read the release settings.

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
UPDATES_CONFIG="$ROOT/Configuration/Updates.xcconfig"
SIGNING_CONFIG="$ROOT/Configuration/Signing.xcconfig"
# Shared by every release, so that Sparkle's package is fetched once rather than once per release.
RELEASE_DERIVED_DATA="$ROOT/build/release/DerivedData"

# Xcode's tools are needed; the command line tools alone cannot build the app.
if [ -z "${DEVELOPER_DIR:-}" ] && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

die() {
  echo "error: $*" >&2
  exit 1
}

# One setting from an xcconfig file: `NAME = value`; empty when the value is.
xcconfig_value() {
  sed -n "s/^$2[[:space:]]*=[[:space:]]*//p" "$1" | head -1
}

config_value() {
  xcconfig_value "$UPDATES_CONFIG" "$1"
}

# The download site's repository: GLASSBAR_SITE_REPO when set, otherwise SITE_REPO_PATH beside this repository's
# main checkout, which a worktree finds through the repository's shared folder.
site_repo() {
  if [ -n "${GLASSBAR_SITE_REPO:-}" ]; then
    echo "$GLASSBAR_SITE_REPO"
    return
  fi
  local common
  common="$(git -C "$ROOT" rev-parse --path-format=absolute --git-common-dir)"
  echo "$(dirname "$(dirname "$common")")/$(config_value SITE_REPO_PATH)"
}

# A command-line tool that ships with Sparkle's package, such as sign_update; the package is fetched if needed.
sparkle_tool() {
  local tool="$RELEASE_DERIVED_DATA/SourcePackages/artifacts/sparkle/Sparkle/bin/$1"
  if [ ! -x "$tool" ]; then
    xcodebuild -project "$ROOT/GlassBar.xcodeproj" -scheme GlassBar -derivedDataPath "$RELEASE_DERIVED_DATA" \
      -resolvePackageDependencies >/dev/null || die "could not fetch Sparkle's package"
  fi
  [ -x "$tool" ] || die "Sparkle's $1 is not at $tool"
  echo "$tool"
}
