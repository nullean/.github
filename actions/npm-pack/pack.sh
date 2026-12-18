#!/usr/bin/env bash
# Packs a native CLI for npm: one <scope>/<tool>-<os>-<cpu> package per native binary, and <scope>/<tool>, which launches
# the right one. Nothing is committed with a version; this script stamps it. The npm-pack action calls it, and it runs
# on its own for a local check.
#
# Configuration comes from the environment, so an empty value never drops an argument:
#   NPM_TOOL          the npm bin name: judy, silk, mermaider
#   NPM_BINARY        the file name of the native binary per RID, without .exe: judy, silk, Mermaider.Cli
#   NPM_SCOPE         the npm scope with its @ (default @nullean)
#   NPM_VERSION       the version stamped into every package.json
#   NPM_ARTIFACTS     the folder holding one <NPM_ARTIFACT_PREFIX><rid> folder per RID, each with the binary
#   NPM_ARTIFACT_PREFIX  default binary-cli-
#   NPM_OUT           where the .tgz files go
#   NPM_REQUIRE_ALL   true (default): a RID without a binary fails the run. false: that platform package is not packed
#                     and the launcher does not list it as an optional dependency.
#   NPM_EXTRA         lines of <rid>=<file name>: files that ride in that RID's platform package, in bin/ next to the
#                     binary, taken from the RID's artifact folder (a shared library and its header, for example)
#   NPM_DESCRIPTION   the launcher package's description
#   NPM_README        optional path of a README for the launcher package
#   NPM_HOMEPAGE      the launcher package's homepage (default https://github.com/<repository>)
#   NPM_LICENSE       default MIT
#   NPM_REPOSITORY    owner/repo, for the repository field (default GITHUB_REPOSITORY)
# Runs on bash 3.2 (macOS) and Git Bash (Windows).
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"

die() { echo "npm-pack: $*" >&2; exit 1; }
need() { eval "[ -n \"\${$1:-}\" ]" || die "$1 is required"; }
check() { # name, value, extended regex: keeps JSON and sed metacharacters out of what is written below
  printf '%s' "$2" | grep -Eq "$3" || die "$1 '$2' is not valid"
}

need NPM_TOOL; need NPM_BINARY; need NPM_VERSION; need NPM_ARTIFACTS; need NPM_OUT; need NPM_DESCRIPTION
tool="$NPM_TOOL"
binary="$NPM_BINARY"
scope="${NPM_SCOPE:-@nullean}"
version="$NPM_VERSION"
prefix="${NPM_ARTIFACT_PREFIX:-binary-cli-}"
require_all="${NPM_REQUIRE_ALL:-true}"
extra="${NPM_EXTRA:-}"
license="${NPM_LICENSE:-MIT}"
repository="${NPM_REPOSITORY:-${GITHUB_REPOSITORY:-}}"
need repository
homepage="${NPM_HOMEPAGE:-https://github.com/$repository}"
readme="${NPM_README:-}"

check tool "$tool" '^[A-Za-z0-9][A-Za-z0-9._-]*$'
check binary "$binary" '^[A-Za-z0-9][A-Za-z0-9._-]*$'
check scope "$scope" '^@[a-z0-9][a-z0-9._-]*$'
check version "$version" '^[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?$'
check repository "$repository" '^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$'
check license "$license" '^[A-Za-z0-9.+() -]+$'
check artifact-prefix "$prefix" '^[A-Za-z0-9._-]+$'
case "$require_all" in true|false) ;; *) die "require-all must be true or false" ;; esac
[ -d "$NPM_ARTIFACTS" ] || die "no artifacts folder at $NPM_ARTIFACTS"
[ -z "$readme" ] || [ -f "$readme" ] || die "no README at $readme"

artifacts="$(cd "$NPM_ARTIFACTS" && pwd)"
mkdir -p "$NPM_OUT"
out="$(cd "$NPM_OUT" && pwd)"
stage="$(mktemp -d)"
trap 'rm -rf "$stage"' EXIT

# RID -> npm os, cpu and libc (libc is empty where it does not apply).
platform_of() {
  case "$1" in
    osx-arm64)   echo "darwin arm64 " ;;
    linux-x64)   echo "linux x64 glibc" ;;
    linux-arm64) echo "linux arm64 glibc" ;;
    win-x64)     echo "win32 x64 " ;;
    win-arm64)   echo "win32 arm64 " ;;
    *) echo "unknown rid $1" >&2; return 1 ;;
  esac
}

all_rids="osx-arm64 linux-x64 linux-arm64 win-x64 win-arm64"

