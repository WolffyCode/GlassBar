#!/bin/bash
# Publishes a GlassBar release. docs/releasing.md explains every step in plain words.
#
#   Scripts/release.sh <version> [--dry-run [--ad-hoc]] [--deploy] [--notes FILE]
#
#   --dry-run  Builds, signs and packs into build/release/<version>/ and prints what a real run would publish.
#              Nothing is committed, tagged, pushed or uploaded, and the site repository is not touched; problems
#              that would stop a real run are reported as warnings instead.
#   --ad-hoc   With --dry-run only: signs ad hoc and skips the update signature, needing nothing from the keychain.
#   --deploy   After publishing, runs the site's deploy script (SITE_DEPLOY_SCRIPT) in the site repository.
#   --notes    Release notes to use instead of the commit subjects since the last release.
set -euo pipefail
source "$(dirname "$0")/release-common.sh"

usage() {
  sed -n '3,12p' "$0" | sed 's/^# \{0,1\}//'
  exit 2
}

VERSION=""
IS_DRY_RUN=0
IS_AD_HOC=0
DEPLOYS=0
NOTES_FILE=""
while [ $# -gt 0 ]; do
  case "$1" in
    --dry-run) IS_DRY_RUN=1 ;;
    --ad-hoc) IS_AD_HOC=1 ;;
    --deploy) DEPLOYS=1 ;;
    --notes) NOTES_FILE="${2:?--notes needs a file}"; shift ;;
    -h|--help) usage ;;
    -*) echo "unknown option $1" >&2; usage ;;
    *) [ -z "$VERSION" ] || usage; VERSION="$1" ;;
  esac
  shift
done
[ -n "$VERSION" ] || usage
if [ "$IS_AD_HOC" -eq 1 ] && [ "$IS_DRY_RUN" -eq 0 ]; then
  die "--ad-hoc is only for --dry-run: an ad hoc update would cost every user the Accessibility permission"
fi

TOOL="$ROOT/Scripts/release_tool.py"
OUT="$ROOT/build/release/$VERSION"
TAG="v$VERSION"
ZIP_NAME="GlassBar-$VERSION.zip"
WARNINGS=()

# A real run stops at the first problem; a dry run notes it and goes on, so that it shows everything at once.
problem() {
  if [ "$IS_DRY_RUN" -eq 1 ]; then
    WARNINGS+=("$1")
    echo "warning: $1" >&2
  else
    die "$1"
  fi
}

step() {
  echo "==> $*"
}

cd "$ROOT"

