# nullean/.github

The shared standard for nullean repositories: reusable workflows, the files every repo carries, and the scripts that
put them there.

## Reusable workflows

| Workflow | Called from | Does |
|---|---|---|
| `dotnet-ci.yml` | `ci.yml` on PR and push to main | `mise run ci` on Linux, Windows and macOS; uploads packages |
| `zizmor.yml` | `ci.yml` | static analysis of the repo's workflows, fails at medium severity |
| `release-drafter.yml` | `release-drafter.yml` on push to main | keeps the next release's draft current from PR labels |
| `pr-labels.yml` | `pr-labels.yml` on PR | a PR must carry exactly one release label |
| `dependabot-automerge.yml` | `dependabot-automerge.yml` on PR | Dependabot patch and minor updates merge themselves once required checks pass |
| `release.yml` | the `release` job in `ci.yml`, on `release: published` | optional per-RID assets onto the release, then packs at the tag and uploads the packages as an artifact |
| `actions/nuget-publish` | a step in the caller's own `publish` job | NuGet trusted publishing push, then appends public API reports to the notes (a composite action, so the token names the caller's `ci.yml`) |

| `actions/npm-pack`, `actions/npm-smoke`, `actions/npm-publish` | steps in the caller's own jobs | pack a native CLI for npm, install and smoke-test it the way a user does, and publish it with trusted publishing (composite actions, see below) |

Callers pin these by commit SHA. Dependabot's `github-actions` updates bump the pin.

## Releasing

Every repo releases the same way. release-drafter drafts the release from merged PR labels. **Publishing the draft**
(on github.com, from a phone, or `mise run release publish`) creates the tag and runs the `release` job in `ci.yml`. Pushing a tag on
its own does nothing.

- In 0.x, `breaking` bumps the minor version.
- 1.0 is a manual decision, made by editing the draft's tag.
- Binary repos upload their assets after publishing, so they cannot use GitHub's immutable releases.

