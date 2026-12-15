# The rubenflamshepherd fork

This fork is upstream AeroSpace plus the `tree` command (`docs/aerospace-tree.adoc`).
Everything else is upstream.

## Branches

- `main` mirrors upstream `main`.
- `release` is the default branch. It is the upstream release that the fork ships, plus the patches of the fork.
  Homebrew reads the cask of the fork from `Casks/aerospace.rb` on this branch.
- `tree-command` is the `tree` command alone on top of an upstream release, in a shape that can be offered upstream.

## Install

```
brew tap rubenflamshepherd/aerospace https://github.com/rubenflamshepherd/AeroSpace
brew install --cask rubenflamshepherd/aerospace/aerospace
```

## Releases

A release is built by GitHub Actions (`.github/workflows/fork-release.yml`), no local Xcode is needed.
Pushing a tag `v<upstream version>-tree.<n>` builds the tagged commit, signs it,
publishes `AeroSpace-v<upstream version>-tree.<n>.zip` as a GitHub release,
and commits the matching cask to `Casks/aerospace.rb` on `release`.

Every release is signed with the same self-signed certificate, which is kept in the
`CODESIGN_P12_BASE64` and `CODESIGN_P12_PASSWORD` repository secrets.
That is what lets macOS keep the Accessibility permission across updates.
If the certificate is ever replaced, the permission has to be granted again once.

## Pick up an upstream release

1. Fetch the upstream tag and merge it into a branch off `release`:
   `git fetch upstream --tags && git switch -c merge-v<new version> origin/release && git merge v<new version>`
2. Run `./test.sh`, open a pull request against `release`, merge it.
3. Tag the merge on `release` and push the tag:
   `git tag v<new version>-tree.1 origin/release && git push origin v<new version>-tree.1`

The patch only adds new files and one entry per command list
(`cmdManifest.swift`, `cmdArgsManifest.swift`, `docs/commands.adoc`, `grammar/commands-bnf-grammar.txt`)
plus the generated `cmdHelpGenerated.swift` and `subcommandDescriptionsGenerated.swift`.
Resolve a conflict in the generated files by running `./generate.sh`.