step "Checking that $VERSION can be released"
[ -z "$(git status --porcelain)" ] || problem "the working tree has uncommitted changes"
BRANCH="$(git rev-parse --abbrev-ref HEAD)"
[ "$BRANCH" = "main" ] || problem "releases are made from main, and this is $BRANCH"
CURRENT_VERSION="$(sed -n 's/^[[:space:]]*MARKETING_VERSION:[[:space:]]*"\{0,1\}\([^"]*\)"\{0,1\}[[:space:]]*$/\1/p' project.yml)"
CURRENT_BUILD="$(sed -n 's/^[[:space:]]*CURRENT_PROJECT_VERSION:[[:space:]]*"\{0,1\}\([0-9]*\)"\{0,1\}[[:space:]]*$/\1/p' project.yml)"
[ -n "$CURRENT_VERSION" ] && [ -n "$CURRENT_BUILD" ] || die "project.yml has no MARKETING_VERSION or CURRENT_PROJECT_VERSION"
LAST_TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
python3 "$TOOL" check-version "$VERSION" --current "$CURRENT_VERSION" --last-tag "$LAST_TAG"
if git rev-parse -q --verify "refs/tags/$TAG" >/dev/null; then
  problem "tag $TAG already exists"
fi
BUILD=$((CURRENT_BUILD + 1))
HOST="$(config_value UPDATE_SITE_HOST)"
APP_ID="$(config_value UPDATE_APP_ID)"
[ -n "$HOST" ] && [ -n "$APP_ID" ] || die "Configuration/Updates.xcconfig needs UPDATE_SITE_HOST and UPDATE_APP_ID"
[ -n "$(config_value SPARKLE_PUBLIC_KEY)" ] || problem "no update key in Configuration/Updates.xcconfig: run Scripts/release-keys.sh once"
SITE="$(site_repo)"
[ -d "$SITE" ] || problem "no site repository at $SITE (set SITE_REPO_PATH or GLASSBAR_SITE_REPO)"
if [ "$IS_DRY_RUN" -eq 0 ]; then
  command -v gh >/dev/null || die "the GitHub CLI (gh) is needed to upload the release"
  gh auth status >/dev/null 2>&1 || die "gh is not signed in: run gh auth login"
  command -v xcodegen >/dev/null || die "xcodegen is needed: brew install xcodegen"
fi

rm -rf "$OUT"
mkdir -p "$OUT"

# A real run writes the new version into project.yml before building, so that the commit describes the build. Until
# that commit is made, a failure puts project.yml and the generated project back.
if [ "$IS_DRY_RUN" -eq 0 ]; then
  step "Setting the version to $VERSION (build $BUILD) in project.yml"
  trap 'git checkout -- project.yml GlassBar.xcodeproj GlassBar/Info.plist 2>/dev/null || true' EXIT
  sed -i '' -e "s/^\([[:space:]]*MARKETING_VERSION:\).*/\1 \"$VERSION\"/" \
    -e "s/^\([[:space:]]*CURRENT_PROJECT_VERSION:\).*/\1 \"$BUILD\"/" project.yml
  xcodegen generate >/dev/null
fi

step "Building the Release configuration"
BUILD_SETTINGS=("MARKETING_VERSION=$VERSION" "CURRENT_PROJECT_VERSION=$BUILD")
if [ "$IS_AD_HOC" -eq 1 ]; then
  BUILD_SETTINGS+=("CODE_SIGN_IDENTITY=-")
else
  IDENTITY="$(xcconfig_value "$SIGNING_CONFIG" CODE_SIGN_IDENTITY)"
  security find-identity -v -p codesigning | grep -Fq "\"$IDENTITY\"" \
    || die "the signing identity '$IDENTITY' is missing: run Scripts/create-signing-identity.sh once"
fi
if ! xcodebuild -project GlassBar.xcodeproj -scheme GlassBar -configuration Release \
    -derivedDataPath "$RELEASE_DERIVED_DATA" "${BUILD_SETTINGS[@]}" build >"$OUT/build.log" 2>&1; then
  grep -E "error:|BUILD FAILED" "$OUT/build.log" | sort -u | cut -c1-240 >&2
  die "the build failed; the whole log is $OUT/build.log"
fi
APP="$OUT/GlassBar.app"
ditto "$RELEASE_DERIVED_DATA/Build/Products/Release/GlassBar.app" "$APP"

step "Checking the signatures"
if [ "$IS_AD_HOC" -eq 1 ]; then
  problem "signed ad hoc for this dry run; a release signed this way would lose the Accessibility permission"
else
  "$ROOT/Scripts/check-signing.sh" "$APP"
fi

step "Packing $ZIP_NAME"
ditto -c -k --sequesterRsrc --keepParent "$APP" "$OUT/$ZIP_NAME"
SHA256="$(shasum -a 256 "$OUT/$ZIP_NAME" | cut -d' ' -f1)"
SIZE="$(stat -f%z "$OUT/$ZIP_NAME")"
MINIMUM_OS="$(/usr/libexec/PlistBuddy -c 'Print :LSMinimumSystemVersion' "$APP/Contents/Info.plist")"

step "Signing the download for Sparkle"
if [ "$IS_AD_HOC" -eq 1 ]; then
  SIGNATURE="unsigned-dry-run"
else
  SIGN_OUTPUT="$("$(sparkle_tool sign_update)" "$OUT/$ZIP_NAME")"
  SIGNATURE="$(echo "$SIGN_OUTPUT" | sed -n 's/.*sparkle:edSignature="\([^"]*\)".*/\1/p')"
  [ -n "$SIGNATURE" ] || die "sign_update gave no signature: $SIGN_OUTPUT"
fi

step "Writing the release notes"
if [ -n "$NOTES_FILE" ]; then
  cp "$NOTES_FILE" "$OUT/notes.md"
else
  if [ -n "$LAST_TAG" ]; then
    git log --no-merges --pretty=format:%s "$LAST_TAG..HEAD" >"$OUT/commits.txt"
    python3 "$TOOL" notes --subjects "$OUT/commits.txt" --output "$OUT/notes.md"
  else
    : >"$OUT/commits.txt"
    python3 "$TOOL" notes --subjects "$OUT/commits.txt" --output "$OUT/notes.md" --first
  fi
fi

step "Preparing the site's files"
SITE_OUT="$OUT/site"
FEED="public/apps/$APP_ID/appcast.xml"
DOWNLOAD="downloads/$APP_ID/$ZIP_NAME"
CATALOGUE="data/apps.json"
mkdir -p "$SITE_OUT/$(dirname "$FEED")" "$SITE_OUT/public/$(dirname "$DOWNLOAD")" "$SITE_OUT/$(dirname "$CATALOGUE")"
cp "$OUT/$ZIP_NAME" "$SITE_OUT/public/$DOWNLOAD"
TODAY="$(date +%Y-%m-%d)"
python3 "$TOOL" appcast --existing "$SITE/$FEED" --output "$SITE_OUT/$FEED" --title GlassBar \
  --version "$VERSION" --build "$BUILD" --date "$TODAY" --url "https://$HOST/$DOWNLOAD" --length "$SIZE" \
  --signature "$SIGNATURE" --minimum-os "$MINIMUM_OS" --notes "$OUT/notes.md"
python3 "$TOOL" apps-json --existing "$SITE/$CATALOGUE" --output "$SITE_OUT/$CATALOGUE" --id "$APP_ID" \
  --version "$VERSION" --date "$TODAY" --notes "$OUT/notes.md" --file "$DOWNLOAD" --sha256 "$SHA256" --size "$SIZE" \
  --minimum-os "$MINIMUM_OS"

DEPLOY_SCRIPT="$(config_value SITE_DEPLOY_SCRIPT)"
echo
echo "GlassBar $VERSION (build $BUILD): $OUT/$ZIP_NAME"
echo "  sha256 $SHA256, $SIZE bytes, macOS $MINIMUM_OS or later"
echo "  feed item: https://$HOST/apps/$APP_ID/appcast.xml -> https://$HOST/$DOWNLOAD"
echo "A real run then:"
echo "  1. commits project.yml as \"Release $VERSION\" and tags it $TAG"
echo "  2. copies $SITE_OUT/ into $SITE ($FEED, public/$DOWNLOAD, $CATALOGUE)"
echo "  3. pushes main and $TAG to origin"
echo "  4. creates the GitHub release $TAG with $ZIP_NAME and notes.md"
if [ "$DEPLOYS" -eq 1 ]; then
  echo "  5. runs $DEPLOY_SCRIPT in $SITE"
fi

if [ "$IS_DRY_RUN" -eq 1 ]; then
  echo
  echo "Dry run: nothing was committed, pushed, uploaded or written to the site."
  if [ "${#WARNINGS[@]}" -gt 0 ]; then
    echo "A real run would stop at:"
    printf '  - %s\n' "${WARNINGS[@]}"
  fi
  exit 0
fi

step "Committing and tagging $TAG"
git add project.yml GlassBar.xcodeproj GlassBar/Info.plist
git commit -m "Release $VERSION"
git tag -a "$TAG" -m "GlassBar $VERSION"
trap - EXIT

step "Writing the site's files into $SITE"
cp -R "$SITE_OUT/." "$SITE/"

step "Pushing and uploading to GitHub"
git push origin main "$TAG"
gh release create "$TAG" "$OUT/$ZIP_NAME" --title "GlassBar $VERSION" --notes-file "$OUT/notes.md" --verify-tag

if [ "$DEPLOYS" -eq 1 ]; then
  step "Deploying the site"
  (cd "$SITE" && "./$DEPLOY_SCRIPT")
else
  echo "The site's files are in $SITE; commit and deploy them there, or run again with --deploy next time."
fi
echo "Released GlassBar $VERSION."
