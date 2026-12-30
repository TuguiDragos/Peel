# Changelog

Every release of Peel is listed here, newest first. The version is the one About Peel shows, and each entry groups
its changes the way [Keep a Changelog](https://keepachangelog.com/) suggests.

## 1.5.0 (not released yet)

### In short

Peel 1.5.0 is the most careful Peel so far, and the calmest to look at. Compared with 1.4.1:

- It recognizes over **twice as many** apps and tools with their own uninstaller: 103, up from 48.
- It protects your work, passwords, and sign-ins in **32% more** locations: 237, up from 179.
- Its logic is **more refined**: more apps were tested, each installed and uninstalled individually.
- It also got **visual refinements**: the look you know, with text and symbols that line up.

You will never see most of this work. It is there for the one day it matters.

If Peel has helped you, please help me too: write
[a short review on GitHub](https://github.com/TuguiDragos/Peel/discussions/new?category=reviews). It means a lot to
me.

Every change is below, in detail.

### Added

#### Menus

- Sponsor Peel, after Check for Updates in the Peel menu and in the menu of the gear button, opens the page on
  GitHub where you can sponsor Peel.
- Peel Help, at the top of the Help menu, opens the guide.
- Hide Sidebar in the View menu, or Control-Command-S, hides the sidebar, and Show Sidebar brings it back.
- Command-0, or Peel in the Window menu, opens the main window again once it is closed.
- Write a Review, at the end of the Help menu, opens a short form on GitHub where you can tell others what you
  think of Peel.
- Command-A, outside a text field, selects every row of the page, as Select All in Edit > Select does, and asks first
  when that takes what Peel does not recommend. It works with any keyboard layout and with Caps Lock on.

#### History

- Deleted by Homebrew, after Not Moved, lists each uninstall and cleanup that Homebrew ran from the Homebrew page,
  with what Homebrew said and, for an uninstall, the package. Nothing there can be put back, and an entry can be
  forgotten like the others.

#### Applications

- Settings > Applications is new, and lets Peel ask less when you uninstall. Turn off the question before a move, and
  Move to Trash moves what is selected right away, resets the privacy permissions of the app, and takes it out of the
  Dock. Turn off the question before an open app quits, and Peel asks the app to quit right away. Turn off the question
  Select All asks, and it selects every row at once. Peel still asks before Force Quit, and still shows what to know
  about an app before it goes, such as a root certificate it leaves trusted. After a move without a question,
  Applications names what went to the Trash, with Undo beside it, also when an app you selected stayed and its page
  comes next. It says that Undo cannot bring back the privacy permissions. Restore Defaults brings the questions back.
- Open the page of an app with everything selected, in Settings > Applications, starts the page of an app, and of
  several apps, with every row selected that you can select, what Peel does not recommend included. It starts off, and
  Peel recommends leaving it off.
- The uninstall of a browser built on Chromium, such as Chrome, lists as Copy of the App the copy of itself it keeps
  while it runs and can leave behind when it is stopped abruptly. It stays unselected while the browser runs, and the
  Shares storage note says that the space the 2 share is free once both have gone.
- More apps are left to the uninstaller or the step their maker documents. The page of each and `peel uninstall` name
  it, link to the instructions of the maker, and move nothing of the app: the apps of Intego X9, LuLu, BlockBlock,
  RansomWhere?, SoundSource and Loopback while the audio driver they share is installed, NTFS for Mac and extFS for
  Mac by Paragon Software, the Appgate client, RealVNC Server, RealVNC Connect installed with its server, Murus while
  its boot scripts are installed, TimeMachineEditor, FUSE-T, Oracle VirtualBox, Adobe Creative Cloud, Little Snitch
  from version 6.6, AWS VPN Client, Synology Drive Client, Okta Verify while Desktop MFA is set up, NTFSTool and
  NTFSTool Pro while their helpers are installed, Chef Workstation, iLok License Manager, AppVolume, Duo Desktop,
  TripMode, NordLayer, VyprVPN, ClamXAV, kDrive, Boom 3D while its audio driver is installed, Sync, AirParrot 3 while
  its drivers are installed, Luna Display while its driver is installed, Dante Controller, Egnyte, Acronis True Image,
  Anka Virtualization, Apogee Control 2, Google Japanese Input, and Webroot SecureAnywhere.
  An app that stays after that step, such as Murus once its boot scripts are gone, can then be moved: its page looks
  again as soon as you come back to Peel.
- While Homebrew may have installed an app that Peel leaves to its maker, the page of the app also names
  `brew uninstall --cask`. That covers the apps Peel already left to their makers, such as Karabiner-Elements and
  Tunnelblick. In place of the step of the maker, the note says to uninstall the app with Homebrew where that removes
  all the step removes: by running that step, as for Oracle VirtualBox, FUSE-T, and GPG Suite, or by itself, as for
  AWS VPN Client and Google Japanese Input. The page of the cask then offers that uninstall. After the step of the
  maker, the page names the command where the steps of Homebrew leave something behind, as for Adobe Creative Cloud.
  That command has `--force` where the step removes a script that Homebrew runs, as for Karabiner-Elements, since
  Homebrew stops when the script is gone.
- Where the step of a maker deletes for good what the app keeps, its page says so first and names the folder. The
  uninstaller of ClamXAV deletes the files it holds in quarantine, that of Laravel Herd the databases of its services,
  and that of Tunnelblick your VPN configurations.
- Wherever Peel gives the step for TimeMachineEditor, it also says that Time Machine, if you set it to back up
  manually as the app asks, backs up only when you ask once the app is gone, and where to choose a backup frequency
  again.
- Jamf Pro, Munki, Outset, Qualys Cloud Agent, Rapid7 Insight Agent, TrendAI Security Agent for Mac, and Forcepoint
  Agent, which an organization manages its Macs with, are left to its IT administrator, as the other such agents are.
- Before XQuartz or AnyDesk goes, its page and `peel uninstall` name what it leaves in `/opt` or `/etc`, with the
  command that removes it. For AnyDesk they say first that `/etc/anydesk` holds the ID and alias AnyDesk gave the Mac,
  which removing that folder deletes for good.
- Before Wireshark goes, while ChmodBPF is on the Mac, its page and `peel uninstall` give the command that runs the
  Uninstall ChmodBPF package inside Wireshark. That package removes ChmodBPF and the access_bpf group it lets capture
  network traffic. Peel names the command only inside a Wireshark its maker signed, with nothing in it changed.
- Uninstalling Reqable says that its root certificate, Reqable Proxy, stays trusted, and how Keychain Access stops
  trusting it.
- MultiMC and ATLauncher keep the games you set up inside the app itself. Blender and Ryujinx do so with everything they
  keep, once you make a folder named `portable` inside them. Before such an app goes, its page, the page of its package,
  and `peel uninstall` say that your data goes to the Trash too, and name the folder to copy first. The Homebrew page
  says it before an uninstall and an upgrade, which delete that data for good.
- Microsoft Excel, Word, PowerPoint, Outlook, and OneNote are checked for updates against the catalog of Microsoft
  AutoUpdate, by the build the app runs. The page of such an app says that Microsoft AutoUpdate installs the update,
  and its button opens Microsoft AutoUpdate while it is on the Mac. For a copy Homebrew installed on a Mac without
  Microsoft AutoUpdate, the page offers the upgrade from Homebrew instead. With neither, the page says that Microsoft
  AutoUpdate is not on this Mac, and its button opens the page where Microsoft says how to update Office for Mac.
  Settings > Privacy and PRIVACY.md name the address of the catalog. When the catalog has a newer version only for some
  Office licenses, which Peel does not read, Peel says that it cannot check the app, and why, rather than that the
  check failed. That is so for Office 2019, which ends at version 16.78.

#### Orphaned Files

- With Full Disk Access, the data a Safari web app kept is listed with its settings once the web app is gone.
- The copy of itself a browser built on Chromium kept while it ran is listed once the browser is gone.
- What TimeMachineEditor leaves once its app is gone names the other way its maker documents,
  `sudo /Library/TimeMachineEditor/tmectl uninstall`, while that tool is on the Mac, here, in Background Items, and in
  Package Receipts.

#### Package Receipts

- The receipt of a product with no app names the way out its maker gives, and leaves every item of the package to it:
  macFUSE, Git Credential Manager, Vagrant, Finch, osquery, OpenZFS on OS X, Flox, Tenable Nessus, Enclave, and
  Homebrew itself. That way is the uninstaller of the maker, the commands of its page, a script its package put on the
  Mac, or `brew uninstall --cask` while Homebrew may have installed the product. A script, or the Homebrew command that
  runs it with `sudo`, is named only while root alone can change that script.
- Where that way out deletes for good what you keep there, as everything in `/nix` for Flox, in `/Library/Nessus` for
  Nessus, in `/etc/enclave` for the script of Enclave, and in `/opt/homebrew/Cellar` for Homebrew, the page says so
  first.

#### Homebrew

- Uninstalling the AnyDesk or XQuartz cask says first what its app leaves in `/etc` or `/opt`, which the uninstall of
  Homebrew does not remove, and the command that does. Uninstalling the Wireshark cask gives first the command that
  removes ChmodBPF, while it is on the Mac.
- Beside the command that uninstalls the cask of a product whose removal deletes for good what you keep there, such
  as Flox with everything in `/nix`, the Homebrew page says so.
- A cask whose uninstall deletes your Python environments for good, as Miniconda, Miniforge, and Anaconda do with the
  ones in their `envs`, names that folder and says how to save the packages of one first. The casks of MAMP and XAMPP
  name the folder your sites are in.
- Before Homebrew uninstalls or upgrades a cask that installed a whole folder in Applications, such as openFrameworks,
  Fiji, or Golly, Peel names what you added to that folder or changed in it since, which Homebrew deletes with it. The
  page of an app in such a folder, the alert once the app has moved, and `peel uninstall` say it too, beside the command
  that has Homebrew delete the folder.

#### Space

- Each area says how much it grew since the last day you opened Space, once that is 50 MB or more, so you can see where
  the room went.
- Logs also reads the `Library/Logs` folder of each group container that does not belong to Apple, as it reads the
  logs in the container of each app.
- Claude Code Conversations shows how much room the transcripts of Claude Code take. Peel only lists them, and How to
  Free It names the setting by which Claude Code deletes old ones itself, `cleanupPeriodDays`.
- nvm Node.js Versions, pyenv Python Versions, and uv Python Versions show how much room the versions each tool keeps
  side by side take. Peel only lists them, with the commands of the tool that list them and uninstall one, to copy.

#### Developer

- Developer lists more models and what their tools download: the Whisper models of Buzz and of goose, the models and
  backends of LocalAI, the models of DiffusionBee, the engines Jan downloaded and what Jan cleans at every reset, and
  the codebase index of Continue. Select Recommended passes by the models, backends, and engines among them.
- It lists more of what coding tools keep: the older releases Codex kept beside the ones it runs, the plugin data of
  Copilot CLI, the agent servers, Copilot server, and Prettier that Zed downloads, the npm cache Zed keeps for the Node
  of the Mac, and the logs of OpenClaw, opencode, Kilo, Devin CLI, the local server of LM Studio, and the remote
  control sessions of Claude Code.
- It lists more of what browsers and the tools that drive them keep: the graphics caches of Edge, Helium, Vivaldi,
  Yandex Browser, and BrowserOS, the web caches of Vesktop and T3 Code, each browser Playwright installed, the Chrome
  builds agent-browser kept beside the one it runs, the browser Camoufox downloads, and the caches of the browser
  profiles Playwright MCP and Chrome DevTools MCP keep, never a profile with its sign-ins.
- It lists more caches, archives, and logs: the traces Instruments leaves in the temporary folder, the archives and
  the build cache of Arduino, the caches of prek, act, giget, and Vite+, the package caches of Mambaforge and of an
  Anaconda in `~/opt`, the community cache of TensorFlow Datasets, the 2 caches the documentation of Steam says to
  delete, and the logs wget writes in your home folder.
- While uv is on the Mac, its page gives the commands of uv that clean its cache, to copy into Terminal. Peel never
  runs them.

#### Build Artifacts

- Build Artifacts finds the `.lake/build` of a Lean project, the `dist` GoReleaser built, which it shows and never
  selects, and what Next.js built beside a `next.config.mts`
- It searches the worktrees the Codex app keeps in `~/.codex/worktrees`, and the worktrees and projects T3 Code keeps in
  `~/.t3`, which it offers as folders to search, and the worktrees Claude Code keeps in the `.claude/worktrees` of a
  repository. Nothing else of a hidden folder is read.
- Until you choose a folder, it also offers `~/dev`, `~/workspace`, and `~/repos` when you have them, each written as
  the disk spells it.

#### Installers and Backups

- An update an app downloaded says which version it holds, and whether the app already installed it, has not installed
  it yet, or is past it. Peel reads that from the update itself, for apps that update with Sparkle, Squirrel,
  electron-updater, or Velopack, and says nothing of a version it cannot read. A search finds the version too.

#### Duplicates

- In Scan Settings, Keep its copies beside a folder keeps every copy in it where it is: such a copy is marked Stays and
  never moved, the other copies of its group can all go, and a folder that is, holds, or sits in it is never moved
  whole. The list on screen follows at once when you turn it on or off.

#### `peel`

- `peel space` lists the areas Space measures, each by an identifier, and `peel space <area>` what one of them holds,
  with why each item it would not move stays. With `--remove`, it moves what the app would suggest of that area. For an
  area Peel only lists, it says who empties it, with the commands of its tool. It also says what it could not read and
  what it left out because it is behind a link, and, when it has nothing to list for an area, why.
- `peel duplicates --keep <folder>` keeps every copy in that folder, as Keep its copies does, and looks in it too.
- The JSON of `peel duplicates` lists under `shared` the copies in /Users/Shared, which Peel never suggests, for
  folders as for files.
- `peel history --homebrew` lists what Homebrew deleted when the app ran it, and its JSON gives each command with what
  Homebrew said.

### Changed

#### Home

- A card at the top shows the one step to take now, with its button and a line that says what to do once the button
  is clicked, in the words macOS shows on your version. It takes the place of the banner that sent you to the rows.
- The card of the permissions Peel asks for reads Recommended, where it read Required: Peel works without them, and
  does more with each one.
- On macOS 27, App Management stands with the optional rows: macOS lets Peel move an app to the Trash without it, and
  only Homebrew needs it, to upgrade an app that another account installed. The row says there is nothing to do until
  then. It no longer reads On after an uninstall, which does not show whether the switch is on, and the alert after a
  removal no longer asks for it.
- On macOS 27.3, the step for Full Disk Access says to add Peel with + when the list does not have it, in Settings too.
  After folders were chosen instead, it says that Peel still cannot look in the Trash.
- Each row says its state in a few words, and a row that is off has a button, the optional rows included. On macOS 26,
  App Management says there is nothing to do until Peel uninstalls an app, or, on an account that is not an
  administrator, that the helper moves its apps. The circled i of a row says why Peel needs that permission.
- When the helper still waits after System Settings was open, Home says to restart your Mac if its switch is on
  already. After a restart it still leads to the switch, and a second card under it gives the command that resets
  what macOS records for background items, with Copy. The first card says that the command also turns on the items
  you turned off.
- After Copy Command, the row of the command line tool says to paste it in Terminal and press Return.
- On macOS 27.3, the row of the Finder extension says that the window it opens lists Peel under File Providers.
- The button for Full Disk Access opens System Settings at the address Apple gives for macOS 13 and later, since
  macOS 27.3 no longer supports the one Peel used before. The alert after a move that needs it opens the same.
- In the narrowest column, a row puts its button under its words when both do not fit, so a name no longer breaks
  inside a word.
- The greeting and the details of your Mac are centered between the sidebar and the cards, at any window size.
- The greeting, the details of your Mac, and the cards sit halfway down the window, counting its title bar, so
  there is as much room above them as below.

#### Menu bar

- The panel shows its figures and what each tool found on two cards with a soft shadow, with no lines between the
  rows and no heading above them.
- The panel grows as wide as a language needs, up to a limit, so no row breaks onto a second line.
- The menu of the gear button lists About Peel first, as the Peel menu does.
- The symbols of the panel take the color of your theme, chosen in System Settings > Appearance, and only
  Peel's mark keeps its orange. The number of updates waiting takes the color of the words around it.
- Open Peel is the first item in the menu of the gear button, where it no longer stands under the cards as a
  button. Each row still opens Peel at its tool.

#### Menus

- About Peel stands alone at the top of the Peel menu, and Check for Updates comes after Settings.
- The View menu no longer shows Enter Full Screen, which was always dimmed, since the windows of Peel never go full
  screen.
- The Window menu no longer lists About Peel.
- In the Edit menu, Select sits in a group of its own.
- Report an Issue, in the Help menu, opens a shorter form of 4 fields: what happened, screenshots or logs, and the
  versions of Peel and macOS. Peel fills in the versions and, under the place where you write what happened, a
  table in fixed words of what it read on the Mac and how Peel is set, with no path or name in it. PRIVACY.md names
  each row, and you can change all of it before you send the issue.

#### Updates

- Peel updates itself with Sparkle 2.11.0, a release that closes two security gaps, and refuses an update that is an
  installer package. Every update of Peel is a disk image with the app in it.

#### Tweaks

- Automatically hide and show the Dock and the two switches that depend on it have a box of their own.
- The screenshot name saves when you leave its field or press Return, and Escape puts back the saved name.

#### Terminal

- Themes shows the themes as cards you turn with the mouse, the trackpad, or the arrow keys.
- Themes says when Terminal still opens with a Peel theme while new windows use another profile. Once you choose
  another profile in Terminal or delete the theme there, it also says what Put Back does.
- In Tools, each tool has its circled i before its name and says Installed right after it.
- In Shell and SSH, the line about the settings file has its circled i first and its check after the words, and
  Ask zsh sits on the middle of that line and the one under it.

#### History

- Edit > Select and Command-A act where the keyboard focus is: in the list of removals they check removals, and in the
  page of a removal they select its items, as Select All in its Items heading does.
- The list of removals has no lines between its rows, and a little more room between them.
- A removal that something has left the Trash from shows the crossed-out Trash on the corner of its symbol.
- On the page of a removal, an item no longer has a Trash symbol before it or a line under it saying whether it
  is in the Trash. An item that can no longer be put back shows why in the symbol in place of its checkbox, and a
  click on it says it.

#### Settings

- The commands that put the peel command on the path and remove it again sit in a block with a Copy button.
- While Peel removes itself, Removing Peel… stands beside the Remove Peel button.
- With Watch the Trash on, Peel keeps running after you close its window even when it does not show in the menu bar,
  and then stays in the Dock, where you can quit it. With both off, it quits when you close its window, as before.
- On macOS 27, an account that is not an administrator installs the helper for the first time with one password: macOS
  asks for an administrator's name and password when the helper is allowed, and Peel no longer asks before. A repair,
  an uninstall, and an install macOS remembers an approval for still ask first, and a helper macOS lets run without
  asking stays only once an administrator approves.
- Settings > Helper, and every page that needs the helper, say the step the helper asks for in the words of Home, with
  the same button, and call a helper that waits Waiting to be allowed. On a page, a command to copy stands in a box of
  its own under the note.
- Once a newer Peel has run its helper on your Mac, the helper of an older copy moves nothing and puts nothing back. An
  update keeps what the helper before it wrote down, so Put Back still works for what that one moved. The guide says how
  to use an older Peel with its helper all the same, and which small file Remove Peel leaves for this.
- Remove Peel ends by naming the lines of your shell startup files that still name Peel, such as the line that runs
  its command, as any other removal does. Peel changes none of those files.
- Privacy says what Peel sends in four short rows, each under its own name, as it lists the hosts Peel can contact.
- Background Items, Extensions, and Plug-ins are in the sidebar from the start, in the System group, which starts
  closed. They started turned off in General > Sidebar. A tool you turned on or off stays so, and so does a group you
  opened or closed.

#### Applications

- After a reset, Show in Finder and Put Settings Back sit at the foot of the sheet, beside Done, where Tab reaches them.
- On an app's page, and on the page of several apps, an item inside another one on the list shows its whole path on
  one line, as every other row does, and its note still says that moving the folder around it moves it too.
- Move to Trash on an app's page, or on the page of several apps, asks in one alert that holds Reset privacy
  permissions and Remove from the Dock, so the two options no longer sit on the page. Both are selected, so
  uninstalling an app now also resets its privacy permissions unless you deselect that option.
- The alert grows as wide as a language needs, so its title and each option stay on one line. It grows a little
  more when that takes up a last line of a word or two of its message, so the message no longer ends in a word
  left alone.
- The end of an app's page is one table, More About, with a row for the kinds of files and links the app opens by
  default and a row for the packages that installed it. Each row opens in place with its arrow, starts closed,
  and shows the apps that would take over with their own icons.
- In the list, an app that no page of Peel moves can no longer be selected to remove with others: Peel itself, an
  app its maker's or your organization's uninstaller removes, an app with a system extension macOS installed, and an
  app macOS keeps. Its own page still says how it is removed.
- The list keeps one chosen row, as every other list of Peel does, so Command-A, a drag, and a click with Command or
  Shift held no longer choose more. Select the checkboxes of several apps to remove them together. Space selects the
  checkbox of the chosen app, and the arrow keys go on from it.
- Several apps dropped on Peel at once come with their checkboxes selected, and the page beside the list still says
  which of them stay.
- The page of several apps no longer names every app under its title, since the list beside it shows them. Under
  the title, a badge for Files They Leave Behind and one for Review Before Removing say how many items each list
  holds, and scroll down to it.
- On an app's page, the panel of an update that waits keeps all of it on the line of the version: Release Notes,
  which opens the notes in a popover, and the link to the app's homepage or website. An update that came with no
  notes says so on that line, and the panel no longer shows the first lines of the notes. A message under the
  version that is too long for one line puts each sentence on a line of its own, and a sentence too long for its line
  breaks at a comma. The button stays beside the words whenever that makes the panel shorter, and when it goes under
  them the words stay beside the arrow.
- Under Commands to Run, on an app's page and on the page of several apps, each command stands alone on the line under
  its sentence, with Copy beside it, so the sentence no longer repeats the command.
- An app shown to Peel from outside the app folders, by a link, Finder, or the Dock, is checked for updates only when
  you ask, with Rescan or on its page.
- In the question Move to Trash asks, the help of Remove from the Dock says that the Dock restarts, which brings
  minimized windows back onto the screen, and so do the guide and the plan `peel uninstall` prints.
- The list keeps the order you chose in Sort and Filter when Peel opens again.
- A reset offers the settings and caches in the container of an app that keeps what exists only on this Mac in one
  folder there, such as MacWhisper, and still leaves that folder alone.
- On the page of an app and on the page of several apps, an app already in the Trash says how to reset its privacy
  permissions: put the app back and uninstall it with Peel. It says so only where that uninstall would reset them.

#### Orphaned Files

- Each group in the list has a checkbox, which selects what Peel recommends of the group, or deselects the group
  once all of that is selected. The checkbox of a group Peel is unsure of asks first, as Select All does.
- The line under each group that said why Peel lists it is gone. A group Peel is unsure of has a warning sign
  before its name instead, which says why under the pointer, and the page of every group still says it in full.
- Groups are listed from the largest down, those Peel is unsure of last, and `peel orphans` lists them in the same
  order.
- The bar at the foot of the page counts what the checkboxes selected before you choose a group, so neither a
  checkbox nor the Select menu in the toolbar opens a group anymore.
- From the account's own cache folder in /private/var/folders, Orphaned Files lists only what came with an app Peel
  saw go, as from the temporary folder, since every program writes there.

#### Homebrew

- On a package's page, the words that say why an upgrade or an uninstall goes to Terminal put each sentence on a
  line of its own when they are too long for one line, and a sentence too long for its line breaks at a comma.
- When the Homebrew chosen in Settings is outside the place Homebrew installs itself, the updates no longer each say
  Needs Terminal, since the note above them says that every upgrade and uninstall goes there.
- On a package's page, why Uninstall or Upgrade is off, and what is under way, stands on the line of the buttons,
  right before the button it is about.
- Upgrade All and Forget All are in the File menu too, as Upgrade All Packages and Forget All Casks Not Found on This
  Mac, where the keyboard reaches them.

#### Space

- Under the disk's bar, what macOS clears when it needs the room, the AI models and datasets Developer lists, and on
  macOS 27 what Apple Intelligence may keep are rows with their figure at the end, as the areas under them have, and
  what each means is in its circled i.
- The note about developer tools on an area page shows the usual note symbol instead of a hammer.
- An area macOS keeps closed until Peel has Full Disk Access reads Unknown at the end of its row, as any size Peel
  does not know, where it said Needs Full Disk Access. The note above the list says why, and the area's page offers to
  turn it on.
- When a folder of an area runs out of time, Space asks once more 30 seconds later, without the page turning busy,
  so the size shows without a Rescan.

#### Developer

- Each format of the pnpm store, such as `v3` or `v10`, is a row of its own with its size, wherever the store is, and
  none is recommended, since Peel cannot tell which pnpm still reads it.

#### Installers and Backups

- Open Storage Settings, on the page of iPhone and iPad Backups, is in the File menu too, where the keyboard reaches it.
- Select Recommended passes by an update its app has not installed yet, since the app would download it again. An update
  already installed, or older than the app you have, can move while the app is open.
- Downloaded Updates says plainly that some apps keep their last update even after they install it, so that the next one
  downloads only what changed.

#### iCloud Drive

- The checkbox of a folder Peel recommends none of asks first, as Select All does, instead of being dimmed.

#### Every page

- A row that can never be selected shows, where its checkbox would be, the symbol of why, and a click on it says why
  in a note under it: a lock for a file only the Peel helper can move, a raised hand for what Peel leaves alone, what
  your exclusions keep, and an app that no page of Peel moves, and in History the crossed-out Trash for what has left
  the Trash. A row's badge keeps the words, beside its path, which is cut in the middle while it keeps room to be
  read. The copy Duplicates keeps has its checkbox, not dimmed, and a click on it says why.
- A notice whose buttons do not fit beside its words centers its title and its buttons.
- What stands at either end of a row of two or more lines, such as its checkbox, its symbol, its size, its kind, a
  badge, or a button, sits on the middle of the row.
- Every list and table draws a fainter line between its rows, Plug-ins and Homebrew included, and every list leaves
  as much room between its rows as History.
- The line under the heading a list opens with is one line, the same from end to end.
- Update available, on the page of an app or of a Homebrew package and in Homebrew's list, and the cloud of a copy
  that syncs, in Duplicates, take the color of your theme, as the rest of Peel does, where they were always blue.
- A notice on a page laid out in grouped sections, such as the page of a background item, of a Homebrew package, or of a
  plug-in, the Terminal tab of Terminal, or Settings > Exclusions, stands in the box of its section, with no second box
  of its own inside it.
- On the page of several apps, of a kind of installer, of a developer tool, and of a removal in History, the number
  of items stands beside the title, on the middle of its capitals, or under it when the title leaves no room.
- A page that needs more than half a second to read what it lists for the first time shows the list as it looked the
  last time, every word a gray bar under a passing light, in place of the big spinner. What it finds takes the place of
  the bars at once, so nothing beside or under them moves, and a quicker page shows only what it found. A page that
  listed nothing the last time shows a bar across its middle instead, as Duplicates does, with how many items it has
  looked at, and so does a scan waiting for the answer to a question of macOS, which it says under the bar. The editor
  of a launch agent shows the bar when its file takes that long to open.
- Rescan turns into Stop as you press it, and the list keeps its colors until the scan answers, where it went gray.
- A search field finds an item when every word you type is in it, in any order, so "visual code" finds Visual Studio
  Code.
- A path, a name, or an identifier shows its tooltip only where it is cut short, as in the tables of macOS. Elsewhere
  the tooltip repeated what you were reading, over the rows under it.

#### `peel`

- `peel orphans`, `peel caches`, `peel projects`, and `peel duplicates` take `--json` with `--remove`, beside `--yes` or
  `--dry-run`, and report each item and why it stays, what moved, and what failed and why, as `peel uninstall --json`
  does. They refused it.
- `peel updates` leaves out web apps, which update with their site, as Applications does.
- The JSON of `peel orphans` lists the places a link leaves out under `keptElsewhere`, and where each link leads under
  `keptElsewhereLinks`. Beside the step of a maker, it gives the macOS setting that maker asked you to change as
  `changedSetting`, the command that takes the product off the list of Homebrew as `thenTakingOffHomebrew`, and
  whether the step is the uninstall command of Homebrew as `removedByHomebrew`.
- `peel` says of a folder of model weights that a model you made or imported may exist only on this Mac, as the app
  does.
- `peel uninstall` and `peel leftovers` name the uninstaller the maker put in or beside the app, as the page of the
  app offers it, and advise running it first, unless the app is excluded. Their JSON gives the path as
  `uninstallerOnThisMac`.
- The JSON of `peel uninstall` and `peel leftovers` gives under `dataInsideTheApp` the folder inside the app that holds
  your data.
- The JSON of `peel uninstall` lists under `jobsNotStarted` each background job it stopped for the move that did not
  start again, with what launchd answered.

### Fixed

#### Home

- The name of a permission no longer grows under the pointer.
- Reopen Peel shows once System Settings has come to the front since Peel opened, for anything but what Peel opened it
  for, such as to allow the helper. With System Settings in front as Peel opened, it showed from the first second. On
  Home, Full Disk Access keeps its button to System Settings beside it.
- On macOS 27, Peel no longer offers Reopen Peel for Full Disk Access, nor says that access reaches only an app opened
  after it: macOS 27 gives the access to Peel while it runs.
- The App Management row offers to open System Settings only once macOS refuses something for want of it, since Peel
  cannot see that switch before then.
- After macOS refuses to move an app for want of App Management, or on macOS 27 to let Homebrew change one, Home names
  that app, with the day behind the circled i of the row, instead of asking at every launch to check System Settings. A
  refused move counts as App Management only for an app another team signs, on Home, in the alert after a removal, and
  in `peel uninstall`.
- Home no longer slides into place when Peel opens, at the moment the window learns its title bar.
- While macOS does not answer whether the Finder extension, the helper, or Open Peel at Login is on, only that row says
  Checking, and Home reads it again once macOS answers. Every row stayed at Checking, and Rescan never ended.
- Peel does not offer to install the helper while macOS does not say whether another copy of Peel installed it, and an
  install stops when another copy has installed it since. No answer read as no other copy, and a second install keeps
  the helper from starting.

#### Menu bar

- In the panel, each total stands on the baseline of its label.
- With a sheet open in the main window, such as Reset, Updates waiting in the panel no longer changes the page under
  it, which closed the sheet. Applications opens once the sheet is closed, and so does a click on the notification of
  several updates.
- With Check for app updates off, the menu bar shows no count of updates, and the panel no Updates waiting.

#### Menus

- Edit > Select is never an empty menu: on a page with no rows to select, or under a sheet, Select All and Deselect All
  are there and off, since macOS 27 kept the menu itself on.

#### Finder

- Uninstall with Peel is no longer offered for Safari, which macOS protects, since nothing moves from there.
- Nor is it offered for an app on a network share, where macOS keeps no Trash, unless your home folder is there.
- Uninstall with Peel stays in the menu of Finder while a network disk does not answer. The extension that puts it there
  waited on that disk.

#### Tweaks

- A tweak whose settings file is locked says that macOS refused the change, and its switch goes back. It showed on,
  while nothing reached the disk.
- With one setting changed, the question of Turn All Off says that it goes back to how it was before Peel, where it
  spoke of several.
- The circled i of a setting that restarts the Dock says that this brings minimized windows back onto the screen.
- Turning off Only apps that are running brings back the apps, folders, and files you keep in the Dock, however soon you
  turn it off. The Dock forgets them while it is on. When it was turned off outside Peel, they come back once you open
  Tweaks. The icon of an app you uninstalled meanwhile comes back once History puts the app back.
- The note of Only apps that are running says that what you keep in the Dock comes back only while Peel can bring it
  back. It promised that too where the switch had been turned on outside Peel, and Peel held nothing.
- The name for screenshots refuses a line break, a tab, or another control character, which went into the names of the
  files.

#### Terminal

- In Themes, Put Back gives Terminal the profile it starts with, Clear Dark, when you have deleted the one it used
  before. Terminal then opened with any other profile, such as Grass.
- In Shell, the prompt preview no longer looks washed out in light mode.
- In Shell, only zsh itself says that it reads the settings. Ask zsh now asks it, and until then the tab says that the
  line for Peel is in `~/.zshrc`. A line zsh never gets to, such as one after a `return` or in a function nothing calls,
  showed as read, and one in a file your `~/.zshrc` loads showed as missing.
- When Ask zsh cannot learn which prompt zsh shows, since a startup file goes on to another program such as tmux, the
  Shell tab says so. It said nothing, or asked you to press Ask zsh again.
- In Git, a setting kept only in `~/.config/git/config` shows on, as Git applies it. Its switch showed off.
- Before zsh is asked, the Shell tab names a line after the one for Peel that runs other code, such as the line Starship
  gives, since it can set its own prompt, and points to Ask zsh.
- In Shell, Peel follows the files your startup files load. When `~/.zshenv` loads the one that sets `ZDOTDIR`, as with
  home-manager, the tab names the `.zshrc` zsh reads. It named `~/.zshrc`, where the line for Peel did nothing. After an
  uninstall, the lines that still name what moved are looked for in those files too.
- When `/etc/zshenv` sets `ZDOTDIR`, the Shell tab names the `.zshrc` zsh reads, and the Terminal tab names the
  `.zshenv` zsh reads for the line that stops “Restored session”. Both named the ones in your home folder.
- A very long line in a shell startup file no longer holds the Terminal page or the end of an uninstall for minutes.
- In Shell, the completion system Peel starts no longer asks in every new window about a folder of completions other
  accounts can write: it leaves the folder out, as `compinit -i` does.

#### History

- Peel no longer quits as History opens when an entry about Homebrew is in its file twice, as another program may
  write it. The entry is listed once.
- When Peel kept aside its record of a removal under way, which it could not read, History and `peel history` go on
  saying that a removal may be missing. Later they called that file a copy of History, and said that History had started
  again. They now also name a folder or a link that Peel found in the place of its file.
- In Not Moved, every item that is still there has Show in Finder on its row. It was missing at times.
- Forgetting one item on a disk that is not connected says that History stops listing it, where it spoke of several.
- When the helper moved an item after Peel stopped waiting for its answer, Not Moved no longer counts it once History
  has the move, and its words say that what stayed where it was can be moved again.
- An exclusion saved while Peel is in front, as by `peel exclusions add`, or while a removal runs, leaves alone what
  has not moved yet and keeps Put Back out of that place.
- When Peel cannot check the record of an item, Put Back asks before it takes the item into Desktop, Documents,
  Downloads, iCloud Drive, or the container of another app. It now also asks when a link on the path leads there, and
  your yes counts only for the places the question names.
- Peel reads the key that seals History from your login keychain alone, and macOS no longer asks for your password in
  the name of Peel over a key another program or another copy of Peel made. History goes on without the seal then, and
  Put Back asks before it takes an item into one of those places.
- Put Back asks the same about any item when a link put on its path since the move leads into one of those places, and
  Undo leaves such an item in the Trash. The question now says what to decide by: whether the item was there before.
- When you move something else while Undo still puts back the removal before it, the next Undo is for what moved last.
  It was for the earlier removal when some of that stayed in the Trash.
- Putting back thousands of items the Peel helper moved takes seconds, as the move did. The helper read and wrote its
  whole record once for every item, so it took minutes and slowed down with each item.
- When macOS keeps an item in the Trash because Full Disk Access is off, Put Back says so, and the alert opens System
  Settings. It said the item needed administrator access. Without Full Disk Access, macOS lets an app take out of the
  Trash only what that app moved there. `peel restore` says so before it asks.
- `peel restore` says before it asks that an app another account owns, such as one from the App Store, goes back only
  with the Peel app. It said so only after it tried.
- When the helper stops answering during a Put Back, what is already back counts as put back, and what is left stays in
  the Trash, with the reason, to put back again. Peel said that an item already back had not gone back, and waited up
  to two minutes for each of the others.
- When the helper cannot start, what you asked of it no longer happens later on its own. macOS kept the request, and
  the helper served it once it could start: it put items back, or moved them to the Trash, long after Peel had said that
  they stayed where they were.
- When a background job does not start again after a Put Back, a reason that comes from Peel is in your language. It was
  in English.

#### Settings

- On a standard account, the line that runs `peel` goes in the file your shell reads: the `.zshrc` in the folder
  `ZDOTDIR` names, or, for bash, the first of `~/.bash_profile`, `~/.bash_login`, and `~/.profile` that is there. It also
  follows the shell chosen in the settings of Terminal.
- In Exclusions, an app's identifier stands on the baseline of its name.
- The buttons of Saved Settings stay off while a copy is put back or moved, also after you leave the tab and come back.
- A setting a configuration profile sets, such as Check for app updates, says Locked by a profile and can no longer be
  changed there. It looked as if it could.
- While Only apps that are running is on, the question before Remove Peel says to turn it off first, since Peel holds
  what you keep in the Dock until then. Settings says the same where Homebrew installed Peel.
- Once Remove Peel has moved Peel to the Trash, its last alert says to drag what stayed to the Trash in Finder, where it
  sent you to Home, to Settings, or to try again.
- With the folder of Peel in Application Support excluded, the question before Remove Peel says that the folder stays,
  and its last alert names the folder once, where it promised the folder would go and then listed every file in it.
- Saved Settings says what macOS answered when it cannot read the folder of saved copies, as History and the exclusions
  say theirs.
- A copy of Peel signed otherwise, such as one built from source, says the helper was installed by another copy of Peel
  and offers no Install Helper that would fail, on Home as in Settings.
- Something you excluded on a network disk that stopped answering no longer keeps Peel, or the `peel` command, from
  reading your exclusions. Peel waits for that disk for a few seconds, reads the rest of the list meanwhile, and goes on
  leaving alone what you excluded on it.
- Peel opens while a folder chosen in General > App Folders is on a network disk that stopped answering. That folder
  stays on the list, where it can be taken off, and is said as not read, and the other folders are still watched for
  apps that arrive or leave.
- App Folders says that no folder is on its list yet only while that is so. It also said it above the folders Peel no
  longer looks in, when the list held only those.
- Where only Finder can move Peel, Remove Peel gives an administrator the steps, as it gives them to any other account:
  uninstall the helper, quit Peel, and drag it to the Trash. It said only what stays behind.
- From a copy of Peel inside another app, Remove Peel says to move it to the Applications folder first. It sent you to
  an administrator, who could not remove it either.
- Remove Peel says under its button, before any question, that Peel is on your list of exclusions, locked in Finder, or
  moved since it opened, with the step for each. It asked first and said it could not only afterward.
- While Remove Peel waits for Peel to read your apps or your exclusions, or for a change of the helper to end, it says so
  under its button, which stood dim without a word.
- Settings knows at once whether Homebrew installed this copy of Peel, and shows the command that removes it. It waited
  for Homebrew with Remove Peel off, for as long as Homebrew did not answer or had to update first.
- A copy of Peel that a second Homebrew installed, or that Homebrew put in a folder of your choice with `--appdir`, is
  removed with the command of that Homebrew. Settings offered Remove Peel, and Homebrew went on listing Peel after it.
- The question before Remove Peel names each file of Peel your exclusions keep, such as its settings or its cache, and
  its last alert names them again. It said that they go, and left them there without a word.
- While Peel removes itself, nothing else in its windows answers. Install Helper or Open Peel at login, chosen in those
  seconds, stayed set for a Peel that was in the Trash.
- Remove Peel asks macOS about the helper again right before Peel moves, and leaves Peel in its place when the helper is
  back, such as when another account installed it meanwhile.
- For a copy of Peel that Homebrew installed, the note beside Remove Peel says that Homebrew leaves the key named Peel
  History in your keychain, and where to delete it.
- When Remove Peel cannot finish and Peel stays, Peel opens at login again if it did before, and says when the link to the
  `peel` command is already in the Trash. Both were gone without a word.
- Remove Peel leaves no settings file behind when you choose a tab in Settings, or change anything else, while it
  runs.
- Remove Peel deletes the Peel History key from your keychain. It used to stay, because macOS lets an app delete its
  keychain item only while the app is in its place; when Peel or History stays, the key stays too.
- An Intel Homebrew chosen in General > Homebrew is taken for the usual one, so its upgrades and uninstalls no longer
  go to Terminal.
- Put Back in Saved Settings leaves the settings of an app excluded meanwhile.
- Installing, repairing, or uninstalling the helper, Open Peel at login, and Remove Peel no longer wait for macOS
  without end. After 10 seconds with no answer, the row says Checking until the answer comes, and Remove Peel leaves
  Peel in its place while macOS does not say that the helper is gone.
- The Peel helper reads from its own signature which team and build to serve only once macOS has checked that its file
  is the code that runs, and does not start otherwise.
- When Peel stays after Remove Peel already sent the record of its helper to the Trash, the alert says that what the
  helper moved can be dragged out of the Trash in Finder. It asked for that record to be put back, and once it was, the
  helper moved nothing at all.

#### Applications

- What you deselect on the page of several apps stays deselected when you select or deselect another app in the list,
  look at another page, or one of the apps updates. Peel made the page again then with its own suggestion, so the next
  move could take a file you had kept. What you change on the page of one app also holds once you select a second.
- When the Peel helper stops answering for a moment, an app that needs it comes back as you had left it: what you
  deselected stays deselected, and an app you chose to keep stays out. Peel put its own suggestion back over both.
- A removal that had an app quit first goes on when a link, a Shortcut, a notification, or Uninstall with Peel in Finder
  asks for another page meanwhile. That page opened as soon as the app had quit, and Peel asked nothing, moved nothing,
  and said nothing. It now opens once you have answered, or the move has begun. The same holds in Package Receipts.
- After an upgrade with Homebrew from the page of an app, the version beside its name says that it worked. The page also
  said Now on and that version under its buttons, until you quit Peel. An upgrade that leaves the version as it was,
  fails, or is stopped is still told there.
- An app stays in the list, and its page stays open, while Homebrew upgrades it. When the new version took more than a
  moment to come, the app left the list until then, and its page closed without saying how the upgrade ended. Move to
  Trash waits until the upgrade has ended, since a move halfway left neither version in place.
- The page of an app ends its search when something in your Library, such as a folder of audio plug-ins, is on a
  network disk that stopped answering, through a link or because the disk is mounted there, and lists what it could not
  read. The search never ended.
- The list of apps appears even while Spotlight does not answer, as can happen when a network disk stopped answering.
  Each app then shows its version in place of the day it was last opened. The list never loaded, and neither did the
  pages that read it, such as Orphaned Files.
- On the page of several apps, a file you select of an app you keep stays selected when Peel scans the page again.
- An app that opens at login through a launch agent of its own is asked to quit before an uninstall, as any open app
  is, so it can save what is open. Peel used to stop it with its launch job, without asking. `peel uninstall` asks you
  to quit it first too.
- An app whose launch agent keeps another program of the app running can be uninstalled. Peel asked you to quit that
  program, and the agent started it again, as with OpenLogi.
- When an uninstall stops a background job of an app so the app can move, and the job does not start again though its
  file stays, the alert and `peel uninstall` name the job, with what launchd answered or how to start it. It stayed
  stopped without a word.
- The icon of an app you uninstalled stays out of the Dock, and the icon of an app History puts back stays in it. As
  it restarted, the Dock could save its icons over the change Peel had just made, and 2 uninstalls at once could undo
  each other.
- Peel no longer quits on its own some time after the page of an app, of several apps, or of a package has closed.
  On the macOS 27.4 beta it could, after an uninstall, at a later command from the menus.
- The button that opens an app from the box of its update no longer asks macOS whether Peel may modify that app,
  which could make macOS say that Peel was prevented from modifying apps.
- An app and a clone of it on the same disk, such as the copy of itself Chrome keeps while it runs, count the space
  they share once when both go: on the page, in the question, in `peel uninstall`, and in History. Peel said Zero kB for
  each and left that space out of the total, about 750 MB for Chrome. In the list of apps, on the row of the app, in
  Intel Software, and in `peel leftovers`, the copy an app keeps of itself counts with the app, so Chrome no longer
  reads Zero kB while it is open. Any other row still says what moving it alone frees.
- When Google Chrome goes, what belongs to the updater Google installs once for all its apps stays unselected, and the
  row says why: it keeps the others up to date, and removes itself once the last of them has gone. Peel selected its
  job and its caches, so another Google app, such as Google Japanese Input, was no longer updated. A reset of Chrome
  leaves the updater alone too.
- On macOS 27, Peel moves an app of another developer itself after macOS once kept it from changing one, as during an
  upgrade with Homebrew. From then on, the page of every such app said that it needs administrator access and waited for
  the helper.
- The question for several apps also says how many of the files you selected go without their app, because the app stays
  or is in the Trash already. It counted only the files of the apps that go, so it could say 3 files and move 8.
- The question before an uninstall no longer grows past the edge of the screen with the notes of the apps you chose,
  which took its buttons out of reach. For several apps it says in a few lines what stays, what goes without its app,
  and how many apps have steps for you. Their page gives each app its steps, under What to Know Before They Go and
  Commands to Run. For one app, the question points to the commands its page already gives to copy.
- An app already in the Trash that this account cannot change, such as one from the App Store, no longer keeps what it
  left behind. Without the helper, or in the Trash of another disk, its page said that the app stays on this Mac and
  selected nothing, and `peel uninstall` refused.
- On an app's page, a badge on the line of its identifier and version, such as the one about update checks, sits on
  the middle of their capitals.
- An app whose record of being opened is dated later than now, as when the clock was set ahead, no longer reads
  Opened in 10 months: it shows its version and never counts as unused.
- The badges that scroll to Files They Leave Behind and Review Before Removing bring the list's heading to the top
  with its first rows under it, where the first row stayed hidden under the heading.
- An update check, a check by Homebrew, or a look for release notes dated later than now, as when the clock was set
  ahead, no longer keeps Peel from asking again or makes an old answer read as up to date, and an app that loses
  its signature then is still reported.
- Peel reads the release notes of an update once, as they come, in a time that grows only with their length. HTML with
  many font tags left open kept a processor busy for up to a minute and took over a gigabyte of memory, at each check
  of that app and each time its page opened. A list nested very deep no longer runs out of the page.
- Release notes show where Peel found none to show, as in the notes of Quicken, whose page starts the way an XML file
  does. Words after a text field are no longer lost, and the cells of a table, a summary, and a centered line no longer
  run into the words beside them.
- When Homebrew finds an update and its notes are on a web page Peel cannot show, such as a release page on GitHub,
  Release Notes opens that page. The panel said No release notes.
- An app that updates itself and that Homebrew installed with a package, as it installs Microsoft Office and Zoom, is
  no longer reported up to date whatever its version. Homebrew never compares such a cask, so Peel asks the source of
  the app itself, and says that it cannot check when there is none. `peel updates` says the same.
- An app Homebrew did not install no longer takes the version and the page of another product whose app has the same
  name. Quiet, the Markdown editor, was said to have an update of Quiet, the messenger. A cask that names nothing of its
  app but the file no longer answers. When nothing else can, the page of the app says that Peel cannot check it.
- Discord, whose app in the Applications folder only opens the one it keeps up to date in your Library, shows the
  version it runs, so it no longer waits under Updates Available for a version it already has. The same goes for Discord
  PTB and Discord Canary.
- Moving two copies of an app together no longer resets the privacy permissions they share when one of the
  copies stays, such as a locked one. Copies that go together are reset once.
- On a Mac too busy to read the apps that come with macOS in time, Peel went on with only some of them until it
  quit, so a folder Apple names after one of its apps, such as `Application Support/Music`, could be selected for
  another maker's app of the same name. Peel now reads them all, however long that takes.
- Opened from Finder or a link before Peel has read Homebrew, the page of an app Homebrew installed waits for what
  Homebrew says of the app and lists its files once. It showed a total without them, then another once Homebrew
  answered.
- The question before an uninstall says which folder of the app or its maker the move leaves empty and takes too, or how
  many for several apps, and History counts them with the rest.
- On the page of an app whose system extension has the name of the app, the note about it names the app once, where it
  said that LuLu came with LuLu.
- The page of an app that the uninstaller of its maker removes, such as OpenSC Notify, lists under Commands to Run what
  that uninstaller leaves in the system and the command that removes it, as `peel uninstall` says.
- Where Homebrew installed a product its maker removes in a way of its own, such as Git Credential Manager, the command
  of Homebrew is given only for a `brew` that Peel would run itself. Otherwise the step of the maker is given, as when
  that `brew` is no longer there.
- While an app stays, as one macOS keeps or one that needs the helper while it is not there, its own files sit under
  Found with the App, which says why Peel recommends none of them, rather than under Recommended.
- What an app leaves in `/etc` or `/opt`, a command to run before it goes, and its root certificate are no longer named
  while another copy of the app stays on this Mac, which still uses them. For an old copy of AnyDesk in Downloads, Peel
  gave the command that deletes the ID of the AnyDesk you keep. They are named only for an app its maker signed, on its
  page, in Package Receipts, and by `peel uninstall`.
- The command that runs the uninstaller of Mullvad VPN, a script inside the app, is given only while Mullvad signed the
  app and nothing in it has changed since. Otherwise Peel says what Mullvad VPN does once it moves, and gives no command.
- Several apps dropped together on the Dock icon of Peel, or opened with Open With, open together on one page, not only
  the first of them.
- When several `peel://` links wait for Peel, as while it asks a question, Peel then shows the app of the last one and
  leaves your checkboxes as they are. It selected all their apps in place of the ones you had selected, which it now does
  only for apps you drop on it or open with it.
- The note of each row on the page of an app that carries a system extension says the system extension, so one with the
  name of its app, as LuLu's, no longer reads as macOS removing the app.
- When Peel could read no folder of apps, the list says which folders it did not read once, in its own message with
  its buttons, where a note above No Apps Found said the same.
- When you uninstall the Claude app, Zed, or Warp, the conversations they keep only on this Mac stay unselected, and so
  do the data folder of a code editor built on VS Code while it holds its agent's chat sessions, and `~/.cursor` while
  it holds the keys of the editor's MCP servers. They were selected.
- An app a link, Finder, or a drop asks for, on a network disk that stopped answering, is said to be on a disk that
  did not answer in time, and the window does not wait for it.
- Uninstalling IDrive says that its own uninstaller opens once it leaves the Applications folder, and leaves to it the
  launch daemons and helper tools it removes.
- Uninstalling Raycast no longer selects its folder in Application Support, which holds its clipboard history, and its
  notes and AI chats while Cloud Sync is off.
- A round of update checks writes the answers that came together, twice a second, so a first round over hundreds of
  apps no longer keeps Peel busy drawing the list again for each.
- An update feed whose name does not resolve, or whose server refuses the connection, is shown as a failed check at
  once, with the reason, here and in `peel updates`, instead of being waited on for 30 seconds and taken for a Mac
  with no network.
- A reset no longer offers a folder of a container that holds backups or a virtual machine, nor anything in a
  container where an app may keep what exists only on this Mac anywhere inside it, as BBEdit does, and it no longer
  asks for Full Disk Access to look inside such a container. The sheet lists that container and says why it stays.
- The Reset sheet says when Peel found no settings of the app. It showed only the choice about privacy permissions.
  When macOS did not let Peel read a place of an app of Apple, the sheet says so, where it said that it found nothing.
- Without Full Disk Access, the container of a sandboxed app, such as one from the App Store, says that macOS kept Peel
  from looking inside, here and in Orphaned Files. It said that the documents of the app were there, though Peel had
  not seen any. With Full Disk Access, a container with no documents in it goes with its app.
- An uninstall takes the file of a launch job that names the app, or has the label of a job the app carries, when the
  team of the app signed the program it runs. That program goes too, whatever maker their names say. Uninstalling
  Pritunl or Clash Party left a service running as root.
- What an app only carries inside it under the identifier of another maker, such as a helper, no longer selects the
  files named after it, which are listed for you to review. The app that identifier belongs to lists them on its own
  page too, where they were missing.
- The files of a helper inside Google Chrome Canary, or inside any app whose identifier begins with that of another, are
  selected with that app. Peel counted them as shared with the other one.
- While Spotlight does not answer, does not index the disk your home folder is on, or has stopped updating its index,
  as on a nearly full disk, an uninstall leaves unselected what only the name of the app claims, and says that
  Spotlight could not name the other apps of its maker. Such a folder was selected though one of those apps may use
  it.
- More of what may exist only on this Mac stays unselected at an uninstall, with its reason: the profiles of
  DuckDuckGo and Ardia, the workspaces of SigmaOS, the VPN profiles of Pritunl, the game saves of RetroArch, PCSX2,
  PPSSPP, RPCS3, Cemu, Azahar, Citra, Lime3DS, and Ryujinx, and the conversations, sign-ins, memory, or images Gemini
  CLI, Qwen Code, Grok, goose, LocalAI, DiffusionBee, Continue, Jan, and a Chatbox built from its source keep.
- So does what you keep in more apps:
  - for automation, Alfred, Keyboard Maestro, BetterTouchTool, Espanso, Hazel, Stream Deck, Typinator, and Dash
  - for development, Postman, Insomnia, DBngin, Beekeeper Studio, Postico, Sequel Pro, Termius, Tabby, Sourcetree, and
    TextMate
  - for tasks, notes, and records, OmniFocus, Day One, NetNewsWire, Timing, ActivityWatch, AFFiNE, Anytype, and
    MoneyMoney
  - for messages, Session, Wire, Delta Chat, SimpleX, nheko, QQ, WeChat, and Signal Beta
  - for the web, Opera GX, the beta and developer builds of Opera, Vivaldi Snapshot, BrowserOS, Pale Moon, SeaMonkey,
    Cyberduck, OpenVPN Connect, and Clash Verge
  - for media, games, and backups, Jellyfin, Kodi, Blender, Godot, Duplicati, and Vorta
- The passwords saved in a browser stay unselected at its uninstall whichever browser it is, as long as it is built on
  Chromium or Firefox, and a reset does not offer them. Peel knew only the browsers on its list, and selected the
  profile of any other.
- The saves of any game or emulator stay unselected at its uninstall when they are in a folder called `saves`,
  `SaveGames`, `savestates`, or `memcards`, however deep that folder is. A game from the App Store went with its saves
  selected.
- The container of an app stays unselected while it holds a document you have not saved yet, which macOS keeps there
  and brings back with the app. It was selected, with the document inside. The container an app shares with its
  extensions stays unselected while documents are in it.
- The settings of an earlier release of a JetBrains IDE or Android Studio stay unselected while they hold your scratch
  files or query consoles, as those of the release you have already did.
- A link standing where an app keeps what may exist only on this Mac, such as the folder of PPSSPP moved to another
  disk, is listed as the link it is. Its row said that it holds what you made with the app.
- The scripts you put in the folder of an app in `~/Library/Application Scripts` stay unselected at its uninstall and
  in Orphaned Files, while anything is in that folder. They were selected with the rest.
- Uninstalling GarageBand, Logic Pro, or MainStage no longer selects a folder of the sound library the 3 share.
- The folder of a tool that can keep a sign-in, such as `~/.docker`, is held back only while it holds one, so a
  folder with only plug-ins no longer says it holds a sign-in.
- The folder AnyDesk keeps in your home folder says that it holds the ID AnyDesk gave the Mac, while it does, where it
  said only that it is named like the app.
- The page of Antigravity says that `~/.gemini/antigravity` holds what you made with it, such as your conversations,
  where it said only that the name matches, and Orphaned Files lists that folder once the app is gone. The same goes for
  Antigravity IDE.
- The page of T3 Code lists the folders it keeps in Application Support, and `~/.t3`, with your conversations and
  projects, which stays unselected. It listed neither.
- The page of Comfy Desktop lists `~/ComfyUI-Installs` and `~/ComfyUI-Shared`, with your workflows, pictures, and
  models, which stay unselected. It listed neither.
- An uninstall takes the log Velopack keeps for an app, such as osu!, in `~/Library/Logs`.
- The settings of a helper an app keeps beside its own program, such as the menu bar helper of DBngin, are selected with
  the app. They were left for you to review, with no reason given.
- An app of Apple from the App Store takes with it what is named for an extension inside it, such as the container macOS
  keeps for the extension, and Orphaned Files lists that once the app is gone. Peel left it alone as part of macOS.
- An app whose last use Spotlight holds and does not give shows no date and never counts as unused. It read as never
  opened.
- The page of an app left to its maker, to your organization, or to Remove Peel no longer offers at its head a second
  uninstaller Peel found on its own.
- The page of an app left to its maker, such as CrashPlan, scrolls without stuttering. Peel looked for the uninstaller
  of the maker and read its signature again for each row it drew.
- Laravel Herd can be moved once its own uninstaller has run, which leaves the app in its place. Its page went on asking
  for that uninstaller.
- An uninstaller found beside an app, or named for it in an Applications folder, is offered only while nothing in it has
  changed since the team of the app signed it. Peel offered it by its signature alone, then refused to open it.
- On a Mac an organization manages, or when macOS does not say whether one does, the page of Elastic Agent and
  `peel uninstall` say that whoever installed it removes it: the IT administrator of that organization, or you, with
  the instructions from Elastic. They said that your organization manages the Mac with it, though a person can install
  that agent too.
- A folder named only `com.apple` is no longer shown for review at the uninstall of an app whose identifier begins
  with `com.apple`
- With Check for app updates off, the list and the page of an app say nothing about updates, not even what Homebrew
  knows: no update waiting, no Up to date, no App Store, and no Never Check This App. Peel asks nobody, not even in a
  round already under way, and what it knew shows again once the checks are on.
- An app in a folder that Homebrew installed whole, such as KiCad, Fiji, or Golly, is known as one Homebrew installed.
  Its page shows the update Homebrew has for it, and the command that removes the whole folder. The record Homebrew
  keeps of it stays unselected while that folder holds anything else, since Homebrew removes the rest only while the
  record is there.
- The page of an app Homebrew installed that is already in the Trash lists the folder Homebrew keeps for it, as an
  uninstall from Peel does, so Homebrew stops listing the app once that folder moves. Peel knows the app by the place
  it saw it in, or by the identifier its cask names, and lists nothing while another copy is in that place.
  `peel uninstall` and `peel leftovers` do the same.
- A plug-in that is itself an app, such as an input method, is judged from its own bundle, whether macOS has
  registered it or not. The page of another app of the same maker no longer lists it right after it is installed,
  and the page of the app it belongs to, named in its identifier, selects it with the rest, where it was left
  unselected once macOS had registered it.
- A launch job that runs a program inside another app of the same maker, such as a job of an input method or of
  GoogleUpdater, belongs to that other app, read from the bundle around its program. The page of an app of the same
  maker no longer lists it while macOS has not registered the other app, and no longer selects it when the cask of
  the app names it, as the cask of Google Chrome names the agent of Google Software Update. When the other app is
  a helper kept in a folder that goes with the app, the job goes with that folder, as it did once macOS had registered
  the helper.
- What is named for an input method or another app in a folder macOS loads plug-ins from, such as its preferences,
  belongs to that app from when it is installed. The page of another app of the same maker no longer lists it before
  macOS registers that app, and the page of an app it is named under leaves it unselected, as it does once macOS has.
- The page of Parallels Desktop, VMware Fusion, or VirtualBox lists the virtual machines the app keeps in your home
  folder, with their size, so they no longer stay behind unseen. They are never selected for you.
- The folder of a developer tool with no app stays unselected when an app with the name of that tool goes, such as the
  cache and the logs of `brew` when you uninstall the Homebrew app, or the cache of `pip` for an app called PiP. The
  row says that a developer tool may still use it. `peel uninstall` leaves such a folder too.
- An app that waits for a system extension of an app inside it to be turned off, such as Privileges from SAP, also waits
  while macOS does not say which extensions run. Peel took that silence for none, and offered to move the app.
- While a program keeps writing in `/Applications` or in a folder you added, as the servers of XAMPP and MAMP do with
  their logs, Peel no longer reads every app again about once every 2 seconds, with or without a window. It reads them
  when an app or a folder of apps changes.
- Peel notices a change anywhere inside an app. When a file in one of its inner folders changed, such as the one that
  names its background item, Peel went by what it had read before until you opened Peel again. An Intel app copied in
  Terminal could also stay without the Intel mark on its page.
- Copy Command for an uninstaller that sits inside an app, such as the one of Cloudflare WARP, first checks that the app
  is still as its maker signed it, as Open Uninstaller does. It went by what Peel had read when it listed the app.
- The page of an app shows what it found sooner. Its scan starts with the page, where it waited for a moment first, and
  asks which package installed the app while it searches the folders. The page of several apps gains the same for each.
- The page of an app no longer holds the window still while macOS draws the icon in its table, as macOS does again after
  any app is installed or removed. It took up to half a second.

#### Orphaned Files

- What an app that is gone kept in the folder of its maker is listed under that app, with why Peel holds it back. An
  example is the profile of Chrome, `Google/Chrome` in Application Support, which an uninstall leaves for the passwords
  in it. Peel did not show it anywhere after that. It is found too when Chrome went before you had Peel, as long as
  something else named for Chrome stayed.
- What an app kept under its name without the release in it, such as the folder of Alfred 6 called Alfred, is listed once
  that app is gone.
- What Comfy Desktop, DiffusionBee, Mochi Diffusion, oMLX, EXO, and Goose kept in your home folder is listed once the
  app is gone. For the last 3, it waits until the command of the same name is gone too, since both keep their files
  there.
- A folder Peel could not read is named once in the note about it, where it could be named twice.
- When nothing is listed and Peel left a folder unread because it holds too many items, or looked through only part of
  one, the page names it in its middle and says that not everything could be read. It said No Orphaned Files under the
  note that named the folder.
- Files named like an app you have installed are no longer recommended, and their group names that app. Some apps keep
  files under a name other than their own identifier, such as settings named for the organization that makes them. Peel
  took those for leftovers, and was sure of it after six months without a change. `peel orphans` says the same.
- On the page of a group that no installed app claims, Peel now also says that a tool, or an app under another name, may
  still use the files.
- An app whose update changed its identifier no longer counts as gone, so what it still keeps under the old one is not
  listed as left behind, here, in Background Items, and in Plug-ins.
- With Homebrew on your Mac, Peel also asks its casks what your installed apps keep under other names, and leaves those
  files out of the list. Until now only the page of the app showed them.
- The saves of a game made with Unity are never selected for you, here or when you uninstall the game. They stay on
  this Mac alone, and the folder is named for the company that made the game, so Peel did not know what it held.
- Seeing an app go with the clock set ahead no longer makes Peel sure its files are orphans.
- On the page of a group, Show in Finder and This Belongs To sit side by side instead of one under the other.
- Groups are listed by the size their rows show, what can be moved now, so the sizes go from the largest down, and
  `peel orphans` lists them by what `--remove` moves, as its headings say. A group holding what only the helper
  moves stood above larger figures while the helper could not act.
- Needs an Administrator says that Finder can delete an item for good instead of keeping it in the Trash. Finder asks,
  then does so with what is in a folder your account cannot change, which is most of that list. The page of a package,
  `peel`, and the notes on TeX Live, the .NET SDKs, and Java runtimes say it too.
- Beside a kernel extension, Needs an Administrator and the page of a package give the steps of the kmutil manual:
  `kmutil rebuild`, confirmed and allowed, then a restart. `peel orphans` says the same.
- On the page of a group, the note about its maker's uninstaller has no line under its box, as other notes have none.
- At the top of your home folder, Orphaned Files and `peel orphans` list only what came with an app Peel saw go, so a
  file of yours whose name has dots, such as `photos.tar.gz`, is no longer listed as an app's leftover.
- A place Orphaned Files searches that is a link, such as `~/Library/Caches` linked to another folder, or that it
  reaches only through one in your home folder, is left out. It is listed at the end of the page, under Not Searched,
  with where its link leads and Show in Finder, and `peel orphans` names it. What was at the far end of the link was
  listed as left by apps that are gone, and a link to a network disk that stopped answering kept the scan from ending.
  Any other link in your Library to such a disk is listed there too, and so is a folder such a disk is mounted on.
- The settings of a plug-in that came with no app, such as a screen saver or an audio plug-in, are no longer listed
  while the plug-in is here, and neither is a folder with its name.
- What a running program has open, runs from, or listens at a socket in is no longer recommended.
- A gone app's launch agent that starts its helper through `open` or a shell's command is listed, with the folders
  named for it, once that helper is gone. It counted as alive, since `open` and the shell are always there.
- An app Peel remembers on a disk that stopped answering counts as installed and out of sight, here, in Background
  Items, in Plug-ins, and in `peel orphans`, instead of holding the page or the command.
- A background job that only its maker ties to an app that left, such as an updater the maker installs for all its
  apps, is listed in a group of its own, saying an app of its maker has left, instead of under that app with its name
  and certainty; its page in Background Items says so too.
- A word many identifiers end with, such as client, desktop, or mac, no longer names a gone app, so a folder called
  Client is not listed under it.
- A job whose program is on a share the automounter has not mounted, or on a network disk that stopped answering, is
  no longer called orphaned, and the scan no longer waits for the server, here and in Background Items.
- Once LM Studio is gone, `~/.lmstudio` is no longer listed as left behind while Bionic, the second app of LM Studio,
  keeps its state there, and Developer moves none of its models while Bionic is open.
- The folder of a developer tool with no app is no longer listed under a gone app that had the name of the tool, such
  as the cache of `brew` under the Homebrew app. The Developer page shows it.
- While Peel cannot run the `brew` you chose in Settings, as when its disk is not connected, a group you gave to one of
  its formulae stays out of the list. It came back, though the formula is still installed.

#### Intel Software

- In a long language, the circled i stays beside the title of the empty page.
- On an app's page, the Updates badge sits on the middle of the capitals of its label.
- On macOS 27, the page of something an app loads says that only a choice of Open using Rosetta made before the update
  is undone, and how to make it again, where it said that macOS 27 never opens an app with Rosetta.
- A launchd job whose program is a link shows the program it runs and its size, not the link at Zero kB.
- With Check for app updates off, the page of an app has no Updates row.
- A command or a Java runtime from a Homebrew that the Homebrew page does not read, such as one in `/usr/local` on
  Apple silicon, comes with the command that uninstalls it there. The page only said that it goes when Homebrew
  uninstalls the formula, so `brew uninstall` in Terminal could delete the good copy the other Homebrew holds. The note
  names the Homebrew that holds the package.
- On an Intel Mac, the page of what runs natively there says that there is nothing to do, where it said to remove it. On
  Apple silicon, the page of an app built for Intel says to look for a version for Apple silicon first, as Apple does,
  and that of an app that opens as Intel says to look for an update. Both said to remove the app.
- The page of a Java runtime says how to remove it once macOS has said what installed it. Before that, or when macOS gave
  no answer, it sent you to Finder, even for a runtime that a package installed and Package Receipts can move.

#### Package Receipts

- What another package of an app put on your Mac follows the rules of that app. Peel recommended the background jobs of
  Munki and the licensing agent of iLok License Manager, while the page of each app left it alone.
- An app deep in a folder of its package is found too, so the page says it is still installed, and Peel asks you to quit
  it first.
- Nothing of a package is recommended while an app it installed is still there, since the app may use the rest. Select
  All asks first.
- With two versions of Python from python.org, the receipt of each shows its own version. Peel listed the whole
  framework for both, and Needs an Administrator said how to drag it to the Trash, with the other version in it.
- Needs an Administrator leaves out what another package lists too, or what Peel holds back for any other reason, and
  the note of such an item says both.
- An item another package lists too is held back also when it sits inside a folder of that package. An older version of a
  product could recommend files the newer one uses.
- Move to Trash moves what its question asked about, and nothing else. When you chose another package while an app was
  quitting, Peel could move what you had selected on the page of that package instead, and History named the first
  package.
- When an app the package installed is open, Peel asks you to quit it first and then asks about the move, as the page
  of an app does, and the bar at the foot of the page says which app it waits for.
- Forget Receipt, on the page of a receipt, and Forget All are in the File menu too, where the keyboard reaches them.
- Forget All with one receipt in Receipt Only speaks of it as one receipt and one package, as Forget Receipt does, and
  so does the sentence about a receipt that waits for the helper.
- A receipt Forget All, or the question on its page, said had nothing left stays when its package is installed again
  while the question is open.
- A folder macOS makes in `/etc` or `/var`, such as `/etc/manpaths.d`, that holds only a file of one package is no
  longer offered whole as that package: only the file is.
- An app that Microsoft AutoUpdate brought up to date, such as OneNote, is again the app its package installed. macOS
  then notes the cache where the update ran, so the receipt showed a path in that cache, an uninstall left the receipt
  behind, and Peel no longer knew that Homebrew had installed the app.
- The receipt of an app that was moved, by you or by Installer, which updates some apps where it finds them, names the
  app where it is now, and an uninstall takes the receipt along. It was under Receipt Only, as if the app were gone.
- A folder of a package in which something else wrote is one row, left to you, once its parts would be more than 50 or
  when it is a repository. One new file could turn it into thousands of rows, as with XQuartz, each of them measured,
  so the page took many seconds to open.

#### Homebrew

- While Homebrew does not answer, its page shows one message, with what Homebrew said and Scan Again. The page said five
  times that nothing was known, over the buttons of a maintenance that could not run.
- When Homebrew stops answering after Peel has read it, the page keeps what it read and says that the list may be out of
  date. The version, the place, and the counts above the list turned to Unknown.
- When the `brew` that Peel ran can no longer run, the message that says so takes the place of the lists, of the search
  field, and of the counts on the page beside them. It was written over the lists.
- After the first update of Homebrew, the page waits until it knows what is installed. For a few seconds it said that
  nothing was.
- While Homebrew has to update first, the lists under that note keep the packages that wait for an update, are
  deprecated or disabled, or are not found on this Mac. They were left out without a word.
- With nothing installed, the page says so in words, without two counts of 0 above them.
- While Homebrew runs a command, a small spinner stands beside the button you pressed, such as Check, Clean Up, or
  Upgrade All, and beside Move to Trash on the page of a plug-in. It never showed, so nothing said what was running.
- The command that gives Homebrew back to your account stands in a frame of its own, with Copy, above the lists and on
  the page of a package. It was broken over the lines of the sentence that asked for it.
- The question before Homebrew upgrades or uninstalls open apps speaks of all of them when there are several, and names
  them under its title. It read as if they were one app. The question before the apps of a package go, in Package
  Receipts, names them too.
- The message about a `brew` that Peel does not run gives its place and the reason, each once. When nothing is at the
  place you chose in Settings, as while its disk is not connected, the message says that, and no longer that the file
  there is no program.
- What brew doctor found reads in whole sentences. Homebrew breaks its lines for Terminal, and the page showed each
  piece as a paragraph of its own.
- The advice under what brew doctor found leaves its commands to the rows below, each with Copy. The page gave every
  command twice.
- After Scan for Vulnerabilities, the page says once which formulae Homebrew checked as they are now. It said so in its
  own words, then again in those of Homebrew. What else Homebrew warns about reads in whole sentences.
- While Homebrew downloads or builds in an upgrade and writes nothing, the page shows the last lines it wrote. It could
  stay at the first of them for minutes, until Homebrew wrote again.
- The output of an upgrade starts at the top of its page, where its first lines stood at the foot of an empty one.
- On macOS 27, output that fills the page of an upgrade blurs as it passes under the words at the top. Each was drawn
  over the other.
- The sheet with what Homebrew wrote is only as tall as that, until it is long enough to scroll. After a short answer,
  such as Already up-to-date, most of it was empty. What Peel says there itself is no longer in the type of a terminal.
- When Homebrew finds nothing out of place and no known vulnerabilities, both say so in the same way, with the line of
  the other rows under them.
- With a Homebrew older than 6.0.11, Scan for Vulnerabilities keeps to one line, and what it needs stands at its end.
- The symbol beside what brew doctor found sits on the middle of the capitals of its first line.
- The note of Clean Up names the first formulae it would uninstall and counts the others, as its question does, so with
  many of them it no longer runs off the screen. With more than 4, it gives the command that lists them all.
- Clear Older Downloads and Clear Every Download say before you confirm that Homebrew also uninstalls the formulae
  nothing needs anymore, and name them, as Clean Up does. They said only that they delete what Clean Up deletes.
- Those names are read again once other packages are installed, as after an upgrade in Terminal. The question could name
  the formulae of days ago, and Homebrew uninstalled others.
- When you open the Homebrew page while Peel is still starting, it says how much Clean Up would free and which formulae
  would go. It left both out until you opened the page again.
- Several formulae read as formulae everywhere, as Homebrew writes them. A few sentences said formulas.
- Beside Copy Uninstall Command, the page says all that the question of Uninstall says. It did not say there that
  Homebrew deletes for good and that History cannot put the package back.
- A cask that names the app it quits by a wildcard, as the cask of Wispr Flow does, counts as the cask of that app. An
  uninstall lists the folder Homebrew keeps for it, so Homebrew stops listing the app. An upgrade from Peel asks the
  app to quit first and opens it again after, where it used to replace the app while it was open.
- A cask that installs a package and whose receipt was forgotten shows its update like any cask, since Homebrew upgrades
  it and writes the receipt again. The casks Homebrew lists while Peel finds nothing of them are under Not Found on This
  Mac, and Forget Receipt says when Homebrew needs the receipt to uninstall a cask.
- The notes about Homebrew's settings files, above the lists, have no line under their box, as other notes have none.
- Uninstalling a cask that removes its login items names them and says where to remove one that still opens at login,
  since Homebrew can't do that step when Peel runs it.
- A formula from a tap Homebrew does not trust, or one Homebrew cannot read for another reason, is listed. Homebrew
  leaves it out of its own answer without a word, so it was missing from the page, from the count of formulae, and from
  a Brewfile that Peel or `peel inventory` wrote. Its page says why no newer version is known, with the command that
  trusts the formula.
- Uninstall deletes every version of a formula. An upgrade from Peel leaves the version before it for Clean Up, and
  Homebrew deletes only one unless told otherwise, so the formula stayed in the list, back at the older version.
- The question before uninstalling a formula finds its `brew services` job again. Homebrew 6.0.22 changed what it calls
  such a job, so for a service started since then the question gave no command to stop it. A job with a name of its own,
  and one started with `brew services run`, are found too.
- When Git can't read Homebrew's repository, as when another account owns it, the list of apps still offers a Brewfile
  and Homebrew still offers Scan for Vulnerabilities. Homebrew then says only ">=4.3.0" for its version, which Peel
  read as older than every release.
- After an update to a new version of macOS, the page says that Homebrew has to update first. Peel asked Homebrew a
  question that made it download its list of packages, which Peel never starts on its own.
- When macOS does not let Homebrew change an app, the sheet says that Peel needs App Management and opens it in System
  Settings, and Home shows it as off. Homebrew says that the permission is missing from "your terminal", while macOS
  wants it from Peel, which runs Homebrew.
- An upgrade leaves the app of a cask in the folder you gave Homebrew with `HOMEBREW_CASK_OPTS`, such as
  `~/Applications`. Peel runs Homebrew without your shell settings, so the new version went to `/Applications`, and on
  an account that is not an administrator the upgrade failed.
- More casks that need an administrator password go to Terminal from the start: one with a keyboard layout, one whose
  uninstall deletes a root certificate, and one with a file in a folder only an administrator can change, such as the
  demos of KiCad. Peel offered Upgrade or Uninstall for them, and Homebrew stopped halfway, at the password.
- The page of a package no longer holds the window while it reads what an uninstall leaves on this Mac and what it
  deletes for good, as it did on a slow disk each time the page appeared or Peel came forward.
- A pinned package has a note with the command that unpins it, and Uninstall stays off until then. Homebrew refuses to
  uninstall such a package, which you learned only after Peel had quit its app, and the Pinned badge gave `brew unpin`
  without the name it needs.
- When Homebrew refuses an uninstall, the app that Peel quit for it opens again.
- An open app of a cask that installs a folder of apps, such as Fiji, or one placed as an artifact, such as Isabelle, is
  asked to quit before Homebrew replaces or deletes it, as any other app is. Such a folder you deleted by hand is under
  Not Found on This Mac.
- The question before Uninstall names a program that runs from a cask too, such as `adb` or the `dart` of Flutter. Where
  the uninstall goes to Terminal, the page also names each open app of the cask, which nothing asks to quit there.
- A cask that you install by hand, such as Little Snitch 4, gives the command that gets its new installer and says what
  to do with it. Homebrew refuses to upgrade such a cask, yet Peel offered Upgrade, or a command that never worked, and
  took it along in Upgrade All.
- A cask whose uninstall runs a script that is no longer on the Mac, as after the uninstaller of its maker, can be
  uninstalled and upgraded again. Homebrew stopped there with the same error each time. Peel now adds `--force`, which
  has Homebrew go on without the script, and the page says why, and what can stay behind. When macOS has no receipt for
  its packages either, the cask goes to Not Found on This Mac, instead of waiting for an upgrade that would install it
  again.
- When `sudo` stops Homebrew on an account that is not an administrator, Peel says that the command works from an
  account that is one. Before, it said to run the command in Terminal, where `sudo` refuses that account too.
- A cask whose app updates itself, which Homebrew counts as outdated by the version in its bundle, shows that version
  in the list of updates instead of the same version twice, and its page says why Homebrew sees an update and what
  Upgrade installs.
- A link standing where Homebrew keeps the record of a cask no longer passes for that record, at an uninstall and in
  Forget Cask.
- Peel opens, and no longer freezes when it comes forward, while the `brew` you chose in Settings is on a network disk
  that stopped answering. The Homebrew page says that its disk did not answer, and reads Homebrew again when you come
  back to Peel once it does. The scans of Developer and Space, `peel inventory`, and `peel space` no longer wait for
  that disk without end either.
- With Check for app updates off, the page shows no upgrade: no Updates Available, no Upgrade All, no arrow on a row,
  no Upgrade on the page of a package, no Update Homebrew in Maintenance, and no count of updates in the menu bar panel.
  A formula the vulnerability scan found shows the command that upgrades it in Terminal, and the package of Peel still
  says how Peel updates itself.
- Stopped while it read Homebrew for the first time, the page shows only that the scan was stopped, where the message
  stood over the rows of the page.
- When you quit Peel during an upgrade that ends while Peel still asks about it, Stop and Quit closes Peel. Peel waited
  for the upgrade that had already ended, and only Force Quit closed it.

#### Space

- The step for Docker Desktop leads to its images, where you delete the ones you no longer use. It led to the settings,
  where lowering the size of the disk image deletes every image, container, and volume, and did not say so. A circled i
  beside the step now does, and one beside the step for Rancher Desktop says what Factory Reset deletes.
- The commands for `container`, the tool Apple makes for Linux containers, delete a volume by its name. Pasted together
  as Copy gives them, they deleted the stopped containers and then, without asking, every volume those had used.
- The page of minikube and `peel space minikube` say that the command deletes every cluster and the whole `.minikube`
  folder, its settings included. They said only that it deletes for good.
- An area whose size is Unknown because Peel could not read all of it says so in its circled i. Unknown stood alone.
- Without Full Disk Access, macOS asks whether Peel may access your media library in Apple Music when Space first
  measures your TV library. The question now says why: Peel measures how much space the library takes, and removes
  nothing from it. It gave no reason.
- An area whose folder is a link, or that Peel reaches through one in your home folder, such as `~/Library/Caches`
  linked elsewhere, is left out. It is listed at the end of the page, under Not Searched, with where its link leads
  and Show in Finder. It offered what was at the far end of the link.
- A cache a running program has open, runs from, or listens at a socket in is no longer recommended, and waits for you
  to select it.
- Five caches macOS keeps for itself (PackageKit's install sandbox in the account's own cache folder, softwareupdate,
  spindump, and Animoji) are no longer suggested.
- On macOS 27, Hidden App Caches no longer suggests the caches of two services of macOS, agentmanagerd and
  siriusergroundingd.
- Space no longer asks you to quit what you cannot, such as the Finder extension of Peel, an extension in Safari, a
  helper inside an open app, or a service of macOS. It names the app, and every open app that shares a folder. The
  folder of an extension is listed, not selected, and says why.
- Space no longer asks you to quit Xcode or a JetBrains IDE for a folder the Developer page frees. It stayed out of the
  list once you had quit the app.
- A cache that you select yourself on Space goes to the Trash even while a program keeps writing to it. One of a service
  of macOS stayed at every try, with a message that it had changed after Peel looked at it.
- Once Docker Desktop, OrbStack, UTM, Parallels Desktop, VMware Fusion, or VirtualBox is gone, Space says to move the
  machines you no longer need to the Trash in Finder. It sent you to the app that was gone, or gave its commands.
- On macOS 27, Space no longer asks you to quit Siri AI, which macOS starts at login with no Dock icon, before it
  moves caches.
- While an app is open, App Caches leaves the cache folder named for its maker, which the apps of that maker share,
  such as `Adobe`, and the folder a Chromium browser keeps its caches in, such as `BraveSoftware` for Brave.
- App Caches no longer recommends a folder that is the home of rustup or Cargo, moved there through `RUSTUP_HOME` or
  `CARGO_HOME`, and leaves the folder holding the sessions Zellij can bring back after you quit.
- App Caches no longer recommends the cache folder of rclone while a file you wrote to a mounted remote waits there to
  be uploaded, since it exists nowhere else, or while the listings `rclone bisync` starts its next run from are there.
  Peel leaves them in place everywhere else too, as in File Search.
- On the page of an area, the note about developer tools keeps its height while Peel measures their folders. In some
  languages the list under it moved when the size came.
- Space shows its areas without waiting for the list of the snapshots kept on each disk. On a Mac where macOS did not
  answer about them, the page stayed empty for up to 30 seconds for each disk after the areas were measured.
- The line on AI models and datasets comes with the areas, and only its size can come later, since Peel measures them
  beside the areas rather than after them. The areas under it moved down when it came.
- When a rescan brings that line or takes it away, the list fades in once, as it does for an area, and the bar of the
  disk stays in its place. The areas jumped, and the bar slid.
- Areas of the same size, and areas whose size is not known, keep one order at every scan. They could trade places.
- When a folder such as `~/Library/Developer`, or something inside an area, is on a network disk that stopped
  answering, through a link or because the disk is mounted there, Space lists the rest and names what it left alone.
  Its scan never ended.
- A folder that is a link to a disk that is not connected is named under Not Searched. It showed nowhere.

#### Developer

- When the setting of a tool moved its folder to a network disk that stopped answering, such as the models of LM Studio
  on a server, Developer lists the rest and says that the disk did not answer. Its scan never ended.
- A cache your account cannot move, such as one `sudo` left to root, or one locked in Finder, is left alone with the
  reason, here and in `peel caches`, and so is a cache a setting moved into a folder that syncs to your other devices.
  Each was recommended, and then refused.
- A tool whose rows are files, such as the models of GPT4All, titles them Files, with a document beside their count,
  rather than Folders.
- With `~/.cache` linked to another folder, such as your home folder, Developer and `peel caches` no longer suggest
  what is at the far end of the link as a tool's cache, and name the folder as kept elsewhere. Folders of yours named
  like a tool, such as `~/gh`, were suggested.
- Oh My Zsh's completions are no longer suggested while a zsh is open, which loads them from there as it needs them and
  would lose them until it starts again.
- A tool the page names for an Electron app, such as ComfyUI or LM Studio, lists that app's Electron caches too, which
  showed nowhere before.
- JetBrains Air and Aqua are among the IDEs Peel waits for before it moves the caches in `~/Library/Caches/JetBrains`.
- While Premiere Pro or Media Encoder is open, Peel asks you to quit the app. It could name a service of the app, which
  nobody can quit.
- A folder a running program has open, runs from, or listens at a socket in is no longer recommended, so a tool
  writing its cache at that moment keeps it.
- The folders of NuGet wait for `dotnet` to quit, since a running build reads the packages from there.
- The caches and logs of the coding agents Developer lists, such as Claude Code, Codex CLI, and opencode, wait for the
  agent to quit, on the page and in `peel caches`. They could move from under a running session. An older version of an
  agent can still go while it runs.
- The cache of pre-commit is no longer recommended while it holds a copy of changes you had not staged, which
  pre-commit sets aside at each run and never removes, and its row says why.
- The caches of an app built on Electron are found in the data folder Electron names from the `package.json` of the
  app, and in its container when the app has a sandbox. Developer looked only for a folder named after the app.
- A tool with thousands of folders, such as Xcode with one in DerivedData for each project and worktree you ever opened,
  is listed in seconds, here and in `peel caches`. Peel compared each folder with all the others, so 1,000 took ten
  seconds and 5,000 took four minutes, while the count under the spinner stood still.

#### Build Artifacts

- Moving what the build of one package left, such as the `.next` of an app in a monorepo, no longer makes the project
  around it look changed. In the same move, the `node_modules` of that project was refused as changed since the scan, and
  Select Recommended then left it out for a week. So it was with a repository whose worktrees are inside it.
- A `.DS_Store` Finder wrote, or a file dated in the future, no longer counts as a change in a project.
- A package named like the key file of a wallet, such as `lodash.keys`, no longer makes Peel say that a wallet or a
  signing key is inside `node_modules` or, in Developer, the cache of Yarn. Only a file with such a name counts as one.
- When nothing is listed and a folder you chose holds too many items to read, the page names it, with Show in Finder,
  as `peel projects` does. It said that nothing was built there.
- A folder your account cannot move, such as the `node_modules` of a project built with `sudo`, or one locked in
  Finder, is left alone with the reason, here and in `peel projects`. It was recommended, and then refused.
- On a disk that keeps no marks of its own, such as exFAT or FAT, Leave these out of Time Machine says why it marks
  nothing: macOS would keep each mark in a `._` file beside its folder. It marked them and left those files.
- A project on a slow network disk is read with a few calls for each folder instead of several for each file, so it is
  found instead of the disk being taken for one that does not answer.
- A scan ends by itself when a network disk stops answering, says its disk didn't answer in time, and no longer waits
  for the server, in the app and in `peel projects`.
- Nothing is recommended in a project a launch agent or daemon runs from or in, whether or not it is running, nor in
  one a program runs from, or runs a script in, right now, since either may need what a build made there.
- A folder a running program has open, runs from, or listens at a socket in is no longer recommended.
- `node_modules` is no longer recommended in a project with no lockfile beside its `package.json`, or in a folder
  above it that declares a workspace, since installing again would bring other versions of its packages.
- Leave these out of Time Machine stays as you clicked it when a scan ends right after. A scan that had read the marks
  before the click turned it back until the next scan, though the marks were right.

#### Installers and Backups

- A disk image, a package, or an archive that came by AirDrop, Mail, or Messages, or that an app on this Mac wrote, is
  no longer called the installer of an app it shares a name with, as "Keynote 2019.dmg" was. Peel recommended it,
  though nothing says where to get it again. Now it waits for you to choose it, with that reason.
- A device backup whose `Info.plist` is too big to read is named from its manifest, with its model, system, and the
  date of the backup. It showed its folder's name and the day the folder was made.
- A folder inside Downloads, Desktop, Documents, or Public that Peel could not read is named with the other places it
  could not read, and a disk mounted inside one, such as the shared folder of a virtual machine, is left alone, so macOS
  no longer asks about network volumes.
- A folder of updates, firmware, or what an app keeps that Peel reaches through a link in your home folder is named as
  kept elsewhere and no longer read. On macOS 27 it is listed at the end of the page, under Not Searched, with where
  its link leads and Show in Finder.
- When Peel comes forward, and when an upgrade with Homebrew opens again what it quit, a network disk that stopped
  answering no longer holds the window, here and in Plug-ins.
- When Downloads, the backups of your devices, or another folder this page looks in is on a network disk that stopped
  answering, the page names it and lists the rest. The scan never ended, and neither did the scans of Plug-ins and Intel
  Software with a folder of plug-ins on such a disk.
- 2 copies of an installer on the same disk, which share their space, count it once in the figure of their kind and in
  the total when both go, and the list places them by what they take. Each said Zero kB at the end of the list, and so
  did the 2 together.
- An encrypted `.iso` is known as an encrypted disk image, as a `.dmg` is, and waits for you to choose it.
- A kind whose items only the helper can move shows no size in the list while the helper can't act, instead of Zero
  kB.
- An update of an app that uses Velopack waits for you to choose it while the app runs, wherever the app is, as the
  updates of other apps do. Peel recommended it while the app ran from a folder it does not list.

#### Duplicates

- A copy in a folder where an app finds its files by their place stays, with the name of the app: a vault of Obsidian, a
  graph of Logseq, a library of calibre, the data folder of Zotero, a project of Ableton Live, the folder of a
  VirtualBox machine, a prefix of Wine, or the games of Steam. Peel suggested moving it when your other copy was older,
  and the note then showed no image, or the game did not start. No such folder is offered whole either.
- While Peel reads the copies again right before a move, the bar says how much it has read and offers Stop, and a quit
  ends the reading, which leaves every copy where it is. Nothing could stop it, and a quit waited for all of it and then
  moved the copies. `peel duplicates --remove` says how much it has read too, and Control-C ends it there.
- Right before a move, Peel reads again one of the copies that stay rather than all of them. With ten copies and one
  chosen, it reads two of them and not ten.
- A copy that stays on a network disk that does not answer no longer holds the move for good. Peel reads another that
  stays, or leaves the copy you chose and says why.
- Copies that are all on a network disk are listed apart, under On a Network Disk, and a copy there beside one on this
  Mac is marked Stays. macOS keeps no Trash on such a disk, so Peel read these copies again over the network and then
  could move none of them.
- A scan of many folders takes much less time. Peel checked every folder it looked through against what developer tools
  keep, and now checks only a folder that has a twin. Stop ends this step too.
- In a group of identical folders, the folder's symbol and Keep sit on the middle of the capitals of its path.
- A file the scan found and could not read, as on a network disk that stops answering, is named as left out, on the page
  and by `peel duplicates`, rather than passing for a file with no copy.
- Scans stopped on a network disk that stopped answering no longer leave Peel unable to scan or change pages; a chosen
  folder on such a disk is set aside as one whose disk didn't answer in time, and the others are scanned.
- Scan Settings opens while a folder you chose is on a network disk that stopped answering, and says that its disk did
  not answer. The page of a group with copies on such a disk opens too. The window froze until the disk came back.
- While it looks for files, the page also says how many items it has looked at, so it no longer seems stuck at Files
  found: 0 among many small files; `peel duplicates` says it too.
- When the memory of what Duplicates read called two different files copies, the move now says the two do not hold the
  same bytes, puts the memory right, and the group leaves the list, here and in `peel duplicates`, instead of saying
  the kept copy changed and showing the group at every scan.
- A folder on another disk mounted inside a chosen folder is no longer offered as a copy of a folder on this Mac.
  Choose the disk itself to compare what it holds.
- Clicking the mark of a copy that stays opens a note with the reason, as on the other pages. It showed only while the
  pointer rested on the row, and the note beside Copies could give it the reason of another copy.
- A copy nothing can move, such as one locked in Finder or one in a folder your account may not change, is marked Stays
  with the reason, and so is a whole folder, here and in `peel duplicates`, whose JSON lists them under `cannotMove`. It
  was selected and counted in what would be freed, and then refused.
- A chosen folder on a disk that can only be read is set aside with the reason wherever the disk is mounted, and when a
  link leads to it. Its copies were suggested, though nothing there can move.
- When a scan leaves out groups because every copy in them stays, the page and `peel duplicates` say how many and why.
  When it left out all it found, they said that there were no duplicates.
- A scan that could not start because Peel could not read your exclusions starts by itself once it can. The page went on
  saying that it could not read them.
- Edit > Select works on Duplicates, where the keyboard reaches it: Select Recommended and Deselect All act on the
  groups the list shows, as the Select menu of the toolbar does. It stayed off on this page.

#### iCloud Drive

- A folder's arrow and icon sit on the middle of the capitals of its path.
- With nothing listed and some folders not read, the page says which once, in its own message, where the note above it
  said the same.
- The page asks for Full Disk Access only when that would let Peel read iCloud Drive. The title of its message is now
  iCloud Drive Could Not Be Read.

#### File Search

- Words that stand apart in the name of a file find it, in any order, here and in `peel search --name`: "invoice 2024"
  finds `Invoice March 2024.pdf`. Only the words exactly as typed, side by side, found a file. The time of a screenshot
  finds it too, typed with the space bar where macOS writes a narrow space before AM.
- Without Full Disk Access, macOS keeps files in folders such as Documents out of a search and does not say so. The page
  and `peel search` now say that files may be missing, and the page offers to turn it on. Before, the page said No
  Results, or listed fewer files without a word.
- A search of This Mac ends while a network disk that stopped answering is mounted. Spotlight had answered, and Peel
  then waited on that disk for as long as it was silent. After a few such searches no page could scan.
- When you come back to the page before its search has ended, it searches again. The page said it was searching, with
  no search running.
- The first search after you open Peel shows each row whole. When Spotlight answered within half a second, the rows were
  cut in half, without the size of each file, until you resized the window or came back to the page.
- A file you moved from the list and put back, with Undo or from History, is listed again at once. It came back only
  with Rescan, and Spotlight can take half a minute to find such a file.
- A search Spotlight gives no answer to ends after 15 seconds and says so, and Stop ends it at once; before, `peel
  search` waited for good and Stop did nothing.
- A search no longer ends as one Spotlight did not answer while Peel is busy with other scans.
- A layer in a store of Ollama models, a file named for its digest that every model using it needs, is listed and
  never recommended, wherever the store is.
- A file an app keeps is listed and never recommended, so Select All asks before it selects one. That covers the disk of
  a virtual machine, a piece of a document whose app is gone, such as a Scrivener project, the media of the Music and TV
  apps, an image in a vault of Obsidian, and a game of Steam. The same goes for a file a program has open, an encrypted
  disk image, and a download that changed in the last day. The note of each says why.

#### Background Items

- Stop, Restart, and an edit of the file ask an app you have open to quit first when it is what the job runs, so it can
  save what is open. Move to Trash asks it too, and leaves it open when nothing would start it again. Peel used to stop
  the app with its job, without asking.
- On the macOS 27.4 beta, Remote Login is no longer listed as a job an app added without a file, marked as not
  installed by macOS. Peel knows a job macOS gives launchd itself by its label and the program macOS names for it.
- Show in Finder is no longer offered for a job whose file and program are both gone. It did nothing.
- A daemon whose app is in the Trash says that macOS starts it from there each time the Mac starts up, where it said at
  each login, and its page reads whether it starts at boot and restarts itself from the app in the Trash, where it said
  Unknown.
- A file whose label launchd runs as a job added without a file, as `launchctl submit` adds one, says so, instead of
  saying that another file with this name is loaded.
- When Peel cannot open the file of an agent, an alert says why. Edit… opened a sheet that was empty but for the reason
  at its foot.
- The page no longer scans without end while macOS does not answer whether System Settings lets a job run. Such a job
  shows Unknown and is not started, and Peel says why.
- A job that starts its program through `open` or a shell's command says Nothing left to run once what it starts is
  gone.
- On an administrator account, an agent of your organization whose program sits in a folder your account can't open,
  as Elastic Agent's, is known by its signature through the helper, so Peel offers no Stop, Disable, or Move to Trash
  for it.
- The jobs of the Wacom driver, run by helpers no list shows, say to use Wacom Tablet Utility and ask before Disable,
  as for other apps their makers remove themselves.
- A job whose file runs an unsigned script that starts its maker's signed program, as ZeroTier's does, is tied to that
  maker's app while it runs.
- An agent whose file limits it to a session that is not yours no longer offers Load, which macOS refuses, and its page
  says so. Like an agent for the login window alone, it no longer offers Disable, which changed nothing, or says that it
  starts at login.

#### Extensions

- The page of an extension opens the place that turns it on and off: AutoFill & Passwords for a password manager, Mail
  for an extension of Mail, and its own category in System Settings for the others. An extension that System Settings
  does not list has no button.
- An extension nobody turned on or off says whether it is on, where it said Default: a sharing extension is off, and a
  Quick Look preview is on. One whose state macOS does not tell Peel shows none, and no state says that someone chose
  it.
- Extensions of Mail, media formats, file systems, contacts, call directories, and single sign-on are named in words
  instead of by their identifier, and the note on a widget names Edit Controls too, for an app that adds a control.
- The page of a system extension names its app again after you moved that app to the Trash and put it back. A search
  for the name of an app that left finds its extension, and an extension whose app Peel does not know says so.
- For an app you put back and have not used since, the page of its system extension, the page of the app, and
  `peel uninstall` say to open the app and use the extension before you move the app in Finder. Until then, macOS keeps
  the extension.
- The page of a system extension opened right after Peel starts no longer gives a step that changes once the apps are
  read.
- An extension shows its new name after an update of its app while Peel is open. It kept the old one until Peel quit.

#### Plug-ins

- An input method moves to the Trash even while it is running, from Plug-ins, from any other page, and with `peel`: Peel
  asks it to quit and stops its launch jobs first. Peel said to remove it from the input sources and try again, but
  macOS leaves an input method running after that too, so it never moved.
- The question before an input method moves says that you will no longer be able to type with it. It said that apps
  using it may stop working.
- A plug-in of a product its maker removes with an uninstaller of its own, such as the audio driver of Boom 3D, the
  settings pane of Nessus, or Google Japanese Input, names that uninstaller on its page and before it moves. The jobs
  and the receipt of Google Japanese Input name it too.

#### Every page

- When something takes a while and then fails, such as installing the helper, putting saved settings back, adding a
  folder, or removing downloads, Peel says why even if you have gone to another page or tab meanwhile. It said nothing
  then.
- Start Over in Exclusions, in App Folders, and for the files that belong to an app or a tool no longer freezes the
  window while another program, such as `peel`, is using the same list.
- A note with more to say has one circled i, at its start, and a click on it opens the rest. It had two, and the first
  did nothing.
- In the 17 languages Peel speaks besides English, about 280 older texts are put right. Some named a button or a place
  in other words than macOS does, some spoke of several apps as if they were one, and in some a path could break before
  its `>`.
- An item locked in Finder, itself or the folder it is in, is left alone with the reason and how to unlock it, on every
  page that moves something to the Trash, in an uninstall, and in a reset. It was offered like any other, and refused
  only once you moved it.
- On every page whose rows have a checkbox, and in the Reset sheet, the arrow keys choose a row and Space selects or
  deselects it, as a click does. Only File Search let you do so: without a mouse, every other page took all of its
  list or nothing. In iCloud Drive the right arrow key opens a folder and the left one closes it, and in the Reset
  sheet Space also presses Quit on the row that asks for it.
- In the lists of Orphaned Files and History, Space selects or deselects the checkbox of the chosen row.
- On macOS 27, the rows you see beside the bar at the foot of a page, such as the one with Move to Trash, answer a click
  on their checkbox or their note, and scroll. They looked like any other row, and nothing there did anything.
- With VoiceOver, the list of a page, of the Reset sheet, and of Settings has the name it stands under, as the list
  beside it does. It had none.
- An item that an access rule keeps from being deleted, as an organization can set on its apps with `chmod +a`, needs an
  administrator in Peel too: the helper moves it where it may, and otherwise it is left alone. It was offered and
  counted like any other, and refused only once you moved it.
- What is on a network disk, such as a shared folder of a NAS, says that macOS keeps no Trash there, and is left alone
  on every page and in `peel`. It was selected and counted like any other, and refused only once you moved it. When
  your home folder is on a server, what is on that server still goes to your own Trash.
- When macOS refuses a move, Peel finds out what it takes. Where your account cannot change a folder, or a rule keeps
  the item, Finder asks for an administrator. Where Peel may be missing a permission, Home shows it, and the item stays
  selected for when you turn it on. For anything else, Peel sends you to Finder. It sent you to Home every time, even
  when nothing was missing there. A Put Back says the same.
- What macOS keeps closed until Peel has Full Disk Access no longer says that it needs administrator access, which
  does not open it either: the caches of Safari and the Home app, the group containers of some apps, and, on macOS 27,
  the data of Chrome, Firefox, and Discord. Such an item is left alone, its row says that Full Disk Access may let
  Peel see, and it no longer brings up the notice about the helper. When something of an app stays closed, its Reset
  sheet says that Full Disk Access is off.
- While a quit waits for a move to end, the bar says that Peel quits after it.
- When Peel cannot read your exclusions, History, or another list of its own, it says that it goes on once it can read
  the list again, such as after you correct the permissions of its file. It said that only Start Over helped, which
  empties the list. `peel` says the same. While it cannot read the record of who signs your apps, or its list of the
  orphaned files you said belong to an app, Peel tries again each time it comes forward.
- A search field finds a name written with the dotless `ı` of Turkish when you type `i` or `I`, whatever the language of
  your Mac. File Search and `peel search` do too.
- A row Peel recommended and no longer does leaves the selection when its page scans again, such as the `node_modules`
  of a project you worked on after Select Recommended. It stayed selected, and Move to Trash took it with the rest.
  What you select against its advice stays selected.
- A script Python runs, and the environment it runs from, such as `.venv`, stay in place while it runs, as with
  Node.js. Peel did not see a Python from Xcode or Homebrew, so the environment of a running server could go to the
  Trash, and Build Artifacts recommended what builds left in its project.
- Peel opens while Movies, Music, or another folder of your account is a link to a network disk that stopped answering.
  No window came up, and only Force Quit ended it.
- A tool whose setting moved its folder to a network disk that stopped answering, such as LM Studio with its models on
  a server, no longer holds Orphaned Files, Duplicates, an area of Space, or the page of an app. They never ended.
- When a folder Peel protects, such as Movies, Pictures, or the folder of a wallet, is on a network disk that stopped
  answering, through a link or because the disk is mounted there, the pages still finish and files still move to the
  Trash. No page that lists files finished, and no move did. Peel goes by the name of such a folder until its disk
  answers.
- When a program has something open on a network disk that stopped answering, such as a film or a folder, files still
  move to the Trash, and Orphaned Files, Space, Developer, Installers and Backups, and Build Artifacts still finish.
  They waited until the disk came back.
- When a network disk stops answering after a page listed something on it, a move there ends and says why it stayed,
  and so does a Put Back to such a disk. The move never ended, and Peel waited for it before it quit.
- Stop ends the wait for a scan at once, even when a disk holds what the scan was reading. After a move, Move to Trash
  could stay off on every page that frees space until you opened Peel again.
- In Japanese and in Chinese, two sentences that follow one another no longer have a space between them.
- A plug-in, an extension, or an app with thousands of language folders no longer ends Peel as a page reads its name.
  Peel shows the name in its Info.plist, or the name of its file.
- The row you choose in a list lights up at once, and its page comes right after. The row waited for its page before,
  so a click or an arrow key seemed to do nothing for a moment. While you hold an arrow key, the list scrolls evenly,
  and only the row you stop at gets its page.
- A tool with a long list, such as Applications, opens a little sooner. Its list built twice the rows it shows.
- A long list whose rows have a checkbox, such as the files of an app or the results of File Search, scrolls more
  smoothly. macOS took longer to make the checkbox of a row than anything else in it.
- A list of apps or files no longer holds the window still while macOS draws its icons. macOS draws an icon once for
  each size, display, and icon style, so the window stood still the first time a list opened, on a new display, and
  after the icon style changed.
- On a Mac whose scroll bars stay on screen, the scroll bar of the sidebar no longer flashes as you go between a page
  such as Home and a tool.
- While Peel scans a page again or moves what you chose on it, all of the page dims together. Its buttons and
  checkboxes dimmed first, and the rest of the page a moment after them.
- Peel opens even while macOS does not answer about the helper, and a removal or a Put Back no longer waits for that
  answer without end. The window did not show until it came.
- In Romanian and Swedish, a text that sends you to View > Background Items names the View menu as macOS does,
  Vizualizare and Innehåll.
- The name at the top of a page no longer gets smaller when a box under it, such as the box of an update, takes two
  lines. It gets smaller only when it is too wide for the page.
- The buttons of a notice stand in the middle of the notice, beside its title and the line under it, where they stood
  on the line of the title, on Home as on every other page. The line under the title takes as few lines as fit, breaks
  at the end of a sentence or at a comma or a colon before it breaks between words, and never splits the name of
  something macOS shows or of the Peel helper, a path, or a command. No line ends with a short word such as a
  preposition, and the last line never keeps a word or two.
- The circled i sits on the middle of the capitals of the words beside it, where macOS puts a symbol in text, on the
  middle of their lowercase letters beside a page's title, and on the middle of the figures of the size it follows at
  the end of a row.
- A badge beside a path, such as Left alone or Needs administrator access, sits on the middle of the path's
  capitals.
- In a narrow window, a row with a badge, such as Left alone or Needs administrator access, puts its kind and size
  under its path when the other rows do, and no longer reaches past the edge of the list where the badge is long, as
  in German.
- In a table, an item's kind stands on the baseline of its path when the row is one line, and the count beside a
  list's heading stands on the baseline of the heading.
- While Peel waits for an app to quit, the bar at the foot of the page names the app from the first moment. It could
  read "Waiting for to quit", with no name, until something else on the page changed, and VoiceOver heard it so.
- In the bar at the foot of a page, Selected and Moved stand on the baseline of the figure before them, and the arrow
  after Selected on N pages sits on the middle of their lowercase letters.
- A symbol beside a few words, as in Installed, a badge, or a notice, stands close to them.
- An empty state no longer cuts off a button.
- The symbol at the start of a notice sits on the middle of the capitals of its title.
- A state such as On, Installed, or Not installed sits on the middle of the capitals of the words beside it.
- The circled i, a badge, a state, and the symbol of a notice sit at the same place beside their words on every row
  and in every notice, where some stood a pixel lower or higher.
- The symbol before a row's lines sits at the same place on every row, where some stood a pixel lower or higher: in
  History and its Not Moved list, the device backups in Installers and Backups, Background Items, Duplicates, and
  the lists of what goes to the Trash.
- The symbol in a row's circle, a row's checkbox, and what ends a row, such as a size, a badge, or a button, sit at
  the same place on every row, where some stood a pixel lower or higher.
- The switch or button at the end of a row in Tweaks and in Terminal, and the Copy button beside a command, sit at the
  same place on every row, where some stood a pixel lower or higher.
- A row with a badge, such as Needs administrator access, keeps its checkbox, symbol, size, and circled i where they
  stand on the other rows, where they stood a pixel lower.
- A sidebar hidden by dragging its edge stays hidden when a drag in the list ends at the window's edge, where it came
  back and stayed.
- The Copy button beside a command to copy sits on the middle of its lines.
- On macOS 27, the words at the foot of the Reset sheet, of Tweaks, of Terminal's Shell, Git, and SSH tabs, and of
  Build Artifacts' list no longer stand over the rows that scroll under them: the rows blur there, as on macOS 26.
- A button that removes something, such as Uninstall on a Homebrew package's page and Uninstall Helper in Settings,
  looks off when it can't be pressed, like every other button. It stayed red, as if it could.
- When the screen shows less while Peel is open, as after a change of resolution, Peel's window comes back inside it.
  It kept its width and ran off the screen.
- When a removal leaves a command to run in Terminal, its alert offers Copy Command, which copies just the command,
  ready to paste. Read off the alert, a long command could break after a hyphen.
- In the list for choosing an app, such as Add App in Settings > Exclusions, the row the arrow keys or the pointer
  chose is drawn as macOS draws a chosen row, and VoiceOver says which one it is. It was a faint gray.
- About closed while the face on its icon was awake opens again on the icon at rest, and five clicks wake the face
  again. The face went on where it had been.
- When a removal leaves items in place for several reasons, the alert counts the items it does not name under their
  own reason. And N more items came after the last reason, as if they were all held for it.
- A date later than now, as on a file written while the clock was set ahead, is said as its day, never as in 10
  months, and History says only the day of a removal dated so.
- Peel can no longer be closed by macOS, without a word, in a rare moment while it asks zsh, Git, or Homebrew a
  question: the instant a program it had just started was not running yet and another, left without the program that
  started it, ended. Each program Peel starts for those questions now runs in a session of its own.
- When a removal leaves one item in place, the alert says that an item could not be moved to the Trash, where it said
  that some items could not.
- A file that is itself a wallet, a signing key, a password database, or its key file says so in the circled i of its
  row, where it said that one was inside.
- The circled i of an item you selected yourself says that Peel does not recommend it, and why. It said that the item
  was not selected.
- Where something needs the Peel helper, its note now sends you to Settings > Helper, where the button of the alert and
  the banners of the pages lead, instead of to Home.
- In Russian, Full Disk Access has one name everywhere, Полный доступ к диску, as macOS 27 names it, where its own row
  used the shorter name of macOS 26.
- On macOS 27.3, where System Settings opens Privacy & Security instead of the list of Full Disk Access, every place
  that asks for it says how to get there, and to click Bypass System Protections and then Turn On Full Disk Access when
  macOS offers folders instead.
- With Full Disk Access on, Peel no longer asks you to turn it on for a folder macOS keeps closed anyway. The note on
  what Peel could not read says that macOS keeps the folder closed even with it, without the warning sign and the
  button. Turned on while a page is open, it says to Rescan.
- The note on what Peel could not read keeps its reason when the folders it names change while Peel is still checking
  the earlier ones. The answer about those could come last and take the place of the newer one, and the note then
  left out why the folders were closed until the list changed again.
- On macOS 27.3, where System Settings shows the helper under Background App Activity and the Finder extension in a
  window that may say File Providers, Peel says so wherever it asks you to allow them.
- An item locked in Finder that the helper could not move is said to be locked, with how to unlock it, instead of with
  the plain words of macOS.
- When an app keeps an item from moving, Peel names it as Finder and the Dock do, not by its program. An app with no
  icon in the Dock is named as Activity Monitor lists it, where Peel says to quit it. The helpers that run from inside
  the app, such as its crash handler, are no longer named beside it, since they end with it.
- A question to quit an app before it moves or Homebrew changes it names only the app, not the processes that run from
  inside it and quit with it, such as those of Firefox.
- Once an app quits before a removal or a Homebrew command, the next question shows even while a sheet is open in
  another window of Peel, such as Settings: only a sheet on its own window holds it.
- When a page goes away while it holds the keyboard focus, as the page of an app does once the app is in the Trash, the
  focus goes to the list beside it, not to the sidebar.
- With keyboard navigation on, Tab goes through the credits in About in the order they show, the name before the
  license.
- The question to quit an app before something of it moves, and the bar that waits for it, name a running app as Finder
  and the Dock do, so Visual Studio Code is no longer called Code.
- Escape closes an open note and nothing else, where it also cleared the search above the list when the note was opened
  from it.
- A folder on the way that became a link after Peel looked stops the move on Space, Developer, Build Artifacts, and
  Installers and Backups, and in `peel caches` and `peel projects`. The move reached what was at the far end of the
  link.
- A folder where a running program listens at a UNIX socket, or holds a named pipe open, stays where it is until the
  program quits, as one holding a file a program has open does, and Developer no longer lists one in the temporary
  folder.
- The note on what Peel could not read no longer waits for a network disk that stopped answering, and says that the disk
  did not answer, here and in `peel`.
- Peel no longer stops while a network disk it shows a path of stops answering, as Duplicates did with a folder on
  such a disk: paths are compared without asking the disk.
- The window no longer freezes when you open the page of an app on a network disk that stopped answering, choose it
  among several apps, or Control-click a file there. Nor does it when the Exclusions tab of Settings lists something on
  such a disk, or when a list draws the icon of a file there.
- Watch the Trash tells of an app you throw away while Peel is still opening. It could be watching already, and it said
  nothing.
- The Weather, PPM, and ResponseKit folders that macOS keeps are known as its own, so an uninstall no longer looks
  inside them.
- The Categories, CallHistoryTransactions, and IntelligenceFlow folders that macOS keeps in Application Support, and
  the settings of its localizationswitcherd, are known as its own, so an app called by one of those names no longer
  takes them.
- A move of many pages at once writes History once, when it ends, so a thousand pages no longer take minutes; a stop
  still leaves it in History.
- A folder that holds a file and all of its clones, such as copies Finder made there, counts their space once, which is
  what moving it frees. It read Zero kB.
- On a FAT32 disk, as many USB sticks are, a folder weighs what its files take. It read Zero kB, and a size floor
  could leave it out.
- What sits in a folder the Nextcloud client keeps in step with your other devices stays where it is, as for the
  other sync apps, while Nextcloud is on this Mac. It could be moved, which would take it from those devices too.
- A long name in a note, such as a file name or an identifier, and the path under it, are no longer broken with a
  hyphen they do not have.
- Where Peel gives lines to copy, the sentence above them takes the whole width, and Copy stands on the middle of the
  lines it copies. The sentence shared its row with the button and broke early.
- A notice with a step to follow puts that line under its title and buttons, at the whole width. Beside wide buttons
  it wrapped for a word or two.

#### `peel`

- When macOS refuses a move or a Put Back, `peel` says what it takes: an administrator, a permission that may be
  missing, or Finder. It said only that it was not permitted.
- A file that is itself a wallet, a signing key, a password database, or its key file is held back as `isAWallet` or
  `isAPasswordDatabase` in the JSON, and its line says that it is one, where both said that it holds one.
- `peel leftovers` no longer says that Peel will not move an app already in the Trash, beside the line that what it left
  behind can still go, and its `appStays` is `null` then, as in the dry run of `peel uninstall`. When none of those files
  could move, `peel uninstall` no longer says that the app stayed.
- For an app `peel` never moves, such as Safari, or one that its maker or Finder removes, `peel leftovers` and the dry
  run of `peel uninstall` give that reason alone. While the app was open they told you to quit it first.
- `peel uninstall` says which folder of the app or its maker the move leaves empty and takes too.
- What an app uninstalled with `peel uninstall` leaves for you to review shows in Orphaned Files and in `peel orphans`
  under the name of that app, even when Peel had never seen it. A folder that carries only the name was listed nowhere.
- `peel duplicates` and `peel projects` say when the disk of a folder they are given didn't answer in time, instead of
  waiting for its server before they start.
- From a script, `peel uninstall` says why it refuses an app, such as one its maker uninstalls, before it asks for
  `--yes`.
- `peel search` names the disks Spotlight leaves out as a list, as File Search does.
- `peel history` fits its rows to the terminal it prints in, cutting a long name with three dots; a pipe or a file
  still gets every name whole.
- A negative number after `--limit` or `--min-size` says what is wrong with it. `peel` said that the value was missing.
- `peel uninstall` says beside a file that its job is loaded in launchd, as the 1.4.0 entry promised.
- On macOS 27, `peel uninstall` moves an app of another developer without App Management, as macOS allows there. Once
  macOS had kept your terminal from changing such an app, it refused to move one and asked for that permission.
- `peel` advises Full Disk Access only while your terminal app may not have it. Where macOS keeps a folder closed even
  with it, `peel` says so, and `closedEvenWithFullDiskAccess` says the same in the JSON of `leftovers`, `orphans`, and
  `uninstall`.

## 1.4.1 (2026-11-28)

### Changed

#### Settings

- On an account that is not an administrator, Peel installs, repairs, and uninstalls its helper once an administrator
  enters a name and password in the window macOS shows, where before an administrator had to set it up on their own
  account. Home and Settings > Helper say where the helper stands and offer the step it needs, and Remove Peel gives
  the steps that account can take: uninstall the helper there first, then Remove Peel, or, where the account can't move
  Peel, as in the Applications folder, quit Peel and drag it to the Trash in Finder, which asks for an administrator
  too. It says what Finder leaves: the files Peel keeps in that account, and its login item while Open Peel at login is
  on.

### Fixed

#### Finder

- Another disk, or a network share, keeps its own icon in the Finder sidebar while the Finder extension is on.
  Uninstall with Peel is offered there for an app in its Applications folder, or in yours when your home folder is on
  it, no longer for an app anywhere on it.

#### Settings

- Repair, on Home and in Settings > Helper, no longer says the helper could not be repaired while macOS only waits for
  you to allow it in Login Items & Extensions, which Peel opens, as it does after Install.

#### Applications

- Uninstalling Msty, Msty Studio, BoltAI, 5ire, Witsy, DeepChat, ChatALL, macai, or Ollamac no longer selects the
  folders where they keep their conversations, which may exist only on this Mac.
- On the page of an app, or of several, an item inside another one on the list, such as the part of the Steam folder
  that its Homebrew cask names, says so under its name. Where nothing on the page can be selected, the total counts
  such an item once.
- Obsidian, which updates itself without changing the copy you installed, shows the version it runs, so it no longer
  waits under Updates Available for a version it already has. A badge on its page says so.
- On an app's page, the badges under the name use the room up to the size, so one no longer drops to a second line
  while there is room for it, and a long name is cut a little later.

#### Orphaned Files

- This Belongs To also offers an app with no bundle identifier, such as a game launcher, and keeps it by the place it
  had when you chose it.

#### `peel`

- `peel leftovers` and `peel uninstall` name the listed item an item sits inside, in their lines and in their JSON as
  `inside`.
- `peel apps`, `peel leftovers`, and `peel updates` show the version an app runs after it updated itself, and their
  JSON adds it as `runningVersion`.

## 1.4.0 (2026-11-21)

### Added

#### History

- Each removal and each Not Moved entry in History has a checkbox, with Select All and Deselect All in the toolbar and
  the Edit menu, and Forget… at the foot forgets, after one question, what is checked: from a removal only what has
  already left the Trash, and a Not Moved entry whole. What is still in the Trash, or on a disk that isn't connected,
  stays listed. Select What Left the Trash, above Select All in both menus, checks only the removals from which
  something has left the Trash, and each of those rows carries a crossed-out Trash symbol, which says Left the Trash or
  Partly left the Trash to VoiceOver and under the pointer.
- On a Not Moved entry's page, each item still where it was has Show in Finder, and a button opens each tool the items
  were to move from, where a new scan judges them again.

#### Applications

- Uninstalling Burp Suite, Community Edition or Professional, says that its root certificate, PortSwigger CA, stays
  trusted, and how Keychain Access stops trusting it.
- An app's page offers Open Uninstaller for a maker's uninstaller named for the folder the app shares with its
  product, such as Uninstall TurboVNC beside TurboVNC Viewer, and for one called only Uninstaller in the maker's
  folder in Utilities, such as Krisp's.
- Before battery, Rancher Desktop, Postgres.app, Wireshark, or SAP's Privileges goes, an app's page, several apps'
  page, and `peel uninstall` name what it leaves in `/etc` or `/opt`, such as battery's rule for `sudo`, and the
  command that removes it.
- Before battery goes, an app's page, several apps' page, and `peel uninstall` say to run `battery uninstall` first,
  which turns charging back on if battery paused it at a limit.
- Karabiner-Elements, Multipass, ESET Cyber Security, CrashPlan, Backblaze, Carbon Copy Cloner, iStat Menus, Wacom's
  tablet driver, Splashtop Streamer, OpenSC, Box Drive, Webex, GPG Suite, and Datadog Agent are left to the uninstaller
  their makers document: an app's page and `peel uninstall` name it, or say to download it from the maker's page, and
  link to the maker's steps.
- OpenSC Notify, which comes without a bundle identifier, is known as OpenSC's by where OpenSC puts it and by its
  signature's team, and is left to OpenSC's script like OpenSC. Their pages and `peel uninstall` say that the script
  leaves the p11-kit module file `/opt/homebrew/etc/pkcs11/modules/opensc.module`, and give the command that removes it.
- Uninstalling NoMachine lists the connections and recordings it keeps in `Documents/NoMachine` and its favorites in
  `.nx`, as NoMachine's own documentation names them, and leaves them for you to select.
- Avast Security, AVG AntiVirus, Bitdefender Antivirus for Mac, Bitdefender VPN, Trend Micro Antivirus, Tuxera NTFS, and
  Background Music are left to their makers' uninstallers the same way. For Tuxera NTFS that is the script its page
  gives, since its button in System Settings deletes only Tuxera Disk Manager on macOS 27.
- An app's page and several apps' page list under Commands to Run the commands a removal leaves you, such as
  `battery uninstall` or the one that removes what an app leaves in `/etc`, each with a button to copy it, since the
  question before the move can't be copied from. The alert after the move gives again those still to run, with Copy
  Details.
- A leftover whose job launchd has loaded says it can run until it moves or is stopped in Background Items, on an app's
  page, several apps' page, and from `peel uninstall`.
- Jamf Protect, Carbon Black Cloud, Cisco Secure Endpoint, Elastic Agent, CrowdStrike Falcon, and SentinelOne, which
  an organization manages its Macs with, are left to its IT administrator: their pages, the Extensions page, and
  `peel uninstall` say so, with a link to the maker's instructions where the maker publishes them, and move nothing.
  Elastic Agent, which a person can also set up for their own Mac, is left instead to the command Elastic gives,
  `sudo /Library/Elastic/Agent/elastic-agent uninstall`, on a Mac no organization enrolled. Peel asks macOS once, and
  only when it finds Elastic Agent.
- Intel Power Gadget's page says that Intel recommends uninstalling it, since it has known security flaws and Intel no
  longer updates it, with a link to Intel's advisory.

#### Orphaned Files

- This Belongs To… also offers command-line tools: the ones Homebrew installed, and the commands in `/usr/local/bin`
  and `sbin`, MacPorts' `/opt/local/bin` and `sbin`, and your home's `bin` and `.local/bin`. Two of one name each say
  where they are, and the one you choose is kept by where it is. What a tool keeps under a dotted name stays out of
  the list while that tool is installed, and Settings > Exclusions shows the tool beside its group, a command by
  its place.
- This Belongs To… is on an orphan group's page too, not only in the list's Control-click menu.
- When this Mac has other accounts and something listed is in a place they share, such as `/Library`, Orphaned Files
  and `peel orphans` say that an app another account keeps in its own Applications folder isn't visible from here.
- Once Ollama, LM Studio, or Osaurus is gone, Orphaned Files lists the folder where it kept its models, as long as no
  command of the same tool, such as the `ollama` Homebrew installs, still uses it. Nothing in it is selected for you.
- When an app Peel saw go leaves a service behind, a launchd job whose program the app's maker signed while no app of
  that maker is installed, Orphaned Files and `peel orphans` list the job's file and its program under that app, left
  for you to select. Moving both stops the job before its program goes. A program in a folder of tools, such as
  `/usr/local/bin`, is listed only when it is a link, since Peel moves nothing else from there.
- The group of an app that is gone names the uninstaller its maker documents, or where to download it, once no other
  app of that product is installed, since that uninstaller also takes what the app kept in the system. `peel orphans`
  names it under the group too, and its JSON as `makersUninstaller`.

#### Intel Software

- Intel Software also reads the commands in `/opt/homebrew/bin`, where Homebrew links a cask's command on Apple silicon,
  and names the formula or cask that installed each, with the way to the Homebrew page.

#### Package Receipts

- A receipt a maker's product left, such as Bitdefender's agent, names the uninstaller its maker documents once no app
  of that product is installed, in place of the steps to remove its items in Finder.

#### Homebrew

- Uninstalling the battery or Postgres.app cask says first what its app leaves in `/etc`, which Homebrew's uninstall
  doesn't remove, and the command that does, and for battery to run `battery uninstall` first.
- Beside the command that uninstalls a cask, the Homebrew page says when the cask's uninstall also deletes for good a
  folder that may hold what you made with the app, such as GPT4All's. Uninstalling a formula names the models the tool
  leaves in your home folder, such as Ollama's.

#### Space

- Space lists the sound library GarageBand, Logic Pro, and MainStage share, as macOS names it in its storage settings.
  Nothing in it is selected for you, and nothing moves while one of those apps is open.

#### Developer

- Developer lists the models Docker Model Runner, Handy, Osaurus, llm-gguf, and exo keep, and each model of LM Studio
  and Jan on a row of its own.
- Under a store of models, Developer gives Ollama's, Hugging Face's, and Docker's own commands to list the models and
  remove one, to copy into Terminal while the tool is on the Mac. Peel never runs them.

#### Installers and Backups

- Every row shows a day beside its size: when the item came, or when a download that never finished or an update an
  app downloaded last changed. Only backups showed one before.
- Device Firmware also lists the restore images Apple Configurator keeps, which macOS counts among iOS Files, and
  moves them to the Trash like the others.

#### Background Items

- A job's page says when no app from its maker is installed, so a job an app removed before Peel saw it left behind
  is easier to tell from one a driver or a tool runs on its own.
- A job whose program was signed by the maker of an app Peel saw go says that app has left this Mac, and Open Orphaned
  Files shows the job there with what else the app left.
- A job of an app that is gone names the uninstaller its maker documents, and so does a job a maker's product keeps
  outside its app, such as CrashPlan's service, once no app of that product is installed. Move to Trash on such a job
  says that this uninstaller also takes what the app kept in the system.
- The jobs of the agents an organization manages its Macs with say that its IT administrator removes them, and offer
  no control, no Edit…, and no Move to Trash.

### Changed

#### Home

- The greeting catches up as soon as the Mac wakes, or its clock or time zone changes, instead of waiting for the hour
  it was due to change.
- Reopen Peel comes with its reason: macOS gives Full Disk Access only to an app opened after it was turned on. Settings
  and the note on folders Peel couldn't read say so too.
- Home's rows read Open Peel at Login and Command-Line Tool, as Settings names them.
- Home's notes say the step in their title, such as Set up Full Disk Access below, and the one that asks you to allow
  Peel in Login Items & Extensions has the button that opens it. App Management reads Not known yet until Peel moves
  another developer's app.

#### Tweaks

- Finder's shortcut for hidden files, and the note that apps kept in the Dock come back, read as tips in a setting's
  note, no longer as cautions.
- A setting held for this Mac, for every account, or for every app says in its note why its switch can't be used.
- This Mac can't sleep says its command lets the Mac sleep again and runs in Terminal, and on an administrator's account
  that it asks your password.
- Turn All Off shows only while there is something for it to turn off, here and on the Shell, Git, and SSH tabs of the
  Terminal page.

#### Terminal

- When zsh, Git, or ssh doesn't answer, or Terminal's profiles can't be read, the tab says its switches are off for now
  and that Peel asks again, and when Git can't read your settings, it gives the command that shows what Git says.
- The Git tab says that turning off a setting you made yourself removes it from your Git settings.

#### History

- History and Not Moved say why they no longer list older removals: History keeps its latest removals up to 20,000
  items, and Not Moved up to 5,000. `peel history` says the same.
- History says while it keeps aside a copy of History or of its journal it couldn't read, with Show in Finder, and `peel
  history` notes each one.
- Put Back of what Peel's helper moved no longer waits for the drive after each item, which made it about ten times
  slower than the move.
- When Peel can't read its record of a removal under way, History says a removal may be missing from History, with how
  it came to this in the circled i.

#### Settings

- The + and - under App Folders and the Exclusions lists are the same height.
- Remove Peel's question says first that Peel's helper, which serves every account on this Mac, goes for all of them,
  and that Peel stops opening at login, whenever there is one. Whether the helper is there is asked of macOS as Peel
  removes itself, and Remove Peel is off while the helper is being installed, repaired, or removed, so a helper
  installed a moment before is never left behind.
- When Remove Peel needs an administrator, its advice says that dragging Peel to the Trash in Finder leaves its helper,
  its login item, and its files behind.
- The Exclusions notes say all an exclusion stops, more plainly: Peel puts nothing back into what you excluded, Homebrew
  doesn't upgrade a package inside it, and an excluded app doesn't come back from the Trash.
- Put Back in Saved Settings says why it leaves an app's settings alone, because the app is excluded or the exclusions
  can't be read, and points to the Exclusions tab.
- When a saved copy of settings goes back only in part, Settings and the Reset sheet say that the part Peel couldn't
  read or leaves alone stays as it is now, and the rest went back.
- The Command-line tool's note follows its row: it says `peel` is on your path once it is, on an account that isn't an
  administrator's, to add the line below to your shell's startup file, and while Peel offers no command, that the line
  below says why.
- Settings > General > Sidebar says how many tools are off, such as 6 more tools are available, and Choose Tools… names
  them.

#### Applications

- The note on an app whose signer changed says these are teams, who signs the app now when Peel knows, that a maker can
  change its team, as after a sale, while a rebuilt copy looks the same, and to get the app again from its maker if you
  didn't expect it.
- The Reset sheet says the old settings can also go back later from Settings > General > Saved Settings, where the copy
  stays until you move it to the Trash.
- The note on an app with a system extension reads the same on macOS 26 and 27: macOS removes the extension only when
  the app goes to the Trash in Finder, and Orphaned Files then lists what the app left. For a network extension still
  listed after that, only macOS 27 has a step in System Settings, and only there does the note give it.
- The alert after a removal says to remove or change the lines of your shell's startup files that still name what moved
  if a new Terminal window shows an error. `peel uninstall` says the same.
- Uninstalling Bear shows its group container, which holds its notes, and leaves it unselected, as Things' is.
- A channel build, such as Zed Preview, is offered its app's folders below a place named for the app, shown and never
  selected.
- Sort and Filter tells VoiceOver how many filters are on.
- A folder that holds a tool's models, such as `~/.ollama`, is no longer selected when you uninstall its app, and its
  row says why: models are a long download to get back, and the ones you made or imported may exist only there.
- What an app opens by default is one row of badges under Default App for N Kinds of Files: each names the app that
  would open those kinds once it's gone, with how many, and No app counts the kinds nothing else on this Mac opens. A
  click on a badge lists them, kinds of one name together with their extensions. Links have a row of their own. The
  section opens and closes from its heading, and starts closed.
- The note on an app that removes itself once it leaves Applications, such as Mullvad VPN, or that its maker's
  uninstaller removes, is one line, with the rest behind its circled i.
- The note about a maker's uninstaller reads Use its own uninstaller, This app is an uninstaller on the uninstaller
  itself, or Use the uninstaller from its maker for what an app left, here, in Package Receipts, Orphaned Files, and
  Background Items. Its circled i says the step, with the maker's instructions, and its buttons take the step: Open
  Uninstaller, Copy Command and Open Terminal, Open App, or Open Website.
- An app's page lists the folders macOS keeps for the app in your account's temporary folder, which nothing but macOS
  may move: unselected, outside the total, and saying macOS removes them at the next startup, as `peel uninstall` says
  too.

#### Orphaned Files

- The page with nothing to list says plainly what shows up there: files named for an app that isn't installed, and files
  of apps Peel saw removed.
- What an app left says on which day Peel last saw the app, with where in the circled i beside it, Copy Path, and
  Show in Finder while the place is still there.
- Orphaned Files lists those folders of an app Peel saw go in the same way.

#### Intel Software

- With nothing to show, Intel Software says in a sentence that it looked at your apps, what they carry, and your
  command-line tools, with every place it looked in the circled i beside the title.
- A finding's page says what to do in a few words, such as Remove it in Applications or Remove it in Finder, with why
  in the circled i and the button that leads there. A Java runtime kept in a folder has Show in Finder.

#### Package Receipts

- A receipt of 20,000 lines opens in less than half the time.
- Once a move leaves nothing of what a package installed on the disk, its page asks right away whether to forget the
  receipt too, or once the move's alert closes.

#### Homebrew

- Clean Up's question describes the formulae it uninstalls once, as the ones nothing needs anymore, and then names them,
  and the row's note says the same.
- Beside a stopped Uninstall or Upgrade, Peel says it couldn't look inside the package's folders to check them against
  your exclusions, no longer only that it can't check them.
- Why Uninstall or Upgrade is turned off, or what is under way, goes on a line under the buttons, each reason once,
  rather than between the buttons.
- The questions before Upgrade and Upgrade All say that a cask's upgrade deletes the version of the app it replaces,
  which History can't put back, and an app's page asks before it upgrades with Homebrew, saying the same.
- A folder Homebrew can't change is named in the note's title, with why in its circled i and the command that fixes it
  under it, on a package's page too.
- The note on an upgrade that was stopped offers Open Terminal beside Copy Reinstall Command.

#### Space

- On macOS 27, the link under Apple's figure for Apple Intelligence says it is how to turn its features off, in the Mac
  User Guide: it opens Apple's guide, and Peel turns nothing off itself.
- An area's page says what the area is in the circled i beside its title. How to Free It is a section of its own, its
  step on one line, with what the step does in a circled i where there is more to know.
- A size Peel doesn't know says why: Needs Full Disk Access, or Unknown when the area took longer than Peel gives it.
- The note on App Caches says how much of the folder developer tools hold, and Show Folders lists each of their folders
  with its size and Show in Finder, as the note on folders Peel couldn't read does.

#### Developer

- The note on what a tool's page keeps out of a selection says the rule first and that each row says why, rather than
  every tool's reasons in one long sentence on every page.
- Developer waits for LM Studio, AnythingLLM, and the Ollama server to quit before it moves their folders, and finds
  LM Studio's models where its settings moved them.

#### Build Artifacts

- When a scan stops early, Build Artifacts and `peel projects` say after how many folders, and that choosing the folder
  your projects are in shows the rest.
- What leaving a project out of Time Machine does is in the circled i beside the checkbox, which opens even while the
  checkbox can't be used.

#### Duplicates

- When copies are alike in where they are and in their names, the one Peel keeps is the one whose move would free the
  least, before the oldest, so moving the others frees the most: of a file and a copy macOS keeps compressed, it keeps
  the compressed one. The same holds for folders, here and in `peel duplicates`.
- Before moving folder copies, Duplicates reads all of them again in one round rather than one folder after another,
  about three times faster when each holds one large file.

#### iCloud Drive

- The note on downloads that would free nothing says first that they aren't listed, then why.
- iCloud Drive asks iCloud only about the files big enough to list, so its scan takes less time.
- When macOS kept Peel out of part of iCloud Drive, a note at the top says so, with Turn On Full Disk Access.

#### File Search

- When the list is cut short, it says the largest files come first and what apps keep in a Library folder comes last, no
  longer "yours first".

#### Background Items

- Edit… tells a job file that is gone, or a folder in its place, from a link, and says to rescan.
- A job Peel leaves alone says why in a few words, with the reason in the circled i.

#### Extensions

- An extension's page calls its category Category, and its tooltip says what lists it there and what System Settings may
  leave out.
- A system extension's page says the same on macOS 26 and 27, with the step in System Settings for a network
  extension only on macOS 27, which offers it.

#### Every page

- Peel's windows no longer go full screen, where macOS drew a line of its own across the columns: the green button zooms
  the window instead.
- Refusals end with the next step: "macOS didn't allow it" adds that Home shows which permissions Peel is missing, a
  reason that needs administrator access that Home says what the helper needs, and a copy that changed since the scan to
  scan again.
- When Peel's helper stops at a link in the tool folders that still leads somewhere, or at a job two files declare, it
  says why and what to do.
- When a background job holds what didn't move, the reason says where Background Items is, the alert after the move has
  Open Background Items, and `peel` says the Peel app's Background Items.
- Sentences across Peel say more exactly what is true, give the step to take, and call each thing by one name, such as
  Listed only for what Peel only shows, and Comes with for the app a job, an extension, or a plug-in came with.
- VoiceOver and Voice Control tell apart the buttons a list repeats on each row: Saved Settings' Show in Finder, Move to
  Trash, and Put Back, Homebrew's two Clear buttons, and Deselect beside each page of a selection.
- The words macOS shows the first time Peel reads Downloads, Desktop, or Documents say why, without listing tools.
- A removal finds what holds each item faster, and measuring a folder and searching read each name once.
- On an account that isn't an administrator's, Peel says whether its helper is installed, waiting to be allowed, or not
  answering, and that an administrator sets it up in Peel on their own account, after which this account can use it.
- The note on folders Peel didn't read says how many and why in one sentence, lists them under Show Folders, each with
  Show in Finder, and opens Full Disk Access from its own button. Pages with nothing to list, and Intel Software, say it
  the same short way.
- Every note's title is in sentence case, on the Homebrew page and in Intel Software too, while the title of a page with
  nothing to show keeps title case.
- A note says what happened in a short title, with what more there is to know in the circled i beside it, and its
  buttons beside the title while they fit, else under it. Only what you need to act stays on the page, such as the
  sentence before a command to copy.
- A page where nothing can be selected is a list to read, with no checkboxes and no Select menu, and goes back to the
  usual lists as soon as something can be selected. The bar at the foot shows only while something can be selected,
  here or on another page, and says Nothing selected until something is.
- A state, such as Notifications are off for Peel or Not known yet, is a few words, with why in the circled i beside it.
- Where macOS keeps Peel out of places it doesn't name, the note says that Full Disk Access is off, with its button.
- The notes in the circled i say what they say in fewer words, on every page.
- A folder too full for a quick look, with more than 100,000 items in one folder inside it, can be selected on an app's
  page, in Orphaned Files, and in Space, though never for you. When you move it in the app, Peel first looks through it
  whole, once, with Looked at and Stop in the bar, and it goes only when nothing there is something Peel protects.
  `peel` leaves it where it is.

#### `peel`

- `peel --help` and the help of `uninstall`, `history`, `orphans`, `projects`, and `duplicates` read once through, with
  each exit code's meaning beside it, and the manual page says the same. `peel updates` says every app Peel could check
  is up to date.

### Fixed

#### Home

- Home's note on App Management no longer says Peel can still clear an app's files without it: when macOS refuses to
  move an app, its files stay too.
- On an account that isn't an administrator's, with no helper, Home no longer says You're all set while what needs an
  administrator can't move: it says Set for this account, and that such items stay until an administrator installs,
  allows, or repairs Peel's helper.
- With the helper installed by another copy of Peel, Home says to open that copy, no longer to set the helper up below,
  where this copy has no button for it.
- VoiceOver says Warning or Info for the mark of a notice on Home, as everywhere else, rather than the symbol's name.
- The note beside Peel's login item names Open at Login, the section where System Settings lists it.
- What is free on the disk is read again each time Home appears, so it is right after a Homebrew uninstall or Clean Up.
- Side by side, Home's two halves line up on what they show: the greeting on the line of the note beside it, and the
  pair centered in the window.

#### Menu bar

- The biggest removal no longer reads as an exact size when part of it couldn't be measured: it says Over, as the total
  does.

#### Notifications

- Updates Peel finds while macOS doesn't show its notifications are told once you turn them on, no longer passed over
  as told.

#### Finder

- Uninstall with Peel is offered for an app on any disk that can be written to, not only on the startup disk. An
  installer's disk image, which can only be read, still gets nothing.

#### Tweaks

- On macOS 27, a switch's long title is no longer drawn smaller, or cut, to make room for the switch, as in Romanian
  and German.
- On macOS 27, Where screenshots are saved reads and changes the folder macOS uses now, which it keeps under a new
  name once it has taken a screenshot: Choose… changed a setting macOS no longer read, and the row could show a folder
  screenshots never went to.
- While the Screenshot app saves to the Clipboard, Preview, Mail, or Messages, the folder row says so and how to save to
  a folder again, instead of naming a folder that isn't used.
- On macOS 27, a Finder tweak's note and the Turn All Off question no longer warn that restarting Finder stops a copy it
  is making: there the copy goes on to the end.
- Choose… for the screenshot folder opens as a sheet of the window, so nothing else on the page can be pressed while it
  is open, and the row says when the folder chosen can't take screenshots.
- The note on a row that shows a folder or a name, such as where screenshots go, says Peel shows there what you change
  in macOS, no longer that a switch the row doesn't have follows it.

#### Terminal

- On macOS 27, a switch's long title on the Terminal and Shell tabs is no longer drawn smaller to make room for the
  switch.
- The Shell tab's Turn All Off no longer promises macOS's own prompt: what your own `.zshrc` sets still applies.
- With ZDOTDIR set, the Tools tab names the `.zshrc` zsh reads, no longer `~/.zshrc`, and says so when Peel can't tell
  which one it is. While Terminal opens bash or another shell, it says the lines of its tools for the shell, written
  for zsh, don't apply, as the Shell tab does.
- The Tools tab's link to each tool's page, in the tool's note, can be opened with VoiceOver and, with keyboard
  navigation on, from the keyboard.
- On a Mac without Homebrew, the Tools tab's brew.sh link has the 20-point target every link has.
- The Shell tab no longer counts Peel's line as read where zsh wouldn't run it: with `~` inside double quotes, or after
  a `#` that begins a comment.
- The Git tab also reads `~/.config/git/config` and the settings file of the installed Git. A switch set there and not
  in `~/.gitconfig` is left to you and says where it is set, and turning one on no longer writes what changes nothing.
- The SSH tab counts Peel's `Include` as read only where ssh reads it for every server: before any `Host` or `Match`, or
  under `Match all` or `Host *`. Anywhere else it gives the lines to add.

#### History

- Put Back says when an empty folder was made where an item goes back, often by the app that uses it, and to quit
  that app and move the folder to the Trash first, instead of failing without saying why.
- On exFAT and FAT32 disks, History no longer takes an empty file Peel put in the disk's Trash for gone once the disk
  is plugged in again, nor, on FAT32, everything there once the Mac's clocks change for summer time or another time
  zone, and Put Back brings them back.
- The first empty file moved to the Trash of a freshly formatted card or stick is recorded in History, no longer
  reported as something else that was at its place.
- Each item is written down before it moves, and a removal stops when that can't be done, as on a disk that just filled
  up, so what moved reaches History even if Peel quits before writing it.
- An item in the Trash of a disk that shares its volume with another disk plugged in at the same time, as a clone does,
  or an exFAT card formatted in the same second as another, is no longer looked for on the other disk, so History no
  longer takes it for gone and Put Back finds it.
- When the record of removals under way can't be read, History no longer says it was damaged and started again: it says
  Peel couldn't read that record, and that what a removal cut short moved is in the Trash but isn't listed.
- Each item's line in the journal reaches the drive before the item moves, so a power cut can't keep a move History
  can't put back.
- Putting back one item of an uninstall brings back the folder it sat in from the Trash, rather than making a new one,
  in the app and in `peel restore`, when that folder went to the Trash empty: one that went holding more stays there.
- Nothing moves while the lock beside History or its journal can't be opened, and the page and `peel` say which file
  stops it; two writers at once no longer lose a count of the lifetime totals.
- Clearing the refusals while another is written no longer stops both for good.
- Put Back says when it brought a job's file back and launchd didn't start the job again, with launchd's answer, here
  and in `peel restore`.
- Once something comes back from History, an app's page, several apps' page, and the Homebrew page read again what they
  show.
- Items moved to the Trash of a disk that isn't connected can be forgotten, after a question of their own: if the disk
  comes back, what is in its Trash can only be dragged out in Finder.
- Forget stays off while Peel holds every removal, as Put Back does.
- After a Put Back that stopped partway, History no longer says that the items it had already put back left the
  Trash.
- What moved while History couldn't be written, as on a full disk, goes into History as soon as History can be written
  again, while Peel still runs, rather than at Peel's next launch.
- After a Move to Trash of items from several pages, Not Moved lists every item the alert says stayed, no longer one
  fewer.
- History no longer flashes a spinner while it reads its list for the first time: the spinner shows only after 150 ms,
  as Peel's other busy marks do.
- Under one item on a disk that isn't connected, History says to connect the disk to put it back, not them.

#### Settings

- Watch the Trash tells of an app you throw away with the folder it's kept in, as Adobe's, Python's, and TeX's are,
  once Peel has listed it.
- Watch the Trash goes on watching another disk's Trash once it appears or is made again, so the first app thrown away
  from a disk with no Trash yet is seen too.
- Watch the Trash tells of an app thrown away while the disk image it came on is still mounted: the copy there isn't
  one that's installed.
- When the Trash can't be read because of its own permissions, as a `.Trash` that `sudo` left owned by root, Settings
  says so, no longer that Peel needs Full Disk Access.
- Watch the Trash opens and lists each Trash away from the window, so a disk that sleeps, or a network volume that
  stopped answering, no longer freezes Peel when the watch starts or the list of apps changes; a Trash that doesn't
  answer is left unwatched.
- Watch the Trash no longer tells of an app `peel` is moving to the Trash as one you threw away.
- A path written by hand into the exclusions file, such as `/Users/name/Project`, is left alone, and an entry Peel can't
  read is kept in the old file, set aside the next time the list changes, no longer dropped without a trace.
- Privacy no longer says the App Store is asked only about apps bought there: it is asked about every app installed from
  it, free ones too. It also names the Homebrew page where it said there.
- Installing, repairing, or uninstalling Peel's helper, from Settings or from Home, tells VoiceOver how it went.
- The note under Hide from the Dock says that macOS may hide Peel's menu bar item when the menu bar is full, and that
  Peel then opens from Finder or Spotlight.
- App Folders takes a disk of apps, such as an external SSD, no longer refusing it as a whole disk. It refuses the
  startup disk, the home folder's disk, and a disk holding a copy of macOS or a Time Machine backup, saying for that
  last one to choose the folder of apps on it. A folder linked into an Applications folder is read where it leads.
- An account that isn't an administrator's is no longer offered Uninstall Helper, which only an administrator can do:
  it asked, showed Uninstalling…, and then did nothing. A change of the helper this account can't make now says why.
- Put Back of saved settings no longer waits for an app whose only part still running is an extension, which no
  Quit button can end.
- When this account can't move Peel from where it is, Remove Peel says who can: the account Peel belongs to, an
  administrator, or Finder with an administrator's password.
- When the helper went before Peel, Remove Peel lists the helper's folder in `/private/var/db` that stays, with the step
  that removes it in Finder, and what the helper couldn't take with it no longer says to repair the helper.
- Settings > Exclusions says how many entries of the saved list couldn't be read.
- Putting back saved settings leaves alone an app excluded by the folder it is in, as a reset does.
- When Homebrew removes Peel, Settings says that a `peel` link only an administrator can move stays.
- When Remove Peel can't move Peel after the helper went, its alert says the helper is already removed for every
  account, and where to install it again.
- When Peel's helper stops answering partway through Remove Peel, the last alert no longer asks to repair the helper
  once Peel is in the Trash: it says how to remove what the helper left.
- Settings > General > Homebrew shows the chosen `brew` as it is now each time Peel comes forward, such as one on a disk
  that was ejected or connected again.

#### Applications

- The icons in the list no longer flicker and keep several processors busy while the Mac is short of memory: Peel
  keeps them until an app leaves the list or changes.
- An app's page and several apps' page no longer read a folder of a million files whole at every click, which took a
  minute and gigabytes of memory: a folder with more than 20,000 items is left out, and the page names it, says
  what that means, and offers Show in Finder. It names such a folder only where what an uninstall takes could be: a
  place Peel searches itself, a folder that carries the name of the app or of its maker, or one that holds something
  Peel found for the app. `peel leftovers` and `peel uninstall` go on naming every folder Peel left unread, but one
  named for another app, which can't hold this app's files. When the search inside other folders stops early, the
  page names the folder that holds too many, not the whole place it was searching.
- A path a Homebrew cask names with `**` no longer reads whole a folder of a million files under it: each folder is
  counted first, the page names one it did not read or looked into only in part, and `peel leftovers` and
  `peel uninstall` say it too.
- A folder that holds a folder of a million files no longer takes minutes at every click and at its move while Peel
  looks inside it for what it never moves: that look reads no folder of more than 100,000 items, and what holds one is
  never selected for you, with its reason, there, in Orphaned Files and in Space.
- An item replaced after the scan, such as a folder swapped for a link, is no longer moved and written in History as
  what the scan found: it stays, and Peel says it changed since the scan, on an app's page, on several apps' page,
  for a reset and in `peel uninstall`.
- After an uninstall, the page no longer keeps the window waiting while it reads code signatures to learn whether Peel
  has App Management.
- An app shown from outside the app folders, through a `peel://` link, a drop, or Finder, is looked for away from the
  window at every reading of the list, so one on a disk that stopped answering no longer freezes Peel.
- An app's page, `peel leftovers`, and `peel uninstall` no longer say Peel couldn't look inside a folder macOS keeps for
  another account, such as one in `/Library/Caches/Desktop Pictures` on a Mac with a second account.
- Without Full Disk Access, an app's page, `peel leftovers`, and `peel uninstall` no longer name `/Library/Bluetooth`
  and `/Library/Trial`, folders macOS keeps for itself, among the folders Peel couldn't look inside, or suggest Full
  Disk Access for them.
- An app's page, several apps' page, Package Receipts, and `peel uninstall` no longer move the file of a background job
  that waits for the app to leave, or what holds the program it runs, such as LanguageTool for Desktop's uninstall
  helper: moving them stopped that program just as the app's move started it. Both rows stay and say why, and the
  question says that the program starts.
- Uninstalling TeamViewer Host leaves what TeamViewer's uninstaller removes to it, and the question says that the
  uninstaller opens, as it does for TeamViewer.
- Uninstalling BlueStacks or BlueStacks Air multi-instance manager says first that the cleanup BlueStacks installs then
  deletes the other app and the data BlueStacks keeps for every account in `/Users/Shared`, and leaves what that
  cleanup removes to it.
- An app's page and several apps' page can uninstall NoMachine while its server runs from inside the app, and say
  first that NoMachine's own service then uninstalls it as an administrator, without asking, and that NoMachine
  Uninstall asks for a password to delete the accounts NoMachine made. What that service removes is left to it.
- When Mullvad VPN, Citrix Workspace, TeamViewer, BlueStacks, or NoMachine has its background items turned off in
  System Settings, an uninstall no longer says that the app's own uninstaller runs once it moves, and lists what that
  uninstaller would remove as any other leftovers, since macOS runs none of it then.
- Uninstalling SAP's Privileges while its system extension runs no longer fails as not permitted: the extension keeps
  anyone from moving the app, so an app's page, several apps' page, Package Receipts, the Homebrew page, and
  `peel uninstall` say to turn it off first in System Settings > General > Login Items & Extensions, and then move
  Privileges as any app.
- An app with a system extension macOS runs for an app bundled inside it is listed with nothing selected, and its page
  says to turn the extension off first in System Settings: macOS keeps such an extension whoever moves the app, Finder
  included. The page sees the extension off as soon as you come back to Peel, as several apps' page and the Homebrew
  page do.
- An uninstall no longer selects Prism Launcher's folder, with every instance's saved worlds, Chatbox's conversations,
  Helium's profiles with their saved passwords, the files Google Drive for desktop couldn't upload, or the backups
  another computer sent to CrashPlan: each is listed and left for you to select.
- The lines of the shell startup files that still point to what moved are also looked for in `.bash_login`, and in
  tcsh's `.tcshrc`, `.cshrc`, and `.login`.
- `peel uninstall` names a maker's uninstaller to open without a slash at the end of its path.
- When macOS doesn't recognize an app whose privacy permissions an uninstall was to reset, the alert names it, and any
  others with it in one sentence, and says to turn their access off in System Settings > Privacy & Security. It wrote
  a paragraph for each app, and named none when there was only one.
- Resetting an app's privacy permissions, as an uninstall, the Reset sheet, or the More menu does, also works for an
  app macOS no longer knows, such as one kept outside the Applications folders: Peel tells macOS about the app first, as
  Finder does when it shows one, so macOS can find it.
- Copy Command on the page of Herd, GlobalProtect, Cloudflare WARP, or Background Music, and `peel uninstall`, name
  the maker's script where the app is, such as `~/Applications`, not always in `/Applications`. A maker's script
  or uninstaller that isn't on the Mac is no longer offered, and neither is one something other than its maker or the
  system could have changed: a script inside the app only while the app's whole seal holds, one elsewhere only while
  it, every folder above it, and what it leads to through a link are root's alone, and an uninstaller only when the
  app's own team signed it. The page then says, as `peel uninstall` does, where the uninstaller is, or that Peel can't
  vouch for the one on the Mac.
- A link named like an app leads to the app it points to, as it did for an app already in the list: the list no longer
  shows the link as an app, and a link opened from Finder, `peel://`, a drop, or `peel uninstall` no longer opened a
  page that selected the app's own files while only the link would move. A link thrown into the Trash no longer counts
  as an app that left. A folder named like an app whose Contents, or whose wrapper of an iPhone or iPad app, leads to
  another app's is no app either.
- Uninstalling an app also moves the alias that leads to it in `/Applications` or your home's Applications folder, a
  link or one Finder made, which led nowhere once the app went, on an app's page, several apps' page, and
  `peel uninstall` alike.
- An app's update feed that names thousands of languages for one release, or release notes with hundreds of HTML tags
  open inside one another, no longer makes Peel quit unexpectedly while it checks for updates, in the app and in
  `peel updates`.
- An app's page opened from Finder, a `peel://` link, the Dock, or a drop on the list right after Peel starts waits
  until Peel has read your apps, so it no longer selects files another installed app uses, and the app no longer
  shows twice in the list when the path it was opened with is written another way.
- An app installed by hand is no longer told of another product's version as its update, with that product's page, nor
  shown its files for review, when Homebrew's catalog has another maker's cask that installs an app of the same name:
  a cask that quits nothing counts for an app only while what its paths are named for is this app's or its maker's,
  or names no app at all, in the app and in `peel updates` and `peel leftovers`.
- A copy kept on another line of its product, such as Firefox ESR or an older major version, is compared with that
  line's version in Homebrew's catalog, no longer with the newest line's.
- Uninstalling an app no longer selects a file named after another installed app's identifier and a dash or an
  underscore, such as `org.example.Folio.Express-custom.plist` while Folio Express is installed: it's that app's, and
  its own page lists it.
- When an app is the last of its maker's, an app's page and `peel leftovers --all` no longer list a folder macOS keeps
  under the maker's name as the maker's, such as `/Library/Google` or `/Library/Application Support/Mozilla`, which
  every Mac gets from Apple, and `peel uninstall` no longer says Orphaned Files will list one for an administrator.
- On a Mac an organization manages, the settings a configuration profile puts in `/Library/Managed Preferences` are no
  longer listed as an app's leftovers, nor left for an administrator once the app goes.
- An app from the App Store finds the files named by its own identifier, Apple's own App Store apps included, whatever
  team Apple signed them with.
- Open Uninstaller is offered only for an uninstaller inside the app or one its own team signed, no longer for an app
  merely named like one beside it or in an Applications folder.
- An update's panel says the update came with no notes only once they were asked for and none came, and says when no
  server answered that Peel asks again later.
- An app whose Info.plist macOS's privacy protection keeps from Peel is named as such, with where to allow Peel, no
  longer as one whose permissions are closed.
- Uninstalling an app, on its page, on several apps' page, or with `peel uninstall`, no longer asks you to quit it when
  only one of its extensions runs, and ends the extensions still running from it once it is in the Trash.
- In Shortcuts, two copies of one app show where each is, and a Shortcut opens the copy you chose, no longer always the
  first.
- A `peel://open` link whose path is longer than a file's can be is refused, no longer shown whole in an alert taller
  than the screen.
- Uninstalling an app takes a background job whose program the app keeps among its own files, such as in its
  Application Support folder, along with that folder, no longer leaving the job behind pointing at a program that's
  gone, and shows one that only names the app among its arguments for you to look at.
- An installer's receipt goes with an app only when it names the app's own identifier or carries on one at least three
  parts long, so an app whose identifier is short, or not an identifier at all, no longer takes the receipts of other
  packages that begin the same way.
- An app's page shows a group container the app doesn't declare, such as one an extension or an older version left,
  for you to look at, judged by the identifier it carries.
- For an app whose identifier has two parts, such as `md.obsidian`, an app's page shows the files named by that
  identifier and more, such as `md.obsidian.ShipIt`, for you to look at.
- Uninstalling an app finds the links into it in every folder commands run from, MacPorts' `/opt/local` and your home's
  `bin` and `.local/bin` included, and a link written in other capitals or leading there through another link. Peel's
  helper takes one that leads nowhere from MacPorts' folders as it does from `/usr/local`'s.
- When the file that remembers where an app's Dock icon was can't be read whole, Peel keeps what it can and sets the
  rest aside, so the icon leaves the Dock again; when an icon stays, the alert after the move says why. On a Mac where
  a profile sets the Dock's apps, Also remove from the Dock isn't offered.
- Removing a stray copy of an app no longer resets the privacy permissions of the copy that stays: macOS keeps one set
  for every copy, so Also reset privacy permissions waits until no other copy stays, and its note says why.
- An app's page shows a folder that begins with the app's name for you to look at whatever separates the name's words,
  such as `tide-pool-sdk` for an app called Tide Pool.
- An app whose name is two characters in Chinese, Japanese, or Korean, such as 抖音, finds the folders named for it, and
  shares them with another app of its maker whose name begins the same way.
- While an app is its maker's last, its page also shows for you to look at the maker's folder in Preferences, a file
  named for the maker, such as `elgato.log`, and what is named exactly for the maker's domain in the app's identifier,
  such as `org.example.plist`.
- An app's page and several apps' page stay until their removal ends. Peel reading the app folders again partway took
  the page away with its progress, and a new page could offer the apps still waiting.
- Several apps' page reads each folder once for all the apps you chose, rather than once for each, so twenty apps are
  ready in about half the time.
- An app's page asks `pkgutil` about the app's receipts once rather than twice, and asks nothing more of your account's
  packages when it has none.
- The Source filter calls an app that came from none of the other sources Other, no longer Downloaded, since Peel
  doesn't know it was downloaded, as the exported list already said.
- Reset Privacy Permissions… in an app's More menu tells VoiceOver how it went, and so does a Reset that only reset the
  app's privacy permissions.
- A leftover that is a link, such as a data folder moved to another disk and linked back, says where it leads and that
  moving it moves only the link, where it read as an empty folder.
- After a removal, a line of a shell startup file that names the app with an accented letter is found however the letter
  was typed, and a comment at the end of a line is no longer named as a line that still points to what moved.
- Several apps dropped together on Peel's icon in the Dock open one page for all of them, as a drop on the list does,
  no longer the page of whichever came last.
- An app whose name ends in `.APP` or `.App`, which macOS opens as an app, is listed, opens from Finder, a `peel://`
  link, or a drop, and goes like any other, while a folder named only `.app` isn't taken for one.
- An app built for iPhone, iPad, Apple TV, or Apple Watch, as Xcode leaves one in a build folder, is said to be built
  for another Apple platform, no longer to have no Info.plist.
- Uninstalling the Ollama app, Cherry Studio, Handy, Chatbox, LM Studio, AnythingLLM, Osaurus, MacWhisper,
  superwhisper, VoiceInk, or Buzz no longer selects the folder where it keeps conversations, transcripts, or recordings
  that exist only on this Mac: each is shown with its reason and left for you to choose, as for the other AI apps.
- On the page of several apps, a file two chosen apps share stays deselected while either of them stays, no longer
  coming back selected when you select the first one again, which Move to Trash would then have taken. A file you
  select or deselect yourself while its app stays is left as you left it.
- A version the App Store lists that needs a newer macOS than this Mac's is no longer announced as an update, with a
  badge, a count in the menu bar, and a notification, since the App Store doesn't install it here.
- The Reset sheet no longer says an app is open when only an extension of it runs, such as a Finder or a Safari
  extension: Reset stayed off, and Quit asked the extension to quit, which it never does.
- An update whose link leads to its notes no longer says it came with none: the panel shows the link.
- Filtering the list by where apps come from follows what Homebrew installed once Homebrew is read.
- An app whose Info.plist leads nowhere, is a folder, or is too large no longer keeps Orphaned Files from listing
  anything.
- Mullvad VPN's uninstaller, whose path holds a space, is given as a command that runs, on its page and from
  `peel uninstall`.
- Several apps' page says when a place held more folders than Peel looks inside, and its total counts only what can be
  selected now, as an app's page does.
- The list names a chosen app folder Peel no longer looks in, with a way to Settings.
- A file you selected of an app that stays says the app it belongs to stays where it is, no longer Not selected, on an
  app's page and on several apps' page alike.
- An app on a disk mounted read only is no longer said to need an administrator and Finder: its page, and several
  apps' page, say the disk can only be read and leave the app and its files where they are.
- When History can't record a removal, as on a full disk, the alert after it says so, on an app's page and on several
  apps' page.
- After a removal, the lines of the shell startup files that still name what moved include those of the .zshrc a
  ZDOTDIR given after a condition on one line points to.
- A long list of extensions in what an app opens by default breaks between two extensions, no longer inside one.
- The Reset question says the app opens without it, not without them, when one item is selected.

#### Orphaned Files

- A folder swapped for a link after the scan stays, as on an app's page, in the app and in `peel orphans --remove`.
- Orphaned Files no longer reads a folder of a million files whole: it names the folder it did not look inside, or
  looked inside only in part, in a note at the top of the list, where the note no longer sits over the rows.
- A file named like an app in an Applications folder no longer counts as an app Peel couldn't read, which left Orphaned
  Files and `peel orphans` listing nothing.
- An alias in an Applications folder that leads to an app that's gone is listed under that app, and one that leads to
  an app on a disk that isn't connected is left alone.
- Your account's temporary folder lists only what came with an app Peel saw go, as the plug-in folders do. A file a
  command-line tool left there under a dotted name was listed as an app's that no app claims.
- Orphaned Files and `peel orphans` no longer name a folder macOS keeps for another account among the folders Peel
  couldn't look inside.
- Without Full Disk Access, Orphaned Files and `peel orphans` no longer name `/Library/Bluetooth` and `/Library/Trial`,
  folders macOS keeps for itself, among the folders Peel couldn't look inside.
- What an App Store app left under its own identifier is listed once Peel saw it go, Apple's own App Store apps
  included.
- An app on another disk stays installed when another disk of the same name is plugged in, or its disk comes back under
  another name: Peel knows each disk by its volume, so the app's files, those of its helpers and its groups, and a
  link into it, are no longer listed as left by an app that's gone.
- A file named by an installed app's two-part identifier and more, such as `md.obsidian.ShipIt` beside Obsidian, is no
  longer listed as left by an app that's gone.
- A link that leads into an app that's gone is listed from MacPorts' and your home's command folders too, and when it
  leads there through another link.
- What an app whose name is two characters in Chinese, Japanese, or Korean left is listed once Peel saw it go.
- A tool's cache the Developer page lists, such as Carthage's or Vercel CLI's, is no longer listed as left by an app
  that's gone, unless Peel saw that app go. A folder holding what that page never recommends, such as R's folder with
  renv's package store, says so, isn't recommended, and is never called sure from its dates, since projects only read
  such a store.
- Orphaned Files and `peel orphans` ask only the apps that could own each item, so a Mac with hundreds of apps is
  read much faster.
- A file that is a link says where it leads and that moving it moves only the link.
- One entry of This Belongs To's list that this version can't read no longer brings every group back: each entry is read
  on its own, and one another version wrote stays as it was.
- The folder where the `llm` command keeps its API keys and a log of every prompt is shown with that reason and never
  recommended, no longer as left by an app that's gone.
- A launchd job that runs something from a disk that isn't connected, such as one started when a backup disk is
  mounted, is no longer listed as left by an app that's gone, and neither are the files named for it.
- The plain folders macOS keeps at the top of every Library, such as `~/Library/Developer` and `~/Library/Sharing`, are
  no longer listed under a gone app of the same name.
- When the list of files given to an app or a tool can't be read, the page says so, with the way to Settings.
- `peel orphans` no longer counts as movable, in a group's figure or its JSON, what only an administrator can move, and
  says why each such row stays.
- A file on a disk mounted read only is no longer listed under Needs an Administrator: its row says the disk can only
  be read.
- What an installed launchd job runs is no longer listed when it is named otherwise than the job: its program, the
  script or program it starts through a shell, an interpreter, or `env`, the jar it runs with `java -jar`, what it opens
  with `open`, or a folder holding one. Moving it left the job with nothing to run.
- The reason at the head of a group takes more lines rather than being cut, as it was in French and German at the
  narrowest window.

#### Intel Software

- A program file whose header places one of its parts beyond the end of any file no longer makes Peel quit
  unexpectedly as it reads what the file is built for.
- An app that asks macOS to open it as Intel stays listed after Peel reads your apps again.
- On an Intel Mac, the notes on what Peel couldn't read say what's there may be built for Intel only, no longer that it
  may need Rosetta.
- A plug-in or a driver whose extension is written in capitals, such as `.PLUGIN`, is read as one.
- A job's program named through Homebrew's opt link, as `brew services` writes it, is listed once.
- What an Intel Homebrew installed names its formula and Homebrew's step, with a way to the Homebrew page, no longer the
  advice to move its folder in Finder.
- Each command's row says the folder it was found in, unless it names the Homebrew package it comes from.
- The note of the Intel only badge no longer says a plug-in needs Rosetta where nothing on macOS loads it anymore.

#### Package Receipts

- Moving an app from its receipt says first, as the app's own page does, that its root certificate stays trusted,
  what its maker's command undoes, and what it leaves in `/etc` and `/opt`, such as SAP Privileges' path in
  `/etc/paths.d`.
- Receipt Only, a package's page, and the question before Forget All say that nothing on a package's receipt is
  left, no longer that nothing the package put on your Mac is: a receipt lists the files in the package, not what
  its install scripts put in place.
- Forget Receipt asks by what the package left on the disk, not by its apps: a package that left a driver or a tool
  keeps the long question, with Return on Cancel, and a receipt with nothing left says so.
- When macOS doesn't answer which packages are installed, the page says so and to rescan, no longer that a question
  about one package went unanswered.
- Asking to quit several of a package's apps before removing them asks in the plural, as several apps' page does.
- What a package put inside an app is listed and stays, no longer offered on its own: Peel moves an app only whole,
  and Put Back wouldn't have put it back.
- A package that wrote only inside an app, such as a plug-in placed in the app's own folder, no longer has the whole
  app offered and recommended as its own: the page lists what the package put inside the app, which stays.
- A sign-in plug-in alone in `/Library/Security/SecurityAgentPlugins`, as it usually is, is offered as the plug-in and
  stays with its reason, no longer as the whole folder with the steps to drag it to the Trash.
- A folder macOS makes on every Mac, such as `/Library/Java/JavaVirtualMachines` or the Keyboard Layouts folder of a
  home, is no longer offered as one package's: the page offers what the package put in it, from macOS's own record of
  the folders it makes, and once that is gone the receipt says nothing on it is left.
- The note on what needs an administrator leaves out what Peel won't move, and a file a package put in `/usr/local`
  says, on every page, that Peel moves only an app's links and Homebrew's records from there, no longer that it is part
  of macOS.
- Before a receipt's apps move, Peel asks to quit only what an app's own page asks, no longer an extension of the app
  or a job launchd only starts again.
- An app inside a folder a package installed whole is asked to quit, and taken out of the Dock, as a selected app is.
- A receipt that lists only folders every package shares reads as a package placed by its scripts, no longer as Receipt
  Only with nothing left.
- Forget All forgets this account's own receipts without the helper, and its question says the receipts of packages
  installed for every account stay until the helper can move them.
- The empty page says it lists packages installed for every account and for you alone.

#### Homebrew

- With a `brew` chosen in Settings from a folder of its own, every command Peel gives you to run in Terminal names
  that `brew` by its whole path: the upgrade and uninstall commands to copy, the one that takes a cask off Homebrew's
  list, a tool's install line on the Terminal page, and the hints of `peel`. Plain `brew` could run another Homebrew
  there, or none. So do they while two Homebrews are on the Mac, and one in `/usr/local` on a Mac with Apple silicon
  runs through `arch -x86_64`, as Peel runs it.
- While the file that says which `brew` you chose in Settings can't be read, Peel runs none, and Settings, the
  Homebrew page, and the Terminal page say so: before, it ran the one in `/opt/homebrew` or `/usr/local` instead.
- What Check Health found shows each of Homebrew's lines whole: a sentence under a finding's summary was cut in the
  middle, as for a path.
- A cask whose definition nests lists hundreds deep no longer makes Peel quit unexpectedly as it reads what Homebrew
  answers. What sits deeper than any cask writes is left out.
- A cask with no app whose packages macOS has no receipt for is no longer said to be gone: the receipts may only have
  been forgotten, as Forget Receipt does, and its page now says so.
- Forgetting a cask whose apps are gone also takes the links into it from MacPorts' and your home's command folders,
  and those that lead into it through another link.
- The command that gives a Homebrew owned by root back to this account names the account, so an administrator who
  runs it after `su` gives the folder to the right account.
- When Peel stops before starting Homebrew, as when a package left Homebrew's list or Peel can't tell which formulae
  your exclusions keep, the sheet says Peel didn't run Homebrew, no longer that Homebrew couldn't finish, and an app's
  page sends no notice of a failed upgrade.
- The Dependency badge says Homebrew installed the formula for another package, no longer that another package needs it,
  which Clean Up on the same page could contradict.
- A cask's page says Forgetting… while Peel forgets the cask, no longer Running Homebrew…, since Homebrew doesn't run
  then.
- The note beside Known Vulnerabilities no longer says Homebrew checked the installed version when it checked the
  current one.
- After you choose another `brew` in Settings, the page forgets every package of the other Homebrew, even when the new
  one has no package list yet, so Uninstall can no longer run the new `brew` on a package of the same name there. The
  commands the page gives name the new `brew` from the start.
- Stopping an upgrade, or a command that ran past its time, now also stops the download, unpacking, or build Homebrew
  had started, as Control-C does in Terminal: they went on after the page said Homebrew had stopped.
- A stopped upgrade's output ends with Peel's sentence in your language, no longer in English.
- When `brew` doesn't answer, the page says Homebrew couldn't be read, with what `brew` said, no longer that its list of
  packages isn't on this Mac.
- Upgrade says which formula excluded in Settings an upgrade would take with it, and Upgrade All leaves such a package
  out.
- Forget Cask and Forget All leave out a cask the exclusions keep, as Uninstall does.
- On an account that isn't an administrator's, a cask whose step needs an administrator's password says Homebrew stops
  at the password, and that the command works from an administrator's account that can change this Homebrew.
- Upgrade and Uninstall ask the exclusions again as they start, and run nothing for a package the exclusions keep.
- Uninstall is no longer turned off for a formula because a formula it uses is excluded: only the package's own
  exclusion stops it.
- After Stop, an upgrade ends as stopped: the sheet with Homebrew's output says Homebrew stopped, rather than that it
  couldn't finish, an app's page says so too and sends no notification, and a stop between Upgrade All's two calls no
  longer counts as a finished run.
- A cask from a tap Homebrew does not trust says why Homebrew offers no newer version for it, with Homebrew's command to
  trust that cask, rather than looking up to date.
- The Homebrew page notes a stopped upgrade also when Homebrew left an empty folder where the app was.

#### Space

- Homebrew Data, TeX Live, .NET SDKs, Wine, and an area whose app is gone say they are removed by hand in Finder, no
  longer that their own app or tool manages them. Simulators, whose devices go through Xcode, says to install Xcode
  again.
- The iCloud Drive area's hint names the iCloud Drive page's Remove Downloads, no longer one file at a time.
- The line on AI models says it counts what the Developer page lists, no longer every model on this Mac.
- The Logs area says the crash reports go one by one and the folder they sit in stays, no longer that only the reports
  are offered.
- With the home folder on another disk than macOS, Space shows a band for each disk, named, the startup disk first
  with the snapshots kept on it, no longer the home's disk beside the startup disk's snapshots.
- Homebrew Data no longer says that no installed formula names a folder an installed formula keeps its data in, such
  as MariaDB's `mysql`: the note shows only once Peel has read where every installed formula keeps its data.
- The iCloud Drive area counts all that iCloud Drive keeps: Desktop and Documents kept in iCloud, and the folders apps
  keep there.
- What a service wrote in the last 15 minutes is read again right before a move, so a selection carried from another
  page leaves it.
- Only a released .NET SDK counts as newer: a preview no longer gives the stable SDK in use the note that a newer one is
  installed.
- Homebrew Data reads the name of a folder a formula keeps under `var` without the punctuation of the sentence it ends.
- On macOS 27, the notes above Space's list, such as what macOS clears by itself, take the lines their words need, no
  longer cut off on one.
- App Caches no longer asks you to quit a part of macOS, such as AuthenticationServicesAgent, to include its folder:
  macOS starts its own processes again, so that folder stays as macOS's own.
- On macOS 27, Space says how much Apple Intelligence can keep only while Apple Intelligence is turned on.
- Opening an area whose folder holds more items than a scan reads lists that folder as one row left alone, rather than
  reading it for minutes.

#### Developer

- A tool's cache kept on another disk through a link, such as DerivedData on an external drive, is named on the tool's
  page, in the list, and by `peel caches`, no longer left out without a word. Peel still doesn't follow the link.
- Tart's pulled images and IPSW downloads are listed on their own, no longer the whole of `~/.tart/cache`, which also
  holds the disks Tart's stacked machines start from and never downloads again: Select Recommended no longer takes them.
- A store of model weights no longer says only that its models are a long download to get back: a model you made or
  imported with the tool is only there.
- GPT4All's unfinished downloads are no longer counted as models.
- Julia's artifacts are listed and never selected: Julia doesn't download a missing one again by itself.
- Where `.yarnrc` moved Yarn's cache, only a folder that holds what Yarn writes is taken for it.
- A project an editor opened at the top of an external disk is no longer called gone while the disk is away.
- A folder Developer lists by its entries, such as DerivedData, stays on the page when its entries can't be read, with
  why its size isn't known.
- ModelScope's models and datasets, kept under `~/.cache/modelscope` since its SDK 1.38, are listed and never selected.
- A folder Developer lists by its entries is counted first, and one too full to read is a row of its own.

#### Build Artifacts

- With no folder chosen, the usual places for projects on the Mac are listed under Choose a Folder…, a row each
  with its own Add button, in a list that scrolls when it holds more than the column has room for. Before, their
  buttons ran past the sidebar and the next column.
- A repository whose index file is cut short no longer makes Peel quit unexpectedly. Its build folders are listed, not
  selected, as in a repository whose list of tracked files Peel couldn't read, in the app and in `peel projects`.
- The state Terraform or OpenTofu keeps of what it made, the only copy with a local backend, and a folder that holds
  it are listed and not selected, on every page, File Search included: inside `.terragrunt-cache` it was suggested.
- A folder that only a cache tag marks, with no kind Peel knows behind it, is no longer suggested, and the Time Machine
  switch no longer leaves it out of backups: people tag their own big folders so backup tools skip them. It is still
  listed as marked as a cache.
- A Python environment with no project file beside it, or a conda environment made in a folder, is listed as an
  environment and not walked into: the `__pycache__` folders of its packages no longer show as projects.
- A `.serverless` folder that holds a Serverless Components deployment's state is listed and not selected.
- Only `.turbo/cache` is offered: the rest of `.turbo` keeps the link `turbo link` makes to a remote cache.
- A project's `.gradle` folder that holds the JDK Android Studio chose for it, in `config.properties`, is listed and
  left unselected.
- Each folder the walk reaches is counted first, and one holding more than a scan reads is named on the page and in
  `peel projects`, with a way to it in Finder.

#### Installers and Backups

- An installer is known as an installed app's when that app's name is two characters in Chinese, Japanese, or Korean.
- A disk image named for an installed app and a year or a word, such as Keynote 2019.dmg, counts as that app's
  installer only when something on it says it was downloaded. Otherwise it may be your own image with your work
  inside, so it is no longer suggested, and its row no longer says the app is installed.
- Peel's own downloaded update is no longer a row: Peel installs it when you choose Install Update.
- An installer copied on the same disk, which shares its storage with the original, is listed with what moving it frees,
  and its note says why that is less.
- iPhone and iPad backups kept on another disk through a link are listed. A folder closed by its own permissions, or a
  link to a disk that isn't connected, is named as one Peel couldn't look inside, with Full Disk Access suggested only
  when macOS kept Peel out, and a folder Peel moves from that is a link is said to be kept elsewhere.
- When macOS doesn't say which disk images are open, a disk image is left unselected and refused when moved, with why.
- The summary counts and sizes only what can move now, with the helper as it is.
- A firmware file Apple Configurator keeps is named first, with its folder on a line under it, so two files never look
  the same at the narrowest window.
- A folder holding more items than a scan reads, yours or one where an app keeps installers or updates, is counted
  first and named on the page, instead of read whole.

#### Duplicates

- A duplicate folder in `/Users/Shared`, which every account on the Mac may use, is no longer suggested, selected,
  or counted in what moving would free, as a file there never was, in the app and in `peel duplicates`.
- Folders of sparse files whose lengths add up past the largest size a number can hold, and copies a network share
  reports as larger than that, no longer make a scan quit unexpectedly, in the app and in `peel duplicates`.
- On exFAT and FAT32 disks, a file rewritten in place under its old date is read again, no longer offered as a copy
  of the file it was a copy of: what Duplicates remembers between scans counts only on APFS, and never for a file a
  program of yours maps for writing, whose writes move no date until the program syncs them. Right before a move,
  Peel reads again each copy that goes and the copies that stay, and a copy moves only while one that stays holds the
  same bytes, in the app and in `peel duplicates --remove`.
- While Peel reads the copies again right before a move, the bar says Reading contents…, no longer Moved 0 of them
  as if the move were stuck.
- A scan of many copies no longer holds about 18 KB for each until it ends, since each question to the guard lets go of
  what it made.
- A copy in a folder a developer tool keeps, such as a model in ComfyUI's, InvokeAI's, Ollama's, LM Studio's, or
  Hugging Face's store, stays and is never moved, with the tool's name, and no folder that is or holds such a folder is
  offered whole: the tool looks for the file there by name. Which of the other copies Peel keeps doesn't change, in
  the app and in `peel duplicates`.
- A document an app keeps as a package is refused as a folder to scan, chosen itself, through a folder inside, or
  through a link, even with its app gone.
- A folder known as a project only by a hidden build file, such as `.ruff.toml`, is left alone.
- When nothing would move, VoiceOver and `peel duplicates --remove` say why: copies that sync, copies in
  `/Users/Shared`, or copies that stay for reasons of their own. `peel duplicates` marks a copy in `/Users/Shared` as
  shared.
- After another page moved the copy Duplicates keeps, one of the others stays unselected, so Move to Trash no longer
  refuses them all.
- A copy whose disk is ejected while Duplicates moves its group says its disk is no longer connected, rather than that
  the copy Peel kept changed or moved.
- A folder holding more items than a scan reads is left out of the folder comparison, with every folder around it, and
  its files are still compared one by one.

#### iCloud Drive
- When iCloud Drive itself can't be read but Desktop and Documents can, their files are listed with a note and a total
  that is only the least there is, no longer under the can't-read message.
- Desktop and Documents kept in iCloud are known however iCloud's link writes the home folder.
- Removing a download of a file with two names, or of a package that can no longer be read, says what happened, no
  longer macOS's own message or that it was edited.

#### File Search

- A coin wallet's `wallet.dat`, a KeePass database, or a Monero wallet's keys that a search finds are listed and not
  selected, with the reason every other page gives, no longer recommended.
- Files selected in earlier searches stay in sight after Keep Selected, with Deselect, and Deselect All reaches them.
  Deselecting them from another page's bar leaves them too.
- Taking an exclusion off in Settings brings back the file it left out.
- A file on a disk mounted read only says nothing can move it, no longer to use Finder.
- When Spotlight keeps a disk's index read only, as on a full disk, the page and `peel search` say that files added or
  changed since may be missing.
- The help of `peel search`, the guide, and the manual page say that a document Finder shows as one file, such as a
  sparse bundle disk image or an RTFD, is never listed.
- A disk image mounted read only, as an installer's is, is no longer named at every search of This Mac, and the sentence
  about Search Privacy stays.

#### Background Items

- After Stop on a job that ignores the signal to end, the page says it is still stopping and when macOS ends it, and
  shows it stopped once it ends, after a Restart that ran past its 30 seconds too.
- Escape in the editor of a job's file asks before it throws away what was typed.
- Unusual command no longer flags a script run from disk with options of its own, such as `bash -e backup.sh`: only the
  option each shell or interpreter takes code in counts, before its script. It is seen inside a group of letters too,
  as in `bash -lc` or `perl -ne`, and past another option's value, as in `osascript -l JavaScript -e`.
- When `launchctl` doesn't answer within 30 seconds, the alert says Peel ended the command and the job may still stop or
  restart on its own, no longer that it was stopped.
- After a Save launchd didn't stop, an agent of the Background session is said to run as it was until the Mac restarts,
  no longer until you log out.
- A job Peel no longer acts on since the list was read says so and to rescan, no longer that the request wasn't valid,
  and one whose name Peel doesn't pass to `launchctl` says that.
- A job whose program is on a disk that isn't connected no longer says Nothing left to run: it may come back with its
  disk.
- A daemon whose file is a link only root can change, as MacPorts loads its services, can be loaded again: Peel's
  helper refused it as a file that wasn't there.
- Putting back the old version of an edited agent starts again the job the edit was running.
- An old job file beside the job an app gave launchd under the same name is said to be not loaded, the app's job gets
  its own row, and moving the file leaves that job running.
- A security agent's or a VPN's job says its maker's own uninstaller removes it, as Applications does, and Disable and
  Move to Trash ask first.
- After Save, an edited agent is loaded again as its new file says, with its session and whether it is disabled.
- An agent its file limits to the login window offers no Load, and its page says macOS loads it only there.
- Unusual command also judges where the script an interpreter runs from disk is, the jar `java -jar` runs, and the app
  `open` opens, as it judges the program, and reads the command `env` or `nohup` runs.
- A daemon whose file in /Library/LaunchDaemons is a link, as MacPorts makes it, shows as one row after Load, rather
  than as two rows saying it wasn't loaded, and moving that link to the Trash stops its job, as the question says.
- A copy of Peel's helper's file put in `/Library/LaunchDaemons` by hand is no longer called Peel's helper, and the
  question before its move no longer says Peel stops a job launchd doesn't have loaded.
- On the page of a job whose app its maker's uninstaller removes, the circled i says that changing the job can keep the
  app from working, no longer that Peel leaves it where it is.
- A job tied to an app only because one maker signed both reads From the same maker as that app, its page says only its
  maker points to the app, and moving it no longer warns that the app uses it to run in the background.

#### Extensions

- A system extension macOS runs for an app bundled inside another says to turn it off in Login Items & Extensions, and
  what Peel then does, as the app's page does, no longer that Finder's move removes it. Once it is off, the page says
  Peel can move that app.
- When macOS doesn't answer which extensions apps have added, the page says it can't list them and to rescan, no longer
  that a list it doesn't show says nothing.
- A system extension macOS installed for an app inside another app, left after that app went, no longer tells you to
  install the app again and move it to the Trash in Finder, which doesn't remove it.
- A system extension's page no longer says Peel leaves its app to Finder, or to turn it off first, when the app's
  maker removes it with its own uninstaller: it says what the app's page says.
- A system extension macOS keeps for an app inside another, as Kaspersky's and Privileges' are, goes by the outer app:
  Review in Applications opens it, and excluding it leaves the extension out.
- A system extension's page names every category macOS keeps it under.

#### Plug-ins

- Oracle's Java runtime, which its installer keeps in Internet Plug-Ins, is no longer called a plug-in nothing loads
  anymore, here and in Intel Software: `/usr/bin/java` still runs it.
- A folder above the plug-ins that can't be searched is named among the folders Peel couldn't look inside, no longer
  read as empty.
- After a plug-in is replaced, Rescan shows its new localized name.
- The copy Mail keeps of a plug-in from `/Library/Mail/Bundles`, at that plug-in's own path repeated under Mail's folder
  of copies, is found here, at an uninstall and in Orphaned Files, and its row says Mail's copy, so it no longer reads
  like the plug-in itself.

#### Every page

- A folder locked in Finder is said to be locked, with the step to unlock it, as a locked file is, and no longer to
  need an administrator.
- Peel no longer stops a few seconds after it opens on a beta of macOS 27.2 that lacks two comparisons of dates the
  released 27.2 has: Peel compares dates on its own.
- Where Peel gives a command that runs `sudo`, such as one that removes what an app leaves in `/etc`, a maker's
  uninstaller, stopping a Homebrew service, or turning sleep back on, it says on an account that isn't an
  administrator's that an administrator runs it, or you run it after `su`.
- Edit > Select offers the Select Recommended, Select All, and Deselect All of the page in front, so what a page
  selects can be changed from the keyboard too.
- Moving a file whose creation date a network share reports as unknown, such as 1601, no longer makes Peel quit
  unexpectedly.
- Measuring a folder on a network share that reports files larger than any number can hold no longer makes Peel quit
  unexpectedly.
- An alert whose only button is OK closes with Return, and the questions before Remove Peel and before uninstalling
  Peel's helper close with Escape, as on any Mac.
- The buttons of a page with nothing to show, such as Not Everything Could Be Read, go one under another when they don't
  fit side by side, instead of running past the column.
- An item whose name the Trash already holds a thousand times, or a name as long as a disk allows, still moves: it gets
  Finder's names up to "name 10", then its name with its number on the disk.
- Leaving Orphaned Files, Space, Developer, Plug-ins, iCloud Drive, or Package Receipts while it scans again after a
  change to the exclusions or a Put Back no longer leaves the old list when you come back.
- A `peel://` link, Uninstall with Peel in Finder, a Shortcut, or a notification's click no longer changes the page
  under an open sheet or question, nor gives up a removal waiting for an app to quit: the page opens once that is over.
- An item Peel's helper could neither move nor take back to its folder keeps the helper's record, and Peel says the
  helper keeps it and moves it to the Trash when it starts again. Before, it reached the Trash then with no way back
  through Peel.
- On an account whose home folder is on a different disk from macOS, Peel's helper moves what is on the startup disk
  to the Trash macOS keeps for that account there, which the helper makes since macOS makes none, and Peel's own moves
  from the startup disk reach it too. What only the helper could move from the home folder's Library, on its own disk,
  Peel leaves to an administrator, with how to move it in Finder. Before, Peel offered those moves and then said there
  was no Trash to move them to, or showed macOS's own "Cross-device link" in English.
- An app's icon that Peel hasn't read yet is read away from the window: its row shows the plain app icon for a moment
  rather than holding Peel, as it did for an app on a disk that doesn't answer. An app opened from Finder or a link,
  and the apps Intel Software finds inside other apps, have their icon read before they show.
- A long removal through Peel's helper ends with the helper's answer, so what it moved is in History and what it didn't
  get to stays, said so. Before, Peel stopped waiting first and called what the helper moved after that not moved.
  When the helper stops answering in the middle of a removal, Peel says it doesn't know whether an item moved, and
  History lists it the next time Peel opens if it did.
- The scan after a move measures again the folders Peel moved something out of or put something back into, no longer
  showing a size a slow measurement took before the move.
- Move to Trash and Put Back no longer hold the window while Peel sets up the checks that keep what it protects in
  place: they're set up in the work that moves, once for an uninstall.
- Edit > Undo names what moved, as Finder does: Undo Move of the item, or of how many items. It keeps Undo Remove for an
  uninstall that took an app, and no longer offers Undo Remove Xcode after Xcode's caches were emptied.
- When Peel and its helper are from different versions, the helper says so and to repair it in Peel's Settings, no
  longer to reinstall it, and a helper that doesn't answer is said not to answer, with Repair, no longer to be
  unavailable.
- Escape a second time in a list's search field gives the keyboard to that list, no longer to the sidebar, where the
  next arrow opened another page.
- The links inside About's credits can be opened with VoiceOver and, with keyboard navigation on, from the keyboard.
- A link put where one of Peel's files goes is read through, and Peel never writes over it or through it.
- The bar at the foot of a page no longer cuts its words or its button's title in a narrow column, such as File Search's
  list in French or German: the button shows its symbol alone there.
- Under Reduce Motion nothing slides when something appears or goes beside it, such as Put Back in Tweaks, a section of
  a job's page, or the bar at the foot of a page.
- In Korean the Locked checkbox is named as Get Info names it, and in Simplified Chinese and German a list of several
  names no longer sits inside one pair of quotation marks.
- The time macOS's question about another app's data stays on screen no longer counts against the time a read is given,
  so iCloud Drive no longer says it ran out of time when the question took it.
- An item a full disk keeps from moving says its disk is full, rather than giving the system's error.
- Where the button at a page's foot shows only its symbol, as in French and Dutch in the narrowest column, the pointer
  shows its title.
- An item whose name held nothing as it was to move, such as one swapped for a link at that moment, no longer stays
  without a word: once the move is over, what came back to its name is said to have changed since the scan.
- After a Move to Trash on one of the pages that free space, each of them whose list shows something that moved, sits
  inside it, or holds it reads its list again, so Duplicates no longer shows a copy another of them moved, the one it
  keeps included.
- On macOS 27, Peel no longer quits 30 seconds after a shortcut's Show in Peel opens it in the background: it stays open
  while its window or its menu bar item shows.
- The words under a scan's spinner are centered, and each circled i sits on the middle of the first line beside it.
- An alert that lists what stayed says each reason once, with the items under it, at most four in all and then how many
  more. Copy Details keeps every item, and the apps to quit, the apps that stayed, the privacy resets, Remove Peel,
  Build Artifacts, Duplicates, and iCloud Drive say it the same way. A reason above several items is written for
  several, as in They are locked, where it read It is locked above three paths. Above one item it reads as before.
- When the Peel helper stops during a move and answers again later in the same move, what it had not taken says to try
  the move again, instead of telling you to repair the helper.

#### `peel`

- `peel leftovers`, `peel uninstall`, and `peel orphans` read no folder of more than 20,000 items, say which folder
  they left out and why, and `--json` lists it under `notLookedInside`.
- `peel uninstall` lists an app kept in a place it searches, such as an input method in `~/Library/Input Methods`, once
  in its plan, its total, and its JSON, no longer a second time among the app's own leftovers.
- `peel uninstall --dry-run` and `peel leftovers` say the app stays while a program from it runs, on the app's row and
  in `appStays`, as the real run then refuses it, and the dry run's `appStays` also names an app still open.
- When an app stays, because its maker or Finder removes it, macOS keeps it, or the move would refuse it,
  `peel uninstall` no longer says its items needing an administrator can be removed with the Peel app.
- `peel exclusions add`, `peel exclusions remove`, `peel projects`, and `peel duplicates` refuse an empty path, which
  they read as the folder they ran from, and `peel exclusions add` names what it added.
- `peel uninstall` says when the app's icon stayed in the Dock, and why, in a note and in `dockIconStayed`, and
  `peel exclusions list` says how many entries of the exclusions file it couldn't read.
- `peel history` no longer says History was damaged and started again when only the record of removals under way was
  set aside.
- `peel uninstall --reset-privacy` refuses while another copy of the app stays, and says where it is, and
  `peel uninstall` says on an account that isn't an administrator's who runs the `sudo` commands it gives.
- `peel orphans`, `peel caches`, `peel projects`, `peel duplicates`, `peel uninstall`, and `peel restore` read the
  exclusions again once you answer their question, so what you excluded meanwhile stays, with the reason, as in the app.
- `peel leftovers`, `peel uninstall`, and `peel orphans` say where an item that is a link leads, and their JSON says it
  in `leadsTo`.
- `peel history` and `peel restore` name a removal of more than three apps, casks, or receipts in English, as the rest
  of the tool does, no longer in the language Peel's window was in.
- `peel restore` exits 1 when an item can't go back because it has left the Trash, and `peel orphans --remove` exits 1
  when every file of the group stays, as their help says.
- `peel uninstall --json` asks for `--yes` or `--dry-run` first, since its JSON shows no plan before the question.
- `peel` says why it can't read an app given by its path, as the app does: it's built for another Apple platform, it
  has no Info.plist, or macOS keeps your terminal app from reading it, no longer only that it isn't an app.
- `peel leftovers` and `peel orphans` say when a settings file is damaged, in a row's notes and as `damaged` in JSON.
- `peel search` prints a file's length beside a smaller size, and says once what a size is.
- The help of `peel inventory` says Installed On is the day the app last arrived in its folder, which an update moves.
- `peel history` and `peel restore` no longer list what a stopped Put Back had already put back as gone from the Trash.
- `peel uninstall` says an app on a disk mounted read only can't be moved by anyone, rather than pointing to Finder
  and an administrator's password, and `peel leftovers` and `peel orphans` no longer say such a file needs an
  administrator.

### Security

- History seals each record and each line of its journal with an HMAC made with a key the app keeps in your keychain, so
  Put Back no longer believes a record another program wrote: one whose seal does not match moves nothing, and one with
  no seal, from an earlier version or from `peel`, goes back into Desktop, Documents, Downloads, iCloud Drive, or
  another app's container only once you say so. Any program of your account could write History's file, and Put Back,
  which reaches those places with Full Disk Access, followed it. A seal made with an earlier key, such as one a new
  keychain no longer holds, counts as no seal. The key is named Peel History, and Remove Peel deletes it once History is
  in the Trash, or says it stayed.
- Peel's helper, its guard, every scan, and Package Receipts refuse what macOS keeps under Apple's own name directly
  in `/Library/Preferences`, `/Library/LaunchDaemons`, `/Library/LaunchAgents`, `/Library/PrivilegedHelperTools`, and
  `/Library/Application Support`, such as `com.apple.loginwindow.plist`, and the network settings in
  `/Library/Preferences/SystemConfiguration`, what macOS keeps there under plain names, such as `OpenDirectory` and
  `Logging` in Preferences or `Apple` and `CrashReporter` in Application Support, and the receipts of Apple's own
  packages: the Mac's own settings, jobs, and records, which nothing but macOS makes again, so Peel neither moves one
  nor puts one back from the Trash. The helper judged such an item by its folder alone, and a package's receipt could
  offer one.
- A Homebrew package's homepage, and the page the App Store names for an update, are shown as a link, and offered as a
  waiting update's page, only when they are a web page; an address of another scheme is left out.
- An Electron app's GitHub feed is asked for only when the owner, repository, and channel its own `app-update.yml`
  names are plain names; written into the address as they were, they could have asked for another page on
  github.com.
- A `PEEL_MEASURE` report is written through descriptors from the home folder down, so a link put at `Library`,
  `Logs`, or `Peel` on the way is never followed.
- Homebrew, Git, and zsh as it reads your startup files start as their own responsible process, so they no longer reach
  what you gave Peel, such as Full Disk Access: any program of your account can rewrite them. Only the upgrade or
  uninstall of a cask you ask for, which replaces or removes an app, runs with Peel's App Management. After a removal,
  Peel finds your shell's startup files without running them, and the Terminal page's Shell tab runs them only when you
  press Ask zsh: until then it goes by what their text says, and says when that can't tell which `.zshrc` zsh reads.
- A Homebrew chosen in Settings outside `/opt/homebrew` and `/usr/local` has its upgrades and uninstalls handed to
  Terminal, since which `brew` Peel runs is a file any program of your account can write.
- Put Back puts nothing inside an app: a record of History written by hand could place a file in another app's
  bundle, and Peel moves an app only whole.
- Putting back a saved copy of an app's settings puts back only what a reset of that app saves, its own settings,
  those of what it carries inside it, and those of its app groups: a file added to the copy's folder no longer replaces
  another app's settings, one of Apple's, or an excluded app's.
- Peel's own updates come only from the feed its app names, and Peel sends no profile of your Mac, whatever its
  preferences hold.
- An app can no longer have another installed app's files selected for its uninstall by naming, among what its bundle
  embeds, an identifier that begins with that app's: such a file is shared with the other app and left unselected,
  and one another maker's identifier names is listed for you to review.
- A bundle whose code signature doesn't seal its Info.plist gets no maker or team from Peel, as if it were unsigned:
  the program inside was signed on its own, and its signature says nothing about the bundle around it.
- What Duplicates remembers between scans can no longer get a file moved: it is a file any program of your account
  can write, and a digest written there made two different files look like copies, with one selected. Copies are now
  read again before they move.
- Peel's helper no longer takes whole a folder it looks inside that sits inside another one it serves, such as the
  folders of Avid's plug-ins and of Mail's plug-in bundles in `/Library/Application Support`.
- Peel's helper judges an item by the name your disk keeps for it, so another spelling the disk opens as the same
  folder, such as `Logſ` for `Logs`, no longer gets a folder Peel searches past the rules that keep it in place.
- Peel's helper, Background Items, and the cleanup after a removal leave alone each copy launchd runs of one of macOS's
  own jobs for a connection, such as `com.openssh.sshd` with a number after it while someone is logged in over SSH.
- A Homebrew package's name is one word of every command Peel gives for Terminal, in quotes when the shell would read
  it as something else, and Peel's own runs of `brew` pass names after `--`, so a name that begins with a dash is
  never read as an option. A name comes from Homebrew's own files, which a tap can name anything.
- Peel's helper takes only a Developer ID build of Peel: the looser requirement for Apple Development builds is in Debug
  builds alone, and the Checks workflow and `release.sh` refuse a Release binary that carries it.
- The helper refuses an app that sits inside another app, moving it out or putting it back in.
- The helper writes a line to the Mac's log for each request: what was asked, for which account, and what came of it,
  with the path of an item it left in place kept private.
- A link to an update's notes in a feed needs a host as well as https.
- Open Uninstaller reads the whole seal of a maker's uninstaller, every file and every architecture, right before it
  opens it, so one changed after its maker signed it, which would then ask for an administrator's password, no longer
  opens, and Peel says why.
- What an uninstall, a reset, or Orphaned Files found no longer moves when a folder on its way there became a link after
  the scan, which could have moved something on another disk that was never listed: it stays, and says why. A page that
  lists a folder where a link of yours leads, as Developer does, still moves what it listed.

## 1.3.0 (2026-11-04)

### Added

#### Home

- Open at Login has Turn On.

#### Menu bar

- The panel says when a new version of Peel is out, and its menu has Check for Updates.

#### History

- An item's row shows its whole path on hover, and its Control-click menu copies it, for an item in the Trash or gone.
- The Not Moved list has Start Over when it can't be read, as History has.
- History says once, above its list, how many older removals it no longer lists, and that what they moved is still in
  the Trash.
- Put Back of an agent's file you changed with Edit… in Background Items first moves the version now in its place to
  the Trash, where History keeps it too, then puts the earlier file back and starts its job again; Undo and
  `peel restore` do the same.

#### Settings

- Hide from the Dock while no window is open, under Show in Menu Bar: Peel's icon leaves the Dock with its last window
  and comes back when you open Peel again from the menu bar, Finder, or Spotlight.
- Under Watch the Trash and the disk warning, Settings says when macOS doesn't let Peel send notifications, with Open
  System Settings.
- On a standard account, Settings gives a line to add to your shell's startup file that runs Peel's own `peel`, with
  Copy.
- Uninstall Helper is offered while the helper waits for approval too, and asks first, since the helper serves every
  account.
- On an account that isn't an administrator, the helper an administrator installed works too: Peel asks for an
  administrator's name and password once for each action that needs it, and Settings > Helper says so.

#### Applications

- VS Code is asked about through the update service VS Code itself asks, so its new version shows as soon as
  Microsoft offers it, not only once Homebrew's list of packages has it. The address is the same for every Mac, so it
  tells Microsoft nothing of this one.
- An app Homebrew didn't install, whose bundle shows it came from a cask, is compared with the version Homebrew's
  catalog on this Mac lists, after the app's own feed and with no request. Up to date holds only within a day of
  Homebrew's last check, and the page says to update it from inside the app or from its homepage.
- An Electron app that keeps its updates in an S3 or Cloudflare R2 bucket is checked at the address it writes in its
  settings.
- An uninstall takes the folder Velopack keeps an app's updates in, whatever the app is called.
- When an app is the last of its maker's, its page also shows what the maker's own folder holds, such as
  `Application Support/Microsoft`, or `/Users/Shared/Epic Games` for a game launcher, under Review Before Removing and
  never selected.
- Before Peel moves Charles or Proxyman, the question says their root certificate stays trusted and how to stop
  trusting it.

#### Orphaned Files

- A folder named for a removed app is found from the identifier the app left, even for an app Peel never saw, and a
  name is compared without case, spaces, or punctuation. What only a name ties to the app is shown and never selected.

#### Intel Software

- Java runtimes built only for Intel, in `/Library/Java/JavaVirtualMachines` and the same folder in your home.
- When Rosetta isn't installed, every kind but an app offers Apple's command that installs it, to copy, since only an
  app opening asks for it.
- A plug-in's page has Review in Plug-ins, and a background item's Review in Background Items, which open that page
  on the item, even when the page is off in the sidebar.
- On Apple silicon, a universal app that asks macOS to open it as Intel is listed, and says so. On macOS 27 the empty
  page points to System Settings' list of Intel-based apps.
- A Java runtime a package installed has Review in Package Receipts.
- Commands built only for Intel in MacPorts' `/opt/local` and in your home's `~/bin` and `~/.local/bin`, beside
  those in `/usr/local`; for a MacPorts one, MacPorts' own step, `sudo port migrate`.

#### Package Receipts

- Each package shows the name macOS gave it, and the search finds it by that name and by where its files are.
- Receipt Only lists the receipts whose package left nothing, with Forget All: one question, one removal, one entry in
  History.
- A package's page says how to remove what only an administrator can move, with Show in Finder, and that a kernel
  extension leaves the kernel only when the Mac restarts.
- On a Mac with Apple silicon, beside a kernel extension, a package's page and Orphaned Files' Needs an Administrator
  say how to choose Full Security again in Startup Security Utility, since removing the extension leaves the startup
  disk's security as it was.

#### Homebrew

- Before Upgrade, Upgrade All, and Uninstall, Peel quits the cask's app, with Force Quit after a while, and opens it
  again after an upgrade.
- Quitting Peel while Homebrew changes something waits for Homebrew; during an upgrade it asks first, with Keep Peel
  Open or Stop and Quit.
- A cask whose upgrade was stopped, its app left in Homebrew's folder, says so on its page, with the command that
  reinstalls it to copy.
- When Homebrew belongs to another account of the Mac, the page says so and Peel doesn't run its `brew`, which that
  account could change. One this account can only read, such as one root owns, keeps the lists, Check Health, and
  the vulnerability scan.
- The page says when Homebrew run from Peel doesn't read the `brew.env` your shell has it read, and where to put what
  it should follow.
- The question before uninstalling a formula names what runs from it, and the command that stops its `brew services`
  job.
- The question before uninstalling a formula also names what Homebrew leaves of it in its `var` and `etc` folders,
  such as a database's data or a server's settings.
- Before Homebrew uninstalls Caddy, mkcert, puma-dev, or mitmproxy, the question says the root certificate it added
  stays trusted and how to stop trusting it.

#### Space

- Homebrew Data shows what formulas keep in Homebrew's `var` folder, each folder with its size, for every Homebrew on
  the Mac, and says which folders no installed formula names.
- Areas for the virtual machines and Windows bottles of VirtualBuddy, CrossOver, Whisky, Wine, Tart, Lume, Anka,
  Rancher Desktop, Apple's container tool, and Genymotion, each saying how its own app or tool frees it.
- Areas for the years of TeX Live and the versions of the .NET SDK, each with its size, saying which year isn't the one
  in use and which version has a newer one beside it.

#### Build Artifacts

- Any folder holding the `pyvenv.cfg` of a Python environment beside a Python project is listed as an environment, and
  never selected.

#### Installers and Backups

- The disk images, archives, and system images apps keep in Application Support, and the images Parallels Desktop and
  VMware Fusion keep for making machines, each shown and never selected. A VirtualBuddy restore image no machine was
  installed from says so.
- The updates an app that uses Velopack downloaded, under the app.

#### Duplicates

- The toolbar has a Select menu, with Select Recommended and Deselect All.

#### iCloud Drive

- A folder's row has the Control-click menu its files have: Show in Finder, Copy Path, Exclude from Peel.

#### File Search

- When Spotlight doesn't index a disk the search reads, the page says so and names it, as `peel search` does.
- What a search found and left out is counted by reason, above the list, or in place of No Results: what syncs to
  your other devices, what you excluded, what sits where Peel moves nothing, and what macOS kept Peel from.
- The Filters button fills while a filter narrows the search, and No Results offers Clear Filters.
- A selected file a newer search leaves out stays selected, and a line above the list counts them, with Keep Selected
  and Deselect.
- On macOS 27, a row shows the day its file was modified.
- The arrow keys choose a file in the list and Space selects it.

#### Background Items

- A job whose file is gone, and one loaded from a file outside the folders launchd reads, can be stopped.
- A disabled job that still runs reads "Disabled, still running".
- A job its app gave launchd itself, such as an update's installer, says so, and the empty list says where apps set to
  open at login are.
- Each state has its own buttons, which change at once with it: Stop and Restart while a job runs, Run Now and Unload
  while it waits for its time, and Load while it isn't loaded. A job that isn't running says whether launchd has it
  loaded.
- Edit… beside the file of an agent in your own `~/Library/LaunchAgents` opens it as text. Save takes it once it is a
  valid job, moves the earlier file to the Trash, where History can put it back, and loads the job again when launchd
  had it.

#### Extensions

- An extension's page has Review in Applications, which opens its app's page, and a system extension shows its
  version, with the version that replaces it while macOS updates it.
- A system extension's page names its category in System Settings, and a search finds it by that word.

#### Plug-ins

- A plug-in's page says which app it came with, installed or gone, and the question before a move names an installed
  app that uses it.
- Camera plug-ins in `/Library/CoreMediaIO/Plug-Ins/DAL`, which macOS loads only once legacy video device support has
  been restored in macOS Recovery, as the question before one moves says; an app's uninstall and Orphaned Files find
  them too.

#### Moving to the Trash from several pages

- When open apps keep part of what is selected, the alert names them all and offers Deselect Them, which deselects
  only the parts they keep, and Move the Rest, which moves the other parts after the usual question.

#### `peel`

- `peel history` says, where its list reaches History's oldest removal, how many older removals History no longer
  lists, and how many removals of its time left items behind.
- `peel caches --json` gives each tool's `id`, and the list adds it beside a name two tools share.
- `peel uninstall` says when Charles or Proxyman leaves its root certificate trusted, and `peel orphans` how to choose
  Full Security again beside a kernel extension.
- `peel updates --json` has a `failure` for each app whose check failed, saying who was asked and what came back.

### Changed

#### Installing Peel

- Peel is one of Homebrew's official casks, so the command is `brew install --cask peel`. The old name,
  `tuguidragos/tap/peel`, leads to the same cask, and a copy installed from it moves over with the next `brew update`.

#### Home

- While the helper waits for approval, Home says to allow Peel in System Settings under Login Items & Extensions, as
  it is listed there.
- On a standard account, Command Line says Needs an administrator, without the command, in Settings too.
- The totals read Items moved and Apps moved, which is what they count, and the Mac's picture says it shows About in
  System Settings.
- About says that Homebrew's own uninstall and Clean Up delete what they remove.
- App Management says it is known once Peel moves another developer's app, and its note says why Peel can't tell before
  then.
- Command Line says whether another file or another link stands where the link to `peel` goes, and where that link
  leads, in Settings too.

#### Menu bar

- Before anything moved, the panel says Nothing moved to the Trash yet in place of zeros, its dates are in the
  secondary gray, and Space's line counts its areas without adding them up.
- In dark mode the panel and About stand on the same gray as Peel's pages, rather than a warm brown one.

#### Finder

- Uninstall with Peel isn't offered for an app in macOS's own `/System` folder, where nothing moves.

#### Tweaks

- The shadow setting says that only the `screencapture` command reads it.

#### Terminal

- The Shell and SSH tabs say why Peel's settings file couldn't be read or saved, with what macOS answered.
- The Git tab says what Git answered when it refused a change, in its own words.

#### History

- A removal from several pages is named by its first four pages and how many more, in the app and in `peel history`.
- Forget says what it does: History stops listing the items, and nothing on the Mac changes.
- History and the Not Moved list say why they couldn't be read or saved: what stands where the file should be, or what
  macOS answered, with the file's name.
- When Peel can't look in the Trash for an item, History and `peel restore` say what macOS answered.

#### Settings

- The note under Check for app updates says that with it off Peel doesn't look for its own updates either.
- Privacy says all that PRIVACY.md says of each address: a tap added from another address, a package built from
  source, the release notes in your language, and what a `brew.env` file can change.
- App Folders refuses a whole disk, macOS's own folders, all of `/Library/Application Support`, and a folder in a
  cloud, each with its reason.
- The Helper tab names every order the helper takes, and Remove Peel's notes name everything Peel's folder holds and
  what Homebrew's zap also does.
- App Folders gives each reason it refuses a folder a sentence of its own.
- App Folders takes a folder deeper inside an Applications folder than Peel looks, such as the one Unity Hub keeps
  its editors in.
- Sidebar is the first section of General.
- App Folders and Exclusions add and remove with `+` and `-` at the foot of each list, and the Helper tab keeps its
  state and its buttons on one row.
- Exclusions' `+` for apps opens a short list with a search field, rather than a menu that ran to the edge of the
  screen.
- The Settings window keeps one size on every tab, rather than growing and shrinking as tabs change.
- Exclusions, App Folders, the choice of `brew`, and Saved Settings say why a list or a copy couldn't be read or saved.
- Homebrew names the account that owns a `brew` Peel won't run.
- Remove Peel says why it couldn't read Peel itself.

#### Applications

- A row moves up to Updates Available once a round of checks ends, rather than while you read the list.
- Up to date says in its help when Peel last checked, and while the checks are off, one older than a week says the
  day it was found.
- Opening Peel asks again about every app it last checked a day ago or more, beside those whose turn it is.
- Forget Receipt is in the More menu of an app's page.
- An uninstall lists an app's audio plug-ins unselected, since music apps load them on their own.
- An app with an update waiting shows it in a panel of its own under the app: the version, how to get it, and the start
  of what is new. Show More… opens all of it in a popover, where a long changelog scrolls.
- On several apps' page, a chosen app's row says when it is a browser's web app or when the developer who signs it
  changed, and the question names each app whose Homebrew record stays.
- More of what may exist only on this Mac is shown and never selected, at an uninstall and in Orphaned Files: the
  profiles of Edge, Vivaldi, Thorium, Comet, Yandex Browser, Arc, Dia, and Orion; the databases of Laravel Herd's Pro
  services, MAMP PRO, Plex, Neo4j Desktop, and UniFi; the conversations of Jan, Open WebUI, and GPT4All; Little
  Snitch's rules, Topaz Photo's presets, and Typeface's tags; the copies of other apps MacUpdater, Version Tracker, and
  AutoBrew keep; Syncthing's setup; what Word, PowerPoint, and Excel never saved; OpenEmu's and Dolphin's saved games;
  BBEdit's notes and unsaved documents; DaVinci Resolve's project libraries; and the sign-ins, keys, and saved
  connections of PostgreSQL, Vault, MinIO Client, cloudflared, GitLab Runner, Jenkins, n8n, DuckDB, mcp-remote,
  gsutil, Gemini CLI, Firebase CLI, ngrok, RustDesk, TablePlus, Sequel Ace, MongoDB Compass, and Proxyman.
- A folder holding virtual machines or Windows bottles is shown and never selected, at an uninstall and in Orphaned
  Files, and an uninstall lists a folder of machines by its items, so what lies beside them can still be chosen.
- Laravel Herd, Disk Drill, Malwarebytes, and Kaspersky are left to their makers' own uninstall, which their page
  names, and `peel uninstall` refuses them.
- On an app's page, the button that has Homebrew upgrade the app reads Upgrade.
- After an app moves, the alert says on macOS 26 too that macOS still starts its background items from the Trash.
- Update check failed says what the check met: no answer, in macOS's words, the server's status, an address that isn't
  https, or an answer Peel can't read, and from the App Store an older version than the update it offered. An app's page
  and Intel Software say it too.
- When Peel can't show an app the Finder menu, a link, or a shortcut asked for, the window says why.
- The record of who signs your apps says why it couldn't be read or saved.
- A reset says why it couldn't save a copy of the settings first, and Put Settings Back why it couldn't save the app's
  settings or read the saved ones.

#### Orphaned Files

- A group holding an audio plug-in reads unsure, since music apps load it on their own.
- This Belongs To… opens a short list of apps with a search field, rather than a menu that ran to the edge of the
  screen.
- A group where nothing can move says why at its head on macOS 26 too.
- A group says when its files were modified, so something may still use them, or how long nothing changed them.
- An unsure group names what is running now under its identifier.
- Orphaned Files and Settings say why the list of app folders, or of the files you said belong to an app, couldn't be
  read or saved, rather than guess.

#### Intel Software

- The page says that this copy is built for Intel only, and to install the maker's version for Apple silicon when it
  offers one, rather than that no other version exists.
- It says where an Intel plug-in can still load, and on macOS 27 that an app set to open using Rosetta opens natively.
- A part inside an app says it comes with the app and that an update of the app may replace it.
- A plug-in installed in several formats says its format on each row.
- Nothing Needs Rosetta names the folders Peel read.
- A job whose file Peel can't read and that macOS hasn't loaded is named as that, with a way to its page in Background
  Items.

#### Package Receipts

- In Romanian, a receipt is now „înregistrare”, the record macOS keeps of what a package installed, and the page
  is Înregistrări de pachete.

#### Homebrew

- Clean Up's and Update's notes say what else Homebrew deletes, and when Homebrew goes online on its own.
- Forget's question names the folders whose links go with a cask's Homebrew receipt.
- A cask's notes open in full in a popover from Show More…, rather than unfolding on the page.
- The section's note says that Forget is Peel's own step, the one there History can undo.
- Apps Already Gone says an app isn't where Homebrew put it, not that it left this Mac, since an app moved or renamed is
  still here.
- Why Forget is off is said on the page, not only in its tooltip.
- An exclusion also keeps Homebrew from upgrading a package, since an upgrade deletes the version it replaces.
- Before a command that deletes for good, Peel names the folder it couldn't look into to tell which formulae your
  exclusions cover.

#### Space

- The groups are named Media and Library, for what they hold.
- An area Peel only explains says "Managed by its own app or tool", and above its commands that those that remove
  something delete it for good.
- Local snapshots are explained in Apple's words, and the page says when macOS can't delete some of them to make room.
- Podcast Downloads says its figure holds all the Podcasts app keeps.
- The note on an area's folders left to Developer names the four largest and counts the rest.
- An area's page counts the folders it has in containers under Where, instead of listing over a thousand rows.
- The line on how much the AI models and datasets Developer lists take shows on macOS 26 too.
- On macOS 27, Space says why it couldn't measure the AI models and datasets.

#### Developer

- The page says it lists browsers' and Electron apps' caches too, and how much of what it found Peel recommends, and a
  tool's list is headed Folders.

#### Build Artifacts

- A project's page says that nothing is selected for you, and names Select Recommended.
- Two projects in folders of the same name are told apart by the folders above them, everywhere they are named.
- A Git index that took too long to read says so, apart from one Peel couldn't read.
- The summary of what was found says how much of it Peel recommends, as Developer's does.
- A chosen folder Peel doesn't look in names the folder that keeps it out, and the tool that fills it.
- A chosen folder Peel can't reach says why: its disk isn't connected, nothing or something else is there, its
  permissions, a disk that didn't answer, or macOS's words. Duplicates says it too.
- A project whose walk ran out of time says it took too long to tell when it last changed.
- When Time Machine's mark couldn't go on a folder, the page names the account that owns it.

#### Installers and Backups

- An installer is judged by the address it says it came from: one that names none and is no installed app's is held
  back wherever it is, and so is one that arrived or changed in the last hour.
- The empty page names every kind Peel looks for, and the size it means.
- The list and the pages say the same figure, a search narrows a page to the rows it finds, and the page looks again
  after an hour.
- An installer held back because it is open names the programs that have it open.

#### Duplicates

- Scan Settings' Folders note says what a folder comparison leaves out, and why.
- Copies are grouped by their bytes: the copy whose tags, comment, or resource fork the others lack stays, marked
  Stays, and every other copy is suggested.
- The copy on the home folder's disk is kept before one on another disk, even an older one or one outside Downloads,
  and the cloud shows only beside a copy that syncs through one.
- A copy in `/Users/Shared` is kept before one elsewhere only when nothing else will do, and isn't selected for you.
- A folder Duplicates won't scan says the one rule that keeps it out.

#### iCloud Drive

- The page starts on only where iCloud Drive is set up, and says when it isn't.
- A download in an app's own iCloud folder is listed and not recommended, and the page says that iCloud keeps a copy
  of what it uploaded and that files open again only online.
- A download left where it was says why, as iCloud reports it at that moment.
- A download macOS couldn't free because it is in use names the programs that hold it.

#### File Search

- Files are sized by what moving them frees, and one that frees less than its length says so; `peel search --json`
  gives both.
- A file in a repository or in `/Users/Shared` is listed and not recommended, and the Filters note says what a kind
  is.

#### Background Items

- An excluded app's jobs stay listed, marked Excluded in Settings, and Peel acts on none of them.
- A job an app added has Stop while it runs, and leaves the list until macOS or the app adds it again.
- A job macOS hasn't listed yet reads Not listed in System Settings yet.
- Before moving an item an installed app added, the question says first that the app may stop working until the item is
  put back.
- The question and the Kind row say that an agent in `/Library/LaunchAgents` is every account's: it stops for you, and
  other accounts logged in run it until they log out.
- A job an app registers reads Unknown where nothing tells whether it starts at login or restarts itself.
- "Part of this list may be missing" says why, and names a folder of job files Peel couldn't look in.
- Remove, for a job a deleted app left loaded, and Runs from the Trash show on macOS 26 too.
- A job whose state isn't known says why, and one whose name Peel won't pass to `launchctl` says why too.
- The agent editor says what macOS answered when a file couldn't be opened.

#### Extensions

- The points an extension plugs into are named as System Settings names them, File Providers apart from Finder
  among them.
- A system extension's page names who signed it rather than the team's ten characters.
- A state Peel doesn't know reads Unknown to Peel, apart from Unknown, the state macOS itself reports.

#### Plug-ins

- The question before moving a plug-in in `/Library` says that every account on this Mac has it, so moving it takes it
  from all of them.

#### Every page

- The helper's banner says what the page needs it for, moving how many items, forgetting the receipt, or changing the
  job.
- Peel knows two more browser wallets, Hana Wallet and Portal DEX in Chrome and the browsers built on it: a browser
  profile that holds one stays whole.
- What stays because a sync app keeps its folder in step names the app and the entry it keeps there, such as
  `~/.stfolder`, in a row's note, after Move to Trash, in History's Not Moved, for a folder Build Artifacts won't
  search, and under File Search's count.
- The divider between a list and its page stays where it is and can't be dragged: without the sidebar, the list takes
  the room the sidebar covered.
- A message about what couldn't be read says when the permissions of what it names kept Peel out, in the app and
  from `peel`.
- When a program holds what would move, the message names Background Items only for a job, which that page can stop,
  and otherwise says to quit the program, in the app and from `peel`.
- The buttons of a page follow one rule in every language: they stand under its last group at the right, with no box
  around them and no symbols, the main action last, and take a second line at the right where a language's words leave
  no room. What concerns one row sits at that row's right end, and a section heading with nothing under it keeps its
  button beside it.
- Show in Finder is Finder's own symbol at the end of the row that says where the item is.
- A notice's buttons stand at its right, centered on its words, wherever the notice comes out shorter so and its title
  keeps its line, and otherwise under the words at the right, the main action last; the notice's symbol stands as far
  in from its edge as its buttons.
- Where macOS keeps Peel out until it has Full Disk Access, the notice says to turn it on from Home, with Open Home,
  and a folder whose own permissions keep your account out says that Full Disk Access takes Peel past macOS's privacy
  protections, not past a folder's own permissions.
- While History can't be written, every page, Home, and Settings say why: the folder this account can't write, the
  disk's free space against what History needs, or the journal, each with its path.
- Start Over says what macOS answered when it couldn't set the old file aside.
- When Peel's helper refuses an item, Peel says where a link still leads, or what the item holds.

#### `peel`

- `peel caches` and `peel projects` say why each folder stays, in their list, their JSON, and when `--remove` leaves
  it, and `peel duplicates` says why it didn't look in a folder.
- `peel orphans` heads each group with what `--remove` would move, and `peel leftovers` says when the app itself stays.
- `peel search` says which files it shows, that network volumes aren't searched, and at most how many it lists.
- `peel leftovers`, `peel duplicates`, `peel search`, and every refusal name the sync app that keeps a folder in step
  and its entry, and the JSON of `peel leftovers` and `peel duplicates` adds `syncedBy`.
- `peel updates` answers as the app does, from what the app remembers, and names the folders and apps it couldn't read.
- `peel uninstall` moves what an app already in the Trash left behind, as its page does, and `peel leftovers` says it is
  in the Trash.
- The JSON of `peel leftovers` and `peel uninstall` names the folders not read to the end, and whether Full Disk Access
  would help.
- `peel uninstall --dry-run` writes the plan and why when the app itself would stay, and exits 0; the JSON says it in
  `appStays`.
- `peel` with no subcommand shows its help on standard error and exits 64, as any other wrong command.
- `peel updates` says why each failed check failed, and asks to check the connection only when no server answered.
- Every command that couldn't read or save one of Peel's own files, or reach a chosen folder, says why, as the app does.

### Fixed

#### Home

- Reopen Peel is offered however Full Disk Access was turned on, and App Management is learned from a move only when
  an app of another developer moved.
- Home says when History keeps every move back, with Open History, rather than You're all set.
- The greeting follows the hour whenever Home appears, Open at Login follows Settings at once, and VoiceOver hears each
  permission's state with its name.
- No command that links `peel` is offered from a temporary copy of Peel or a read-only disk.
- A copy of Peel that didn't install the helper offers no Install, and the Helper row's note no longer says a second
  copy needs its own.
- App Management stops reading Off once you've been to System Settings: the row reads Known again once Peel moves
  another developer's app, until such a move answers.
- The Command Line note says what the row offers: where Home gives no Copy, it says why, in Settings' words.
- The sidebar's badge also shows when exclusions or History stop every move.
- No row waits for what a slow `pluginkit` says of another copy of Peel.

#### Menu bar

- The panel is never taller than the screen: what is between its head and Open Peel scrolls when it doesn't fit.
- Found's "2 hours ago" stays true while the panel is open, and Orphaned Files counts only its groups.
- Settings and About in the panel's menu bring Peel forward, as Open Peel does.
- The panel closes when one of its rows or its menu opens something, rather than staying open over it.
- After Peel was opened hidden, as `open -j` does, a click on its menu bar item shows Peel and the panel, rather than
  nothing.

#### Notifications

- A click on a notification opens the Peel that sent it, never another copy, and "N apps have new updates" opens the
  list.

#### Tweaks

- A setting a profile forces for every app shows the value the profile forces.
- On macOS 27, Apple Intelligence's section has no row for voicemail, which Apple's guide no longer names.
- Put Back and Turn All Off no longer hang on a screenshot folder on a share that stopped answering.
- A change Peel made is forgotten as soon as its setting holds something else, so a value you set by hand later stays
  yours.
- VoiceOver hears what Turn All Off did and which change macOS refused.

#### Terminal

- Put Back on the Themes tab brings back the profile you had, also once you deleted Peel's theme in Terminal.
- A switch on the Shell tab turned on while zsh answers stays on, and the next one doesn't lose it.
- The Tools tab no longer has Homebrew fetch its lists where its `brew.env` asks it to do so before answering.
- The Git tab reads a signing key written in Git's settings as a key, not a path, and its commands quote what the shell
  wouldn't read back unchanged. It also forgets a refusal when the page goes away, as the other tabs do.
- The Themes tab says when Terminal opens with another profile than new windows use.
- The Tools tab knows what is installed under a `brew` Peel won't run, and its lines name that folder.
- Asking zsh which prompt a new window shows no longer runs your `.zlogout`.
- The Shell tab finds the `.zshrc` a login shell reads, also when `.zprofile` sets `ZDOTDIR`.
- Put Back of a theme gives Terminal its own Clear Dark again on an account where Terminal first opened under the theme;
  new windows took any profile, such as Red Sands.

#### History

- Nothing moves while History can't be written, as on a full disk, and every page that moves things says so.
- A removal History couldn't record says so in its alert, and comes back from the journal as the removal it was.
- Undo says what it left behind wherever you are, and the Edit menu no longer offers to undo a removal put back since.
- Put Back says why an item stays: excluded since the move, a protected place, not in the Trash where Peel put it, a
  locked item or folder, App Management, or a folder that isn't there anymore, each with its step. `peel restore`
  says the same, and leaves out of its plan what only the helper can put back.
- An item on a disk with the same name as another, or one renamed, is found by its volume, not its name, and goes back
  on that disk wherever it is mounted now, for removals from this version on.
- An uninstall's Dock icons go back at once, each beside the icons it sat between.
- History is read again when Peel comes forward, never says Nothing Removed Yet while it can't be read, and keeps
  fewer removals rather than growing past what it reads back.
- What macOS reported is worded in your language in the app, and in English by `peel`.
- An emptied History says No Removals, and `peel history` that History lists no removals, once Peel has moved
  something.
- A removal from several pages cut short by a crash stays one entry, the part cut short named as its page.
- A removal's notes about a put-back audio driver and an app that shared its storage show on macOS 26 too.
- VoiceOver reads a Not Moved row as one item.
- A second Put Back that ends the same way shows its alert again.
- After a Put Back History couldn't write down, the page looks in the Trash again, so what came back no longer reads "In
  the Trash".
- Undo no longer offers again what the helper's own rule refuses.
- A removal of orphaned files is named in History as their list names them, not by an identifier.
- A journal of removals that can't be read is set aside and History says so, and nothing moves while it can't be
  written.
- An Undo of a removal History couldn't write no longer comes back as a removal at the next launch.
- A Put Back that ends after you've gone to another removal tells what stayed, and each reason stays under its row.
- Show in Finder opens the item where its disk is mounted now.
- A removal cut short by a crash comes back under the name of what it was removing.
- Not Moved says once how many older removals it no longer lists, and its dates and History's stay true while the page
  stays open.
- A Put Back reaches every page that may list what came back, whichever page moved it, and what `peel restore` put back
  too.
- A removal cut short keeps the sizes its page measured when History takes it back, rather than Unknown on every row.

#### Settings

- Remove Peel judges each of its files before gathering them, gives the one cause that holds when it can't move Peel,
  runs alone and is told wherever you are, waits for Homebrew's answer, and is off on an account that can't remove the
  helper.
- Starting over a list never writes an empty one over a list that reads, and every Start Over says whether it started
  over, also to VoiceOver.
- App Folders says its list can't be read as soon as a reading of the apps finds it so, and starting it over anywhere
  clears the notice on every page.
- The login item's switch stays off, and the Finder extension reads Checking, until macOS answers, and the Helper tab
  says when another copy of Peel installed the helper.
- Check for app updates checks at once whichever tab turns it on.
- `peel exclusions` notes a path that isn't there yet and counts only what went on the list.
- A `brew` chosen in Settings that can't be run is never replaced by another, and a `brew` where Homebrew installs
  itself is run only by the chosen one's rule.
- Remove Peel says why it waits when Homebrew can't answer, or when a Homebrew on this Mac that Peel doesn't run
  holds Peel's cask, with Open Homebrew, and nothing else moves while Peel removes itself.
- The circled i beside a dimmed row in Settings > General opens its note.
- Muted Updates names an app no longer listed as Finder does, not by its identifier.
- The exclusions list says it is empty only once it has been read.
- Putting back saved settings that can't be read says so, instead of "not all could be put back".
- Remove Peel stops every scan first, and nothing brings Peel's folder back once it has gone.
- Remove Peel says ahead when its folder needs an administrator, and Return stays on Cancel in its question and the
  helper's.
- A folder in App Folders Peel no longer reads is named with the reason, and only Remove From List takes it off. One
  chosen through `/System/Volumes/Data` is judged as the folder it is.
- The line for a standard account follows the account's shell.

#### Applications

- An app whose own agent launchd keeps running can be removed, here and with `peel uninstall`: asked to quit, it only
  started again, and the question came back. Moving it stops the job, and Put Back starts it again.
- A cask definition Homebrew can't read costs only its own app: before, one in a tap took away what every other cask
  says about the apps it names, and the files only a cask names left their pages.
- Rescan pressed right after an app is installed no longer leaves it unknown to Homebrew's lists: its page said it
  couldn't check for updates and left out Homebrew's receipt until the next app changed.
- Without Full Disk Access, an app's page no longer makes macOS ask about your photos, since `~/Library/Photos` isn't
  looked into.
- On macOS 27, the list keeps its place when the first update arrives or the last one leaves.
- A system extension macOS is updating is named once on its app's page and in `peel uninstall`.
- Folders of apps are read each on a thread of its own within a time limit, so one that doesn't answer is named and
  no longer holds the whole list.
- A round of update checks no longer stops after apps leave the list, and a check made while the Mac is still offline
  after waking changes nothing.
- No update is offered through Homebrew to the version the app already has, a Homebrew package that Homebrew disabled
  or can't compare says so, and each waiting update is told of once, whoever found it.
- Each build of an app keeps its own answer, an empty App Store answer about a found update is believed only twice in
  a row, release notes that didn't come are asked again only after a wait, and an Electron app's release its updater
  won't offer this Mac reads as up to date.
- An app that stays recommends nothing, a locked app gets no privacy reset, and an app's page turns its actions off
  while it removes the app.
- An app's page, several apps' page, and the Reset sheet tell VoiceOver how their scan ended, and the question to quit
  apps fits what runs and what goes.
- An app's page, or several apps' page, that can move nothing tells VoiceOver why rather than Nothing found, and the
  list tells VoiceOver what it found only after the first reading and after Rescan, so a removal is followed by its own
  words alone.
- Export List of Apps and the counts take only the apps installed on this Mac.
- Folders where an app keeps what you made are listed and never selected, at an uninstall and in Orphaned Files: an
  app's backups, a code editor's unsaved files and local history, Sublime Text's data, Minecraft's saved worlds, a
  browser's saved passwords, and Things 3's to-dos.
- Waterfox's, Zen's, and Floorp's profiles keep saved passwords, as Firefox's does, so they are listed and never
  selected.
- LibreWolf's, Mullvad Browser's, and Tor Browser's profiles keep your bookmarks, and Tor Browser's the keys you
  added for onion services, so they are listed and never selected too.
- An app's receipt stays, unselected, while its package left more outside the app.
- An app you had already moved to the Trash in Finder can lose its Dock icon too, once the files it left behind move.
- An app you moved to another folder in Finder loses its Dock icon too when Peel removes it.
- An app with nothing to say under its name, no version and no date of last use, shows its name alone beside its icon.
- A version left blank in an app's Info.plist counts as none: the row shows no empty line, and the update check no
  longer counts every release as newer.
- An app's More menu offers Release Notes only while an update waits, and not for an App Store update, which the App
  Store button opens.
- A reset that finds the app open after copying its settings moves the copy to the Trash, instead of listing it in Saved
  Settings for a reset that never happened.
- The Dock option and Opens These by Default arrive with the page's rows, and Stop ends their reads.
- An app's page asks for the helper only for what the page can do with it, and counts its rows once.
- An app folder that is a link is read as where it leads, so its apps are listed and Orphaned Files isn't stopped.
- A network that leads nowhere, such as a sign-in page or a proxy, no longer marks every app Update check failed.
- A change in the Applications folder right after launch no longer costs the list its update badges.
- A round of checks with no network ends at once and leaves the question about day-old answers to the next, and Stop
  reaches the round Rescan started.
- A feed's product page reads Website, and a cask's homepage Homepage, in the panel and the More menu.
- Apps in a chosen folder on a disk that doesn't answer cost one wait and are named.
- A search finds an app by its file name too.
- An app macOS keeps says why its files stand unselected, and several apps' page looks again once what Homebrew knows
  arrives.
- Peel says when it can't show an app another page, a notification, or a shortcut asked for.
- Finder, a drop, and the Dock icon say when they ask for a bundle Peel can't read, with Show in Finder.
- Escape no longer closes the Reset sheet during a reset or a Put Back, which lost Put Settings Back.
- Reading the apps no longer brings up macOS's question about a folder that only holds another copy of an app, such as
  Downloads.
- An app whose update feed isn't an appcast, such as BBEdit's, no longer reads Up to date whatever version is installed.

#### Orphaned Files

- Files named with a gone app's own identifier are listed whatever the identifier's shape, such as `md.obsidian`.
- This Belongs To keeps a whole group out, is read without writing, and says when it can't be read or saved.
- The files of an app on a disk that isn't connected stay out, and a folder Peel couldn't look into counts among what
  it couldn't read.
- Rows that wait for the helper leave the selection when it stops answering.
- A kernel extension removed by an administrator says to restart once it is in the Trash.
- A gone app's files are judged from when Peel saw it go, not from when it last read the list.
- The files of an app with a two-part identifier, such as `md.obsidian`, aren't listed while macOS knows the app
  somewhere else.
- An app on another disk stays installed whichever reading wrote last, and the menu bar panel and VoiceOver count groups
  as the page does.
- One audio plug-in no longer makes the rest of a gone app's group unsure.

#### Intel Software

- Intel programs that start with an i386 slice, and the Intel updaters apps keep in their frameworks, are found.
- The page reads itself again when shown and when Peel comes forward, names what it couldn't read, and counts Intel
  code once though a job or a command runs it.
- A plug-in nothing loads anymore says so instead of offering Rosetta, a universal app that opens as Intel isn't called
  Intel only, and a job of an excluded app stays off the page.
- A Java runtime linked into the Java folder, as Homebrew's `openjdk` asks, is listed where it is, with its real size,
  rather than as a link of Zero kB.

#### Package Receipts

- Lists a package installed for your account alone, and Forget Receipt and an uninstall find its receipt in your
  Library.
- The question before Forget All names each receipt by its identifier when the packages of one installer share a name,
  which it repeated.
- A folder is offered whole only when nothing inside it is missing from the receipt, and every item follows its app's
  rules, an app that uninstalls itself with its warning.
- A package placed by its own scripts is never called a receipt only, a package installed into an app offers the app
  itself, and one whose app is installed says Still installed and what forgetting it costs.
- The list is read again when a receipt changed elsewhere, and a receipt already forgotten says so.
- An excluded app's receipt is left alone here too.
- Stop ends the scan: each answer that came back no longer starts the next package.
- An app in a package's own folder keeps its rules, and a package in a place this account can't reach isn't Receipt
  Only.
- A row shows no size while only the helper could move its items, here and in Orphaned Files.
- An app moved from a package's page is asked to quit first and its Dock tile goes, as on its own page.
- An item two packages list is no longer recommended under either, and the page says when Forget is off because an app
  is excluded.

#### Homebrew

- Uninstall and Upgrade stay off for a cask when you excluded anything it placed, such as a font or a manual page, or
  anything its `uninstall` stanza removes: before, only its app and its own folder counted, and Homebrew took the rest.
- With several apps to quit before an upgrade, the button says Quit Apps, since some languages say "the app" there.
- Peel asks Homebrew for its prefix and its Cellar, so the formulae you excluded are always kept.
- Uninstall and Upgrade wait until Homebrew's apps are known, and the copied commands keep the excluded formulae.
- Check Health runs Homebrew's whole check, the vulnerability scan says when it checked the current formula, and the
  counts read Unknown until Homebrew answers.
- Clean Up's question names the first four formulae, the password advice shows only when `sudo` asked for one, and the
  page's spinners end with Homebrew's work.
- Update Homebrew is offered above lists read before Homebrew's own definitions went.
- While Homebrew reads its definitions from its API, its last check is dated by their file alone, so a fetch of
  Homebrew's own code that left them as they were no longer makes what it says of versions count as new.
- Peel no longer turns Homebrew's developer mode on: one of its questions was a developer command, after which `brew
  update` moved Homebrew to the latest commit of its main branch. `brew developer off` turns it off.
- A notice Homebrew gave no detail for, such as Homebrew didn't say what is installed, shows its title alone, without an
  empty line under it.
- When Homebrew stops before writing a Brewfile, File > Export > Brewfile says why in your language.
- Peel's own cask offers Check for Updates… and stays out of Upgrade All, since Homebrew would quit Peel before the
  upgrade could run.
- History names a Forget entry after the casks whose record moved, not every cask chosen.
- Going to another page while a cask's apps quit no longer gives up the upgrade or the uninstall.
- Check Health no longer says `sbin` is missing from your PATH for a Homebrew in `/usr/local`.
- What Homebrew prints names the folders in your home with one slash, not `//`, as in its downloads' folder.
- With `HOMEBREW_NO_AUTOREMOVE` set, Uninstall and Clean Up no longer promise to remove formulae nothing needs, and the
  page names the setting.
- A Homebrew of root's, or a Cellar this account can't write, is named with the folder that stops it and the command
  that gives it back, in place of saying another account owns it.
- A Homebrew in `/usr/local` on a Mac with Apple silicon runs through Rosetta as a whole, and the page says it is an
  Intel one.
- When Update Homebrew puts a new copy of Peel in place, Peel says so and offers to reopen, rather than showing its
  helper as not installed until the next launch.

#### Space

- An area partly measured reads Over its size, a folder Peel couldn't look into is a row left alone with its reason,
  and the total counts only what can move now.
- The disk band is read as often as Home's, both figures of an area's notice come from the same moment, and the plan
  is made again once an app it names quits.
- A folder an app opened since the plan is named in the alert, Peel's own folders are left alone, and Sandboxed App
  Caches holds back what was written in the last 15 minutes.
- Simulators counts the runtimes CoreSimulator keeps as cryptexes, and an area open on its page stays listed after a
  move leaves it small.
- Caches for All Users and Logs for All Users keep what a service wrote in the last 15 minutes, and a service's log
  folder, offering only its files.
- An area macOS refused in part is sorted and judged by what Peel saw, and one refused whole is listed last.
- The note on folders left to Developer comes with the plan, so the rows don't move seconds later.
- Folders just moved no longer come back on an area's page when an older plan ends late.
- A `.DS_Store` or `.localized` directly in an area is no longer offered as a cache.
- Logs and Logs for All Users also offer the reports in the folders macOS keeps inside `DiagnosticReports`, such as
  `Retired`.
- On macOS 27, a MacBook Neo gets the line about what Apple Intelligence may keep.
- The notes under an area's list, such as the open apps whose folders it leaves out, show whole rather than one line
  ending in an ellipsis.
- On macOS 27, How to free it shows an area's whole step, where it showed only the first line.

#### Developer

- Only Neovim's own cache is listed, every Zed channel and Adobe's video apps are waited for, and JetBrains' logs are
  one row per product.
- One tool per Electron app however many copies, Hex 2.6's cache, search by a folder's name, and rows counted as items.
- A CocoaPods clone of another repository and an Xcode workspace with no recorded opening are kept with their reason.
- A running Spring Boot server's folder stays while something listens on its port, and Homebrew's cache is found where
  `HOMEBREW_CACHE` moves it.
- Jan's models are found where Jan's own setting moved its data folder.
- An Xcode archive whose version is left blank shows its build alone.
- A moved Homebrew cache is found for a Homebrew that reads its taps too.
- Firebase's CLI is listed by its parts, leaving the version the standalone CLI runs.

#### Build Artifacts

- A Python environment tagged as a cache, a node_modules in `/Users/Shared`, and a tool's own Time Machine mark are
  left to you, and any repository, Git or another, makes a project.
- Build output is found however deep a project sits, and work in a folder named like an artifact counts.
- The page scans again once its scan is an hour old, and a suggested folder whose project changed in the last 7 days
  stays when Move to Trash comes.
- A folder found by its `CACHEDIR.TAG` reads "Marked as a cache", since any program can write that tag.
- A project's Time Machine switch leaves alone a mark a tool put, such as Poetry's on `.venv`, and says so.
- A chosen folder that is a link is walked where it leads.
- A folder another app keeps in step, inside a chosen folder, is named instead of passed over, in the app and in
  `peel projects`, and so is a chosen folder a disk took away during the scan.
- A project is the same at every scan when one chosen folder sits inside another, and the page refuses such a folder.
- A `.tox` or `.nox` folder away from its config file is listed as installed packages, not recommended as a cache.
- A project too slow to read says so, at the scan and at the move, instead of too large or changed.

#### Installers and Backups

- What an uninstall moved, or Finder, leaves the page without a Rescan.
- A downloaded update is no longer called installed, a `.part` another program writes is left unselected, and a disk
  image that is open right now is never suggested or moved.
- The figures count only what can move, device backups point to System Settings > General > Storage first, and a
  macOS installer leaves the selection when the helper can't move it.
- An excluded app's downloaded update is left out, and macOS installers are found in every app folder and under the
  name Install OS X.
- A macOS installer whose version is left blank no longer reads Version with nothing after it.
- A search finds an update by the app it is for, not only by its updater's folder.
- A Downloads, Desktop, or Documents folder moved elsewhere and linked back is looked in, once.
- A macOS installer or a firmware file that arrived in the last hour is held back, as any installer is.
- An update of an Electron app running from outside the Applications folders is held back, and an update chosen by hand
  waits for its app to quit.

#### Duplicates

- A checkbox on a group's page answers about three times faster with tens of thousands of copies.
- A copy Finder names in Japanese, Chinese, or Polish counts as a copy when the name holds a space too, so the original
  is the one kept.
- Nothing is compared while the exclusions can't be read, and what is inside an app's document is never offered,
  even when its app is gone.
- A network volume that stops answering no longer holds Peel's threads, a stopped scan says so, and only groups with
  something to move are counted.
- A folder group's figures stay whole at any width, and in Scan Settings each folder's Remove button carries its name,
  so VoiceOver and Voice Control can tell them apart.
- On macOS 27 the scroll bar starts at the top of a list with no headings.
- Stop also stops the reads under way, which went on to the end of each file.
- Parallels', VMware Fusion's, UTM's, VirtualBuddy's, and Viable's virtual machines count as documents, so nothing
  inside one is offered alone, even with the app gone.
- A copy another page moved leaves the list, even the one Duplicates keeps.

#### iCloud Drive

- Remove Downloads works while History can't be read or written, and no total shows before iCloud Drive is read.
- The list says why it isn't all of it, an excluded folder is skipped whole, files are named as Finder names them, and
  a search reads only what the rows show.
- A download Keep Downloaded keeps, a password database, and a wallet's keys are held back, and a download's note is
  drawn beside its row.
- Remove Downloads counts and offers Stop on macOS 26 too.
- Remove Downloads leaves a package that now holds something excluded, says so, and never counts a date it can't read as
  unchanged.
- Desktop and Documents are read when iCloud Drive keeps them, by the rules of the rest.
- A scan waits as long as macOS asks, instead of saying it ran out of time.
- The page names a folder inside iCloud Drive, or a document saved as a package, that could not be read, and the total
  reads Over its size while they are missing.
- Remove Downloads leaves a download Keep Downloaded came on for since the scan, and says why.
- The rescan after Remove Downloads can be stopped from the toolbar and from View > Stop.
- A Mac where iCloud Drive isn't set up says so in the page's title and to VoiceOver, and VoiceOver reads a row under
  Still Here as one.
- The page says why iCloud kept a download, in Peel's words, when macOS gives a reason.
- The notes under the list show whole rather than one line ending in an ellipsis.

#### File Search

- TypeScript files, `.ts` and `.mts` alike, are no longer listed as Movies, and a search stopped for new words
  leaves no old list behind.
- A change of exclusions during a search no longer puts the old list over the new one, and Start Over searches again.
- Kind: Archives no longer holds every `.bin` file, which macOS types as a MacBinary archive.
- A search of This Mac no longer spends tens of seconds judging macOS's own files.
- A search of This Mac names any disk Spotlight isn't indexing, also when it found files elsewhere.
- Kind: Movies goes by the type Spotlight indexed, and counts a file it could not read to tell.
- Clearing the search field keeps what is selected, and the bar stays while anything is.
- A disk whose Spotlight index is read-only, as on a nearly full disk, no longer reads as an answer Peel couldn't
  understand.

#### Background Items

- A system extension's job and an app's registered item are left to System Settings, with the way there.
- Agents are read, stopped, and started in the launchd domain they run in, a versioned Homebrew service has its
  buttons, and two files that declare one job are told apart.
- An enabled job that leaves the list says why, the list is read again when shown and when Peel comes forward, and
  VoiceOver hears what an action left an item as.
- Unusual command looks at `/Users/Shared` and the account's temporary folder, and reads base64 only when the command
  decodes it.
- A job file Peel can't read moves without stopping another job of that name, and its question says macOS won't start it
  again.
- `launchctl`'s errors no longer carry its advice to run as root, and on macOS 27 a failed Remove is called that.
- Stop on a job that has left by then is simply done, and Load on one loaded by then runs it, rather than showing
  `launchctl`'s error.
- The Login Items row shows only for the three folders System Settings answers for, and holds its place while macOS
  answers.
- A job's page asks for the helper only when it offers something the helper would do.
- A job of an app excluded by its place is marked excluded and left alone, like one excluded by its identifier.
- Nothing here is started, stopped, or switched while the exclusions can't be read, and the page says so.
- A job loaded from a file Peel can't read no longer offers Disable, which it couldn't undo.
- Pressing a button no longer turns every button gray and Rescan into Stop for a moment.
- Stop, Unload, and Remove wait for the job's process to end, so a job slow to quit no longer reads as still running
  after launchd let it go.
- A job turned off in System Settings > General > Login Items & Extensions, or waiting for approval there, is no
  longer loaded, run, restarted, or disabled from here, nor started again when its file comes back from History, which
  went over that choice: it can only be stopped, and its page says why.
- A Login Items & Extensions status too long to sit beside its label goes under it from the left, rather than broken
  at the right.

#### Extensions

- An extension whose app has just left is no longer listed, though macOS goes on naming it for a while.
- Each extension says where it is really turned on and off, an excluded app's extensions are left out, and the page
  is read again when shown and when Peel comes forward.
- A system extension whose app is gone says the app is no longer installed.
- VoiceOver hears when part of the list is missing.
- The parts of one app that carry its name read apart, a search finds an extension point by the word its page shows, and
  VoiceOver hears an extension's kind.
- A Finder extension nobody chose reads Turned off, as Home reads it, and an extension whose app is gone no longer asks
  to be allowed.
- The two rows of an extension macOS is updating keep the app beside the version.

#### Plug-ins

- A plug-in an uninstall moved, or Finder, leaves the list without a Rescan.
- The page names the folders it couldn't read, follows a plug-in folder that is a link, and names a plug-in, and a
  Quick Action, as Finder and the Services menu do.
- An input method in use gives the steps that free it, and a plug-in History can't put back says so before it moves.
- Before a Quick Look generator, an old Internet plug-in such as Flash, or a contextual menu item moves to the Trash,
  the question says that nothing loads it anymore, rather than that apps using it may stop working.
- A plug-in whose version is left blank shows no empty line under its name.
- A moved plug-in leaves the list at once, and the page says how the move went before reading every plug-in again.
- A plug-in's page names the app it came with only when its identifier says so, not for every plug-in of the same maker.
- The copy Mail keeps of a plug-in is found on this page, at an uninstall and in Orphaned Files.

#### Moving to the Trash from several pages

- Duplicates' part moves last, so the copy it keeps stays even when another page selected it.
- What changed on a page while its question was open is named in the alert after the move.
- When nothing on a list is recommended, Return cancels Select All.

#### Every page

- A folder holding the entry a sync app keeps there no longer counts as syncing to your other devices while that app
  isn't on this Mac, as once it was removed or when the entry came along with a copied folder: only the app keeps the
  folder in step, so what is inside can be moved again.
- A folder's whole path, in a row's tooltip and in Copy Path, no longer ends in a slash, as Finder copies it.
- Peel no longer stops responding for good when a checkbox in a list changes on its own, as at the end of a Move to
  Trash that kept an item, while an app that reads other apps' windows through accessibility is running.
- With Reduce Motion on, figures fade to their new value instead of rolling, on Home, in the menu bar panel, and in the
  bars at a page's foot.
- Apps' icons follow the icon style chosen in System Settings > Appearance at once, as the Dock does: Peel kept the old
  style until it was opened again.
- What VoiceOver hears as a list is read again waits for what it is saying: it cut off "Moved 1 item to the Trash"
  within a moment, and on Background Items an action's own scan no longer talks over the state it left.
- On macOS 27, Uninstall with Peel in Finder's menu shows its mark in the color of the menu's text, where it was
  black on a dark menu.
- On macOS 27, a search field keeps the keyboard when the rows it filters come and go, so the next letter no longer
  chooses a tool in the sidebar.
- A program another account has open, a build tool's daemon, and a script a running Node.js or Python process was
  started with are named, with the step that frees them.
- A Dropbox folder outside File Provider counts as syncing, so nothing in it moves.
- The folders Peel couldn't read are named, the first four and how many more, with Copy Details, and Full Disk Access
  is suggested only when macOS's privacy protection kept Peel out.
- A scan waits for macOS's question about your files, and a page shown again starts its own scan.
- Each page's to remove counts only what can be selected now, the helper's state included.
- A removal bigger than History can keep is refused before anything moves, naming how many it keeps at once.
- What moving a file frees is one rule everywhere, so Time Machine's local snapshots no longer make duplicates read
  Zero kB to free.
- A folder only named like an app, as an app's web data or cache can be, stays in place while a program reads it.
- Return closes an alert that reports what went wrong, rather than copying its details, showing a file in Finder, or
  deselecting what open apps keep.
- VoiceOver no longer says Move or Build, the actions macOS names some symbols by: it passes over a folder's symbol
  beside its name, hears Info or Warning for a notice whatever symbol it draws, and Not installed for an app listed in
  Settings that isn't on this Mac.
- Hiding or showing the sidebar moves only the sidebar: the page keeps its width and place, and the window its size.
- On macOS 26, with the sidebar hidden, the title bar no longer draws a band and a line across the list and the page.
- On macOS 27, while the sidebar slides back, the page no longer runs past the window's edge, and the toolbar's last
  buttons no longer move into its overflow menu for a moment.
- On macOS 27, closing the sidebar by dragging its edge keeps the divider between a list and its page in place.
- On macOS 27, the sidebar no longer cuts a chosen tool's name, and keeps its width between Home and the other tools.
- On macOS 26, sheets and alerts open and close faster on pages with section headers.
- Rescan stays off for the whole of a Move to Trash across several pages. It flashed between them, could start a scan
  halfway, and offered Stop while the list was read again.
- The shortcuts that show a place in Peel open the main window, also while Settings is open or Peel runs from the menu
  bar alone.
- A job's file and its program chosen together move in one pass.

#### `peel`

- `peel restore` no longer calls gone what macOS won't let Peel look at, says when nothing can go back from here, and
  asks first whether History can be written.
- `peel caches --remove` no longer stops for an open app none of whose folders it would move.
- `peel caches` and the Developer page give the same reason why a folder stays, and the JSON's `heldBack` names what
  holds back a folder not measured or not read.
- A path under `/private` is written one way, whether or not anything is there.
- `peel uninstall` offers `peel leftovers` with the app's place, since two apps can share a name.
- `peel leftovers` says how many files need review when it lists none, in its text and in its JSON.
- `peel exclusions remove` says what came off and what wasn't on the list, and finds an identifier in any capitals.
- A dry run says each item stays while the exclusions can't be read, instead of showing a whole plan.
- `peel leftovers` and `peel uninstall` say which app folders couldn't be read, as `peel apps` does.
- `peel restore` exits 1 when an item waits on a disk that isn't connected, as its help says.

### Security

- An agent's label that carries a slash or a control character is never handed to `launchctl`, which reads a service's
  name up to the next slash, so a job file labeled `com.openssh.ssh-agent/x` can no longer make Disable reach macOS's
  own SSH agent.
- The helper serves an account that isn't an administrator only for a request carrying an administrator's approval
  still in force, for Apple's own `system.privilege.admin` right, which the helper checks itself and which no process
  of that account can redefine.
- The helper takes each item it moves to the Trash or puts back through a folder of its own that only it can reach,
  and checks there that it is the item it was asked to move, so nothing put in the item's place on the way moves
  instead, nor goes back where code is loaded from, and a Put Back of something else says the helper has no record of
  it. It no longer moves anything from outside the startup disk, such as from a home folder kept on another disk.

## 1.2.1 (2026-10-25)

### Added

#### Duplicates

- Duplicates scans the folders that sync to your other devices too, such as iCloud Drive, what Desktop and Documents
  hold when they are in iCloud, and what a sync app keeps in step, and lists the copies it finds there without ever
  moving them: beside a copy on this Mac such a copy is marked Stays, with a Show in Finder button in place of its
  checkbox and Quick Look, and a group whose every copy syncs is listed under Synced to Other Devices. The note
  beside Copies says what Stays means. `peel duplicates` marks such a copy `stays` and lists it under `synced` in
  its JSON.

### Fixed

#### Home

- The picture of your Mac is sharp: it was drawn from a small rendition and enlarged.

#### Updates

- An update waits for Peel to quit even when Peel sits in a folder with accented letters in its name, and the
  Install on Quit button is translated into Ukrainian, Russian, French, and Spanish (Sparkle 2.10.1).

#### Applications and Storage

- In every table of what would be removed, the circled i at the end of a row sits level with the row's checkbox,
  kind, and size. Before, it dropped below them whenever the badge or the kind took a second line in a narrow
  window.

#### Duplicates

- A chosen folder Peel doesn't scan is named with why, in Scan Settings, when it is added, and with the result: it
  holds app data, is a package, is outside your home folder, is a repository, or isn't there. Before, every such
  folder counted as one Peel couldn't read, and the page asked for Full Disk Access even when Peel had it.
- On a group's page, the Quick Look button sits level with the copy's badge and size, not below them.

## 1.2.0 (2026-10-24)

### Added

#### Terminal

- With Peel's prompt on, the Shell tab asks zsh which prompt a new window shows, and names the function that sets its
  own before each command, as Powerlevel10k does, or says that something sets it after Peel's file is read, as Starship
  does below Peel's line.
- The Shell, SSH, and Git tabs say when Peel's own file couldn't be read or when zsh, ssh, or Git didn't answer, and the
  Tools tab says so while it asks Homebrew.

#### Settings

- Privacy lists `api.github.com`, which Homebrew asks before an update or upgrade whether it and the taps kept on GitHub
  have changed.

#### Applications

- Bitdefender Endpoint Security for Mac and Sophos Endpoint are left to their makers' own uninstallers, and the app's
  page gives the maker's step.
- ExpressVPN, Private Internet Access, Cloudflare WARP, ZeroTier, Tunnelblick, and IVPN are left to their makers' own
  uninstallers, which also turn off what they keep in the system, such as a kill switch or a network extension: the
  app's page gives the command, opens the app whose own command removes it, or links the maker's instructions for the
  uninstaller on its disk image.
- Zscaler Client Connector and Arq are left to their makers' own uninstallers: Zscaler's asks for the uninstall password
  your organization set, and Arq's asks whether to delete its backup settings.
- Cisco AnyConnect, and Secure Client up to 5.1.2, are left to Cisco's uninstall script, the one that is on your Mac,
  and Symantec Endpoint Protection to the uninstall command in its own window.
- After a removal, Peel reads the files your shell runs when it starts and names the lines that still point to what
  moved, such as a `PATH` entry or an alias into the app, in the alert and in `peel uninstall`. It changes none of these
  files.

#### Developer

- Spring Boot, with the working folders its servers leave in the temporary folder each time they start (`tomcat.`,
  `tomcat-docbase.` or `jetty-docbase.` with the port and a number). One something wrote to in the last 15 minutes is
  listed and not selected, since a server still running may be using it.
- Lists the templates create-expo-app keeps in the temporary folder, and the Chrome that agent-browser downloads, which
  `agent-browser install` fetches again.

#### Build Artifacts

- Lists a project's `.expo` folder, and its `.astro` folder, which keeps the preferences set with `astro preferences`
  and is never selected.

### Changed

#### Tweaks

- Turn All Off puts back only what Peel changed and leaves what you set yourself as it is; the sentence under it counts
  Peel's changes, and its question names them.
- A setting set for this Mac alone, for every account by an administrator, or for every app at once shows with a lock,
  as one a profile locks does, since turning the switch off, by removing Peel's key, couldn't change it.
- The screenshot name is saved on Return or Save only.
- The notes say that a restart of Finder stops anything it is copying, that the window manager restarts for the gaps
  between tiled windows, and that macOS's menu bar items restart for the seconds on the clock.

#### Terminal

- Sign commits with your SSH key signs with the key Git already signs with, and its row names the key in use.
- The Tools tab asks Homebrew which tools it still offers only while Homebrew's own settings wouldn't make it update its
  lists over the network first.

#### Settings

- Privacy names the country an update check tells the App Store: that of the store an iPhone or iPad app came from, or
  else your Mac's region.

#### Applications

- Applications and `peel updates` ask the App Store about at most 20 apps a minute, the pace Apple documents for its
  lookup, so a Mac with many apps from the App Store is checked within it rather than all at once.
- Rescan asks about every app's updates again at once, whatever each one's schedule says.
- Peel reads Homebrew again once Homebrew has checked for new versions since Peel last read it, as after `brew update`
  in Terminal.
- With The App Store or The app's own feed preferred, an app its own source can't answer for gets what Homebrew knows,
  as with Automatic, and `peel updates` says the same as Applications. The note under Prefer updates from in Settings
  gives the order.
- A folder named like the app without the word of its release channel, as Zed Nightly keeps its settings in `zed`, is
  shown for review and never selected, and Orphaned Files counts it as the installed channel's.

#### Applications and Orphaned Files

- A sign-in a tool saved when you logged in, such as Docker's `config.json` or the folder of the Google Cloud CLI, is
  listed and never selected, since logging in again brings it back.
- ZeroTier's identity on its networks and Tunnelblick's shared VPN configurations, both kept in
  `/Library/Application Support`, are listed and never selected, like a VPN's connections in your home folder.
- The group folder where 1Password 7 kept its standalone vaults and their daily backups is listed and never selected,
  also when you uninstall 1Password 8, which uses it too.
- A folder holding a 1Password vault kept outside an account, `.opvault` or `.agilekeychain`, is listed and never
  selected, like one holding a KeePass database, and the pages that measure folders hold it back too.
- A torrent client's list of torrents and how far each one got, as Transmission, qBittorrent, BiglyBT, Deluge, Motrix,
  and WebTorrent keep them, is listed and never selected: without it the app forgets every transfer.
- The user profile of LibreOffice and Apache OpenOffice, with your own templates, AutoText, dictionaries, and the
  automatic backups of your documents, is listed and never selected.
- iTerm2's folder in Application Support, with the scripts and dynamic profiles you wrote, is listed and never selected.

#### Space

- A cache folder holding a `Clipboard` folder, as Raycast's holds the images of your clipboard history, is held back
  like other work an app keeps only in a cache.

### Fixed

#### Home

- Right after Peel updates itself, its helper no longer shows as not answering, and what only the helper can move
  is no longer locked, while the helper of the version before is still leaving: Peel waits for it to go, then asks
  again.
- The picture of your Mac keeps an even edge all around, with no pale smudge below a desktop Mac or a virtual
  machine's display.

#### Tweaks

- A number written as text, as `defaults write` stores it with no type flag, reads as the number it spells, so a wait
  before the hidden Dock slides out set that way no longer shows as off.
- Put Back on the screenshot folder leaves the setting to macOS, and says so, when the folder from before isn't there
  anymore, is in the Trash, or can't be written to, instead of writing back a folder screenshots can't be saved in. A
  folder on a disk that isn't connected is put back as it was, for when the disk is back.
- The folder for screenshots is written without a slash at its end.
- A write macOS refused keeps its word under the row until that tweak's next write lands, whatever other rows change.

#### Terminal

- Choosing a theme, changing one of its switches, or putting Terminal back writes nothing over Terminal's profiles when
  they can't be read, and the Themes tab says so.
- The command the Shell tab gives for `~/.zshrc` starts Peel's line on a line of its own, so a file whose last line has
  no newline after it keeps that line, and the tab says that zsh reads Peel's settings only for a line that reads them.
- Turning off Sign commits with your SSH key puts back every key as it was, so signing you had with another format, such
  as GPG, goes on as before.
- The Git tab writes down what each key held before Git writes the key, and quitting Peel waits for the change.
- Turn All Off on the Shell and SSH tabs never writes over a file of Peel's own that couldn't be read.
- The Terminal tab says from the start when Terminal's profiles can't be read, instead of asking you to choose a theme.
- Quitting Terminal from Peel's question applies the theme at once: Terminal counts as closed as soon as its process has
  ended, so the question no longer comes back a second time.

#### History

- Put Back makes each folder missing on the way back only after the guard allows it, through the folder it just made,
  and takes those folders back when the move is then refused.
- What the helper moved while its answer was lost is found in the Trash and recorded also without Full Disk Access.

#### Settings

- Open at Login reads and changes the login item away from the main thread, so the window no longer waits for macOS.
- Remove Peel gives you the helper's ledger as the helper moves it to the Trash, so emptying the Trash needs no
  administrator's password for it.
- When many of the folders you choose can't be used, the alert of App Folders and of Exclusions names the first few
  and counts the others, so its button stays on the screen, as do the alerts of Build Artifacts and Duplicates.
- When Peel can't read the folder that keeps the saved copies of settings, Saved Settings says so, with Show in Finder,
  rather than not showing at all as if no copy were kept.

#### Applications

- An app whose folder of system extensions Peel can't look into is left to Finder, as one whose extensions Peel can
  name, since only Finder's move asks macOS to remove them; its page and `peel uninstall` say so.
- When many apps stay after a removal, as without App Management, the alert names the first few and counts the others,
  so its Open System Settings button stays on the screen. It does the same with the apps to quit and the lines of your
  shell startup files, and Copy Details, offered whenever the alert names only the first few, gives them all. Several
  apps' question names the first few apps that go and that stay the same way.
- iPhone and iPad apps installed on the Mac from the App Store are checked for updates against their own listing, in the
  store they came from, and Mac apps sold together with their iPhone version against their Mac listing; both read "Can't
  check for updates" while the App Store listed their updates.
- An update from the App Store stays when a later answer, from a copy of Apple's catalog that isn't up to date yet,
  names an older version.
- An app only Homebrew can answer for, such as Visual Studio Code, no longer reads "Up to date" on what Homebrew knew
  days before: what Homebrew says counts for a day after it last checked for new versions, and the app's page then says
  when that was and that Update Homebrew lets Peel tell again. `peel updates` says it too.
- An update Homebrew learns of shows at once, also for an app it had called up to date.
- An app whose own feed couldn't be reached no longer reads "Up to date" on what Homebrew knew more than a day before,
  or once Homebrew no longer has the app, and its feed is asked again as often as any feed that fails.
- An update an app's own feed found stays when a later check can't reach the feed, even where Homebrew, not caught up
  yet, calls the app up to date.
- An update Homebrew no longer reports leaves the list as soon as Peel reads Homebrew again, rather than a day later.
- Applications and `peel updates` no longer check an app from Setapp against the feed of the version its maker sells
  directly, which its bundle may still carry: Setapp keeps it current, and the app's page says so. What an earlier Peel
  answered about it is forgotten at once.
- A folder named like the app is no longer selected while another app's name holds that name, as Epic Games Launcher
  holds Epic: it is listed as also used by that app.
- An app whose identifier a tool wrote for it, such as Electron's `com.electron.<name>`, no longer lists every other
  such app's files for review.
- The files of another app of the same maker that macOS knows, such as a build Xcode keeps, no longer show on an app's
  page.
- Reset offers the settings of an app's own helpers also when the app's identifier names no maker, such as
  `md.obsidian`.
- A Homebrew cask that names the app and quits the app's own helper is believed also when the app's identifier names no
  maker, such as `md.obsidian`, so the paths the cask names show on the app's page and in `peel leftovers`.
- Showing the page of an app macOS doesn't know yet, such as one in Downloads, no longer registers it with Launch
  Services: Peel draws its icon from the app's own files.
- While a removal of many items goes on, Peel reads again, once a second, which programs hold a file open, so a file an
  app opened meanwhile stays where it is.
- The folders an app names after the last part of its identifier, its name with a version right after it, are found too,
  such as Folx's `Folx3` folder and log and iTerm2's folder in Application Support.
- An app's page, `peel leftovers`, and `peel uninstall` no longer say Peel couldn't look inside a folder named by
  another program's identifier, such as Microsoft AutoUpdate's cache in `/Library/Caches`: it holds nothing of the
  app's.
- An app named like something macOS keeps for its own services, such as `Knowledge` in Application Support,
  `GeoServices` in Caches, `Assistant` in Logs, `Logging` in `/Library/Preferences`, WebKit's `Databases`, or the
  cookie store `Cookies.binarycookies`, no longer takes it: the app's page, `peel leftovers`, and `peel uninstall` leave
  it to macOS, whatever a Homebrew cask names.

#### Orphaned Files

- The folders a Spring Boot server's embedded Tomcat leaves in the temporary folder, named `tomcat.` with the port and a
  number, are no longer taken for apps' files, each listed as a gone app of its own.
- The folders macOS keeps for its own services, such as `ApplePushService` in `/Library/Application Support`, are no
  longer named among the folders Peel couldn't look inside, in Orphaned Files or on an app's page: only macOS reads
  them, and no other app's files are there.
- Something macOS keeps for its own services is no longer listed once an app of the same name is gone, such as
  `Application Support/Knowledge` after an app called Knowledge.
- Lists what an app with a tool's identifier left while another such app is installed.

#### Orphaned Files and Storage

- With many pages selected, the Move to Trash question no longer runs past the bottom of the screen and takes its
  buttons with it: it names the first few pages and counts the items of the others, which "Selected on N pages" lists.
- The Select menu in the toolbar of Orphaned Files, Space, Developer, Build Artifacts, and Installers opens the first
  page it selected on when no page is open, so what it selected shows, with Move to Trash, rather than nothing changing
  until a page is chosen.

#### Homebrew

- Clean Up, the download cleanups, and Uninstall run nothing while Peel can't read Homebrew's Cellar, or can't look into
  a formula's folder in it for an app you excluded, and say so: Homebrew deletes old versions for good, and Peel
  couldn't tell it which formulae your exclusions cover.

#### Space

- App Caches no longer selects what macOS keeps there for itself under a plain name, such as the picture of your Apple
  Account or Setup Assistant's cache, and Hidden App Caches leaves out two more of macOS's own audio services.
- Logs no longer selects the logs macOS writes for its own services, such as Siri's in `~/Library/Logs/Assistant` and
  those named `com.apple.`: as App Caches does with macOS's caches, it lists them and leaves them unselected.

#### Duplicates and File Search

- What they move goes as one removal, so a run that was interrupted shows in History as one interrupted removal.

#### Background Items

- A job whose program sits in a folder your account can't open is no longer said to have nothing left to run, nor
  offered for removal, and Orphaned Files no longer lists its file: launchd starts a daemon as root, which reaches it.

#### `peel`

- The command `peel uninstall` offers to copy works for an app whose name begins with `-` or `=`: the name comes last,
  quoted where a shell would read it otherwise, and after `--` when it begins with `-`, so it isn't read as an option.
- `peel leftovers` and `peel uninstall` say that a file found by its name inside a folder of macOS's own, such as
  `SyncServices`, sits inside a folder that belongs to macOS or to another installed app, as the app's row says, rather
  than inside another app's folder.

### Security

- Every folder on the way to a place Peel searches, such as `~/Library/Audio`, is refused whole, by the app and by
  the helper, so what is inside it can't go as part of its folder. A browser's own data folder still goes with the
  browser.
- A folder with a folder inside that macOS won't let Peel list is refused, by the app and by the helper, since a photo
  library, a browser's wallet, or work an app keeps only in a cache may be in there, and its row says so. One only an
  administrator can move is left to the helper, which looks inside as root.
- While you exclude an app, such a folder stays even when only the helper could move it, since a folder of the app you
  excluded may be in there and the helper knows nothing of your exclusions; the Homebrew page doesn't run
  `brew uninstall` on a package with one.

## 1.1.0 (2026-10-14)

> [!IMPORTANT]
> Peel 1.0.1 can't install an update itself. To update from it, quit Peel, move it from Applications to the Trash,
> and drag the new Peel into Applications: your History, exclusions, and settings stay. If Homebrew installed it, run
> `brew upgrade --cask peel` instead. If Home then says the helper isn't answering, choose Repair. From 1.1.0 on,
> Peel updates itself when you choose Install Update.

Peel now updates itself, sets apart what only an administrator can remove, and protects more of what nothing could
bring back, from files that sync to your other devices to chats and game saves. It finds more to clean, shows how far
along a removal is, and says within seconds when its helper isn't answering.

### Added

- **Updates:** Peel updates itself, through Sparkle. Choose Check for Updates in the Peel menu, or Install Update
  in About Peel when it says a new version is out; while Check for app updates is on, Peel also looks once a day. It
  shows what is new and installs the update only when you choose, once it has checked that it is signed as Peel's. A
  copy Homebrew installed updates itself the same way, and `brew upgrade --cask peel` still works.
- **Tweaks:** On macOS 27, Privacy has an Apple Intelligence section whose rows open the place where macOS keeps each
  feature's switch, as Apple's guide names it. Peel changes none of them.
- **Removals:** Says when an audio driver Peel moved stays loaded until you restart your Mac.
- **History:** On macOS 27, says under an audio driver in the Trash that it loads only after a restart once put
  back, and under an app that it shared its storage with another copy.
- **Applications:** Lists and uninstalls apps whose Info.plist names no identifier, such as OpenShot Video Editor.
- **Applications:** Move to Trash shows which app it is waiting for to quit and how many items have moved, on an
  app's page and on several apps' page.
- **Applications:** On several apps' page, a button jumps to each list.
- **Applications:** On macOS 27, says after an uninstall when macOS will still start the app's background items from
  the Trash, with a button that opens Login Items & Extensions, and `peel uninstall` says it too.
- **Orphaned Files:** Needs an Administrator, a new section at the head of the list, gathers what only an
  administrator can remove, says why Peel leaves it and how to remove it in Finder, and offers Show in Finder.
- **Orphaned Files:** Remembers what an uninstall left for an administrator, so it shows there once the app is gone,
  and the removal's alert says how many items stayed, with Open Orphaned Files.
- **Orphaned Files:** Lists the folders a gone code editor or JetBrains IDE named in its product file, and the
  manifests browsers keep for a helper program that is gone, which Peel's helper can now move from `/Library` too.
- **Orphaned Files:** Says that only macOS removes its copy of a system extension, and the steps that make it do so,
  names the app it was installed for once that app is gone, and on macOS 27 says at the head of a group why nothing
  in it can move.
- **Space:** A new area, Homebrew Service Logs, offers the logs Homebrew's services write in `/opt/homebrew/var/log`,
  on a Mac with Apple silicon, never their folders, and doesn't recommend a log written in the last 15 minutes.
- **Space:** Says at the top of a page how much of the folder moves there, which developer tools' folders hold the
  rest, and opens Developer for them.
- **Space:** On macOS 27, says how much Apple Intelligence may keep on this Mac, by Apple's own figures, and how much
  the AI models and datasets on the Developer page take.
- **Developer:** Lists the models more AI apps and libraries download, never selected for you: AnythingLLM,
  InvokeAI, ComfyUI, Mochi Diffusion, oMLX, GPT4All's app, TensorFlow Hub, Chroma, and twenty libraries and tools
  such as CLIP, EasyOCR, rembg, Docling, MLC LLM, and Vosk.
- **Developer:** Lists more caches: Google's updater's downloads, the Clojure CLI's classpaths, Metro's and Node's
  caches in the temporary folder, Gradle's native libraries, sbt's preloaded artifacts, Cabal's older folder, old
  Electron downloads, rustup's temporary files, Java Web Start's cache, Xcode's documentation index, and Chromium's
  former WebGPU cache.
- **Developer:** Lists VS Code's own caches and logs for VS Code Insiders, Windsurf, Devin, and every other editor
  built on VS Code, the caches of every build of Brave and of Brave Origin, and those of the sessions an Electron app
  opens, never unsaved files or profile data.
- **Developer:** Lists the caches and logs of coding agents such as Codex CLI, Kilo Code, Continue, and Cline, never
  their sessions, settings, or keys, and what MobileBuildMCP builds for each workspace.
- **Developer:** Offers the Git clone of CocoaPods' public specs, but only when it comes from CocoaPods' own
  repository.
- **Build Artifacts:** Knows 45 more tools: aider, atspkg, Autoconf, AWS SAM, Bloop, Bower, the Clojure CLI,
  Docusaurus, Eleventy, Eleventy Fetch, Elm, Hakyll, Jekyll, Lexical, LiquidHaskell, Meson, Mill, Next LS, Nx, nyc,
  Pants, PDM, Pixi, psc-package, Pulp, PureScript, Pyre, pytype, Quarto, React Router, reco, Remix, two TypeScript
  plugins for Rollup, Ruby Sass, sbt, the Serverless Framework, the Shopify CLI, SolidStart, Spago, SWC, Trigger.dev,
  Vercel, Vite SSG, and xwin. It also knows the platform folders Flutter generates.
- **Build Artifacts:** Names every chosen folder it couldn't search, and why, in the app and in `peel projects`,
  instead of saying that nothing was built there.
- **Installers and Backups:** Finds the downloads Safari never finished, and the updates apps downloaded through
  electron-updater, held back while their app runs.
- **iCloud Drive:** Shows downloads in the folders Finder shows them in, the biggest first, with a checkbox for each
  folder.
- **iCloud Drive:** Says how many downloads it leaves out because another copy on this Mac shares their space, and on
  macOS 27 counts the files Remove Downloads frees and lets you stop it.
- **Background Items:** On macOS 27, offers Remove for a job a deleted app left loaded, and says when an item runs
  from the Trash.
- **Command line:** `peel orphans` lists apart what needs an administrator, as `forAnAdministrator` in its JSON, and
  says when a match is only a hint; `peel uninstall` says how many items stayed for an administrator; and
  `peel apps --json` writes `null` for an app with no identifier.

### Changed

- **Safety:** Never moves anything that syncs to your other devices: besides iCloud Drive, now any file iCloud keeps
  in step, such as on a Desktop kept in iCloud, anything in a folder Syncthing, Resilio Sync, Synology Drive, or MEGA
  keeps in step, and the records iCloud keeps to stay in sync, from any page or from `peel`.
- **Safety:** Holds back more of what may exist only on this Mac, as it already did local mail and message history:
  WhatsApp's chats, Steam's game saves, Postgres.app's data folders, OBS's scene collections, and the backups an app
  keeps. They're listed with the reason, and you can still select them.
- **Safety:** When you uninstall an app, never offers a folder another installed app keeps its data in, or what one
  of Apple's packages installed. Build Artifacts never offers a Godot project's export credentials, and Space keeps
  the folder crash reports are saved in and offers only the reports, while History still puts the folder back if
  Peel 1.0.1 moved it.
- **Safety:** Never selects for you a launch job that runs another installed app's program, Chrome's native messaging
  folders while Brave reads them, or a folder holding a Solana program's key.
- **Safety:** Knows more browser wallets: Jupiter, Gate, NC Wallet, Wombat, Glow, and Wigwam in Chrome and the
  browsers built on it, and Station, Pontem, and Glow in Firefox. A browser profile that holds one stays whole.
- **Safety:** The helper's record of what it moves reaches the disk before it moves anything, and History right
  after a removal, so a power cut can't lose the way back.
- **Helper:** Says within seconds, even while Peel is busy, when the helper isn't answering, instead of after two
  minutes, and Home offers Repair. Home and Settings say Installing…, Repairing…, or Uninstalling… while it changes,
  and Home's other rows no longer wait for it.
- **Terminal:** The switch that reuses ssh connections says to leave it off with two accounts on one server.
- **History:** Names a reset and a saved copy of settings as what they are, and the Edit menu says Undo Reset.
- **Applications:** Leaves an app with a system extension, such as a VPN or a virtual camera, to Finder, since only
  Finder's move tells macOS to remove the extension: its page, Package Receipts, the Homebrew page, and
  `peel uninstall` say so. On macOS 27, Peel also says how System Settings deletes a network extension.
- **Applications:** Leaves security and management agents to their makers' uninstallers, with the documented step
  and a link: GlobalProtect, Cortex XDR, Cisco Secure Client, ESET Endpoint Security, Microsoft Defender, Netskope
  Client, and FortiClient. TeamViewer's system parts and the authorization plug-ins macOS loads at login are left to
  their own uninstallers too, and an uninstaller app a maker documents, such as Chrome Remote Desktop Host
  Uninstaller, is offered to open rather than moved.
- **Applications:** Uninstalls Citrix Workspace the way Citrix documents, by moving the app, and says first that
  Citrix's uninstaller will then delete the app and its system files, which History can't bring back.
- **Applications:** When an app's own background programs are all that keep it from moving, as with Teams and
  OneDrive, Peel stops them, moves the app, and starts them again if it stays.
- **Applications:** Says who holds an item that stays and what to do: quit the app, stop a program that has no window
  in Background Items, or, when macOS itself is using the item, let it stay.
- **Applications:** Takes along more of what is the app's: the folder its updater downloads into, the folders a
  JetBrains IDE or a VS Code editor names in its product file, an emptied folder named for the developer its
  signature names, Homebrew's record of a cask installed from a package, and the receipt of a package that wrote only
  the app.
- **Applications:** Lists Xcode's simulators when you uninstall Xcode, for you to review.
- **Applications:** On several apps' page, the two options sit side by side above the lists.
- **Package Receipts:** Leaves for you to choose a folder a package made that something else has filled.
- **Space:** Holds back a cache something wrote to in the last 15 minutes, and keeps an update an open app downloaded
  until the app quits.
- **Developer:** Lists Dart's package store as installed packages, never selected, since every Dart and Flutter
  project builds from it.
- **Build Artifacts:** Holds back a build folder Git tracks, reading the repository's own index: Peel never runs Git
  in your project.
- **Build Artifacts:** Never selects a Meson build folder, wherever it is and whatever its name, since it keeps the
  options it was set up with: 1.0.1 suggested the ones Meson tags as a cache.
- **Build Artifacts:** Refuses to search a folder where apps and tools keep what they install, such as an editor's
  extensions.
- **Duplicates:** Copies with different Finder comments are no longer duplicates.
- **iCloud Drive:** Lists only what Finder shows, the Documents of each app's folder, never the data an app keeps
  beside them.

### Fixed

- **Tweaks:** The screenshot folder can no longer be the Trash, and a folder screenshots can't be saved in says why.
- **Terminal:** The Git tab leaves a setting to a file your settings include, so Peel's value never wins over yours.
  Keep key passphrases in your keychain no longer stops an ssh installed from elsewhere, such as Homebrew's, which
  doesn't know `UseKeychain`, and delta's lines on the Tools tab turn on the line numbers its description promises.
  The Shell tab finds the `.zshrc` zsh reads when your `~/.zshenv` moves zsh's files with `ZDOTDIR`.
- **History:** Put Back brings a file a Homebrew cask or an installer receipt named back under the name the disk
  gives it, registers an app it brings back with macOS, and judges with your exclusions as `peel restore` does. Undo
  now stays off, as Put Back already did, while History or the exclusions can't be read.
- **Settings:** The copies of settings a reset saves are now listed, and putting one back leaves an excluded app
  alone.
- **Settings:** App Folders refuses the Trash, so apps there no longer count as installed.
- **Helper:** A failed change of the helper is said once, where it was asked for, and Settings says Checking… until
  the helper has answered.
- **Watch the Trash:** No longer offers an app's leftovers when another copy of the app is still installed.
- **Applications:** An uninstall no longer selects a folder of macOS or of another tool that only bears the app's
  name, nor the receipts of a related app that stays installed.
- **Applications:** An app Peel saw go keeps its files: they're never selected with another app whose identifier
  begins the same, and Orphaned Files lists them even while another app of the same maker is installed.
- **Applications:** Uninstalling Chrome no longer takes Chrome Remote Desktop's browser manifests, nor does Orphaned
  Files while its host is installed, and the manifests in the folders of Chrome's other channels are found.
- **Applications:** Totals no longer count twice an item that sits inside another one being moved.
- **Applications:** Storage that Sparkle's updater services share among apps is never taken as one app's at its
  uninstall.
- **Applications:** Peel never moves a folder it runs from, and no longer asks to quit a program of another account,
  which it could never quit.
- **Applications:** On several apps' page, an app's bundle stays among the apps when another chosen app lists it, and
  a click on an option no longer holds the window.
- **Applications:** The options to reset privacy permissions and remove from the Dock show only for an app that can
  move.
- **Applications:** An emptied maker's folder in the Mac's Library goes with the app when its files went through the
  helper.
- **Applications:** An item already gone when its turn came is no longer reported as a failure, and a program that
  holds an item is named in full.
- **Applications:** An app you exclude is never moved, even when you exclude it while its question is open, and never
  put back.
- **Applications:** Reading an app no longer registers it with macOS, so a copy on another disk or in a folder of old
  versions isn't made known to macOS.
- **Reset:** Starts nothing while History or the exclusions can't be read, and offers nothing for an app in the Trash
  or one you exclude, from the moment its page opens.
- **Reset:** Promises a copy of the settings only when it makes one, offers the copy back only once the settings were
  cleared, stays open while they go back, and closes its question when what it asks about changes.
- **Orphaned Files:** A file is listed once however many places reach it, and the settings a running background job
  keeps beside its file are no longer listed.
- **Package Receipts and Homebrew:** Forget Receipt, Forget Cask, and Forget All turn off while History or the
  exclusions can't be read, as every other removal does.
- **Homebrew:** A cask whose packages are all gone joins the casks already gone and can be forgotten, and an excluded
  app also stops `brew uninstall` of a cask installed from a package.
- **Space:** The command that deletes outdated simulator runtimes shows only where the simulator tool knows it, and
  an area whose folder Peel can't list reads Unknown instead of leaving the page.
- **Developer:** An app whose name holds a bracket or a star no longer has another folder's caches listed as its own.
- **Build Artifacts:** A repository no longer reads as one project per package: what a build leaves deep in a
  project, such as Python's `__pycache__` folders, is grouped under that project.
- **Build Artifacts:** A folder holding only build output no longer reads as too large to date.
- **Build Artifacts:** A project's Time Machine switch turns off again, and keeps in backups the folders Peel holds
  back, such as one with a wallet, a key, or a repository inside.
- **Selections across pages:** An item selected on two pages counts and moves once, instead of counting twice and
  failing on the second page.
- **Duplicates:** A disk's own Trash is never scanned, and the files of a chosen folder offered whole aren't offered
  again.
- **iCloud Drive and Duplicates:** Never look into a folder that lives only in the cloud, which made it download.
- **iCloud Drive:** Names each app's folder as macOS shows it.
- **Scans:** Build Artifacts and Intel Software no longer skip the folder that comes right after certain files, which
  hid recent edits and Intel programs.
- **File Search:** No longer lists what syncs to your other devices.
- **Background Items:** No longer calls an app's login item or agent orphaned because `launchctl` names no program
  for it.
- **Remove Peel:** Ends Peel's Finder extension, which no longer offers Uninstall with Peel once Peel is gone, takes
  no step while Peel itself can't move, no longer waits minutes for a helper that can't start, and says what stayed
  in your language.
- **Finder extension:** Its copyright in Get Info is in your language.
- **Command line:** `peel restore` lists only what can go back and says why each other item stays, and
  `peel inventory` and `peel updates` know the apps a cask installed from a package.
- **Every language:** Each of the 17 translations was read again, sentence by sentence, so it reads the way the
  language does, in macOS's own words.

### Security

- Only an administrator can install, repair, or uninstall Peel's helper. Before, a standard account could uninstall
  it for every administrator of the Mac.
- A launch job's file, or a browser's native messaging manifest, can no longer mislead Peel through a program path
  that hides a NUL character.

## 1.0.1 (2026-10-08)

The first public release, for macOS 26 and later, on every Mac that runs it: Apple silicon, and the Intel Macs
macOS 26 supports.

### Added

- Uninstalls apps, web apps Safari made and iPhone and iPad apps among them, together with the files they
  leave behind, and shows for each file why it matched and how sure Peel is.
- Takes an app's icon out of the Dock with the app, and resets the privacy permissions macOS gave it when you ask.
- Shows what each app opens by default, and what would open those files and links once it's gone.
- Finds files left by apps that are gone, caches of developer tools, what builds left in your projects,
  duplicate files and folders, installers and backups, files already safe in iCloud, large and old files, and
  what is taking up space.
- Leaves a project's build folders out of Time Machine when you ask it to.
- Resets an app's settings without uninstalling it, after saving them so they can be put back.
- Lists background items, extensions, plug-ins, what installer packages put on your Mac, and software that still
  needs Rosetta; starts, stops, enables, disables, or moves to the Trash a background item; moves a plug-in, or
  what a package installed, to the Trash; and forgets a package's receipt.
- Runs Homebrew's update, upgrade, uninstall, clean up, repair taps, and health check, scans your formulae for
  known vulnerabilities, and forgets a cask whose app is already gone, through the Trash.
- Changes settings macOS has, many of which it doesn't show, and puts back what was there when you turn one off.
- Gives Terminal one of 29 dark themes built on Apple's Clear Dark, puts back the profile it used before, and can
  leave out the "Last login" line, keep Terminal from reopening its windows, make Option the Meta key, and silence
  the bell.
- Sets up the command line from the same page: choose a prompt, turn on settings that zsh, Git, and ssh already
  have, and copy the Homebrew commands for command-line tools worth having, with the lines each one needs.
- Moves what it removes to the Trash instead of deleting it, says first when something can't be undone, and
  keeps a History that puts it back and lists what it didn't move, with the reason.
- Refuses to remove what nothing could bring back, such as keychains, crypto wallets, Mail, and photo libraries,
  whoever asks it to.
- Moves what sits in folders only an administrator can change, and puts it back, through a helper that answers
  administrators only, once you approve it.
- Keeps what you select on the pages that free space while you look at the others, and moves it all at once, as
  one entry in History.
- Selects what Peel recommends, everything you can select, or nothing, on one list or on every page of a tool at
  once, and asks first before it selects anything Peel doesn't recommend.
- Leaves alone the files, folders, and apps you exclude, and the folders named with an excluded app's identifier.
- Starts the sidebar with the tools most people use, and keeps each tool you turn on or off in Settings.
- Opens on Home: this Mac's chip, memory, and macOS version, how much of its disk is free, what Peel has moved to
  the Trash so far, and which permissions are on.
- Checks your apps for updates, shows what is new in each update that waits, keeps quiet about a version you skip
  or an app you stop checking, and watches the Trash for apps you remove yourself.
- Finds apps outside the Applications folders, in folders you add.
- Shows in the menu bar what each tool found last, and opens at login, when you turn those on.
- Notifies you of app updates, a Homebrew upgrade that ends or fails, a disk almost full, and an app you move to
  the Trash yourself, as you choose.
- Says in About when a new version of Peel is out, with where to get it, and downloads nothing itself.
- Exports what is installed and where each app came from, as JSON, CSV, plain text, or a Brewfile.
- Comes with the `peel` command for Terminal, a Finder extension, and actions for Shortcuts.
- Removes itself from Settings, with its helper, its login item, the link to the `peel` command, and its own
  files, but for the shell and ssh settings, which go on working.
- Speaks English and 17 other languages.
