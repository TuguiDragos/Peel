# Contributing to Peel

Thank you for wanting to help.

> **Working with a coding assistant?** Give it [AGENTS.md](AGENTS.md) before the first change, and have it work by
> those rules. Many assistants read that file by themselves. The rules bind every change, with an assistant or
> without, so read it yourself too.

Peel removes files from Macs, so a bug in it can take away something somebody wanted. That is why every problem is
proved before anything changes, a test fails before the fix is written, and the result is checked where it shows.
[AGENTS.md](AGENTS.md) describes each step.

> [!NOTE]
> Peel is a personal project, so a redesign, or any other radical change to its interface, will not be considered.
> Small visual fixes are welcome: a line that does not look right, or a text that is not well placed. Outside the
> interface, almost any contribution is welcome.

## What you need

- macOS 26 or later. Peel is built with the macOS 27 SDK and runs on macOS 26 and later. Every release is tested by
  hand on those versions, so there is no code for an older macOS.
- Xcode 27 or later, with Swift 6.4.
- A team to sign with, even a free one.
- 2 dependencies. Xcode fetches swift-argument-parser (from Apple) by itself. Sparkle, which updates Peel, is
  built from its source once, before the first build.

## Build and test

### Build

```bash
zsh Scripts/build_sparkle.sh
xcodebuild -project Peel.xcodeproj -scheme Peel -configuration Debug -destination "platform=macOS,arch=$(uname -m)" \
  -derivedDataPath build/DerivedData DEVELOPMENT_TEAM=YOUR_TEAM_ID build
```

- The project names my team, so build with yours. Add `DEVELOPMENT_TEAM=YOUR_TEAM_ID` as above, or choose your team
  under Signing & Capabilities for each of the 4 targets the Peel scheme builds. To run the app tests and the
  accessibility audit, do the same for PeelTests and PeelUITests. Leave that change out of your commits.
- launchd starts the helper only as the team named in `Support/com.tuguidragos.Peel.Helper.plist`
  (`SpawnConstraint`). To install the helper you build, put your team there as well, again outside your commits.
- Sparkle is built at the commit `Scripts/build_sparkle.sh` names, with arm64e and without its XPC services. When
  that commit changes, move `build/SparkleSource` to the Trash first, since the script refuses a checkout at any
  other commit, then run it again. Until then a build of Peel stops and names both versions.

### Test

The package tests need no signing:

```bash
swift test --package-path Packages/PeelCore -Xswiftc -warnings-as-errors
```

The app has models of its own, tested inside Peel. The PeelTests scheme launches a Debug build of Peel with
`PEEL_HOSTS_TESTS` set, which a Release build ignores, so Peel starts nothing and shows nothing:

```bash
xcodebuild -project Peel.xcodeproj -scheme PeelTests -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData DEVELOPMENT_TEAM=YOUR_TEAM_ID test
```

Build and test after every change, not only at the end.

### After a change

- Run `python3 Scripts/sync_localizations.py` after a Debug build, so the string catalogs match the strings in the
  code. `--check` says what would change without writing anything. Without a fresh build the script refuses to run,
  rather than empty the catalogs.
- Run `python3 Scripts/generate_manual.py` after changing anything `peel` says about itself: a command, an option,
  or a line of its help. It writes the manual page, `Support/peel.1`, from the tool just built.
- Run `python3 Scripts/translate_site.py` after changing the English page of the site, `docs/index.html`, or a
  translation in `Localization/Site`. It writes the page of every other language and the sitemap.

The first 2 scripts read the Debug build in `build/DerivedData`, which the build command above makes. A build from
the Product menu in Xcode goes elsewhere.

### Before you propose a change

Run what the Checks workflow runs as well:

```bash
xcodebuild -project Peel.xcodeproj -scheme Peel -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/ReleaseCheck CODE_SIGNING_ALLOWED=NO ENABLE_POINTER_AUTHENTICATION=YES \
  MACOSX_DEPLOYMENT_TARGET=26.0 build
xcodebuild -project Peel.xcodeproj -scheme PeelUITests -configuration Debug \
  -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData DEVELOPMENT_TEAM=YOUR_TEAM_ID \
  build-for-testing
python3 Scripts/sync_localizations.py --check
python3 Scripts/generate_manual.py --check
```

The Release build is there because some Swift checks run only on optimized code. Its 2 settings,
`ENABLE_POINTER_AUTHENTICATION=YES` and `MACOSX_DEPLOYMENT_TARGET=26.0`, go on the command line because only the
command line reaches the Swift packages. `Scripts/release.sh` passes both.

## Where things live

Everything that decides and acts is in `Packages/PeelCore/`, with the tests.

<details>
<summary><strong>Every folder, and what it holds</strong></summary>

<br>

- `Peel/`: the SwiftUI app, with its pages (`Views/`) and their models (`Model/`).
- `PeelHelper/`: the privileged helper, a thin entry point that runs as root. Read its rules in
  [AGENTS.md](AGENTS.md) before touching it.
- `PeelFinder/`: the sandboxed Finder Sync extension.
- `PeelCLI/`: the `peel` command-line tool, a thin entry point.
- `PeelTests/`: the tests for the app models, run inside Peel.
- `PeelUITests/`: the accessibility audit, run by hand before a release.
- `Peel.xcodeproj`: the Xcode project, with its 3 schemes: Peel, PeelTests, and PeelUITests.
- `Packages/PeelCore/`: `PeelCore` scans, matches, and removes. `PeelPrivileged` is the part the helper shares.
  `PeelCommandLine` holds the `peel` commands. `PeelLink` is the `peel://open` link the Finder extension sends and
  the app reads.
