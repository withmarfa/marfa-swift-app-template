# AGENTS.md

A Mac app that connects to a [Marfa](https://marfa.so), made from `withmarfa/marfa-swift-app-template`. It is a thin app
target over two local packages, built for macOS 27 on Apple silicon, signed with a Developer ID and updated by Sparkle.

<!-- template-only:start -->
## This is the template

Run `Scripts/setup --name "My App" --bundle-id com.example.my-app` once, in a copy of the template. It renames the app
(the placeholders are `MarfaApp`, `Marfa App` and `com.example.marfa-app`), picks the distribution, replaces
`README.md` and deletes its own test. Everything below then describes your app. Changes to the template itself keep the
placeholders, keep `Scripts/test_setup.py` passing (it also checks that every package's test target is in the
workspace scheme), and name nothing that belongs to one app.

<!-- template-only:end -->
## Layout

| Path | What it holds |
| --- | --- |
| `App/` | The app target: `AppMain`, `AppRoot` (the one place that decides how the app signs in and whether it updates), `ContentView`, `Info.plist`, the entitlements and the asset catalog. Keep it thin. |
| `Packages/MarfaConnection/` | The connection: opens a Marfa, signs in, signs out and closes it. Imports `Marfa` from `withmarfa/marfa-swift`. |
| `Packages/Updates/` | The updater: Sparkle's standard controller, made only for a build that carries a feed and a key. |
| `Config/` | The build settings: `Base`, `Debug` and `Release`, and `Distribution/`. `Config/Local.xcconfig` is git-ignored. |
| `Scripts/` | `configure`, `lint.sh`, `check-pins.sh`, `check-build.sh`, the CI scripts and `release/`. |
| `MarfaApp.xcodeproj` | The Xcode project. It uses synchronized folders, so a new file in `App/` joins the target without a project edit. |
| `MarfaApp.xcworkspace` | The project and both packages. Its shared scheme, `MarfaApp Tests`, builds the app and runs every package's tests in one build (the project's `MarfaApp` scheme is the one to run and archive; the names differ because `xcodebuild` cannot tell two schemes of one name apart). A project alone cannot run a local package's tests, so a new package or test target is added to the workspace and to that scheme's build and test actions. |

## Rules for the code

- **macOS 27 only, Apple silicon only.** Write no `#available` or `@available` for an older release.
- **Swift 6 with complete strict concurrency, and warnings are errors** in the app and in every package. The app's
  default isolation is the main actor. The app and every package build with the same upcoming features, so a
  `nonisolated async` function runs on its caller's actor in both: `NonisolatedNonsendingByDefault`,
  `InferIsolatedConformances` and `MemberImportVisibility` (the app's `SWIFT_APPROACHABLE_CONCURRENCY` and
  `SWIFT_UPCOMING_FEATURE_MEMBER_IMPORT_VISIBILITY` in `Config/Base.xcconfig`). Every target and test target lists
  the three in its `swiftSettings` with `.enableUpcomingFeature(_:)`.
- **A Debug build never touches the login keychain and never updates itself.** It signs in with the key in
  `MARFA_API_URL` and `MARFA_API_KEY` from the environment of a personal copy of the scheme (not Shared, so the key
  stays out of Git). `Config/Debug.xcconfig` empties the keychain access group and the update settings after
  `Local.xcconfig`, so a value there cannot reach a Debug build.
- **The version is a git tag.** `MARKETING_VERSION` stays `0.0.0`, and a release build gets its version and build number
  from the tag (`Scripts/release/version.py`).
- **Dependencies are pinned exactly:** `marfa-swift` in `Packages/MarfaConnection/Package.swift` and the project, and
  Sparkle in `Packages/Updates/Package.swift`. `Scripts/check-pins.sh` fails when they and either `Package.resolved`
  (the project's and the workspace's) disagree.
- Code comments say only what the code cannot. Public documentation follows the Google developer documentation style
  guide.

## Sign-in

`AppRoot.client(redirect:)` asks for plain content-read access (`content:read`). To ask for the owner's access, change that
one line to `.owner(name:redirect:)`, as the comment beside it says. The browser returns to the app's bundle identifier as
a URL scheme, which `App/Info.plist` claims.

`content:read` reaches items, not edges: an app that shows how items link, such as a collection's members, also asks for
`edge.<edge type>:read` (for example `edge.in-collection:read`). An app that reads only its own types can ask for them
alone, as `<type>:read`. The connection opens an empty working copy: the app fills it and keeps it in step with a
`CopyDriver` that names the types, tier and edge types it holds.

## Keychain access group (optional)

`KEYCHAIN_ACCESS_GROUP` is empty by default, and the app then keeps its sign-in in the user's default keychain. When it
is set in `Config/Local.xcconfig` (use `Scripts/configure`), a Release build gets the `keychain-access-groups` entitlement
and the connection package uses `Keychain(accessGroup:)`. The entitlement needs a provisioning profile that allows the
group, so a build with a group cannot be ad hoc signed. Two entitlements files exist, `Plain` and `KeychainAccessGroup`,
because an xcconfig cannot make one entitlement conditional; `ENTITLEMENTS_NAME` picks the file.

