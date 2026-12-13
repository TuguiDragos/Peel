# Using Peel

What each tool in Peel does, what Peel asks for and why, and how to remove it. [README.md](README.md) says what Peel is
and how to get it, [SAFETY.md](SAFETY.md) what it protects, [PRIVACY.md](PRIVACY.md) what it sends, and
[TERMINAL.md](TERMINAL.md) every Terminal theme and setting.

## Uninstall apps completely

<p align="center">
  <img src="readme-assets/peel-uninstall-app-with-leftover-files.png" width="900" alt="Peel uninstalling Spotify: the app and the 20 items it left behind, in Application Support, caches, logs, web data, cookies, saved windows, preferences, and the temporary folders macOS keeps for it, each with its kind and size, selected and ready to move to the Trash, 15.53 GB in all, beside the Applications list with three updates waiting">
</p>

- **Each file comes with a reason.** Peel searches the places apps keep files: Application Support, caches,
  containers and group containers, preferences, saved state, logs, launch agents and daemons, plug-in folders, and
  more. For each file, Peel says what tied it to the app, such as the app's bundle identifier, its signing team, or a
  Homebrew cask that names it. An item inside another one on the list, such as the part of a folder that a Homebrew
  cask names, says so under its name: moving that folder moves it too, and the total counts it once.
- **What Peel is sure of, or nearly, is selected.** Files Peel matched by the app's identifier or its name, and its
  installer's receipt when nothing else on it is left outside the app, are selected for you, and so is the folder
  Homebrew keeps for an app it installed, so that
  Homebrew stops listing the app once it is gone. A match on the name alone is only a guess in your home folder, at
  the top of a Library, or inside another app's folder or one of Apple's, so it waits under Review Before Removing.
  So does a folder named like the app while another installed app's name holds that name, as Epic Games Launcher
  holds Epic: the folder may be that app's.
- **What may exist nowhere else is left to you.** A folder holding a crypto wallet, a signing key, a password database,
  or a repository is shown with its reason and not selected, and so is a place where an app keeps what may exist only on
  this Mac, such as local mail, message history, sign-in codes, a browser's or a remote access app's saved passwords,
  the ID a remote access app gave the Mac, VPN connections, a torrent client's list of torrents, a game's saves, virtual
  machines and Windows bottles, a database, a database client's saved connections, a remote desktop app's connections
  and recordings, a debugging proxy's rules, a video editor's projects, an AI app's conversations, a code editor's
  notes, its agent's chat sessions, unsaved files, and local history, the files a sync app couldn't upload, an app's own
  backups, the sign-in a tool saved when you logged in, or the scripts you put in its folder in Application Scripts.
  Uninstalling Xcode lists the simulators it made the same way, and uninstalling Genymotion or Rancher Desktop lists its
  virtual machines.
- **Nothing shared or guessed is selected.** A file another installed app also uses is shown but never selected, and a
  folder holding another installed app's own data, such as Xcode's in `~/Library/Developer`, can't be selected at
  all, and neither can anything that syncs to your other devices, an app's container holding your documents, or a
  folder around a photo or music library. Such a row shows the symbol of why where its checkbox would be, and a
  click on it says why it stays. What Peel only guesses at, from the start of a name or an identifier the
  app's maker or signing team also uses, waits under Review Before Removing, with what is shared and what Peel held
  back. What is named for another app of the same maker that macOS knows, such as a build Xcode keeps, is that app's
  and isn't listed, and an identifier a tool gives apps whose makers set none, such as Electron's `com.electron.`
  ones, ties no two apps to one maker. When no other app of its maker is installed, what the maker's own folder
  holds, such as `Application Support/Microsoft` for the last of Microsoft's apps, or `/Users/Shared/Epic Games` for
  Epic's launcher, waits there too. A folder macOS keeps under a maker's name, such as `/Library/Google` on every Mac,
  is no maker's.
- **What only an administrator can move** stays where it is when Peel's helper isn't allowed to move it from there.
  Once the app is gone, Peel says how many items stayed, and Orphaned Files lists them under Needs an Administrator,
  with how to remove them in Finder.
- **Some apps go another way.** An app that installed a system extension, such as a VPN or a virtual camera, is
  listed with its files and nothing selected: only Finder's move to the Trash asks macOS to remove the extension, so
  its page says to move it there. An extension macOS runs for an app bundled inside the app stays installed whoever
  moves it, Finder included, so that page says to turn it off first in System Settings > General > Login Items &
  Extensions; Peel then moves the app, and macOS keeps the extension, turned off. SAP's Privileges says why too: while
  its extension runs, it keeps anyone from moving the app.
  A security or management agent, a VPN, or another app whose maker documents an uninstaller of its own, such as
  GlobalProtect, Microsoft Defender, ExpressVPN, or Laravel Herd, is left to that uninstaller, and its page says how,
  what that uninstaller deletes for good, as the one of ClamXAV deletes the files ClamXAV holds in quarantine, and which
  setting of macOS to choose again once the app is gone when its maker asked you to change one, as TimeMachineEditor
  asks you to set Time Machine to back up manually. An
  agent an organization manages its Macs with, such as Jamf Protect or CrowdStrike Falcon, is left to its IT
  administrator, and its page says so. Elastic Agent, which a person can also set up for their own Mac, is left instead
  to the command Elastic gives, on a Mac no organization enrolled. Intel Power Gadget's page says that Intel recommends
  uninstalling it, since it has known security flaws and Intel no longer updates it. An app that runs its own
  uninstaller once it leaves the Applications folder, such as Mullvad VPN or Citrix Workspace, is moved only after Peel
  tells you what that uninstaller will do. An app that leaves a program waiting for it to go, such as LanguageTool for
  Desktop, keeps that program and the file that starts it in place so the program can finish, and Peel says so first.
  Peel itself goes only with Remove Peel, in Settings > General.
- **Open apps quit first.** Peel asks an app that is open to quit before anything of it moves, and looks again at
  what it left once it has. If the app is still open after 10 seconds, Peel offers Force Quit, which loses what the
  app hasn't saved.
- **The Select menu** has Select Recommended, Select All, and Deselect All. Select All selects everything you can
  select, what Peel holds back included, and asks first when that takes anything Peel doesn't recommend. In Duplicates
  it has no Select All, since one copy of every group always stays. Command-A does what Select All does, and nothing
  once everything is selected, unless you are typing in a text field, where it selects the words. Where a page has
  nothing to select, Command-A works as in any Mac app: in the list of apps, it chooses every app. On an app's page and
  on the page of several apps, the arrow keys choose a row and Space selects or deselects it, as a click on the row
  does.
- **Several ways in.** Choose an app in the list, drop one or more on Peel's Dock icon, select several apps at once, or
  Control-click an app in Finder and choose Uninstall with Peel, once the Finder extension is on in System Settings. Of
  the apps you drop, macOS hands Peel first those opened before, then asks about each one downloaded from the internet
  and never opened, as it does the first time such an app opens, and after Cancel there it hands Peel none of the rest.
  An app no page of Peel moves, such as Peel itself or an app its maker's uninstaller removes, can't be selected with
  others: a click on its checkbox says so, and its page says how it goes. Finder offers it anywhere on
  the startup disk. On another
  disk or a network share that can be written
  to, it offers it for an app in the Applications folder there, or in yours when your home folder is there, so the
  disk or the share keeps its own icon in the Finder sidebar. An app macOS protects, such as Safari or one in its own
  `/System` folder, or an app on a disk that can only be read, such as an installer's disk image, doesn't offer it,
  since nothing moves from there.
  With Watch the Trash on, Peel notices when you drag an app to the Trash yourself and offers to clear
  what it left behind, once it has Full Disk Access. Peel then keeps running after you close its window, in the menu
  bar or, with Show in Menu Bar off, in the Dock, where you can quit it. An old copy thrown
  away while another copy of the app is still installed brings no such offer, since nothing was left behind. Apps
  you keep outside the Applications folders, such as on another disk, join the list once you add their folder, or that
  disk itself, in Settings > General > App Folders, and so do apps kept deeper in an Applications folder than the three
  levels Peel looks through, such as the editors Unity Hub installs in `/Applications/Unity/Hub/Editor`.
