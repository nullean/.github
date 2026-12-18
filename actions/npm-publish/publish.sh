#!/usr/bin/env bash
# Publishes the .tgz files npm-pack wrote: the platform packages first, the launcher last, skipping any name@version the
# registry already has. The npm-publish action calls it. No token: npm exchanges the workflow's OIDC token (trusted
# publishing), so the job needs `id-token: write` and npm 11.5.1 or newer.
#   NPM_TOOL      the npm bin name
#   NPM_SCOPE     the npm scope with its @ (default @nullean)
#   NPM_PACKAGES  the folder with the .tgz files
# Runs on bash 3.2 (macOS) and Git Bash (Windows).
set -euo pipefail

die() { echo "npm-publish: $*" >&2; exit 1; }
[ -n "${NPM_TOOL:-}" ] || die "NPM_TOOL is required"
[ -n "${NPM_PACKAGES:-}" ] || die "NPM_PACKAGES is required"
[ -d "$NPM_PACKAGES" ] || die "no packages folder at $NPM_PACKAGES"
scope="${NPM_SCOPE:-@nullean}"
launcher_name="$scope/$NPM_TOOL"

# Trusted publishing needs npm 11.5.1.
npm_version="$(npm --version)"
node -e '
  const have = process.argv[1].split(".").map(Number), need = [11, 5, 1];
  for (let i = 0; i < 3; i++) { if (have[i] !== need[i]) process.exit(have[i] > need[i] ? 0 : 1); }
' "$npm_version" || die "npm $npm_version is too old for trusted publishing: it needs 11.5.1 or newer"

field() { # tarball, property of its package.json
  tar -xzOf "$1" package/package.json | node -p "JSON.parse(require('fs').readFileSync(0, 'utf8')).$2"
}

leaves=""
launcher=""
version=""
for package in "$NPM_PACKAGES"/*.tgz; do
  [ -f "$package" ] || continue
  name="$(field "$package" name)"
  pkg_version="$(field "$package" version)"
  [ -z "$version" ] || [ "$version" = "$pkg_version" ] || die "$package is $pkg_version, the others are $version"
  version="$pkg_version"
  case "$name" in
    "$launcher_name") launcher="$package" ;;
    "$launcher_name"-*) leaves="$leaves$package"$'\n' ;;
    *) die "$package holds $name, which is not $launcher_name or one of its platform packages" ;;
  esac
done
[ -n "$launcher" ] || die "no $launcher_name tarball in $NPM_PACKAGES: not publishing the platform packages alone"

publish() {
  name="$(field "$1" name)"
  if npm view "$name@$version" version > /dev/null 2>&1; then
    echo "$name@$version is already on npm"
  else
    npm publish "$1" --access public --provenance
  fi
}
if [ -n "$leaves" ]; then
  while IFS= read -r package; do [ -z "$package" ] || publish "$package"; done <<< "$leaves"
fi
publish "$launcher"