nuget.org's trusted publishing policies name `ci.yml` and check the token's `job_workflow_ref`, so the push must run
in a job of the repo's own `ci.yml`: the reusable `release.yml` only packs, and the repo's `publish` job pushes with the
`actions/nuget-publish` composite action (composite actions keep the caller's workflow ref).

## Shipping a native CLI on npm (`actions/npm-*`)

A CLI that ships as a native AOT binary per RID also ships on npm, as esbuild and Biome do: one `<scope>/<tool>-<os>-<cpu>`
package per binary (with `os`, `cpu` and `libc` set, so npm installs only the one for the machine), and `<scope>/<tool>`,
a small Node launcher that starts it. Three composite actions do the packaging, in the caller's own jobs. They need node
and npm on the PATH (mise or `setup-node`).

```yaml
# in the job that holds the `binary-cli-<rid>` artifacts (one folder per RID, each with the binary)
- uses: actions/download-artifact@<sha> # vX.Y.Z
  with: { pattern: binary-cli-*, path: binaries }
- uses: nullean/.github/actions/npm-pack@<sha> # vX.Y.Z
  with:
    tool: judy
    binary: judy
    version: ${{ steps.version.outputs.version }}   # the MinVer version
    description: judy measures search quality as a native binary.
    readme: npm/judy/README.md
# then upload `npm/*.tgz` as the `npm-packages` artifact

# smoke job, on a runner of each platform, after downloading `npm-packages` into $RUNNER_TEMP/npm
- uses: nullean/.github/actions/npm-smoke@<sha> # vX.Y.Z
  with:
    tool: judy
    packages-path: ${{ runner.temp }}/npm
    smoke-script: build/smoke-cli.sh

# release job (after nuget-publish), `permissions: id-token: write`; the same job as the NuGet push, in ci.yml
- uses: nullean/.github/actions/npm-publish@<sha> # vX.Y.Z
  with:
    tool: judy
    packages-path: npm
    enabled: ${{ vars.NPM_PUBLISH == 'true' }}
```

| Action | Inputs (required in bold) |
|---|---|
| `npm-pack` | **`tool`** (npm bin name: `judy`, `silk`, `mermaider`), **`binary`** (file name per RID without `.exe`), **`version`**, **`description`** (of the launcher), `scope` (`@nullean`), `artifacts-path` (`binaries`), `artifact-prefix` (`binary-cli-`), `output-path` (`npm`), `require-all` (`true`: a RID without a binary fails; `false`: pack without that platform package and leave it out of the launcher's `optionalDependencies`), `extra` (lines of `<rid>=<file name>`: files from that RID's artifact folder that ride in `bin/` next to the binary, for a future shared library), `readme`, `homepage`, `license` (`MIT`), `repository` (`owner/repo`, default the caller) |
| `npm-smoke` | **`tool`**, **`packages-path`**, **`smoke-script`** (run as `<script> node <absolute launcher path>`), `scope`, `skip-if-missing` (`false`: pass with a notice when no package was packed for this runner) |
| `npm-publish` | **`tool`**, **`packages-path`**, `scope`, `enabled` (pass `${{ vars.NPM_PUBLISH == 'true' }}`; off prints a notice and publishes nothing) |

`npm-publish` publishes the platform packages first and the launcher last, skips a version the registry already has (so
a re-run finishes a half-done release), and runs `npm publish --access public --provenance`. It holds no token. Like
`nuget-publish` it is a composite action and not a reusable workflow: npm's trusted publisher names the workflow file in
the OIDC token, and only a composite action leaves that the caller's `ci.yml`. [docs/rollout.md](docs/rollout.md) has the
one-time setup per package.

The launcher starts the binary with an async `spawn` and forwards `SIGTERM` and `SIGHUP` to it, so a process manager,
`kill <pid>`, `timeout` or a cancelled CI job stops the tool and what it started, and does not orphan them. It waits for the
child and exits with the child's status (or 128 plus the signal number when a signal killed the child). A terminal's Ctrl-C
already reaches the child through the process group, so the launcher forwards `SIGINT` only when none of stdin, stdout and
stderr is a terminal. `SIGKILL` of the launcher cannot be handled and still orphans the child. On Windows the launcher
forwards `SIGHUP` and `SIGBREAK`, and `kill()` terminates the child.

`tests/npm/` and the `npm-actions` job in `self-check.yml` pack fake binaries, assert the tarballs and manifests, install
and smoke them, and run the publish order against a fake npm. The `npm-launcher-signals` job (Linux and macOS) checks the
signal handling above against a long-lived fake tool, including a pseudo-terminal case for Ctrl-C.

## Files every repo carries (`template/`)

- `mise.toml`: installs the SDK `global.json` pins (plus any extra runtimes listed after it), and gives the same `mise run` tasks everywhere: `setup`, `build`,
  `test`, `format`, `check`, `pack`, `docs`, `clean`, `ci`, `release`.
- `global.json`: .NET 11, Microsoft.Testing.Platform.
- `.editorconfig`: curb's. Change it here, never in a repo. `.gitattributes` keeps checkouts LF to match it.
- `.github/`: caller workflows, `release-drafter.yml` (0.x rules), `dependabot.yml`.
- `.claude/skills/`: `commit`, `issue`, `pr`, `releasing`, `breaking-changes`, `upgrade-deps`, `format`.

```bash
scripts/apply-template.sh ~/Projects/proc            # copy what is missing, pinned to this repo's HEAD
scripts/apply-template.sh ~/Projects/proc --force    # overwrite too (review the diff)
scripts/sync-labels.sh nullean/proc                  # create/update the release labels in labels.yml
scripts/apply-repo-settings.sh proc [--dry-run]      # merge settings, security, topics, the main ruleset, labels (repos.yml)
scripts/sync-template.sh ~/Projects/proc [--check]   # bring skills, .editorconfig, .gitattributes and shared workflows up to date
```

`template-drift.yml` runs the same check weekly over every repository in `repos.yml` and keeps one "Template drift"
issue current.

## Rolling it out

[docs/rollout.md](docs/rollout.md) is the step-by-step, with what applying it to proc and curb taught us.

## MSBuild baseline (`standards/`)

- `Directory.Build.props`: language settings, CPM, artifacts output, MinVer, strong naming, package metadata, and
  packing each project's `README.md`, the org icon and `skills/**` into the package.
- `tests.Directory.Build.props`: TUnit, CsCheck and AwesomeAssertions.
- `SKILL.template.md`: the shape of the small agent skill each package ships (see
  [delivering skills in NuGet packages](https://devblogs.microsoft.com/dotnet/delivering-skills-in-nuget-packages/)).
