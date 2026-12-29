# Using Peel

> [!NOTE]
> This guide shows what each tool in Peel does, what Peel asks for and why, and how to remove Peel.
> [README.md](README.md) says what Peel is and how to get it, [SAFETY.md](SAFETY.md) what it protects,
> [PRIVACY.md](PRIVACY.md) what it sends, and [TERMINAL.md](TERMINAL.md) every Terminal theme and setting.

> [!TIP]
> When something in Peel is not clear, click the ⓘ next to its name. It explains that thing in plain words. Next to
> a file, it tells you why Peel thinks the file belongs to the app.

<details>
<summary><strong>Words this guide uses</strong></summary>

<br>

- **Bundle identifier:** the name an app gives itself for macOS, such as `com.apple.Safari`. Peel finds the files
  of an app by it.
- **Signing team:** the developer account that signed an app. macOS shows it as a Team ID of 10 characters.
- **Formula and cask:** what Homebrew calls its packages. A formula is usually a command-line tool, and a cask is
  usually an app.
- **Launch agent and launch daemon:** a file that tells macOS to start a program in the background. An agent runs
  for an account, and a daemon runs for the whole Mac. This guide calls each one a job.
- **Receipt:** the record macOS keeps of what an installer package put on your disk.
- **Container:** the private folder macOS gives a sandboxed app for its data. A group container is one that the
  apps of one maker share.
- **Library:** the folder where apps keep their settings and data. There is one in your home folder, `~/Library`,
  and one that every account shares, `/Library`
- **Helper:** the part of Peel that runs as root, to move what only an administrator can change.

</details>

<details>
<summary><h2>Uninstall apps completely</h2></summary>

<p align="center">
  <img src="readme-assets/peel-uninstall-app-with-leftover-files.png" width="900" alt="Peel uninstalling Spotify: the app and the 20 items it left behind, in Application Support, caches, logs, web data, cookies, saved windows, preferences, and the temporary folders macOS keeps for it, each with its kind and size, selected and ready to move to the Trash, 15.53 GB in all, beside the Applications list with three updates waiting">
</p>

Dragging an app to the Trash leaves its files behind. Peel finds them, shows each one with the reason it belongs to
the app, and moves the app and what you leave selected to the Trash. History can put the app and its files back.

### How to uninstall an app

1. Choose the app in Applications. Peel lists the app and the files it found for it.
2. Look through the list. What Peel is sure of is already selected, and what it is unsure of waits under Review
   Before Removing.