## Build and test

Run builds with no signing and no `Local.xcconfig`, which is what CI and a stranger's clone do:

```sh
Scripts/lint.sh
xcodebuild test -workspace MarfaApp.xcworkspace -scheme 'MarfaApp Tests' -configuration Debug -destination 'platform=macOS,arch=arm64' \
  -derivedDataPath path/to/derived -disableAutomaticPackageResolution CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=
Scripts/check-build.sh path/to/derived/Build/Products/Debug/MarfaApp.app
```

That one command builds the app and both packages' tests, runs the tests and leaves the Debug app in the derived data, which
is what CI does. `swift test --disable-keychain --package-path Packages/MarfaConnection` (and `Packages/Updates`) still works on its own, for a
quick run of one package, but it builds the package's dependencies again, so CI does not use it.

Every `swift build`, `swift test` and `swift package` command takes `--disable-keychain`. Without it, SwiftPM reads
github.com credentials from the login keychain and shows a keychain dialog on the screen of whoever is signed in to the Mac.
`xcodebuild` as written above signs nothing and reads no login keychain.

Do not launch the app from an agent session: it opens a window.

## CI

`ci.yml` has four jobs and a roll-up. `Classify changes` decides whether a change can affect the build, `Lint Swift` and
`Lint workflows and scripts` run on Linux, and `Build and test` is the only macOS job (the organization runs at most five at
once, and the runner is slow, so the job stays lean: 70 minutes at most). It builds the package code and the app once, in
one derived data folder, and the packages' tests run from that build. It builds Release only for the ad hoc archive below.
It caches the packages' checkouts and downloads (`SourcePackages`, keyed on `Package.resolved`) and never derived data. The
roll-up is `Draft CI` on a draft, `Held CI` for Dependabot and `Full CI` otherwise; `Full CI` and
`Pull request description` are the required checks. Pin every action by commit SHA with its tag in a comment.

## Releasing

A `v*` tag runs `release.yml`. The tag must be on `main`. `vX.Y.Z` is a release and `vX.Y.Z-rcN` a candidate, which goes
to the appcast's `beta` channel and not to the stable download. A manual run of the workflow is a dry run with ad hoc signing
and a throwaway key, and publishes nothing. A pull request that changes the workflow, `Scripts/release/`, `Config/` or
`App/Info.plist` runs no release workflow: `Build and test`, the one macOS job, archives Release ad hoc and runs
`Scripts/release/verify-app.sh adhoc` on it, as `Scripts/ci-changes.sh` decides. A change that leaves `release` false is built
in Debug only. `Scripts/check-build.sh` holds the Debug build to what a build from a clone carries; the archive is held to
`verify-app.sh` instead, because it carries a feed address and a key on purpose.

The `release` environment needs a required reviewer and a deployment rule that admits only `v*` tags. A tag ruleset must
also limit who can create `v*` tags: the environment admits any such tag, and a tag's own workflow decides what runs. The
`gh api` commands for both are in the [template's README](https://github.com/withmarfa/marfa-swift-app-template#release).
The environment holds these secrets: `APPLE_DEVELOPER_ID_P12`, `APPLE_DEVELOPER_ID_P12_PASSWORD`, `APPLE_NOTARY_KEY`,
`APPLE_NOTARY_KEY_ID`, `APPLE_NOTARY_ISSUER_ID`, `APPLE_TEAM_ID`, `SPARKLE_ED_PRIVATE_KEY`, `SPARKLE_ED_PUBLIC_KEY`,
`DOWNLOADS_URL`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY`, `R2_S3_ENDPOINT` and `R2_BUCKET`. For a keychain access group
it also needs `KEYCHAIN_ACCESS_GROUP` and `PROVISIONING_PROFILE_ID`; the workflow fetches that profile with the notary key.
Never print a value.

## Code Review Rules

Hold every change to these. A violation is a defect, not a preference.

- A Debug build reaches no login keychain, no updater and no provisioning profile.
- The app target stays thin: logic that a test could run belongs in a package, with a test.
- No `#available`, no force unwrap, no `try!`, no warning, and no Swift 5 mode or relaxed concurrency setting. A package
  target or test target lists the three upcoming features of the app's concurrency settings.
- Every dependency is pinned exactly, in every place that names it, and `Scripts/check-pins.sh` passes.
- The sign-in asks for no more access than the app uses.
- No secret, key, team identifier or keychain access group is committed. `Config/Local.xcconfig` stays ignored.
- A release script prints names, never values, and the upload puts the appcast last.
- Every action is pinned by commit SHA, and no workflow other than `pr-description.yml` runs on an edited description.
- A change to behavior a reader would notice updates the README in the same pull request.