- **Reset**, on an app's page, clears its settings without uninstalling it, and never selects your own work. Peel saves
  a copy of the settings first: put them back from the Reset sheet right away, or later from Settings > General > Saved
  Settings, which keeps each copy until you move it to the Trash, since a copy can hold a license key or an account.
- **Privacy permissions too.** Peel also resets the permissions macOS gave the app, such as access to the camera
  and the microphone, unless you deselect Reset privacy permissions in the question Move to Trash asks. History can't
  undo this: the app asks again for each one. An app keeps them while another copy of it stays on this Mac, since
  macOS keeps one set for every copy.
- **Its Dock icon too.** Peel takes the app's icon out of the Dock, where it would stay as a question mark,
  unless you deselect Remove from the Dock in the same question, and History puts it back where it was when you put
  the app back. Either restarts the Dock, which brings minimized windows back onto the screen. An app you had already
  moved to the Trash loses its icon once the files it left behind move, and History doesn't put that icon back. Peel
  takes an icon out only once it has saved where it was, and says so when it couldn't, and on a Mac where a profile
  sets the Dock's apps it leaves the Dock alone.
- **Its alias too.** A link or a Finder alias to the app in `/Applications` or your home's Applications folder, such as
  one to an app you keep on another disk, goes with the app, so nothing is left there that leads nowhere, and Orphaned
  Files lists one whose app is already gone.
- **When macOS needs more.** After a removal, Peel says when macOS keeps using what moved: an audio driver until
  you restart your Mac, and an app's login items, which macOS starts from the Trash until you empty it.
- **A root certificate stays trusted.** Before an app such as Charles or Proxyman goes, or a tool such as mkcert,
  Caddy, or mitmproxy is uninstalled on the Homebrew page, Peel says that the root certificate it added stays trusted
  on this Mac, and how its maker, or Keychain Access, stops trusting it. Peel never changes a keychain.
- **What stays in `/etc` and `/opt`.** Before battery, Rancher Desktop, Postgres.app, Wireshark, SAP's Privileges,
  AnyDesk, or XQuartz goes, or the battery, Postgres.app, AnyDesk, or XQuartz cask is uninstalled on the Homebrew
  page, Peel names what the app left in `/etc/sudoers.d`, `/etc/paths.d`, `/etc/manpaths.d`, `/etc/anydesk`, or
  `/opt`, such as a rule that lets anyone run its programs as an administrator without a password, and the command
  that removes it. For AnyDesk it says first that `/etc/anydesk` holds the ID and alias AnyDesk gave the Mac, which
  removing it deletes for good. Peel never changes those folders.
- **A setting only its own command undoes.** Before battery goes, or its cask is uninstalled on the Homebrew page, Peel
  says that it may have paused charging at a limit, and that `battery uninstall` turns charging back on and removes its
  tools from `/usr/local/bin`. Before Wireshark goes, or its cask is uninstalled, while ChmodBPF is on your Mac, Peel
  gives the command that runs the Uninstall ChmodBPF package inside Wireshark, which removes ChmodBPF and the
  access_bpf group. Peel runs no such command itself.
- **Lines that still point to what moved.** After a removal, Peel reads the files your shell runs when it starts
  (`.zshrc` and the others zsh, bash, tcsh, and fish read) and names each line that still points to what moved, such
  as a `PATH` entry or an alias into the app, so a new shell stops printing an error once you edit it. Peel changes
  none of these files.
- **What it opens, and what installed it.** At the end of an app's page, More About lists the kinds of files and
  links the app opens by default, with the app that would open each once it's gone, and the installer packages
  that put it on your Mac, with what each left outside the app. Each row opens with its arrow and starts closed.
  Peel never changes which app opens what.
- **Updates for your apps.** Peel checks your apps for new versions, through the update feed each app names, the App
  Store for apps from it, iPhone and iPad apps on the Mac included, or Homebrew, for apps it installed and, through
  the catalog of casks it keeps on this Mac, for apps whose bundle a cask names, in the order Prefer updates from in
  Settings > General sets, and shows what is new in the version that waits, as the app's own notes say it, even with no
  connection. Apps that came with macOS are left to Software Update, and apps from Setapp to Setapp, which keep them
  current. For an app Homebrew didn't install, never one from the App Store, its catalog answers last, after the app's
  own feed, and counts an update only when its version is written with as many numbers as the app's and they are higher,
  and since Homebrew can't upgrade that copy, the app's page says to update it from inside the app or from its homepage.
  An app that updates itself without changing the copy you installed, as Obsidian does, is compared at the version it
  runs, and its page says so.
  What Homebrew says counts for a day after it last checked for new versions, the time Homebrew itself waits before it
  checks again. Past that, an app only Homebrew can answer for reads Can't check for updates until Homebrew checks
  again, with Update Homebrew on the Homebrew page or `brew update` in Terminal, and Peel reads Homebrew again once it
  has. Homebrew can't say at all for a cask that installs whatever is newest each time, nor, when its settings leave
  apps that update themselves to their own updates, for such an app it installed, so those read Can't check for updates
  too, unless the app names a feed. Peel asks about each app again on a schedule of its own, less often while nothing
  changes, and when it opens, about every app it last asked a day ago or more. Rescan in Applications asks about every
  app again at once. Skip This Version and Never Check This App keep it quiet about the ones you want left alone, and
  Settings > General lists them under Muted Updates, where Check Again brings their updates back. Turning off Check for
  app updates there stops the checks, and after a week an app's Up to date, which Peel then no longer renews, says the
  day it was found.

## Free up disk space

<p align="center">
  <img src="readme-assets/peel-space-areas-of-your-disk.png" width="900" alt="Peel's Space page: how much of the disk is free and used, the places that take the most room, from simulators and virtual machines to aerial wallpapers, Messages attachments, and app caches, each with its size, and Hidden App Caches open, with the cache each app keeps there and nothing selected">
</p>

Space shows what fills your disk, area by area, and what each area is. An area whose folder is a link, or one Peel
reaches only through a link, is left out, since Peel does not follow the link: it is listed at the end of the page,
under Not Searched, with where its link leads.

