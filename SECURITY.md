# Security

This is the security policy of Peel: how to report a vulnerability, what happens after, and what is in scope. What
Peel protects, and how, is in [SAFETY.md](SAFETY.md)

## Reporting a security problem

Report it privately on GitHub, with
[Report a vulnerability](https://github.com/TuguiDragos/Peel/security/advisories/new) on the Security and quality tab
of the repository, or email **contact@tuguidragos.com** with "Peel security" in the subject line.

Do not open a public issue, a discussion, or a pull request for a security bug. Do not post it anywhere public until
the fix ships or 90 days have passed since your report, whichever comes first, as
[Coordinated disclosure](#coordinated-disclosure) explains.

Please include, as much as you have:

- The version of Peel and the build number, from About.
- Your macOS version and whether the Mac is Apple silicon or Intel.
- Which component: the app, the privileged helper, the Finder extension, the `peel` command, or Sparkle.
- What an attacker gains, and what they need to start with. State plainly whether the attack needs a local
  unprivileged process, an administrator account, or a user action.
- Steps to reproduce, and a proof of concept if you have one. A short script or a small sample app is worth more
  than a description.
- How you want to be credited, or that you would rather stay anonymous.

Send it in plain text. Attachments are fine. Encryption is available on request. There is no published key yet, so
ask, and I will set one up before you send anything sensitive.

If you get no reply within 5 days, send it again. Mail gets lost, and I am the only one reading it.

## What you can expect

| Stage | Target |
| --- | --- |
| Acknowledgment that your report arrived | 2 working days |
| First assessment: confirmed, not confirmed, or need more detail | 7 days |
| Fix released for a confirmed high-severity issue | 30 days |
| Fix released for anything else confirmed | 90 days |
| Public disclosure | when the fix ships, or 90 days from your report, whichever is first |

These are targets, not contractual promises. If a fix is going to be late, I will tell you why and give you a new
date.

## Coordinated disclosure

Peel follows coordinated disclosure:

- You report privately. The issue stays private while it is fixed.
- **90 days** after your report, you are free to publish, whether or not a fix exists. You do not need permission.
  If I need more time and ask you for it, you can say no.
- If you are the one who needs more than 90 days, for your own reasons, say so, and I will respect that.
- 90 days is a common deadline, and Google Project Zero uses it. CERT/CC publishes sooner, 45 days after a report.
  CISA may publish 45 days after it first tried to reach a vendor that does not answer. The Zero Day Initiative
  gives a vendor 120 days.
- If the bug is already being exploited, waiting 90 days helps no one. Say so in your report. The fix and the
  advisory then go out as fast as I can build them, and disclosure happens early on purpose, so people can protect
  themselves.
- The advisory names you as the reporter, with a link if you want one, unless you ask not to be named.

There is no bug bounty and no payment. You get credit, a fast fix, and a straight answer.

## Supported versions

Peel is a single line of releases, and only the latest release gets security fixes. There are no long-term support
branches, and there will not be any. If you are on an older build, the fix is to update.

Peel requires macOS 26 or later. An issue that only reproduces on an unsupported macOS version is out of scope.

## Scope

Peel is not sandboxed and is distributed outside the Mac App Store. Releases are signed with a Developer ID and
notarized by Apple. Peel has 4 pieces of its own, and carries Sparkle, which updates it:

- **Peel.app**: the interface, running as you.
- **com.tuguidragos.Peel.Helper**: a system daemon registered with `SMAppService`, running as **root**, reachable
  only over an XPC Mach service.
- **PeelFinder**: a sandboxed Finder Sync extension that opens `peel://open?path=`
- **peel**: a command-line tool inside `Peel.app/Contents/Helpers`. It never talks to the helper.
- **Sparkle**: the framework in `Peel.app/Contents/Frameworks`, with its programs Autoupdate and Updater.app, which
  install an update of Peel once you choose it.

### In scope

Anything that gets code or file operations to run with privileges the attacker did not already have, and anything
that destroys data that cannot be recovered.

#### The privileged helper

This is the part that matters most. Each of these is in scope:

- **Acting for a program other than Peel.** The helper serves only an app that has the identifier of Peel, is signed
  with Developer ID by my team, cannot be debugged, and is no older a build than the helper itself. Where that copy
  sits does not matter. Defeating this code-signing requirement on the XPC peer, or replaying or forging a
  connection, is in scope.
- **Acting for an account that is not an administrator, without the approval of an administrator.** Every account on
  the Mac can reach the Mach service of the helper, by design. The helper answers an administrator. It answers
  another account only for a request that carries the approval of an administrator in force for
  `system.privilege.admin`, checked again with each message.
- **Touching a path outside the locations `PrivilegedPathPolicy` allows.** That covers path traversal, `..`
  handling, symlink or hardlink following, mount tricks, firmlinks, or a race between the check and the file
  operation (TOCTOU).
- **Using the restore path** to write attacker-controlled content into a location that a root process later loads
  code from.
- **Downgrade attacks.** Getting the helper to answer a copy of Peel that is older than the helper, unsigned, signed
  by anyone else, or debuggable. A copy as new or newer, signed the same way, is served wherever it sits, by design.
  Getting an older helper to move or put back anything once a newer one has run on the Mac is in scope too, unless an
  administrator removed the file that notes it, as [GUIDE.md](GUIDE.md#setting-up-the-helper) says.
- **Argument injection or unexpected behavior** in the 4 operations that move none of your items. One runs
  `launchctl` for a launch daemon (bootstrap, bootout, kickstart, enable, and disable). One reads which team signed
  the program such a daemon runs. One makes your Trash on the startup disk. One moves the ledger of the helper to the
  Trash for Remove Peel.
- **A root daemon left behind.** Anything that leaves a root daemon installed, running, or reachable after Remove
  Peel. One case is known: a Peel dragged to the Trash leaves its helper registered, as
  [GUIDE.md](GUIDE.md#uninstall-peel) says, until it is put back and removed with Remove Peel.
- **Installing, replacing, or removing the helper from an account that is not an administrator**, without the
  approval of an administrator. One case is by design. On macOS 27, while macOS has no record of the helper, such an
  account installs it without the approval Peel itself asks for, since macOS asks an administrator before the helper
  runs. If macOS lets the helper run without asking, Peel asks then, and unregisters it unless an administrator
  approves.

#### Destruction of data

- **Deleting for good what should have gone to the Trash.** The few things Peel deletes, or cannot undo, by design
  are listed in [SAFETY.md](SAFETY.md#peel-itself-deletes-nothing-of-yours)
- **A bypass of `RemovalGuard`** that reaches anything [SAFETY.md](SAFETY.md) lists under "What Peel will never
  remove".
- **A bypass of the Exclusions** the user set.
- **App Reset going too far.** Touching anything it did not list, or the `Documents` or `Autosave Information` of a
  container. Taking the data an app keeps for the user (its `Application Support` folder, group containers, or
  application scripts) without being asked.
- **Duplicates taking the last remaining copy of a group.**

#### The other components

- **The ways into Peel.** Path injection, argument injection, or unintended navigation through the `peel://` URL
  scheme, from the Finder extension, from any other process on the Mac, or from a web page. The same through the
  other ways in: an app dropped on Peel or opened with it, and the actions it gives Shortcuts.
- **The Finder Sync extension.** A sandbox escape.
- **The `peel` command.** Hijacking it, or getting it to perform an operation that should require the helper.
- **Update feeds.** Peel fetches update feeds whose addresses come out of each scanned app: a Sparkle feed in its
  `Info.plist`, or the `app-update.yml` of an Electron app. When an update is waiting, it also fetches the page of
  release notes the feed names, which it reads as HTML, Markdown, or plain text. A malicious feed or page that causes
  memory corruption, an exploitable crash, a file write, or code execution, or that leaks data off the Mac, is in
  scope.
- **Data leaving the Mac.** Leaking the list of installed apps, file paths, or scan results of a user, beyond what
  [PRIVACY.md](PRIVACY.md) describes.
- **The updates of Peel itself.** Getting Peel to install, or to offer, any of these: an update that is not signed
  as an update of Peel, an update older than the copy installed, an installer package, or an update from anywhere but
  the signed feed of Peel. Signed as an update of Peel means signed with the update key of Peel. When that key
  changes, Sparkle also allows a disk image signed with my Developer ID.
- **A flaw in Sparkle that reaches Peel.** Peel updates itself with Sparkle, so that is in scope too, and I pass it
  on to the Sparkle project. One thing is by design in Sparkle. A feed whose signature has kept failing for 20 days
  is read without its release notes or its critical mark, so that a changed key can still reach every copy. What it
  offers installs only when it is signed as above.

#### What Peel reads, runs, and writes

**Files Peel does not trust.** To decide what is what, Peel reads these files from apps, projects, and disks:

- the property lists and product files of other apps (`product-info.json`, `product.json`)
- the `package.json` of an Electron app, read from the index of its `app.asar` without extracting the archive, or
  from its `app` folder
- the headers of their programs (Mach-O)
- the directory of a ZIP archive, read without extracting it
- the first line of a crash report
- the index of a Git repository, and its `config`
- the file of a launch job
- the native messaging manifest of a browser
- the package definitions Homebrew and its taps give, whose paths an uninstall lists
- the `brew.env` files of Homebrew
- the preferences of Terminal
- the settings files of the tools whose caches Developer lists (`.npmrc`, `.yarnrc`, `.yarnrc.yml`, the
  `config.yaml` of pnpm, the `env` of Go), which say where a cache was moved
- the shell startup files, read after a removal for the lines that still name what moved
- the database macOS keeps of where downloads came from, read for `peel inventory` and Export

One of them that causes memory corruption, an exploitable crash, or a wrong answer about what may be removed is in
scope.

**Programs Peel runs with what a scan found.** These are `defaults`, `launchctl`, `tccutil`, `pkgutil`, `pluginkit`,
`mdutil`, and `diskutil`, and also `brew`, including one chosen in Settings. Peel gives them the identifier of an app,
a package, or an extension, the label of a launch job, or a path. Getting one to run with arguments an attacker
chose, or getting Peel to run another program, is in scope.

**Programs of your account that Peel runs.** These are `brew`, Git, and zsh. The Terminal page asks zsh, when you
press Ask zsh, which startup files it reads and which prompt they set, and zsh reads those files to answer.

- Any program of your account can rewrite these programs and files. macOS judges what a program may reach by the app
  that started it. So Peel starts each one as its own responsible process, and runs none that macOS did not start
  that way. What was given to Peel, such as Full Disk Access, is not theirs.
- The one exception is the upgrade or uninstall of a cask that you ask for. It replaces or removes an app, and needs
  the App Management permission of Peel to do it. Peel allows this only with a Homebrew in `/opt/homebrew` or
  `/usr/local`. The `brew` chosen in Settings is a file any program of your account can write. So for a Homebrew
  chosen elsewhere, Peel gives every upgrade and uninstall to run in Terminal.
- Getting one of these programs to reach what was given to Peel in any other way is in scope.

**What Peel writes besides moving files.** Each of these is in [SAFETY.md](SAFETY.md), under
[What Peel changes besides moving files](SAFETY.md#what-peel-changes-besides-moving-files) or, for the copies a reset
saves, under [Resetting an app](SAFETY.md#resetting-an-app):

- the Tweaks, which also restart the Dock, Finder, Control Center, or Window Manager
- the settings the Terminal page writes for Terminal, the shell, ssh, and Git
- the lists of the Dock, when Peel takes out the icon of an app that went, when History puts the icon back, and when
  Only apps that are running goes off in Tweaks
- the file of a launch agent of your account, when you edit it in Background Items and save
- the preference domains Peel forgets with `defaults delete`
- the copies of the settings of an app that a reset saves and puts back
- the record Launch Services keeps of an app, made before a privacy reset of an app it knows no copy of, and again
  for an app Put Back brings back
- the Time Machine mark Build Artifacts sets

Getting any of them to write anything but what the user chose, or to write it anywhere else, such as through a link,
is in scope.

#### The website and the old Homebrew tap

- peel.tuguidragos.com, which GitHub Pages serves from the `docs/` folder of this repository.
- `TuguiDragos/homebrew-tap`, the old tap, which only points `tuguidragos/tap/peel` to the official cask of
  Homebrew.

A way to change what either shows or installs, or to send its downloads anywhere but the releases of this
repository, is in scope. A problem in the cask itself goes to
[Homebrew](https://github.com/Homebrew/homebrew-cask/security/policy)

### Out of scope

The issues below matter, but they are not bugs in Peel.

- **Anything that needs root to begin with.** If the attacker is already root, they can do all of this without Peel.
- **Anything an administrator can already do on macOS.** `/Applications` is writable by any administrator by design.
  An administrator who can already delete an app has gained nothing by using Peel to delete it. An administrator
  doing what administrators do is not in scope.
- **What the helper does for an administrator, by design, once it is approved.** That is moving items in the folders
  `PrivilegedPathPolicy` allows to the Trash and back, making your Trash on the startup disk when your home folder is
  on another disk, running `launchctl` for the launch daemon of another developer, reading which team signed the
  program such a daemon runs, and moving its own ledger to your Trash for Remove Peel. Any other escalation from
  *administrator* to *root without an authentication prompt* is in scope.
- **Peel deleting what the user told it to delete.** The confirmation, the preselection rules, and the Trash are the
  safety net. A user who selects a checkbox and confirms is not a vulnerability. A bug that makes Peel select the
  checkbox *for* them, or that removes something not shown, is.
- **Bugs in macOS itself.** Report those to Apple at <https://security.apple.com/submit/>. See
  <https://support.apple.com/en-us/102549>. I cannot fix them here.
- **Bugs in third-party apps that Peel merely lists, scans, or reports on.** Report those to the developer of the
  app.
- **Physical access, evil-maid, and unlocked-Mac scenarios.**
- **Social engineering** of users, of me, or of anyone else.
- **Self-inflicted configurations**: SIP disabled, Gatekeeper disabled, a modified or re-signed build of Peel,
  running as root on purpose.
- **Missing hardening with no exploit path.** Peel is deliberately not sandboxed: it has to read the whole disk to
  do its job. A report saying "not sandboxed", "hardened runtime flag X is absent", or "library validation could be
  stricter" needs a working attack to be actionable.
- **Automated scanner output with no proof of concept.**
- **Denial of service** that only affects the person running Peel, and filling your own disk.
- **The tuguidragos.com website**, other than the site of Peel above. It is a separate thing. Email the same
  address, but do not expect it to be treated as a Peel report.

If you are not sure which side of the line something falls on, send it. Reporting too much is the right mistake to
make.

## Testing rules

Test on a Mac you own, with data you can afford to lose. Use a virtual machine if you can.

- Do not test against machines that belong to other people.
- Do not access, copy, or keep the data of anyone else. If you hit real personal data during testing, stop, delete
  what you have, and say so in the report.
- Do not run anything that degrades service for other people.
- Do not use a finding to extort.

## Safe harbor

If you follow this policy in good faith:

- Your research is authorized. I will not start or support legal action against you for accidental, good-faith
  violations of this policy.
- I will bring no claim against you for circumventing technical controls in Peel in the course of that research.
- If a third party takes legal action against you for work done in compliance with this policy, I will make it
  known that your actions were authorized.

2 limits:

- This covers only the claims that are mine to bring. It does not bind Apple, the developers of any other app you
  touch while testing, or anyone else.
- It does not override the law. You are still expected to comply with it.

If you are uncertain whether something you are about to do is covered, ask by email first.

This safe harbor is adapted from the disclose.io model terms, which are published under CC0:
<https://github.com/disclose/dioterms>

## Advisories and CVEs

A fixed vulnerability that could harm someone who does not update gets a GitHub security advisory, and the release
notes link to it. Smaller hardenings are listed under Security in the changelog.

If an issue warrants one, I will request a CVE through GitHub Security Advisories. GitHub is a CVE Numbering
Authority for open source projects hosted on GitHub. You are welcome to request the CVE yourself instead, and to be
named in the record. Say so in your report. If you would rather not wait, MITRE also takes requests directly.

## Contact

**contact@tuguidragos.com**

I read that mailbox myself. English only.