# The extra files of one RID, one name per line. A line is <rid>=<file name>; blank lines and # comments are skipped.
extras_for() {
  printf '%s\n' "$extra" | tr -d '\r' | while IFS= read -r line; do
    case "$line" in ''|'#'*) continue ;; esac
    case "$line" in *=*) ;; *) echo "npm-pack: extra line '$line' is not <rid>=<file name>" >&2; exit 1 ;; esac
    line_rid="${line%%=*}"
    line_rid="${line_rid#"${line_rid%%[![:space:]]*}"}"; line_rid="${line_rid%"${line_rid##*[![:space:]]}"}"
    name="${line#*=}"
    name="${name#"${name%%[![:space:]]*}"}"; name="${name%"${name##*[![:space:]]}"}"
    platform_of "$line_rid" > /dev/null || exit 1
    case "$name" in ''|*/*|*\\*|.|..) echo "npm-pack: extra file name '$name' must be a plain file name" >&2; exit 1 ;; esac
    if [ "$line_rid" = "$1" ]; then printf '%s\n' "$name"; fi
  done
}
# An extra line for a RID that does not exist is a typo, not something to skip.
extras_for none > /dev/null

packed=""
optional=""
for rid in $all_rids; do
  read -r npm_os npm_cpu npm_libc <<< "$(platform_of "$rid")"
  exe="$binary"; [ "$npm_os" = "win32" ] && exe="$binary.exe"
  source="$artifacts/$prefix$rid/$exe"
  if [ ! -f "$source" ]; then
    if [ "$require_all" = "true" ]; then die "no binary for $rid at $source (set require-all to false to pack without it)"; fi
    echo "::notice::no binary for $rid at $source: packing without $scope/$tool-$npm_os-$npm_cpu"
    continue
  fi
  name="$tool-$npm_os-$npm_cpu"
  dir="$stage/$name"
  mkdir -p "$dir/bin"
  cp "$source" "$dir/bin/$exe"
  chmod +x "$dir/bin/$exe"
  extras="$(extras_for "$rid")"
  if [ -n "$extras" ]; then
    while IFS= read -r file; do
      [ -f "$artifacts/$prefix$rid/$file" ] || die "no extra file $file for $rid at $artifacts/$prefix$rid/$file"
      cp "$artifacts/$prefix$rid/$file" "$dir/bin/$file"
    done <<< "$extras"
  fi
  libc_line=""
  [ -n "$npm_libc" ] && libc_line="\"libc\": [\"$npm_libc\"],"
  cat > "$dir/package.json" <<EOF_PKG
{
  "name": "$scope/$name",
  "version": "$version",
  "description": "The native $tool binary for $npm_os-$npm_cpu. Install $scope/$tool, not this package.",
  "license": "$license",
  "repository": { "type": "git", "url": "git+https://github.com/$repository.git" },
  "os": ["$npm_os"],
  "cpu": ["$npm_cpu"],
  $libc_line
  "files": ["bin"]
}
EOF_PKG
  (cd "$dir" && npm pack --pack-destination "$out" --silent)
  packed="$packed $rid"
  optional="$optional\"$scope/$name\": \"$version\", "
done
[ -n "$packed" ] || die "no binaries found under $artifacts"
optional="{${optional%, }}"

main="$stage/$tool"
mkdir -p "$main/bin"
sed -e "s|__TOOL__|$tool|g" -e "s|__BINARY__|$binary|g" -e "s|__SCOPE__|$scope|g" "$here/launcher.js.tmpl" > "$main/bin/$tool.js"
chmod +x "$main/bin/$tool.js"
[ -z "$readme" ] || cp "$readme" "$main/README.md"
# JSON goes through node, which is on the PATH wherever npm is.
node -e '
  const fs = require("fs");
  const [file, scope, tool, version, description, license, homepage, repository, optional] = process.argv.slice(1);
  const pkg = {
    name: `${scope}/${tool}`,
    version,
    description,
    license,
    homepage,
    repository: { type: "git", url: `git+https://github.com/${repository}.git` },
    bin: { [tool]: `bin/${tool}.js` },
    files: [`bin/${tool}.js`],
    engines: { node: ">=18" },
    optionalDependencies: JSON.parse(optional),
  };
  fs.writeFileSync(file, JSON.stringify(pkg, null, 2) + "\n");
' "$main/package.json" "$scope" "$tool" "$version" "$NPM_DESCRIPTION" "$license" "$homepage" "$repository" "$optional"
(cd "$main" && npm pack --pack-destination "$out" --silent)

echo "packed:$packed"
ls -la "$out"