- **Orphaned Files:** files left behind by apps you already removed. Each group is tied to its app by the app's
  identifier, by a folder a code editor or a JetBrains IDE named for its data, by the name of an app Peel saw installed
  and then saw go, with or without its spaces and dashes and also at the top of a Library, by the name the app's own
  identifier gives it, such as `VirtualBuddy` for `codes.rambo.VirtualBuddy`, when that identifier stays in what the app
  left, or, for the copy macOS keeps of a system extension, by the app macOS's own record names. What only a name ties
  to an app is shown and never selected. An app on another disk keeps its files out of the list while that disk isn't
  connected, even with another disk of the same name plugged in, once Orphaned Files has looked with the disk connected.
  It also lists the files browsers keep to start a helper program that is gone. When an app Peel saw go leaves a
  service behind, a launchd job whose program that app's maker signed while no app of that maker is installed, it lists
  the job's file and its program under that app, and the group of an app whose maker documents an uninstaller names it
  once no other app of that product is installed, since that uninstaller also takes what the app kept in the system.
  What an installed job runs, a program or a script a shell starts, or a folder holding it, is never listed apart from
  that job. In your account's temporary folder, where every program writes files named as it likes, and at the top
  of your home folder, where you name your own, it lists only what came with an app it saw go, as it does for
  plug-ins. In the folder macOS keeps beside the temporary folder (`X`), it looks only at the copy of itself a browser
  built on Chromium, such as Chrome, can leave there, named for the identifier of the browser. A place it searches that
  is a link, or that it reaches only through one, is left out and listed at the end
  of the page, under Not Searched, with where its link leads. A folder the Developer page knows as a tool's, such as
  Carthage's cache, is left to that page, unless Peel saw the app it's named for go. Nothing is selected for you, and
  Peel doesn't recommend what a program has open,
  runs from, or listens at a socket in. The checkbox of a group selects what Peel recommends of it, or deselects the
  group once all of that is selected. A group Peel is unsure of has a warning sign before its
  name, which says why under the pointer, and its checkbox asks first, as Select All does. Groups are listed from the
  largest down, those Peel is unsure of last. A system extension's copy can't be selected, since only macOS removes
  it, and its row says how. Peel doesn't list what only a guess could tie to an app, so look for it
  yourself: a folder named only for a maker, such as `Google` in Application Support, a data folder only the app's
  documentation names, such as Tor Browser's `TorBrowser-Data`, a folder named like a gone app while another installed
  app's name holds that name, such as one called Epic beside Epic Games Launcher, and a hidden folder in your home named
  like an app, since one such as `~/.local` is shared by many command-line tools. What only an administrator can move,
  from a place Peel's helper isn't allowed to move it from, is listed apart under Needs an Administrator, with how to
  remove it in Finder, and so is what an uninstall left there, which nothing else would tie to the app once it is gone.
  A kernel extension there gives the steps of the `kmutil` manual once it is in the Trash (`kmutil rebuild`, confirmed
  and allowed, then a restart) and, on a Mac with Apple silicon, how to set the startup disk's security back to Full
  Security if you lowered it to install one.
- **Developer:** caches of developer tools, editors, browsers, and AI models. Nothing is selected for you, and Select
  Recommended passes by what you may want again; toolchains or anything holding an account are never listed.
- **Build Artifacts:** what builds left in your projects, like `node_modules`, `DerivedData`, or `target`, each only
  when its tool's own file proves it. Nothing is selected for you, and Select Recommended passes by a project
  changed in the last 7 days.
- **Duplicates:** files and whole folders with identical contents, compared with SHA-256. Unless you choose folders,
  it looks in Desktop, Documents, Downloads, Pictures, Movies, and Music. Files under 100 KB, and folders holding
  less, are left out unless you choose a smaller size, in the app and in `peel duplicates` alike. A copy with Finder
  tags, a Finder comment, or a resource fork the others lack is marked Stays and never moved, since moving it would
  lose them, and the others can all go. A group where each copy has something the others lack isn't listed. A copy in a
  folder a developer tool keeps, such as a model in Ollama's or Hugging Face's store, is marked Stays with the tool's
  name, since the tool looks for it there by name. In Scan Settings, Keep its copies beside a folder keeps every copy
  in it where it is: such a copy is marked Stays and never moved, the others of its group can all go, and that folder,
  or one around it, is never offered whole; `peel duplicates --keep <folder>` does the same. After a
  scan you start, Peel selects every copy in each group but the one it suggests keeping: one on the disk your home
  folder is on, then one outside `/Users/Shared`, then one outside Downloads, then one whose name doesn't end like a
  copy's, such as `photo copy.jpg` or `photo (1).jpg`, then the one that frees the least when it moves, such as a
  copy macOS keeps compressed, so moving the others frees the most, then the oldest. A copy in `/Users/Shared` isn't
  selected for you, since every account may use it. Look before you move them: one copy is always kept, and right
  before they move, Peel reads them again with the copies that stay, so moving them takes about as long as reading
  them. A copy in a folder that syncs to your other devices, such as iCloud Drive or what Desktop and Documents hold when they are in
  iCloud, is listed and never moved, since the Trash would take it
  from your other devices too: beside a copy on this Mac it is marked Stays, and a group whose every copy syncs is
  listed under Synced to Other Devices. When a sync app such as Syncthing keeps the folder in step, the copy's note
  names the app and the entry it keeps at that folder's root, such as `~/.stfolder`; an entry whose app isn't on this
  Mac, such as one left after the app was removed or copied over with a folder, holds nothing back. A chosen folder
  Peel doesn't scan, such as a repository, is named with why, in Scan Settings and with the result. Another disk
  mounted inside a chosen folder is no part of it: choose the disk itself to compare what it holds.
- **Installers and Backups:** disk images and packages in Downloads, Desktop, Documents, Public, and Shared, and in
  the folders directly inside them, where installers are usually left, with archives there that hold an app or an
  installer. It also lists the packages and the disk and system images an app keeps in Application Support, and the
  images Parallels Desktop and VMware Fusion keep for making virtual machines, with the restore images no VirtualBuddy
  machine was installed from marked as unused, macOS installers in those five places too, and in the folders Peel reads
  apps from, device firmware, Apple Configurator's included, downloads never finished, and updates apps downloaded and
  keep until they install them. Those five places are read where a link of theirs leads, while a folder of updates,
  firmware, or what an app keeps that Peel reaches through a link is left out and named on the page, on macOS 27 at its
  end, under Not Searched, with where its link leads.
  Your iPhone and iPad backups are listed with their size once Peel has Full Disk Access, and never moved: you delete
  one in System Settings, which their page opens, as does Open Storage Settings in the File menu. Time Machine's
  backups aren't here, and Space explains the snapshots macOS keeps on the disk. Each row shows a day: when
  the item came, when a download never finished or an update last changed, or for a backup, when it was made.
  Nothing is selected for
  you, and Select Recommended takes only what you can download again, such as an installed app's installer, one that
  says where it was downloaded from, a macOS installer, device firmware, a download a browser never finished once it
  hasn't changed for a day, or an update whose app is closed. It passes by an encrypted disk image, an installer that
  is no installed app's and doesn't say where it came from, one that arrived or changed in the last hour, an installer
  or an image an app keeps for itself, a download that changed in the last day, a `.part` file no browser left, which
  a torrent client or another program that resumes downloads may still finish, an update whose app is open, and
  anything in Shared, open in a program, open as a disk image or not known to be closed when macOS doesn't say which
  are open, or syncing to your other devices. A disk image can also
  be one you made to keep files in, so look before you select it. An installer, download, or update smaller than 20 MB
  isn't listed.
- **iCloud Drive:** files already safe in iCloud that are also downloaded to this Mac, as Finder shows them: what is
  in iCloud Drive, your Desktop and Documents when iCloud Drive keeps them, and each app's documents, never an app's
  own data. An app's documents are listed and not selected,
  since Finder may not show them and the app may expect them on this Mac. Downloads are listed in the folders Finder
  shows them in, named as Finder names them, the biggest first, and a folder's checkbox selects every file in it that
  Peel recommends, or asks first, as Select All does, where Peel recommends none; a file that would free less than
  1 MB isn't listed. Remove Downloads, as in Finder, takes away only
  the copy on this Mac: each file stays in iCloud and downloads again when you open it, which takes an internet
  connection. A file Keep Downloaded is on for in Finder is listed and not selected, since iCloud would download it
  again at once, and so is a password database or a wallet's keys, which would open again only with an internet
  connection. A download whose space on disk is shared with the copy iCloud keeps on this Mac once it has uploaded the
  file, or with another copy, would free nothing, so it isn't listed, and the page says how many there are. The page
  needs Full Disk Access to see what is kept on this Mac.
