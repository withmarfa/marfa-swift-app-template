# Marfa Swift app template

A starting point for a Mac app that connects to a [Marfa](https://marfa.so). The app is a thin target over two local
packages, builds for macOS 27 on Apple silicon, and ships as a notarized disk image that updates itself with
[Sparkle](https://sparkle-project.org).

The template gives you:

- A connection to a Marfa, through [marfa-swift](https://github.com/withmarfa/marfa-swift): sign in with the browser,
  keep the sign-in in the keychain, open a local copy, sign out.
- An updater that is made only for a build that carries a feed and a key, with a beta channel.
- Build settings with Swift 6, strict concurrency, warnings as errors, and the same upcoming concurrency features in the
  app and the packages.
- A GitHub Actions setup for CI and for releases: Developer ID signing, notarization, a disk image, a Sparkle appcast and an
  upload to a Cloudflare R2 bucket.

The template does not ship an App Store distribution. `Config/Distribution/AppStore.xcconfig` holds only its structure.

## Before you begin

You need:

- A Mac with Xcode 27 and a command line that runs `python3`.
- A GitHub account, to make a repository from this template.
- To release the app: an Apple Developer Program membership, a Developer ID Application certificate, an App Store Connect
  API key, and a Cloudflare R2 bucket with a public address. You don't need any of these to build and run the app.

## Create your app

1. Select **Use this template** on GitHub, and clone the repository you create.
1. In the clone, run the setup script once. It renames the app, picks how it's distributed, and replaces this README.

   ```sh
   Scripts/setup --name "My App" --bundle-id com.example.my-app
   ```

   | Flag | Meaning |
   | --- | --- |
   | `--name` | The name people see. |
   | `--bundle-id` | The bundle identifier, in reverse-domain form. The browser sign-in also returns to this value as a URL scheme. |
   | `--product` | The name of the app bundle, the Xcode project and the scheme. Defaults to the name without spaces. |
   | `--distribution` | `developer-id` (the default). `app-store` isn't filled in, so the script exits with an error and changes nothing. |

   The script runs once. A second run finds no template and exits with an error.
1. Check that the repository builds:

   ```sh
   xcodebuild -project MyApp.xcodeproj -scheme MyApp -configuration Debug -destination 'generic/platform=macOS' \
     CODE_SIGN_IDENTITY=- CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM= build
   ```

## Run the app in Xcode

A Debug build never touches your login keychain and never looks for updates. It signs in with an API key from the
environment instead of the browser.

1. Open the project in Xcode, and choose **Product > Scheme > Manage Schemes**.
1. Duplicate the scheme, and clear **Shared** for the copy. The shared scheme is committed, so a key in it would reach Git.
1. Edit the copy. Under **Run > Arguments > Environment Variables**, add `MARFA_API_URL` (the address of your Marfa) and
   `MARFA_API_KEY`.
1. Run the copy.

A Release build asks for the address of a Marfa, and signs in with the browser.

## Choose what the app can do in your Marfa

By default the app asks for read access to content (`content:read`). To ask for the owner's access instead, change the
one line in `App/AppRoot.swift` that builds the sign-in client, as the comment beside it says.

Content access covers items but not the edges between them. If your app shows how items link, such as the members of a
collection, also ask for read access to that edge type, such as `edge.in-collection:read`.

## Keep the sign-in in a keychain access group

By default the sign-in lives in the user's default keychain. To use a keychain access group, which lets an app and
its helpers share a sign-in:

1. Create a Developer ID provisioning profile for your bundle identifier that allows the group.
1. Run `KEYCHAIN_ACCESS_GROUP=ABCDE12345.com.example.my-app Scripts/configure`. This writes `Config/Local.xcconfig`, which
   Git ignores.

A Release build then carries the `keychain-access-groups` entitlement and the connection package uses the group. A Debug
build ignores it. An app with a group needs a provisioning profile to be signed, so you can't sign it ad hoc.

## Add your own settings

`Scripts/configure` also writes your team identifier and your update feed. Set any of these in the environment:

| Variable | Meaning |
| --- | --- |
| `APPLE_TEAM_ID` | Your ten-character team identifier. |
| `DOWNLOADS_URL` | The HTTPS folder your downloads and `appcast.xml` are served from, ending in a slash. |
| `SPARKLE_ED_PUBLIC_KEY` | The base64 of Sparkle's public key. Set it with `DOWNLOADS_URL`. |
| `KEYCHAIN_ACCESS_GROUP` | A keychain access group, as above. |

The script checks the shape of each value and never prints one.

## Release

Releases come from Git tags, and the version lives only in the tag. `v1.2.0` is a release. `v1.2.0-rc1` is a candidate
that goes to the `beta` channel of the appcast and not to the stable download. The tag must be on `main`.

To set up releases:

1. Create the `release` environment with yourself as a required reviewer, and let only tags that match `v*` deploy to it:

   ```sh
   repo=$(gh repo view --json nameWithOwner --jq .nameWithOwner)
   gh api -X PUT "repos/$repo/environments/release" --input - <<JSON
   {"reviewers":[{"type":"User","id":$(gh api user --jq .id)}],"deployment_branch_policy":{"protected_branches":false,"custom_branch_policies":true}}
   JSON
   gh api -X POST "repos/$repo/environments/release/deployment-branch-policies" -f name='v*' -f type=tag
   ```

   Without the reviewer, anyone who can push a `v*` tag can run a workflow of their own with the environment's secrets.
1. Add a tag ruleset so that only repository admins can create, move or delete a `v*` tag. The environment admits any
   `v*` tag, and a tag's own workflow decides what runs, so without the ruleset anyone with write access can reach the
   secrets by pushing a tag:

   ```sh
   gh api -X POST "repos/$repo/rulesets" --input - <<'JSON'
   {"name":"Release tags","target":"tag","enforcement":"active","conditions":{"ref_name":{"include":["refs/tags/v*"],"exclude":[]}},"rules":[{"type":"creation"},{"type":"update"},{"type":"deletion"}],"bypass_actors":[{"actor_id":5,"actor_type":"RepositoryRole","bypass_mode":"always"}]}
   JSON
   ```

1. Add these secrets to the environment:

   | Secret | Meaning |
   | --- | --- |
   | `APPLE_DEVELOPER_ID_P12` | Your Developer ID Application certificate and key, exported as a `.p12` and base64 encoded. |
   | `APPLE_DEVELOPER_ID_P12_PASSWORD` | The password of that file. |
   | `APPLE_NOTARY_KEY` | The App Store Connect API key (a `.p8` file's contents). |
   | `APPLE_NOTARY_KEY_ID` | The key's identifier. |
   | `APPLE_NOTARY_ISSUER_ID` | Your issuer identifier. |
   | `APPLE_TEAM_ID` | Your team identifier. |
   | `SPARKLE_ED_PRIVATE_KEY` | The base64 of Sparkle's 32-byte private key. |
   | `SPARKLE_ED_PUBLIC_KEY` | The matching public key. The workflow checks that the two match. |
   | `DOWNLOADS_URL` | The public HTTPS folder of the bucket, ending in a slash. |
   | `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` | An R2 API token for the bucket. |
   | `R2_S3_ENDPOINT`, `R2_BUCKET` | The bucket's S3 endpoint and name. |
   | `KEYCHAIN_ACCESS_GROUP`, `PROVISIONING_PROFILE_ID` | Only if you use a keychain access group. The workflow fetches the profile by its identifier with the App Store Connect key, which must be allowed to read profiles. |

1. Push a tag:

   ```sh
   git tag v0.1.0
   git push origin v0.1.0
   ```

The workflow builds and signs the app, notarizes it, makes a disk image, signs that for Sparkle, creates a GitHub release,
and uploads the files. It uploads the disk image first and the appcast last, so the feed never names a file that isn't
there yet.

To rehearse a release without publishing, run the **Release** workflow by hand (**Actions > Release > Run workflow**). It
runs the same steps as a dry run: ad hoc signing, a throwaway Sparkle key, a fixture feed and no upload, and it reads no
secret. A pull request that changes the release workflow, `Scripts/release/`, `Config/` or `App/Info.plist` runs the
part that needs no secret inside **Build and test**: it archives Release signed ad hoc and checks the app against what a
release promises.

## Continuous integration

`ci.yml` runs on every pull request and every push to `main`:

- **Classify changes** skips the Mac job for a change that can't affect the build, such as documentation.
- **Lint Swift** and **Lint workflows and scripts** run on Linux. They check formatting, run actionlint and ShellCheck,
  check that the dependency pins agree, and run the Python tests.
- **Build and test** is the only macOS job. It builds the app and each package's tests once, with the Debug configuration, and
  runs the tests from that build. It builds Release only when a change touches what the release reads: then it also runs the
  release scripts' tests and archives Release signed ad hoc, which checks the app against what a release promises.
- **Full CI** is the roll-up to require in a branch ruleset. On a draft it's named **Draft CI**.

Add a ruleset that requires **Full CI** and **Pull request description**. `pr-description.yml` checks that a pull request body
has the sections Summary, Changes, Testing, Notes for reviewers and Checklist.

## Layout

| Path | What it holds |
| --- | --- |
| `App/` | The app target. |
| `Packages/MarfaConnection/` | The connection to a Marfa. |
| `Packages/Updates/` | The Sparkle updater. |
| `*.xcworkspace` | The project and both packages together, so one scheme builds the app and runs each package's tests. |
| `Config/` | Build settings. |
| `Scripts/` | Setup, configuration, lint, checks and the release scripts. |
| `.github/` | Workflows and Dependabot settings. |

`AGENTS.md` describes the rules the code follows and the review rules. `CLAUDE.md` links to it.

## License

Apache License 2.0. See [LICENSE](LICENSE).
