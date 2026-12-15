# Releasing

Releases are prepared by the [Release – Draft](https://github.com/ROKT/rokt-ux-helper-ios/actions/workflows/release-draft.yml)
workflow and published by the [Release – Publish](https://github.com/ROKT/rokt-ux-helper-ios/actions/workflows/release-publish.yml)
workflow.

The draft workflow runs `scripts/bump-version.sh`, which updates `VERSION`,
`RoktUXHelper.podspec` and `RoktUX.version`, then updates `CHANGELOG.md` and
opens a release PR. After that PR is reviewed, tested, and
merged, the publish workflow creates the GitHub release and tag used by Swift
Package Manager. The podspec stays in the repository for existing integrations,
but the workflow no longer publishes new versions to CocoaPods.

`Release – Draft` offers `patch`, `minor`, and `major` version bumps from `main`.
Maintenance branches accept `patch` only.

## Standard releases from main

Use this flow for normal patch, minor, or major releases on the main release
line:

1. Open the "Actions" tab in GitHub.
2. Select the "Release – Draft" workflow.
3. Set "Use workflow from" to `main`.
4. Choose the required version bump: `patch`, `minor`, or `major`.
5. Run the workflow and review the generated `release/<version>` PR.
6. Merge the release PR after checks pass.

When the release PR is merged to `main`, "Release – Publish" creates the GitHub
release and tags the commit. Stable releases from `main` are marked as GitHub
"Latest".

## Maintenance patch releases

Use maintenance branches for patch releases after a stable major or minor
release has landed on `main`.

Create the maintenance branch from the stable release tag or release commit:

```bash
git fetch origin --tags
git checkout -b maintenance/1.0.x 1.0.0
git push --set-upstream origin maintenance/1.0.x
```

Only repository admins can create `maintenance/*` branches; ask one to push the
branch if your push is rejected. The admin also adds the branch by its exact name
to the deployment branches of the `release` environment (Settings › Environments),
or "Release – Publish" cannot publish from it. Do not add a pattern such as
`maintenance/*`: any branch it matches could publish.

If an older maintenance branch does not use the `release` environment or still
attempts to publish to CocoaPods, bring the current `release-publish.yml` to that
branch before releasing.

To release a patch from that maintenance line:

1. Cherry-pick or merge the required patch changes into `maintenance/X.Y.x`.
2. Open the "Release – Draft" workflow.
3. Set "Use workflow from" to the maintenance branch, for example
   `maintenance/1.0.x`.
4. Choose `patch` as the version bump.
5. Run the workflow and review the generated `release/<version>` PR.
6. Merge the release PR back into the maintenance branch.

When the release PR is merged to `maintenance/*`, "Release – Publish" creates
the GitHub release and tags the commit. Maintenance releases are not marked as
GitHub "Latest"; only stable releases from `main` update the latest release badge.

## Workflow behavior

`Release – Draft` can run from `main` or `maintenance/*` branches. Maintenance
branch drafts must use a patch bump.

`Release – Draft` creates and manages `release/<version>` branches for release
PRs. Merge changes into the intended base branch before running it.

`Release – Publish` runs only when `VERSION` changes on `main` or
`maintenance/*`, and it ignores branch create/delete push events.

`Release – Publish` runs in the `release` GitHub environment, which only allows
deployments from `main` and maintenance branches listed by exact name.

Snapshot builds are not part of this repository's release flow. Publishing is
tied to versioned releases.

## CHANGELOG.md

`CHANGELOG.md` is generated automatically by the `Release – Draft` workflow from
the git history and conventional commit PR titles. Do not edit `CHANGELOG.md` in
feature branches; manual entries will be overwritten when the release PR is
drafted. Write clear, conventional commit-style PR titles, for example
`feat(richtext): support <p> tag`, and the changelog entry will be produced at
release time.