- **Space:** what fills your disk, area by area, and which app or tool each area belongs to.
- **File Search:** files by name, kind, or size, and by age along with one of them, in your home folder or across this
  Mac's disks, not network volumes, found through Spotlight, up to 2,000 at a time, so a folder in System Settings >
  Spotlight > Search Privacy isn't searched, and the page names any disk Spotlight isn't indexing, or whose index it
  stopped updating, as on a full disk, where files added or changed since may be missing. A document Finder shows as
  one file but keeps as a folder, such as a GarageBand project or a sparse bundle disk image, is never listed. In the
  list, the arrow keys choose a file and Space selects it. A file in a Library folder, an app's working data, is listed
  last and never recommended, and neither is a wallet's file, a password database, Terraform's state, one in a
  repository, which may be part of a project's work, or in Shared, which belongs to every account, and one that needs
  an administrator stays where it is. The page says how many files Spotlight found that it doesn't list, and why: what
  syncs to your other devices, what you excluded, what sits where Peel never moves anything, and what macOS didn't let
  Peel look at. A file's size is what moving it frees, the list goes by it, and a file that frees less than its
  length, such as a copy that shares its storage, says so. A file you selected that a newer search no longer lists
  stays selected, also once the search field is empty, and the page says how many, with Keep Selected and Deselect.

<details>
<summary>Developer, Build Artifacts, and Space, in detail</summary>

<br>

**Developer:** the caches of Xcode, package managers, build systems, editors, cloud and virtual machine tools, game
engines, and AI models. It also lists the graphics caches of Chrome, Chromium, Brave, Opera, Edge, Helium, Vivaldi,
Yandex Browser, and BrowserOS, the last update Google's updater downloaded for each of its apps, the web caches of apps
built on Electron, such as Slack or Discord, the browser profiles a Playwright run left in the temporary folder when
it ended early, and the two caches Steam's documentation says to delete while Steam is closed. It never lists what a
browser or an app keeps for you, a profile a browser still has open, a toolchain, or anything holding an account.
Bazel's build data is found from Bazel 9 on: earlier versions keep it in `/private/var/tmp`, where Peel doesn't look.
A cache you moved to another disk and left as a link, or one Peel reaches only through a link on its way, such as a
`~/.cache` that leads to another folder, is named on its tool's page, and Peel doesn't follow the link.
LM Studio's and Jan's models are listed one to a row, and under a store of models, while Ollama's, Hugging Face's, or
Docker's program is on the Mac, the page gives that tool's own commands to list the models and remove one, which
Peel never runs. uv's cache holds environments and is cleaned only with uv's own commands, so while uv is on the Mac,
its page gives those too. pnpm keeps its store in a folder for each format, such as `v3` or `v10`, and each is a row of
its own.

Some of what it lists you may want again, so Select Recommended passes it by: Xcode's archives and the symbols it
copied from your devices, model weights, installed packages and the stores your projects load them from, such as
pnpm's and Dart's, what a tool keeps for you to install again (Vagrant boxes, Asset Store packages, Godot's export
templates), an editor's saved state for a project that no longer exists, the build data of an Xcode project opened in
the last week or whose last opening Xcode didn't record, a folder in DerivedData that is neither a cache Xcode names
nor one it made for a workspace, a Spring Boot server's folder written to in the last 15 minutes, or the newest one
while something still listens on its port, Oh My Zsh's completions while a zsh is open, which loads them from there as
it needs them, a folder Peel couldn't measure, a copy of CocoaPods' specs that didn't come
from CocoaPods, pre-commit's cache while it holds a copy of changes you hadn't staged, which pre-commit sets aside at
each run and never removes, and a cache with a wallet, a signing key, a password database, or Terraform's state inside.
Nothing is selected for you.

**Build Artifacts:** what builds left in the folders you choose, like `node_modules`, `DerivedData`, `target`, `.nuxt`,
`__pycache__`, Unity's `Library`, and any folder its tool tagged as a cache (`CACHEDIR.TAG`), each only when a file of
the tool that makes it proves it. One found with no such file beside it, as Python leaves `__pycache__` in every
package, belongs to the project above it: the nearest folder holding a repository or a project's own file, such as
`pyproject.toml`. Nothing is selected for you, and Select Recommended passes by a project changed in the last 7 days
or whose last change Peel couldn't tell, installed packages (a Python or conda environment, `vendor`, Terraform's
`.terraform`), a folder like `target` whose name says nothing on its own, a folder only a cache tag marks, which anyone
can write, a Meson build folder, which also keeps the options its build was set up with, Serverless Components'
`.serverless` while it holds a deployment's state, a `.gradle` that keeps the JDK Android Studio chose for the
project, a folder Git tracks files in, such as a `Pods` folder kept in the repository, which is part of the project, a
folder with a repository, a wallet, a key, or Terraform's state inside, one Peel couldn't measure or read, one in
`/Users/Shared`, which belongs to every account, one a program has open, runs from, or listens at a socket in, the
folders of a project a program runs from or runs a script in right now, those of a project a launch agent or daemon
runs from or in, whether or not it runs, and a `node_modules` whose project has no lockfile, which installing again
would fill with other versions.
Until you choose a folder, Peel offers `~/Developer`, `~/Projects`, `~/Code`, `~/src`, `~/dev`, `~/workspace`,
`~/repos`, or `~/.codex/worktrees`, where the Codex app keeps its worktrees, when you have one, and adds it only when
you say so. A chosen folder Peel can't search, such as one on a disk that isn't connected, is named at the top of the
page with the reason, never taken for one with nothing built in it. Peel never searches a hidden folder, a Library, or
a folder a tool fills, such as `node_modules`, where apps and tools keep what they install, so choosing one, or a
folder inside one, is refused. Two hidden folders hold checkouts of your projects, so Peel searches them:
`~/.codex/worktrees`, and the `.claude/worktrees` of a repository, where Claude Code keeps its worktrees.

**Space:** what's taking up room, and which app it belongs to. When your home folder is on another disk than macOS,
the head of the page shows each disk, the startup disk first, with the snapshots kept on it. An area smaller than
50 MB isn't listed, unless Peel couldn't measure part of it or it is open on its page after a move. What an app
manages itself, such as Xcode's simulators, Docker's disk, Rust's toolchains, or Android's NDK versions, Space
measures and leaves to that tool, with
the command that frees it, when there is one, for you to copy into Terminal: Peel never runs it, since it deletes for
good. Once Xcode is gone, the Simulators area says to install it again before using its settings. The virtual
machines and Windows bottles of VirtualBuddy, CrossOver, Whisky, Wine, Tart, Lume, Anka, Rancher Desktop, Apple's
container tool, and Genymotion are measured the same way, and once the app that makes them is gone, their area says
to move what you no longer need to the Trash in Finder. In the Library at
the top of the disk, Space also lists the caches and logs apps keep for every account, and the crash reports macOS
keeps. Those an administrator owns go through Peel's helper, and what macOS keeps there for its own services is never
listed. In your own Logs, the folder macOS saves crash reports in stays and only the reports are offered, since macOS
can't make that folder again. What macOS keeps for its own services in your own Caches and Logs is listed, and Select
Recommended passes it by. The logs Homebrew's services write in `/opt/homebrew/var/log` are offered file by file, and
the folders they sit in stay, since a service expects to find the folder it writes in. What the formulas keep in
Homebrew's `var` folder (`/opt/homebrew/var`, or `/usr/local/var` on an Intel-based Mac), such as a database's data, is
listed folder by folder with its size and only shown, since `brew uninstall` leaves it: a folder no installed formula
names in its own file says so, and what a formula keeps in Homebrew's `etc` or in `/etc` stays where it is. The years of
TeX Live in `/usr/local/texlive` and the versions of the .NET SDK are shown the same way, each with its size, and those
other than the year in use or with a newer version beside them say so. The sound library GarageBand, Logic Pro, and
MainStage share, the folders macOS names in its own storage settings, is listed too: nothing in it is selected for you,
nothing moves while one of those apps is open, and each app downloads what it needs again when you ask. Uninstalling one
of them leaves it unselected too, since the others use it. In an area, a
folder holding more items than a scan reads, 20,000, is one row left alone and never read whole, and Installers and
Backups and Build Artifacts name such a folder on their pages. A part of macOS is never asked to quit to empty a cache,
since macOS starts it again. Where Developer knows part of a folder, Space says how much of it moves here and opens
Developer for the rest. Space also explains the snapshots macOS keeps on the disk, which Peel never removes, says how
much the AI models and datasets Developer lists take, and, on macOS 27, how much Apple Intelligence may keep on this
Mac, by Apple's figure.

