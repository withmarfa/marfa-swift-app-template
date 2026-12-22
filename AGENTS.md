# AGENTS.md

A Mac app that connects to a [Marfa](https://marfa.so), made from `withmarfa/marfa-swift-app-template`. It is a thin app target over two local packages, built for macOS 27 on Apple silicon, signed with a Developer ID and updated by Sparkle.

<!-- template-only:start -->
## This is the template

Run `Scripts/setup --name "My App" --bundle-id com.example.my-app` once, in a copy of the template. It renames the app (the placeholders are `MarfaApp`, `Marfa App` and `com.example.marfa-app`), replaces `README.md`, and deletes this section and its own test. Everything below then describes your app.

A change to the template itself:

- Keeps the placeholders, and names nothing that belongs to one app.
- Keeps this file true in an app made from the template: what holds only here goes in this section, between the `template-only` markers.
- Keeps `python3 Scripts/test_setup.py` passing. It runs the setup on a copy, and checks that every package's test target is in the workspace scheme.
- Reaches `main` only through a pull request. `Full CI` and `Pull request description` are required.

<!-- template-only:end -->
## Layout

- **`App/`** is the app target. Keep it thin. `AppRoot` is the one place that decides how the app signs in and whether it updates itself. A new file in `App/` joins the target without a project edit.
- **`Packages/MarfaConnection/`** opens a Marfa, signs in, signs out and closes it, through `Marfa` from `withmarfa/marfa-swift`.
- **`Packages/Updates/`** is Sparkle's standard updater, made only for a build that carries a feed and a key.
- **`Config/`** holds the build settings. `Config/Local.xcconfig` is git-ignored, and `Scripts/configure` writes it.
- **`MarfaApp.xcworkspace`** joins the project and the packages, because a project alone cannot run a local package's tests. Its scheme `MarfaApp Tests` builds the app and runs every package's tests. Add a new package or test target to the workspace, and to that scheme's build and test actions.
- **The project's scheme `MarfaApp`** is the one to run and archive. Keep the two names different: `xcodebuild` cannot tell two schemes of one name apart.

## Build and test

```sh
Scripts/lint.sh
xcodebuild test -workspace MarfaApp.xcworkspace -scheme 'MarfaApp Tests' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath path/to/derived -disableAutomaticPackageResolution CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Scripts/check-build.sh path/to/derived/Build/Products/Debug/MarfaApp.app
```

- This is what CI runs. Run it with no `Config/Local.xcconfig`, as a fresh clone has none. It signs with no identity and reads no login keychain.
- For a quick run of one package, use `swift test --disable-keychain --package-path Packages/MarfaConnection`, with `--filter <test>` for one test.
- **Pass `--disable-keychain` to every `swift build`, `swift test` and `swift package` command.** Without it, SwiftPM reads github.com credentials from the login keychain and shows a dialog on the screen of whoever is signed in to the Mac.
- **Do not launch the app from an agent session:** it opens a window.

## Rules for the code

- **macOS 27 only, Apple silicon only.** Write no `#available` or `@available` for an older release.
- **Swift 6 with complete strict concurrency, and warnings are errors,** in the app and in every package. The app's default isolation is the main actor.
- **The app and every package build with the same upcoming features,** so a `nonisolated async` function runs on its caller's actor in both. List `NonisolatedNonsendingByDefault`, `InferIsolatedConformances` and `MemberImportVisibility` in the `swiftSettings` of every target and test target, with `.enableUpcomingFeature(_:)`. `Config/Base.xcconfig` sets them for the app.
- **A Debug build never touches the login keychain and never updates itself.** It signs in with `MARFA_API_URL` and `MARFA_API_KEY` from the environment of a personal copy of the scheme. Leave that copy not Shared, so the key stays out of Git. `Config/Debug.xcconfig` empties the keychain access group and the update settings after it reads `Local.xcconfig`, so keep that order.
- **Dependencies are pinned exactly,** in the packages, the project and both `Package.resolved` files. Change every place together; `Scripts/check-pins.sh` names the ones that disagree.
- Code comments say only what the code cannot. Public documentation follows the Google developer documentation style guide.

## Sign-in

- **Ask for no more access than the app uses.** `AppRoot.client(redirect:)` asks for `content:read`. For the owner's access, change that one line to `.owner(name:redirect:)`.
- **`content:read` reaches items, not edges.** An app that shows how items link, such as a collection's members, also asks for `edge.<edge type>:read`, for example `edge.in-collection:read`. An app that reads only its own types can ask for them alone, as `<type>:read`.
- The browser returns to the app's bundle identifier as a URL scheme, which `App/Info.plist` claims.
- **The connection opens an empty working copy.** The app fills it and keeps it in step with a `CopyDriver` that names the types, tier and edge types it holds.

## Keychain access group (optional)

- `KEYCHAIN_ACCESS_GROUP` is empty by default, and the app keeps its sign-in in the user's default keychain. Set it with `Scripts/configure`; only a Release build uses it.
- A build with a group needs a provisioning profile that allows the group, so it cannot be signed ad hoc.
- `Plain` and `KeychainAccessGroup` are separate entitlements files because an xcconfig cannot make one entitlement conditional. `ENTITLEMENTS_NAME` picks the file.

## CI

- Require `Full CI` and `Pull request description` in a ruleset on `main`. On a draft the roll-up job is named `Draft CI`, so `Full CI` stays expected and blocks a merge until the full run ends.
- A pull request's body needs the sections **Summary**, **Changes**, **Testing**, **Notes for reviewers** and **Checklist**.
- `Build and test` is the only macOS job, because macOS runners are slow and few. Keep it lean: it builds the app and the packages once, in one derived data folder, and never caches derived data.
- `Scripts/ci-changes.sh` decides what a change runs. A change to what the release reads (`release.yml`, `Scripts/release/`, `Config/` or `App/Info.plist`) also archives Release ad hoc and checks it with `Scripts/release/verify-app.sh`. Every other change builds Debug only.
- That archive fails `Scripts/check-build.sh` by design, because it carries a feed address and a key. `check-build.sh` is for a build from a clone.
- CI holds every run that Dependabot starts, so its pull request cannot merge untested. To check one, run `gh pr ready --undo <number> && gh pr ready <number>`, or push a commit to its branch. Do not close and reopen it: Dependabot then drops the update.
- Pin every action by commit SHA, with its tag in a comment.

## Releasing

- **The version is a git tag.** `MARKETING_VERSION` stays `0.0.0`, and a release build takes its version and build number from the tag.
- A `v*` tag on a commit of `main` runs `release.yml` and publishes. `vX.Y.Z` is a release. `vX.Y.Z-rcN` is a candidate, which goes to the appcast's `beta` channel and not to the stable download.
- A manual run of the workflow is a dry run: ad hoc signing, a throwaway key, no secret and nothing published.
- **The `release` environment needs a required reviewer and a deployment rule that admits only `v*` tags. A tag ruleset must also limit who can create `v*` tags:** the environment admits any such tag, and a tag's own workflow decides what runs. The `gh api` commands for both are in the [template's README](https://github.com/withmarfa/marfa-swift-app-template#release).
- The environment holds these secrets: `APPLE_DEVELOPER_ID_P12`, `APPLE_DEVELOPER_ID_P12_PASSWORD`, `APPLE_NOTARY_KEY`, `APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID`, `APPLE_TEAM_ID`, `SPARKLE_ED_PRIVATE_KEY`, `SPARKLE_ED_PUBLIC_KEY`, `DOWNLOADS_URL`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_S3_ENDPOINT` and `R2_BUCKET`. For a keychain access group it also holds `KEYCHAIN_ACCESS_GROUP` and `PROVISIONING_PROFILE_ID`; the workflow fetches that profile with the notary key.
- Never print a secret's value.

## Code Review Rules

Hold every change to the rules above and to these. A violation is a defect, not a preference.

- A Debug build reaches no login keychain, no updater and no provisioning profile.
- Logic that a test could run belongs in a package, with a test, and not in the app target.
- No `#available`, no force unwrap, no `try!`, no warning, and no Swift 5 mode or relaxed concurrency setting.
- No secret, key, team identifier or keychain access group is committed. `Config/Local.xcconfig` stays ignored.
- A release script prints names, never values, and the upload puts the appcast last.
- No workflow other than `pr-description.yml` runs on an edited description.
- A change to behavior a reader would notice updates the README in the same pull request.