3. Click Move to Trash. Peel asks first, unless you [turned that question off](#make-peel-ask-less). If the app is
   open, Peel has it quit before anything moves.

Once the app has quit, Peel looks again at what it left. If the app is still open after 10 seconds, Peel offers Force
Quit, which loses what the app has not saved.

There are other ways to start:

- Drop one or more apps on the Peel icon in the Dock.
- Select the checkboxes of several apps in the list to remove them together. What you select or deselect on their page
  stays as you left it when you add another app or take one out.
- Control-click an app in Finder and choose Uninstall with Peel, once the Finder extension is on in System Settings.
- Turn on Watch the Trash. Peel then notices when you drag an app to the Trash yourself, and offers to clear what it
  left behind. Watch the Trash needs Full Disk Access.

An app you keep outside the Applications folders, such as on another disk, joins the list once you add its folder
in Settings > General > App Folders.

### What Peel selects, and what it leaves to you

Peel searches the places where apps keep files, such as Application Support, caches, containers, preferences, logs,
and launch agents. Each file it finds comes with the reason that ties it to the app, such as its bundle identifier,
its signing team, or a Homebrew cask that names it.

- **Selected for you:** what Peel is sure, or nearly sure, belongs to this app alone.
- **Shown, and left to you:** what another app also uses, what may exist nowhere else, and what Peel only guesses
  at. What may exist nowhere else is, for example, a crypto wallet, a password database, a repository, local mail,
  or game saves. Guesses wait under Review Before Removing.
- **Cannot be selected:** what is locked in Finder, and what Peel never moves, such as anything that syncs to your
  other devices, an app container that holds your documents, or a folder around a photo or music library. Such a row
  has a symbol where its checkbox would be. Click the symbol to see why the row stays.
- **What only an administrator can move** goes through the helper. What the helper is not allowed to move stays
  where it is, and Orphaned Files lists it under Needs an Administrator, with how to remove it in Finder.

The Select menu has Select Recommended, Select All, and Deselect All. Select All also takes what Peel holds back,
and asks first when it does, unless you [turned that question off](#make-peel-ask-less). Command-A does what Select
All does.

### What goes with the app

2 more things go with the app, unless you deselect them in the question Move to Trash asks:

- **Reset privacy permissions.** Peel resets the permissions macOS gave the app, such as access to the camera and
  the microphone. History cannot undo this: the app asks again for each one.
- **Remove from the Dock.** Peel takes the app icon out of the Dock. History puts the icon back when you put the
  app back.

A link or a Finder alias to the app goes with it too, when it is in `/Applications` or in the Applications folder in
your home folder.

### Make Peel ask less

Settings > Applications has 4 choices for the pages of Applications. I recommend leaving them as they start, and
Restore Defaults brings them back.

- **Ask before moving an app to the Trash.** Turn it off, and Move to Trash moves what is selected right away, resets
  the privacy permissions of the app, and removes it from the Dock. The next page names what went to the Trash, with
  Undo beside it, until you choose another app. Undo cannot bring back the permissions. Peel still asks about an app it
  has a warning for, such as one that deletes files of its own once it moves.
- **Ask before quitting an open app.** Turn it off, and Peel asks an open app to quit as soon as you press Move to
  Trash, as Quit in its menu does. If the app opens itself again, Peel asks you. Force Quit is always your choice.
- **Ask before Select All adds what Peel does not recommend.** Turn it off, and Select All and Command-A select every
  row right away.
- **Open the page of an app with everything selected.** It starts off. Turn it on, and the rows under Review Before
  Removing start selected too, unless the app stays on this Mac.

What Peel never moves stays unselected, whatever you choose. Every other page asks as before, and so does the `peel`
command. While Peel waits for an app to quit, or looks again at what it left, you can still change your mind: leave
the page, and nothing moves.

### What Peel tells you along the way

Before and after a removal, Peel tells you what else you may want to do:

- restart your Mac, when macOS keeps using an audio driver that moved
- empty the Trash, when macOS still starts the login items of the app from there
- stop trusting a root certificate the app added, which stays trusted on this Mac
- run the command that removes what the app left in `/etc` or `/opt`
- run the command of the app that undoes a setting it changed
- copy first the data an app keeps inside itself, such as the worlds of MultiMC
- copy first what you added to a folder Homebrew installed, which its command deletes whole
- choose again a macOS setting the maker of the app asked you to change, as TimeMachineEditor asks you to set Time
  Machine to back up manually
- edit the lines that still point to what moved, in the files your shell runs when it starts

Peel gives each command and names each line. The commands are on the page of the app, under Commands to Run. With several
apps selected, their page also says what each app does or leaves, under What to Know Before They Go, and the question
Move to Trash asks counts the apps with steps for you. Peel runs none of those commands, and changes no keychain, none
of those folders, and none of your shell files.

### Apps that go another way

A few apps need more than a move to the Trash. The page of such an app says how it goes:

- **An app that installed a system extension,** such as a VPN or a virtual camera. Only a move to the Trash in
  Finder asks macOS to remove the extension, so the page says to move the app there.
- **An app whose maker documents an uninstaller of its own,** such as GlobalProtect, Microsoft Defender, ExpressVPN,
  or Laravel Herd. It is left to that uninstaller. When the app stays in its place after that, as Laravel Herd does,
  Peel can then move it.
- **An agent that an organization uses to manage its Macs,** such as Jamf Protect or CrowdStrike Falcon. It is left
  to its IT administrator. Elastic Agent, which you can also set up for your own Mac, is left to whoever installed it.
- **An app that runs its own uninstaller once it leaves the Applications folder,** such as Mullvad VPN or Citrix
  Workspace. Peel moves it only after it tells you what that uninstaller will do.
- **Peel itself** goes only with Remove Peel, in Settings > General.

### Reset an app without uninstalling it

Reset, on the page of an app, clears its settings and keeps the app. It never selects your own work. Peel saves a
copy of the settings first. Put them back from the Reset sheet right away, or later from Settings > General > Saved
Settings. A copy stays there until you move it to the Trash, since it can hold a license key or an account.

### What an app opens, and what installed it

At the end of the page of an app, More About lists the kinds of files and links the app opens by default. Beside
each is the app that would open it once this one is gone. More About also lists the installer packages that put the
app on your Mac, with what each left outside the app. Peel never changes which app opens what.

### Updates for your apps

Peel checks your apps for new versions. It shows what is new in the version that waits, even with no connection.
The setting Prefer updates from, in Settings > General, sets the order in which it asks:

- the update feed each app names, and for Microsoft Excel, Word, PowerPoint, Outlook, and OneNote the catalog of
  Microsoft AutoUpdate
- the App Store, for apps from it, iPhone and iPad apps on the Mac included
- Homebrew, for apps it installed

Apps that came with macOS are left to Software Update. Apps from Setapp are left to Setapp.

- **To ask about every app again at once,** choose Rescan in Applications.
- **To keep Peel quiet about an app,** choose Skip This Version or Never Check This App. Settings > General lists
  those apps under Muted Updates, where Check Again brings their updates back.
- **To stop the checks,** turn off Check for app updates in Settings > General. Peel then asks nobody, and
  Applications, the Homebrew page, and the menu bar show no update until you turn it back on.
- **When Peel cannot check an app,** its page says why.

[SAFETY.md](SAFETY.md#uninstalling-an-app) has the rest: where each way to start works, every rule for what is
selected, what happens to the Dock icon, and each thing Peel tells you. How update checks work is under
[Updates for your apps](SAFETY.md#updates-for-your-apps)

</details>

<details>
<summary><h2>Free up disk space</h2></summary>

<p align="center">
  <img src="readme-assets/peel-space-areas-of-your-disk.png" width="900" alt="The Space page in Peel: how much of the disk is free and used, the places that take the most room, from simulators and virtual machines to aerial wallpapers, Messages attachments, and app caches, each with its size, and Hidden App Caches open, with the cache each app keeps there and nothing selected">
</p>

8 pages help you free space. Start with Space, which shows what fills your disk, then open the page that fits:

- **Space:** what fills your disk, area by area, and which app or tool each area belongs to.
- **Orphaned Files:** files left behind by apps you already removed.
- **Developer:** caches of developer tools, editors, browsers, and AI models.
- **Build Artifacts:** what builds left in your projects, like `node_modules`, `DerivedData`, or `target`
- **Duplicates:** files and whole folders with identical contents.
- **Installers and Backups:** disk images, packages, downloads never finished, and your iPhone and iPad backups.
- **iCloud Drive:** files already safe in iCloud that are also downloaded to this Mac.
- **File Search:** files by name, kind, or size, narrowed by age.

2 things are true on all of them:

- **Nothing is selected for you.** The one exception is Duplicates, which selects copies after a scan you start.
- **A row Peel does not recommend says why.**

Space, Orphaned Files, Developer, and Installers and Backups do not look through a link, such as one left in place
of a folder you moved to another disk. They name it on the page instead.

[SAFETY.md](SAFETY.md#more-about-each-page) has the rules of each page in full: what it lists, what it never
selects for you, and why.

### One selection across the pages

What you select on Orphaned Files, Space, Developer, Build Artifacts, Installers and Backups, Duplicates, and File
Search stays selected while you look at the others. Move to Trash on any of them moves it all at once, as one entry
in History. The bar at the foot of the page says how many pages hold something selected, and lists them. Move to
Trash asks first.

### Space

Space shows what fills your disk, area by area, and what each area is. Choose an area to see what it holds.

- **Select Recommended** takes the items Peel could measure in an area and does not hold back.
- **What a program may still be using is held back,** such as a cache something wrote to in the last 15 minutes.
- **What an app or a tool manages itself is only measured,** such as Xcode simulators, the Docker disk, the versions
  of Node.js and Python your tools installed, or the conversations of Claude Code. When a command frees the space,
  Space gives it for you to copy into Terminal. Peel never runs it, since it deletes for good.
- **An area smaller than 50 MB is not listed,** unless Peel could not measure part of it, or you have its page open
  after a move.
- **What grew since the last time.** Under the name of an area, Peel says how much more it takes than on the last day
  you opened Space, once that is 50 MB or more. A Rescan the same day keeps the comparison.
- **A folder with too many items.** In an area, a folder that holds more than 20,000 items is listed as one row and
  left alone, since that is too many to read quickly. Nothing inside it is listed.
- **A warning when the disk fills up.** Peel can send a notification that opens Space when less than a tenth of your
  disk is available. Turn it on in Settings > General.

### Orphaned Files

Orphaned Files lists what apps you already removed left behind, one group for each app.

- **How a group finds its app.** By the identifier of the app, or by the name of an app Peel once saw on this Mac
  and that is now gone. What only a name ties to an app is shown and never selected for you.
- **The checkbox of a group** selects what Peel recommends of it. A group Peel is unsure of has a warning sign
  before its name, and its checkbox asks first. One such group is named like an app you still have.
- **Needs an Administrator** lists apart what only an administrator can move and the helper is not allowed to move,
  with how to remove it in Finder. Finder can delete it for good instead of keeping it in the Trash, and asks first.
- **What Peel does not list.** Peel lists nothing that only a guess could tie to an app, such as a folder named only
  for a maker, like `Google` in Application Support. Look for such folders yourself.

### Developer

<p align="center">
  <img src="readme-assets/peel-developer-caches-of-your-tools.png" width="900" alt="The Developer page in Peel: the tools whose caches it found, largest first, from LM Studio and Xcode to Clang, and npm open, with its four folders and nothing selected">
</p>

Developer shows what each of your developer tools keeps, folder by folder: the caches of Xcode, package managers,
build systems, editors, cloud and virtual machine tools, game engines, and AI models.

- **Select Recommended leaves out what you may want again,** such as Xcode archives, model weights, and installed
  packages.
- **What is never listed:** what a browser or an app keeps for you, a profile a browser still has open, a
  toolchain, or anything holding an account.
- **A tool that is running keeps its caches,** a coding agent in Terminal included. Quit it first. An older version of
  it can go meanwhile.
- **Models.** Under a store of models, while the Ollama, Hugging Face, or Docker program is on the Mac, the page
  gives the commands of that tool to list the models and remove one. Peel never runs them.

### Build Artifacts

Build Artifacts finds what builds left in the folders you choose, like `node_modules`, `DerivedData`, `target`,
`.nuxt`, `__pycache__`, and the Unity `Library` folder. Peel lists each one only when a file of the tool that makes it
is there to prove it.

- **Select Recommended leaves out a project changed in the last 7 days,** or whose last change Peel could not tell.
  It also leaves out what may not come back by itself, such as installed packages.
- **Folders to search.** Until you choose a folder, Peel offers the usual ones when you have them, such as
  `~/Developer`, `~/Projects`, or `~/Code`. It adds a folder only when you say so.
- **Folders Peel never searches:** a hidden folder, a Library, or a folder a tool fills, such as `node_modules`.
  Choosing one, or a folder inside one, is refused.

### Duplicates

Duplicates finds files and whole folders with identical contents, compared with SHA-256. Unless you choose folders,
it looks in Desktop, Documents, Downloads, Pictures, Movies, and Music.

- **One copy is always kept.** After a scan you start, Peel selects every copy in each group except the one it
  suggests keeping. Look before you move them.
- **Files under 100 KB,** and folders holding less, are left out unless you choose a smaller size.
- **A copy marked Stays is never moved,** and its note says why. An app may look for it by its place, as Obsidian does
  in a vault, or it may be on a network disk, where macOS keeps no Trash. Groups in which every copy stays are left
  out, and the page says how many and why. Those that sync or are on a network disk are listed apart.
- **To keep every copy in a folder where it is,** turn on Keep its copies beside that folder in Scan Settings. The list
  on screen follows at once.
- **Right before the copies move,** Peel reads them again, with one of those that stay, so moving them takes about as
  long as reading them. The bar says how much it has read, and Stop ends it: until it is done, nothing has moved.

### Installers and Backups

Installers and Backups lists disk images and packages, macOS installers, device firmware, downloads never finished,
and updates your apps downloaded. It looks in Downloads, Desktop, Documents, Public, and Shared, and in the folders
directly inside them.

- **Select Recommended takes only what you can download again.** A disk image can also be one you made to keep files
  in, so look before you select it.
- **A downloaded update says its version,** and whether the app already installed it, when Peel can read that from the
  update. Some apps keep their last update even after they install it, so that the next one downloads only what changed.
  If you move it, nothing breaks: the next update is a full download.
- **Your iPhone and iPad backups** are listed with their size once Peel has Full Disk Access, and never moved. You
  delete one in System Settings, which their page opens.
- **An installer, download, or update smaller than 20 MB is not listed.**

### iCloud Drive

iCloud Drive lists files already safe in iCloud that are also downloaded to this Mac. Remove Downloads, as in
Finder, takes away only the copy on this Mac. Each file stays in iCloud and downloads again when you open it, which
takes an internet connection.

- **The page needs Full Disk Access** to see what is kept on this Mac.
- **The documents of an app are listed and not selected,** since the app may expect them on this Mac.
- **The checkbox of a folder** selects every file in it that Peel recommends.

### File Search

File Search finds files by name, kind, or size, and narrows them by age. It looks in your home folder or across the
disks of this Mac, not network volumes, and shows up to 2,000 at a time.

- **Type words from the name of a file,** in any order: "invoice 2024" finds `Invoice March 2024.pdf`.
- **It finds files through Spotlight.** So a folder in System Settings > Spotlight > Search Privacy is not searched.
- **Without Full Disk Access,** macOS may keep files in folders such as Documents out of a search. The page says so.
- **The size of a file is what moving it frees,** and the list goes by it.
- **What is never recommended:** a file in a Library folder, in a repository, or in Shared. A file an app keeps in a
  folder of its own, such as a song of the Music app or an image in a vault of Obsidian. A wallet file, a password
  database, an encrypted disk image, or the disk of a virtual machine. A file a program has open, or a download that
  changed in the last day. A file that needs an administrator stays where it is.

</details>

<details>
<summary><h2>See what else is installed</h2></summary>

<p align="center">
  <img src="readme-assets/peel-homebrew-updates-and-cleanup.png" width="900" alt="The Homebrew page in Peel: the version and location of Homebrew, its maintenance buttons, and the packages with updates waiting. Beside them, cloudflared with its version, the update waiting, its homepage, Uninstall, and Upgrade">
</p>

In the picture above, the ⓘ beside Scan for Vulnerabilities is open: a short explanation in plain words.

6 pages show what else is installed on your Mac:

- **Background Items:** launch agents and daemons, and the app that added each one.
- **Extensions:** app extensions and system extensions, and the app each one came with.
- **Plug-ins:** the plug-ins in the Library folders made for them.
- **Package Receipts:** what installer packages put on your startup disk.
- **Intel Software:** what still needs Rosetta.
- **Homebrew:** your formulae and casks.

### Background Items

Background Items lists launch agents and daemons, and the app that added each one. Apps set to open at login are in
System Settings > General > Login Items & Extensions, not here.

- **What you can do with a job.** Stop or restart it while it runs. Run it now, or unload it, while it waits for
  its time. Load it, enable or disable it, show it in Finder, or move it to the Trash. Jobs that run as root go
  through the helper.
- **A job that runs an app you have open,** such as one that opened it when you logged in. Peel asks the app to quit
  before it stops or restarts the job, so the app can save what is open. While the app stays open, the job runs on.
- **What a row tells you.** A row tells you when its program is gone, when its command looks unusual, when its app
  is in the Trash, and when its app has left this Mac.
- **A job of an app that goes another way,** such as an app its maker removes with an uninstaller, or an agent of
  an organization, says so, as the page of that app does.
- **A job a deleted app left loaded.** The Remove command takes it out.
- **A job turned off in System Settings,** or waiting for approval there, is only ever stopped here, never started.
- **Edit…** beside the file of an agent in your own `~/Library/LaunchAgents` opens the file as text. Save moves the
  file as it was to the Trash and writes yours in its place.

[SAFETY.md](SAFETY.md#background-items) says more about what a row tells you.

### Extensions

Extensions lists app extensions and system extensions. For each one it shows:

- the app it came with, and whether that app is still installed
- whether it is on, where macOS says so. Most kinds stay off until someone turns them on, such as a Finder or a sharing
  extension
- where it is turned on or off:
  - its category in System Settings > General > Login Items & Extensions, for most
  - System Settings > General > AutoFill & Passwords, for a password manager
  - Safari > Settings > Extensions, or Mail > Settings > Extensions, for an extension of either app, whose state only
    that app shows
  - Edit Widgets, for a widget, and Edit Controls, for a control in Control Center
  - nowhere, for what Shortcuts and Siri use, and for a kind System Settings does not list, such as notifications

### Plug-ins

Plug-ins lists the plug-ins in the Library folders made for them, from audio units and camera plug-ins to Quick
Look. Each is shown with the installed app that claims it, or with an app Peel once saw on this Mac that is now
gone, when the plug-in carries its identifier. You can move each to the Trash. Peel first says one of 5 things:

- that apps using it may stop working
- that macOS loads a camera plug-in only once legacy video device support has been restored in macOS Recovery
- that nothing loads it: macOS no longer loads a Quick Look generator, an old Internet plug-in such as Flash, or a
  contextual menu item, and it loads some kinds of plug-ins only from `/Library`
- that a Quick Action leaves the Services menu and Quick Actions, and may be one somebody made in Automator
- that you will no longer be able to type with an input method, which Peel quits first if it is running

An input method that is an app moves from here by itself. To remove it with its settings and data, drop it on the
Peel icon in the Dock, or Control-click it in Finder and choose Uninstall with Peel.

A plug-in can be part of a product its maker removes with an uninstaller of its own, such as Boom 3D or Google Japanese
Input. Its page then names that uninstaller, which also takes what Plug-ins does not list.

### Package Receipts

Package Receipts shows what installer packages other than those from Apple put on your startup disk, as their
receipts list it, for every account or for yours alone. You can move it to the Trash item by item.

- **Nothing is selected for you.** Select Recommended leaves out a folder a package made that now holds what
  something else put there, and all of a package while an app it installed is still there.
- **Forget Receipt** moves the receipt itself to the Trash, through the helper when that is needed, so macOS
  no longer counts the package as installed. Peel offers it right away once nothing the receipt lists is left on
  your disk. While something may be left of a package that a Homebrew cask installed, the question says that Homebrew
  can no longer uninstall it without the receipt.
- **Forget All** does so at once for every package listed under Receipt Only, whose receipt lists nothing still on
  your Mac. Without the helper, it forgets those installed for your account alone. Both commands are in the File
  menu too, where the keyboard reaches them.
- **An app a package installed follows the rules of its own page,** and the rest of its package follows them too, as
  do the parts of the app another package put there. What is left to Finder, to the uninstaller of the maker, or to the
  administrator of your organization stays where it is. What may exist only on this Mac is shown and not selected.

<details>
<summary><strong>More about Package Receipts</strong></summary>

<br>

- **A product with an uninstaller from its maker.** Once no app of that product is installed, a receipt it left
  names the uninstaller its maker documents. An example is the Bitdefender agent.
- **A product with no app.** Its receipt names the way out its maker gives: an uninstaller, the instructions or
  commands on its page, a script its package put on your Mac, or `brew uninstall --cask` when Homebrew may have
  installed it. Peel names a script, or the Homebrew command that runs it, only while root alone can change that
  script. [SAFETY.md](SAFETY.md#package-receipts) names each of these products and its way out.
- **A step that deletes for good.** Where the way out deletes data for good, such as everything in `/nix`, Peel
  gives the warning first.

</details>

### Intel Software

Intel Software shows what still needs Rosetta, which macOS 27 is the last release to offer for most Intel software:

- apps, and apps built for both that ask macOS to open them as Intel
- the Intel-only parts inside other apps
- plug-ins, drivers, and background items
- the Java runtimes in `Java/JavaVirtualMachines`, in either Library
- the commands in `/usr/local`, in `/opt/homebrew` (Homebrew), in `/opt/local` (MacPorts), and in `~/bin` and
  `~/.local/bin` in your home folder

The page of each says what to do about it. For an app, look for a version for Apple silicon first: in the App Store,
on the website of its maker, or with Check for Updates in the app. On an Intel Mac there is nothing to do.

A command from Homebrew comes with the formula or cask that installed it, and with the command that uninstalls it
when the Homebrew page reads another Homebrew. A command from MacPorts comes with the step MacPorts itself gives,
`sudo port migrate`. The page names any folder or program it could not read, since something there may need Rosetta
too.

### Homebrew

Homebrew lists your formulae and casks, with Update, Clean Up, Repair Taps, Check Health, Scan for Vulnerabilities,
Upgrade, and Uninstall. Clean Up has 2 deeper cleanups, which also clear the downloads older than 30 days, or every
download. Each of the 3 also uninstalls the formulae nothing needs anymore, and its question says which.

- **Homebrew deletes for good.** Uninstall and the cleanups delete for good, as Homebrew does. A cask upgrade
  does too, since it deletes the version of the app it replaces. Peel says so before you confirm each, on the
  page of an app too. Where a cask installed a whole folder in Applications, such as Fiji, Peel also names what you
  added to it since, which Homebrew deletes with it.
- **A cask that asks for an administrator password.** The page gives the command to run in Terminal instead, and says
  beside it what Homebrew deletes for good.
- **A cask that you install by hand.** Homebrew does not upgrade a cask that comes as an installer you open yourself.
  The page gives the command that gets the new installer, which you then open.
- **A cask whose uninstall script is gone,** as after the uninstaller of its maker. Homebrew runs that script at an
  uninstall and at an upgrade, and stops when it is not there. Peel adds `--force` to both, so Homebrew goes on without
  it. What only that script removes then stays on the Mac.
- **Apps quit first.** Homebrew replaces or deletes the app of a cask even while it runs. So Peel asks the app to
  quit first, and opens it again after an upgrade. The question before Uninstall names any other program that runs from
  the package, for you to quit.
- **When Uninstall stays off,** the reason is beside it or in a note above it. Uninstall and Upgrade both stay off for a
  package you excluded, and for one you pinned with `brew pin`, whose note gives the command that unpins it.
- **A package from a tap Homebrew does not trust.** Homebrew cannot say whether a newer version is out, and leaves such
  a formula out of its own list. Peel lists it all the same, in an exported Brewfile too, and its page gives the command
  that trusts it.
- **Not Found on This Mac** lists apart 2 kinds of casks: one whose app is not where Homebrew put it anymore, and
  one with no app whose packages macOS has no receipt for. Forget Cask moves the record Homebrew keeps of such a
  cask to the Trash, so Homebrew stops listing it, and History can put it back. Forget All does so for every one of
  them except a cask you excluded.
- **A proxy for Homebrew** goes in `~/.homebrew/brew.env`, such as `https_proxy=http://proxy.example:8080`, since
  Peel runs Homebrew without your shell settings.
- **Upgrade All,** at the head of the packages with updates, and Forget All are in the File menu too, where the
  keyboard reaches them.

[SAFETY.md](SAFETY.md#homebrew) says more about each of these.

</details>

<details>
<summary><h2>Tweak your Mac</h2></summary>

<p align="center">
  <img src="readme-assets/peel-tweaks-hidden-macos-settings.png" width="900" alt="The Tweaks page in Peel, on Screenshots: no floating thumbnail after a screenshot, where screenshots are saved, no window shadow from the screencapture command, names without the date, what screenshots are named, and JPEG instead of PNG, each with its own control, and Turn All Off">
</p>

Tweaks gathers 40 settings macOS already has, many of them out of sight, in 6 groups: Dock, Screenshots, Finder,
Typing, Windows, and Privacy. For example:

- make a hidden Dock appear at once
- save screenshots where you want them, and without the floating thumbnail
- show hidden files and every file extension in Finder
- keep straight quotes as you type
- drag a window from anywhere in it
- put seconds on the menu bar clock

Each tweak says what it changes. Turning it off puts back what was there before, or leaves it to macOS. Turn All
Off, shown while Peel has changed something, puts back everything Peel changed and leaves what you set yourself as
it is.

On macOS 27, Privacy also has an Apple Intelligence section. Each row opens the place where Apple says to turn that
feature off, in System Settings or in the app. Peel changes none of them.

</details>

<details>
<summary><h2>Set up Terminal</h2></summary>

<p align="center">
  <img src="Terminal/Renders/Incandescence.png" width="49%" alt="The Incandescence theme in Terminal">
  <img src="Terminal/Renders/Selenium.png" width="49%" alt="The Selenium theme in Terminal">
</p>

Peel comes with 29 dark themes for Terminal, built on Clear Dark from Apple. Choose one, and Terminal opens with it
in every new window. Put Back gives Terminal the profiles it used before.

The same page can also:

- leave out the "Last login" line
- keep Terminal from reopening its windows
- make Option the Meta key and silence the bell in a Peel theme
- show the line that stops the shell from saving its sessions

It sets up the command line as well:

- **A prompt** you put together, with a preview, or the one macOS sets.
- **Settings zsh, Git, and ssh already have,** each with a switch: a longer history shared between windows, Up and
  Down that find what you started typing, Tab completion with a menu, rebase when pulling, and connections that
  stay alive.
- **Tools** suggests command-line tools worth having, with the Homebrew command and the lines to add.

Peel never edits your shell or ssh files. It writes the zsh and ssh settings to files of its own, which zsh reads
through one line you add and ssh through 2. It changes the Git settings with `git config`

- Turning a Git setting off puts back what you had before Peel set it. One you set yourself goes back to the Git
  default.
- Turn All Off, shown while a tab has something on, undoes what Peel set there, and on the Git tab also what you
  set yourself.

[TERMINAL.md](TERMINAL.md) shows every theme and every setting, with what each one writes.

</details>

<details>
<summary><h2>History and Exclusions</h2></summary>

<p align="center">
  <img src="readme-assets/peel-history-put-back-from-trash.png" width="900" alt="History in Peel: the removals of the past week, newest first, and Blender open, moved to the Trash three hours ago with its app, support folder, caches, and saved windows, each item ready to put back">
</p>

### History

History holds everything Peel moved to the Trash, ready to put back, from the app and from Terminal alike. It puts
back what is still in the Trash.

- **Undo.** While Peel stays open, Undo in the Edit menu puts back the last removal you made in it.
- **Not Moved** lists what Peel was asked to move and would not, with the reason for each item, such as a file a
  program is still using. An entry shows in Finder each item still where it was. It also
  opens the tool the item was to move from, where a new scan judges it again.
- **Deleted by Homebrew** lists each uninstall and cleanup that Homebrew ran from the Homebrew page, with what
  Homebrew said and, for an uninstall, the package. Nothing there can be put back.
- **How much it keeps.** History keeps the latest 20,000 items, fewer when their paths are very long. It says once
  how many older removals it no longer lists, and Peel moves no more at once than History can keep. Not Moved keeps
  the latest 5,000 items and says the same of what it no longer lists. Deleted by Homebrew keeps at most the latest
  1,000 commands, fewer when what Homebrew said is long.

<details>
<summary><strong>More about tidying History</strong></summary>

<br>

- **Forget…** Check the removals and entries you no longer need, or choose Select All. Forget… at the foot then asks
  once and takes them off the list. From a checked removal, it takes off only the items that have already left the
  Trash. A checked entry of Not Moved or Deleted by Homebrew is taken off whole. What is still in the Trash, or on a
  disk that is not connected, stays listed.
- **Select What Left the Trash,** first in the Select menu of the toolbar, checks only the removals from which
  something has left the Trash. Each is marked in the list with a crossed-out Trash symbol, which says under the
  pointer whether all of it has left or only a part.
- **Edit > Select and Command-A** act where the keyboard focus is. In the list of removals they check removals.
  After a click on the name of an item, which takes the focus into the page of its removal, they select the items of
  that removal you can put back.

</details>

### Exclusions

Exclusions are the files, folders, and apps Peel must never touch. Add them in Settings > Exclusions, or
Control-click a row and choose Exclude from Peel.

- **An excluded app** still appears in Applications, and its jobs in Background Items. Peel will not offer to
  remove or reset it, or act on its jobs. It also leaves out of every page the folders named exactly with its
  identifier, such as its caches, and an update it downloaded. To keep its other files, such as plug-ins or a
  folder named after it, exclude them too.
- **This Belongs To…** In Orphaned Files, Control-click a group and choose This Belongs To… Peel then stops
  listing the group while the app or the command-line tool you chose is installed.

<details>
<summary><strong>More about This Belongs To…</strong></summary>

<br>

- A command-line tool counts when Homebrew installed it, or when it is a command in `/usr/local/bin`, in
  `/opt/local/bin` (MacPorts), or in `bin` and `.local/bin` in your home folder.
- An app with no bundle identifier, such as a game launcher, counts while it stays where it was when you
  chose it.

</details>

</details>

<details>
<summary><h2>More ways to use Peel</h2></summary>

<p align="center">
  <img src="readme-assets/peel-settings-sidebar-tools.png" width="900" alt="Settings in Peel, on General: app updates, App Folders, the Homebrew Peel uses, what Peel does while it runs, and Choose Tools open, with a checkbox for each tool the sidebar can show">
</p>

Settings > General holds the choices for Peel, among them which tools the sidebar shows. Settings also has
Exclusions, Helper, Applications, where you can [make Peel ask less](#make-peel-ask-less), and Privacy, which says
what Peel sends and every place it may contact.

- **Export List of Apps,** in the File menu and in the toolbar of Applications, saves what is installed and where
  each app came from. It writes JSON, a spreadsheet, plain text, or, with Homebrew 4.4.25 or later installed, a
  Brewfile. Installed On is the day the app last arrived in its folder, which changes when an update replaces the
  app.
- **Shortcuts** has actions that open a page in Peel for you to look at. None of them removes anything. A shortcut
  with Show in Peel can have a keyboard shortcut of its own: in the Shortcuts app, open the details of the shortcut
  and choose Add Keyboard Shortcut. Those keys then open that page from any app.
- **The sidebar.** Turn off the tools you do not use in Settings, and they leave the sidebar. The View menu and
  Shortcuts still open them. Home, Applications, and History always stay.
- **The menu bar.** With Show in Menu Bar on, the Peel item in the menu bar lists what each tool found the last
  time it looked, a line per tool that opens it in Peel. It never adds them up into one figure and never selects
  anything for you.
- **The `peel` command** does most of what Peel does, from Terminal, as [The `peel` command](#the-peel-command)
  says.

<details>
<summary><strong>Peel from the keyboard</strong></summary>

<br>

- **Tab** goes from one list to the next, the sidebar included, and to the search field. With Keyboard navigation on,
  in System Settings > Keyboard, it stops at buttons and menus too.
- **The arrow keys choose a row, and Space selects or deselects it,** as a click on its checkbox does, wherever rows
  have one. In the list of apps, Space gathers the apps to remove together. In iCloud Drive, the right arrow key opens
  a folder and the left one closes it.
- **Edit > Select** has the Select commands of the page you are on, and Command-A is its Select All.
- **A button inside a list,** where Tab does not stop, has a command in the File menu, such as Forget Receipt or
  Upgrade All.
- **Command-Delete** is Move to Trash, and Command-Z puts the last removal back. Command-F goes to the search field,
  Command-R scans again, and Command-Period stops a scan.
- **Command-1 to Command-9** open the first 9 tools of the View menu, and Command-0 the window of Peel.
- **VoiceOver** reads each row as its checkbox, with its size, and gives the reason in its note as a hint. When a scan
  ends, it says what the scan found.

</details>

<details>
<summary><strong>More about the sidebar and the menu bar</strong></summary>

<br>

- **Tools that start turned off:** Build Artifacts, Intel Software, and Terminal. Homebrew starts on only when
  Homebrew is installed, and iCloud Drive only when it is set up on this Mac. The System group, with Background
  Items, Extensions, and Plug-ins, starts closed. What you turn on or off stays so, and so does a group you open or
  close.
- **Hide from the Dock while no window is open.** Turn it on as well, and the Peel icon leaves the Dock when you
  close its last window. It comes back when you open Peel again from the menu bar, Finder, or Spotlight.
- **A full menu bar.** If the menu bar is full, macOS may hide the Peel item there, and you open Peel from
  Finder or Spotlight.
- **While Peel is hidden,** its icon stays in the Dock, and either that icon or the Peel item in the menu bar
  brings it back.

</details>

</details>

<details>
<summary><h2>The <code>peel</code> command</h2></summary>

The `peel` command does most of what Peel does, from Terminal. [README.md](README.md#the-peel-command) lists its
commands.

- **Getting it.** The command ships inside Peel. Settings > General shows, beside Command-line tool, the command
  that puts it on your path. Copy it and run it in Terminal, which asks for your password. A Homebrew install puts
  it there for you.
- **It asks first.** Every command that moves something shows its plan and asks before it moves anything.
  `--dry-run` only shows the plan, and `-y` skips the question.
- **What the app would do.** It moves only what the app would suggest, or a group of orphaned files you name with
  `peel orphans --remove`. It goes through the same checks and into the same History. Anything that needs an
  administrator is left to the app, and the command will not run under `sudo`

<details>
<summary><strong>More for scripts and agents</strong></summary>

<br>

- **Only when you can answer.** It asks only in a terminal where you can see the plan and type, so with its output
  sent to a file or a pipe it needs `-y`. It ignores keys typed before the question appeared. Answering no exits
  with code 2, so `peel uninstall Foo && next-step` stops there.
- **A standard account.** The command Settings gives runs `sudo`. So on a standard account Peel says it needs an
  administrator, and gives instead a line to add to the startup file your shell reads, such as `~/.zshrc`, or
  `config.fish` for fish. That line runs the command from that account alone.
- **JSON.** `apps`, `leftovers`, `orphans`, `space`, `caches`, `projects`, `duplicates`, `search`, `history`,
  `updates`, and `exclusions list` take `--json`, which lists. With `--remove`, `orphans`, `space`, `caches`,
  `projects`, and `duplicates` report once the move is done, as `uninstall --json` does: each item and why it stays,
  what moved, and what failed and why. Since it shows no plan to answer, `--json` with a removal needs `-y`, or
  `--dry-run` for the report of what would go.
- **What the reports hold.** `uninstall --json` also says whether the privacy reset happened, the folders Peel
  could not read, the lines of your shell files that still name what moved, and, in `jobsNotStarted`, the background
  jobs it stopped for the move that did not start again. `leftovers --json` and `uninstall --dry-run --json` say in
  `appStays` why the app itself would stay, when it would, since none of its files moves then. `leftovers --json` and
  `uninstall --json` give in `uninstallerOnThisMac` the path of the uninstaller the maker put in or beside the app,
  which the page of the app offers too, and in `dataInsideTheApp` the folder inside the app that holds your data.
  `leftovers --json`, `orphans --json`, `space --json`, and `uninstall --json` say in `needsFullDiskAccess` whether Full
  Disk Access would open a folder Peel could not read, and in `closedEvenWithFullDiskAccess` whether macOS keeps one
  closed even with it. `orphans --json` and `space --json` list under `keptElsewhere` what Peel leaves out because it is
  behind a link, and under `keptElsewhereLinks` where each link leads. In `space <area> --json`, `stays` says why an item
  would not move, such as `leftToDeveloper` for a folder that `peel caches` lists, and `commands` holds what frees an
  area Peel only lists. A size nobody knows is `null`, never 0. What a scan could not read is said on standard error too.
- **The exit status** says how it ended:
  - 0 when it did what was asked, which for `--dry-run` is showing the plan, whatever would stay
  - 1 when something failed or stayed where it was
  - 2 when you answered no
  - 64 when the command is wrong, or it would have to ask and cannot
- **Completions and manual.** A Homebrew install sets up its completions for zsh, bash, and fish, and its manual
  page, `man peel`. Otherwise `peel --generate-completion-script zsh` (or `bash`, or `fish`) writes the completions
  for your shell, and `man /Applications/Peel.app/Contents/Resources/man/peel.1` shows the manual page.

</details>

</details>

<details>
<summary><h2>What Peel asks for, and why</h2></summary>

<p align="center">
  <img src="readme-assets/peel-home-permissions-and-disk-space.png" width="900" alt="Home in Peel, beside the sidebar with every tool: the chip, memory, macOS version, and free space of this Mac, what Peel has moved to the Trash so far, and which permissions are on">
</p>

Peel opens without any of these and does more with each one. Home, in the picture above, shows which ones are on.
It takes you straight to the right place in System Settings, or, for the command line, in Settings in Peel.

| Permission | What it lets Peel do |
|---|---|
| Full Disk Access | Look inside the Trash and the private folders where apps keep their data. Without it, Peel cannot find everything an app leaves behind. Watch the Trash, the iCloud Drive page, and the list of iPhone and iPad backups need it too, and without it File Search may miss files in folders such as Documents. Put Back works without it only for what the Peel app or its helper moved to the Trash, not for what the `peel` command did. |
| App Management (optional on macOS 27) | On macOS 26, move an app from another developer to the Trash. Without it, macOS may refuse to move an app, and Peel then leaves the files of that app where they are too. On macOS 27, Peel moves apps without it. Homebrew needs it too, when Peel runs it to upgrade an app that another account installed, or on macOS 26 to uninstall one. |
| Helper | Move to the Trash, and put back, what sits in folders only an administrator can change, such as the leftovers of an app, the caches and logs Space lists for every account, and the files and receipt of an installer package. Start, stop, enable, or disable background items from other developers that run as root. For an administrator alone, tell who signed the program such an item runs when your account cannot open it, so Background Items knows the agents of your organization. |
| Notifications (optional) | Tell you when your apps have updates, when Homebrew finishes an upgrade or runs into a problem, when your disk is almost full if you turn that warning on, and, with Watch the Trash on, when you move an app to the Trash yourself. While they are off, Settings > General says so under those 2 switches. |
| Folders macOS asks about | Without Full Disk Access, macOS asks the first time Peel looks in Desktop, Documents, or Downloads for installers, duplicates, what builds left, and what iCloud Drive keeps there, or at your cloud folders to measure them. It also asks about your media library in Apple Music when Space measures your TV library, which Peel only lists. On macOS 26 it asks before Peel looks inside the data of another app for what it would leave behind. On macOS 27 it refuses without asking, and Peel says which folders it could not read. |
| Finder Extension (optional) | Add Uninstall with Peel to the menu you get when you Control-click an app in Finder. |
| Open Peel at Login (optional) | Start Peel when you log in. With Show in Menu Bar or Watch the Trash on, it keeps running after you close its window, so Watch the Trash keeps working. |
| Command-Line Tool (optional) | Use `peel` from anywhere in Terminal. Copy Command on Home, like Settings > General, copies the command that puts it on your path, and Terminal asks for your password when you run it. |

### Setting up the helper

1. Install the helper from Home, or with Install Helper in Settings > Helper.
2. Allow it in System Settings > General > Login Items & Extensions. macOS asks you to approve it once.

The helper answers an administrator, or another account once an administrator approves the action. An update of
Peel brings its new helper with it.

- If Home says the helper is not answering, choose Repair there, or Repair Helper in Settings > Helper.
- If it keeps waiting for approval, a question under [Questions](#questions) says what to do.

<details>
<summary><strong>The helper on an account that is not an administrator</strong></summary>

<br>

- Peel asks for an administrator name and password before it installs, repairs, or uninstalls the helper,
  and macOS may ask again when you allow it.
- On macOS 27, while macOS has no record of the helper, such as before it is first installed, only macOS asks,
  when you allow it.
- Once the helper works, such an account uses it too. macOS asks for an administrator name and password once
  for each action that needs it.
- On macOS 27.3, once such an account turns the helper off in Login Items & Extensions, its switch there shows it
  on but no longer turns it on from that account. From that account, run `sfltool resetbtm` in Terminal, without
  `sudo`, enter an administrator name and password when macOS asks, then restart. It resets what macOS
  records for the login and background items of every app, and turns on every background item you turned off.

</details>

<details>
<summary><strong>Going back to an older Peel</strong></summary>

<br>

Once a newer Peel has run its helper on your Mac, the helper of an older one moves nothing and puts nothing back. The
older Peel says on Home to update it. Peel 1.4.1 and earlier say, when you try a move, that the helper cannot keep its
record of what it moves. What Peel does without the helper still works, and once you update Peel, its helper works
again.

To use an older Peel with its helper all the same:

1. Quit Peel, and put the older one in the place of the newer one.
2. From an administrator account, remove the file where the helper notes its build. Run this in Terminal:

   ```bash
   sudo rm /private/var/db/com.tuguidragos.Peel.Helper
   ```

3. Open the older Peel.

The helper of Peel 1.4.1 or earlier then starts a record of its own. What a newer helper moved stays in the Trash, and
you can drag it back out in Finder.

</details>

</details>

<details>
<summary><h2>Languages</h2></summary>

Peel is in English and translated into 17 languages: Romanian, German, French, Spanish, Portuguese (Brazilian),
Italian, Japanese, Chinese (Simplified), Chinese (Traditional), Dutch, Korean, Russian, Polish, Turkish, Swedish,
Czech, and Ukrainian. It uses the first language in the list on your Mac that it speaks, and English for any other.
Each translation uses the words macOS itself uses in that language.

To use Peel in a language other than the one your Mac uses:

1. Open System Settings > General > Language & Region.
2. Click the Add button under Applications.
3. Choose Peel and a language, then click Add.
4. If Peel is open, quit it and open it again.

The `peel` command stays in English, since scripts read it.

</details>

<details>
<summary><h2>Uninstall Peel</h2></summary>

In Settings > General, choose Remove Peel. This is what Peel does then:

- Moves the link to the `peel` command to the Trash, if you made one with the command Settings gives. When only an
  administrator can move that link, the helper moves it. The helper also moves its own record of what it moved.
- Removes its helper and its login item.
- Moves itself, the files that are certainly its own, and its folder in Application Support to the Trash, except
  the Terminal settings zsh and ssh read and anything of these you excluded in Settings, which its question names.
  That folder holds History, your exclusions, App Folders, and the settings Peel saved when you reset an app, among
  others.
- Deletes from your keychain the key it seals History with, named Peel History, and puts it back when Peel or History
  stays.
- Ends its Finder extension, takes its icon out of the Dock, clears its settings, and quits.

When the key stays, because History stayed or the keychain kept it, Remove Peel says so, and you can delete it in
Keychain Access.

### What stays as it is

After Remove Peel, what Peel changed for you stays as it is:

- tweaks
- the Terminal theme and its options
- the shell and ssh settings
- `~/.hushlogin`
- the Git settings
- the build folders you left out of Time Machine
- the background items you disabled

Peel leaves the shell and ssh settings in its folder, in `Terminal`, where the line you added to `~/.zshrc` and the
2 at the end of `~/.ssh/config` read them. Turn these off first if you want them gone, or afterward delete those
lines and that folder.

The helper leaves one small file, `/private/var/db/com.tuguidragos.Peel.Helper`, with the number of its build. While it
is there, the helper of an older Peel moves nothing on this Mac. [Setting up the helper](#setting-up-the-helper) says
how to remove it.

While Only apps that are running is on in Tweaks, Peel holds what you keep in the Dock. Turn it off before you remove
Peel, or that does not come back.

### If you installed Peel with Homebrew

Settings shows this command in place of Remove Peel, with a button that copies it. Run it in Terminal:

```bash
brew uninstall --zap --cask peel
```

With more than one Homebrew on your Mac, the command names the one that installed Peel.

Homebrew then:

- takes Peel off its list of what is installed
- deletes the app rather than moving it to the Trash
- stops the helper, asking for an administrator password, and deletes the record the helper kept of what it moved
- moves the other files of Peel to the Trash, its whole folder in Application Support included

The Terminal settings zsh and ssh read go with that folder, so the line in `~/.zshrc` and the 2 in
`~/.ssh/config` then read nothing. Turn those settings off in Peel first, or delete those lines afterward.

Homebrew leaves the key Peel seals History with, named Peel History, in your keychain. Delete it afterward in Keychain
Access.

<details>
<summary><strong>When Remove Peel cannot do it all</strong></summary>

<br>

- **While Peel itself cannot move,** such as while it is locked in Finder or on your list of exclusions, Remove Peel
  takes no step, and says so before you choose it.
- **While macOS has not said whether the helper is installed,** Remove Peel waits, and says so under its button.
- **When the helper is installed again before Peel has moved,** such as from another account, Peel stays, and asks you
  to choose Remove Peel again.
- **When Peel stays after all,** its login item comes back as it was, and Peel says what is already gone, such as its
  helper or the link to the `peel` command.
- **From a folder this account cannot change,** Remove Peel tells an administrator which account can. Log in as
  the account Peel belongs to and choose Remove Peel there. When that account cannot either, choose Uninstall Helper
  in Settings > Helper, then quit Peel and drag it to the Trash in Finder, which asks for an administrator password.
- **When the helper went before Peel,** Remove Peel lists the folder of the helper that stays, with how to remove
  it in Finder.
- **From the copy macOS runs while Peel is still marked as downloaded, or from its disk image,** move Peel to the
  Applications folder, open it there, and choose Remove Peel.
- **The link to the `peel` command.** When only an administrator can remove the link you made with the command
  Settings gives, and the helper is not installed, Remove Peel leaves the link, and Settings says so beforehand.
  When the helper is installed but does not answer, Remove Peel leaves the link and the record the helper kept of
  what it moved, and names both once it is done. `brew uninstall` removes only the link Homebrew made.

Remove a link that stays yourself:

```bash
sudo rm -f /usr/local/bin/peel
```

</details>

<details>
<summary><strong>On an account that is not an administrator</strong></summary>

<br>

Remove Peel gives the steps that account can take:

1. While the helper is installed, it goes first. Choose Uninstall Helper in Settings > Helper, where an
   administrator enters a name and password.
2. Where that account can move Peel, as in the Applications folder in its own home folder, choose Remove Peel.
3. Where it cannot, as in the Applications folder every account shares, quit Peel and drag it to the Trash in
   Finder, which asks for an administrator too.

Finder moves only the app. The files Peel keeps in that account stay. Its login item stays too, unless you turn
off Open Peel at login first. The folder of the helper in `/private/var/db`, when it has one, stays for an
administrator to remove.

</details>

<details>
<summary><strong>If you dragged Peel to the Trash instead</strong></summary>

<br>

Its helper stays registered, and its login item stays too when Open Peel at login was on. System Settings >
General > Login Items & Extensions still lists Peel among the apps with background activity, and under Open at
Login, though macOS does not open Peel from the Trash.

Put Peel back from the Trash in Finder, open it, and choose Remove Peel. To take only the login item away, select
Peel under Open at Login and click the Remove button.

</details>

</details>

<details>
<summary><h2>Questions</h2></summary>

<details>
<summary><strong>Why does Peel show a smaller size than Finder?</strong></summary>

<br>

Peel shows what moving an item to the Trash would free, and Finder shows the space it takes. The 2 differ when
files share their space. A copy Finder makes on an APFS disk shares its blocks with the original until one of them
changes. A file can also have a second name somewhere else, which keeps the file on the disk. Peel counts only what
would really go.

The disk of a virtual machine, such as the one Docker keeps, is often a sparse file too. Finder shows the size it
can grow to, and Peel what it takes on the disk now.

</details>

<details>
<summary><strong>Why does System Settings still list an app I removed?</strong></summary>

<br>

System Settings > General > Login Items & Extensions shows what macOS records for the login and background items of
each app, and Peel cannot change that record.

1. While the app is in the Trash, macOS still starts its items from there, so empty the Trash.
2. Restart your Mac, then open System Settings again.
3. If the app still shows, `sudo sfltool resetbtm` resets what macOS records for the login and background items of
   every app, as the deployment guide from Apple describes it. It also turns on every background item you turned off,
   for every app. Restart once more after it, then look through the list again.

A job whose file stays in a `LaunchAgents` or `LaunchDaemons` folder is listed in Background Items, which says so
when no app of the maker that signed its program is installed. It is listed in Orphaned Files once its program is
gone.

</details>

<details>
<summary><strong>Why does Peel ask for Full Disk Access?</strong></summary>

<br>

macOS keeps the data of other apps, and the Trash, out of sight of any app without it. Peel works without it, but
cannot see everything an app leaves behind. [PRIVACY.md](PRIVACY.md) lists the only times Peel goes online.

</details>

<details>
<summary><strong>Why does macOS warn me when I give Peel Full Disk Access?</strong></summary>

<br>

Since macOS 27.3, macOS shows that window for some apps that ask for it. macOS writes the lines in it, and they say what
any app could do with the access, such as seeing your hidden photos or browsing as you. They do not say what Peel does.
Peel has no code that reads what is in your photo library or your browsing history.

Peel uses the access to find what an app leaves behind in the folders macOS protects, and to notice an app you move to
the Trash yourself. You can leave it off. Peel then works with what it can read, and says which folders it could not.

macOS offers to choose folders instead. For Peel that is not enough: the Trash is not among the folders you can choose,
and macOS turns down the ones that hold the files of every app, such as Library and Application Support. If you still
want to give Peel the access, click Bypass System Protections, then Turn On Full Disk Access. You can turn it off again
at any time in System Settings > Privacy & Security.

Apple explains both choices in
[If an app asks for Full Disk Access or System & App Protection Override on your Mac](https://support.apple.com/en-us/149699).

</details>

<details>
<summary><strong>Is Peel really free?</strong></summary>

<br>

Yes. Peel is free and open source under the GNU General Public License, with no paid edition, no ads, and no
account. If you want to help, Sponsor Peel in the Peel menu, or in the menu of the panel in the menu bar, opens the
page where you can sponsor Peel on GitHub. Peel works the same either way.

</details>

<details>
<summary><strong>How does Peel update itself?</strong></summary>

<br>

Choose Check for Updates in the Peel menu or in the menu of the Peel panel in the menu bar, or Install Update in
About Peel when it says a new version is out. While Check for app updates is on, Peel also looks once a day, and
the panel says when it found one. It shows what is new and installs the update only when you choose, once it has
checked that the update is signed the way Peel is.

</details>

<details>
<summary><strong>How do I know my copy of Peel is the real one?</strong></summary>

<br>

Run `spctl -a -vv /Applications/Peel.app` in Terminal.

- A copy I released answers `accepted`, with `source=Notarized Developer ID` and
  `origin=Developer ID Application: Dragos-Constantin Tugui (6R6J264YA2)`
- If it answers `invalid API object reference`, there is no app at that path. Put the path of your copy instead.
- If it names anyone else, or is not accepted, it did not come from me. Move it to the Trash and download Peel
  again from [github.com/TuguiDragos/Peel](https://github.com/TuguiDragos/Peel)

</details>

<details>
<summary><strong>The Peel helper keeps waiting for approval. What can I do?</strong></summary>

<br>

Look first whether the switch beside Peel is on, in System Settings > General > Login Items & Extensions. If it is,
restart your Mac. If Settings > Helper in Peel still asks you to allow Peel after that, run this in Terminal, then
restart again, as the [deployment guide from Apple](https://support.apple.com/guide/deployment/depdca572563/web)
describes:

```bash
sudo sfltool resetbtm
```

It resets the login and background item data of every app, not only of Peel, and turns on every background item you
turned off. Look through the list in Login Items & Extensions after it.

It happens because macOS keeps the approval of a background item by its developer and its identifier. A record left
by an earlier copy of Peel can keep the helper waiting, even while Login Items & Extensions in System Settings
shows Peel turned on.

</details>

<details>
<summary><strong>Where can I read more about something in Peel?</strong></summary>

<br>

When something in Peel is not clear, click the ⓘ next to its name. It explains that thing in plain words. Next to a
file, it tells you why Peel thinks the file belongs to the app.

If it is still not clear, [open an issue](https://github.com/TuguiDragos/Peel/issues/new/choose): wording that
leaves you guessing is a bug too.

</details>

</details>