Nothing is selected for you: Select Recommended takes what Peel could measure in an area and nothing holds back. A
cache, or a log in the Library every account shares or in Homebrew's folder, that something wrote to in the last 15
minutes waits for you to select it, since a program may still be using it, and so does one a program has open, runs
from, or listens at a socket in, while what an open app is still writing to stays until you quit the app. Peel can also warn
you, with a notification that opens Space, when less than a tenth of your disk is available: turn it on in Settings >
General.

</details>

<p align="center">
  <img src="readme-assets/peel-developer-caches-of-your-tools.png" width="900" alt="Peel's Developer page: the tools whose caches it found, largest first, from LM Studio and Xcode to Clang, and npm open, with its four folders and nothing selected">
</p>

Developer shows what each of your developer tools keeps, folder by folder.

What you select on Orphaned Files, Space, Developer, Build Artifacts, Installers and Backups, Duplicates, and File
Search stays selected while you look at the others, and Move to Trash on any of them moves it all at once, as one
entry in History. These pages select nothing for you, but for the copies Duplicates selects after a scan you start. A
page counts once you have opened it, or once the Select menu in a tool's toolbar, which selects on every page the
tool lists, has selected something there, and opens the first of those pages when none is open. On Orphaned Files
the checkbox of a group counts its page too, and the bar shows before you choose a group, so neither opens a page.
The bar at the foot of the page says how many pages that is, and lists them. Move to Trash asks first, naming the
first few pages and how many items the others hold.

## See what else is installed

<p align="center">
  <img src="readme-assets/peel-homebrew-updates-and-cleanup.png" width="900" alt="Peel's Homebrew page: Homebrew's version and location, its maintenance buttons, and the packages with updates waiting; beside them, cloudflared with its version, the update waiting, its homepage, Uninstall, and Upgrade">
</p>

> [!TIP]
> Not sure what something means? Click the ⓘ next to its name, like the one open above beside Scan for
> Vulnerabilities, for a short explanation in plain words. Next to a file, it tells you why Peel thinks the file
> belongs to the app.

- **Background Items:** launch agents and daemons, and the app that added each one, to stop or restart while it runs,
  run now or unload while it waits for its time, load, enable or disable, show in Finder, or move to the Trash,
  through Peel's helper for those that run as root. One whose program
  is gone, or what that program starts, such as the app `open` opens or the script a shell runs, or whose command
  looks unusual, says so. Remove takes out a job a deleted app left loaded, and an item whose
  app is in the Trash says that macOS starts it from there each time you log in, until you empty the Trash. A job an app
  gave launchd itself, such as an update's installer, says so. A job of an app its maker removes with its own
  uninstaller, such as a security agent or a VPN, says so as Applications does, and Disable and Move to Trash ask first.
  A job whose program was signed by the maker of an app Peel saw go says that app has left and opens Orphaned Files,
  where it is listed with what else the app left. A job of an app that is gone names the uninstaller its maker
  documents, and so does one a maker's product keeps outside its app, such as CrashPlan's service, once no app of that
  product is installed, and its Move to Trash says first that this uninstaller also takes what the app kept in the
  system. A job tied to an app only because one maker signed both says From the same maker as that app. A job of an
  agent an organization manages its Macs with offers no control, since its IT administrator removes it. On a Mac no
  organization enrolled, Elastic Agent's job names the command Elastic gives instead. An agent its file limits to the
  login window offers no Load, since macOS loads it only there. One turned off in System Settings > General > Login
  Items & Extensions, or waiting for approval there, is only ever
  stopped here, never started, not even when its file comes back from History. Edit… beside an agent's file in your own
  `~/Library/LaunchAgents` opens the file as text: Save moves the file as it was to the Trash, writes yours in its
  place, and loads the job again, as your file says, if it was loaded, and putting the old file back from History moves
  your edit to the Trash first. Apps set to open at login are in System Settings > General > Login Items & Extensions,
  not here.
- **Extensions:** app extensions and system extensions, the app each one came with and whether it is still installed,
  the choice made for each one, or that macOS decides when nobody chose, which keeps a Finder extension off, and where
  it is turned on or off: System Settings for most, Safari > Settings > Extensions for a Safari extension, which Safari
  alone shows the state of, Edit Widgets for a widget, and nowhere for what Shortcuts and Siri use.
- **Plug-ins:** the plug-ins in the Library folders made for them, from audio units and camera plug-ins to Quick Look,
  each with the installed app that claims it, or the app Peel saw go whose identifier it bears, and each of which you
  can move to the Trash, after Peel
  warns that apps using it may stop working, says that macOS loads a camera plug-in only once legacy video device
  support has been restored in macOS Recovery, or says that nothing loads it anymore, as for a Quick Look generator, an
  old Internet plug-in such as Flash, or a contextual menu item. An input method that is an app moves from here by
  itself; to remove it with its settings and data, drop it on Peel's Dock icon or Control-click it in Finder and
  choose Uninstall with Peel.
- **Package Receipts:** what installer packages other than Apple's put on your startup disk, as their receipts list it,
  for every account or for yours alone, item by item, to move to the Trash. Nothing is selected for you, and Select
  Recommended passes by a folder a package made that now holds what something else put there. Forget Receipt moves the
  receipt itself to the Trash, through Peel's helper where it takes one, so macOS no longer counts the package as
  installed, and Peel offers it right away once a move leaves nothing on the receipt on your disk. Forget All does so
  at once for every package listed under Receipt Only, whose receipt lists nothing
  still on your Mac; without the helper, it forgets those installed for your account alone. Both are in the File menu
  too, where the keyboard reaches them. An app a package installed
  follows the rules of its own page, and so does the rest of its package:
  what is left to Finder or to the maker's uninstaller stays where it is, and what may exist only on this Mac is shown
  and not selected. A receipt a maker's product left, such as Bitdefender's agent, names the uninstaller its maker
  documents once no app of that product is installed. So does the receipt of a product with no app whose maker gives
  the way out: for macFUSE, the uninstaller its maker offers on its website, and then `brew uninstall --cask` when
  Homebrew may have installed it; for Git Credential Manager, `brew uninstall --cask` when Homebrew may have installed
  it, and otherwise the script its package put on your Mac, each only while root alone can change that script; for
  Vagrant, `brew uninstall --cask` when Homebrew may have installed it, and otherwise the command HashiCorp gives; for
  Finch, `brew uninstall --cask` when Homebrew may have installed it, and otherwise the script it puts in
  `/Applications/Finch`, each only while root alone can change that script, and the instructions of Amazon when
  another account could; for osquery, the commands its page gives, and then `brew uninstall --cask` when Homebrew
  may have installed it; for OpenZFS on OS X, `brew uninstall --cask` when Homebrew may have installed it, and otherwise
  the uninstall script its package put on your Mac, each only while root alone can change the folder of that script,
  from which Homebrew also runs `zpool` with `sudo`; for Flox, `brew uninstall --cask` when Homebrew may have installed
  it, and otherwise the script its package put on your Mac, each only while root alone can change that script, after the
  warning Flox gives first: both delete Nix and everything in `/nix` for good; for Tenable Nessus, the commands its page
  gives, after a warning that they delete everything in `/Library/Nessus` for good, with the scans and policies Nessus
  keeps there, and then `brew uninstall --cask` when Homebrew may have installed it.
