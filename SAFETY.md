# Safety

Peel removes files, so the question that matters most is **whether Peel can take something you can't get back**, and
this page answers it: what Peel never removes, what it never deletes, what it changes besides moving files, what it
selects for you and what it leaves to you, how it keeps crypto wallets, what you can exclude, how a reset stays within
an app's settings, what it changes in Terminal's, the shell's, Git's, and ssh's settings, and what its helper, which
runs as root, may do.

In short:

- Peel moves files to the Trash, and History puts them back. Peel never empties the Trash.
- Peel never changes an app: no architecture, language, or file is taken out of a signed bundle, which macOS checks
  whole. It never purges memory, never runs the maintenance macOS schedules itself, and never deletes the logs macOS
  keeps of itself: the unified log, and what the system's own services write under `/Library/Logs`.
- What nothing could bring back, such as iCloud Drive, keychains, crypto wallets, Mail, Messages, and photo
  libraries, is refused, whoever asks.
- Peel selects for you only what it is sure, or nearly sure, is the app's and no other app's. What may exist nowhere
  else is shown with its reason and left to you.
- Nothing moves from under a program of yours that is using it.
- The few things History can't undo say so before you confirm them.
- The helper that runs as root does a few things only, for an administrator or with an administrator's approval, and
  checks everything again itself.

To report a way around any of this, see [SECURITY.md](SECURITY.md).

## What Peel will never remove

These folders are refused outright, wherever the request comes from: the app, the command-line tool, or the
helper running as root. The list lives in `ProtectedData.swift`, beside the helper rather than in the app,
because a program running as root must not depend on its caller to tell it what is irreplaceable.

In the Library of every account on the Mac and, for the last rows, in the home folder itself:

| Folder | Why |
| --- | --- |
| `Mobile Documents` | iCloud Drive. A file removed here is removed from every device you own. |
| `CloudStorage` | Dropbox, Google Drive, OneDrive, and the rest. Same reason. |
| `Application Support/CloudDocs`, `Application Support/FileProvider`, `Daemon Containers` | What iCloud Drive and File Provider keep about which files are on this Mac and which are in the cloud, and the containers of macOS's own services. Their services hold these open and make them again: removing one, or putting an old copy back, leaves iCloud Drive's records disagreeing with your files. |
| `Caches/CloudKit`, `Caches/com.apple.bird`, `Caches/com.apple.cloudd`, and every folder in `Caches` whose name begins with `com.apple.cloudkit` or `com.apple.FileProvider` | The same records, in the caches of iCloud's and File Provider's own programs. |
| `Keychains` | Your passwords and keys. |
| `Passes` | Wallet. |
| `Spelling`, `KeyboardServices` | Words you taught the Mac, and your text replacements. |
| `Autosave Information` | Work an app has not saved yet. |
| `Application Support/MobileSync` | iPhone and iPad backups. |
| `Application Support/AddressBook`, `Contacts` | Your contacts. |
| `Application Support/CallHistoryDB` | Your call history. |
| `Mail`, `Messages` | Your mail and your messages. A Mail plug-in in `Mail/Bundles`, or the copy Mail keeps of it in `Application Support/Mail/Plug-ins/Bundles`, where a plug-in from `/Library/Mail/Bundles` is copied to its own path repeated (`Library/Mail/Bundles`), which hold code and no mail, may go. |
| `Safari` | Bookmarks, history, reading list. |
| `Calendars`, `Reminders` | Your calendars and reminders, where older systems kept them. |
| `Photos` | The library macOS keeps of what people shared with you. |
| `Group Containers/` any of Apple's own | Where macOS 26 keeps notes, reminders, calendars, voice memos, the journal, and more. Apple moves these between releases, so they are recognized by their name (`com.apple.` after an optional team and an optional `group.`, `groups.`, or `systemgroup.`), not from a list. Only the restore images Apple Configurator keeps may leave: an `.ipsw` directly in its `Library/Caches/Firmware`, which macOS itself offers to delete in System Settings > General > Storage > iOS Files. |
| `Shortcuts` and its two group containers, `HomeKit`, `Accounts`, `Finance`, `IdentityServices` | Your shortcuts, your home, and your accounts and what they hold. |
| `Application Support/FaceTime`, `Application Support/CallHistoryTransactions` | Calls. |
| `Containers/com.apple.freeform`, `com.apple.journal`, Stickies' notes, Safari's own store | Boards, journal entries, stickies, and tabs. |
| `.Trash` | Already-deleted things are not Peel's to delete again. |
| `.ssh`, `.gnupg`, `.aws`, `.password-store` | Keys, credentials, secrets. |
| `.android/debug.keystore`, `.m2/settings-security.xml`, `.gradle/gradle.properties`, `.git-credentials` | One key or credential each, named on its own so the cache around it can still be cleaned: the file stays, and so does any folder that holds it. |
| The keys of desktop wallets and key tools: Bitcoin Core's `wallets` and `wallet.dat`, and those of Litecoin, Dogecoin, Dash, PIVX, Firo, Namecoin, Groestlcoin, Elements, Liquid, and Zcash; Monero's `wallets` and MyMonero's; the Electrum family's, Sparrow's, Wasabi's, Ginger's, Specter's, Ashigaru's, Bitcoin Safe's, and JoinMarket's; Exodus's `exodus.wallet` and `Backups`; Atomic, OneKey, Frame, Rabby, Stack Wallet, BlueWallet, My Wallet, Umami, Bisq, Haveno, Bison Wallet, Liana, Nunchuk, and Green; geth, Clef, Foundry, Hardhat, Ape, and Brownie keystores; the validator keys of Lighthouse, Prysm, and ethdo; the Lightning nodes; Cashu's ecash; and the Solana, Sui, Aptos, NEAR, Stellar, Starknet, Fuel, Avalanche, Tezos, Cosmos, Osmosis, Cardano, Decred, Chia, Grin, Kaspa, and Nano key files, 121 places in all | Lose one and what it holds is gone unless its seed phrase was kept somewhere else. Each is named on its own, read from the project's own documentation or source, so the key stays, and so does any folder that holds it, while what comes back on its own beside it, such as a downloaded blockchain, can still go. |
| `.config`, `.cache`, `.local`, `.kube` and its `config`, `.CFUserTextEncoding`, your shell's settings and history (`.zshrc`, `.zsh_history`, `.zsh_sessions`, `.bash_history`, and the like), and the settings of git and other tools (`.gitconfig`, `.gitignore_global`, `.netrc`, `.npmrc`) | Shared by many tools and owned by no app. They are never removed themselves; what one tool keeps inside `.config`, `.cache`, or `.local` still can be. |

