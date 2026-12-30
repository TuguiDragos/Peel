# Safety

> [!NOTE]
> Peel removes files, so the question that matters most is **whether Peel can take something you cannot get back**.
> This page answers it: what Peel never removes, what it never deletes, what else it changes, what it selects for
> you, the rules of each page, how it keeps crypto wallets, what you can exclude, how a reset stays within the
> settings of an app, what it changes in the settings of Terminal, the shell, Git, and ssh, and what its helper,
> which runs as root, may do.

In short:

- Peel moves files to the Trash, and History puts them back. Peel never empties the Trash.
- Peel never changes an app. It takes no architecture, language, or file out of a signed bundle, which macOS checks
  whole. It never purges memory, never runs the maintenance macOS schedules itself, and never deletes the logs macOS
  keeps of itself: the unified log, and what the services of the system write under `/Library/Logs`
- What nothing could bring back is refused, whoever asks: iCloud Drive, keychains, crypto wallets, Mail, Messages,
  photo libraries, and more.
- Peel selects for you only what it is sure, or nearly sure, belongs to the app and to no other app. What Peel knows
  may exist nowhere else is shown with its reason and left to you. The kinds it knows are listed below.
- Nothing moves from under a program of yours that is using it.
- The few things History cannot undo say so before you confirm them.
- The helper that runs as root does only a few things, for an administrator or with the approval of an administrator,
  and checks everything again itself.

To report a way around any of this, see [SECURITY.md](SECURITY.md)

<details>
<summary><h2>What Peel will never remove</h2></summary>

Peel refuses these places outright, wherever the request comes from: the app, the `peel` command, or the helper that
runs as root. The list lives in `ProtectedData.swift`, beside the helper and not in the app. A program that runs as
root must not depend on its caller to tell it what cannot be replaced.

### In your Library and your home folder

These are refused in the Library of every account on the Mac. The last rows are in the home folder itself.

| Folder | Why |
| --- | --- |
| `Mobile Documents` | iCloud Drive. A file removed here is removed from every device you own. |
| `CloudStorage` | Dropbox, Google Drive, OneDrive, and the rest. Same reason. |
| `Application Support/CloudDocs`, `Application Support/FileProvider`, `Daemon Containers` | What iCloud Drive and File Provider keep about which files are on this Mac and which are in the cloud, and the containers of macOS services. The services that own these hold them open and make them again. Removing one, or putting an old copy back, leaves the records of iCloud Drive disagreeing with your files. |
| `Caches/CloudKit`, `Caches/com.apple.bird`, `Caches/com.apple.cloudd`, and every folder in `Caches` whose name begins with `com.apple.cloudkit` or `com.apple.FileProvider` | The same records, in the caches of the iCloud and File Provider programs. |
| `Keychains` | Your passwords and keys. |
| `Passes` | Wallet. |
| `Spelling`, `KeyboardServices` | Words you taught the Mac, and your text replacements. |
| `Autosave Information` | Work an app has not saved yet. |
| `Application Support/MobileSync` | iPhone and iPad backups. |
| `Application Support/AddressBook`, `Contacts` | Your contacts. |
| `Application Support/CallHistoryDB` | Your call history. |
| `Mail`, `Messages` | Your mail and your messages. A Mail plug-in may go, since it holds code and no mail: one in `Mail/Bundles`, or the copy Mail keeps of it in `Application Support/Mail/Plug-ins/Bundles`. There, a plug-in from `/Library/Mail/Bundles` is copied under its own path repeated (`Library/Mail/Bundles`). |
| `Safari` | Bookmarks, history, reading list. |
| `Calendars`, `Reminders` | Your calendars and reminders, where older systems kept them. |
| `Photos` | The library macOS keeps of what people shared with you. |
| `Group Containers/` any that belongs to Apple | Where macOS 26 keeps notes, reminders, calendars, voice memos, the journal, and more. Apple moves these between releases, so Peel knows them by their name and not from a list: `com.apple.` after an optional team and an optional `group.`, `groups.`, or `systemgroup.`. Only the restore images Apple Configurator keeps may leave: an `.ipsw` directly in its `Library/Caches/Firmware`, which macOS itself offers to delete in System Settings > General > Storage > iOS Files. |
| `Shortcuts` and its 2 group containers, `HomeKit`, `Accounts`, `Finance`, `IdentityServices` | Your shortcuts, your home, and your accounts and what they hold. |
| `Application Support/FaceTime`, `Application Support/CallHistoryTransactions` | Calls. |
| `Containers/com.apple.freeform`, `com.apple.journal`, the notes of Stickies, the store Safari keeps for itself | Boards, journal entries, stickies, and tabs. |
| `.Trash` | What is already deleted is not for Peel to delete again. |
| `.ssh`, `.gnupg`, `.aws`, `.password-store` | Keys, credentials, secrets. |
| `.android/debug.keystore`, `.m2/settings-security.xml`, `.gradle/gradle.properties`, `.git-credentials` | One key or credential each, named on its own so the cache around it can still be cleaned. The file stays, and any folder that holds it stays too. |
| The keys of desktop wallets and key tools, 121 places in all, listed under this table | Lose one and what it holds is gone unless its seed phrase was kept somewhere else. Each is named on its own, read from the documentation or the source of its project. The key stays, and any folder that holds it stays too. What comes back by itself beside it, such as a downloaded blockchain, can still go. |
| `.config`, `.cache`, `.local`, `.kube` and its `config`, `.CFUserTextEncoding`, the settings and history of your shell (`.zshrc`, `.zsh_history`, `.zsh_sessions`, `.bash_history`, and the like), and the settings of git and other tools (`.gitconfig`, `.gitignore_global`, `.netrc`, `.npmrc`) | Shared by many tools and owned by no app. They are never removed themselves. What one tool keeps inside `.config`, `.cache`, or `.local` still can be. |

<details>
<summary><strong>The wallets and key tools whose keys stay</strong></summary>

<br>

- the `wallets` and `wallet.dat` of Bitcoin Core, and those of Litecoin, Dogecoin, Dash, PIVX, Firo, Namecoin,
  Groestlcoin, Elements, Liquid, and Zcash
- the `wallets` of Monero, and those of MyMonero
- those of the Electrum family, Sparrow, Wasabi, Ginger, Specter, Ashigaru, Bitcoin Safe, and JoinMarket
- the `exodus.wallet` and `Backups` of Exodus
- Atomic, OneKey, Frame, Rabby, Stack Wallet, BlueWallet, My Wallet, Umami, Bisq, Haveno, Bison Wallet, Liana,
  Nunchuk, and Green
- the keystores of geth, Clef, Foundry, Hardhat, Ape, and Brownie
- the validator keys of Lighthouse, Prysm, and ethdo
- the Lightning nodes
- the ecash of Cashu
- the key files of Solana, Sui, Aptos, NEAR, Stellar, Starknet, Fuel, Avalanche, Tezos, Cosmos, Osmosis, Cardano,
  Decred, Chia, Grin, Kaspa, and Nano

</details>

### Outside your home