- **Intel Software:** what still needs Rosetta, which macOS 27 is the last release to offer for most Intel software:
  apps, apps built for both that ask macOS to open them as Intel, the Intel-only parts inside other apps, plug-ins,
  drivers, background items, the Java runtimes in either Library's `Java/JavaVirtualMachines`, and the commands in
  `/usr/local`, in Homebrew's `/opt/homebrew`, in MacPorts' `/opt/local`, and in your home's `~/bin` and `~/.local/bin`,
  one from Homebrew with the formula or cask that installed it, a MacPorts one with MacPorts' own step,
  `sudo port migrate`. It names any folder or program it couldn't read, since something there may need Rosetta too.
- **Homebrew:** your formulae and casks, with Update, Clean Up (and two deeper ones: downloads older than 30 days, or
  every download), Repair Taps, Check Health, Scan for Vulnerabilities, Upgrade, and Uninstall, or the command to run in
  Terminal for a cask that asks for an administrator's password. Uninstall and the cleanups delete for good, as Homebrew
  does, and so does a cask's upgrade, which deletes the version of the app it replaces: Peel says so before you
  confirm each, on an app's page too. For a cask whose app Peel leaves alone on the app's own page, such as
  one with a system extension, and for a package you excluded, Uninstall stays off, with the reason beside it, and
  Upgrade stays off for a package you excluded, since an upgrade replaces what is installed. Homebrew
  replaces or deletes a cask's app even while it runs, so Peel asks the app to quit first, and opens it again after an
  upgrade. It deletes a formula from under what runs from it too, and leaves its `brew services` job behind, so the
  question before Uninstall names what uses the formula and the command that stops the job. On a Mac with Apple
  silicon, a Homebrew in `/usr/local` is an Intel one, so Peel runs it through Rosetta and the page says so. A cask
  Homebrew still lists though its app isn't where Homebrew put it anymore can't be upgraded, and a cask with no app
  whose packages macOS has no receipt for may be gone or only have had its receipts forgotten; Homebrew still
  upgrades that one, which writes its receipts again, so its update shows like any other. Both are listed apart
  under Not Found on This Mac, where Forget Cask, or Forget All for every one of them but a cask you excluded, moves
  Homebrew's record of it to the Trash, with the links Homebrew made into it in its
  command and completion folders, so Homebrew stops listing it, and History can put it back. Upgrade All, at the head
  of the packages with updates, and Forget All are in the File menu too, where the keyboard reaches them. Peel runs
  Homebrew without your shell's settings, so Homebrew reads its own from `~/.homebrew/brew.env` there: a proxy you want
  it to use, such as `https_proxy=http://proxy.example:8080`, goes in that file.

## Tweak your Mac

<p align="center">
  <img src="readme-assets/peel-tweaks-hidden-macos-settings.png" width="900" alt="Peel's Tweaks page, on Screenshots: no floating thumbnail after a screenshot, where screenshots are saved, no window shadow from the screencapture command, names without the date, what screenshots are named, and JPEG instead of PNG, each with its own control, and Turn All Off">
</p>

Tweaks gathers 40 settings macOS already has, many of them out of sight, in six groups: Dock, Screenshots, Finder,
Typing, Windows, and Privacy. Make a hidden Dock appear at once, save screenshots where you want them and without the
floating thumbnail, show hidden files and every file extension in Finder, keep straight quotes as you type, drag a
window from anywhere in it, or put seconds on the menu bar clock. Each tweak says what it changes, and turning it off
puts back what was there before, or leaves it to macOS. Turn All Off, shown while Peel has changed something, puts back
everything Peel changed and leaves what you set yourself as it is. On macOS 27, Privacy also has an Apple Intelligence
section: each row opens the place where Apple says to turn that feature off, in System Settings or in the app, and Peel
changes none of them.

## Set up Terminal

<p align="center">
  <img src="Terminal/Renders/Hadal.png" width="49%" alt="The Hadal theme in Terminal">
  <img src="Terminal/Renders/Noctiluca.png" width="49%" alt="The Noctiluca theme in Terminal">
</p>

Peel comes with 29 dark themes for Terminal, built on Apple's own Clear Dark. Choose one, and Terminal opens with it
in every new window; Put Back gives Terminal the profiles it used before. The same page can leave out the "Last
login" line, keep Terminal from reopening its windows, make Option the Meta key and silence the bell in a Peel theme,
and show the line that stops the shell from saving its sessions.

It sets up the command line as well:

- **A prompt** you put together, with a preview, or the one macOS sets.
- **Settings zsh, Git, and ssh already have**, each with a switch: a longer history shared between windows, Up and
  Down that find what you started typing, Tab completion with a menu, rebase when pulling, and connections that stay
  alive.
- **Peel never edits your shell or ssh files.** It writes the zsh and ssh settings to files of its own, which zsh reads
  through one line you add and ssh through two, and changes Git's with `git config`. Turning a Git setting off puts back
  what you had before Peel set it, and one you set yourself goes back to Git's default. Turn All Off, shown while a tab
  has something on, undoes what Peel set there, and on the Git tab also what you set yourself.
- **Tools** suggests command-line tools worth having, with the Homebrew command and the lines to add.

[TERMINAL.md](TERMINAL.md) shows every theme and every setting, with what each one writes.

## History and Exclusions

<p align="center">
  <img src="readme-assets/peel-history-put-back-from-trash.png" width="900" alt="Peel's History: the removals of the past week, newest first, and Blender open, moved to the Trash three hours ago with its app, support folder, caches, and saved windows, each item ready to put back">
</p>

- **History:** everything Peel moved to the Trash, ready to put back, from the app and from Terminal alike, and what it
  was asked to move and wouldn't, with the reason for each item, such as a folder on its way that became a link after
  Peel looked. It puts back what is still in the Trash and keeps the latest 20,000 items, fewer when their paths are
  very long, saying once how many older removals it no longer lists, and Peel moves no more at once than History can
  keep. Not Moved keeps the latest 5,000 items and says the same of what it no longer lists. A Not Moved entry shows in
  Finder each item still where it was, and opens the tool it was to move from, where a new scan judges it again.
  Deleted by Homebrew lists each uninstall and cleanup that Homebrew ran from the Homebrew page, at most the latest
  1,000, fewer when what Homebrew said is long, with what Homebrew said and, for an uninstall, the package. Nothing
  there can be put back. While Peel stays open, Undo in the Edit menu
  puts back the last removal you made in it. Check the removals and entries you no longer need, or choose Select All,
  and Forget… at the foot takes off the list, after one question, what the checked removals moved that has already left
  the Trash, and the checked entries of Not Moved and Deleted by Homebrew whole. What is still in the Trash, or on a
  disk that is not connected, stays listed. Select What Left the Trash, first in the toolbar's Select
  menu, checks only the removals from which something has left the Trash, each marked in the list with a crossed-out
  Trash symbol, which says under the pointer whether all of it has left or only a part. Edit > Select and Command-A act
  where the keyboard focus is: in the list of removals they check removals, and after a click on the name of an item,
  which takes the focus into the page of its removal, they select the items of that removal you can put back.