Outside your home: everything inside `/System`, `/usr`, `/bin`, `/sbin`, and `/Library/Updates`, where macOS stages its
own updates, but for two things: a link that leads nowhere, directly in `/usr/local/bin`, `/usr/local/sbin`, or one of
the four folders of `/usr/local` that shell completions are linked into, which an app's tool or its completion leaves
there once the app is gone and the helper may take, or Peel's own link to its `peel` command, which Remove Peel hands
the helper (see [The helper that runs as root](#the-helper-that-runs-as-root)); and a folder directly in
`/usr/local/Caskroom`, the record Homebrew keeps of an app it installed on an Intel Mac, which goes with the app. And
these folders themselves, though not what is inside them: `/`, `/Applications`, `/Library`, `/Users`, `/Users/Shared`,
`/Volumes`, `/opt`, `/private` and its `var`, `tmp`, and `etc`, `/cores`, your home folder, every folder Peel searches,
such as `~/Library/Caches`, every folder on the way to one, such as `~/Library/Audio`, and every folder Space empties,
such as `/opt/homebrew/var/log`: each is looked inside and never moved whole. A browser's own data folder is not kept
for the folder inside it where the browser reads its extensions' manifests: it goes with the browser. Anything System
Integrity Protection guards, which macOS marks as restricted, is refused as well, and so is anything macOS marks so that
nothing can remove or rename it, such as the private folders it makes in your temporary folder for the processes it runs
in a sandbox. Peel lists such a folder in that temporary folder only when it is an app's, at its uninstall and in
Orphaned Files, left alone and saying that macOS removes it at the next startup.

Of the folder macOS keeps beside your cache and temporary folders (`X`), Peel looks at one thing only: a folder named
for the identifier of an app and `.code_sign_clone`, the copy of itself a browser built on Chromium, such as Chrome,
keeps there while it runs and can leave behind when it is stopped abruptly. Peel lists it with that app, at its
uninstall and, once the app is gone, in Orphaned Files, and only when it is a real folder named for that very app, never
for another app of the same maker or for Apple. While the app runs, Peel leaves it unselected. Nothing else in that
folder is read, listed, or moved, and the folder itself stays.

Peel never searches or changes what an app leaves in `/etc` or `/opt`, such as a rule for `sudo` in `/etc/sudoers.d` or
a path in `/etc/paths.d`. Before battery, Rancher Desktop, Postgres.app, Wireshark, SAP's Privileges, AnyDesk, or
XQuartz goes, and before Homebrew uninstalls the battery, Postgres.app, AnyDesk, or XQuartz cask, Peel names what of
it is on this Mac, as the maker's own pages or code name it, and the command that removes it. Nor does Peel change
the Mac's charging: before battery goes, it names `battery uninstall`, which turns charging back on if battery paused
it at a limit. Nor its packet capture devices: before Wireshark goes, or Homebrew uninstalls its cask, while ChmodBPF
is on the Mac, Peel names the command that runs the Uninstall ChmodBPF package inside Wireshark, which removes
ChmodBPF and the access_bpf group it lets capture network traffic.

Everywhere on the Mac: `/Library/Keychains`, the Mac's network settings in `/Library/Preferences/SystemConfiguration`,
the settings configuration profiles put in `/Library/Managed Preferences` (they are the profile's, not an app's), the
Trash macOS keeps at the top of every disk (`/.Trashes` and `/Volumes/<disk>/.Trashes`), whose contents are already
on their way out, as your own `.Trash`'s are, and any `.photoslibrary`, `.photolibrary`, `.migratedphotolibrary`,
`.musiclibrary`, `.tvlibrary`, `.imovielibrary`, `.fcpbundle`, or `.aplibrary`: somebody's whole photo, music, or video
collection. A folder with one of them a level or two inside stays too, since moving the folder would take the library
along, and the row says so instead of failing when you press the button. A browser profile with a wallet in it stays
the same way, and so does a folder that holds one a level or two down: see [Crypto wallets](#crypto-wallets). What
macOS keeps under Apple's own name (`com.apple.`) directly in `/Library/Preferences`, `/Library/LaunchDaemons`,
`/Library/LaunchAgents`, `/Library/PrivilegedHelperTools`, or `/Library/Application Support`, such as
`com.apple.loginwindow.plist`, stays as well: the Mac's own settings and jobs, which nothing but macOS makes again. Your
account's own settings for Apple's apps, in `~/Library/Preferences`, are yours: resetting an app clears them, after
saving a copy. Nothing inside an app moves on its own either, since Peel moves an app only whole: what a package put
inside an app is listed on Package Receipts and stays.

Anything that syncs to your other devices stays too, wherever it is: what iCloud or another cloud service keeps, such as
what is on your Desktop and in Documents when they are in iCloud Drive, and what is in a folder Syncthing, Resilio Sync,
Synology Drive Client, MEGA, Nextcloud, or Dropbox outside File Provider keeps in step, known by the entry each writes
at that folder's root (`.stfolder`, `.sync/ID`, `.SynologyWorkingDirectory`, `.megaignore`, Nextcloud's hidden `.sync_`
journal, `.dropbox.cache`) while that app is on this Mac: macOS knows it, or Syncthing's program runs or is where
Homebrew, MacPorts, or Syncthing's guide for macOS puts it (`~/bin`). Only the app keeps the folder in step, and its
entry stays behind when the app goes and comes along when a folder is copied, so an entry whose app isn't here counts
for nothing. The Trash would take it from your other devices too. Its row says so, File Search doesn't list it and says
how many such files it left out, and Duplicates lists such a copy marked Stays, never selected and never moved. Where an
app's entry is the reason, Peel names the app and the entry's path, in the app and from `peel`. Nextcloud's journal has
no fixed name, so Peel reads each folder on the way to find it, however many items it holds.

Also refused: work that an app keeps inside a *cache* folder and nowhere else. A JetBrains IDE and Android Studio keep a
history of your changes in `LocalHistory`, beside their caches, which no repository may hold, Deno keeps `localStorage`
and its key-value databases in `location_data`, Raycast keeps the images of your clipboard history in `Clipboard`
inside its cache folder, and Zellij keeps the sessions it can bring back after you quit in `session_info` inside its
own. Those folders, and any cache folder that holds one, stay: emptying "App Caches" in Space leaves them where they
are.

Peel finds a library, a browser profile with a wallet, or such work by looking a level or two inside a folder. So a
folder with a folder inside that macOS won't let Peel list stays too, since what is in there isn't known, and its row
says so. A folder with one inside holding more than 100,000 items, too many for that quick look, is never selected for
you, and when you move it to the Trash in the app, Peel first reads it whole, name by name, with Looked at and Stop in
the bar: it goes only when nothing there is something Peel protects, Stop leaves it where it is, and `peel` leaves it
where it is. An item that is no longer what the scan found when it is about to move, such as a folder replaced by a
link, stays too. A folder only an administrator can move is looked into by Peel's helper instead, as root, before it
moves it.

Also refused: a sandboxed app's own `Data/Documents`, which is where that app keeps *your* work, not its
settings. The rule holds for the folder around it too: while `Data/Documents` holds anything, or cannot be
read, the app's whole container stays, and Peel shows it with the reason instead of selecting it. The folders
of every account's home (Applications, Desktop, Documents, Downloads, Library, Movies, Music, Pictures, Public)
are never moved themselves, though what you choose inside them can be. Neither are the files of the global
preferences domain (`.GlobalPreferences.plist` and its twins): your language, keyboard, and scrolling settings,
which belong to no app.

### How the check can't be tricked

**Spellings of a path.** A disk is case-insensitive unless you went out of your way, so
`~/Library/mobile documents` is the same folder as `~/Library/Mobile Documents`; `/var` and `/private/var`
are one folder with two names; and a symbolic link in any parent gives a third. All of those spellings are
folded together before the check, and there are tests that try to get past it by each route.

**Names and objects.** macOS also reaches a file through names no list of spellings contains: a path can
follow `/.nofollow/` or `/.resolve/0/`, and `/.vol/<device>/<inode>` reaches a file by its numbers alone. The usual
way of resolving a path folds none of them, and the Trash takes a file under each. So Peel asks the system what it
calls the item, from an open descriptor rather than from the text, and asks the disk what the item *is*. The places
the table names in your home, `/Library/Keychains`, and each folder that stays itself are known by their device and
inode as well as by name, wherever a link leads them, and an item is refused when it, or any folder it really sits
in, is one of them. That also catches a file name that begins with a combining accent, whose start a text
comparison can't see. Every other rule on this page judges an item by its names: as written, where it really sits,
and as the system names it, spelled as the disk stores it.

**Between the check and the move.** A check made by name and a move made by name are two looks at the disk, and between
them a folder can be swapped for a link into Messages by anything running as you. So Peel holds the folder open, asks
the question again about the name the system gives that open folder, and moves the item through it: whatever the old
name leads to by then is not touched. What an uninstall, a reset, or Orphaned Files found stays when a folder between it
and the place its scan started from has become a link since: those scans walk into real folders alone, so what the link
leads to, on another disk perhaps, was never listed. A rename still takes whatever holds the name at that instant; for
Peel's own moves that is something your account could have moved anyway, and its helper, which moves what only root can,
checks each item once more in a folder only root can reach, as the section on the helper says. Putting an item back
holds the folder it returns to in the same way. The cost is that Finder's own Put Back does not know these items, since
only Apple's by-name call writes the note Finder reads; Peel's History puts them back, and in Finder they can be dragged
out. One move still goes by name, the first ever made on a disk, because that call is the only thing that makes a disk's
Trash. What it moved is then compared with what was judged, and a difference is reported instead of recorded.

The place Put Back writes to does not exist yet, so asking the disk about the file itself answers nothing. Peel
asks about the deepest folder on the way that does exist, with every link resolved, and gets back the name
the disk really uses. That also covers the letters a Mac's disk treats as the same (`ß` for `ss`, the long
`ſ` for `s`), which no lower-casing undoes. An item is judged where it sits, not where it points: moving a
link moves the link.

## Peel itself deletes nothing of yours

Peel itself never deletes anything of yours. It moves what it removes to the Trash, except what Homebrew deletes
itself, and records everything so History can put it back; History keeps the most recent 20,000 items, fewer when
their paths are very long. What it forgets is still in the Trash, and History says once how many older removals it
no longer lists. A removal of more than History can keep is refused before anything moves. Its record of what Peel
refused to move keeps the latest 5,000 items and says the same of what it no longer lists. What Homebrew deletes when
Peel runs it is listed in History under Deleted by Homebrew, at most the latest 1,000 commands, fewer when what Homebrew
said is long, each with what Homebrew said. Nothing there can be put back.
The space is freed when *you* empty the Trash: Peel never does that for you.

That includes what `pkgutil` and Homebrew would delete:

- An installer receipt you ask Peel to forget: the two files that make it up go to the Trash through the helper,
  where `pkgutil --forget` would have discarded them for good.
- The folder Homebrew keeps for an app it installed (`brew --caskroom`), with the links Homebrew made into it, which
  `brew uninstall` would delete: they go after the app, Homebrew stops listing the app, and History puts them back.
  The Homebrew page forgets a cask the same way when Homebrew still lists it but what it installed is not found: its
  apps are not where Homebrew put them anymore, so Homebrew cannot upgrade it, or, for a cask that installs no app,
  macOS has no receipt for its packages. Forget Cask moves its folder, and the links into it or into the old places of
  its apps, to the Trash.

A removal reaches History even when something cuts it short. Quitting Peel waits until History has it, `peel`
carries on through Control-C or a closed terminal until it has written History, and each item is written down
before it moves, on the drive ahead of the move, Peel's own moves and its helper's alike, and again once it has, so
one cut short by a crash, Force Quit, or a power cut still reaches History the next time Peel or `peel` opens it,
under the name of what it was removing, or, for a removal `peel` made, as an interrupted removal. When an item
can't be written down first, as on a disk that just filled up, it stays where it is, and so does everything after
it in that removal.

Right before anything moves, and again once a second while a removal of many items goes on, Peel looks at the files
and named pipes other programs of yours hold open, at the UNIX sockets they listen at, where their clients find them
by name, at the program each process runs, and at the script a program such as Node.js or Python was given to run,
and leaves where it is any file or folder with one of them inside, naming the program (an
app as Finder names it, or as Activity Monitor lists one with no icon in the Dock) and how to free the item: quit it,
in Activity Monitor for an app with no icon in the Dock, or, when launchd runs it as a job, stop it in Background
Items, since launchd starts such a program again. A build tool's daemon, which stays after a build and keeps
the tool's caches open, is named by its tool with the command that tool documents for stopping it: Gradle's and
Kotlin's stop with `gradle --stop`, Bazel's with `bazel shutdown`, and mvnd's with `mvnd --stop`.
Moving a database or a cache from under an agent, a daemon, or a server that is using it would break it. A program of
macOS's own, such as a service keeping its cache open, is named as macOS: nobody quits it, so the item stays where it
is. An app is code, which loses nothing when it moves, so a program that only reads inside it, as Safari reads an
app's Safari extension, does not keep it in place; one that runs from it or writes in it does. A folder only named
like an app, such as the web data or the cache an app keeps under its identifier, is no app, so a program reading
there keeps it in place. A program running from an app that uninstalls itself once it is moved, as Mullvad VPN, Citrix
Workspace, TeamViewer, BlueStacks, NoMachine, and IDrive do, doesn't keep that app in place, since their own uninstaller
stops it; one writing in it still does. A launch job that waits for an app to leave, which macOS starts as soon as the
app moves, keeps its file and its program where they are through that uninstall, since moving either would stop it
halfway. When nothing but an app's own background programs, the launch agents and daemons that run from inside it, keeps
the app in place, an uninstall stops them first and then moves the app, and starts them again if it still stays.
Peel itself counts too: whatever Peel runs from, and any folder holding it, stays, since only Remove Peel moves Peel.
Of programs that run as another account or as root, macOS's own among them, only the program can be seen, never the
files it holds open, which is why Space also leaves macOS's own caches unselected, and in the Library at the top of
the disk, where those programs keep theirs, does not list them at all. Neither you nor Peel can quit such a program,
so Peel never asks you to: what it runs from stays, and says so, until it is stopped in Background Items or by the
app's own uninstaller, or, for an app another user of this Mac has open, until it is quit in that user's account. A
disk image that is open right now, which macOS's disk image service holds under an account of its own, is known from
`hdiutil info`: it stays, and so does a folder holding it, until it is ejected.

The folder your account's crash reports are saved in, `~/Library/Logs/DiagnosticReports`, never moves: macOS's
analytics helper can't make it again once it is gone, and crash reports would stop being saved. Space offers only
the reports in it, as it does in `/Library/Logs/DiagnosticReports`. In `/opt/homebrew/var/log`, where Homebrew's
services write their logs, and in `/Library/Logs`, where services that run as root write theirs, Space offers files
alone, those in the folders there included, and never a folder: a service's installer or `brew services start`
makes the folder it logs into, and launchd makes a missing log file again but never a missing folder, so a service
whose folder had gone would not start at the next login. Peel can't see what such a service holds open, so in
those places and in `/Library/Caches` what was written in the last 15 minutes stays.

A move to the Trash, or back from it, never replaces what is already at the new name. When the name is taken, the item
gets "name 2" up to "name 10", as Finder names a copy, and then its name with the number its disk gives it, which no
other item there has. Most disks refuse to replace by themselves; on one that cannot, such as exFAT, Peel first takes
the name with an empty placeholder, which only a free name allows, and the move then replaces the placeholder. On exFAT
and FAT32 an empty file gets another number whenever the disk is mounted, and FAT32 reads a file's times in the Mac's
time zone of the moment, so History knows what Peel put in such a disk's Trash also by whether it is a folder and by a
file's size, and lets its creation time be off by whole quarter hours.

What Peel deletes outright holds nothing of yours: such a placeholder, when the move it was made for fails; the folder
it makes to save an app's settings before a reset, when saving fails before anything is written in it; the folders it
makes again on the way back for a Put Back, when the item then stays in the Trash and each is still the empty folder it
made; the folder Remove Peel gathers its own files in, once they are back out of it because its move was refused; the
empty settings file macOS writes back when Peel forgets a preference domain, as described below; and the key named Peel
History that Peel keeps in your keychain to seal History, which Remove Peel deletes once History is in the Trash,
finding it by the service and account Peel gave it, never by its name. Its list
of refusals, with any copy of it set aside because it couldn't be read, goes to the Trash when
`peel history --refused --clear` is asked to forget it, after a question.

Five things Peel starts can't be undone by History, and Peel asks before each of them:

- Homebrew's own uninstall, which deletes what it removes.
- A cask's upgrade, which deletes the version of the app it replaces. A formula's upgrade keeps its earlier versions
  until a cleanup.
- Homebrew's cleanups (Clean Up, and clearing older or every download), which delete what they remove, the broken
  links and empty folders in Homebrew's prefix included (on a Mac with an Intel processor, `/usr/local`). An upgrade
  from the Homebrew page never cleans up on its own, although Homebrew would by default; if
  one of Homebrew's own settings files (`brew.env`) turns that cleanup back on, the Homebrew page says so and Peel
  leaves upgrades to Terminal.
- Resetting an app's privacy permissions: when you uninstall it, unless you deselect Reset privacy permissions in the
  question Move to Trash asks, and from its page or the Reset sheet when you choose it.
- Force Quit, which Peel offers when an app it has to quit is still open after 10 seconds, and which loses what that
  app had not saved.

Forgetting a preference domain after a removal is not one of them: it happens only once the file is in the Trash,
and putting the file back undoes it, until the app writes its settings again.

After each uninstall and cleanup that Homebrew runs from Peel, History lists the command under Deleted by Homebrew,
with what Homebrew said and, for an uninstall, the package, so the record stays after the window of its output closes.
Nothing there can be put back.

Five apps delete something of their own once they are moved, which Peel says before it moves them. Mullvad VPN's
service logs the Mac out of its account and deletes its settings when the app leaves the Applications folder; what that
service removes (its launch daemon's file, its command links and shell completions, its receipt, its logs, its caches,
and its settings) is listed and never moved by Peel: moving the daemon's file first would stop the service before it
could clean up. Citrix Workspace's own agent opens Citrix's uninstaller once the app is gone from the Applications
folder, which asks for an administrator's password and, if you continue, deletes the app, even from the Trash, and its
system files; what it deletes (its launch agents and daemons, its folders in the Library, its logs, its receipt, and its
settings) is listed and never moved by Peel, since moving the agent's file would stop the uninstaller. TeamViewer's own
daemon opens TeamViewer's uninstaller once TeamViewer or TeamViewer Host is in the Trash, which asks to remove the
components it keeps in the system and, if you continue, deletes them; what it removes (its launch daemons and agents,
its helpers, its folder in Application Support, its authorization plug-in, its audio driver, and its printing files) is
listed and never moved by Peel, since moving its helper's file would stop the uninstaller halfway. BlueStacks installs a
cleanup that watches BlueStacks and BlueStacks Air multi-instance manager: once either leaves the Applications folder,
it runs as an administrator and deletes the other one, the data BlueStacks keeps for every account in `/Users/Shared`,
and your now.gg sign-in unless BlueAI is installed. What it removes (its launch daemon's file, its program, that shared
folder, and its receipt) and the folder holding its program are listed and never moved by Peel, since moving them would
stop the cleanup halfway. NoMachine's own service runs as an administrator, without asking, once NoMachine leaves the
Applications folder: it ends NoMachine's programs and deletes its launch jobs, its audio drivers, its printing backend,
`/etc/NX`, and its receipts, and it can delete the app from the Trash too; then NoMachine Uninstall asks for an
administrator's password and deletes the accounts NoMachine made and its folder in Application Support. What it removes
is listed and never moved by Peel, since moving the service's file would stop it halfway. Once IDrive leaves the
Applications folder, its daemon opens the IDrive uninstaller, which asks to remove IDrive and its components and, on
Continue, deletes its launch daemons, its Finder agent, and the helper tools the daemon runs from. What it removes and
the folder holding that daemon's program are listed and never moved by Peel, since moving them would stop the cleanup
halfway. Each of the six counts only while macOS has the job that runs its uninstaller: with the app's background items
turned off in System Settings, nothing of it runs, and Peel lists what that uninstaller would remove as it lists any
other app's files.

If the record itself is damaged, it is set aside under another name rather than overwritten, because it is
the only way back from a removal. If it can't be read at all, Peel moves nothing, since what it moved then couldn't
be put back, until it can be read or until you start it over in History, which keeps the old file beside the new
one. The same holds while it can't be written, on a full disk, when Peel's folder can't be written, or when one of
its files is a link, until it can. Peel reads a file of its own through a link but never writes over one or through
one. The `peel` command says so and moves nothing either.

The record is also a file any process running as you can rewrite, so Put Back reads it as a request, not as
a fact. It only takes something that really sits in a Trash of yours (`~/.Trash`, or `.Trashes/<uid>` at the
root of another disk, the startup disk's data too when your home folder is elsewhere), asked of the folder itself
with every link resolved: a folder that is merely called `.Trash`, a link into Messages, or iCloud Drive's own
Trash, is refused. And it takes only the very item that went: History keeps which item it was (its inode and when
it was made), so once the Trash is emptied, another item that lands in the same place, another project's
`node_modules`, say, is never put back in its stead.
Nor does it put anything back inside an app, since Peel moves an app only whole. Each record and each line of the
journal Peel writes carries a seal, an HMAC made with a key the app keeps in your keychain as Peel History, so a record
another program wrote or changed can't send Put Back anywhere: one whose seal doesn't match moves nothing. A record with
no seal, written by an earlier version or by the `peel` command, which never reads that key, goes back into your
Desktop, Documents, Downloads, iCloud Drive, or another app's container only once you say so, and `peel restore --yes`
leaves it in the Trash. A seal made with an earlier key, such as one a new keychain no longer holds, counts as no seal.
An empty folder Put Back brings back on the way to an item is judged by the seal of its own record.
History offers to forget a record only once its item has certainly left the Trash, or is on a disk you say won't come
back, asks first, and looks again just before; an item Peel isn't allowed to look at is shown as not known and kept.
Forget… at the foot of History does the same for the removals you check, and never takes what is on a disk that isn't
connected.

## What Peel changes besides moving files

Some of what Peel does is not a move to the Trash. Each is here with how it is undone.

| What Peel changes | How it is undone |
| --- | --- |
| A preference domain is forgotten (`defaults delete`) once its file is in the Trash | Putting the file back from History, as described below |
| A launch job is stopped (`launchctl bootout`) once its file is in the Trash | Putting the file back from History, which starts the job again (`launchctl bootstrap`, a daemon through the helper) |
| An uninstalled app's icon is taken out of the Dock, which restarts the Dock | Putting the app back from History puts its icon back where it was; the icon of an app that was already in the Trash doesn't come back |
| An app's privacy permissions are reset, when it is uninstalled unless you deselect it, or when you choose it on its page | Can't be undone: the app asks again for each permission |
| An app Launch Services knows no copy of is registered with it before its privacy permissions are reset, since `tccutil` finds an app only through Launch Services, and an app History puts back is registered again | Nothing to undo: it is the same record macOS makes of an app Finder shows |
| Homebrew uninstalls a package, or cleans up its downloads, the old versions it kept, and the formulae nothing needs anymore | Can't be undone: Homebrew deletes what it removes. History lists each command under Deleted by Homebrew, with what Homebrew said |
| Homebrew upgrades a package, updates itself and its taps, or repairs its taps' links (Upgrade, Upgrade All, Update, Repair Taps) | Not through History: an upgrade replaces the version that was installed, a cask's deleting the app it replaces, and the earlier versions of a formula stay until you clean up |
| An app that would not quit is force quit, only when you choose it | Can't be undone: what the app had not saved is lost |
| Remove Downloads frees this Mac's copy of a file in iCloud Drive | The file stays in iCloud and downloads again when you open it |
| Build Artifacts leaves a project's build folders out of Time Machine, when you ask it to | The same checkbox takes the mark off, and leaves alone a mark a tool put on what Peel never marks |
| A background item is stopped, restarted, run now, unloaded, loaded, disabled, or enabled | The same buttons in Background Items; a disabled item stays disabled after a restart until you enable it |
| A background job a deleted app left loaded is removed (`launchctl bootout`) | Nothing to bring back: its app, and what the job ran, are gone |
| An agent's file in your own `~/Library/LaunchAgents` is edited in Background Items, only when you save | Putting the file as it was back from History, which first moves your edit to the Trash, where History keeps it too |
| A tweak changes a setting of macOS, and the Dock, Finder, Control Center, or the window manager restarts to read it (`killall`, which for Finder stops anything it is copying) | Turning the tweak off puts back what was there before, or leaves it to macOS. Turn All Off puts back only what Peel changed, and leaves what you set yourself as it is |
| The Terminal page adds Peel's profiles and options to Terminal, makes `~/.hushlogin`, writes Peel's shell and ssh files, and changes Git's settings | Put Back, turning the setting off, or Turn All Off, as [Terminal's settings](#terminals-settings) says |

The first three happen after a move, and only for what really moved:

- **A preference domain is forgotten** (`defaults delete`), or macOS could write the file again from memory. While
  macOS still holds the domain, as it does for a moment after the app quits, it answers by writing the domain back,
  empty, where the moved file was. Peel deletes that file, which holds nothing, so History can put the real one back:
  only when nothing was at that name before, the file is yours, and it holds no setting at all. Otherwise macOS
  answers that the domain is not found and changes nothing. A file put back from History is read again at once, so
  History undoes it for an app that has not run since. It is done only for a file that went from your own
  `~/Library/Preferences`, or, when you reset a sandboxed app, from the Preferences folder in its container. Never
  for the copy every account shares in `/Library/Preferences`, never while the app's container still holds its own
  settings, never for one of Apple's domains on another app's behalf, never for Peel's own while it runs, and never
  for the global domain under any of its names.
- **A launch job is stopped** (`launchctl bootout`), or launchd would keep it running and start it again. Putting
  the file back from History starts again the job Peel stopped, as the file back in place declares it (a daemon
  through the helper), and a job that was not running stays as it was.
- **An uninstalled app's icon leaves the Dock**, unless you deselect Remove from the Dock in the question Move to
  Trash asks, and the Dock restarts.
  Putting the app back puts its icon back where it was. The icon of an app that was already in the Trash goes once the
  files it left behind move, and doesn't come back. An icon leaves only once Peel has saved where it was, and a Dock a
  profile sets is left as it is.

## What is selected for you

Only matches Peel is `certain` or `likely` about, and only when nothing else installed on the Mac uses them.

- **Shared means left unselected.** Anything another app uses is shown and left unselected, and so is what another copy
  of the app uses: one macOS knows anywhere, such as an older copy in Downloads or one on another disk, named by where
  it is. An app of the same maker kept outside the Applications folders, such as a Nightly build on another disk, counts
  like one inside them, and so does one Peel saw installed before: the files named for a Nightly you removed are its,
  not this app's, and Orphaned Files lists them under it. Spotlight names those apps, so while it does not answer, does
  not index the disk your home folder is on, or is not known to keep that disk's index up to date (it stops on a nearly
  full disk), what only the app's name claims is left unselected, since such an app may use it too. What is named for
  another app of the same maker that macOS knows anywhere, such as a build Xcode keeps, is that app's and is not listed.
  A browser's folder another installed browser reads too is shared with it: every build of Brave reads the native
  messaging manifests other apps, such as a password manager, leave in Chrome's folders, so uninstalling Chrome leaves
  them while Brave is installed.
- **A name alone is a guess.** Something matched by the app's name alone inside a folder named for neither the app
  nor its maker, such as another app's, one of Apple's, or a command-line tool's, is shown and never selected, since a
  folder of that name may be that program's own; so is something matched by name alone at the top of your home folder
  or of a Library, or in a maker's folder there. What the maker's own folder holds is shown the same way when no other
  app of that maker is installed, since the maker may have put there what none of its apps made. A folder macOS keeps
  under a maker's name, or one every Mac gets from Apple, such as `/Library/Google` or
  `/Library/Application Support/Mozilla`, is no maker's.
- **A name another app carries is shared with it.** Something matched by the app's name alone is left unselected
  while another installed app, whoever makes it, holds that name as whole words in its own, as Epic Games Launcher
  holds Epic: a folder called Epic may be that app's. A word in the name of an app that comes with macOS counts for
  nothing, and neither does another app's name for what sits in the app's or its maker's own folder.
- **A tool's default names no maker.** Electron's packagers name an app `com.electron.<name>` when its maker sets no
  identifier, Qt names it `com.yourcompany.<name>`, and ToDesktop and install4j write their own, so apps of many
  makers carry them: none of these counts as a maker, and one such app never lists or shares another's files as its
  maker's.
- **Another app's data stays with it.** A folder that holds what another installed app keeps as its own, as the
  Developer page names it, such as Xcode's folders in `~/Library/Developer`, is listed with that app named and can't
  be selected: it goes with that app, never with this one.
- **A plug-in goes by what it declares.** Its name says what it does rather than who made it, so a plug-in called
  like the app is selected only when the identifier it declares is the app's or its maker's: another maker's plug-in
  with the app's name is never selected.
- **An audio plug-in is never selected for you.** Music apps and other hosts load an Audio Unit, VST, VST3, CLAP, AAX,
  or MAS plug-in on their own, whatever became of the app it came with, so the app's page lists it unselected, and in
  Orphaned Files it leaves its group unsure. A click still selects it.
- **What the app's updater downloaded goes with it.** electron-updater, which many Electron apps ship, keeps an app's
  downloads in the folder the app's own settings name, the app's name and `-updater`, in `~/Library/Caches` or, before
  electron-updater 6, in `~/Library/Application Support/Caches`. That folder is the app's whatever the app is called,
  and shared only with another app, or another copy of it, that names the same folder. So is the folder Velopack keeps
  an app's updates in, `~/Library/Caches/velopack` and the id its manifest in the app declares.
- **The folders the app's own product file names go with it.** A JetBrains IDE names its settings, caches, and logs
  folders in its `product-info.json`, such as `JetBrains/IdeaIC2025.2` in Application Support, Caches, and Logs, and
  only a name that carries the release is believed. A code editor built on VS Code names its extensions folder and its
  shared data folder in its `product.json`, such as `~/.vscode-insiders`, taken only while it holds what VS Code
  writes there (`argv.json`, `sharedStorage`). Each is shared only with another app, or another copy, naming the same
  folder, and an IDE's settings folder with your scratch files or query consoles inside is shown and never selected.
- **A system extension is left to macOS**, which alone removes it: the app's move to the Trash in Finder asks macOS
  to, and on macOS 27 so does Delete Extension in System Settings, for a network extension. So the copy macOS
  installed is never listed with the app, and the app itself is moved from no page of Peel: its own page, Package
  Receipts, and the Homebrew page all leave it to Finder. One macOS runs for an app bundled inside the app stays
  installed whoever moves it, since Finder asks macOS only about the app's own folder, so such an app waits until that
  extension is turned off in System Settings.
- **An authorization plug-in is never moved.** macOS loads one from `/Library/Security/SecurityAgentPlugins` when a
  rule of its authorization database names it, at login among others, and taking away one a rule still names can
  keep anyone from logging in. No public tool lists every rule, so Peel shows it, on the app's page, in Orphaned
  Files, and in Package Receipts, and leaves it to its maker's uninstaller.
- **An app that stays keeps its files.** Nothing at all is selected for an app that would stay: one macOS keeps, one
  that is part of another app, one the helper may not move, or one that needs the helper while it cannot act. Its files
  say why they aren't selected, and Select All asks before it takes them. An app that is part of another, such as a
  helper app inside the app it serves, is never moved on its own, from the app or from `peel`: it would be cut out of
  the app it belongs to. When you remove several apps at once and deselect one of them, it stays too: its files leave
  the selection, those it shares with the other apps included, and selecting it again brings each back once no app
  that stays still uses it, unless you selected or deselected that file yourself meanwhile.
- **What macOS installed stays macOS's.** Something one of Apple's own installer packages put on the Mac, as its
  receipt shows, is never listed with an app, whatever it is named, nor among what an uninstall leaves for an
  administrator, such as a folder Xcode installed that is named for Chrome.
- **What macOS keeps under a plain name stays macOS's.** macOS's own services keep some folders and files in your
  Library and the Mac's under plain names, such as `Application Support/Knowledge`, `Caches/GeoServices`,
  `Logs/Assistant`, `/Library/Preferences/Logging`, WebKit's `WebKit/Databases`, or `Cookies/Cookies.binarycookies`. An
  app called by the same name never takes one, and Orphaned Files never lists one once such an app is gone. Peel knows
  each from macOS itself: a part of the system called by that name, or one that names the path.
- **An empty folder of the app's maker goes too.** A folder in your Library or the Mac's named for the app or its
  maker, such as `Application Support/<Maker>`, that an uninstall leaves empty goes to the Trash with it, through the
  helper when its files went that way; one with anything left inside, a hidden file included, one with another name,
  one macOS keeps for its own services under that name, and the Library folder itself stay.

A security or management agent, a VPN, a backup app, or another app whose maker documents removing it with an
uninstaller of its own (GlobalProtect, Cortex XDR, Cisco Secure Client and AnyConnect, ESET Endpoint Security, ESET
Cyber Security, Microsoft Defender, Netskope Client, FortiClient, Bitdefender Endpoint Security for Mac, Sophos
Endpoint, Symantec Endpoint Protection, Zscaler Client Connector, Datadog Agent, ExpressVPN, Private Internet Access,
Cloudflare WARP, ZeroTier, Tunnelblick, IVPN, the Appgate client, Splashtop Streamer, RealVNC Server, RealVNC Connect
installed with its server, OpenSC, Arq, CrashPlan, Backblaze, Carbon Copy Cloner, TimeMachineEditor, Box Drive, Webex,
GPG Suite, Laravel Herd, Multipass, Oracle VirtualBox, Karabiner-Elements, iStat Menus, Wacom Center and Wacom Display
Settings, Disk Drill, FUSE-T, Malwarebytes, Kaspersky, the apps of Intego X9 such as VirusBarrier and NetBarrier, LuLu,
BlockBlock, RansomWhere?, Murus while its boot scripts are installed, SoundSource, Loopback, Avast Security, AVG
AntiVirus, Bitdefender Antivirus for Mac, Bitdefender VPN, Trend Micro Antivirus, Tuxera NTFS, NTFS for Mac and extFS
for Mac by Paragon Software, Background Music, Adobe Creative Cloud, Little Snitch from version 6.6, AWS VPN Client,
Synology Drive Client, Okta Verify while Desktop MFA is set up on the Mac, NTFSTool and NTFSTool Pro while their helpers
are installed, Chef Workstation, iLok License Manager, AppVolume, Duo Desktop, TripMode, NordLayer, VyprVPN, ClamXAV,
kDrive, Boom 3D, Sync, AirParrot 3 while its drivers are installed, Luna Display while its driver is installed, Dante
Controller, Egnyte, Acronis True Image, Anka Virtualization, Apogee Control 2, and Webroot SecureAnywhere) is listed the
same way, and nothing of it can be selected: its page names the maker's uninstaller, or opens the app whose own command
removes it, and links to the maker's instructions, since moved from its place, what it keeps in the system and the
settings that manage it would stay behind. When that uninstaller deletes for good what the app keeps, as the one of
ClamXAV deletes its support folder with the files ClamXAV holds in quarantine, the page says so first. Peel knows it by
the team its checked signature names, a signature that seals the app's own Info.plist, and by its identifier, both as
the maker documents or signs them, never by the identifier alone, which any app could claim; an app its maker ships
without an identifier, such as OpenSC Notify, is known instead by the place the maker puts it, with the same team.
`peel uninstall` refuses it and names the same uninstaller, and Background Items says the same on the app's jobs and
asks before it disables one or moves its file to the Trash. An uninstaller its maker documents opening to remove a
product, such as Google's Chrome Remote Desktop Host Uninstaller, Wacom Tablet Utility, or Avast Security Uninstaller,
is treated the same way: moved on its own, it would leave the product installed, so its page offers to open it instead.
Before Peel opens a maker's uninstaller it reads the uninstaller's whole seal, every file and every architecture, and
opens none that changed after its maker signed it. Once such an app is gone and no other app of that product is
installed, what it left names the same uninstaller, which also takes what the app kept in the system: its group in
Orphaned Files, a job it left in Background Items, and a receipt of its package in Package Receipts. A package that
uninstaller leaves on purpose names none, as the script of Anka Virtualization leaves the package of its agent, which
Package Receipts weighs like any other. While an app of the product is installed they name none, since that uninstaller
would take the installed app too. When the app is one whose own command removes it, what it left names the other way its
maker documents while that way is on the Mac, such as `tmectl uninstall` for TimeMachineEditor. The receipt of a product
with no app whose maker documents its own way out names that way and offers none of its items: for macFUSE, whose
install script adds a job its receipts leave out, the uninstaller its maker offers and then, while Homebrew may have
installed it, `brew uninstall --cask`, since Homebrew's own steps leave that job's program; for Git Credential Manager,
`brew uninstall --cask` while Homebrew may have installed it, since Homebrew runs the product's script itself and stops
once that script is gone, and otherwise the script, each only while root alone can change that script, and the
instructions of Microsoft when another account could; for Vagrant, `brew uninstall --cask` while Homebrew may have
installed it, since after the command HashiCorp gives Homebrew still lists it, and otherwise that command; for Finch,
`brew uninstall --cask` while Homebrew may have installed it, and otherwise the script it puts in `/Applications/Finch`,
each only while root alone can change that script, since the programs of any administrator can change what is in
`/Applications` without a password, and the instructions of Amazon when another account could; for osquery, the commands its page gives, the first of which stop the
daemon a person adds by hand, and then, while Homebrew may have installed it, `brew uninstall --cask`, since Homebrew
leaves that daemon, its cask stopping an older label; for OpenZFS on OS X, `brew uninstall --cask` while Homebrew may
have installed it, and otherwise the uninstall script its package puts in `/usr/local/zfs/bin`, which asks for an
administrator password itself and stops while a pool is imported, each only while root alone can change that folder,
since Homebrew gives it to the account that installs it and runs `zpool` from it with `sudo`; for Flox,
`brew uninstall --cask` while Homebrew may have installed it, and otherwise the uninstall script its package puts in
`/usr/local/share/flox/scripts`, each only while root alone can change that script, and said after the warning of Flox,
since both delete Nix and everything in `/nix` for good; for Tenable Nessus, the commands its page gives, said after a
warning that they delete everything in `/Library/Nessus` for good, with the scans and policies Nessus keeps there, and
then, while Homebrew may have installed it, `brew uninstall --cask`, since Homebrew leaves what Nessus wrote in that
folder; for Enclave, `brew uninstall --cask` while Homebrew may have installed it, which keeps the settings and private
keys Enclave holds in `/etc/enclave`, and otherwise the uninstall script its package puts in `/Applications/enclave`,
said after a warning that it deletes everything in `/etc/enclave` for good, each only while root alone can change that
script.

An agent an organization manages its Macs with (Jamf Pro, Jamf Protect, Munki, Outset, Carbon Black Cloud, Cisco Secure
Endpoint, Elastic Agent, CrowdStrike Falcon, SentinelOne, Qualys Cloud Agent, Rapid7 Insight Agent, TrendAI Security
Agent for Mac, and Forcepoint Agent) is listed the same way, and nothing of it can be selected: its page says that the
organization's IT administrator removes it, with a link to the maker's instructions where the maker gives them on one
page for every Mac. Peel knows it by the team its checked signature names together with that agent's identifiers, never
by an identifier alone. `peel uninstall` refuses it, and Background Items offers none of its jobs' controls and
no Move to Trash.

An app carrying a system extension macOS installed, such as a VPN's network extension or a virtual camera, is listed
the same way, and nothing of it can be selected: moved by Peel, the app would leave the extension installed, while
its move to the Trash in Finder asks macOS to remove it. Its page says so, with Show in Finder, and on macOS 27, for a
network extension, how to delete it in System Settings if it stays; `peel uninstall` refuses it with the same reason.
Peel asks macOS which of the app's extensions it installed, and under which category (`systemextensionsctl`), leaves
out one macOS is already removing, and when macOS doesn't answer, counts every extension the app carries and names
only Finder's step. An app whose folder of system extensions Peel can't look into is left to Finder the same way,
since what it carries isn't known. macOS's record also names the app each extension was installed for. One running
for an app bundled inside the app stays installed whoever moves it, Finder included, since Finder asks macOS to remove
only those in the app's own folder, and the one SAP's Privileges carries keeps anyone from moving the app at all while
it runs. Such an app is listed the same way until that extension is turned off in System Settings > General > Login
Items & Extensions; Peel then moves the app, and macOS keeps the extension, turned off.

Peel itself is listed on its own page with what it keeps, and nothing of it can be selected there or among other
apps. It is removed only from Settings: by Remove Peel, which takes its helper and login item away first, or,
for a copy Homebrew installed, by the Homebrew command Settings shows in its place.

Never selected for you, even when found:

- Xcode's archives of the apps you built and the symbols it copied from your devices, both needed to read crash reports,
  and the reports macOS wrote when an app crashed, which its developer may still ask for.
- Model weights, the packages a tool keeps installed outside your projects, virtual environments, the older versions
  a tool keeps beside the one you run, the installers and boxes a tool keeps for you to install again, and an
  editor's saved state for a project that no longer exists. The Developer page lists only what one tool owns
  outright: never a toolchain or the version of a tool you run, never a file that holds an account or a token, and
  never a folder that keeps your own work beside a cache, such as an editor's unsaved files or a chat history, only
  the cache inside it.
- A cache or a log macOS keeps for its own services in `~/Library/Caches` or `~/Library/Logs` (Spotlight's caches,
  Siri's logs) or in the container of one of Apple's apps.
- On the Space page, a cache in `~/Library/Caches`, in the folder macOS gives your account for caches, or in an app's
  container, that something wrote to in the last 15 minutes: Peel knows an open app's caches only by the app's names,
  by the folder named for its maker, which the maker's apps share (`Adobe` while an Adobe app is open), and by the
  folder a Chromium browser keeps its caches in, which its maker names (`BraveSoftware` for Brave, `Google` for Google
  Chrome), and a program may still be using one under a name of its own, such as an extension that runs
  without its app. On the Developer page, the same holds for the folders a Spring Boot server makes in the temporary
  folder each time it starts, and for the newest one while something still listens on its port, however long ago it
  was written, and for Oh My Zsh's completions while a zsh is open, which loads them from there as it needs them.
- A log in `/opt/homebrew/var/log` that something wrote to in the last 15 minutes: a running service may hold it
  open, and moving it would free nothing.
- `/Users/Shared`: it belongs to every account, not just yours.
- A project changed in the last 7 days, and a download that changed in the last day, which may still be going.
- A wallet's file, a password database (KeePass's `.kdbx`, KeePassXC's `.keyx`, a 1Password vault kept outside an
  account, `.opvault` or `.agilekeychain`), or Terraform's state (`terraform.tfstate`, the only record of what it
  made), wherever a page finds it, File Search included, and a folder with one of them, a repository, or a signing key
  inside.
