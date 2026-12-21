# Privacy

<p align="center">
  <img src="readme-assets/peel-settings-privacy-and-hosts.png" width="900" alt="Settings in Peel, on Privacy: what Peel sends, and every address Peel or Homebrew may contact, with the reason for each">
</p>

Peel sends no analytics and has no account. On its own, it goes online only to check your apps, and itself, for
updates, and you can turn that off. Settings > Privacy shows what Peel sends and every address it or Homebrew may
contact.

## What an update check sends

- Each check asks about one app alone. It asks the update feed of that app, the catalog of Microsoft AutoUpdate for
  Microsoft Excel, Word, PowerPoint, Outlook, and OneNote, or the App Store for an app that came from the App Store.
- It says only that Peel is asking. It does not send the version of the app or of Peel, or anything about your macOS
  or your languages.
- The App Store is told a country, since its answer depends on it. For an iPhone or iPad app, that is the country
  of the store it came from, which the App Store records beside the app. Otherwise it is the region of your Mac.
- Every check uses HTTPS. A feed that sends the check elsewhere is followed only to another HTTPS address.
- Taken together, the checks show the App Store which of its apps you have, GitHub which of your apps update
  through it, and Microsoft which of those five apps you have.

## Release notes

When an update is waiting, Peel also reads the page of release notes that the feed of the app names. When Homebrew
found the update, Peel also reads the feed of the app, where the notes are named. It does this once per version, and
again hours later only when the server did not answer. Peel keeps the notes, so they show with no connection.

- When a feed names a page of notes for each language, Peel asks for the one in your language. The server that
  keeps those pages can then tell which language you read.
- Nothing in the notes is loaded or run. Peel shows their text, and a link in them opens only when you click it.

## How Peel updates itself

Peel checks for its own updates with Sparkle. It reads the signed feed of Peel on GitHub over HTTPS, saying only
that Peel is asking. It downloads a new version only when you choose to install it. Before installing, it checks
that the download is signed the way Peel is.

## Homebrew

Homebrew goes online only when you ask it to: to update, to upgrade, to repair its taps, or to scan for
vulnerabilities. There is one more case: when a failed update left its own copy of Ruby behind, Homebrew gets that
copy again before it answers Peel.

- Repair Taps asks the repository of each tap whether its main branch was renamed.
- The vulnerability scan, which Homebrew runs as `brew vulns`, is the one time a list of what is installed leaves
  your Mac all at once. For each formula it can check, it tells `api.osv.dev` the address of the source repository
  of the formula, and the release tag or version it was built from.
- Peel runs Homebrew with its analytics turned off. Your own Homebrew settings (a `brew.env` file) can change what
  Homebrew does, analytics included. The Homebrew page then says what they change.

## Turning the checks off

Turn off Check for app updates in Settings, and Peel contacts nothing on its own. 2 things still check when you
ask, whatever that switch says: Check for Updates in the Peel menu asks about Peel, and the `peel updates` command
checks whenever you run it.

## Report an Issue

Report an Issue, in the Help menu, opens the GitHub form for a new issue. 3 things are already filled in: the version
of Peel, your macOS version, and a table of what Peel read on this Mac and how Peel is set. The table is in fixed
words: the page that was open in Peel, whether your Mac has Apple silicon or Intel, whether Full Disk Access and App
Management are on, the state of the helper, whether your account is an administrator, whether your home folder is on
the startup disk, how many app folders you added, whether the Finder extension and Check for app updates are on, how
many tweaks are turned on in Peel, and whether you changed anything in Settings > Applications. No path, name, or app
is among them. They are in the address the browser opens, so GitHub sees them as the page loads. They are posted only
if you send the issue.

## What Peel keeps on your Mac

Peel keeps its own records in `~/Library/Application Support/Peel`:

- History, and the journal written beside it as items move
- the refusals, what Homebrew deleted when Peel ran it, and what an uninstall left for an administrator
- the apps Peel remembers and their signing teams
- the exclusions, the app folders, and the Homebrew you chose
- what you told Orphaned Files an item belongs to
- the Dock tiles an uninstall took out
- the notes of waiting updates, and what Duplicates has read
- the copies of settings a reset saves
- the totals of what Peel has moved since it was installed

Nothing in them leaves your Mac, and Remove Peel moves them to the Trash with the rest of Peel. Peel keeps its
settings in its preferences, with a few notes such as the last answer of each update check.
[ARCHITECTURE.md](ARCHITECTURE.md#what-peel-writes-on-disk) lists every file Peel writes.

A record of something Peel moved, held back, or was told about holds the path of that item. Such a path can lie in
Desktop, Documents, Downloads, or another folder macOS makes an app ask for. A saved copy of settings holds whatever
the app kept in its settings.

Like any file of yours, these records can be read by every program that runs as your account. So a program that
macOS keeps out of those folders can still read the paths written in the records.

### The key in your keychain

Peel also keeps one key in your keychain, named Peel History. With it, Peel seals each record of History, so Put
Back can tell a record another program wrote.

- Only the Peel app reads the key, and it never leaves your Mac.
- Remove Peel deletes it once History is in the Trash. If the key stays, Remove Peel says so, and you can delete it
  in Keychain Access.

### What the helper writes

The Peel helper keeps its own record of what it moved, in a folder only root can read. For each request it also
writes a line to the log of your Mac, which Console shows. The line says what the helper was asked to do, for which
account, and what came of it. Nothing in the log leaves your Mac.

- The path of an item the helper left in place is not shown there: the log marks it as private.
- A request about a background service from another maker names that service, by its label or by its file in
  `/Library/LaunchDaemons`

## Every address Peel or Homebrew may contact

| Address | Why |
|---|---|
| `itunes.apple.com` | The latest version of an app from the App Store. No other app is ever asked about. |
| `github.com` | The update feed of Peel itself, release feeds of apps that update through GitHub, and wherever GitHub sends the download. Homebrew also updates itself and its taps from here when you ask it to, Repair Taps included. A tap you added from another address is updated from that address. |
| `update.code.visualstudio.com` | The latest stable version of Visual Studio Code, asked about only while it is installed. |
| `res.public.onecdn.static.microsoft` | The catalog of Microsoft AutoUpdate for Microsoft Excel, Word, PowerPoint, Outlook, and OneNote, each asked about only while it is installed. |
| `api.github.com` | When you ask Homebrew to update or upgrade, it first asks here whether Homebrew itself, and each tap kept on GitHub, has changed. |
| `formulae.brew.sh` | The list of packages Homebrew keeps, when you ask Homebrew to update or upgrade. |
| `ghcr.io` | Where Homebrew downloads the packages it upgrades, and wherever it redirects. A package with no ready-made build for your Mac downloads its source from the address its formula names, and a cask comes from the address of its maker. |
| `api.osv.dev` | The database of known vulnerabilities that the Homebrew scan checks your formulae against. |
| The update feed of each app | The address written inside the app, such as a Sparkle feed, and wherever it redirects. When an update is waiting, also the page of release notes the feed names. |