- **Everything inside `/System`, `/usr`, `/bin`, `/sbin`, and `/Library/Updates`,** where macOS stages its own
  updates. Only 2 kinds of things there may go:
  - A link that leads nowhere, directly in `/usr/local/bin`, `/usr/local/sbin`, or one of the 4 folders of
    `/usr/local` that shell completions are linked into. The tool of an app, or its completion, leaves such a link
    there once the app is gone, and the helper may take it. The link Peel makes to its own `peel` command may go too:
    Remove Peel hands it to the helper, as [The helper that runs as root](#the-helper-that-runs-as-root) says.
  - A folder directly in `/usr/local/Caskroom`, the record Homebrew keeps of an app it installed on an Intel Mac,
    which goes with the app.
- **These folders themselves, though not what is inside them:** `/`, `/Applications`, `/Library`, `/Users`,
  `/Users/Shared`, `/Volumes`, `/opt`, `/private` and its `var`, `tmp`, and `etc`, `/cores`, your home folder, every
  folder Peel searches, such as `~/Library/Caches`, every folder on the way to one, such as `~/Library/Audio`, and
  every folder Space empties, such as `/opt/homebrew/var/log`. Each is looked inside and never moved whole.
- **The data folder of a browser goes with the browser.** The folder inside it where the browser reads the manifests
  of its extensions is one Peel searches, and that does not keep the data folder in place.
- **What System Integrity Protection guards,** which macOS marks as restricted, is refused.
- **What macOS marks so that nothing can remove or rename it** is refused too, such as the private folders it makes in
  your temporary folder for the processes it runs in a sandbox. Peel lists such a folder there only when it belongs to
  an app, at its uninstall and in Orphaned Files. The row is left alone and says that macOS removes it at the next
  startup.
- **The folder macOS keeps beside your cache and temporary folders** (`X`). Peel looks at one thing only in it: a
  folder named for the identifier of an app and `.code_sign_clone`. That is the copy of itself a browser built on
  Chromium, such as Chrome, keeps there while it runs, and can leave behind when it is stopped abruptly. Peel lists it
  with that app, at its uninstall and, once the app is gone, in Orphaned Files. It counts only when it is a real folder
  named for that very app, never for another app of the same maker or for Apple. While the app runs, Peel leaves it
  unselected. Nothing else in that folder is read, listed, or moved, and the folder itself stays.

### What an app leaves in `/etc` and `/opt`

Peel never searches or changes what an app leaves in `/etc` or `/opt`, such as a rule for `sudo` in `/etc/sudoers.d`
or a path in `/etc/paths.d`. It tells you about it, with the command that removes it.

- **Which apps.** The apps are battery, Rancher Desktop, Postgres.app, Wireshark, Privileges from SAP, AnyDesk, and
  XQuartz. Before one of them goes, Peel names what of it is on this Mac, as the pages or the code of its maker name
  it, and the command that removes it. Peel does the same before Homebrew uninstalls the battery, Postgres.app,
  AnyDesk, or XQuartz cask.
- **Only for the app itself.** Any app can carry the identifier of another, so Peel names what is there, a command to
  run first, or a root certificate only for an app its maker signed. While another copy of that app stays on this Mac,
  Peel names none of them, since the copy still uses them.
- **The AnyDesk ID.** Before AnyDesk goes, Peel says first that `/etc/anydesk` holds the ID and alias AnyDesk gave
  the Mac, which removing that folder deletes for good.
- **Charging.** Peel does not change how the Mac charges. Before battery goes, it names `battery uninstall`, which
  turns charging back on if battery paused it at a limit.
- **Packet capture.** Peel does not change the packet capture devices of the Mac. Before Wireshark goes, or Homebrew
  uninstalls its cask, while ChmodBPF is on the Mac, Peel names the command that runs the Uninstall ChmodBPF package
  inside Wireshark. That package removes ChmodBPF and the access_bpf group it lets capture network traffic. The
  command runs the package as root, so Peel names it only inside a Wireshark its maker signed, with nothing in it
  changed.

### Everywhere on the Mac

- `/Library/Keychains`
- The network settings of the Mac, in `/Library/Preferences/SystemConfiguration`
- The settings that configuration profiles put in `/Library/Managed Preferences`. They belong to the profile, not to
  an app.
- The Trash macOS keeps at the top of every disk (`/.Trashes` and `/Volumes/<disk>/.Trashes`). Its contents are
  already on their way out, as those of your own `.Trash` are.
- Any `.photoslibrary`, `.photolibrary`, `.migratedphotolibrary`, `.musiclibrary`, `.tvlibrary`, `.imovielibrary`,
  `.fcpbundle`, or `.aplibrary`: the whole photo, music, or video collection of somebody. A folder with one of them 1 or
  2 levels inside stays too, since moving the folder would take the library along. The row says so, so nothing
  fails when you press the button.
- A browser profile with a wallet in it, and a folder that holds such a profile 1 or 2 levels down, as [Crypto
  wallets](#crypto-wallets) says.
- What macOS keeps under the name of Apple (`com.apple.`) directly in `/Library/Preferences`,
  `/Library/LaunchDaemons`, `/Library/LaunchAgents`, `/Library/PrivilegedHelperTools`, or
  `/Library/Application Support`, such as `com.apple.loginwindow.plist`. These are the settings and jobs of the Mac
  itself, which nothing but macOS makes again. The settings your account keeps for Apple apps, in
  `~/Library/Preferences`, are yours: resetting an app clears them, after saving a copy.
- Anything inside an app. Peel moves an app only whole, so what a package put inside an app is listed on Package
  Receipts and stays.

### What syncs to your other devices

Anything that syncs to your other devices stays, wherever it is. The Trash would take it from your other devices too.

- **iCloud and other cloud services.** What iCloud or another cloud service keeps stays, such as what is on your
  Desktop and in Documents when they are in iCloud Drive.
- **Sync apps.** What is in a folder that Syncthing, Resilio Sync, Synology Drive Client, MEGA, Nextcloud, or Dropbox
  outside File Provider keeps in step stays too. Peel knows such a folder by the entry each app writes at the root of
  that folder: `.stfolder`, `.sync/ID`, `.SynologyWorkingDirectory`, `.megaignore`, the hidden `.sync_` journal of
  Nextcloud, or `.dropbox.cache`
- **Only while that app is on this Mac.** That means macOS knows the app, or the program of Syncthing runs, or it is
  where Homebrew, MacPorts, or the guide of Syncthing for macOS puts it (`~/bin`). Only the app keeps the folder in
  step. Its entry stays behind when the app goes, and comes along when a folder is copied, so an entry whose app is
  not here counts for nothing.
- **What you see.** The row of such an item says why it stays. File Search does not list such a file, and says how
  many it left out. Duplicates lists such a copy marked Stays, never selected and never moved. Where the entry of an
  app is the reason, Peel names the app and the path of the entry, in the app and from `peel`
- **Nextcloud.** Its journal has no fixed name, so Peel reads each folder on the way to find it, however many items
  that folder holds.

### Work an app keeps only in a cache

Work that an app keeps inside a *cache* folder and nowhere else is refused too:

- A JetBrains IDE and Android Studio keep a history of your changes, which no repository may hold, in `LocalHistory`,
  beside their caches.
- Deno keeps `localStorage` and its key-value databases in `location_data`.
- Raycast keeps the images of your clipboard history in `Clipboard`, inside its cache folder.
- Zellij keeps the sessions it can bring back after you quit in `session_info`, inside its own cache folder.
- rclone keeps in its cache folder each file you wrote to a mounted remote until it is uploaded, and the listings
  `rclone bisync` starts its next run from. Peel reads what rclone notes of each file, so a cache whose files are all
  uploaded can go like any other.

Those folders stay. Any cache folder that holds one stays too: emptying "App Caches" in Space leaves them where they
are.

### What Peel cannot look inside

Peel finds a library, a browser profile with a wallet, or such work by looking 1 or 2 levels inside a folder.

- **A folder macOS will not let Peel list.** A folder with such a folder inside stays too, since what is in there is
  not known, and its row says so.
- **A very large folder.** A folder with a folder inside holding more than 100,000 items, too many for that quick
  look, is never selected for you. When you move it to the Trash in the app, Peel first reads it whole, name by name,
  with Looked at and Stop in the bar. It goes only when nothing there is something Peel protects. Stop leaves it where
  it is, and `peel` leaves it where it is.
- **An item that changed since the scan.** An item that is no longer what the scan found when it is about to move,
  such as a folder replaced by a link, stays too.
- **A folder only an administrator can move** is looked into by the helper, as root, before the helper moves it.
- **A folder macOS keeps closed until Peel has Full Disk Access** stays, and never goes to the helper: macOS keeps it
  closed to root too. Examples are the data of Chrome, Firefox, and Discord on macOS 27, and the caches of Safari.

### Your documents, your home, and your global settings

- **The `Data/Documents` of a sandboxed app** is refused. That is where the app keeps *your* work, not its settings.
  The rule holds for the folder around it too: while `Data/Documents` holds anything, or cannot be read, the whole
  container of the app stays. Peel shows it with the reason and does not select it.
- **The folders of every home** (Applications, Desktop, Documents, Downloads, Library, Movies, Music, Pictures,
  Public) are never moved themselves, though what you choose inside them can be.
- **The files of the global preferences domain** (`.GlobalPreferences.plist` and the files named like it) are never
  moved either. They hold your language, keyboard, and scrolling settings, which belong to no app.

### How the check cannot be tricked

- **Spellings of a path.** A disk ignores case unless it was formatted otherwise, so `~/Library/mobile documents` is
  the same folder as `~/Library/Mobile Documents`. `/var` and `/private/var` are one folder with 2 names. A symbolic
  link in any parent gives a third. Peel folds all of those spellings together before the check, and there are tests
  that try to get past it by each route.
- **Names and objects.** macOS also reaches a file through names that no list of spellings contains. A path can follow
  `/.nofollow/` or `/.resolve/0/`, and `/.vol/<device>/<inode>` reaches a file by its numbers alone. The usual way of
  resolving a path folds none of them, and the Trash takes a file under each. So Peel asks the system what it calls
  the item, from an open descriptor and not from the text, and asks the disk what the item *is*. The places the table
  names in your home, `/Library/Keychains`, and each folder that stays itself are known by their device and inode as
  well as by name, wherever a link leads them. While the disk a link leads to, or one mounted on the way, does not
  answer, Peel goes by the names alone, and nothing on that disk moves. If Peel cannot tell which disk that is, nothing
  moves at all. An item is refused when it, or any folder it really sits in, is one of them. That also catches a file
  name that begins with a combining accent, whose start a text comparison cannot see.
  Every other rule on this page judges an item by its names: as written, where it really sits, and as the system names
  it, spelled as the disk stores it.
- **Between the check and the move.** A check made by name and a move made by name are 2 looks at the disk. Between
  them, anything running as you can swap a folder for a link into Messages. So Peel holds the folder open, asks the
  question again about the name the system gives that open folder, and moves the item through it. Whatever the old
  name leads to by then is not touched.
- **A folder that became a link since the scan.** What an uninstall, a reset, or Orphaned Files found stays when a
  folder between it and the place its scan started from has become a link since. Those scans walk into real folders
  alone, so what the link leads to, on another disk perhaps, was never listed.
- **A network disk that stopped answering since the scan.** A move there would never end. So Peel asks the disk of an
  item right before the item moves, and when the disk does not answer in a few seconds, the item stays, with that
  reason. Put Back asks the disk an item goes back to in the same way.
- **What a rename can still take.** A rename still takes whatever holds the name at that instant. For the moves Peel
  makes itself, that is something your account could have moved anyway. The helper, which moves what only root can,
  checks each item once more in a folder only root can reach, as [The helper that runs as
  root](#the-helper-that-runs-as-root) says. Putting an item back holds the folder it returns to in the same way.
- **The cost.** Put Back in Finder does not know these items, since only the by-name call from Apple writes the note
  Finder reads. History in Peel puts them back, and in Finder they can be dragged out.
- **The first move on a disk.** One move still goes by name, the first ever made on a disk, because that call is the
  only thing that makes the Trash of a disk. What it moved is then compared with what was judged, and a difference is
  reported, not recorded.
- **Where Put Back writes.** The place Put Back writes to does not exist yet, so asking the disk about the file itself
  answers nothing. Peel asks about the deepest folder on the way that does exist, with every link resolved, and gets
  back the name the disk really uses. That also covers the letters the disk of a Mac treats as the same (`ß` for `ss`,
  the long `ſ` for `s`), which no lower-casing undoes. An item is judged where it sits, not where it points: moving a
  link moves the link.

</details>

<details>
<summary><h2>Peel itself deletes nothing of yours</h2></summary>

Peel itself never deletes anything of yours. It moves what it removes to the Trash, except what Homebrew deletes
itself, and records everything so History can put it back. The space is freed when *you* empty the Trash: Peel never
does that for you.

### What History keeps

- History keeps the most recent 20,000 items, fewer when their paths are very long. What it forgets is still in the
  Trash, and History says once how many older removals it no longer lists.
- A removal of more than History can keep is refused before anything moves.
- The record of what Peel refused to move keeps the latest 5,000 items, and says the same of what it no longer lists.
- What Homebrew deletes when Peel runs it is listed in History under Deleted by Homebrew. That list keeps at most the
  latest 1,000 commands, fewer when what Homebrew said is long, each with what Homebrew said. Nothing there can be
  put back.

### What `pkgutil` and Homebrew would delete goes to the Trash

- **An installer receipt you ask Peel to forget.** The 2 files that make it up go to the Trash through the helper,
  where `pkgutil --forget` would have discarded them for good.
- **The folder Homebrew keeps for an app it installed** (`brew --caskroom`), with the links Homebrew made into it,
  which `brew uninstall` would delete. They go after the app, Homebrew stops listing the app, and History puts them
  back. For an app already in the Trash, they go with what it left behind once the place Homebrew put it in is empty
  and Peel saw the app there, or the cask installs that one app and names its identifier.
- **Forget Cask.** The Homebrew page forgets a cask the same way when Homebrew still lists it though what it installed
  is not found. That is a cask whose apps are not where Homebrew put them anymore, or a cask with no app whose
  packages macOS has no receipt for. Forget Cask moves its folder to the Trash, with the links into it or into the old
  places of its apps.

### A removal reaches History even when something cuts it short

- Quitting Peel waits until History has the removal.
- `peel` carries on through Control-C or a closed terminal until it has written History.
- Each item is written down before it moves, on the drive ahead of the move, and again once it has moved. That holds
  for the moves Peel makes and for those of its helper.
- So a removal cut short by a crash, Force Quit, or a power cut still reaches History the next time Peel or `peel`
  opens it. It appears under the name of what it was removing, or, for a removal `peel` made, as an interrupted
  removal.
- When an item cannot be written down first, as on a disk that just filled up, it stays where it is, and everything
  after it in that removal stays too.

### Nothing moves from under a program that is using it

Right before anything moves, and again once a second while a removal of many items goes on, Peel looks at what the
other programs of your account are using:

- the files and named pipes they hold open
- the UNIX sockets they listen at, where their clients find them by name
- the program each process runs
- the script a program such as Node.js or Python was given to run, and the environment it runs from, such as `.venv`

A file or folder with one of them inside stays where it is. Peel names the program: an app as Finder names it, or as
Activity Monitor lists one with no icon in the Dock. It leaves out the helpers that run from inside a named app, since
they end with it. It also says how to free the item: quit the program, in Activity Monitor for an app with no icon in
the Dock. When launchd runs the program as a job, it says to stop it in Background Items, since launchd starts such a
program again.

- **Why.** Moving a database or a cache from under an agent, a daemon, or a server that is using it would break it.
- **A build tool daemon** stays after a build and keeps the caches of its tool open. Peel names it by its tool, with
  the command that tool documents for stopping it: `gradle --stop` for Gradle and Kotlin, `bazel shutdown` for Bazel,
  and `mvnd --stop` for mvnd.
- **A program of macOS,** such as a service keeping its cache open, is named as macOS. Nobody quits it, so the item
  stays where it is.
- **An app is code,** which loses nothing when it moves. So a program that only reads inside an app, as Safari reads
  the Safari extension of an app, does not keep the app in place. A program that runs from the app, or writes in it,
  does.
- **A folder only named like an app,** such as the web data or the cache an app keeps under its identifier, is no app.
  A program reading there keeps it in place.
- **An app that uninstalls itself once it is moved,** as Mullvad VPN, Citrix Workspace, TeamViewer, BlueStacks,
  NoMachine, and IDrive do, is not kept in place by a program running from it, since the uninstaller of the app stops
  that program. A program writing in it still keeps it in place.
- **A launch job that waits for an app to leave,** which macOS starts as soon as the app moves, keeps its file and its
  program where they are through that uninstall. Moving either would stop it halfway.
- **The background programs of the app itself.** When only the launch agents and daemons that run from inside an app
  keep the app in place, with what they started from inside it, an uninstall stops them first and then moves the app.
  It ends what a stopped one leaves running from the app, but never an app you have open. It starts them again if the
  app still stays, or if their file stays once the app has moved, and says which did not start and why.
- **An input method is asked to quit before it moves.** macOS starts it when you type with it and leaves it running,
  even after you remove it from the input sources, with no window to quit it from. So when only its own programs keep it
  in place, Peel asks them to quit and stops its launch jobs, wherever you move it from. If you type with it at that
  moment, macOS starts it again and it stays, and Peel says how to remove it from the input sources first.
- **An open app is asked to quit before it moves,** so it can save what is open, also when its own launch agent opened
  it at login. When launchd would start it again, Peel stops its launch job as soon as it has quit. While it does not
  quit, it stays, and its launch job runs on.
- **Peel itself counts too.** Whatever Peel runs from, and any folder holding it, stays, since only Remove Peel moves
  Peel.
- **A file open on a network disk that does not answer** is passed over, since nothing on that disk moves until it
  answers. Everything else the same program has open is still seen. While every disk answers, Peel waits for what macOS
  says of each open file, however long that takes on a busy Mac.
- **Programs of another account, or of root.** Of those, the programs of macOS among them, only the program can be
  seen, never the files it holds open. That is why Space also leaves the caches of macOS unselected. In the Library at
  the top of the disk, where those programs keep theirs, Space does not list them at all. You cannot quit such a
  program and Peel cannot either, so Peel never asks you to. What it runs from stays, and says so, until it is stopped
  in Background Items or by the uninstaller of its app. An app another user of this Mac has open stays until that user
  quits it in their account.
- **An open disk image.** The disk image service of macOS holds an open disk image under an account of its own, so
  Peel knows it from `hdiutil info`. It stays, and a folder holding it stays too, until it is ejected.

### Folders a service needs

- **The folder your crash reports are saved in,** `~/Library/Logs/DiagnosticReports`, never moves. The analytics
  helper of macOS cannot make it again once it is gone, and crash reports would stop being saved. Space offers only
  the reports in it, as it does in `/Library/Logs/DiagnosticReports`
- **The logs of services.** In `/opt/homebrew/var/log`, where the services of Homebrew write their logs, and in
  `/Library/Logs`, where services that run as root write theirs, Space offers files alone, those in the folders there
  included, and never a folder. The installer of a service, or `brew services start`, makes the folder the service
  logs into. launchd makes a missing log file again but never a missing folder, so a service whose folder had gone
  would not start at the next login.
- **What was written recently.** Peel cannot see what such a service holds open. So in those places, and in
  `/Library/Caches`, what was written in the last 15 minutes stays.

### A move never replaces what is already there

A move to the Trash, or back from it, never replaces what is already at the new name.

- **When the name is taken,** the item gets "name 2" up to "name 10", as Finder names a copy. After that it gets its
  name with the number its disk gives it, which no other item there has.
- **A disk that cannot refuse.** Most disks refuse to replace by themselves. On one that cannot, such as exFAT, Peel
  first takes the name with an empty placeholder, which only a free name allows. The move then replaces the
  placeholder.
- **exFAT and FAT32.** There, an empty file gets another number whenever the disk is mounted, and FAT32 reads the
  times of a file in the time zone the Mac has at that moment. So History knows what Peel put in the Trash of such a
  disk also by whether it is a folder and by the size of a file, and lets its creation time be off by whole quarter
  hours.

### What Peel deletes outright

What Peel deletes outright holds nothing of yours:

- such a placeholder, when the move it was made for fails
- the folder it makes to save the settings of an app before a reset, when saving fails before anything is written in
  it
- the folders it makes again on the way back for a Put Back, when the item then stays in the Trash and each is still
  the empty folder it made
- the folder Remove Peel gathers its own files in, once they are back out of it because its move was refused
- the empty settings file macOS writes back when Peel forgets a preference domain, as [What Peel changes besides
  moving files](#what-peel-changes-besides-moving-files) says
- the key named Peel History that Peel keeps in your keychain to seal History. Remove Peel deletes it, and puts it back
  when Peel or History stays. It finds the key by the service and account Peel gave it, never by its name.

The list of refusals, with any copy of it set aside because it could not be read, goes to the Trash when
`peel history --refused --clear` is asked to forget it, after a question.

### What History cannot undo

5 things Peel starts cannot be undone by History, and Peel asks before each of them. Only the reset that goes with an
uninstall can happen without a question, once you turn that question off in Settings > Applications:

- **The uninstall Homebrew does,** which deletes what it removes.
- **The upgrade of a cask,** which deletes the version of the app it replaces. The upgrade of a formula keeps its
  earlier versions until a cleanup.
- **The cleanups of Homebrew** (Clean Up, and clearing older or every download), which delete what they remove. Besides
  downloads and old versions, that is the formulae nothing needs anymore, and the broken links and empty folders in the
  prefix of Homebrew (on a Mac with an Intel processor, `/usr/local`). An upgrade from the Homebrew page never cleans up
  by itself, although Homebrew would by default. If one of the settings files of Homebrew (`brew.env`) turns that
  cleanup back on, the Homebrew page says so and Peel leaves upgrades to Terminal.
- **Resetting the privacy permissions of an app:** when you uninstall it, unless you deselect Reset privacy
  permissions in the question Move to Trash asks, and from its page or the Reset sheet when you choose it. With that
  question turned off, every uninstall resets them.
- **Force Quit,** which Peel offers when an app it has to quit is still open after 10 seconds, and which loses what
  that app had not saved.

Forgetting a preference domain after a removal is not one of them. It happens only once the file is in the Trash, and
putting the file back undoes it, until the app writes its settings again.

After each uninstall and cleanup that Homebrew runs from Peel, History lists the command under Deleted by Homebrew,
with what Homebrew said and, for an uninstall, the package. So the record stays after the window of its output
closes. Nothing there can be put back.

### Apps that delete something of their own once they are moved

6 apps delete something of their own once they are moved, and Peel says so before it moves them. For each, Peel
lists what the app would remove and never moves it, since moving it would stop that cleanup before it finished.

- **Mullvad VPN.** Its service logs the Mac out of its account and deletes its settings when the app leaves the
  Applications folder. What that service removes: the file of its launch daemon, its command links and shell
  completions, its receipt, its logs, its caches, and its settings. Mullvad also puts an uninstaller inside the app. Peel
  gives the command that runs it only while Mullvad signed the app and nothing in it has changed since.
- **Citrix Workspace.** Its own agent opens the uninstaller from Citrix once the app is gone from the Applications
  folder. That uninstaller asks for an administrator password and, if you continue, deletes the app, even from the
  Trash, and its system files. What it deletes: its launch agents and daemons, its folders in the Library, its logs,
  its receipt, and its settings.
- **TeamViewer.** Its own daemon opens the TeamViewer uninstaller once TeamViewer or TeamViewer Host is in the Trash.
  That uninstaller asks to remove the components it keeps in the system and, if you continue, deletes them. What it
  removes: its launch daemons and agents, its helpers, its folder in Application Support, its authorization plug-in,
  its audio driver, and its printing files.
- **BlueStacks.** It installs a cleanup that watches BlueStacks and BlueStacks Air multi-instance manager. Once either
  leaves the Applications folder, the cleanup runs as an administrator and deletes the other one, the data BlueStacks
  keeps for every account in `/Users/Shared`, and your now.gg sign-in unless BlueAI is installed. What it removes: the
  file of its launch daemon, its program, that shared folder, and its receipt. Peel also lists the folder holding its
  program, and never moves it.
- **NoMachine.** Its own service runs as an administrator, without asking, once NoMachine leaves the Applications
  folder. It ends the programs of NoMachine and deletes its launch jobs, its audio drivers, its printing backend,
  `/etc/NX`, and its receipts, and it can delete the app from the Trash too. Then NoMachine Uninstall asks for an
  administrator password and deletes the accounts NoMachine made and its folder in Application Support.
- **IDrive.** Once IDrive leaves the Applications folder, its daemon opens the IDrive uninstaller, which asks to
  remove IDrive and its components. On Continue, it deletes its launch daemons, its Finder agent, and the helper tools
  the daemon runs from. Peel also lists the folder holding the program of that daemon, and never moves it.

Each of the 6 counts only while macOS has the job that runs its uninstaller. With the background items of the app
turned off in System Settings, nothing of it runs, and Peel lists what that uninstaller would remove as it lists the
files of any other app.

### When History is damaged or cannot be written

- **A damaged record** is set aside under another name and never overwritten, because it is the only way back from a
  removal.
- **A record that cannot be read at all.** Peel moves nothing, since what it moved then could not be put back. That
  lasts until the record can be read, or until you start it over in History, which keeps the old file beside the new
  one.
- **A record that cannot be written.** The same holds on a full disk, when the folder of Peel cannot be written, or
  when one of its files is a link, until it can be written. Peel reads a file of its own through a link, but never
  writes over one or through one.
- The `peel` command says so and moves nothing either.

### Put Back reads the record as a request

The record is also a file any process running as you can rewrite. So Put Back reads it as a request, not as a fact.

- **Only from a Trash of yours.** Put Back takes only something that really sits in a Trash of yours: `~/.Trash`, or
  `.Trashes/<uid>` at the root of another disk. That includes the data of the startup disk when your home folder is on
  another disk. Peel asks this of the folder itself, with every link resolved. A folder that is merely called
  `.Trash`, a link into Messages, or the Trash of iCloud Drive is refused.
- **Only the very item that went.** History keeps which item it was: its inode and when it was made. So once the Trash
  is emptied, another item that lands in the same place, such as the `node_modules` of another project, is never put
  back in its place.
- **Never inside an app,** since Peel moves an app only whole.
- **The seal.** Each record, and each line of the journal Peel writes, carries a seal: an HMAC made with a key the app
  keeps in your keychain as Peel History. So a record another program wrote or changed cannot send Put Back anywhere:
  one whose seal does not match moves nothing.
- **The key.** Peel reads it from your login keychain alone, where macOS gives an item back without a question only to
  the app that made it. A key in any other keychain is not looked for, and one macOS would ask you about, as it does for
  a key another program put there, counts as no key.
- **A record with no seal** was written by an earlier version, or by the `peel` command, which never reads that key.
  It goes back into your Desktop, Documents, Downloads, iCloud Drive, or the container of another app only once you
  say so, and `peel restore --yes` leaves it in the Trash. Peel asks about the place the path leads to, through any link
  on the way, and looks again as the item moves, so your yes counts for that place alone. A seal made with an earlier
  key, such as one a new keychain no longer holds, counts as no seal.
- **A link put on the path since.** A seal covers the path as Peel wrote it, and a program can put a link on that path
  later. So when the path of an item leads into one of those places and its record names another, Put Back asks first,
  and Undo leaves the item in the Trash.
- **An empty folder** Put Back brings back on the way to an item is judged by the seal of its own record.
- **Forgetting a record.** History offers to forget a record only once its item has certainly left the Trash, or is on
  a disk you say will not come back. It asks first, and looks again just before. An item Peel is not allowed to look
  at is shown as not known and kept. Forget… at the foot of History does the same for the removals you select, and
  never takes what is on a disk that is not connected.

</details>

<details>
<summary><h2>What Peel changes besides moving files</h2></summary>

Some of what Peel does is not a move to the Trash. Each is here with how it is undone.

| What Peel changes | How it is undone |
| --- | --- |
| A preference domain is forgotten (`defaults delete`) once its file is in the Trash | Putting the file back from History, as described below |
| A launch job is stopped (`launchctl bootout`) once its file is in the Trash | Putting the file back from History, which starts the job again (`launchctl bootstrap`, a daemon through the helper) |
| The icon of an uninstalled app is taken out of the Dock, which restarts the Dock | Putting the app back from History puts its icon back where it was. The icon of an app that was already in the Trash does not come back |
| The privacy permissions of an app are reset, when it is uninstalled unless you deselect it, or when you choose it on its page | Cannot be undone: the app asks again for each permission |
| An app Launch Services knows no copy of is registered with it before its privacy permissions are reset, since `tccutil` finds an app only through Launch Services, and an app History puts back is registered again | Nothing to undo: it is the same record macOS makes of an app Finder shows |
| Homebrew uninstalls a package, or cleans up its downloads, the old versions it kept, and the formulae nothing needs anymore | Cannot be undone: Homebrew deletes what it removes. History lists each command under Deleted by Homebrew, with what Homebrew said |
| Homebrew upgrades a package, updates itself and its taps, or repairs the links of its taps (Upgrade, Upgrade All, Update, Repair Taps) | Not through History. An upgrade replaces the version that was installed, the upgrade of a cask deletes the app it replaces, and the earlier versions of a formula stay until you clean up |
| An app that would not quit is force quit, only when you choose it | Cannot be undone: what the app had not saved is lost |
| Remove Downloads frees the copy this Mac keeps of a file in iCloud Drive | The file stays in iCloud and downloads again when you open it |
| Build Artifacts leaves the build folders of a project out of Time Machine, when you ask it to | The same checkbox takes the mark off, and leaves alone a mark a tool put on what Peel never marks |
| A background item is stopped, restarted, run now, unloaded, loaded, disabled, or enabled | The same buttons in Background Items. A disabled item stays disabled after a restart until you enable it |
| A background job a deleted app left loaded is removed (`launchctl bootout`) | Nothing to bring back: its app, and what the job ran, are gone |
| The file of an agent in your own `~/Library/LaunchAgents` is edited in Background Items, only when you save | Putting the file as it was back from History, which first moves your edit to the Trash, where History keeps it too |
| A tweak changes a setting of macOS, and the Dock, Finder, Control Center, or the window manager restarts to read it, which on macOS 26 stops anything Finder is copying | Turning the tweak off puts back what was there before, what you keep in the Dock included, or leaves it to macOS. Turn All Off puts back only what Peel changed, and leaves what you set yourself as it is |
| The Terminal page adds the profiles and options of Peel to Terminal, makes `~/.hushlogin`, writes the shell and ssh files of Peel, and changes the settings of Git | Put Back, turning the setting off, or Turn All Off, as [Terminal settings](#terminal-settings) says |

The first 3 happen after a move, and only for what really moved.

### A preference domain is forgotten

Peel forgets the domain (`defaults delete`), or macOS could write the file again from memory.

- **While macOS still holds the domain,** as it does for a moment after the app quits, it answers by writing the
  domain back, empty, where the moved file was. Peel deletes that file, which holds nothing, so History can put the
  real one back. It does so only when nothing was at that name before, the file is yours, and it holds no setting at
  all.
- **Otherwise** macOS answers that the domain is not found and changes nothing.
- **Put Back undoes it.** A file put back from History is read again at once, so History undoes it for an app that has
  not run since.
- **Where it is done.** Only for a file that went from your own `~/Library/Preferences`, or, when you reset a
  sandboxed app, from the Preferences folder in its container.
- **Where it is never done.** Never for the copy every account shares in `/Library/Preferences`. Never while the
  container of the app still holds its own settings. Never for a domain of Apple on behalf of another app. Never for
  the domain of Peel while Peel runs. Never for the global domain under any of its names.

### A launch job is stopped

Peel stops the job (`launchctl bootout`), or launchd would keep it running and start it again. When the job runs an app
you have open, Peel asks the app to quit first, and leaves the job as it is while the app stays open. When nothing
would start that app again, Peel leaves both alone: the app stays open, and launchd forgets the job once you log out.
Stop, Restart, and an edit of the file in Background Items ask the app to quit first too.

Putting the file back from History starts again the job Peel stopped, as the file back in place declares it (a daemon
through the helper, unless macOS does not say the helper runs or the helper stops answering during that Put Back: then
the daemon stays stopped, and Peel says so). A job turned off in System Settings stays off, and one macOS does not say
whether System Settings allows stays stopped, and Peel says so and how to start it. A job that was not running, or that
Peel left alone, stays as it was.

### The icon of an uninstalled app leaves the Dock

Peel takes the icon of the app out of the Dock, where it would stay as a question mark, unless you deselect Remove
from the Dock in the question Move to Trash asks. With that question turned off in Settings > Applications, every
uninstall takes the icon out.

- Taking an icon out, or putting it back, restarts the Dock, which brings minimized windows back onto the screen.
- Putting the app back from History puts its icon back where it was.
- The icon of an app that was already in the Trash goes once the files it left behind move, and does not come back.
- An icon leaves only once Peel has saved where it was, and Peel says so when it could not.
- On a Mac where a profile sets the apps of the Dock, Peel leaves the Dock as it is.

</details>

<details>
<summary><h2>What is selected for you</h2></summary>

Peel selects for you only matches it is `certain` or `likely` about, and only when nothing else installed on the Mac
uses them. The rules of each page are under [More about each page](#more-about-each-page). What follows holds on every
page.

- **Your own choice for the pages of Applications.** Open the page of an app with everything selected, in Settings >
  Applications, starts off. With it on, the page of an app and the page of several apps start with every row selected
  that you can select. That takes what the rest of this chapter says Peel leaves unselected, such as a folder with a
  wallet inside or what may exist only on this Mac. What cannot be selected stays unselected, and so does everything
  of an app that would stay.
- **Pages that select nothing.** Developer, Build Artifacts, Space, and Installers and Backups select nothing for you.
  Opening a page selects nothing, and Select Recommended selects what Peel recommends there.
- **Orphaned Files** selects nothing for you either, and `peel orphans --remove` leaves out everything Peel holds
  back.
- **Duplicates.** When a scan you started ends, Duplicates selects every copy of each group except the one it suggests
  keeping. Check which copy stays before you move the others.
- **Select All.** On every list, Select All selects every row you can select, what Peel holds back included. It asks
  first, counting what Peel does not recommend. Return answers Select Recommended, or Cancel when nothing is
  recommended. Each held back row still shows its reason beside it. For the pages of Applications, you can turn that
  question off in Settings > Applications.
- **A size that is not known.** A folder macOS would not let Peel read, and a folder Peel could not measure in time,
  are not selected either. Both are shown with their size as "Unknown", never as 0, in every tool and in History
  once they are moved. A folder too big to read quickly may be exactly the one with work inside, and nothing is
  selected for you without saying how much it is. A total that leaves such a folder out reads "Over" what is known.

### Never selected for you, wherever a page finds it

- **A wallet, a password database, or the state of Terraform.** A wallet file, a password database (the `.kdbx` of
  KeePass, the `.keyx` of KeePassXC, a 1Password vault kept outside an account, `.opvault` or `.agilekeychain`), and
  the state of Terraform (`terraform.tfstate`, the only record of what it made) are never selected, wherever a page
  finds them, File Search included. The same holds for a folder with one of them, a repository, or a signing key
  inside.
- **What an app keeps that may exist only on this Mac.** Peel knows each kind where the documentation or the source of
  the app says the app keeps it, or where its Homebrew definition names its folder. Anything named as the backups of
  an app, as the saves of a game, or as the project library of DaVinci Resolve, counts the same way, and the folder of
  the app that keeps them counts too. The kinds are listed below.
- **`/Users/Shared`.** It belongs to every account, not just yours.
- **What changed lately.** A project changed in the last 7 days, and a download that changed in the last day, which
  may still be going.
- **What a program is using right now.** A file a program has open right now. On Space, Orphaned Files, Developer, and
  Build Artifacts, a folder a program has something open in, runs from, or listens at a socket in. On Build Artifacts,
  every folder of a project a program runs from, or runs a script in, right now. A disk image that is open right now,
  or that Peel cannot tell is closed because macOS did not say which are open.
- **Crash reports.** The reports macOS wrote when an app crashed, which the developer of the app may still ask for.
- **Scripts you gave an app.** The scripts you put in the folder of an app in `~/Library/Application Scripts` for it
  to run, which the app itself can only read. The folder is shown and not selected while anything is in it, a copy or
  a link to a script kept elsewhere included, at an uninstall and in Orphaned Files. The `.DS_Store` Finder writes in
  a folder it has shown does not count.

<details>
<summary><strong>Every kind of data Peel treats as kept only on this Mac</strong></summary>

- local mail and message history
- the vaults and backups of a password manager, the codes of an authenticator, and the keys an SSH client keeps only
  on this Mac
- the passwords saved in a browser, any one built on Chromium or Firefox, or in a remote access app, and the ID a
  remote access app gave the Mac
- VPN connections and identities
- the list of torrents of a torrent client
- the saves of a game, those of any game made with Unity among them, and what is in a folder called `saves`,
  `SaveGames`, `savestates`, or `memcards`, as games and emulators name theirs, however deep it is
- the documents you have not saved yet, which macOS keeps in the container of an app, and the documents in the container
  an app shares with its extensions
- virtual machines and Windows bottles: the packages of VirtualBuddy, Parallels, VMware Fusion, UTM, and Viable, a
  Wine prefix with its `drive_c`, an 86Box machine, and the disks of Docker, OrbStack, and Rancher Desktop
- a database, and the saved connections of a database client, a file transfer app, or a terminal
- the sites in the folder of MAMP or XAMPP, and the Python environments made in JupyterLab Desktop
- the connections and recordings of a remote desktop app
- the rules of a debugging proxy, and the requests and projects of an API client
- the workflows, macros, snippets, and rules you made in an automation app
- your tasks, journals, notes, feeds, or accounts, or the hours an app recorded, where the app keeps them on this Mac
- the library of a media server, and the backups a backup app was set up to make
- the projects of a video editor, and the presets and add-ons of Blender
- the conversations of an AI app, and the pictures and workflows made with one
- the scenes and profiles of a streaming app
- the templates and dictionaries of an office suite
- the scripts and dynamic profiles of a terminal
- for a code editor: its notes, the chat sessions of its agent, unsaved files, local history, scratch files, query
  consoles, and the packages you made for it
- the files a sync app could not upload
- the sign-in a tool saved when you logged in, such as that of Docker or Cargo, and the keys in the settings of an
  editor for its MCP servers

</details>

### Where a repository can still be selected

A repository can still be selected in 2 places, since its tool makes everything there again.

- **The `.build` of Swift Package Manager.** Swift Package Manager tags that folder as a cache (`CACHEDIR.TAG`) and
  clones the dependencies of a package there. `swift package reset` deletes the folder whole, so Build Artifacts can
  still select it.
- **A cache on the Developer page.** That is a folder the documentation or the source of its tool shows to be a cache,
  such as the packages Xcode checks out into DerivedData, or the clones Cargo and Swift Package Manager keep. The tool
  clones them again when it needs them.
- **A tag alone is not enough.** A tag never makes a repository selectable, and never makes a folder recommended.
  Anyone can write one, and people tag their own big folders so that backups leave them out. A folder only its tag
  marks is listed and left to you.
- **Carthage.** Of the folder of Carthage in a project, only `Carthage/Build`, which `carthage build` makes, is
  offered. Its checkouts, which people commit in, carry no such tag and are never listed.

</details>

## More about each page

[GUIDE.md](GUIDE.md) says how to use each page of Peel. Here is the rest, page by page: what each one lists, what it
never selects for you, and what it tells you along the way.

<details>
<summary><h3>Uninstalling an app</h3></summary>

#### How an app reaches the page

- **Apps you drop on Peel.** macOS hands Peel first the apps that were opened before. It then asks about each app
  downloaded from the internet and never opened, as it does the first time such an app opens. After Cancel there, it
  hands Peel none of the rest.
- **Where Finder offers Uninstall with Peel.** Anywhere on the startup disk. On another disk that can be written to,
  Finder offers it for an app in the Applications folder there, or in yours when your home folder is there. That way,
  the disk keeps its own icon in the Finder sidebar.
- **Where Finder does not offer it.** For an app macOS protects, such as Safari or one in its own `/System` folder.
  For an app on a disk that can only be read, such as the disk image of an installer, or on a network share, unless
  your home folder is on that share. Nothing moves from there.
- **Watch the Trash** makes its offer once Peel has Full Disk Access. Peel then keeps running after you close its
  window: in the menu bar or, with Show in Menu Bar off, in the Dock, where you can quit it. An old copy thrown away
  while another copy of the app is still installed brings no such offer, since nothing was left behind.
- **Apps you keep outside the Applications folders,** such as on another disk, join the list once you add their
  folder, or that disk itself, in Settings > General > App Folders. The same goes for apps kept deeper in an
  Applications folder than the 3 levels Peel looks through, such as the editors Unity Hub installs in
  `/Applications/Unity/Hub/Editor`

#### What is selected

- **Each file comes with a reason.** For each file, Peel says what tied it to the app, such as the bundle identifier
  of the app, its signing team, or a Homebrew cask that names it.
- **What Peel is sure of, or nearly, is selected:**
  - the files matched by the identifier of the app or by its name
  - the receipt of its installer, when nothing else on that receipt is left outside the app
  - the folder Homebrew keeps for an app it installed, so that Homebrew stops listing the app once it is gone. Where
    Homebrew installed a whole folder that holds more than the app, that one is not selected: Homebrew removes the rest
    only while it is there.
- **What the updater of the app downloaded.** electron-updater keeps the downloads of an app in the folder the
  settings of the app name: the name of the app and `-updater`, in `~/Library/Caches` or, before electron-updater 6,
  in `~/Library/Application Support/Caches`. Velopack keeps them in `~/Library/Caches/velopack` and the id its
  manifest in the app declares, and names its log in `~/Library/Logs` after that id too. Each belongs to the app
  whatever the app is called, and is shared only with another app or copy that names the same one.
- **The folders the product file of the app names.** A JetBrains IDE names its settings, caches, and logs folders in
  its `product-info.json`, such as `JetBrains/IdeaIC2025.2` in Application Support, Caches, and Logs, and only a name
  that carries the release is believed. A code editor built on VS Code names its extensions folder and its shared data
  folder in its `product.json`, such as `~/.vscode-insiders`, taken only while it holds what VS Code writes there
  (`argv.json`, `sharedStorage`). Each is shared only with another app or copy that names the same folder. The
  settings folder of an IDE with your scratch files or query consoles inside is shown and never selected.
- **A link or a Finder alias to the app goes with it,** when it is in `/Applications` or in the Applications folder of
  your home. An example is an alias to an app you keep on another disk. Orphaned Files lists an alias whose app is
  already gone.
- **An empty folder of the maker.** A folder in your Library or in `/Library` that is named for the app or its maker,
  such as `Application Support/<Maker>`, goes to the Trash with the app when the uninstall leaves it empty. It goes
  through the helper when its files went that way. These stay: a folder with anything left inside, a hidden file
  included, a folder with another name, a folder macOS keeps for its own services under that name, and the Library
  folder itself.
- **An item inside another one on the list,** such as the part of a folder that a Homebrew cask names, says so under
  its name. Moving that folder moves it too, and the total counts it once.

#### What is shown and left to you

- **Shared means left unselected.** Anything another app uses is shown and left unselected. That includes what another
  copy of the app uses: a copy macOS knows anywhere, such as an older copy in Downloads or one on another disk, named
  by where it is.
- **Apps of the same maker.** An app of the same maker kept outside the Applications folders, such as a Nightly build
  on another disk, counts like one inside them. An app Peel saw installed before counts too: the files named for a
  Nightly you removed belong to it, not to this app, and Orphaned Files lists them under it. What is named for another
  app of the same maker belongs to that app and is not listed when macOS knows that app anywhere, such as a build Xcode
  keeps, and when that app sits in a folder macOS loads plug-ins from, such as an input method, whether macOS has
  registered it or not. An item that is itself another app of the same maker is not listed, whether macOS has
  registered it or not. A launch job that runs a program inside such an app belongs to that app and is not listed,
  unless that app sits in a folder that goes with this app, such as a helper the app keeps in its Application Support
  folder: then the job goes with that folder.
- **When Spotlight cannot say.** Peel learns of the apps of the same maker from Spotlight. Peel leaves unselected what
  only the name of the app claims while Spotlight does not answer, does not index the disk your home folder is on, or
  is not known to keep the index of that disk up to date (it stops on a nearly full disk). Such an app may use it too.
- **A browser folder another browser reads** is shared with that browser. Every build of Brave reads the native
  messaging manifests other apps, such as a password manager, leave in the folders of Chrome, so uninstalling Chrome
  leaves them while Brave is installed.
- **A guess waits under Review Before Removing.** A guess is a match on the start of a name, or on an identifier that
  the maker of the app or its signing team also uses. What is shared, and what Peel held back, waits there too.
- **A name alone is a guess in 4 places.** What only the name of the app matches there is shown and never
  selected, since a folder of that name may belong to another program:
  - inside a folder that is not named for the app or for its maker, such as the folder of another app, of Apple, or of
    a command-line tool
  - at the top of your home folder or of a Library
  - in the folder of a maker there
  - where a developer tool with no app keeps its files, as the Developer page knows them, such as
    `~/Library/Caches/Homebrew`: `brew` keeps its downloads there, and it stays when the Homebrew app goes
- **The folder of a maker.** When no other app of that maker is installed, what its folder holds is shown the same
  way, since the maker may have put there what none of its apps made. Examples are `Application Support/Microsoft` for
  the last of the Microsoft apps, and `/Users/Shared/Epic Games` for the launcher of Epic. A folder macOS keeps under
  the name of a maker, or one every Mac gets from Apple, such as `/Library/Google` or
  `/Library/Application Support/Mozilla`, belongs to no maker.
- **What an app only carries.** An app can hold a helper, or a launch job, under the identifier of another maker. What
  is named after that identifier is listed and not selected, and an app the identifier belongs to shares it. The file
  of a job is selected when its program is in the app, or when the team of the app signed the program and the file
  names the app or has the label of a job the app carries.
- **One updater for all the apps of a maker.** A browser made from Chromium, such as Google Chrome, can carry an updater
  that is installed once and keeps every app of its maker up to date. What that updater keeps, its job, its settings,
  its folder, and the older updater it brings along, is listed and not selected when one of the apps goes: the others
  still need it, and it removes itself once the last of them has gone. Peel knows such an updater by the job it
  installs, while the program of that job is there. A reset leaves it alone too.
- **A name another app carries.** What only the name of the app matches is left unselected while another installed
  app, whoever makes it, holds that name as whole words in its own name, as Epic Games Launcher holds Epic. 2 things
  do not count: a word in the name of an app that comes with macOS, and the name of another app for what sits in the
  folder of the app itself or of its maker.
- **A default identifier names no maker.** The packagers of Electron name an app `com.electron.<name>` when its maker
  sets no identifier, Qt names it `com.yourcompany.<name>`, and ToDesktop and install4j write their own. Apps of many
  makers carry these, so none counts as a maker. One such app never lists or shares the files of another as those of
  its maker.
- **A plug-in goes by what it declares.** Its name says what it does rather than who made it. So a plug-in called like
  the app is selected only when the identifier it declares is that of the app or of its maker.
- **An audio plug-in is never selected for you.** Music apps and other hosts load an Audio Unit, VST, VST3, CLAP, AAX,
  or MAS plug-in on their own, whatever became of the app it came with. The page of the app lists it unselected, in
  Orphaned Files it leaves its group unsure, and a click still selects it.
- **What may exist nowhere else.** A folder holding a wallet, a signing key, a password database, or a repository, and
  a place where an app keeps what may exist only on this Mac, are shown with the reason and not selected. [What is
  selected for you](#what-is-selected-for-you) lists every kind.
- **Simulators and virtual machines.** Uninstalling Xcode lists the simulators it made in your home folder, with the
  apps installed in them and their data, shown and never selected. Uninstalling Genymotion, Rancher Desktop, Parallels
  Desktop, VMware Fusion, or VirtualBox lists its virtual machines the same way.

#### What cannot be selected

Such a row has a symbol where its checkbox would be. Click the symbol to see why the row stays.

- **The data of another app.** A folder that holds what another installed app keeps as its own, as the Developer page
  names it, such as the folders of Xcode in `~/Library/Developer`, is listed with that app named. It goes with that
  app, never with this one.
- **What Peel refuses to move:** anything that syncs to your other devices, the container of an app that holds your
  documents, and a folder around a photo or music library.
- **What is locked in Finder,** itself or the folder it is in, and what is on a disk that can only be read. Nobody can
  move it, an administrator included, and every page that moves something to the Trash says so on its row. To move what
  is locked, choose File > Get Info in Finder, deselect Locked, and rescan.
- **What is on a network disk,** such as a shared folder of a NAS. macOS keeps no Trash there, and Peel deletes nothing
  for good, so it leaves what is there alone, whoever may change it. Finder can delete it there, at once and for good.
  When your home folder is on a server, what is on that server goes to the Trash in your home folder, as macOS does it.
- **An authorization plug-in.** macOS loads one from `/Library/Security/SecurityAgentPlugins` when a rule of its
  authorization database names it, at login among others, and taking away one a rule still names can keep anyone from
  logging in. No public tool lists every rule. So Peel shows it on the page of the app, in Orphaned Files, and in
  Package Receipts, and leaves it to the uninstaller of its maker.
- **What only an administrator can move** stays where it is when the helper is not allowed to move it from there. Once
  the app is gone, Peel says how many items stayed, and Orphaned Files lists them under Needs an Administrator, with
  how to remove them in Finder.

#### What is never listed with an app

- **What macOS installed.** Something an installer package of Apple put on the Mac, as its receipt shows, is never
  listed with an app, whatever it is named, and never among what an uninstall leaves for an administrator. An example
  is a folder Xcode installed that is named for Chrome.
- **What macOS keeps under a plain name.** The services of macOS keep some folders and files under plain names in your
  Library and in `/Library`, such as `Application Support/Knowledge`, `Caches/GeoServices`, `Logs/Assistant`,
  `/Library/Preferences/Logging`, the `WebKit/Databases` of WebKit, or `Cookies/Cookies.binarycookies`. An app called
  by the same name never takes one, and Orphaned Files never lists one once such an app is gone. Peel knows each from
  macOS itself: a part of the system called by that name, or one that names the path.

#### An app that stays keeps its files

- **Nothing at all is selected for an app that would stay:** an app macOS keeps, one that is part of another app, one
  the helper may not move, or one that needs the helper while the helper cannot act. Its files say why, and Select All
  asks before it takes them, unless you turned that question off in Settings > Applications.
- **An app that is part of another,** such as a helper app inside the app it serves, is never moved on its own, from
  the app or from `peel`. It would be cut out of the app it belongs to.
- **Several apps at once.** When you remove several apps at once and deselect one of them, it stays too. Its files
  leave the selection, those it shares with the other apps included. Selecting it again brings each file back once no
  app that stays still uses it, unless you selected or deselected that file yourself meanwhile. When you select a file
  of an app that stays, the question says how many files go without their app.
- **What you change stays as you left it** while the app is selected in the list or its page is open, also when you
  select or deselect another app, look at another page, or the app updates. An app that needs the Peel helper leaves the
  selection while the helper does not answer, and comes back as you left it.

#### Apps left to the uninstaller of their maker

A security or management agent, a VPN, a backup app, or another app whose maker documents removing it with an
uninstaller of its own is listed, and nothing of it can be selected. Moved from its place, it would leave behind what
it keeps in the system and the settings that manage it. The apps are named below.

- **Its page** names the uninstaller of the maker, or opens the app whose own command removes it, and links to the
  instructions of the maker. When that uninstaller deletes for good what the app keeps, the page says so first and
  names the folder. The uninstaller of ClamXAV deletes the files it holds in quarantine, that of Laravel Herd the
  databases of its services, and that of Tunnelblick your VPN configurations.
- **A copy Homebrew may have installed.** Where Homebrew removes all that the step of the maker removes, as for Oracle
  VirtualBox, the page names `brew uninstall --cask` in place of that step. Where Homebrew would leave something
  behind, as for Adobe Creative Cloud, it names that command after the step of the maker, to take the app off the list
  of what Homebrew installed. That command has `--force` where the step removes a script that Homebrew runs, as for
  Karabiner-Elements, since Homebrew stops when the script is gone.
- **How Peel knows such an app.** By the team its checked signature names, a signature that seals the Info.plist of
  the app, and by its identifier, both as the maker documents or signs them. Never by the identifier alone, which any
  app could claim. An app its maker ships without an identifier, such as OpenSC Notify, is known by the place the
  maker puts it, with the same team.
- **`peel uninstall`** refuses such an app and names the same uninstaller.
- **An uninstaller that is an app,** such as Chrome Remote Desktop Host Uninstaller from Google, Wacom Tablet Utility,
  or Avast Security Uninstaller, is treated the same way. Moved on its own, it would leave the product installed, so
  its page offers to open it.
- **An uninstaller beside an app or named for it in an Applications folder,** such as Uninstall TurboVNC beside
  TurboVNC Viewer, is offered only when the team of the app signed it and its whole seal holds.
- **Before Peel opens an uninstaller,** it reads the whole seal of the uninstaller, every file and every architecture,
  and opens none that changed after its maker signed it.
- **Before Peel gives a command that runs something inside an app,** such as the script of Cloudflare WARP, it reads the
  whole seal of that app, and gives none once the app changed after its maker signed it.
- **Once such an app is gone** and no other app of that product is installed, what it left names the same uninstaller:
  its group in Orphaned Files, a job it left in Background Items, and a receipt of its package in Package Receipts.
  That uninstaller also takes what the app kept in the system. While an app of the product is installed, they name
  none, since that uninstaller would take the installed app too.
- **A plug-in of such a product,** such as the audio driver of Boom 3D, the settings pane of Nessus, or Google Japanese
  Input itself, names the uninstaller on its page in Plug-ins and in the question before it moves. It still moves by
  itself when you ask.
- **A package the uninstaller leaves on purpose** names none. The script of Anka Virtualization leaves the package of
  its agent, which Package Receipts weighs like any other.
- **An app whose own command removes it.** What it left names the other way its maker documents, while that way is on
  the Mac, such as `tmectl uninstall` for TimeMachineEditor.

<details>
<summary><strong>The apps Peel leaves to the uninstaller of their maker</strong></summary>

GlobalProtect, Cortex XDR, Cisco Secure Client and AnyConnect, ESET Endpoint Security, ESET Cyber Security, Microsoft
Defender, Netskope Client, FortiClient, Bitdefender Endpoint Security for Mac, Sophos Endpoint, Symantec Endpoint
Protection, Zscaler Client Connector, Datadog Agent, ExpressVPN, Private Internet Access, Cloudflare WARP, ZeroTier,
Tunnelblick, IVPN, the Appgate client, Splashtop Streamer, RealVNC Server, RealVNC Connect installed with its server,
OpenSC, Arq, CrashPlan, Backblaze, Carbon Copy Cloner, TimeMachineEditor, Box Drive, Webex, GPG Suite, Laravel Herd
while its helper is installed, Multipass, Oracle VirtualBox, Karabiner-Elements, iStat Menus, Wacom Center and Wacom
Display Settings, Disk Drill, FUSE-T, Malwarebytes, Kaspersky, the apps of Intego X9 such as VirusBarrier and
NetBarrier, LuLu, BlockBlock, RansomWhere?, Murus while its boot scripts are installed, SoundSource and Loopback while
the audio driver they share is installed, Avast Security, AVG AntiVirus, Bitdefender Antivirus for Mac, Bitdefender
VPN, Trend Micro Antivirus, Tuxera NTFS, NTFS for Mac and extFS for Mac by Paragon Software, Background Music, Adobe
Creative Cloud, Little Snitch from version 6.6, AWS VPN Client, Synology Drive Client, Okta Verify while Desktop MFA
is set up on the Mac, NTFSTool and NTFSTool Pro while their helpers are installed, Chef Workstation, iLok License
Manager, AppVolume, Duo Desktop, TripMode, NordLayer, VyprVPN, ClamXAV, kDrive, Boom 3D while its audio driver is
installed, Sync, AirParrot 3 while its drivers are installed, Luna Display while its driver is installed, Dante
Controller, Egnyte, Acronis True Image, Anka Virtualization, Apogee Control 2, Google Japanese Input, and Webroot
SecureAnywhere.

</details>

#### Agents an organization manages its Macs with

Jamf Pro, Jamf Protect, Munki, Outset, Carbon Black Cloud, Cisco Secure Endpoint, Elastic Agent, CrowdStrike Falcon,
SentinelOne, Qualys Cloud Agent, Rapid7 Insight Agent, TrendAI Security Agent for Mac, and Forcepoint Agent are listed
the same way, and nothing of them can be selected.

- **Its page** says that the IT administrator of the organization removes the agent, and links to the instructions of
  the maker where the maker gives them on one page for every Mac.
- **How Peel knows such an agent.** By the team its checked signature names together with the identifiers of that
  agent, never by an identifier alone.
- **`peel uninstall`** refuses it.
- **Elastic Agent,** which a person can also set up for their own Mac, is left to the command Elastic gives, not to an
  IT administrator, on a Mac no organization enrolled. On an enrolled Mac, or when macOS does not say whether the Mac
  is enrolled, Peel cannot tell who installed it. So its page, its row, and `peel uninstall` say that whoever installed
  it removes it: the IT administrator, or you, with the instructions from Elastic.

#### Apps with a system extension, left to Finder

Only macOS removes a system extension, such as the network extension of a VPN or a virtual camera. Finder asks macOS
to remove it when it moves the app to the Trash. On macOS 27, Delete Extension in System Settings does the same for a
network extension. Moved by Peel, the app would leave the extension installed.

- **No page of Peel moves such an app.** It is listed, and nothing of it can be selected: its own page, Package
  Receipts, and the Homebrew page all leave it to Finder. The copy macOS installed of the extension is never listed
  with the app.
- **Its page** says why, with Show in Finder. On macOS 27, for a network extension, it also says how to delete the
  extension in System Settings if it stays. An app you put back has to ask macOS for its extension again before Finder
  can have it removed, so until then the page says to open the app and use the extension first. `peel uninstall`
  refuses the app with the same reason.
- **How Peel knows.** Peel asks macOS which of the extensions the app carries are installed, and under which category
  (`systemextensionsctl`). It leaves out one macOS is already removing. When macOS does not answer, Peel counts every
  extension the app carries and names only the step in Finder. An app whose folder of system extensions Peel cannot
  look into is left to Finder the same way, since what it carries is not known. The record macOS keeps also names the
  app each extension was installed for. When macOS does not answer, or its record names no app, Peel looks for the
  extension in the apps bundled inside the app.
- **An extension that runs for an app bundled inside the app** stays installed whoever moves the app, Finder included,
  since Finder asks macOS to remove only the extensions in the folder of the app itself. Such an app is listed the
  same way until that extension is turned off in System Settings > General > Login Items & Extensions. Peel then moves
  the app, and macOS keeps the extension, turned off. Privileges, from SAP, carries such an extension, which keeps
  anyone from moving the app at all while it runs.

#### Peel itself

Peel itself is listed on its own page with what it keeps, and nothing of it can be selected there or among other apps.
It is removed only from Settings: by Remove Peel, which takes its helper and login item away first, or, for a copy
Homebrew installed, by the Homebrew command Settings shows in its place.

#### With the questions turned off

Settings > Applications can turn off the question before a move, the question before an open app quits, and the
question Select All asks. Each holds for the page of an app and the page of several apps alone.

- **What is asked whatever you turned off.** Force Quit, and an app that opens itself again once Peel had it quit.
- **What is shown whatever you turned off.** What to know about an app that deletes something of its own once it
  moves, leaves a root certificate trusted, has a command to run first, leaves something in `/etc` or `/opt`, or keeps
  your data inside itself. Peel shows it before the move, in the question or on the page the question points to, and
  nothing moves until you answer.
- **A press counts for its page.** When you leave the page while Peel waits for an app to quit, or while it looks again
  at what the app left, nothing moves. A link, a Shortcut, a notification, or Uninstall with Peel in Finder never
  leaves it for you: the page it asks for waits until you have answered, or the move has begun. A key held down is one
  press, and a second press does nothing while the first still moves.
- **What went is named.** Applications names what went to the Trash, with Undo beside it, until you undo it, another
  removal follows, or some of it has left the Trash when you come back to Peel. It says that Undo cannot bring back the
  privacy permissions, once the move reset them. A row you choose meanwhile shows its page without it.

#### Around the removal

- **The keyboard.** Command-A does what Select All does, and nothing once everything is selected. While you type in a
  text field, it selects the words. The list of apps keeps one chosen row, so no key and no drag takes every app at
  once: several apps go together only while their checkboxes are selected. In that list and on every page, the arrow
  keys choose a row and Space selects or deselects it, as a click on its checkbox does.
- **While Homebrew upgrades an app,** Move to Trash waits on its page until the upgrade has ended, and a question that
  is up closes. Halfway, Homebrew keeps both versions in a folder of its own, which would go with the app.
- **Reset privacy permissions** cannot be undone by History: the app asks again for each permission. An app keeps its
  permissions while another copy of it stays on this Mac, since all copies of an app share one set of permissions.
- **Remove from the Dock** is under [What Peel changes besides moving files](#what-peel-changes-besides-moving-files)
- **What macOS keeps using.** After a removal, Peel says when macOS keeps using what moved. An audio driver stays in
  use until you restart your Mac. The login items of an app are started from the Trash until you empty it.
- **A root certificate stays trusted.** Before an app such as Charles or Proxyman goes, Peel says that the root
  certificate it added stays trusted on this Mac, and how its maker, or Keychain Access, stops trusting it. The
  Homebrew page does the same before a tool such as mkcert, Caddy, or mitmproxy is uninstalled. Peel never changes a
  keychain.
- **What an app keeps inside itself goes with it.** MultiMC and ATLauncher keep the games you set up inside the app
  itself. Ryujinx and Blender do so with everything they keep, once you make a folder named `portable` inside them.
  While such a folder holds something of yours, Peel says before the app goes that your data goes to the Trash too, and
  names the folder to copy first. The Homebrew page says before an uninstall or an upgrade that Homebrew deletes it.
- **What you added to a folder Homebrew installed goes with it.** Some casks install a whole folder in Applications,
  such as openFrameworks, Fiji, and Golly, and Homebrew deletes all of it at an uninstall and at an upgrade. Before
  either, Peel names what was added to that folder or changed in it since it was installed, by the dates macOS keeps.
  When they cannot tell, Peel says that anything you added goes too. `peel uninstall` and the page of the app say the
  same beside the command that has Homebrew delete the folder. A tool Homebrew keeps in its own folder, such as
  Flutter, writes there as it runs, so Peel names nothing of it.
- **Lines that still point to what moved.** After a removal, Peel reads the files your shell runs when it starts
  (`.zshrc` and the others zsh, bash, tcsh, and fish read). It names each line that still points to what moved, such
  as a `PATH` entry or an alias into the app. Once you edit that line, a new shell stops printing an error. Peel
  changes none of these files.
- **Default apps.** Peel never changes which app opens what.
- **An app its maker asks people to uninstall.** The page of Intel Power Gadget says that Intel recommends
  uninstalling it, since it has known security flaws and Intel no longer updates it.

</details>

<details>
<summary><h3>Updates for your apps</h3></summary>

[GUIDE.md](GUIDE.md) says where Peel asks about new versions, in which order, and how to keep it quiet about an app.
The rest is here.

- **When Peel asks.** Peel asks about each app again on a schedule of its own, less often while nothing changes. When
  it opens, it asks about every app it last asked a day ago or more.
- **With the checks turned off,** by Check for app updates in Settings > General, Peel asks nobody, and no update
  shows in Applications, on the page of an app, in Intel Software, on the Homebrew page, or in the menu bar. What Peel
  knew shows again as soon as they are on. The package of Peel on the Homebrew page still says how Peel updates itself,
  and the report of a vulnerability scan still names the version Homebrew offers, with the command that upgrades the
  formula in Terminal.
- **An app Homebrew did not install.** Through the catalog of casks it keeps on this Mac, Homebrew also answers for an
  app whose bundle a cask names, never for an app from the App Store. That catalog answers last, after the feed of the
  app itself. It counts an update only when its version is written with as many numbers as the version of the app and
  they are higher. Two products can give their app one file name, so a cask that names nothing else of its app does not
  answer.
- **An app that updates itself without changing the copy you installed,** as Obsidian and Discord do, is compared at the
  version it runs, and its page says so.
- **What Homebrew says counts for a day** after it last checked for new versions, the time Homebrew itself waits
  before it checks again. Past that, the page of an app only Homebrew can answer for says that Peel cannot check, and
  how to make Homebrew check again.
- **Where Homebrew cannot say at all:** a cask that installs whatever is newest each time, and an app that updates
  itself when Homebrew installed it with a package or beside other apps, or while its settings leave such apps to
  their own updates. Peel cannot check those either, unless the app names a feed.

</details>

<details>
<summary><h3>Orphaned Files</h3></summary>

Orphaned Files selects nothing for you, and `peel orphans --remove` leaves out everything Peel holds back.

#### How a group finds its app

- By the identifier of the app, or by the name of an app Peel saw installed and then saw go. What only a name ties to
  an app is shown and never selected.
- By a folder a code editor or a JetBrains IDE named for its data.
- By the name of the app with or without its spaces and dashes, also at the top of a Library and in the folder of its
  maker, such as `Google/Chrome` in Application Support.
- By the name the identifier of the app gives it, such as `VirtualBuddy` for `codes.rambo.VirtualBuddy`, when that
  identifier stays in what the app left.
- For the copy macOS keeps of a system extension, by the app named in the record macOS keeps.

The checkbox of a group selects what Peel recommends of it, or deselects the group once all of that is selected. Peel
does not recommend what a program has open, runs from, or listens at a socket in. A group Peel is unsure of has a
warning sign before its name, which says why under the pointer, and its checkbox asks first, as Select All does.
Groups are listed from the largest down, those Peel is unsure of last.

Peel is unsure of a group named like an app you have installed, and recommends nothing in it. Some apps keep files under
a name other than their own identifier, such as settings named for the organization that makes the app, the saves of a
game named for its company, or a folder from before the app changed its identifier.

What the Homebrew cask of an installed app names as left by that app is not listed at all, under any identifier. For
this Peel asks the Homebrew on your Mac, also about the apps you installed without it.

#### What Peel holds back

What Peel holds back moves only when you select it yourself in the app:

- a folder in `/Users/Shared`
- a folder with a repository, a wallet, a signing key, a password database, or the state of Terraform inside
- a folder that may hold what exists only on this Mac
- a folder that holds what a developer tool still uses, such as installed packages or model weights
- a folder Peel could not read or measure in time
- a crash report
- the file of a job an app left, and the program that job runs
- what only the name of a gone app ties to it

#### What is listed apart, or cannot be selected

- **Needs an Administrator.** What only an administrator can move, from a place the helper is not allowed to move it
  from, is listed apart, with how to remove it in Finder. Finder keeps nothing in the Trash from a folder your account
  cannot change: it asks, then deletes the item for good, and the page says so. What an uninstall left there is listed
  the same way, since nothing else would tie it to the app once it is gone.
- **A kernel extension** under Needs an Administrator comes with the steps of the `kmutil` manual to follow once you
  have removed it. On a Mac with Apple silicon, it also says how to set the security of the startup disk back to Full
  Security if you lowered it to install one.
- **The copy of a system extension.** The copy macOS installed, in `/Library/SystemExtensions`, is listed and cannot
  be selected, since only macOS removes it. Its note says how: on macOS 27, Delete Extension in System Settings for a
  network extension, and otherwise the move of the app to the Trash in Finder. Or it says that macOS removes the copy
  at the next restart.
- **An app whose maker documents an uninstaller.** Its group names that uninstaller once no other app of that product
  is installed, since the uninstaller also takes what the app kept in the system.
- **A service an app left behind.** That is a launchd job whose program the maker of the app signed, while no app of
  that maker is installed. When an app Peel saw go leaves one, Orphaned Files lists the file of the job and its
  program under that app.
- **Browser helpers.** Orphaned Files also lists the files browsers keep to start a helper program that is gone.

#### What is never listed

Peel does not list what only a guess could tie to an app, so look for these yourself:

- a folder named only for a maker, such as `Google` in Application Support
- a data folder only the documentation of the app names, such as the `TorBrowser-Data` of Tor Browser
- a folder named like a gone app while the name of another installed app contains that name, such as one called Epic
  beside Epic Games Launcher
- a hidden folder in your home named like an app, since one such as `~/.local` is shared by many command-line tools

These are never listed either:

- **A file named for a background job whose program is still there,** such as the settings a remote access host keeps
  beside its job. It belongs to that job.
- **What an installed job runs:** its program, the script it starts through a shell or an interpreter, or a folder
  holding it. Moved alone, it would leave the job with nothing to run. It is listed only beside that job, once the app
  of the job has left.
- **What is named for a plug-in that is still here,** such as the settings of a screen saver, a preference pane, or an
  audio plug-in. An installer can put a plug-in in place with no app, so those settings are its own. A plug-in that
  stayed after its app left is listed, and its settings with it.
- **Where names say little.** In the temporary folder of your account, every program writes files named as it likes.
  At the top of your home folder, you name your own. In both, Orphaned Files lists only what came with an app it saw
  go, as it does for plug-ins, so a file of your own is never listed, whatever its name.
- **The folder macOS keeps beside the temporary folder** (`X`). Orphaned Files looks at one thing only there: the copy
  of itself a browser built on Chromium, such as Chrome, can leave, named for the identifier of the browser. That copy
  is listed once the browser is gone, and nothing else in the folder ever is.
- **A place behind a link.** A place Orphaned Files searches that is a link, or that it reaches only through one, is
  left out. It is listed at the end of the page, under Not Searched, with where its link leads. So is whatever it meets
  on a network disk that does not answer, through a link or because the disk is mounted there.
- **Folders of developer tools.** A folder the Developer page knows as belonging to a tool, such as the cache of
  Carthage, is left to that page, unless Peel saw the app it is named for go. The folder of a tool with no app is left
  to that page too when a gone app only had the same name, such as the cache of `brew` once the Homebrew app is gone.
- **An app on another disk** keeps its files out of the list while that disk is not connected, even with another disk
  of the same name plugged in, once Orphaned Files has looked with the disk connected.

</details>

<details>
<summary><h3>Package Receipts</h3></summary>

- **A folder a package made that now holds what something else put there** is never selected for you, since that may
  be the files of another program or yours. Peel lists in its place the parts of it the package made, while there are at
  most 50 of them. A folder that is a repository is never listed in parts, since its files change without a receipt.
- **An app its updater put back in its place.** Microsoft AutoUpdate installs an update into a copy of the app in a
  cache and then puts the copy back, so the receipt names that cache. Peel looks for the app among the installed ones,
  by its name and by the folders the receipt lists. When it finds none, it says that the receipt does not say where its
  files are, not that they are gone. Peel looks the same way for an app that was moved out of the folder its package
  put it in, by you or by Installer, which updates some apps where it finds them.
- **What another package lists too** is never selected for you, also when it is inside a folder that package lists whole.
  A framework two packages write into, such as Python with two versions from python.org, is not listed whole: each
  package shows its own version.
- **Needs an Administrator** gives the steps in Finder only for what nothing else holds back.
- **What holds on the page of an app holds here too.** An authorization plug-in is never moved, an app with a system
  extension is left to Finder, and the receipt of a product names the uninstaller of its maker once its app is gone.
  [Uninstalling an app](#uninstalling-an-app) says each in full.
- **The parts another package put there** follow the rules of the app they belong to. Examples are the background jobs
  of Munki, and the licensing agent of iLok License Manager. So does the file of such a job in any other package.
- **A product with no app.** When the maker of such a product documents its own way out, the receipt names that way
  and offers none of its items. The 10 products are below.

<details>
<summary><strong>The products with no app, and the way out each receipt names</strong></summary>

- **macFUSE.** Its install script adds a job its receipts leave out. The receipt names the uninstaller its maker
  offers and then, while Homebrew may have installed it, `brew uninstall --cask`, since the steps of Homebrew leave
  the program of that job.
- **Git Credential Manager.** The receipt names `brew uninstall --cask` while Homebrew may have installed it, since
  Homebrew runs the script of the product itself and stops once that script is gone. Otherwise it names the script.
  Each is named only while root alone can change that script. When another account could change it, the receipt names
  the instructions of Microsoft.
- **Vagrant.** The receipt names `brew uninstall --cask` while Homebrew may have installed it, since after the command
  HashiCorp gives Homebrew still lists it. Otherwise it names that command.
- **Finch.** The receipt names `brew uninstall --cask` while Homebrew may have installed it, or else the uninstall
  script Finch puts in `/Applications/Finch`. Amazon and Homebrew both run that script with `sudo`, and it stands in
  `/Applications`, which the programs of any administrator can change without a password. So each is named only while
  root alone can change the script. Otherwise the receipt names the instructions of Amazon.
- **osquery.** The receipt names the commands its page gives, the first of which stop the daemon a person adds by
  hand. Then, while Homebrew may have installed it, it names `brew uninstall --cask`, since Homebrew leaves that
  daemon: its cask stops an older label.
- **OpenZFS on OS X.** The receipt names `brew uninstall --cask` while Homebrew may have installed it. Otherwise it
  names the uninstall script its package puts in `/usr/local/zfs/bin`, which asks for an administrator password itself
  and stops while a pool is imported. Each is named only while root alone can change that folder, since Homebrew gives
  the folder to the account that installs it and runs `zpool` from it with `sudo`
- **Flox.** The receipt names `brew uninstall --cask` while Homebrew may have installed it. Otherwise it names the
  uninstall script its package puts in `/usr/local/share/flox/scripts`. Each is named only while root alone can change
  that script, and is said after the warning of Flox, since both delete Nix and everything in `/nix` for good.
- **Tenable Nessus.** The receipt names the commands its page gives, after a warning that they delete everything in
  `/Library/Nessus` for good, with the scans and policies Nessus keeps there. Then, while Homebrew may have installed
  it, it names `brew uninstall --cask`, since Homebrew leaves what Nessus wrote in that folder.
- **Homebrew itself,** when its installer package put it where the uninstall command of Homebrew looks first on this
  Mac: `/opt/homebrew` with Apple silicon. The receipt names that command, after a warning that it deletes for good
  everything in the `Cellar` and the `Caskroom` there, which hold what Homebrew installed.
- **Enclave.** The receipt names `brew uninstall --cask` while Homebrew may have installed it, which keeps the
  settings and private keys Enclave holds in `/etc/enclave`. Otherwise it names the uninstall script its package puts
  in `/Applications/enclave`, after a warning that it deletes everything in `/etc/enclave` for good. Each is named
  only while root alone can change that script.

</details>

</details>

<details>
<summary><h3>Homebrew</h3></summary>

- **Uninstall stays off,** with the reason beside it, for a cask whose app Peel leaves alone on the page of that app,
  such as one with a system extension, and for a package you excluded. Upgrade stays off for a package you excluded
  too, since an upgrade replaces what is installed.
- **A package in use.** Homebrew deletes a package from under what runs from it too, and leaves the `brew services` job
  of a formula behind. So the question before Uninstall names the command that stops the job and each program that
  runs from the package, except the apps Peel asks to quit first.
- **What you made.** Some casks delete a folder with your work in it, such as the Python environments in the `envs` of
  Miniconda, or the sites of MAMP. The page names that folder first.
- **An uninstall that goes to Terminal** has no question, so what the question says stands beside the command to copy.
- **An Intel Homebrew.** On a Mac with Apple silicon, a Homebrew in `/usr/local` is an Intel one, so Peel runs it
  through Rosetta and the page says so.
- **Not Found on This Mac** lists apart 2 kinds of casks. One is a cask Homebrew still lists though its app is not
  where Homebrew put it anymore, which cannot be upgraded. The other is a cask with no app whose packages macOS has no
  receipt for. It may be gone, or only have had its receipts forgotten. Homebrew still upgrades that one, which writes
  its receipts again, so its update shows like any other.
- **Forget Cask,** or Forget All for every one of them except a cask you excluded, moves the record Homebrew keeps of
  it to the Trash, with the links Homebrew made into it in its command and completion folders. Homebrew then stops
  listing it, and History can put it back.
- **The settings of Homebrew.** Peel runs Homebrew without the settings of your shell, so Homebrew reads its own
  settings from `~/.homebrew/brew.env`. A proxy you want it to use, such as `https_proxy=http://proxy.example:8080`,
  goes in that file.
- **What History cannot undo here** is under [Peel itself deletes nothing of
  yours](#peel-itself-deletes-nothing-of-yours), and how your exclusions reach this page is under [What you can
  exclude](#what-you-can-exclude)

</details>

<details>
<summary><h3>One selection across the pages</h3></summary>

What you select on Orphaned Files, Space, Developer, Build Artifacts, Installers and Backups, Duplicates, and File
Search stays selected while you look at the others. Move to Trash on any of them moves it all at once, as one entry in
History. The bar at the foot of the page says how many pages hold something selected, and lists them.

- **The question** names the first few pages with how much each holds, and how many items the others hold.
- **Each part is moved by its own tool,** with the checks of that tool at that moment. Developer waits for its app, or
  for a coding agent in Terminal, to quit. Space leaves out what an app opened since the scan is writing to, and
  Duplicates refuses a copy that changed.
- **What Peel recommended and no longer does** leaves the selection when its page scans again, such as the
  `node_modules` of a project you worked on since. What you selected against its advice stays selected.
- **What a tool refuses for the item itself,** such as a folder a program still has open, leaves the selection, so the
  next Move to Trash does not carry it again. What waits for the helper or for a permission of Peel stays selected.
- **Only a page you have seen counts,** so nothing moves from a page you never saw. A page counts once you have opened
  it, or once the Select menu in the toolbar of a tool has selected something there. That menu selects on every page
  the tool lists, and opens the first of those pages when none is open. On Orphaned Files, the checkbox of a group
  counts its page too, and the bar shows before you choose a group.

</details>

<details>
<summary><h3>Space</h3></summary>

- **Nothing is selected for you.** Select Recommended takes the items Peel could measure in an area and does not hold
  back.
- **What a program may still be using waits for you to select it.** That is a cache something wrote to in the last 15
  minutes, in `~/Library/Caches`, in the folder macOS gives your account for caches, or in the container of an app. It
  is also such a log in the Library at the top of the disk or in the folder of Homebrew (`/opt/homebrew/var/log`),
  which a running service may hold open. It is also a cache or a log a program has open, runs from, or listens at a
  socket in, and one named for an extension or a service that macOS runs for an app, such as an extension in Finder or
  Safari, which nobody can quit. What an open app is still writing to stays until you quit the app.
- **Why 15 minutes.** Peel knows the caches of an open app only by the names of the app and by 2 folders. One is the
  folder named for its maker, which the apps of that maker share (`Adobe` while an Adobe app is open). The other is
  the folder a Chromium browser keeps its caches in, which its maker names (`BraveSoftware` for Brave, `Google` for
  Google Chrome). A program may still be using a cache under a name of its own, such as an agent that runs in the
  background.
- **What macOS keeps for its own services.** macOS keeps caches and logs for its own services in `~/Library/Caches`
  and `~/Library/Logs`, such as the caches of Spotlight or the logs of Siri, and in the containers of apps from Apple.
  Space lists them, and Select Recommended passes them by. In the Library at the top of the disk, Space never lists
  them.
- **The Library at the top of the disk.** Space also lists the caches and logs apps keep for every account, and the
  crash reports macOS keeps. Those an administrator owns go through the helper.
- **Crash reports and the logs of services.** In your own Logs, only the crash reports are offered, never the folder
  macOS saves them in. The logs of Homebrew services in `/opt/homebrew/var/log` are offered file by file, never the
  folders they sit in. [Peel itself deletes nothing of yours](#peel-itself-deletes-nothing-of-yours) says why, under
  Folders a service needs.
- **Mail Downloads.** A copy Mail keeps of an attachment you opened is never selected for you, since you may have
  changed it.
- **What an app or a tool manages itself is measured and left to it,** such as the simulators of Xcode, the disk of
  Docker, the toolchains of Rust, the NDK versions of Android, the versions of Node.js that nvm installed and of Python
  that pyenv or uv installed, and the conversations of Claude Code, which Claude Code deletes itself after the days its
  settings name. The same goes for the virtual machines and Windows bottles of OrbStack, UTM, Parallels Desktop, VMware
  Fusion, VirtualBox, VirtualBuddy, CrossOver, Whisky, Wine, Tart, Lume, Anka, Rancher Desktop, the container tool
  from Apple, and Genymotion. When a command frees the space, Space gives it for you to copy into Terminal. Peel never
  runs it, since it deletes for good. Once Xcode is gone, the Simulators area says to install it again before using its
  settings. Once the app that makes such machines or bottles is gone, their area says to move what you no longer need
  to the Trash in Finder, and gives no command of that app.
- **What the formulae keep** in the `var` folder of Homebrew (`/opt/homebrew/var`, or `/usr/local/var` on an
  Intel-based Mac), such as the data of a database, is listed folder by folder and only shown, since `brew uninstall`
  leaves it. A folder no installed formula names in its own file says so. What a formula keeps in the `etc` folder of
  Homebrew or in `/etc` stays where it is.
- **TeX Live and the .NET SDK.** The years of TeX Live in `/usr/local/texlive` and the versions of the .NET SDK are
  listed and only shown. Those other than the year in use, or with a newer version beside them, say so.
- **The sound library GarageBand, Logic Pro, and MainStage share,** in the folders macOS names in its own storage
  settings, is listed too. Nothing in it is selected for you, and nothing moves while one of those apps is open. Each
  app downloads what it needs again when you ask. Uninstalling one of them leaves the library unselected too, since
  the others use it.
- **A folder with too many items.** In an area, a folder that holds more than 20,000 items is listed as one row and
  left alone, since that is too many to read quickly. Nothing inside it is listed. Installers and Backups and Build
  Artifacts name such a folder on their pages.
- **What is on a network disk that does not answer,** through a link or because the disk is mounted there, is left
  alone too, and its row says so.
- **An area behind a link.** An area whose folder is a link, or one Peel reaches only through a link, is left out,
  since Peel does not follow the link. It is listed at the end of the page, under Not Searched, with where its link
  leads, also when the disk there is not connected or does not answer.
- **2 disks.** When your home folder is on another disk than macOS, the head of the page shows each disk, the
  startup disk first, with the snapshots kept on it.
- **Parts of macOS.** A part of macOS is never asked to quit to empty a cache, since macOS starts it again.
- **Folders Developer knows.** Where Developer knows part of a folder, Space says how much of it moves here and opens
  Developer for the rest.
- **What else Space explains.** The local Time Machine snapshots macOS keeps on the disk, which Peel explains and
  never deletes. How much the AI models and datasets Developer lists take. On macOS 27, how much Apple Intelligence
  may keep on this Mac, by the figure Apple gives.

</details>

<details>
<summary><h3>Developer</h3></summary>

- **Nothing is selected for you.** Select Recommended passes by what you may want again, and the row says why:
  - the archives Xcode keeps of the apps you built and the symbols it copied from your devices, both needed to read
    crash reports
  - model weights
  - the packages a tool keeps installed outside your projects, virtual environments, and the stores your projects load
    packages from, such as those of pnpm and Dart
  - the older versions a tool keeps beside the one you run
  - the installers and boxes a tool keeps for you to install again, such as Vagrant boxes, Asset Store packages, and
    the export templates of Godot
  - the saved state of an editor for a project that no longer exists
- **What else Select Recommended passes by:**
  - the build data of an Xcode project opened in the last week, or whose last opening Xcode did not record
  - a folder in DerivedData that is neither a cache Xcode names nor one Xcode made for a workspace
  - a copy of the CocoaPods specs that did not come from CocoaPods
  - the cache of pre-commit while it holds a copy of changes you had not staged, which pre-commit sets aside at each
    run and never removes
- **What the page lists at all.** Only what one tool owns outright. Never a toolchain or the version of a tool you
  run, a file that holds an account or a token, what a browser or an app keeps for you, or a profile a browser still
  has open. Never a folder that keeps your own work beside a cache, such as the unsaved files of an editor or a chat
  history: only the cache inside it.
- **What a program may still be using.** The folders a Spring Boot server makes in the temporary folder each time it
  starts wait for you to select them while something wrote to them in the last 15 minutes, as a cache does on Space.
  The newest of those folders waits while something still listens on its port, however long ago it was written. The
  completions of Oh My Zsh wait while a zsh is open, since zsh loads them from there as it needs them.
- **Models.** The models of LM Studio and Jan are listed one to a row. Under a store of models, while the program of
  Ollama, Hugging Face, or Docker is on the Mac, the page gives the commands of that tool to list the models and
  remove one. Peel never runs them.
- **Browsers and apps.** Developer also lists:
  - the graphics caches of Chrome, Chromium, Brave, Opera, Edge, Helium, Vivaldi, Yandex Browser, and BrowserOS
  - the last update the updater from Google downloaded for each of its apps
  - the web caches of apps built on Electron, such as Slack or Discord
  - the browser profiles a Playwright run left in the temporary folder when it ended early
  - the 2 caches the documentation of Steam says to delete while Steam is closed
- **Bazel.** Its build data is found from Bazel 9 on. Earlier versions keep it in `/private/var/tmp`, where Peel does
  not look.
- **uv.** Its cache holds environments and is cleaned only with the commands of uv itself, which its page gives while
  uv is on the Mac.
- **pnpm** keeps its store in a folder for each format, such as `v3` or `v10`, and each is a row of its own.
- **A cache behind a link.** A cache you moved to another disk and left as a link is named on the page of its tool,
  and Peel does not follow the link. The same goes for a cache Peel reaches only through a link on its way, such as a
  `~/.cache` that leads to another folder.
- **What your account cannot move.** A cache that `sudo` left to another account, or one locked in Finder, itself or
  the folder it is in, is left alone, and its row says why. So is a cache a setting moved into a folder that syncs to
  your other devices.
- **A folder on a disk that does not answer.** A setting of a tool can move a folder to a network disk, such as the
  models of LM Studio. When that disk does not answer in a few seconds, the row says so, with its size as Unknown, and
  cannot be selected. The rest of the page is listed as always.

</details>

<details>
<summary><h3>Build Artifacts</h3></summary>

Build Artifacts finds what builds left in the folders you choose, like `node_modules`, `DerivedData`, `target`,
`.nuxt`, `__pycache__`, and the `Library` of Unity. Peel lists each one only when a file of the tool that makes it is
there to prove it. Any folder its tool tagged as a cache (`CACHEDIR.TAG`) is listed too.

#### What Select Recommended takes

- **Nothing is selected for you.** Select Recommended passes by a project changed in the last 7 days, or whose last
  change Peel could not tell, and what may not come back by itself, such as installed packages. The row says why.
- **What counts as a change** is a file of the project written since, or a change in its Git repository. What a build
  or Peel took out of the project does not count, and neither does the `.DS_Store` Finder writes in a folder it has
  shown.
- **What a build makes again.** Build Artifacts recommends what a build or a package manager makes again from the
  files of the project, such as `DerivedData`, `.build`, and `.next`, once Peel can tell that nothing in the project
  has changed for a week. That includes `node_modules` and `Pods`, which `npm install` and `pod install` put back from
  the `package.json` and the `Podfile` of the project, unless Git tracks files in them.
- **A folder Git tracks** is part of the project, so it is listed and never selected. CocoaPods, for example, suggests
  keeping `Pods` in the repository. The same goes for a folder in a repository whose list of tracked files Peel cannot
  read, or cannot read in time. Peel reads that list from the index of Git, as Git documents it, and never runs Git in
  a project.
- **A project a launch agent or daemon runs.** Nothing is selected in a project a launch agent or daemon runs from or
  in, whether or not it is running, since it may need what a build made there. That is a project that holds the
  program of the job, its working folder, or a path in an argument or in its environment, including the command given
  to a shell the job starts. In such a path, `~` and `$HOME` stand for the home of an agent, and a relative path is
  read from the working folder. While the agents and daemons cannot be read in time, nothing is selected at all.
- **`node_modules` without a lockfile** is not selected. The lockfile (`package-lock.json`, `npm-shrinkwrap.json`,
  `yarn.lock`, `pnpm-lock.yaml`, `bun.lock`, `bun.lockb`, or `deno.lock`) has to stand beside the `package.json` of
  the project, or in a folder above it, up to the folder you chose, that declares a workspace (`workspaces` in its
  `package.json`, a `pnpm-workspace.yaml`, or `workspace` in its `deno.json`). A package manager takes a lockfile from
  above only for a workspace, and installing again would bring other versions.

#### What is listed and never selected

- **Folders of installed packages,** since people often install packages into them by hand. Peel does not walk into an
  environment either.
  - a Python environment: `.venv`, `venv`, `env`, the `__pypackages__` of PDM, the `.tox` of tox, the `.nox` of Nox,
    and any folder that holds the `pyvenv.cfg` every environment has, wherever it is
  - a conda environment made in a folder, known by its `conda-meta/history`
  - the `vendor` of Composer, the `deps` of Mix, the `lib` of Shards, and the `elm-stuff` of Elm
- **Folders that keep a setup:**
  - the `.terraform` of Terraform, which keeps the workspace you chose
  - the `.serverless` of Serverless Components while it holds the state of a deployment, which the next deployment
    reads to find what it made
  - the `.gradle` of a project that holds `config.properties`, where Android Studio keeps the JDK it chose for the
    Gradle of the project
  - the `.xwin-cache` of xwin, the Windows SDK a Rust project builds against, which only `xwin splat` with your own
    options puts back
  - a Meson build folder, whatever its name and wherever Peel finds it, which also keeps the options its build was set
    up with. The `--wipe` of Meson carries them over, and nothing else in the project holds them.
  - the `.bloop` of Bloop, which keeps the workspace settings written there
- **A folder whose name says nothing on its own,** such as `target` or `build`
- **A folder your account cannot move,** such as the `node_modules` of a project built with `sudo`, or one locked in
  Finder, itself or its project. It cannot be chosen by hand either, and its row says why.

#### Folders offered only in part

- **Pixi.** The `.pixi/envs` of Pixi can be suggested: Pixi makes it again from `pixi.lock` and never lets it be
  edited by hand.
- **Godot.** Of the `.godot` of a Godot project, only the caches Godot makes again are offered, `imported` and
  `shader_cache`. The folder also holds the export passwords and keys (`export_credentials.cfg`), which exist nowhere
  else.
- **Turborepo.** Of its `.turbo`, only its `cache` is offered: `turbo link` writes there which remote cache the
  repository uses.
- **Nx.** Its `.nx` is offered only when it holds nothing but the cache and the database beside it, which `nx reset`
  removes together, since a team can keep its release plans there.

#### Where it searches

- **Folders to search.** Until you choose a folder, Peel offers `~/Developer`, `~/Projects`, `~/Code`, `~/src`,
  `~/dev`, `~/workspace`, `~/repos`, `~/.codex/worktrees`, `~/.t3/worktrees`, or `~/.t3/projects`, when you have one.
  It adds a folder only when you say so.
- **A folder found with no tool file beside it,** as Python leaves `__pycache__` in every package, belongs to the
  project above it: the nearest folder holding a repository or a project file, such as `pyproject.toml`
- **A chosen folder Peel cannot search,** such as one on a disk that is not connected, is named at the top of the page
  with the reason. It is never taken for one with nothing built in it.
- **Folders Peel never searches:** a hidden folder, a Library, or a folder a tool fills, such as `node_modules`. Apps
  and tools keep there what they install, as an editor keeps the `package.json` of each extension beside the
  `node_modules` it runs with. A folder chosen to search that is one of those, or sits inside one, is refused with the
  reason.
- **4 hidden folders hold checkouts of your projects, so Peel searches them:** `~/.codex/worktrees`, where the Codex
  app makes its worktrees, `~/.t3/worktrees` and `~/.t3/projects`, where T3 Code makes its worktrees and new projects,
  and the `.claude/worktrees` of a repository, where Claude Code makes its own. Inside them the same rules hold, and
  nothing else of those hidden folders is read.

</details>

<details>
<summary><h3>Installers and Backups</h3></summary>

- **Where it looks.** In Downloads, Desktop, Documents, Public, and Shared, and in the folders directly inside them,
  where installers are usually left.
- **Nothing is selected for you.** A disk image can also be one you made to keep files in, so look before you select
  it.
- **What Select Recommended takes,** which is only what you can download again:
  - a downloaded installer of an installed app
  - an installer that says where it was downloaded from
  - a macOS installer
  - device firmware
  - a download a browser never finished, once it has not changed for a day
  - an update the app has already installed, or one older than the app you have
  - an update Peel cannot compare with the app, once the app is closed
- **What Select Recommended passes by,** with the reason on the row:
  - an installer package an app keeps in Application Support, which the app may still need
  - an update the app has not installed yet, which it would download again, or may install when it quits
  - a `.part` file no browser left, which a torrent client or another program that resumes downloads may still
    finish
  - an encrypted disk image
  - a disk image, package, or archive that is not the installer of an installed app and does not say where it was
    downloaded from, in Downloads too, which may be your only copy
  - one that came by AirDrop, Mail, or Messages, or that an app on this Mac wrote, whatever its name: "Keynote 2019.dmg"
    may hold the slides of a year, and nothing says where to get it again
  - one that arrived or changed in the last hour, which you may be installing from
- **What else the page lists.** Archives that hold an app or an installer. The packages and the disk and system images
  an app keeps in Application Support. The images Parallels Desktop and VMware Fusion keep for making virtual
  machines. The restore images no VirtualBuddy machine was installed from, marked as unused. macOS installers, in
  those 5 places and in the folders Peel reads apps from. Device firmware, that of Apple Configurator included.
- **Your iPhone and iPad backups** are listed with their size once Peel has Full Disk Access, and never moved. You
  delete one in System Settings. Their page opens it, and Open Storage Settings in the File menu opens it too.
- **Each row shows a day:** when the item came, when a download never finished or an update last changed, or for a
  backup, when it was made.
- **Links.** When one of those 5 places is a link, Peel reads where the link leads. A folder of updates, firmware,
  or what an app keeps that Peel reaches through a link is left out and named on the page. On macOS 27 it is at the
  end of the page, under Not Searched, with where its link leads.
- **Time Machine.** Its backups are not here, and Space explains the snapshots macOS keeps on the disk.

</details>

<details>
<summary><h3>Duplicates</h3></summary>

- **One copy of every group always stays,** which is why Duplicates has no Select All.
- **Right before the copies move,** Peel reads again each copy that goes and one that stays. When that one no longer
  holds the same bytes, Peel reads the next that stays. A copy goes only while one that stays holds the same bytes, and
  a file that changed since the scan is refused. So moving the copies takes about as long as reading them. Nothing has
  moved until all of it is read, so Stop, Quit, and Control-C in `peel duplicates` end the reading and leave every copy.
- **When the copy that stays is on a network disk that does not answer,** Peel reads another that stays. When no other
  can be read, the copy you chose stays too, and Peel says why.
- **What Duplicates remembers between scans** counts only on APFS, where every write leaves a time nothing can set
  back. It never counts for a file a program of yours maps for writing, whose writes move no time until the program
  syncs them.
- **Files under 100 KB,** and folders holding less, are left out unless you choose a smaller size, in the app and in
  `peel duplicates` alike.
- **Which copy Peel suggests keeping.** One on the disk your home folder is on. Then one outside `/Users/Shared`, then
  one outside Downloads. Then one whose name does not end like the name of a copy, such as `photo copy.jpg` or
  `photo (1).jpg`. Then the one that frees the least when it moves, such as a copy macOS keeps compressed, so moving
  the others frees the most. Then the oldest.
- **A copy in `/Users/Shared`** is not selected for you, since every account may use it.

#### A copy marked Stays

A copy marked Stays is never moved, and its note says why.

- **Tags, comments, and resource forks.** A copy with Finder tags, a Finder comment, or a resource fork the others
  lack is never selected or moved, since moving it would lose them. It keeps the bytes for the others, which can all
  go. A group where each copy has something the others lack is not listed, and folders that differ in them, inside or
  on the folder itself, are not listed together.
- **Folders of developer tools.** A copy in a folder a developer tool keeps, such as a model in the store of Ollama,
  LM Studio, or Hugging Face, is marked Stays with the name of the tool, since the tool looks for it there by name. No
  folder that is such a folder, holds one, or sits in one is offered.
- **Folders of apps that find files by their place.** The same holds in a vault of Obsidian, a graph of Logseq, a
  library of calibre, the data folder of Zotero, a project of Ableton Live, the folder of a VirtualBox machine, a
  prefix of Wine, and the `steamapps` folder of Steam. Without its copy there, a note would show no image, a library no
  book, and a machine or a game would not start. Peel knows such a folder by what the app keeps at its top, such as
  `.obsidian`, and that of Steam by its name.
- **Keep its copies.** A copy in a folder you keep, chosen in Scan Settings or with `peel duplicates --keep <folder>`,
  stays the same way, and the others of its group can all go. No folder that is that folder, holds it, or sits in it
  is ever moved. The list on screen follows a change of these folders, and Move to Trash waits for it.
- **A copy nothing can move.** One locked in Finder, itself or the folder it is in, or one in a folder your account
  may not change, is never selected, and what it holds is not counted in what would be freed. When it is the copy Peel
  suggests keeping, the others of its group can still go. The same holds for a whole folder.
- **A copy on a network disk,** where macOS keeps no Trash, is listed and never selected or moved. Beside a copy on
  this Mac it is marked Stays, and you may still select the copy on this Mac yourself. A group whose every copy is
  there is listed under On a Network Disk.
- **A copy that syncs to your other devices** is listed and never selected or moved, since the Trash would take it
  from your other devices too. That covers a copy in iCloud Drive, in what Desktop and Documents hold when they are in
  iCloud, or in a folder a sync app keeps in step. Beside a copy on this Mac it is marked Stays, and a group whose
  every copy syncs is listed under Synced to Other Devices.
- **Sync apps.** When a sync app such as Syncthing keeps the folder in step, the note of the copy names the app and
  the entry it keeps at the root of that folder, such as `~/.stfolder`. An entry whose app is not on this Mac, such as
  one left after the app was removed or copied over with a folder, keeps no copy from moving.

#### What is never offered or compared

- **Groups in which every copy stays** are left out of the list, except those that sync and those on a network disk.
  The page and `peel duplicates` say how many there are and why their copies stay, and never that there are no
  duplicates.
- **Never offered.** Nothing inside a repository, a project, `node_modules`, a photo or music library, an app, or
  another package. No hidden file or folder, such as the settings of a tool in `~/.config`
- **Counted only toward the folder around it.** An app, another package, or anything hidden. That includes a document
  its app keeps as a package, such as a Logic Pro or Scrivener project, even once the app is gone.
- **Never compared.** A folder holding a repository, a project, `node_modules`, or a library, and every folder above
  it. A folder kept only in the cloud is never looked into.
- **A chosen folder Peel does not scan,** such as a repository, is named with why, in Scan Settings and with the
  result.
- **Another disk mounted inside a chosen folder** is no part of it. Choose the disk itself to compare what it holds.

</details>

<details>
<summary><h3>iCloud Drive</h3></summary>

iCloud Drive lists files already safe in iCloud that are also downloaded to this Mac, as Finder shows them. Remove
Downloads, as in Finder, takes away only the copy on this Mac. Each file stays in iCloud and downloads again when you
open it, which takes an internet connection.

- **What it lists:** what is in iCloud Drive, your Desktop and Documents when iCloud Drive keeps them, and the
  documents of each app, never the data an app keeps for its own use.
- **Listed and not selected.** The documents of an app, since Finder may not show them and the app may expect them on
  this Mac. A file with Keep Downloaded turned on in Finder, since iCloud would download it again at once. A password
  database, or the keys of a wallet, since it would open again only with an internet connection.
- **Not listed.** A file that would free less than 1 MB. A download that would free nothing, whose space on disk is
  shared with the copy iCloud keeps on this Mac once it has uploaded the file, or with another copy. The page says how
  many of those there are.
- **How the list is laid out.** Downloads are listed in the folders Finder shows them in, named as Finder names them,
  the biggest first. The checkbox of a folder selects every file in it that Peel recommends. Where Peel recommends
  none, it asks first, as Select All does.

</details>

<details>
<summary><h3>File Search</h3></summary>

- **It finds files through Spotlight.** So a folder in System Settings > Spotlight > Search Privacy is not searched.
  The page names any disk Spotlight is not indexing, or whose index it stopped updating, as on a full disk, where
  files added or changed since may be missing. Without Full Disk Access, macOS may keep files in folders such as
  Documents out of a search, and the page says so.
- **What is never recommended.** A file in a Library folder, which is the working data of an app, is listed last and
  never recommended. The same goes for these, and the note of each says why:
  - a wallet file, a password database, the state of Terraform, and what else an app keeps that may exist only on this
    Mac
  - a virtual machine, and the disk of one, such as a `.vdi` or a `.vmdk`, wherever it is
  - a file inside a document its app keeps as a folder, such as a Scrivener or Logic Pro project, even once the app is
    gone
  - a file in the folder of an app that finds its files by their place, such as a vault of Obsidian or a game of Steam,
    on any disk
  - the media of the Music and TV apps, and what is in an Applications folder
  - a file a program has open, a disk image that is open, and a download that changed in the last day
  - an encrypted disk image, which holds what you put in it
  - a file in a repository, which may be part of the work of a project, and a file in Shared, which belongs to every
    account
- **A file that needs an administrator** stays where it is.
- **What is never listed:** what syncs to your other devices, what you excluded, what sits where Peel never moves
  anything, and what macOS did not let Peel look at. The page says how many files Spotlight found that it does not
  list, and why. A document Finder shows as one file but keeps as a folder, such as a GarageBand project or a sparse
  bundle disk image, is never listed either.
- **The size of a file is what moving it frees,** and the list goes by it. A file that frees less than its length,
  such as a copy that shares its storage, says so.
- **A file you selected that a newer search no longer lists** stays selected, also once the search field is empty. The
  page says how many, with Keep Selected and Deselect.

</details>

<details>
<summary><h3>Background Items</h3></summary>

- **What a row tells you.** A row tells you when its program is gone, when what that program starts is gone, such as
  the app `open` opens or the script a shell runs, or when its command looks unusual. It also tells you when an app
  gave the job to launchd itself, such as the installer of an update.
- **An app in the Trash.** An item whose app is in the Trash says that macOS starts it from there each time you log
  in, or each time the Mac starts up for a daemon, until you empty the Trash.
- **An app with its own uninstaller.** A job of an app its maker removes with its own uninstaller, such as a security
  agent or a VPN, says so, as Applications does, and Disable and Move to Trash ask first.
- **An app that has left.** A job whose program was signed by the maker of an app Peel saw go says that app has left.
  It opens Orphaned Files, where the job is listed with what else the app left.
- **The uninstaller of a maker.** A job of an app that is gone names the uninstaller its maker documents. A job a
  product keeps outside its app, such as the CrashPlan service, does the same once no app of that product is
  installed. Its Move to Trash says first that this uninstaller also takes what the app kept in the system.
- **From the same maker.** A job tied to an app only because one maker signed both says From the same maker as that
  app.
- **An agent of an organization.** A job of an agent that an organization uses to manage its Macs offers no control
  and no Move to Trash, since its IT administrator removes it. On a Mac no organization enrolled, the Elastic Agent
  job names the command Elastic gives instead. On any other Mac it says that whoever installed the agent removes it.
- **Another session.** An agent whose file limits it to the login window, or to any other session than yours, offers no
  Load and no Disable, since macOS never loads it in yours. One you disabled before can still be enabled.
- **Turned off in System Settings.** A job turned off in System Settings > General > Login Items & Extensions, or
  waiting for approval there, is only ever stopped here, never started, not even when its file comes back from
  History.
- **Edit…** beside the file of an agent in your own `~/Library/LaunchAgents` opens the file as text. Save moves the
  file as it was to the Trash, writes yours in its place, and loads the job again, as your file says, if it was
  loaded. Putting the old file back from History moves your edit to the Trash first.

</details>

<details>
<summary><h2>Crypto wallets</h2></summary>

The keys of a wallet can be the only way to what they hold. Peel keeps them in 4 ways.

- **Where wallets keep their keys is never removed.** The 121 places in the table under [What Peel will never
  remove](#what-peel-will-never-remove) are each read from the documentation or the source of the wallet. The app, the
  `peel` command, and the helper refuse them outright, and refuse any folder that holds one. When the folder of a
  wallet was moved to another disk and linked back, as is common once a blockchain outgrows the startup disk, its keys
  are refused there as well. What comes back on its own beside a key, such as a downloaded blockchain, can still go.
- **A browser profile with a wallet stays.** A wallet extension such as MetaMask or Phantom keeps its vault in the
  profile of the browser, beside `Local Storage`, which every extension shares. So a profile stays when it holds one
  of the wallet extensions Peel knows (those of more than 80 wallets, for Chrome, Brave, Edge, Arc, Opera, Vivaldi,
  and Firefox) or the wallet built into Brave. A folder that holds such a profile 1 or 2 levels down stays as well,
  since that is where a browser keeps its profiles (`Google/Chrome/Default`). Uninstalling a browser never takes its
  wallet. A profile whose extension storage macOS will not let Peel list stays too, since Peel cannot know that it
  holds no wallet. The rest of what a browser keeps, such as its caches, can still go.
- **A wallet found anywhere else is never selected for you.** When an uninstall, Orphaned Files, Space, Developer,
  Build Artifacts, Installers and Backups, or Package Receipts measures a folder, it also looks inside for the names
  wallets and key tools give their files: anything called `wallet.dat`, `wallets`, `keystore`, `seed.dat`,
  `hsm_secret`, or `channel.backup`, anything ending in `.wallet`, a file ending in `.keys`, and the others
  `FileSize.isWallet` lists. A folder with one inside is shown with that reason and never selected for you.
  `peel uninstall`, `peel orphans --remove`, `peel space --remove`, `peel caches --remove`, and
  `peel projects --remove` do not select it either. You can still select it yourself, by clicking it or with Select
  All, because a name can mislead: a Java project keeps a `keystore` too.
- **A folder Peel could not finish reading is treated the same way,** whether Peel ran out of time or macOS kept a
  folder inside it closed. The data folder of a coin, with its blockchain, is the one most likely to be too big to
  read in time, and its wallet may be inside.

### The limits of this protection

- Peel looks for a browser profile at most 2 levels inside a folder, as it does for a photo library. A profile kept
  deeper in a folder you move yourself is not seen.
- A wallet kept where no list here names it, with none of the file names above, cannot be recognized at all.
- Wallet extensions for Safari were not studied. The folders of Safari are refused whole, but what such an extension
  keeps outside them is not known.
- Whatever Peel protects, the recovery phrase, written down away from the Mac, is the one copy nothing on the Mac can
  take.

</details>

<details>
<summary><h2>What you can exclude</h2></summary>

Anything you add to Exclusions is passed to every scanner. A file or folder you exclude never appears in the first
place: it is not "shown but skipped".

- **Spelling.** The same case and symlink folding applies, so an exclusion cannot be sidestepped by spelling the path
  differently.
- **A disk that stops answering,** as a network disk can, holds up neither Peel nor the rest of the list. Peel waits for
  it for a few seconds and goes by the names on the list, so what you excluded there stays where it is. When you
  excluded a link to that disk, the place the link names is left alone too. Where a link on the disk itself leads is
  known as soon as the disk answers, even while a removal runs.
- **Read again before each item.** The `peel` command reads your exclusions again once you answer its question. Every
  move and every Put Back, in the app and in `peel`, looks at the saved list again before each item. So what you
  exclude while `peel` waits, while a removal runs, or after a page read the list stays where it is.

### An exclusion holds in both directions

- **A folder with something excluded inside it** is never moved either, because the excluded file would go with it. A
  leftover of an app like that is shown with the reason and cannot be selected, and the other tools leave it out.
- **An excluded app** still appears in Applications, so you can see it. It gets no removal plan and no reset, in the
  app and in `peel`. Nothing moves it to the Trash or puts it back, from any page and whatever its bundle is called.
  The same holds for a folder that holds it 1 or 2 levels down.
- **Its jobs** stay listed in Background Items, which says what runs, marked as excluded. Peel does not start, stop,
  disable, or remove them.
- **A folder named with its identifier,** such as its caches or its container, is left out of every page and never
  moved. The same holds for a folder holding such a folder 1 or 2 levels down, and for a folder with a folder inside
  that macOS will not let Peel list, since such a folder may be in there. That holds even for what only the helper
  could move, as the helper knows nothing of your exclusions.
- **Its installer receipt** stays too, on its page and on Package Receipts.
- **Its other files,** such as plug-ins or a folder named after the app, are excluded only by their own paths. To keep
  them, exclude them too.

### Exclusions and Homebrew

Exclusions reach the Homebrew page too, since Homebrew deletes for good.

- Peel never runs `brew uninstall` or `brew upgrade` for a package when you excluded its app, its own folder, anything
  else it placed, or anything its `uninstall` stanza names. `brew upgrade` counts because it replaces what is
  installed and deletes the old app of a cask.
- Peel does not run them either for a package with a folder Peel cannot look into for an app you excluded, or for any
  package while your list is not read or cannot be read.
- The cleanup of Homebrew keeps every formula whose folder you excluded.
- While Peel cannot read the Cellar of Homebrew, or cannot look into the folder of a formula in it for an app you
  excluded, nothing that deletes formulae runs at all.
- The Cellar and the prefix are the ones Homebrew names (`brew --cellar`, `brew --prefix`), never worked out from
  where `brew` sits.

### When the saved list cannot be read

If the saved list is there and cannot be read, Peel does not treat it as empty. It moves nothing until it can read the
list, or until you start the list over in Settings, which keeps the old file beside the new one. `peel` refuses
meanwhile.

</details>

<details>
<summary><h2>Resetting an app</h2></summary>

A reset clears the settings of an app and never the app itself.

- **Only what certainly belongs to the app.** A reset lists only files that certainly belong to that app. The app has
  to be quit, both when the reset starts and when saved settings are put back.
- **A copy first.** Before anything moves, Peel saves the settings of the app. If that copy fails, nothing moves.
- **The saved copies.** Settings lists the saved copies. Each can be put back or moved to the Trash, since one can
  hold a license key, and they stay until you move them there. Putting one back asks first, and saves the settings the
  app has now as a copy of their own before it replaces them.
- **What a saved copy may put back.** A copy is a folder any program of your account can add a file to. So putting one
  back takes only what a reset of that app saves: its own settings, those of what it carries inside it, and those of
  its app groups. It never takes one of the settings of Apple, unless that one belongs to the app itself, and never
  the settings of an app you excluded. Any other settings file in the folder stays there.
- **What the app keeps for you** (its Application Support folder, group containers, and application scripts) goes only
  when you select it, and is never offered for Mail, Messages, Notes, or Photos.
- **Inside the container of a sandboxed app,** a reset touches only the preferences, saved state, caches, logs, and
  web data of the app, never `Documents`, `Application Support`, or `Autosave Information`
- **Web data,** which signs you out of websites, is offered but never selected for you.
- **Never offered, even among those:** a folder that holds the keys of a wallet, the passwords saved in a browser, a
  repository, backups, or a virtual machine, and a folder Peel could not measure or read. BlueWallet keeps its wallet
  in the caches of its container.
- **Where an app may keep what exists only on this Mac anywhere in its container,** as BBEdit does, nothing in the
  container is offered. The sheet lists the container with the reason, and it cannot be selected.
- **Nothing that needs an administrator** is offered either.

</details>

<details>
<summary><h2>Terminal settings</h2></summary>

The Terminal page changes the preferences of Terminal itself and nothing else there. It adds the themes of Peel as
profiles of their own, named "Peel" and the name of the theme, and chooses the profile Terminal opens with. It also
sets Option as Meta and the bell in the Peel theme in use, and can keep Terminal from reopening its windows.

- **A theme never touches what it did not write.** Choosing a theme never changes or removes a profile it did not
  write, or one you changed since.
- **Option as Meta and the bell are the one exception,** since you ask for them. Like the settings of Terminal itself,
  they change the Peel theme Terminal opens with, whoever wrote it and whatever you changed in it.
- **Put Back** gives Terminal the profiles it used before. It takes away only the profiles Peel added, and only while
  they are still as Peel wrote them.
- **Not while Terminal is open.** Peel writes none of this while Terminal is open, since Terminal would not see the
  change and would write its own settings over it. The one exception is the switch that keeps Terminal from reopening
  its windows. Terminal reads that one, `NSQuitAlwaysKeepsWindows`, only when it quits, so Peel sets it at once and it
  takes effect the next time Terminal quits.

### The shell

- **The "Last login" line.** Leaving it out makes an empty `~/.hushlogin`, the file `login` looks for. Turning that
  off again moves the file to the Trash, recorded in History.
- **Your shell files.** Peel never edits the files of your shell. To stop the shell from saving its sessions, it shows
  the line to add yourself.
- **Reading, never changing.** Only when you press Ask zsh, Peel runs zsh with your startup files, as a new window
  does, to learn whether zsh reads the settings and, with the prompt of Peel on, which prompt it shows. Until then Peel
  reads those files as text. It changes nothing in them.

### The Shell, SSH, Git, and Tools tabs

- **The Shell and SSH tabs** write only 2 files that belong to Peel, in its folder. zsh and ssh read them only
  through the line you add to `~/.zshrc` and the 2 lines you add at the end of `~/.ssh/config`, and Peel never edits
  those files. Turn All Off empties the files of Peel, and a line left in yours then does nothing.
- **The Git tab** changes the settings of Git only with `git config --global`, the command Git itself provides, after
  noting what each key held. Turning a setting off puts that back, and a value you changed since is left as it is. A
  setting you made yourself goes back to the default of Git when you turn it off, and Turn All Off does that to every
  one, as its question says.
- **The Tools tab** installs nothing: it shows the commands to copy.

</details>

<details>
<summary><h2>The helper that runs as root</h2></summary>

Peel installs a helper for the few things that need administrator rights:

- moving items in the folders it serves to the Trash, and putting them back
- starting, stopping, enabling, or disabling the launch daemon of another vendor
- when Peel is removed, moving its own ledger to the Trash
- when your home folder is on another disk, making your Trash on the startup disk
- reading which team signed the program the launch daemon of another vendor runs, when your account cannot open that
  program. Background Items uses this to tell the agent of an organization by its signature. The helper reads it for
  an administrator only, since it asks for no approval, and another account sees such a daemon as before.

It is deliberately small: no shell, no arbitrary paths, and it fails closed.

### Who the helper answers

- **An administrator.** The helper answers an administrator. It answers another account only with the approval of an
  administrator for that action, which macOS asks for in its own window, once per action.
- **Only Peel.** It answers only a copy of Peel that:
  - is signed by the same team with its Developer ID
  - is built so that it cannot be debugged
  - is no older a build than the helper itself
  - speaks the same version as the helper
- **Checked with each request.** All of it is checked again with each request, so an account that stops being an
  administrator is refused from then on, and a message from any other program closes the connection.
- **Only while Peel waits for it.** The helper begins nothing more than 90 seconds after Peel asked. macOS keeps a
  request for a helper that cannot start, so one could otherwise be served long after Peel said that nothing moved.
- **Only the real helper runs.** macOS starts the helper only as a build of it the developer signed, so other code put
  in its place never runs as root. The helper reads from its own signature which team and build to trust, and does not
  start when macOS answers that its file is no longer the code that runs.
- **Never back to an older helper.** Once the helper of a newer Peel has run on this Mac, the helper of an older one
  moves nothing and puts nothing back, so a move the newer one refuses stays refused. A small file that belongs to root,
  `/private/var/db/com.tuguidragos.Peel.Helper`, holds the build of that newest helper. Remove Peel leaves the file in
  its place, so this holds afterward too. [GUIDE.md](GUIDE.md#setting-up-the-helper) says how an administrator removes
  it to use an older Peel.

### What it refuses and what it serves

- **What Peel never removes.** The helper refuses everything under [What Peel will never
  remove](#what-peel-will-never-remove) on its own, without asking the app. It asks both ways: a folder that holds
  something on that list is refused like the thing itself.
- **A fixed list of folders.** It serves these and refuses everything else:
  - `/Applications`, for whole apps only, never one inside another
  - 8 folders of `/Library` (Application Support, Caches, Preferences, Logs, LaunchAgents, LaunchDaemons,
    PrivilegedHelperTools, and StartupItems) and the 25 that hold plug-ins
  - the installer receipts in `/private/var/db/receipts`
  - the links in `/usr/local/bin`, `/usr/local/sbin`, the `/opt/local/bin` and `/opt/local/sbin` of MacPorts, and the
    4 folders of `/usr/local` that shell completions are linked into
  - the folders of `/Library` browsers read native messaging manifests from
  - the Library of the account that asks
- **How much and how long.** It takes at most 100 items in one request. It quits 30 seconds after its last request
  ends, or as soon as it is idle once an update has replaced it, so it is not left running.
- **Control characters.** A path with a control character in it is refused. The rules read the whole name and the
  system stops at the first zero byte, so such a name would be checked as one thing and moved as another.

### Launch daemons

- **Only of other vendors.** The helper starts, stops, enables, and disables launch daemons only for other vendors.
- **What macOS ships** is refused by the label each daemon declares, not by its file name. Each copy launchd runs of
  such a daemon for a connection, under that label followed by a dot and an identifier, is refused too. If that list
  cannot be read, the helper refuses every daemon rather than allowing them all.
- **A daemon file that is a link,** as MacPorts makes them, counts only while the link, what it leads to, and every
  folder above each belong to root and are closed to everyone else.
- **Never itself.** The helper of Peel is installed and uninstalled in Settings, and Background Items shows it without
  controls.
- **Who signed the program of a daemon.** The helper reads this only by the label of the daemon, never from a path it
  is given, from the one file in `/Library/LaunchDaemons` that declares the label. It never reads it for a daemon
  macOS ships or for itself, and it moves and starts nothing for it.

### Links and manifests

- **Links to command-line tools and shell completions.** These are linked into `/usr/local/bin`, `/usr/local/sbin`,
  the `/opt/local/bin` and `/opt/local/sbin` of MacPorts, and the completion folders of `/usr/local`
  (`share/zsh/site-functions`, `share/fish/vendor_completions.d`, `etc/bash_completion.d`, and
  `share/pwsh/completions`). From those folders the helper takes only a link, never a file, and only a link that leads
  nowhere. Peel sends the links of an app to the helper after the app itself, so they go once the app is gone, and a
  link that still leads to something stays. The one exception is a link to the `peel` command inside the Peel the
  helper runs from, which Remove Peel hands to the helper before the helper goes.
- **Native messaging manifests.** Browsers read them from folders of `/Library`: `Google/Chrome`,
  `Google/ChromeForTesting`, and `Microsoft/Edge`, and those of Chromium and Mozilla in Application Support, each in
  its `NativeMessagingHosts`. From those folders the helper takes only a manifest that starts nothing: a link that
  leads nowhere, or a file that names a program that is no longer there, as the helper reads the file itself. Peel
  sends the manifest of an app after the app, so it goes once the app is gone, and a manifest that still starts a
  program stays. A browser starts what a manifest there names, so these folders take back only what is owned by root
  and writable by nobody else.

### How it moves an item

- **It never reuses a path after checking it.** It opens the parent directory. It checks the item there as the system
  names that directory, and under the name the disk keeps for the item, since a disk that ignores case answers to
  other spellings of the name too. Then it works only through that descriptor, so a folder swapped after the check
  leads nowhere.
- **A folder only root can reach.** It takes each item through a folder of its own that only root can reach. There it
  checks that what arrived is the item it checked and, for a Put Back, that the place takes the item as it is now. So
  anything put in the place of the item on the way goes back where it came from.
- **An item that is stuck.** An item that cannot reach its place and cannot go back stays in that folder with its
  record. It goes to your Trash the next time the helper starts, as Peel then tells you.
- **Only the startup disk.** A rename cannot leave its disk, so the helper moves nothing to or from a disk other than
  the startup disk.
- **A home folder on another disk.** What the helper moves from the startup disk then goes to the Trash macOS keeps
  for you there, at the top of the data of the startup disk (`/System/Volumes/Data/.Trashes/` and the number of your
  account). macOS makes none there, so the helper makes it as macOS makes one on any other disk: the folder that holds
  the Trash of every account belongs to root and is closed to everyone else, and yours is yours alone. Peel asks for
  that Trash before its own moves from the startup disk too, since those reach it only once it is there. What needs an
  administrator in the Library of your home folder, on its own disk, Peel leaves to you, with how to move it in
  Finder.

### Put Back and the ledger

- **The helper believes none of the record.** Put Back is asked for by a record that any process running as you can
  rewrite. So the helper keeps its own ledger of what it moved and from where, in a folder that belongs to root alone.
  An item is recognized by what it is, not by its name or place in the Trash, and it goes back only to the exact place
  the helper took it from. Something dropped into your Trash by hand, or swapped in under a known name, stays there.
- **The record first.** An item moves only once its record is on the drive itself, so a power cut cannot keep the move
  and lose the record.
- **A ledger that cannot be read.** While the ledger cannot be read, the helper moves nothing and puts nothing back. A
  ledger it cannot make sense of is kept under another name, never written over, and a new one begins.
- **An update keeps it.** The helper of a newer Peel takes over the ledger of the one before it, so Put Back still
  works for what that one moved.
- **Its size.** The ledger holds the last 20,000 items it moved. An item it has no record of stays in the Trash, and
  Put Back says so.
- **Folders that code is loaded from** take back only what is still owned by root and writable by nobody else. Peel
  says so before it moves a plug-in that is not, and Put Back says so too, since Finder can still drag it back out.

### Without the helper

If you never install the helper, Peel still works. It just cannot touch what needs administrator rights. Home lists
the helper as required for that reason, and keeps a reminder there until it is installed.

What needs an administrator outside the folders the helper serves, Peel leaves where it is. Orphaned Files lists it
under Needs an Administrator, what an uninstall left there included, with how to remove it yourself in Finder.

</details>
