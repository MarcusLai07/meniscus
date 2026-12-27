#!/bin/sh
# Publishes a release: packs the app, zips it, tags the commit and puts the zip on GitHub, where
# everyone can get it.
#
#   scripts/release.sh 0.2.0                # the notes list the commits since the last release
#   scripts/release.sh 0.2.0 .build/notes.md   # these notes instead, from a place git ignores
#   scripts/release.sh 0.2.0 --dry-run      # only packs and zips, into .build/release
#
# Needs main checked out with nothing uncommitted, the GitHub CLI signed in to the repository's
# owner, and an Apple Development certificate: signed for one build only, the app would lose its
# permissions with every update.
set -eu
cd "$(dirname "$0")/.."

owner=MarcusLai07
repo=$owner/meniscus
stop() { echo "release: $*" >&2; exit 1; }

version=${1:-}
extra=${2:-}
echo "$version" | grep -Eq '^[0-9]+\.[0-9]+\.[0-9]+$' || stop "say which version, such as 0.2.0"
tag=v$version
dry=
[ "$extra" != --dry-run ] || dry=yes
[ -z "$extra" ] || [ -n "$dry" ] || [ -f "$extra" ] || stop "there is no file $extra"

if [ -z "$dry" ]; then
    [ "$(git branch --show-current)" = main ] || stop "check out main first"
    [ -z "$(git status --porcelain)" ] || stop "commit your changes first"
    ! git rev-parse -q --verify "refs/tags/$tag" > /dev/null || stop "$tag is there already"
    newest=$(printf '%s\n%s\n' "$(cat VERSION)" "$version" | sort -V | tail -1)
    [ "$newest" = "$version" ] || stop "$version is older than $(cat VERSION)"
    # Given to gh alone, not to everything that is built and tested below.
    token=$(gh auth token --user "$owner") || stop "sign in as $owner with: gh auth login"
    GH_TOKEN=$token gh repo view "$repo" --json name > /dev/null || stop "can't reach $repo"
fi

# The version goes back if anything fails before it is committed.
before=$(cat VERSION)
trap 'echo "$before" > VERSION' EXIT
echo "$version" > VERSION

swift test 2>&1 | tail -1 | grep passed || stop "the tests fail"
scripts/app.sh
app=.build/app/Meniscus.app
codesign -dvv "$app" 2>&1 | grep -q '^Authority=Apple Development' || stop "the app isn't signed with a certificate"
# What the installed copy will ask of it (docs/UPDATES.md). Another certificate, a renewed one included, may not do.
installed=/Applications/Meniscus.app
if [ -d "$installed" ]; then
    wanted=$(codesign -d -r- "$installed" 2> /dev/null | sed -n 's/^designated => //p')
    codesign --verify --strict -R="$wanted" "$app" || stop "the installed copy would refuse this one, as it is signed another way"
fi
built=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
[ "$built" = "$version" ] || stop "the app says it is $built"

mkdir -p .build/release
zip=.build/release/Meniscus-$version.zip
rm -f "$zip"
ditto -c -k --keepParent "$app" "$zip"
echo "Zipped $zip"
# The names the app goes without, to read its crash reports.
names=.build/release/Meniscus-$version.dSYM
rm -rf "$names"
cp -R "$(swift build -c release --show-bin-path)/meniscus.dSYM" "$names"
[ -z "$dry" ] || { echo "A dry run: nothing was committed, tagged or sent."; exit 0; }

notes=$extra
if [ -z "$notes" ]; then
    notes=.build/release/notes-$version.md
    last=$(git describe --tags --abbrev=0 2> /dev/null || true)
    git log --format='- %s' ${last:+"$last.."}HEAD > "$notes"
fi
git diff --quiet -- VERSION || git commit -q -m "Meniscus $version" -- VERSION
trap - EXIT
git tag -a "$tag" -m "Meniscus $version"
git push -q origin main "$tag"
GH_TOKEN=$token gh release create "$tag" "$zip" --repo "$repo" --title "Meniscus $version" --notes-file "$notes"