- **Exclusions:** files, folders, and apps Peel must never touch. An excluded app still appears in Applications, and
  its jobs in Background Items, but Peel won't offer to remove or reset it or act on its jobs, and leaves out of every
  page the folders named exactly with its identifier, such as its caches, and an update it downloaded; to keep its
  other files, such as plug-ins or a folder named after it, exclude them too. Add them in
  Settings > Exclusions, or Control-click a row and choose Exclude from Peel. In Orphaned Files, Control-click a
  group and choose This Belongs To…, and Peel stops listing it while the app or the command-line tool you chose is
  installed: one Homebrew installed, or a command in `/usr/local/bin`, MacPorts' `/opt/local/bin`, or your home's `bin`
  and `.local/bin`. An app with no bundle identifier, such as a game's launcher, counts while it stays where it was
  when you chose it.

## More ways to use Peel

<p align="center">
  <img src="readme-assets/peel-settings-sidebar-tools.png" width="900" alt="Peel's Settings, on General: app updates, App Folders, the Homebrew Peel uses, what Peel does while it runs, and Choose Tools open, with a checkbox for each tool the sidebar can show">
</p>

Settings > General holds Peel's choices, among them which tools the sidebar shows. Settings also has Exclusions,
Privacy, which says what Peel sends and every place it may contact, and Helper.

- **Export List of Apps:** in the File menu and in Applications' toolbar, what's installed and where each app came
  from, as JSON, a spreadsheet, plain text, or, with Homebrew 4.4.25 or later installed, a Brewfile. Installed On is
  the day the app last arrived in its folder, which changes when an update replaces the app.
- **Shortcuts:** actions that open a page in Peel for you to look at. None of them removes anything. A shortcut with
  Show in Peel can have a keyboard shortcut of its own: in the Shortcuts app, open the shortcut's details and choose
  Add Keyboard Shortcut, and those keys open that page from any app.
- **Sidebar:** turn off the tools you don't use in Settings, and they leave the sidebar. The View menu and
  Shortcuts still open them. Home, Applications, and History always stay. Background Items, Extensions, Plug-ins,
  Build Artifacts, Intel Software, and Terminal start turned off, Homebrew starts on only when Homebrew is installed,
  and iCloud Drive only when it is set up on this Mac; what you turn on or off stays so.