- `Localization/`: every translation, and nothing else.
- `Support/`: the Info.plists, the launchd property list for the helper, and the manual page for `peel`
- `Logo/`: the only source of the logo. It holds the app icon (`Peel.icon`), the icon of a Debug build
  (`PeelDebug.icon`, a blueprint of it), and the glyph for the menu bar and the Finder menu (`Logo.xcassets`).
  `export.sh` renders the app icon as a light picture and the dark one the README shows.
- `Scripts/`: the scripts that build Sparkle, keep the catalogs and the manual page in step with the code, run the
  package tests as the Checks workflow runs them, set the version, write the site in every language, tell the search
  engines which of its pages changed, and make and check a release.
- `Terminal/`: the Terminal themes and the pictures TERMINAL.md shows.
- `readme-assets/`: the screenshots and pictures the documents show.
- `.github/`: the Checks workflow and the fewest tests it accepts (`test-floor.txt`), the monthly count behind the
  downloads badge in the README, the workflow that tells IndexNow which pages of the site changed, the Dependabot
  settings, the issue and discussion forms, the pull request template, CODEOWNERS, which asks for my review of
  every pull request, and the sponsor links in FUNDING.yml.
- `docs/`: the Peel website, peel.tuguidragos.com. Its English page is written by hand, and the page of each other
  language is written from it.
- `memorial/`: the story of how Peel was made, which the README links to.
- The documents, at the root. [README.md](README.md) says what Peel is and how to get it, [GUIDE.md](GUIDE.md) what
  each tool does, [PRIVACY.md](PRIVACY.md) what Peel sends, and [SAFETY.md](SAFETY.md) what it protects.
  [TERMINAL.md](TERMINAL.md) shows every Terminal theme and setting, [SECURITY.md](SECURITY.md) says how to report a
  vulnerability, and [CHANGELOG.md](CHANGELOG.md) what each release changed. [ARCHITECTURE.md](ARCHITECTURE.md)
  explains how the parts fit together, and [AGENTS.md](AGENTS.md) holds the rules.

</details>

## The rules, in short

[AGENTS.md](AGENTS.md) has each of them in full, and tests enforce most. If a change makes one fail, the rule is
right and the change is wrong.

- **Nothing that belongs to the user is ever deleted for good.** Every removal goes to the Trash through
  `TrashService` and is recorded, so History can put it back.
- **What nothing could bring back is refused**, whoever asks: keychains, crypto wallets, Mail, Messages, photo
  libraries, and the rest [SAFETY.md](SAFETY.md) lists.
- **Only what belongs to the app alone is selected for the user**, by its identifier or its name. A match Peel is
  unsure of, anything another installed app shares, and anything that may exist nowhere else is shown with its reason
  and left to the user.
- **Prove the problem on a real Mac before changing anything**, write a test that fails first, fix the cause, and
  check the result where it shows.
- **Tests run as Peel runs**, on the real Mac, with made-up apps and a temporary home, never your own files.
- **A fix is for every macOS, and a visual change is for macOS 27 alone.** A visual bug whose cause holds on
  macOS 26 too is fixed on both. Any other change to how Peel looks goes in the macOS 27 branch and leaves the
  macOS 26 code as it is.
- **Every translation lives in `Localization/`**, in the words macOS itself uses in each language.
- **Nothing names another cleaner or uninstaller, or compares Peel with one**, except the thanks in the README to
  the apps that inspired it.
- **Few comments, lines within 120 columns, American English, no em or en dashes, and no dead code.**

## Proposing a change

1. For anything beyond a small fix, ask first, so nobody writes something that will not be taken.
   [Report a problem](https://github.com/TuguiDragos/Peel/issues/new/choose) with the bug report form, or
   [describe an idea](https://github.com/TuguiDragos/Peel/discussions/new?category=ideas) in Discussions, under Ideas.
2. One change per pull request, with a description of what goes wrong without it.
3. Say how you tested it. "Tests pass" is not that. "This test failed before the change and passes after, and I
   checked it on a real install of X" is.
4. If something could not be checked on your Mac, say what and why, and I will check it.
5. If you found the behavior in the Apple documentation or in a man page, quote it. Every decision in Peel is meant
   to be traceable to something outside it.
6. If an assistant helped, say so in the pull request, and exactly how: what it wrote, what it reviewed, what it
   translated, and what you checked yourself. If none did, there is nothing to say.

## Reporting a security problem

Please do not open an issue, a discussion, or a pull request for it. [SECURITY.md](SECURITY.md) says how to report
it privately.

## Code of conduct

Everyone taking part is expected to follow the [Code of Conduct](CODE_OF_CONDUCT.md)

## Licensing of contributions

Peel is free software under the GNU General Public License, version 3 or later, and it will stay free. It is not
sold and has no paid edition.

What you contribute is under the same license as the rest of Peel, as the [GitHub Terms of
Service](https://docs.github.com/en/site-policy/github-terms/github-terms-of-service#6-contributions-under-repository-license)
say for any repository with a license. By contributing, you are saying it is yours to give. There is no copyright
assignment and no agreement to sign, because your work will never be put under another license.