- What an app keeps that may exist only on this Mac: local mail, message history, a password manager's vaults and
  backups and an authenticator's codes, a browser's or a remote access app's saved passwords, the ID a remote access app
  gave the Mac, VPN connections and identities, a torrent client's list of torrents, a game's saves, virtual machines
  and Windows bottles (VirtualBuddy's, Parallels', VMware Fusion's, UTM's, and Viable's packages, a Wine prefix with its
  `drive_c`, an 86Box machine, and the disks of Docker, OrbStack, and Rancher Desktop), a database, a database client's
  saved connections, a remote desktop app's connections and recordings, a debugging proxy's rules, a video editor's
  projects, an AI app's conversations, a streaming app's scenes and profiles, an office suite's own templates and
  dictionaries, a terminal's scripts and profiles, a code editor's notes, its agent's chat sessions, unsaved files,
  local history, and the packages you made for it, the files a sync app couldn't upload, and the sign-in a tool saved
  when you logged in, such as Docker's or Cargo's, or the keys in an editor's settings for its MCP servers, each where
  the app's own documentation or source says it keeps them, or where its Homebrew definition names its folder, and
  anything named as an app's backups or as DaVinci Resolve's project library, or the app's folder that keeps them. When
  you uninstall Xcode, the simulators it made in your home folder are listed too, with the apps installed in them and
  their data, and never selected, and so are the virtual machines of Genymotion and Rancher Desktop when you uninstall
  them.