- **The `peel` command:** most of what Peel does, from Terminal, as [The `peel` command](#the-peel-command) says.

With Show in Menu Bar on, Peel's menu bar item lists what each tool found the last time it looked, a line per tool
that opens it in Peel. It never adds them up into one figure and never selects anything for you. Turn on Hide from the
Dock while no window is open as well, and Peel's icon leaves the Dock when you close its last window, then comes back
when you open Peel again from the menu bar, Finder, or Spotlight. If the menu bar is full, macOS may hide Peel's item
there, and you open Peel from Finder or Spotlight. While Peel is hidden its icon stays in the Dock, and either that
icon or Peel's menu bar item brings it back.

## The `peel` command

- **Getting it.** The command ships inside Peel. Settings > General shows, beside Command-line tool, the command
  that puts it on your path: copy it and run it in Terminal, which asks for your password. It runs `sudo`, so on a
  standard account Peel says it needs an administrator, and gives instead a line to add to your shell's startup file,
  `~/.zshrc`, `~/.bash_profile`, or fish's `config.fish`, which runs the command from that account alone. A Homebrew
  install puts it there for you.
- **It asks first.** Every command that moves something shows its plan and asks before it moves anything.
  `--dry-run` only shows the plan, and `-y` skips the question.
- **Only when you can answer.** It asks only in a terminal where you can see the plan and type, so with its output
  sent to a file or a pipe it needs `-y`. It ignores keys typed before the question appeared, and answering no
  exits with code 2, so `peel uninstall Foo && next-step` stops there.
- **What the app would do.** It moves only what the app would suggest, or a group of orphaned files you name with
  `peel orphans --remove`, through the same checks and into the same History. Anything that needs an administrator
  is left to the app, and the command won't run under `sudo`.
- **For scripts and agents.** `apps`, `leftovers`, `orphans`, `space`, `caches`, `projects`, `duplicates`, `search`,
  `history`, and `updates` take `--json`, which lists. With `--remove`, `orphans`, `space`, `caches`, `projects`, and
  `duplicates` report once the move is done, as `uninstall --json` does: each item and why it stays, what moved, and
  what failed and why. Since it shows no plan to answer, `--json` with a removal needs `-y`, or `--dry-run` for the
  report of what would go. `uninstall --json` also says whether the privacy reset happened, the folders Peel couldn't read, and the lines
  of your shell files that still name what moved. `leftovers --json` and `uninstall --dry-run --json` say in `appStays` why the app itself would
  stay, when it would, since none of its files moves then. A size nobody knows is `null`, never zero, and what a scan
  couldn't read is said on standard error too. The exit status says how it ended: 0 when it did what was asked, which
  for `--dry-run` is showing the plan, whatever would stay, 1 when something failed or stayed where it was, 2 when you
  answered no, and 64 when the command is wrong or it would have to ask and can't.
- **Completions and manual.** A Homebrew install sets up its completions for zsh, bash, and fish, and its manual
  page, `man peel`. Otherwise `peel --generate-completion-script zsh` (or `bash`, or `fish`) writes the
  completions for your shell, and `man /Applications/Peel.app/Contents/Resources/man/peel.1` shows the manual page.

## What Peel asks for, and why

<p align="center">
  <img src="readme-assets/peel-home-permissions-and-disk-space.png" width="900" alt="Peel's Home, beside the sidebar with every tool: this Mac's chip, memory, macOS version, and free space, what Peel has moved to the Trash so far, and which permissions are on">
</p>

Peel opens without any of these and does more with each one. Home, in the picture above, shows which ones are on
and takes you straight to the right place in System Settings, or, for the command line, in Peel's Settings.

| Permission | What it lets Peel do |
|---|---|
| Full Disk Access | Look inside the Trash and the private folders where apps keep their data. Without it, Peel can't find everything an app leaves behind. Watch the Trash, the iCloud Drive page, and the list of iPhone and iPad backups need it too, and so does Put Back, which takes things out of the Trash. |
| App Management | Move another developer's app to the Trash. Without it, macOS may refuse to move an app, and Peel then leaves that app's files where they are too. |
| Helper | Move to the Trash, and put back, what sits in folders only an administrator can change, such as an app's leftovers, the caches and logs Space lists for every account, and an installer package's files and receipt, and start, stop, enable, or disable other developers' background items that run as root, and, for an administrator alone, tell who signed the program such an item runs when your account can't open it, so Background Items knows your organization's agents. It answers an administrator, or another account once an administrator approves the action. macOS asks you to approve it once in Login Items & Extensions, and an update of Peel brings its new helper with it. |
| Notifications (optional) | Tell you when your apps have updates, when Homebrew finishes an upgrade or runs into a problem, when your disk is almost full if you turn that warning on, and, with Watch the Trash on, when you move an app to the Trash yourself. While they're off, Settings > General says so under those two switches. |
| Folders macOS asks about | Without Full Disk Access, macOS asks the first time Peel looks in Desktop, Documents, or Downloads for installers, duplicates, what builds left, and what iCloud Drive keeps there, or at your cloud folders to measure them. On macOS 26 it also asks before Peel looks inside another app's data for what it would leave behind; on macOS 27 it refuses without asking, and Peel says which folders it couldn't read. |
| Finder Extension (optional) | Add Uninstall with Peel to the menu you get when you Control-click an app in Finder. |
| Open Peel at Login (optional) | Start Peel when you log in. With Show in Menu Bar or Watch the Trash on, it keeps running after you close its window, so Watch the Trash keeps working. |
| Command-Line Tool (optional) | Use `peel` from anywhere in Terminal. Copy Command on Home, like Settings > General, copies the command that puts it on your path, and Terminal asks for your password when you run it. |

Install the helper from Home, or with Install Helper in Settings > Helper, then allow it in System Settings > General >
Login Items & Extensions. From an account that isn't an administrator, Peel asks for an administrator's name and
password before it installs, repairs, or uninstalls the helper, and macOS may ask again when you allow it. On macOS
27, while macOS has no record of the helper, as before it is first installed, only macOS asks, when you allow it. Once
it works, such an account uses it too: macOS asks for an administrator's name and password once for each action that
needs it. If Home says the helper isn't answering, choose Repair there, or Repair Helper in Settings > Helper. If it
keeps waiting for approval, the questions in [README.md](README.md#frequently-asked-questions) say what to do. On macOS
27.3, once an account that isn't an administrator turns the helper off in Login Items & Extensions, its switch there
shows it on but no longer turns it on from that account: from that account, run `sfltool resetbtm` in Terminal, without
`sudo`, enter an administrator's name and password when macOS asks, then restart. It resets what macOS records for
every app's login and background items.

## Languages

Peel is in English and translated into 17 languages: Romanian, German, French, Spanish, Portuguese (Brazilian),
Italian, Japanese, Chinese (Simplified), Chinese (Traditional), Dutch, Korean, Russian, Polish, Turkish, Swedish,
Czech, and Ukrainian. It uses the first language in your Mac's list that it speaks, and English for any other. Each
translation uses the words macOS itself uses in that language.

To use Peel in a language other than your Mac's, open System Settings > General > Language & Region, click the Add
button under Applications, choose Peel and a language, then click Add. If Peel is open, quit it and open it again.
The `peel` command stays in English, since scripts read it.

## Uninstall Peel

In Settings > General, choose Remove Peel. Peel then:

- moves the link to the `peel` command to the Trash, if you made one with the command Settings gives, through its
  helper when only an administrator can, and has the helper move its own record of what it moved;
- removes its helper and its login item;
- moves itself, the files that are certainly its own, and its folder in Application Support to the Trash, all but
  the Terminal settings zsh and ssh read and anything in it you excluded in Settings. That folder holds History, your
  exclusions, App Folders, and the settings Peel saved when you reset an app, among others;
- deletes from your keychain the key it seals History with, named Peel History, once History is in the Trash;
- ends its Finder extension, takes its icon out of the Dock, clears its settings, and quits.

When the key stays, because History stayed or the keychain kept it, Remove Peel says so, and you can delete it in
Keychain Access.

Remove Peel takes no step, and says so before you choose it, while Peel itself can't move. From a folder this account
can't change, it tells an administrator who can: log in as the account Peel belongs to and choose Remove Peel there,
or, when that account can't either, drag Peel to the Trash in Finder, which asks for an administrator's password. When
the helper went before Peel, Remove Peel lists the helper's folder that stays, with how to remove it in Finder. From
the copy macOS runs while Peel is still marked as downloaded, or from its disk image, move Peel to the Applications
folder, open it there, and choose Remove Peel.

On an account that isn't an administrator, Remove Peel gives the steps that account can take. While the helper is
installed, it goes first: choose Uninstall Helper in Settings > Helper, where an administrator enters a name and
password. Then, where that account can move Peel, as in the Applications folder of its own home folder, choose Remove
Peel. Where it can't, as in the Applications folder every account shares, quit Peel and drag it to the Trash in
Finder, which asks for an administrator too. Finder moves only the app: the files Peel keeps in that account stay, and
so does its login item unless you turn off Open Peel at login first, and the helper's folder in `/private/var/db`,
when it has one, stays for an administrator to remove.

If you dragged Peel to the Trash instead, its helper stays registered, and so does its login item when Open Peel at
login was on: System Settings > General > Login Items & Extensions still lists Peel among the apps with background
activity, and under Open at Login, though macOS doesn't open Peel from the Trash. Put Peel back from the Trash in
Finder, open it, and choose Remove Peel. To take only the login item away, select Peel under Open at Login and click
the Remove button.

After Remove Peel, what Peel changed for you stays as it is: tweaks, Terminal's theme and its options, the shell and
ssh settings, `~/.hushlogin`, Git's settings, the build folders you left out of Time Machine, and the background items
you disabled. Peel leaves the shell and ssh settings in its folder, in `Terminal`, where the line you added to
`~/.zshrc` and the two at the end of `~/.ssh/config` read them. Turn these off first if you want them gone, or
afterward delete those lines and that folder.

If you installed Peel with Homebrew, Settings shows this command in its place, with a button that copies it. Run it
in Terminal: Homebrew takes Peel off its list of what is installed, deletes the app rather than moving it to the
Trash, stops the helper, asking for an administrator's password, deletes the helper's record of what it moved, and
moves Peel's other files to the Trash, its whole folder in Application Support included. The Terminal settings zsh and
ssh read go with that folder, so the line in `~/.zshrc` and the two in `~/.ssh/config` then read nothing: turn those
settings off in Peel first, or delete those lines afterward.

```bash
brew uninstall --zap --cask peel
```

When only an administrator can remove the link to the `peel` command you made with the command Settings gives, and
Peel's helper isn't installed, Remove Peel leaves the link, and Settings says so beforehand. When the helper is
installed but doesn't answer, Remove Peel leaves the link and the helper's record of what it moved, and names both
once it is done. `brew uninstall` removes only the link Homebrew made. Remove a link that stays yourself:

```bash
sudo rm -f /usr/local/bin/peel
```

## Questions

### Why does Peel show a smaller size than Finder?

Peel shows what moving an item to the Trash would free, and Finder shows the space it takes. The two differ when
files share their space: a copy Finder makes on an APFS disk shares its blocks with the original until one of them
changes, and a file can have a second name somewhere else, which keeps it. Peel counts only what would really go. A
virtual machine's disk, such as Docker's, is often a sparse file too: Finder shows the size it can grow to, and Peel
what it takes on the disk now.

### Why does System Settings still list an app I removed?

System Settings > General > Login Items & Extensions shows what macOS records for each app's login and background
items, and Peel can't change that record. While the app is in the Trash, macOS still starts its items from there, so
empty the Trash. A job whose file stays in a `LaunchAgents` or `LaunchDaemons` folder is listed in Background Items,
which says so when no app of the maker that signed its program is installed, and in Orphaned Files once its program is
gone. Restart your Mac, then open System Settings again. If the app still shows, `sudo sfltool resetbtm` resets what
macOS records for every app's login and background items, as Apple's deployment guide describes it, so each app asks
again for what it needs; restart once more after it.

### Why does Peel ask for Full Disk Access?

macOS keeps other apps' data, and the Trash, out of sight of any app without it. Peel works without it, but can't
see everything an app leaves behind. [PRIVACY.md](PRIVACY.md) lists the only times Peel goes online.

### Is Peel really free?

Yes. Peel is free and open source under the GNU General Public License, with no paid edition, no ads, and no
account. If you want to help, Sponsor Peel in the Peel menu, or in the menu of the panel in the menu bar, opens the
page where you can sponsor Peel on GitHub. Peel works the same either way.

### How does Peel update itself?

Choose Check for Updates in the Peel menu or in the menu of Peel's panel in the menu bar, or Install Update in About
Peel when it says a new version is out. While Check for app updates is on, Peel also looks once a day, and the panel
says when it found one. It shows what is new and installs the update only when you choose, once it has checked that
the update is signed as Peel's.

### Where can I read more about something in Peel?

Click the ⓘ next to its name. If it's still not clear,
[open an issue](https://github.com/TuguiDragos/Peel/issues/new/choose): wording that leaves you guessing is a bug
too.