- The scripts you put in an app's folder in `~/Library/Application Scripts` for it to run, which the app itself can
  only read: the folder is shown and not selected while anything is in it, a copy or a link to a script kept elsewhere
  included, at an uninstall and in Orphaned Files. The `.DS_Store` Finder writes in a folder it has shown doesn't count.
- A copy Mail keeps of an attachment you opened, which you may have changed.
- A file a program has open right now, and on Space, Orphaned Files, Developer, and Build Artifacts a folder a program
  has something open in, runs from, or listens at a socket in, on Build Artifacts every folder of a project a program
  runs from, or runs a script in, right now, and a disk image that is open right now, or that Peel can't tell is closed
  because macOS didn't say which are open.
- An installer package an app keeps in Application Support, which the app may still need, and an update whose app is
  running, which may install it when the app quits.
- An encrypted disk image, a disk image, package, or archive that isn't an installed app's installer and doesn't say
  where it was downloaded from, in Downloads too, which may be your only copy, and one that arrived or changed in the
  last hour, which you may be installing from.
- A build folder Git tracks files in, and a folder an installer package made that now holds what something else put
  there, which may be another program's files or yours.
- In iCloud Drive, the download of a file Keep Downloaded is on for, which iCloud would download again at once, of a
  password database or a wallet's keys, which would open again only with an internet connection, and of what an app
  keeps in its own iCloud folder, which the app may expect to find on this Mac.

A folder macOS would not let Peel read, and a folder Peel could not measure in time, are not selected either. Both are
shown with their size as "Unknown", never as zero, in every tool and in History once they are moved: a folder too big to
read quickly may be exactly the one with work inside, and nothing is selected for you without saying how much it is. A
total that leaves such a folder out reads "Over" what is known.

A repository can still be selected in two places, since its tool makes everything there again. One is Swift Package
Manager's `.build`, which it tags as a cache (`CACHEDIR.TAG`) and where it clones a package's dependencies: `swift
package reset` deletes that folder whole, so Build Artifacts can still select it. A tag alone never makes a repository
selectable, nor any folder recommended: anyone can write one, and people tag their own big folders so backups leave
them out, so a folder only its tag marks is listed and left to you. The other is a cache on the Developer page, a
folder its tool's documentation or source shows to be a cache, such as the packages Xcode checks out into DerivedData
or the clones Cargo and Swift Package Manager keep, which the tool clones again when it needs them. Of Carthage's
folder in a project, only `Carthage/Build`, which `carthage build` makes, is offered: its checkouts, which people
commit in, carry no such tag and are never listed.

Build Artifacts recommends what a build or a package manager makes again from the project's own files, such as
`DerivedData`, `.build`, and `.next`, once Peel can tell that nothing in the project has changed for a week. That
includes `node_modules` and `Pods`, which `npm install` and `pod install` put back from the project's `package.json` and
`Podfile`, unless Git tracks files in them: CocoaPods suggests keeping `Pods` in the repository, and a folder Git tracks
is part of the project, so it is listed and never selected, and so is one in a repository whose list of tracked files
Peel can't read, or can't read in time. Peel reads that list from Git's own index, as Git documents it, and never runs
Git in a project. Nothing is selected either in a project a launch agent or daemon runs from or in, whether or not it is
running: its program, its working folder, or a path in an argument or in its environment lies in the project, the
command a shell it starts is given included, where `~` and `$HOME` are an agent's home and a relative path is read from
the working folder, so it may need what a build made there. While the agents and daemons can't be read in time, nothing
is selected at all. A project's `node_modules` is not selected either when no lockfile (`package-lock.json`,
`npm-shrinkwrap.json`, `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, or `deno.lock`) stands beside its
`package.json` or in a folder above it, up to the folder you chose, that declares a workspace (`workspaces` in its
`package.json`, a `pnpm-workspace.yaml`, or `workspace` in its `deno.json`), since a package manager takes a lockfile
from above only for a workspace and installing again would bring other versions.
Installed packages are listed and never selected, since packages are often installed into them by hand: a Python
environment (`.venv`, `venv`, `env`, PDM's `__pypackages__`, tox's `.tox`, Nox's `.nox`, and any folder that holds the
`pyvenv.cfg` every environment has, wherever it is), a conda environment made in a folder (known by its
`conda-meta/history`), Composer's `vendor`, Mix's `deps`, Shards' `lib`, and Elm's `elm-stuff`; Peel doesn't walk into
an environment either. So is Terraform's `.terraform`, which keeps the workspace you chose, Serverless Components'
`.serverless` while it holds a deployment's state, which the next deployment reads to find what it made, a project's
`.gradle` that holds `config.properties`, where Android Studio keeps the JDK it chose for the project's Gradle, and
xwin's `.xwin-cache`, the Windows SDK a Rust project builds against, which only `xwin splat` with your own options puts
back. Pixi's `.pixi/envs` can be suggested: Pixi makes it again from `pixi.lock` and never lets it be edited by hand. A
Meson build folder, whatever its name and wherever Peel finds it, is never selected: it also keeps the options its build
was set up with, which Meson's own `--wipe` carries over and nothing else in the project holds. Neither is Bloop's
`.bloop`, which keeps the workspace settings written there. A folder whose name says nothing on its own, such as
`target` or `build`, is listed and never selected either. Of a Godot project's `.godot`, only the caches Godot makes
again are offered, `imported` and `shader_cache`: the folder also holds the export passwords and keys
(`export_credentials.cfg`), which exist nowhere else. Of Turborepo's `.turbo`, only its `cache` is offered: `turbo link`
writes there which remote cache the repository uses. Nx's `.nx` is offered only when it holds nothing but the cache and
the database beside it, which `nx reset` removes together, since a team can keep its release plans there. Build
Artifacts never searches a hidden folder, a Library, or a folder a tool fills, such as `node_modules`: apps and tools
keep there what they install, as an editor keeps each extension's `package.json` beside the `node_modules` it runs
with. A folder chosen to search that is one of those, or sits inside one, is refused with the reason. Two hidden
folders are searched, since they hold checkouts of projects: `~/.codex/worktrees`, where the Codex app makes its
worktrees, and a repository's `.claude/worktrees`, where Claude Code makes its own; inside them the same rules hold, and
nothing else of `.claude` is read.

Developer, Build Artifacts, Space, and Installers and Backups select nothing for you: opening a page selects nothing,
and Select Recommended selects what Peel recommends there.

Orphaned Files selects nothing for you, and `peel orphans --remove` leaves out everything Peel holds back. What it
holds back moves only when you select it yourself in the app: a folder in `/Users/Shared`, one with a repository, a
wallet, a signing key, a password database, or Terraform's state inside, one that may hold what exists only on this
Mac, one that holds what a developer tool still uses, such as installed packages or model weights, one Peel could not
read or measure in time, a crash report, the file of a job an app left and the program that job runs, and what only a
gone app's name ties to it. At the top of your home folder it lists only what came with an app Peel saw go, so a file
of your own there is never listed, whatever its name.
The copy macOS installed of a system extension, in `/Library/SystemExtensions`, is listed and can't be selected:
only macOS removes it, and its note says how (on macOS 27, Delete Extension in System Settings for a network
extension; otherwise the app's move to the Trash in Finder), or that macOS removes it at the next restart. A file
named for a background job whose program is still there, such as the settings a remote access host keeps beside its
job, is that job's and is never listed, and so is a folder named like a gone app while an installed app's name holds
that name as whole words, as Epic Games Launcher holds Epic: it may be that app's. Nor is what a job still installed
runs, its program or the script it starts through a shell or an interpreter, or a folder holding it, except beside that
job once its app has left: moved alone, it would leave the job with nothing to run.

On every list, Select All selects every row you can select, what Peel holds back included, and asks first, counting what
Peel doesn't recommend; Return answers Select Recommended, or Cancel when nothing is recommended. Each held back row
still shows its reason beside it.

In Duplicates, one copy of every group always stays, and a file that changed since the scan is refused: right before the
move, Peel reads again each copy that goes and the copies that stay, and a copy goes only while one that stays holds the
same bytes. What Duplicates remembers between scans counts only on APFS, where every write leaves a time nothing can set
back, and never for a file a program of yours maps for writing, whose writes move no time until the program syncs
them. When a scan you started ends, Duplicates selects every copy of each group but the one it suggests keeping,
and never one in `/Users/Shared`, which every account may use: check which copy stays before you move the others.
Nothing inside a repository, a project, `node_modules`, a photo or music library, an
app, or another package is ever offered, nor a hidden file or folder, such as a tool's settings in `~/.config`. An app,
another package, or anything hidden counts only toward the folder around it, a document its app keeps as a package among
them, such as a Logic Pro or Scrivener project, even once the app is gone, while a folder holding a repository, a
project, `node_modules`, or a library is never compared, nor any folder above it. A copy in a folder a developer tool
keeps, such as a model in Ollama's, LM Studio's, or Hugging Face's store, stays, with the tool's name, since the tool
looks for it by name, and no folder that is, holds, or sits in one is offered. A copy in a folder you keep, chosen in
Scan Settings or with `peel duplicates --keep`, stays the same way, and no folder that is, holds, or sits in one is
offered. A copy with Finder tags, a Finder
comment, or a resource fork the others lack is listed and never selected or moved, since moving it would take that away;
it keeps the bytes for the others, which can all go, and a group where each copy has something the others lack isn't
listed. Folders that differ in them, inside or on the folder itself, aren't listed together, and a folder kept only in
the cloud is never looked into. A copy in a folder that syncs to your other devices, iCloud Drive or
one a sync app keeps in step, is listed and never selected or moved: its row reads Stays, and a group whose every copy
syncs is listed under Synced to Other Devices.

What you select on the pages that free space (Orphaned Files, Space, Developer, Build Artifacts, Installers and Backups,
Duplicates, and File Search) stays selected while you look at the others, and Move to Trash on any of them moves all of
it. Only a page you have opened, or chosen through the toolbar's Select menu, counts, so nothing moves from a page you
never saw. Before anything moves, the question names the first few pages with how much each holds, and how many items
the others hold, and each page's part is moved by its own tool, with that tool's checks at that moment: Developer waits
for its app to quit, Space leaves out what an app opened since is writing to, and Duplicates refuses a copy that
changed. What a tool refuses for the item itself, such as a folder a program still has open, leaves the selection, so
the next Move to Trash on any page does not carry it again.

Some things are shown and never removed at all, because the removal cannot be undone: local Time Machine
snapshots are explained, never deleted, and what an app or a tool manages itself, such as simulators, Docker's disk,
or a Rust toolchain, is measured and left to it, with the command that frees it for you to copy: Peel never runs
it, since it deletes for good.

## Crypto wallets

A wallet's keys can be the only way to what they hold, so Peel keeps them in four ways.

- **Where wallets keep their keys is never removed.** The 121 places in the table at the top of this page, each
  read from the wallet's own documentation or source, are refused outright by the app, the `peel` tool, and the
  helper, and so is any folder that holds one. When a wallet's folder was moved to another disk and linked back,
  as is common once a blockchain outgrows the startup disk, its keys are refused there as well. What comes back on
  its own beside a key, such as a downloaded blockchain, can still go.
- **A browser profile with a wallet stays.** A wallet extension such as MetaMask or Phantom keeps its vault in the
  browser's profile, beside `Local Storage`, which every extension shares. So a profile that holds one of the
  wallet extensions Peel knows (those of more than 80 wallets, for Chrome, Brave, Edge, Arc, Opera, Vivaldi, and
  Firefox) or Brave's own wallet stays, and so does a folder that holds it a level or two down, which is where a
  browser keeps its profiles (`Google/Chrome/Default`): uninstalling a browser never takes its wallet. A profile
  whose extension storage macOS will not let Peel list stays too, since it is not known to hold no wallet. The rest
  of what a browser keeps, such as its caches, can still go.
- **A wallet found anywhere else is never selected for you.** When an uninstall, Orphaned Files, Space, Developer,
  Build Artifacts, Installers and Backups, or Package Receipts measures a folder, it also looks inside for the names
  wallets and key tools give their files: anything called `wallet.dat`, `wallets`, `keystore`, `seed.dat`,
  `hsm_secret`, or `channel.backup`, anything ending in `.wallet` or `.keys`, and the others `FileSize.isWallet`
  lists. A folder with one inside is shown with that reason and never selected for you, not by `peel uninstall`,
  `peel orphans --remove`, `peel caches --remove`, or `peel projects --remove`. You can still select it yourself,
  with its own click or with Select All once you have answered its question, because a name can mislead: a Java
  project keeps a `keystore` too.
- **A folder Peel could not finish reading is treated the same way**, whether it ran out of time or macOS kept a
  folder inside it closed. A coin's data folder, with its blockchain, is the one most likely to be too big to read
  in time, and its wallet may be inside.

This has limits. Peel looks for a browser profile at most two levels inside a folder, as it
does for a photo library, so a profile kept deeper in a folder you move yourself is not seen. A wallet kept where no
list here names it, with none of the file names above, cannot be recognized at all. Wallet extensions for Safari
were not studied: Safari's own folders are refused whole, but what such an extension keeps outside them is not
known. Whatever Peel protects, the recovery phrase, written down away from the Mac, is the one copy nothing on the
Mac can take.

## What you can exclude

Anything you add to Exclusions is passed to every scanner, so a file or folder you exclude never appears
in the first place: it is not "shown but skipped". The same case and symlink folding applies, so an
exclusion cannot be sidestepped by spelling the path differently. The `peel` command reads them again once you answer
its question, and every move and Put Back, in the app and in `peel`, looks at the saved list again before each item, so
what you exclude while it waits, while a removal runs, or after a page read the list stays where it is.

It holds in both directions. A folder with something excluded inside it is never moved either, because the excluded file
would go with it: an app's leftover like that is shown with the reason and can't be selected, and the other tools leave
it out. An excluded app still appears in Applications, so you can see it, but gets no removal plan and no reset, in the
app and in `peel`, and nothing moves it to the Trash or puts it back, from any page and whatever its bundle is called,
nor a folder that holds it a level or two down. Its jobs stay listed in Background Items, which says what runs, marked
as excluded, and Peel doesn't start, stop, disable, or remove them. A folder named with its identifier, such as its
caches or its container, is left out of every page and never moved, nor is a folder holding one a level or two down, nor
one with a folder inside that macOS won't let Peel list, since such a folder may be in there: that holds even for what
only the helper could move, as the helper knows nothing of your exclusions. Its installer receipt stays too, on its page
and on Package Receipts. Its other files, such as plug-ins or a folder named after the app, are excluded only by their
own paths, so to keep them, exclude them too.

Exclusions reach the Homebrew page too, since Homebrew deletes for good: Peel never runs `brew uninstall` or `brew
upgrade`, which replaces what is installed and deletes a cask's old app, for a package whose app or own folder you
excluded, or anything else it
placed or its `uninstall` stanza names, nor for one with a folder Peel can't look into for an app you excluded, nor for
any package while your list isn't read or can't be,
and Homebrew's cleanup keeps every formula whose folder you excluded. While Peel can't read Homebrew's Cellar, or can't
look into a formula's folder in it for an app you excluded,
nothing that deletes formulae runs at all. The Cellar and the prefix are the ones Homebrew names (`brew --cellar`, `brew
--prefix`), never worked out from where `brew` sits.

If the saved list is there and cannot be read, Peel does not treat it as empty. It moves nothing until you
start over in Settings, `peel` refuses, and the file it could not read is kept beside the new one.

## Resetting an app

A reset clears an app's settings and never the app itself.

- It lists only files that are certainly that app's, and the app has to be quit, both when the reset starts and when
  saved settings are put back.
- Before anything moves, Peel saves the app's settings, and if that copy fails, nothing moves. Settings lists the saved
  copies, where each can be put back or moved to the Trash, since one can hold a license key, and they stay until you
  move them there. Putting one back asks first, and saves the settings the app has now as a copy of their own before it
  replaces them. A copy is a folder any program of your account can add a file to, so putting one back takes only
  what a reset of that app saves, its own settings, those of what it carries inside it, and those of its app groups,
  never one of Apple's settings unless it is the app's own, nor the settings of an app you excluded. Any other settings
  file in the folder stays there.
- What the app keeps for you (its Application Support folder, group containers, and application scripts) goes only
  when you select it, and is never offered for Mail, Messages, Notes, or Photos.
- Inside a sandboxed app's container, a reset touches only the app's preferences, saved state, caches, logs, and web
  data, never `Documents`, `Application Support`, or `Autosave Information`. Web data, which signs you out of
  websites, is offered but never selected for you, and a folder that holds a wallet's keys, a repository, backups, or
  a virtual machine, or one Peel couldn't measure or read, is never offered, even among those: BlueWallet keeps its
  wallet in its container's caches. Where an app may keep what exists only on this Mac anywhere in its container, as
  BBEdit does, nothing in it is offered. Nothing that needs an administrator is offered either.

## Terminal's settings

The Terminal page changes Terminal's own preferences and nothing else there: it adds Peel's themes as profiles of
their own, named "Peel" and the theme's name, chooses the profile Terminal opens with, sets Option as Meta and the
bell in the Peel theme in use, and can keep Terminal from reopening its windows.

- Choosing a theme never changes or removes a profile it did not write, or one you changed since. Option as Meta and
  the bell are the one exception, since you ask for them: like Terminal's own settings, they change the Peel theme
  Terminal opens with, whoever wrote it and whatever you changed in it.
- Put Back gives Terminal the profiles it used before and takes away only Peel's own, still as Peel wrote them.
- Peel writes none of this while Terminal is open, since Terminal would not see the change and would write its own
  settings over it. The one exception is the switch that keeps Terminal from reopening its windows: Terminal reads
  that one, `NSQuitAlwaysKeepsWindows`, only when it quits, so Peel sets it at once and it takes effect the next time
  Terminal quits.

Leaving out the "Last login" line makes an empty `~/.hushlogin`, the file `login` looks for, and turning it off again
moves that file to the Trash, recorded in History. Peel never edits your shell's files: to stop the shell from saving
its sessions, it shows the line to add yourself. To know which `.zshrc` zsh reads and, with Peel's prompt on, which
prompt a new window shows, Peel runs zsh with your startup files, as a new window does, and changes nothing in them.

The Shell and SSH tabs write only two files of Peel's own, in its folder. zsh and ssh read them only through the line
you add to `~/.zshrc` and the two lines you add at the end of `~/.ssh/config`, and Peel never edits those files. Turn
All Off empties Peel's files, and a line left in yours then does nothing. The Git tab changes Git's settings only with
`git config --global`, Git's own command, after noting what each key held: turning a setting off puts that back, and
a value you changed since is left as it is. A setting you made yourself goes back to Git's default when you turn it
off, and Turn All Off does that to every one, as its question says. The Tools tab installs nothing: it shows the
commands to copy.

## The helper that runs as root

Peel installs a helper for the few things that need administrator rights: moving items in the folders it serves
to the Trash, putting them back, and starting, stopping, enabling, or disabling another vendor's launch daemon; when
Peel is removed, it also moves its own ledger to the Trash, and when your home folder is on another disk, it makes
your Trash on the startup disk. It also reads which team signed the program another vendor's launch daemon runs when
your account can't open that program, so Background Items can tell an organization's agent by its signature; it reads
this for an administrator only, since it asks for no approval, and another account sees such a daemon as before. It
is deliberately small: no shell, no arbitrary paths, and it fails closed.

- It answers an administrator, and another account only with an administrator's approval for that action, which
  macOS asks for in its own window, once per action. It answers only a copy of Peel signed by the same team with its
  Developer ID, built so it can't be debugged, no older a build than the helper itself, that speaks the helper's own
  version. All of it is checked again with each request, so an account that stops being an administrator is refused
  from then on, and a message from any other program closes the connection. macOS starts the helper only as the
  developer's own build of it, so other code put in its place never runs as root.
- It refuses the list above on its own, without asking the app, and asks it both ways: a folder that holds
  something on the list is refused like the thing itself.
- It serves a fixed list of folders and refuses everything else: `/Applications`, for whole apps only, never one
  inside another; eight folders of `/Library` (Application Support, Caches, Preferences, Logs, LaunchAgents,
  LaunchDaemons, PrivilegedHelperTools, and StartupItems) and the 25 that hold plug-ins; the installer receipts in
  `/private/var/db/receipts`; the links in `/usr/local/bin`, `/usr/local/sbin`, MacPorts' `/opt/local/bin` and
  `/opt/local/sbin`, and the four folders of `/usr/local` that shell completions are linked into; the folders of
  `/Library` browsers read native messaging manifests from; and the Library of the account that asks.
- It takes at most 100 items in one request, and quits 30 seconds after its last request ends, or as soon as
  it is idle once an update has replaced it, so it isn't left running.
- A path with a control character in it is refused. The rules read the whole name and the system stops at
  the first zero byte, so such a name would be checked as one thing and moved as another.
- It starts, stops, enables, and disables launch daemons only for other vendors. What macOS ships is
  refused by the label each daemon declares, not by its file name, and so is each copy launchd runs of one for a
  connection, under that label followed by a dot and an identifier. If that list cannot be read it refuses every
  daemon rather than allowing them all. A daemon's file that is a link, as MacPorts makes them, counts only while the
  link, what it leads to, and every folder above each are root's and closed to everyone else. It never acts on itself:
  Peel's helper is installed and uninstalled in Settings, and Background Items shows it without controls.
- It reads who signed a daemon's program only by the daemon's label, never a path it is given, from the one file in
  `/Library/LaunchDaemons` that declares the label, never for a daemon macOS ships or for itself, and it moves and
  starts nothing for it.
- From the folders command-line tools and their shell completions are linked into, `/usr/local/bin`,
  `/usr/local/sbin`, MacPorts' `/opt/local/bin` and `/opt/local/sbin`, and the completion folders of `/usr/local`
  (`share/zsh/site-functions`, `share/fish/vendor_completions.d`, `etc/bash_completion.d`, and
  `share/pwsh/completions`), it takes only a link, never a file, and only one that leads nowhere. Peel sends an app's
  links there after the app itself, so they go once the app is gone, and a link that still leads to something stays.
  The one exception is a link to the `peel` command inside the Peel the helper runs from, which Remove Peel hands it
  before the helper goes.
- From the folders of `/Library` browsers read native messaging manifests from (`Google/Chrome`,
  `Google/ChromeForTesting`, and `Microsoft/Edge`, and Chromium's and Mozilla's in Application Support, each in its
  `NativeMessagingHosts`), it takes only a manifest that starts nothing: a link that leads nowhere, or a file that
  names a program that is no longer there, as the helper reads the file itself. Peel sends an app's manifest after
  the app, so it goes once the app is gone, and one that still starts a program stays. A browser starts what a
  manifest there names, so these folders take back only what is owned by root and writable by nobody else.
- It never reuses a path after checking it. It opens the parent directory, checks the item there as the system
  names that directory and under the name the disk keeps for the item, since a disk that ignores case answers to
  other spellings of it too, and works only through that descriptor, so a folder swapped after the check leads
  nowhere.
  It takes each item through a folder of its own that only root can reach, and checks there that what arrived is
  the item it checked, and for a Put Back that the place takes it as it is now, so anything put in the item's place
  on the way goes back where it came from. An item that can neither reach its place nor go back stays there with
  its record, and goes to your Trash the next time the helper starts, as Peel then tells you. A rename can't leave
  its disk, so it moves nothing to or from another disk than the startup disk. When your home folder is on another
  disk, what it moves from the startup disk goes to the Trash macOS keeps for you there, at the top of the startup
  disk's data (`/System/Volumes/Data/.Trashes/` and your account's number). macOS makes none there, so the helper
  makes it as macOS makes one on any other disk: the folder of every account's Trash is root's and closed to everyone
  else, and yours is yours alone. Peel asks for it before its own moves from the startup disk too, which reach that
  Trash only once it is there. What needs an administrator in your home folder's Library, on its own disk, Peel
  leaves to you, with how to move it in Finder.
- "Put Back" is asked for by a record any process running as you can rewrite, so the helper believes none of
  it. It keeps its own ledger, in a folder that is root's alone, of what it moved and from where: the item is
  recognized by what it is (not by its name or place in the Trash), and it goes back only to the exact place
  the helper took it from. Something dropped into your Trash by hand, or swapped in under a known name, stays
  there. An item moves only once its record is on the drive itself, so a power cut can't keep the move and lose
  the record. While the ledger can't be read, the helper moves nothing and puts nothing back; one it can't make
  sense of is kept under another name, never written over, and a new one begins. It holds the last 20,000 items it
  moved: an item it has no record of stays in the Trash, and Put Back says so. A folder that code is loaded from
  takes back only what is still owned by root and writable by nobody else. Peel says so before it moves a plug-in
  that isn't, and Put Back says so too, since Finder can still drag it back out.

If you never install the helper, Peel still works; it just cannot touch what needs administrator rights.
Home lists the helper as required for that reason, and keeps a reminder there until it is installed. What needs an
administrator outside the folders the helper serves, Peel leaves where it is: Orphaned Files lists it under Needs an
Administrator, what an uninstall left there included, with how to remove it yourself in Finder.
