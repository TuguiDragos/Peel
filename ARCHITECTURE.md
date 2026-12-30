# How Peel is built

> [!NOTE]
> This page is for anyone who wants to read or change the code of Peel. It describes the parts, how a removal
> travels through them, and the few ideas that hold the whole thing together. [AGENTS.md](AGENTS.md) has the rules
> a change has to keep, [CONTRIBUTING.md](CONTRIBUTING.md) says how to propose one, and [SAFETY.md](SAFETY.md) has
> the full list of what Peel protects.

## The parts

Peel is 4 programs built from one Xcode project, and a Swift package that holds almost all of the logic.

| Part | Folder | Runs as | What it does |
|---|---|---|---|
| Peel.app | `Peel/` | You | The SwiftUI app: every page, and a model for each. |
| The helper | `PeelHelper/` | root | A launch daemon for the few things only an administrator can do, listed under [The helper](#the-helper) |
| The Finder extension | `PeelFinder/` | You, sandboxed | Adds Uninstall with Peel to the menu Finder shows when you Control-click an app on the startup disk, or in an Applications folder on another disk with a Trash. It opens Peel with `peel://open?path=` |
| The `peel` tool | `PeelCLI/` | You | The command-line tool, shipped inside `Peel.app/Contents/Helpers` |

```mermaid
flowchart LR
    Finder["Finder extension<br>sandboxed"] -- "peel://open" --> App["Peel.app<br>runs as you"]
    Finder --> Link["PeelLink<br>what a link says"]
    App --> Link
    CLI["peel command<br>runs as you"] --> Commands["PeelCommandLine<br>the peel commands"]
    Commands --> Core["PeelCore<br>scans, matches, moves"]
    App --> Core
    App --> Sparkle["Sparkle<br>updates Peel"]
    App -- "XPC, an administrator or their approval" --> Helper["Helper<br>runs as root"]
    Core --> Privileged["PeelPrivileged<br>what may be touched"]
    Helper --> Privileged
```

Sparkle is the framework the app embeds to update itself. It is the only box that is not Peel code, and [Updates of
Peel](#updates-of-peel) says how it is set up.

The package, `Packages/PeelCore`, has 4 libraries:

- **PeelCore** decides and acts. It finds apps and their leftovers, measures folders, matches files to apps, and moves
  things to the Trash. It has no pages or windows, only 3 pieces of interface that the lists and sheets of the app
  use (`RowCheckbox`, `SheetInFront`, `TextEditing`). It speaks plain English: the app words everything a person
  reads in Peel, and `PeelCommandLine` words what `peel` prints.
- **PeelPrivileged** is the part the helper shares: which paths may be touched, what is protected, how a tool is run,
  and how a path is split into names. The helper links nothing else, so it stays small.
- **PeelCommandLine** holds the `peel` commands. `PeelCLI` is only their entry point.
- **PeelLink** says what a `peel://open?path=` link means, for the Finder extension that sends it and the app that
  reads it. The extension links nothing else.

Keeping the logic in the package is what makes it testable: `swift test --package-path Packages/PeelCore` runs its
whole suite without building the app.

## Where to start reading

- `Peel/PeelApp.swift`: the entry point of the app, its windows, and the menu bar panel.
- `Peel/Navigation/`: the sidebar and the tools it lists (`ToolSidebar`, `Tool`), the menu commands (`PeelCommands`),
  and the App Shortcuts (`PeelShortcuts`).
- `Peel/Views/ContentView.swift`: the main window, its sidebar, and how a page is chosen. `ToolList.swift` and
  `ToolPage.swift`, beside it, hold the list of each tool and the page of what is chosen there, which is built once the
  chosen row has lit up, and for none of the rows a held arrow key passes (`PageOfChoice`).
- `Packages/PeelCore/Sources/PeelCore/Removal/Uninstallation.swift`: what an uninstall offers, and what it selects for
  the person.
- `Packages/PeelCore/Sources/PeelCore/Leftovers/LeftoverScanner.swift` and `LeftoverMatcher.swift`: where leftovers
  are looked for, and how each one is judged.
- `Packages/PeelCore/Sources/PeelCore/Removal/TrashService.swift` and `RemovalGuard.swift`: how an item moves to the
  Trash, and what is refused.
- `Packages/PeelCore/Sources/PeelPrivileged/ProtectedData.swift` and `PrivilegedPathPolicy.swift`: what nothing may
  remove, and what the helper may touch.
- `Packages/PeelCore/Sources/PeelPrivileged/HelperOperations.swift`: the helper operations. `HelperListener.swift`,
  beside it, takes the connections of Peel, and `HelperService.swift` serves the requests that come on them.
- `Packages/PeelCore/Sources/PeelCommandLine/PeelCommand.swift`, which registers the `peel` commands kept in
  `Commands/`, and `Support/Cleanup.swift`, the one path every command that removes what a scan found goes through.

<details>
<summary><h2>How a removal travels</h2></summary>

Take the most common case, uninstalling an app. Every other page that moves something to the Trash follows the same
path with its own scanner. 2 actions are different. Remove Downloads on iCloud Drive only asks iCloud to drop the
copy this Mac keeps of a file. The uninstall and the cleanups on the Homebrew page are the work of Homebrew itself.

### 1. Scan

`Uninstallation.prepare` asks `LeftoverScanner` to look through every place an app keeps files (`SearchLocation`):
Application Support, Caches, Containers, Preferences, launch agents, plug-in folders, the top of the home folder, and
more. It then adds 4 things:

- **The paths the Homebrew cask of the app names** in its `uninstall` and `zap` stanzas, whether or not Homebrew
  installed the app (`CaskEvidence`). A cask found by the name of the bundle counts unless every identifier it goes by
  belongs to another maker. Those identifiers are what the cask quits or, when it quits nothing, what its paths are
  named for. A cask can quit by a wildcard, such as `com.example.app*`, which Peel reads as Homebrew does
  (`HomebrewPackage.quits`). A wildcard also takes in older versions, sold as apps of their own, so for a cask that
  names the apps it installs, it counts only for an app of that name. When a product has several lines, such as
  `firefox@esr`, the cask that counts is the one whose line the version of the copy is on.
- **The installer receipt that proves the app:** its 2 files in `/private/var/db/receipts`, or in `Library/Receipts`
  in the home folder, for a package installed for one account. What the package installed stays with the Package
  Receipts page, which lists it only while the receipt is there. So a receipt whose package left more outside the app
  is held back. A receipt can name a cache or a temporary folder its files only passed through, so every reader asks
  one function where they are (`PackageReceipts.listing(of:)`).
- **The folder of the cask in the Homebrew Caskroom,** when Homebrew installed the app
  (`HomebrewPackage.caskroomFolder`), and, for an app already in the Trash, once the place Homebrew put it in is
  empty (`CaskEvidence.cask(ofAppInTheTrash:in:remembered:)`). An app in a folder a cask installs whole, as KiCad
  comes, is an app of that cask, and the folder in the Caskroom is held back while the installed one holds anything
  else (`HoldBack.homebrewLeftMore`), since Homebrew removes the rest only while it is there.
- **What an area the app manages keeps in the home folder,** such as the Xcode simulators, unless a folder the scan
  already lists holds it.

One of the places the scanner looks through is searched for a single name: the `X` folder of the account, beside `C`
and `T`, where a browser built on Chromium keeps a copy of itself while it runs. That folder is never listed. Only
`<identifier>.code_sign_clone` is looked up there, by its name (`SearchLocation.clones(of:)`), and it counts only as a
real folder. Only that very identifier claims it (`SearchLocation.Kind.codeSignClones`), and it stays unselected while
a program runs from inside the app (`HoldBack.keptWhileTheAppRuns`).

The scan of a page runs through its `ScanRun`, so a newer scan or the Stop button ends an older one. It counts what it
reads, so the page can show progress. The wait for its answer is a `LongWait`: nothing is said for half a second, and
then the skeleton of the page, the Stop button, the words beside the list, and the bar at its foot follow it in one
update.

### 2. Match

For each file, `LeftoverMatcher` weighs the evidence that it belongs to the app: its bundle identifier, the
identifiers of what the app embeds, its application groups, its signing team, and its name.

- **A plug-in, and a container named by a UUID,** are also weighed by the identifier they declare. The name of a
  plug-in says what it does and a UUID says nothing, so the identifier decides whose they are.
- **A launch job is weighed by the program it runs,** since anyone can name its file. A job that runs a program inside
  the app belongs to the app, and a job that runs a program inside another installed app belongs to that app.
- **What an app only carries,** a helper or the label of a job under the identifier of another maker, is only a possible
  match, and so is every name that continues it. A team or `group.` in front says nothing of the maker, since the agent
  of a sandboxed app is named with the group of the app. Between 2 apps that claim a file by an identifier, the one
  whose own identifier names all that the other claims through keeps it. When neither does, they share it.
- **A job whose file names the app** in `AssociatedBundleIdentifiers`, as `launchd.plist(5)` asks of a plist an app
  installs, belongs to the app too when its program sits outside any app and the team of the app signed it. So does a
  job whose file names no app and has a label the app carries. The program in `PrivilegedHelperTools` goes with the job
  (`LeftoverScanner.jobsNaming`).
- **What macOS keeps for its own services** under a plain name directly in a Library folder, such as
  `Application Support/Knowledge`, belongs to no app and to no maker, whatever app is called by that name
  (`SystemFolders`).
- **The folder of a developer tool with no app,** such as the cache of `brew`, is held back when only the name of the
  app matches it (`LeftoverScan.holdingBack(foldersOfToolsWithNoAppIn:)`). No list of apps says that such a tool is on
  the Mac, so the table of the Developer page does (`FoldersLeftToDeveloper`), here and in Orphaned Files.

The answer is a `LeftoverMatch`:

- a confidence: `certain`, `likely`, or `possible`
- the reason
- the other installed apps that claim the file too. These include the apps of the same maker that macOS knows outside
  the Applications folders, and the apps Peel saw installed before, whose identifiers stay theirs once they are gone.
  For a file only the name of the app claims, they also include an app of another maker whose name holds that name as
  whole words.
- the other copies of the app that use the file: any copy macOS knows, wherever it is, named by its place
- when Peel holds the file back, why (`HoldBack`)

A file tied to the app only by the identifier or the team of its maker, and named for another app of that maker that
macOS knows anywhere, such as a build, is not listed. Peel also knows the apps in the folders macOS loads plug-ins
from, such as an input method, by reading their bundles, so a file named for one of them is not listed whether macOS
has registered it or not. A file named under the identifier of the app after such an app is shared with it and left
unselected.

### 3. Measure

`FileSize` walks each folder on a thread of its own, with a time budget.

- **A size is what moving the item would free.** A file that shares its blocks with an APFS clone elsewhere counts only
  what it holds alone, and a file with another name outside the folder counts nothing. When all of its clones, or all
  of its names, are inside, it counts once: macOS says how many there are (`SharedBlocks`). What an app holds together
  with the copy of itself it keeps while it runs counts once, with the app: in the list of apps (`AppSize`), on its row,
  and in the total of an uninstall (`Uninstallation.sizes(moving:)`). macOS does not count a clone changed since it was
  made, though such a clone keeps every block it did not change. With one elsewhere, the size says more than goes free.
- **A size that is not known is never 0.** A folder has an unknown size when it does not answer in time, or when
  macOS will not open it or even one folder inside it. Every list shows it that way.
- **A walk that runs out of time goes on,** and its answer waits for the next question. Applications and Space ask
  once more 30 seconds later.

### 4. Plan

The page shows every match with its reason.

- Only `certain` and `likely` matches that nothing else claims are selected for the person
  (`Uninstallation.suggestedSelection`), and nothing is selected for an app that would stay. A person who chose it in
  Settings > Applications starts with everything a checkbox can select (`Uninstallation.selectable`) instead.
- The person can change the selection freely. What they choose stays through the later scans of the page, and when the
  helper becomes able or unable to act. `KeptSelection` keeps the checkbox of every row they could already choose.
  Only a row they could not choose takes what Peel suggests. Every page that selects for the person and scans again on
  its own keeps its selection by that rule. A page that selects nothing for them keeps what they chose, but for a row
  it recommended before the scan and no longer does (`SelectableRows.keeping`).
- Among several apps, an app whose bundle the person deselects stays, and its files leave the selection with it
  (`UninstallSelection`). One they select afterward stays selected.
- The page is made again when the batch changes, when the app updates, and when the person comes back from another
  page. While the checkbox or the row of an app is chosen in the list, each new page starts from what the person changed
  of the suggestion for it (`ChosenByHand`). A row left as suggested follows the suggestion of the new page.
- An app that needs the helper has to stay while the helper does not answer, so nothing of it stays selected. Once the
  helper is back, the suggestion for it comes back with what the person had changed, unless they changed something on
  the page meanwhile. The next page made for the app starts from both, the later choice of a file counting.

### 5. Move

- **One way leads from the press to the move,** for the page of an app and the page of several apps alike
  (`UninstallPlan.requestRemoval`). The questions the person left on in Settings > Applications (`UninstallQuestions`)
  decide whether Peel asks before an open app quits, and whether it asks, only warns, or moves at once
  (`RemovalQuestion.goOn`). What makes it warn is `Uninstallation.warns(moving:)`. A press moves nothing once its page
  is gone, so a request from outside Peel for another page waits until the person has answered, or the move has begun
  (`Navigator.holdRequests`).
- **The question freezes what it asks about,** and the move takes exactly that (`RemovalQuestion`). `RemovalQuestion`
  also runs one removal at a time, and holds the scans of the page until the removal is over. While Homebrew upgrades
  an app of the page (`HomebrewLibrary.appsBeingUpgraded`), the question closes and no removal starts.
- **The app has to quit first** (`RunningCopies.toQuit`). Its extensions do not have to quit, since they run on for
  their host. The programs launchd runs in the background as jobs of the app, and what those started from inside it, do
  not have to quit either (`LaunchdCleanup.running`), and neither does an input method, which the move asks to quit. An
  app that its own launch agent opened at login does. When launchd would start it again, the question would only come
  back, so the move asks the app to quit and then stops its job (`LaunchdCleanup.stop`). Peel offers Force Quit when the
  app does not quit (`QuitBeforeRemoving`). When the app had to quit, its page scans again before asking, since what the
  app wrote until then was not there when the page scanned.
- **The app moves first,** and its files follow only once it has moved, so an app that stays keeps everything of its
  own. That is `trash(apps:thenFiles:usingHelperFor:lettingTheirProgramsRun:emptiedFoldersNamed:)` of `TrashService`,
  which the page of an app, the page of several apps, Remove Peel, and `peel uninstall` share. Nobody can quit an app
  extension that still runs from an app in the Trash. So Peel ends those that run for the person before the files of
  the app move (`ExtensionsLeftRunning`). A folder named for the app or its maker that the move leaves empty goes with
  them, unless macOS keeps it under that name for its own services (`MakersFolders`).
- **The thing judged is the thing moved.** `TrashService` asks `RemovalGuard` about each item first. It holds the
  folder around the item open, asks again about what the kernel calls that folder, and moves the item through it.
- **What goes through the helper, and what goes last.** Items only an administrator can move go through the helper.
  The links that the tools of an app and their shell completions left in `/usr/local`, or in the MacPorts folder
  `/opt/local`, go last, once the app they lead into has moved. A browser manifest in `/Library` goes through the
  helper too. The helper takes it only once the program it names is gone.
- **What Peel itself runs from never moves,** and nothing holding it moves either, such as the folder a copy built
  from source runs from. Only Remove Peel moves Peel (`TrashFailure.Reason.peelRunsFromIt`).

#### While a program holds an item

An item stays where it is while a program holds it (`OpenFiles`). That means a file that one of the programs of the
person holds open, the program that any process runs from the item, or a script in the item that a program such as
Node.js was given to run.

- **Without waiting for good.** The kernel asks the disk of an open file about it (`vn_stat`), so a question about one
  on a network disk whose server is gone never comes back. The questions go out one by one on a thread that can be left
  behind (`ProcessQuestion`): while one waits, another thread goes on with the next. One is given up only once a disk
  is found silent, and is not asked again while it still waits. The same holds for the program a process runs and for
  the files it maps.
- **The background programs of the app.** When only they hold the app, the move stops their launch jobs, moves the
  app, and starts each job again unless its file went to the Trash too. A job that does not start again is in
  `TrashResult.jobsNotStarted`, which the alert and `peel uninstall` tell. A program one of the jobs started counts as
  its own: launchd keeps both in one coalition, which `launchctl print` names for a job and for a process. launchd ends
  only what shares the process group of the job, so `LaunchdCleanup.stop` ends the rest.
- **An input method** (`OpenFiles.isAnInputMethod`) runs on after the person removes it from the input sources, and no
  menu quits it. So every move of one that only its own programs hold asks those to quit (`OpenApps`), stops its jobs,
  and tries once more, whatever page or command asked (`TrashService.moveInputMethodsAgain`). `inUseAsAnInputSource` is
  what is left to say when macOS started it again meanwhile.
- **An app that holds an item is named alone.** Its helper apps and its plain programs, such as a crash handler, end
  with it (`OpenFiles.Holder.goesWith`).
- **Inside an app,** which is code and loses nothing when it moves, a file open only for reading holds nothing.
- **An app that uninstalls itself once it has moved** (`UninstallsItself`). The program running from such an app holds
  nothing either. Those programs are the Mullvad VPN and IDrive daemons, known by the place of the app. They are also
  the Citrix Workspace agent, the TeamViewer daemon, the cleanup daemon BlueStacks installs, and the NoMachine
  uninstall daemon, each known by the `WatchPaths` in its job file. Each of the 6 counts only while launchd has its
  job. The files of such an uninstaller are held back (`leftToItsUninstaller`) rather than moved first.
- **A job that watches the app.** Any other job launchd has loaded whose `WatchPaths` names the app, and whose program
  sits outside it, makes the app `watchedByAJob`. That job file and what holds its program are held back
  (`neededWhenTheAppLeaves`), and the programs of the app stop as the programs of any app do.
- **A folder only named `.app`,** such as the web data an app keeps under its identifier, is no app bundle
  (`AppBundleLayout.isAnApp`), so a file open for reading there holds it.
- **A program another account runs,** root included, cannot be quit by the person or by Peel (`kill(2)` answers
  `EPERM`). So it is never in the question to quit apps (`RunningCopies.Process.mayBeQuit`), and what it runs from
  stays with one of 3 reasons, all from the one rule `OpenFiles.refusal(heldBy:)`:
  - `openForAnotherUser`, when the program belongs to another user of this Mac (an account from 501, read with
    `sysctl`), who can quit it in their own account
  - `heldByAnotherAccount`, for system services
  - `inUseByMacOS`, for an item only the programs of macOS hold, since nobody quits those

#### Apps Peel leaves to someone else

- **An app carrying a system extension macOS installed is left to Finder** (`RemovedElsewhere.byFinder`). The move
  Finder makes asks macOS to remove the extension, and the move Peel makes would not. So Peel moves nothing of the
  app: on its page, among several apps, on the Package Receipts and Homebrew pages, and in `peel uninstall` alike.
  - `AppExtensions.installed(carriedBy:asking:)` finds those extensions. It also says whether System Settings deletes
    every one of them (`AppExtension.systemSettingsDeletesIt`): a network extension on macOS 27, by the category
    `systemextensionsctl` lists it under.
  - An extension macOS runs for an app bundled inside the app, known by the app its record names
    (`AppExtension.installedFor`, `CarriedSystemExtensions.inAnAppInside`), stays installed whoever moves the app. So
    the app waits until that extension is turned off in System Settings
    (`RemovedElsewhere.onceItsSystemExtensionsAreOff`). When macOS does not say which app an extension is for, the
    bundles of the apps inside do.
  - The page says why when the maker says the extension keeps the app from being moved
    (`CarriedSystemExtensions.keepsTheAppInPlace`, Privileges from SAP).
- **An agent an organization manages its Macs with is left to its IT administrator**
  (`RemovedElsewhere.byYourOrganization`, `ManagedAgent`). It is known by its checked team and its identifiers. Its
  page says so, with the instructions of the maker where the maker gives them on one page for every Mac.
  `peel uninstall` refuses it, and its jobs offer no control (`BackgroundItemOwnership.managedAgent`). An agent a
  person can also install (`ManagedAgent.dependsOnDeviceManagement`, Elastic Agent) is left to the command of its maker
  on a Mac no organization enrolled. On any other Mac, Peel says that whoever installed it removes it.
- **An app its maker asks people to uninstall** for its security flaws, Intel Power Gadget, says so on its page
  (`DiscontinuedApp`).
- **An app its maker removes with an uninstaller of its own is left to that uninstaller**
  (`RemovedElsewhere.byItsMaker`, `MakersUninstaller`). That is a security or management agent, a VPN, or another such
  app. An uninstaller app its maker documents, such as Chrome Remote Desktop Host Uninstaller, is handled the same
  way.
  - Each is known by its checked signing team and by the identifier its maker documents or signs.
  - An app that stays after its step, such as SoundSource, is left to the step only while a part that step removes is
    on the Mac (`Documented.onlyWhile`), and while no other app needs that part, as Loopback needs the audio driver of
    SoundSource.
  - Its page names the step of the maker, opens the app whose own command removes it, or points to the uninstaller on
    the disk image of the app, and links the instructions. Nothing of it is selected or moved, and `peel uninstall`
    refuses it.
- **A part of such an agent or app follows its rule on the Package Receipts page,** whichever package put it there
  (`RemovedElsewhere.of(part:signedBy:installed:)`). A package is known by its identifier and the file of a job by its
  label, each only with the team that signed an app or a program of the package, or the program the job starts.
- **A plug-in that is such a part** names the step on its page and still moves when the person asks
  (`Plugin.makersUninstaller`). It is known by the identifier it declares and by the team that signed it, which is read
  only for an identifier the table of the makers holds (`MakersUninstaller.teams(naming:)`).
- **One question says who removes an app** (`RemovedElsewhere.of(_:asking:)`). It reads the disk and the signature of
  an uninstaller, so it is asked away from the window and its answer is kept.
  - The scan of a page keeps it in `Uninstallation.removedElsewhere`. When Peel comes forward and the answer is
    another, as after the step of a maker, the page scans again (`RemovalPlan.whoRemovesTheAppChanged()`).
  - `AppLibrary.whoRemoves` keeps it for each listed app. The pages of Homebrew, Background Items, and Extensions read
    it there, and an app not asked about yet has no answer.

#### The step of a maker, once the app is gone

- **The step is found again for what the app left** (`MakersUninstaller.ofWhatIsLeft`). Peel finds it from the team
  and identifier it remembers for the app. It also finds it from a part the maker ships outside the app, signed by
  that team, such as the label of a job or the identifier of a package.
- **When it is not found.** The step is never found while an app of the same product is installed, since that
  uninstaller would take that app too. It is never found for a part the step leaves on purpose (`Product.leaving`)
  either, such as the package of the Anka agent, which Package Receipts weighs like any other.
- **A product with no app** is named only by such parts (`MakersUninstaller.productHasNoApp`). Its receipt leaves
  every item to that step. So does the receipt of Homebrew itself, known by its prefix, since no team signs its files
  (`MakersUninstaller.ofHomebrew`).
- **An app whose own command removes it.** For what such an app left, Peel names the other way its maker documents
  (`Documented.inTheAppOtherwise`), such as `tmectl uninstall` for TimeMachineEditor, while that way is on the Mac.
- **A product Homebrew may have installed.** For such a product, which a Caskroom on the Mac holds
  (`Homebrew.brew(holding:)`), Peel names `brew uninstall --cask` in place of the step
  (`Documented.homebrewOtherwise`), since Homebrew itself runs the script of the product. The `brew` it names is always
  one Peel would run itself (`HomebrewChoice.refusal`). An example is Git Credential Manager, on the page of its
  receipt. Where the Homebrew steps leave something, Peel names the step first and the Homebrew command after it
  (`Documented.thenHomebrew`, `thenTakingOffHomebrew`), as for the macFUSE helper. That command has `--force` where
  the step removes a script the cask runs, as for Karabiner-Elements, since Homebrew stops without it.
- **A script run with `sudo`.** Where the cask runs the script of the maker with `sudo`, the Homebrew command is named
  only while root alone can change that script, as the script itself is.
- **A setting to choose again.** The step also carries the macOS setting its maker asked people to change for the app,
  so they can choose it again once the app is gone (`ChangedSetting`: Time Machine backing up manually, for
  TimeMachineEditor). That setting is said wherever the step is.
- **What the step deletes for good.** The step carries what removing the product deletes for good, with whatever the
  person keeps there, as its maker warns and as far as it is on the Mac (`deletesForGood`: everything in `/nix`, for
  Flox). That is said before the step. On the Homebrew page of its cask, it is said beside the Homebrew command
  (`MakersUninstaller.deletesForGood(ofCask:)`). When Homebrew keeps what the step deletes
  (`Documented.homebrewKeepsWhatItDeletes`), as it keeps the Enclave settings and private keys, no page says it beside
  the Homebrew command.

#### The privacy permissions

The privacy permissions of the app are reset just before the move, unless that was deselected in the question
(`PrivacyReset`, `RemovalRequest.resetsPrivacy`). They are reset only once the checks the move makes first (the
guard, History, and the programs holding the app) say the app will go. macOS keeps one set of permissions for all the
copies of an app. So an app is reset only when its other copies go with it, no copy is reset while one stays, and
copies that go together are reset once. When Launch Services knows no copy of the app, Peel registers the app there
first, since `tccutil` finds an app only through Launch Services.

### 6. Finish

These steps happen only for what really moved:

- The launch jobs whose files went are stopped.
- macOS is told to forget the preference domains whose files went.
- The Dock icon of an uninstalled app comes out (`DockTiles`), unless Remove from the Dock was deselected in the
  question before the move, or `peel uninstall` was given `--keep-in-dock`. `DockTiles` takes the tile that names the
  place of the app, or the tile that names its identifier with a bookmark that finds the app where it went. So an app
  the person moved, or had already put in the Trash, loses its icon too. The Dock can save the icons it holds as it
  quits, over what Peel wrote, so `DockTiles` waits until it has ended, reads the lists again, and makes its change once
  more where it has to.
- On macOS 27, the page of an app and the page of several apps also say when macOS still starts the login items of the
  app at login. It starts them from the Trash now, until the Trash is emptied (`TrashResult.startsFromTheTrash`).
- Both pages, and `peel uninstall`, also name the lines of the shell startup files that still point to what moved,
  such as a `PATH` entry into the app. That is `ShellReferences`, which reads the files zsh, bash, tcsh, and fish
  start with and never changes them.

### 7. Record

- **Every removal goes into History** (`removals.json`, through `RemovalLog`), with where each item came from and
  where it went, so it can be put back. A removal is one entry, even when it moved what was selected on several pages.
  - History keeps the most recent 20,000 items, fewer when their paths are very long, since it never writes more than
    it reads back (`Batches.fitting`).
  - It counts the removals it leaves out with the totals below. So its page says once how many it no longer lists, and
    `peel history` says so where its list ends.
  - A removal of more than History can keep and read back (`RemovalLog.mostAtOnce`) is refused before anything moves,
    by the bar on the storage pages and by `Cleanup`
- **Each record and journal line the app writes carries a seal** (`HistorySeal`), since any program of the account can
  write the History files. The seal is an HMAC with a key the app keeps in the keychain and reads once, at launch,
  beside the rest.
  - The key is asked of the login keychain alone, since any program can put a keychain of its own before it, and with the
    questions of macOS off, since macOS asks only about an item another program made (`KeychainKey`).
  - Only what writes History or judges a seal waits for that read (`HistorySeal.answered`).
  - Put Back moves nothing for a record whose seal does not match. For a record without a seal, it puts an item back
    into a place macOS guards (`GuardedPlace`) only once the person says so, and so for any record when only a link on
    its path leads there. The place is the one the path leads to on the disk, asked again of the folder held for the
    move (`UncheckedItems`).
  - `peel` never reads the key.
  - A seal begins with a mark of the key that made it. So a seal an earlier key made reads as no seal, never as one
    something else wrote.
- **The totals.** As it records, History adds what moved to the totals Home and the menu bar panel show
  (`totals.json`, through `RemovalTotals`), so the app and `peel` count alike.
- **Each item is also written down before it moves,** and again once it moved (`removals.journal`, through
  `RemovalJournal`). A request to the helper is written down before it goes.
  - An item that cannot be written down first does not move, and nothing after it in that removal moves either.
  - The line before a move reaches the drive ahead of the move (`DriveFlush.ahead`: a barrier on the drive the journal
    is on, a full flush for an item on another drive). So a power cut never leaves a move without its line.
  - A move that then did not happen takes its line back while the item is still in its place
    (`RemovalJournal.takeBack`), unless the helper never answered and may move the item yet.
  - A line written before a move, with none after it, is settled by what is on the disk when the line is taken in. An
    item still in its place never moved. An item in its Trash, under a name a move gives and with the identity the
    line keeps, is the one that moved.
  - So what a removal moved before it was cut short reaches History the next time History is read. When History could
    not write a record, the line keeps that record (`RemovalJournal.keep`), so the removal comes back as it was.
    Otherwise it comes back under the name its page gave it: each line carries its batch and its part
    (`RecordedRemoval`), so what a part left there joins that removal under the name of the part. Only a removal from
    `peel`, or a line without a part, comes back as an interrupted removal.
  - Quitting the app waits for a removal until History has it (`QuitGuard`), as `peel` carries on through Control-C
    (`Uninterrupted`). Both end the reading of the copies before Duplicates moves any (`DuplicateRemoval.readAgain`),
    since nothing has moved by then.
- **While History cannot be read, nothing moves** (`RemovalLog.canBeRead`, asked by `TrashService` before a removal).
  Peel looks at it again each time it comes forward, and Start Over, on the History page, sets the unreadable file
  aside. While History cannot be written, nothing moves either, and Peel says which problem it is
  (`RemovalLog.writeProblem`). Its folder may be closed. Its disk may have no room for the copy a safe write makes, or
  may not say how much room is free. The journal beside it may be unusable.
- **What Peel refused to move is recorded too** (`refusals.json`). History lists it under Not Moved, one removal to an
  entry, the latest 5,000 items at most. It leaves the oldest out whole and counts them in `totals.json`, so its page
  and `peel history --refused` say how many.
- **What Homebrew deletes when the app runs it is written down too** (`homebrew-deletions.json`, through
  `HomebrewDeletionLog`). That is an uninstall, Clean Up, and clearing older or every download, the commands
  `HomebrewLibrary.Command.deletion` names. It is written once the command ends, with what Homebrew said and, for an
  uninstall, the package. It keeps at most the latest 1,000, fewer when what Homebrew said is long, since the file
  stays within what a read takes. History lists it under Deleted by Homebrew, as `peel history --homebrew` does.
  Nothing reads it to decide anything, and nothing in it can be put back.
- **What only an administrator can move,** from a place the helper does not serve, stays where it is. Once the app has
  moved, an uninstall records it (`left-for-an-administrator.json`, through `LeftForAnAdministrator`). So Orphaned
  Files lists it under Needs an Administrator, judged again as its scan judges what it finds.

### 8. Put back

Put Back in History reads its record as a request, not as a fact. An item returns:

- only from a real Trash
- only to a place the guard allows
- only when it is the item that went (`TrashedItem.identity`: its inode and birth time, read in the Trash as it
  landed, and asked again of the item Put Back holds open)
- through the helper, only if the helper ledger says the helper moved that very item from that very place

What goes back through the helper:

- What the person cannot move: an item whose folder they cannot write to, or a folder that is not theirs, such as an app
  from the App Store, which root owns.
- What macOS refuses to give to Peel, when the helper moved it. Without Full Disk Access, macOS lets a program take out
  of the Trash only what that program moved there. So the helper is asked before Peel says what is missing, unless it
  would first ask for the password of an administrator.

Folders that are gone on the way come back like this:

- A folder gone on the way that History holds in the Trash, and that went there empty, comes back itself first
  (`withTheFoldersTheyLeft`).
- When Peel puts an item back itself, the other folders gone on the way are made again, as closed as the folder around
  them. They are made through descriptors, never through a link, once the guard has allowed the place, and are taken
  away again if the item then stays in the Trash.
- The helper puts an item back only into a folder that is still there, so Put Back says first when that folder is
  gone.

An app that comes back gets its Dock icon back where it was. A launch job the move stopped starts again as the file
back in place declares it, a daemon only while macOS says the helper runs and the helper answers that Put Back, and
Peel says which job stays stopped. The apps put back are made known to Launch Services again only once every item is
back.

</details>

<details>
<summary><h2>What keeps data safe</h2></summary>

A few ideas do most of the work. Each is enforced in one place and tested there. [SAFETY.md](SAFETY.md) has the rules
in full. This part says which code holds each.

### Nothing in Peel deletes anything that belongs to the person

What Peel deletes outright holds nothing of theirs:

- the empty placeholder `TrashMover` makes to hold a name on a disk that cannot rename without replacing (exFAT), when
  the move it was made for fails
- the folder `PreferenceBackup` makes for the saved settings of a reset, when saving fails while the folder is still
  empty
- the folders Put Back makes on the way back (`DirectoryHandle.child(_:makingIfMissing:)`), when the item then stays
  in the Trash and each is still the empty folder it made
- the folder Remove Peel gathers its own files in (`SelfRemoval`), once they are back out of it because its move was
  refused
- the empty file cfprefsd writes back where a moved settings file was, when `PreferenceCleanup` forgets a domain
  cfprefsd still holds. That file would keep History from putting the real one back.
- the key that seals History. Remove Peel deletes it from the keychain before Peel moves, since the keychain refuses
  the app once it has moved, and adds it again when Peel or History stays (`HistorySeal.setTheKeyAside`,
  `HistorySeal.putTheKeyBack`). It finds the key by its service and account, never by its name.

The list of refusals, with any copy of it set aside because it could not be read, goes to the Trash when
`peel history --refused --clear` asks.

### What History cannot undo

5 actions cannot be undone by History, and each is asked about where it is confirmed. Only the reset that goes with an
uninstall can happen without its question, once the person turned that question off (`UninstallQuestions`):

- the uninstall Homebrew does itself
- the cleanups Homebrew does itself
- the upgrade of a cask, which deletes the app version it replaces (`HomebrewUpgradeWarning`)
- resetting the privacy permissions of an app, an option in the uninstall question (`UninstallQuestion`) that stays
  selected until the person deselects it
- Force Quit, for an app that is still open 10 seconds after Peel asked it to quit (`QuitBeforeRemoving`)

3 related rules:

- **Apps that uninstall themselves.** Moving one of the 6 apps that uninstall themselves, named in step 5 of [How a
  removal travels](#how-a-removal-travels), starts the uninstaller of that app, which deletes what History cannot
  bring back. Moving an app a loaded launch job watches starts the program of that job, which may delete too. Peel
  says so before it moves them (`UninstallsItself`).
- **Forgetting a preference domain** happens only once its file is in the Trash, so putting the file back undoes it.
  When saved settings are put back, it happens once the settings in use are saved as a copy of their own
  (`PreferenceBackup`).
- **The Homebrew cleanup.** Every `brew` call runs without the automatic Homebrew cleanup
  (`HOMEBREW_NO_INSTALL_CLEANUP`), so an upgrade never cleans up on its own. When a `brew.env` file of the person
  turns that back on (`Homebrew.overrides()`, from `brew config`), the Homebrew page says so and leaves upgrades to
  Terminal.

### One guard judges every item

`RemovalGuard` answers for the app and the `peel` tool alike. Its list of what nothing can bring back lives in
`ProtectedData`, in PeelPrivileged, so the helper applies the same list without asking the app.

- **The item, not the spelling of its path.** Each rule is asked of the path as written, as found on disk, and as the
  kernel names the item. The places the guard protects by path (in the home, the keychains, and the folders that stay
  themselves) are known by device and inode as well, wherever a link leads them.
- **Without opening.** The guard finds those places without opening them, since opening a folder inside the container
  of another app makes macOS ask for the data of that app.
- **Without waiting for good.** A place behind a link, or where another disk is mounted, is asked about with a time
  limit (`ProtectedPlaces`), all of them at once, since it can be on a network disk whose server is gone. One that does
  not answer is kept by name: the one written, and the one its link leads to. Nothing moves from that disk then, or
  from any disk when the table of what is mounted cannot be read.
- **The disk itself is asked.** macOS answers from memory for a network disk whose server is gone, and only what it does
  not remember waits for good. So before Peel reads anything of such a disk, it asks about a name nobody has, on a
  thread of its own with a time limit (`SlowRead`). The guard asks the disk of an item before it reads anything of the
  item, and a removal asks it again right before the item moves.
- **Name by name.** A path is read name by name (`PathComponents`), never as text, since a slash and a combining mark
  after it are one Swift `Character`
- **What syncs to other devices** is refused too (`SyncedFolders`), since the Trash would take it from those devices.
  That is what iCloud or a File Provider keeps. It is also what sits in a folder that Syncthing, Resilio Sync,
  Synology Drive Client, MEGA, Nextcloud, or Dropbox outside File Provider keeps in step, while that app is on this
  Mac (`SyncApp.isOnThisMac`).
- **Nextcloud.** Its journal has no fixed name. So each folder on the way is read whole for it, name by name and
  keeping none. That happens once per scan and, when a move is under way, as part of the whole look that move makes
  (`ProtectedData.WholeLook`).
- **1 or 2 levels inside.** The guard looks 1 or 2 levels inside a folder for a library, a wallet, or work kept only
  in a cache. It refuses a folder holding a folder macOS will not let Peel list, unless only the helper can move it,
  since the helper looks inside as root (`ProtectedData.Finding`).

### Other rules

- **The exclusions of the person reach every scanner.** An excluded item never appears. The one exception is the jobs
  of an excluded app: Background Items lists them, marked, and acts on none of them, since that page says what runs. A
  folder with something excluded inside is never moved. A folder Peel cannot look into for an excluded app is never
  moved either, since the helper knows nothing of the exclusions. The saved list is known from its names alone. Where
  the links on the way to each path lead is asked apart, one thread a path and with the budget of a measurement
  (`FollowedPath`), so a network disk that went silent holds up neither the launch nor a move. What it answers later
  joins the list then (`withLateAnswers`), and the guard asks for it before each item. What a page draws goes by names,
  and by what the last reading of an app found (`excludesByName`), so it never waits for a disk.
- **The window asks no disk but the ones of macOS and of the home** (`OwnDisks`), and those only for the icon of a file
  that no scan drew ahead. Any other can be a network disk whose server is gone. What a row shows of a file there is
  read on a thread of that disk, with a time limit, and the icon of its kind stands until it comes. That icon is held
  as pixels (`IconPixels`), since macOS reads one again for each size it draws. A `brew` chosen on such a disk counts as
  one that runs (`Homebrew.brewAtOnce`) until its disk answers, or does not in time (`Homebrew.brewToRun`).
- **What cannot be read is unknown, never empty or 0:** a size that could not be measured, a list a tool did not
  give, an answer that did not come, and whether an item is still in the Trash when macOS will not let Peel look
  (`TrashedItem.standing`). Each is kept as not known, shown as such, never selected for the person, and never
  forgotten from History.
- **When Peel takes a checkmark away, the row says why.**

</details>

<details>
<summary><h2>The helper</h2></summary>

The helper (`com.tuguidragos.Peel.Helper`) is registered with `SMAppService` when the person asks for it, and macOS
asks the person to approve it once. It talks to the app over XPC.

### Who installs it

- **An administrator** installs, repairs, or uninstalls the helper. Another account does so only once an administrator
  approves the change in a macOS window, asked at that moment (`PrivilegedHelper.changeAsAnAdministrator`), since
  macOS lets any account unregister a daemon.
- **On macOS 27,** while macOS has no record of the helper, another account installs it without that window, since
  macOS asks an administrator in Login Items before it runs the helper. If macOS lets the helper run without asking,
  Peel asks then, and unregisters the helper unless an administrator approves (`PrivilegedHelper.macOSAsksFirst`,
  `PrivilegedHelper.install`).
- **Remove Peel, from an account that is not an administrator,** leaves a registered helper and Peel where they are.
  It says the steps that account can take: Uninstall Helper in Settings > Helper first, then Remove Peel. Where the
  account may not move Peel, the step is Finder, which asks for an administrator (`SelfUninstall.helperGoesFirst`,
  `explanation(of:isAdministrator:helperIsRegistered:)`).

### Who it answers

- **An administrator.** The helper answers an administrator. It answers another account only with the approval of an
  administrator for each action. Peel asks for that approval once per action, in a macOS window
  (`AdministratorConsent`, for `system.privilege.admin`), and the helper checks the account again with each message.
- **Only Peel.** It accepts only a copy of Peel that the same team signed and whose build is not older than its own.
  That is checked when a connection opens and for every message after it (`HelperListener`). A released helper refuses
  a build that can be debugged.
- **Only the real helper runs.** launchd starts the helper only when its program is a build of the helper that the
  team signed (`SpawnConstraint` in its launchd property list).
- **What it knows of itself.** The team and the build it asks of Peel are those of its own signature, which macOS reads
  from the file at its path. So Peel and the helper read them only once macOS has answered that the file is the code
  that runs (`CodeSigning.signer(ofRunning:)`), and the helper does not start otherwise.

### How the app reaches it

- Its calls are declared by `PeelHelperProtocol`, in `Packages/PeelCore/Sources/PeelPrivileged/HelperInterface.swift`.
  The app reaches them through `PrivilegedHelper`, which first asks whether the helper answers, within 15 seconds, and
  waits at most 120 seconds for a request.
- The helper begins nothing of a request after 90 seconds from when Peel sent it, a move and a Put Back alike, and
  answers with what it got to (`HelperRequest.timeToMove`). So its answer comes before Peel stops waiting. A request
  carries when it was sent (`HelperRequest.now`), since launchd keeps one for a helper it cannot start and hands it over
  once it can, however long after. An answer lost all the same is read from the disk: an item counts as put back only
  when it stands in its place again, known by its identity. After a request or the start of a daemon left unanswered, or
  once the helper does not answer whether it runs, the same Put Back sends it nothing more, whether an item goes back in
  a batch or alone, and a daemon put back stays stopped, said to be so because the helper is not answering.
- Every request passes `HelperRequest.admit` before any work: the protocol version, the time left to one that changes
  anything, at most 100 items, no path longer than macOS allows, no newer helper that has run on this Mac, and then the
  account behind it.

### What it does

- **3 things.** It moves items to the Trash, puts them back, and starts, stops, enables, or disables the launch
  daemon of another vendor. It never does that for a daemon macOS ships, and never for itself.
- **Its own ledger.** When Peel is removed, it also moves its own ledger to the Trash.
- **Who signed a daemon.** It reads which team signed the program such a daemon runs, by the label of the daemon. It
  does that for an administrator whose account is kept out of the folder of that program
  (`HelperOperations.teamsOfDaemonPrograms`, which asks for no approval). That is how Background Items knows the agent
  of an organization by its signature (`BackgroundItems.scan(teamsOfDaemons:)`).
- **A fixed list of folders.** It serves a fixed list of folders (`PrivilegedPathPolicy`), refuses everything else,
  and refuses whatever `ProtectedData` protects. It has no shell.
- **A line in the log.** It writes a line to the unified log for each request (`HelperLog`): the request, the account,
  and what came of it. It adds a line for each item it left where it was, with the path of the item private.

### How it moves an item

- **By descriptor.** It opens folders by descriptor and works through them, so a path swapped for a link after the
  check leads nowhere.
- **Through `Staging`.** A rename goes by name, so something else can take the name of an item between the last look
  and the move. The helper takes every item through `Staging`, a folder beside its ledger that only root can reach.
  There it checks that what arrived is the item it opened and, for a Put Back, that the place takes the item as it is
  now. Anything else goes back where it came from.
- **Only its own disk.** Every item passes through `Staging`, so the helper moves nothing to or from a disk other than
  the one its own folder is on (`HelperLedger.reaches`, asked of the Trash and of each item, and by `HelperReach` of
  the folder of each item). It also moves nothing where a rename cannot refuse to replace a name.
- **A home folder on another disk.** An account whose home folder is on another disk has its Trash for the startup
  disk at the top of the data volume of that disk, `/System/Volumes/Data/.Trashes/<uid>`. macOS names that Trash but
  does not make it. So the helper makes it as macOS makes one on any other disk: `.Trashes` belongs to root and is
  closed to everyone else, and the folder of the account belongs to the account alone (`AccountTrash`,
  `PrivilegedPathPolicy.openTrash(ownedBy:making:)`).
- **The moves Peel makes itself** reach that Trash only once it is there. So Peel asks the helper to make it before
  those moves (`HelperOperations.makeTrash`), and says why an item stays when the Trash is still not there
  (`TrashFailure.Reason.noTrashOnThisDisk`).
- **What a move cut short leaves in `Staging`** goes to the Trash of its account when the helper starts, and before
  Remove Peel moves the ledger (`HelperLedger.recoverStaged`). An item that could not reach its place and could not go
  back keeps its record meanwhile, and the answer says so (`StagedFailure.leftInStaging`).

### Its ledger

- **What it is.** The helper keeps a ledger of what it moved, in a folder only root can write
  (`/private/var/db/com.tuguidragos.Peel.Helper.Ledger`), and puts back only what that ledger knows.
- **From an earlier helper.** Up to Peel 1.4.1 that folder was `/private/var/db/com.tuguidragos.Peel.Helper`. As it
  starts, the helper takes it over whole, with what a move cut short left in `Staging` (`HelperLedger.takeOver`). When
  it has a ledger already, because somebody went back to an older Peel for a while, the records of both are joined and
  the older folder is kept inside its own.
- **Never one from the Trash.** For Remove Peel the ledger goes to the Trash and becomes the person's, so any program of
  that account could change it there. When Peel stays after all, the helper begins another ledger. A folder of an
  account at the place of the ledger goes back to the Trash of that account as the helper starts, and nothing in it is
  believed (`HelperLedger.sendBack`).
- **The record first.** An item moves only once its record is on the drive (`DriveFlush`, `F_FULLFSYNC`), and History
  is on the drive before the journal lets the items of a removal go. A record taken off once its item is back does not
  wait for the drive, since it can move nothing.
- **One read and one write.** A move to the Trash and a Put Back each take up to `HelperRequest.maximumItems` items in
  one request, which reads and writes the ledger once.
- **A whole ledger after a power cut.** Each new ledger is written beside the old one, and renamed over it once its
  bytes are on the drive ahead of the rename (`F_BARRIERFSYNC`). So a power cut leaves one ledger or the other whole.
- **A ledger that cannot be read.** While the ledger cannot be read, the helper moves nothing. A ledger it cannot make
  sense of is kept under another name (`DamagedFile`), never written over.

### Updates

- **An update needs nothing from the person.** The header `SMAppService.h` from Apple asks an app that changes the
  program or the property list of a daemon to register it again, or the daemon may not launch. Here that is not
  needed: launchd starts `Contents/MacOS/PeelHelper` from the app as it is at that moment, under a spawn constraint
  that names only the team and the identifier of the helper. So the next request runs the new helper.
- **A helper still running** when an update replaced its program quits as soon as it is idle (`HelperLifetime`). Until
  then it answers with its own version. Once the update has deleted its program, as Sparkle does, it gives an answer
  XPC turns away under the code requirement of the helper. So Peel waits for that process to end, named by XPC or else
  by launchd, and asks once more (`PrivilegedHelper.isResponding`).
- **This holds only while 2 things stay the same:** the identifier of the helper and its launchd property list. A
  version that changes either has to register the helper again.
- **The protocol version.** Any change to the helper means bumping `HelperIdentity.protocolVersion`, so Peel never
  works with a helper of another version.
- **Never back to an older helper.** As it starts, the helper writes its build in a file of root,
  `/private/var/db/com.tuguidragos.Peel.Helper`, unless a newer build is there (`HelperStart`, `NewestHelper`). With a
  newer one there, it touches nothing and refuses each request (`HelperRefusal.newerPeelRan`). The file is read with
  each request, so once an administrator removes it, the next request is served.
  - The file stands at the name where the helpers up to Peel 1.4.1 look for the folder of their ledger. Without that
    folder they move nothing and put nothing back.
  - A file that holds no build stops no helper, and is written again. Only root writes it, whole, and refusing over it
    would stop the newest helper too.
  - Peel reads the file too, with each check of the helper (`PrivilegedHelper.isTooOld`). So an older copy asks no app
    to quit and resets no permission for a move its helper would refuse, and Home says to update it
    (`PermissionStep.helperTooOld`).
  - A Debug build neither writes the file nor is stopped by it, so a developer can go back and forth between builds.

</details>

## The app

Each part of the app opens below.

<details>
<summary><h3>Pages and models</h3></summary>

The sidebar lists the tools (`ToolSidebar`, over `Tool`, in `Peel/Navigation/` with the menu commands and the App
Shortcuts). Each tool has its views in `Peel/Views/<Tool>/`, named after its `Tool` case, and a model in `Peel/Model/`
(`AppLibrary`, `OrphanLibrary`, `DuplicateLibrary`, and so on) that owns its scan and its selection. The views of
Applications sit directly in `Peel/Views/`, beside the views every page shares: `RemovalRow` for a row that can be
selected, and `RemovalBar` for the button that moves the selection.

The list of apps follows the folders it is read from (`AppCatalog.changes(in:)`, over FSEvents), with or without a
window. Only a change a reading can see counts: one inside an app up to 3 levels down, or a folder that came or went on
the way there (`AppCatalog.isSeen`). A log or a database written beside an app starts no reading. While readings find
nothing new, as when an app keeps writing in its own bundle, they come further apart, up to a minute (`ReadingPace`).
Peel also reads the list each time it comes forward. While Homebrew upgrades an app, a reading can find its place empty,
so the app stays in the list as it was, and Peel then reads the folders again as the upgrade ends
(`AppLibrary.whileHomebrewUpgrades`).

What Peel read of an app is kept until something in the app changes, however deep (`AppCatalog.whatChanged(in:)`). The
page of an app is made anew when a reading says anything else about it.

A page can be gone by the time something it asked for ends. So an alert that follows a wait goes to the window, not to
the page (`WindowAlerts`, shown by `showsAlerts` at the root of the main window and of Settings), and what a removal
could not do goes to `RemovalOutcome`. The main window shows what comes once Settings has closed. A popover shows
alerts of its own (`showsAlertsOfItsOwn`), since one of its window would close it.

On the pages that free space (Orphaned Files, Space, Developer, Build Artifacts, Installers and Backups, Duplicates,
and File Search) the selection travels. What is selected on every such page the person has opened stays selected, and
Move to Trash on any of them moves it all as one removal. The part of each page is moved by its own tool, with the
checks of that tool (`SelectionCarrier`, over `CarriedSelection` in PeelCore). After such a move, each of those pages
reads its list again when the list shows something that moved, something inside what moved, or something that holds
what moved (`CarriesSelection.lists`, `MovedItems`).

</details>

<details>
<summary><h3>Concurrency</h3></summary>

Everything builds with Swift 6.4 in the Swift 6 language mode (Xcode 27). The app target runs on the main actor by
default (`SWIFT_DEFAULT_ACTOR_ISOLATION`). Heavy work lives in PeelCore and is marked `@concurrent`, so it runs off
the main actor.

Home asks whether the Finder extension is on, and Peel asks `smd` about its login item, its helper and the job files
of Background Items, through `SlowQuestion`; the job files of this Mac are asked about together, in one question.
macOS answers from another process and may never do so, so each question runs on a thread of its own rather than on
the threads Swift runs its tasks on, one at a time and within a budget. Until the answer comes, the row says
Checking… and the helper counts as not ready. A late answer counts for two seconds only, since what it says may
change, and a change of the helper or of the login item makes the next question a new one. The status of the helper at
launch is asked the same way, so the window never waits for `smd`; until it answers, the helper pane in Settings
offers no step. A change Peel asks of `smd`, registering or unregistering the helper or the login item, also runs on a
thread of its own and waits ten seconds at most (`SlowChange`). One that gets no answer may have happened or not, so it
is no failure: the row says Checking… until macOS answers. It stays on its way until macOS answers it, and meanwhile
what macOS says of that service may still be the state from before, so no read of it is asked until the change has
ended (`SlowChange.Lane`, one for the helper and one for the login item). Remove Peel goes no further until macOS says
the helper is gone, and when macOS does not say whether Peel still opens at login, its last alert says that. Until
macOS has said how the helper stands, at launch or after a check it left unanswered, Peel holds no status for it
(`HelperModel.status` is nil), so nothing reads an old one: Remove Peel waits and says so, and its question names the
helper.

</details>

<details>
<summary><h3>2 looks</h3></summary>

Home, the menu bar panel, and About use the look of Peel itself, a paper sheet with stickers. Every other page reads
as macOS: system type, forms, native controls, color on symbols rather than on words, and Liquid Glass only on
floating controls.

</details>

<details>
<summary><h3>Languages</h3></summary>

Every string a person reads is in the string catalogs in `Localization/`, translated into 17 languages. The key is the
English, so changing a sentence means translating it again, and the tests fail until every language has it. PeelCore
never translates: it returns plain English, and the app turns known sentences into the language of the reader
(`FixedSentence`). What only a Debug build shows is in `DebugBuild.xcstrings`, which the Release configuration leaves
out.

The site is in the same languages. `docs/index.html` is the English page, the only one written by hand, and
`Localization/Site` holds one file for each other language, where each English piece of the page is the key of its
translation. `Scripts/translate_site.py` writes the page of each language, `docs/<language>/index.html`, and the
sitemap from the two. In every page it also writes what tells a search engine which page is in which language: the
language of the page, its own address, and its structured data, whose questions are the ones a person sees. On the
site, `docs/languages.js` changes the language in place: it asks for the page of the other language and puts its
pieces where the ones on screen are.

</details>

<details>
<summary><h3>Tweaks</h3></summary>

The Tweaks page changes 40 settings of macOS and of its apps, each one preference key of one domain (`TweakCatalog`).
It changes them through CFPreferences and never by editing a file: cfprefsd keeps its own copy of a domain, and writes
it back over a file changed behind it (`TweakStore`).

- **Which layer.** Peel writes the layer System Settings writes: the layer of the person, for any host. It reads the
  state of a setting from every layer macOS searches.
- **What shows with a lock and is left alone:**
  - a value set for this Mac alone, which comes before the layer Peel writes
  - a value set for every account by an administrator, or for every app at once in the global domain (Peel turns a
    switch off by removing its own key, which could not change such a value)
  - a value a configuration profile sets
- **The ledger.** `TweakLedger` keeps in the Peel preferences which tweaks Peel turned on, what each key held before,
  and what Peel wrote. Turning a tweak off puts back what was there, removes a key that held nothing, and leaves a
  value the person changed since as it is. It removes the key of a setting the person made themselves, so macOS falls
  back to its default. Turn All Off puts back only what Peel changed.
- **What is kept in the Dock.** While Only apps that are running is on, the Dock saves both lists of what the person
  keeps in it empty: the apps, and the folders and files on its other side. `KeptDockLists` holds them in the Peel
  preferences from before the switch comes on until they are back. They come back as it goes off, before anything kept
  in the Dock meanwhile, and leave the recent apps, where the Dock puts what it does not keep. Turned off outside Peel,
  they come back once the Tweaks page shows, each only into a list that is still empty. What went from a connected disk
  meanwhile stays out, and the icon of an app among it is remembered as an uninstall remembers one, for History.
- **When a setting takes effect.** Finder, Control Center, and the window manager are restarted with `killall`, and
  the Dock by asking its process to quit (`DockProcess`), so they read a setting, once per change. On macOS 26 that ends
  anything Finder is copying, while on macOS 27 the copy goes on. The keys AppKit reads take effect when an app is
  reopened. `DSDontWriteNetworkStores` takes effect after a log out, as the article from Apple says, and the page
  remembers that for the login session.

</details>

<details>
<summary><h3>Terminal</h3></summary>

The Terminal page writes the preferences of Terminal itself, makes `~/.hushlogin`, and changes the Git settings
through `git config --global`. Everything else it writes is a file that belongs to Peel.

- **Themes.** The themes of Peel are profiles of their own, each built by `TerminalProfile` from Clear Dark, the
  profile from Apple. Peel also writes the profile Terminal opens with, and 2 keys in the Peel theme in use
  (`TerminalOption`). `TerminalThemeLedger` keeps what Terminal used before, and the fingerprint of each profile Peel
  wrote, so Put Back takes away only a profile still as Peel wrote it. Peel writes these only while Terminal is
  closed: an open Terminal does not read a change made outside it, and writes its own settings over it.
- **The "Last login" line.** To hide the line Terminal prints, Peel makes an empty `~/.hushlogin` (`HushLogin`), which
  turning the switch off moves to the Trash.
- **Reopening windows.** The switch that keeps Terminal from reopening its windows is a tweak
  (`TweakCatalog.terminalWindows`). It sets `NSQuitAlwaysKeepsWindows` for Terminal at once, since Terminal reads it
  only when it quits.
- **Shell and SSH.** The Shell and SSH tabs write only files that belong to Peel, in its folder: `Terminal/zshrc`
  (`ShellFile`, with the prompt from `Prompt`) and `Terminal/ssh_config` (`SSHFile`). zsh and ssh read them through
  lines the person adds. Peel never edits `~/.zshrc` or `~/.ssh/config`
- **Git.** The Git tab changes the Git settings only through `git config --global` (`GitConfig`). `GitLedger` keeps
  what each key held before Peel set it. So turning a setting off puts that back, leaves a value the person changed
  since as it is, and returns a setting the person made themselves to the Git default.
- **Only what the tool knows.** A setting is offered only when the tool on the Mac knows it. zsh lists its options and
  functions (`ZshRequirements`), Git lists its keys (`git help --config`), and ssh accepts the options on its own
  command line.
- **Asking zsh.** The tab finds the `.zshrc` zsh reads from the text of the startup files, those in `/etc` first as zsh
  does, and of the files they load, and says when that text cannot settle it. A loaded file stays closed where opening
  it would make macOS ask the person, as in Documents. zsh is asked only when the person presses Ask zsh. It then names
  each file it reads (`SOURCE_TRACE`), so the tab knows whether zsh gets to the line for Peel, and, while the Peel
  prompt is on, says which prompt a new window shows (`ShellSessions`). From the text alone, the tab says only that the
  line is there. Peel asks by running zsh with the startup files of the person, as Terminal does, and changes none of
  them.
- **Tools.** The Tools tab installs nothing. `TerminalTool` gives the Homebrew formulae of each tool and the lines its
  documentation gives. Homebrew is asked, from its local copy of the definitions, whether it still offers them. It is
  not asked when its own settings would make it update its lists over the network first (`Homebrew.overrides`), so the
  Terminal page contacts no server.

</details>

<details>
<summary><h3>Updates of Peel</h3></summary>

Sparkle, built from its source by `Scripts/build_sparkle.sh`, reads the signed Peel feed on GitHub (`PeelUpdater`). It
installs a new version only when the person chooses it, once the feed and the disk image it offers are signed with the
Peel update key.

- **A second way, for a change of key.** A disk image signed with the Peel Developer ID passes when its update key
  signature does not. A feed whose signature has kept failing for 20 days is read anyway, without its release notes or
  its critical mark. So the update key, the Developer ID, and the account that publishes the releases are what guard
  every copy.
- **Where Sparkle is set up.** What Sparkle may do is set in the Info.plist, the one place Sparkle reads its security
  settings from: `SUFeedURL`, `SUPublicEDKey` from the project setting `SPARKLE_PUBLIC_ED_KEY`, `SURequireSignedFeed`,
  `SUVerifyUpdateBeforeExtraction`, `SUAllowsAutomaticUpdates` off, and `SUAllowsPackageUpdates` off, since every
  update of Peel is a disk image with the app in it and never an installer package.
- **When it asks.** Sparkle asks on its own only while Check for app updates is on (`OwnUpdateCheck`), and the update
  round of the other apps passes over Peel.

</details>

<details>
<summary><h3>Updates of other apps</h3></summary>

For each app, `UpdateChecker` asks one of these:

- **The feed of the app:** a Sparkle appcast, the electron-updater file, or, for a stable build of VS Code, the latest
  build offered by the service its `product.json` names (`VSCodeUpdateService`).
- **The catalog of Microsoft AutoUpdate,** for Excel, Word, PowerPoint, Outlook, and OneNote signed by Microsoft
  (`MicrosoftAutoUpdate`). The catalog names builds, so Peel compares the `CFBundleVersion` of the app. Some updates
  are only for some Office licenses, which Peel does not read: an update is said only when every license that can run
  the installed build gets one. Some are only for an app already at a build they name (`VersionsRelative`), so Office
  2019, which ends at 16.78, is told of nothing newer. When only some Macs get the newer version, Peel says it cannot
  check the app, and why. The page of such an app opens Microsoft AutoUpdate while Launch Services knows it outside a
  Trash (`MicrosoftAutoUpdate.installedCopy`, read with every reading of the apps), and offers the upgrade from Homebrew
  for a copy Homebrew installed when it does not. With neither, it says that Microsoft AutoUpdate is not on this Mac,
  and opens the page where Microsoft says how to update Office.
- **The App Store,** about an app from the App Store. Peel reads the listing of the installed bundle
  (`AppStoreListing`). For a Mac app, that is the Mac listing, which Apple gives for the desktop, even for an app sold
  once for iPhone and Mac. For an iPhone or iPad app installed on the Mac, it is the listing for those devices. Peel
  makes at most 20 lookups in any minute in a process, the pace Apple documents for its lookup (`RequestWindow`).
- **Homebrew,** for an app a cask installed. What Homebrew knows comes first with Automatic or Homebrew preferred, and
  under any choice once the source the app itself has, its feed or the App Store, cannot answer.
- **Nobody,** for an app that came with macOS or from Setapp (`UpdateFeed.detect`, `InstalledApp.isFromSetapp`).
  Software Update and Setapp keep them current, whatever feed the bundle carries.

#### What Homebrew says

- **For a day.** An "up to date" from Homebrew counts only for a day after Homebrew last checked for new versions
  (`Homebrew.lastUpdateCheck`). While Homebrew reads its API, that time is the date of the definitions file it
  downloads or confirms, since a fetch of its own repository leaves the definitions as they were. Otherwise it is the
  time of `.git/FETCH_HEAD` in its repository, which Homebrew itself compares before updating on its own.
- **In place of the feed or the App Store.** An answer Homebrew gives in place of the feed of the app or the App Store
  carries what that source answered (`UpdateAnswer.standsInFor`, kept in `UpdateMemory`). So the answer of that source
  counts again once the Homebrew answer no longer does. The next check is scheduled by what that source answered, and
  an update that source found earlier stays.
- **Without a server.** What Homebrew casks and the files of the app decide without a server shows as soon as Homebrew
  is read, and again at every round. The same goes for what Homebrew knows about an app whose own source last had no
  answer (`statusWithoutAsking`). An update Homebrew no longer reports is forgotten then, and Peel reads Homebrew
  again once Homebrew has checked since.
- **For an uninstall and an upgrade.** Homebrew goes by what it wrote when it installed the cask, not by the newest
  definition, so Peel reads there whether the script both run is still on the Mac
  (`HomebrewPackage.isMissingItsUninstallScript`). When it is not, the two commands take `--force`
  (`Homebrew.uninstallWords(for:)`, `Homebrew.upgradeWords(for:)`).

#### When Peel asks

- **Offline.** A check waits up to 30 seconds for a Mac just awake to go online. A check made while the Mac is not
  online counts for nothing (`UpdateAnswer.wasOffline`): what was known stays, and Peel asks about the app at the next
  round.
- **The schedule.** Every answer that changes nothing makes the next check of that app wait longer, up to a week
  (`UpdateSchedule`). The first round after Peel opens also asks about every app whose answer is a day old
  (`UpdateMemory.isADayOld`).
- **The memory.** `UpdateMemory` keeps the last answer across launches, with the revision of the checker that gave it
  (`UpdateChecker.revision`). An answer an earlier revision gave about an app it could not check, or about an app this
  revision asks nobody about, is dropped, so Peel asks about the app again at the next round.
- **What is new.** `ReleaseNotes` reads the notes of an update once, as they come, and `ReleaseNotesMemory` keeps what
  it read while that update waits. HTML goes through `HTMLNotes`, which passes over it once and builds no tree, so a
  page costs what its length costs, however it is written.

#### An app that updates itself outside its bundle

- Such an app, Obsidian or Discord for example, is compared at the version it runs (`InstalledApp.versionItRuns`). What
  picks that version is its `AppLoader`: `ObsidianLoader` and `DiscordLauncher` follow the rules each app follows.
- Nothing in the app folders changes then, so the folder watch never reports it. Peel asks each time it comes forward
  and before each round, and reads the apps again when one runs another version
  (`AppLibrary.readAgainIfAnAppUpdatedItself`).
- The page of an app is made anew for another build of it, the version it runs included (`InstalledApp.Build`).
- On macOS 27 only an app with Full Disk Access can list the data folder of Discord. Without it, the versions there come
  from the copies Launch Services knows.

</details>

<details>
<summary><h3>Orphaned Files</h3></summary>

`OrphanScanner` lists what no installed app claims, under the app Peel saw go when it can name it (`AppMemory`), and
selects nothing for the person.

- **Where a name proves nothing by itself,** it lists only what came with an app Peel saw go
  (`listsOnlyWhatCameWithAnApp`). Those places are:
  - the folders macOS loads code from, which an installer can fill with no app
  - the temporary folder of the account, where every program writes files named as it likes
  - the top of the home folder, where the person names their own things
- **What a plug-in or a framework declares is its own,** as what an app declares is (`AppOwnership.init(loadedCode:)`),
  since an installer can put one in place with no app. One that came with an app Peel saw go claims nothing, so it is
  listed with what is named for it.
- **A name that begins with `com.apple.`** is never listed. The one exception is a name that is exactly the identifier
  the App Store signed a gone app or a part of it under, the App Store apps from Apple among them
  (`InstalledApp.appStoreIdentifiers`).
- **Learned names.** Once every location is read, the identifiers the scanner found teach it the names of their apps
  (`learnedNames`). It looks for those names in the places an app keeps a folder under its name. A name, remembered or
  learned, is compared without case, spaces, or punctuation (`GoneNames.key(of:)`).
- **The folder of a maker.** A name, remembered or learned, also counts in folders named for the app or its maker, as
  `Google` is for Chrome (`GoneNames.apps(owning:)`). Peel remembers the developer the signature named for this, since
  `BraveSoftware` is not in the identifier of Brave. macOS keeps such a folder too, `/Library/Google/Chrome`, so outside
  the home the receipts of Apple are asked first.
- **Named like an installed app.** An identifier no app claims is compared, part by part, with the names of the
  installed apps and with what their own identifiers call them (`InstalledNames`). Qt names settings for an organization
  (`QSettings`), Unity a data folder for a company, and an app can keep a folder from an identifier it had before. A
  match leaves the group unsure (`OrphanConfidence`), so nothing in it is recommended.
- **An identifier an update changed.** A remembered app whose place now holds an app with the same name, signed by no
  other maker, has not left (`RememberedApp.isNow`). It keeps what is named for the identifier it had.
- **Named by a cask.** The cask of an installed app lists what the app leaves behind, so what is named for one of its
  identifiers belongs to that app and is not listed (`NamedByCasks`). What Peel saw go as an app of its own stays
  listed.
  Homebrew answers slowly, so `peel orphans` asks it while the folders are read, and the page scans once it was asked.
- **Apps on other disks.** An app macOS knows on another disk that claims something is remembered too
  (`OrphanScan.appsOnOtherDisks`, `Disks`). So its files stay its own while that disk is not connected, and a link
  into an app on such a disk is not a link into an app that is gone.
- **A group the person gave to an app or to a command-line tool** (`OrphanOwner`) stays out while that app or tool is
  installed (`OrphanOwners.given`). The tools are read right before each scan (`InstalledTools.read`), in the app and
  in `peel orphans` alike. They are the Homebrew formulae in its Cellar, as Homebrew counts them
  (`Homebrew.installedFormulae`), and the commands in the tool folders Intel Software reads (`CommandLineTools`). A
  command that leads into an app or into the Cellar is left to its app or formula.
- **A job an app left** is listed under that app, with its program (`BackgroundItemOwnership.appThatLeft`). That is a
  launchd job whose program sits outside any installed app, and was signed by the team of an app Peel saw go while no
  installed app has that team.
- **What an installed job runs** is never listed (`BackgroundItemOwnership.needs`): its program, the script an
  interpreter starts (`UnusualCommand.runs`), or a folder holding it.

</details>

<details>
<summary><h3>Intel Software</h3></summary>

`IntelInspector` judges by the code itself. What a bundle runs, or a file, is Intel only when its Mach-O slices are
x86_64 alone (`MachOHeader`). A file found inside an app or beside a printer driver counts only when it is a program
(`MH_EXECUTE`), since a library runs in whatever loads it.

It looks at:

- the installed apps and, inside each, the folders that hold code of its own (`embeddedDirectories`), the apps,
  services, and programs its frameworks keep (`frameworkProcesses`), and those at the top of `Contents/Resources` and
  `Contents/SharedSupport` (`resourceDirectories`)
- the plug-ins the Plug-ins page lists
- the drivers in `Image Capture` and `Printers`, and what else sits in `Audio/Plug-Ins` and `ColorPickers`
- the programs launchd jobs run
- the tools in `/usr/local`, in the Homebrew folder `/opt/homebrew`, in the MacPorts folder `/opt/local`, and in `bin`
  and `.local/bin` in the home folder (`toolDirectories`, each found with its `CommandFolder`, and a tool from
  Homebrew with its formula or cask)
- the Java runtimes in the `Java/JavaVirtualMachines` folder of each Library, judged by their `java`, since nothing
  runs the library their bundle names

It only reports. An app goes from Applications, a plug-in the Plug-ins page lists goes from there, a Java runtime goes
from Package Receipts or with its Homebrew formula when either installed it and as its folder otherwise, and the rest
goes with the software that installed it.

</details>

<details>
<summary><h3>Space</h3></summary>

`SpaceInventory` measures each area its definitions name (`SpaceReport`), the folders inside the containers of apps
included. It lists an area from 50 MB (`minimumSize`), an area whose size did not come back in time, and the area open
on its page.

- **The figure of an area** is all its folders hold. Where the area leaves out what belongs to macOS, or offers only
  the files of a folder, the figure is only what it offers (`measuresWhatItOffers`).
- **An area Peel moves from is planned when its page opens** (`SpaceRemoval.plan`). Each child is moved whole, never
  the folders of the area itself (`emptiedFolders`, which the guard refuses). What an open app is writing to is kept
  out, and a folder of a tool the Developer page knows is kept out too (`FoldersLeftToDeveloper`). What belongs to
  macOS is held back or not listed at all. The move asks again which apps are open (`movableNow`).
- **An area only its own app or tool should empty** is explained, with the step of that app or tool. An area its apps
  manage (`managedBy`) says so once they are all gone from the Mac.
- **How much an area grew** comes from the sizes of 2 looks (`SpaceGrowth`): the latest, and the last one of an earlier
  day, so a Rescan keeps the comparison. An area not measured whole in both is not compared, nor is one whose folders
  or exclusions changed in between.

</details>

<details>
<summary><h3>Installers and Backups</h3></summary>

`Installers.scan` looks in Downloads, Desktop, Documents, Public, and `/Users/Shared`, and in the folders directly
inside them.

- **What it looks for there:** disk images, packages, archives that hold an app or an installer (a zip is looked
  into), downloads a browser never finished, and device firmware.
- **What else it lists:**
  - the macOS installers there and in the folders Peel reads apps from (`AppCatalog.directories`)
  - the updates Sparkle, Squirrel, electron-updater, and Velopack downloaded, which the last two keep after they install
    them. `DownloadedUpdate` reads the version from the app or the archive there, without unpacking anything
    (`ZipDirectory`), and compares it with every copy of the app
  - the packages apps keep in Application Support
  - with Full Disk Access, the device backups, which it only lists
- **Size.** What is smaller than `minimumSize` is not listed. A backup is listed whatever its size.
- **What it suggests can be downloaded again:**
  - a downloaded installer of an installed app, never one someone sent or an app here wrote (`DownloadOrigins`)
  - an installer that says where it was downloaded from
  - a macOS installer
  - firmware
  - an unfinished browser download, a day after its last change
  - an update the app already installed, one older than the app, or, once the app is closed, one Peel cannot compare
    with it
- **The rest is held back,** such as:
  - an update the app has not installed yet
  - an installer that arrived in the last hour
  - what changed in the last day
  - what a program has open, or what is mounted
  - a disk image, while `hdiutil` does not say which are mounted (`AttachedDiskImages`)
  - what syncs to other devices
  - what is in `/Users/Shared`
- **The summary** counts and sizes only what can move now (`movableItems`).

</details>

<details>
<summary><h3>Developer</h3></summary>

`DeveloperCaches.definitions` names the folders of each tool, under the home folder, the cache folder of the account,
or its temporary folder. Each folder comes with what it holds (`ContentKind`) and where the tool documents it: a page,
or a file in its repository at a commit, which the tests hold.

- **Only what one tool owns outright is listed:** no toolchain or tool version in use, nothing holding an account or a
  token, and of a folder that keeps work beside a cache, only the cache.
- **A folder the configuration of a tool moved** is found where it went (`Relocation`). `ToolSettings` reads where it
  went from the file that the `config set` command of the tool, or the settings of the tool, write, or from the
  Homebrew `brew.env` files. It never runs the tool.
- **A disk that never answers holds no scan.** Each folder a setting names, and what is behind each link in the home,
  is asked about on a thread of its own within the budget of a measurement (`SlowRead.answer(about:)`). The reads of
  one place wait for one another on its thread, whatever asks: Developer, Space, Orphaned Files, Duplicates, an
  uninstall, or the guard. Once a wait runs out of time, nothing waits for that place again until its read comes back.
  A read that was stopped says nothing of the disk.
- **The apps built on Electron** are found by a rule over the installed apps (`electronDefinitions`), in the data
  folder Electron names from the `package.json` of the app, inside its container when it has a sandbox.
- **Some folders are listed entry by entry:** each workspace Xcode built in DerivedData, each archive, the state of an
  editor for a project that is gone, and the versions an installer keeps beside the one it runs.
- **What Peel suggests** is `Location.isRecommended`: build data, downloads, caches, and logs, once measured and not
  held back. `peel caches` gives the reason for each other row by the same rule. A row is held back for:
  - a secret inside
  - a clone of another repository
  - a recent write or a listening port, where a server may still use it
  - a workspace that may still be in use
- **Nothing moves while an app or a program of the tool runs** (`runningApp`), but an older version of it can
  (`toQuit(beforeMoving:)`). A program is known by the name typed in Terminal, by the folder the tool keeps its
  versions in, or, when Node.js runs it, by its script.
- **A folder in the temporary folder that a program holds open** is not listed.

</details>

<details>
<summary><h3>Background Items</h3></summary>

`BackgroundItems.scan` reads the job files in `~/Library/LaunchAgents`, `/Library/LaunchAgents`, and
`/Library/LaunchDaemons`. It asks launchd which jobs are loaded, in the GUI domain, the user domain, and the system
domain, and which jobs it keeps disabled (`launchctl print-disabled`).

- **Jobs with no file.** A loaded job no file there declares is one an app registered or submitted. It is asked about
  on its own and listed only while it is loaded. A disabled job that is not loaded is listed from what launchd keeps
  disabled. A job macOS submits itself is left out: its program is in `/System`, or it runs the program a job file of
  macOS names for its label, on a sealed volume (`BackgroundItems.isMacOSsOwn`), as macOS gives its Remote Login
  service through `smd`. Another program under a label of macOS stays listed and marked.
- **Whose job it is** comes from `BackgroundItemOwnership`. It is the app the job runs from inside. Otherwise it is
  the app its label names. Otherwise it is the one installed app of the team that signed its program, marked as tied
  to the job only by its maker (`isOnlyItsMaker`). Orphaned Files reads that rule too. A job whose program the team of
  an app Peel saw go signed names that app (`appThatLeft`).
- **What each program is.** Its team and the app it sits in are read once per scan, each place on a thread of its own
  within the budget (`BackgroundItemOwnership.knowing(programs:reading:)`), in Orphaned Files too. A place that does
  not answer, on a disk that is not connected or on a share the automounter has not mounted (`MountTable`), is not
  known, never gone.
- **The controls.** Start, Stop, Enable, and Disable go to `launchctl`, those of a daemon through the helper. They
  never go under a label macOS uses for its own jobs (`SystemDaemons`, `SystemAgents`), and a job ServiceManagement
  manages is turned off only in System Settings.
- **A job file System Settings keeps from running** (`LoginItemsStatus`, from
  `SMAppService.statusForLegacyPlist(at:)`, read with each scan and asked again before a start) is only ever stopped,
  and so is one `smd` gives no answer for, which the page shows as Unknown. A removal does not start it again, and Put
  Back does not either (`LaunchdCleanup.Job.whatSystemSettingsSays`); for one `smd` gives no answer for, Put Back says
  why it stays stopped and that Load on this page starts it (`JobNotStarted.Reason.mayRunNotKnown`).
- **An open app that a job runs** is asked to quit before Stop, Restart, or an edit of the file ends it, and the job is
  left as it was while the app stays open (`OpenApps`).
- **Move to Trash** takes the job file, and the job is stopped once the file has moved. An open app the job runs quits
  first, unless nothing in the file would start it again (`JobDefinition.startsByItself`): then it stays open. Every
  other move of a job file follows the same rule (`LaunchdCleanup.stop`).
- **The job of an app its maker removes with an uninstaller of its own** (`MakersUninstaller`) says so, and Disable
  and Move to Trash ask first.
- **An agent its file limits to another session** (`LimitLoadToSessionType` with neither Aqua nor Background, such as
  the login window) is never loaded in the session of the person (`JobDefinition.loadsOnlyIn`), so it offers neither
  Load nor Disable.

</details>

<details>
<summary><h3>Extensions</h3></summary>

`AppExtensions.scan` reads `pluginkit -m -v` and `systemextensionsctl list`

- Each listing counts its rows, `pluginkit` at the end and `systemextensionsctl` at the start, so a listing read short
  of its count is no answer, and the page says which kind is missing.
- The extensions of macOS itself are left out by where they sit.
- For a system extension, its copy, the app it was installed for, its version, and every category macOS keeps it under
  come from `/Library/SystemExtensions/db.plist`. The header of the listing is the category when that record has none.
- The page changes nothing: it says where each extension is turned on and off. `ExtensionPoint.known` holds that for
  each extension point, with what macOS does with an extension nobody chose and whether `pluginkit` knows its state. A
  point that is not there has no button and shows no state.

</details>

<details>
<summary><h3>Resetting an app</h3></summary>

`AppReset` selects the settings, caches, and window state of an app, which the app makes again when it next opens. It
offers the website data of the app and the data it keeps for the person without selecting them.

- It never offers the app itself, only files that certainly belong to the app and that nothing else claims.
- A container where the app may keep what exists only on this Mac anywhere is in `leftWhole`, apart from `items`, so the
  sheet lists it with the reason and nothing can select it.
- It saves each preference domain first (`PreferenceBackup`). A reset whose copy fails moves nothing.
- A reset that finds the app open once the copy is made moves nothing either, and puts that copy in the Trash.

</details>

<details>
<summary><h3>Watching the Trash</h3></summary>

`TrashMonitor` notices an app the person moves to the Trash: the Trash in the home folder, and the Trash of each other
disk Peel lists apps on (`VolumeTrashes`), where an app thrown away from that disk lands. `TrashService` tells it
about the moves Peel makes itself (`OwnTrashMoves`), by where each item landed, so Peel never offers to clean up after
itself.

</details>

<details>
<summary><h3>Out of the Dock</h3></summary>

Settings can keep Peel out of the Dock while it shows in the menu bar with no window open (`DockPresence`).

- The activation policy turns to accessory with the last window, and back to regular, with Peel active, as soon as one
  opens.
- A window counts as open while it is minimized, or on screen and able to be main (`countsAsOpen`). That is because
  AppKit answers that a minimized window cannot be main, and the window of the menu bar panel never can.
- macOS hides a menu bar item when the menu bar has no room for it, and `isInserted` stays true. So Peel can then run
  with no window, no Dock icon, and no item to see. The note of the setting says to open Peel from Finder or
  Spotlight.

</details>

<details>
<summary><h3>Opened for a shortcut</h3></summary>

On macOS 27 the intents service of the system, `linkd`, quits an app it started for a shortcut once the action has
ended and the app is not in front. That quit gives no reason. Peel declines only that quit, and only while it shows a
window, its menu bar item, or, while it watches the Trash, its Dock icon (`IntentIdleQuit`,
`DockPresence.keepsRunningWithoutAWindow`). So it never runs unseen. A quit from its menu, the Dock, another app, or a
logout goes on as before.

</details>

<details>
<summary><h2>The <code>peel</code> tool</h2></summary>

`PeelCommandLine` builds each command on `swift-argument-parser`

- **One way to remove.** The commands that remove what a scan found (`peel orphans`, `space`, `caches`, `projects`, and
  `duplicates`) go through `Cleanup`. `peel uninstall`, which also takes out the Dock icon of the app and may reset
  its permissions, has a plan and a question of its own, and ends through `Cleanup.end`
- **They all ask, record, and exit the same way.** They print the plan with the answer of the guard beside each item,
  stop there with `--dry-run`, and ask unless given `-y`. They exit 2 when the answer is no and 1 when a removal could
  not finish, and they write the same History the app shows.
- **The tool never uses the helper.**
- **What it prints goes through `Output`,** so scripts can read it. Its own words are plain ASCII. Names, paths, and
  what macOS says in an error are printed as they are, in UTF-8, with every character that could hide or reorder text
  shown as `?` (`PlainText`). JSON keeps each value whole, by the rules of JSON itself, since a script needs the real
  name.
- **Progress.** A long scan says how far it has got on one line of standard error, written over itself and cleared
  before anything else is printed (`ProgressLine`). Only a terminal shows it, and only while `peel` is its foreground
  job, so a script reading standard error gets nothing.

The build of the app puts the shell completions of the tool, written by the tool it just built, and its manual page,
`Support/peel.1`, in `Peel.app/Contents/Resources/completions` and `man` (the Command Line Documentation phase). A
Homebrew install takes them from there.

</details>

<details>
<summary><h2>What Peel writes on disk</h2></summary>

| Where | What |
|---|---|
| `~/Library/Application Support/Peel/removals.json` | History: every removal, so it can be put back. |
| `~/Library/Application Support/Peel/removals.journal` | What a removal has moved so far, item by item, until History has it. |
| `~/Library/Application Support/Peel/refusals.json` | What Peel was asked to move and refused, and why. |
| `~/Library/Application Support/Peel/homebrew-deletions.json` | What Homebrew deleted when the app ran it, with what Homebrew said. History lists it, and nothing can put it back. |
| `~/Library/Application Support/Peel/totals.json` | The totals Home and the menu bar panel show: what the app and `peel` moved since Peel was installed. |
| `~/Library/Application Support/Peel/exclusions.json` | The exclusions of the person. |
| `~/Library/Application Support/Peel/Preference Backups/` | The settings Peel saved before resetting an app, and before putting a saved copy back. |
| `~/Library/Application Support/Peel/digests.bin` | What Duplicates already read, so an unchanged file on APFS is not read again. |
| `~/Library/Application Support/Peel/apps.json` | The apps Peel has seen, the one `peel uninstall` moves, and those macOS knows on another disk that claimed a file. They are kept once they are gone or out of reach, so Orphaned Files can name what they left (`AppMemory`). Each place on another disk is kept with the volume of that disk (`DiskPlace`), so a disk is known by its volume, not by the name another disk can take. |
| `~/Library/Application Support/Peel/teams.json` | Which team signs each app, so a change of signer can be told (`TeamRegistry`). |
| `~/Library/Application Support/Peel/orphan-owners.json` | The orphaned files the person said belong to an app, to a command-line tool Homebrew installed, by its formula, or to a command in the tool folders, by its name (`OrphanOwner`). |
| `~/Library/Application Support/Peel/left-for-an-administrator.json` | What an uninstall left that only an administrator can move, so Orphaned Files can list it under Needs an Administrator. |
| `~/Library/Application Support/Peel/dock-tiles.json` | The Dock icons an uninstall took out, and where each was, so History puts them back with their app. |
| `~/Library/Application Support/Peel/app-folders.json` | The folders the person chose for Peel to look for apps in, beside the Applications folders. |
| `~/Library/Application Support/Peel/homebrew.json` | The `brew` the person chose for a Homebrew in a folder of its own. The app and `peel` run it, and no other while it is chosen, even when it can no longer be run or the file cannot be read. Its upgrades and uninstalls go to Terminal, since any program of the account can write this file. |
| `~/Library/Application Support/Peel/Terminal/zshrc`, `Terminal/ssh_config` | The shell and ssh settings chosen on the Terminal page, which zsh and ssh read through the lines the person adds. |
| `~/Library/Application Support/Peel/release-notes.json` | What is new in each update that waits, as the update sources of the app say it, so its page shows it with no connection. |
| `~/Library/Application Support/Peel/*.lock` | The lock beside each file the app and `peel` both change, so a read and the write after it are one step (`FileLock`). When the lock cannot be had, as on a network disk mounted without locks, the change runs without it: each write still replaces the whole file, but a change the app and `peel` make at the same moment can be lost. |
| `~/Library/Application Support/Peel/*-damaged-*` | A file of Peel that could not be read, set aside under another name so the next save does not overwrite it (`DamagedFile`). |
| `~/Library/Logs/Peel/<name>` | What the app measured while `PEEL_MEASURE=<name>` was set. |
| `~/Library/Caches/com.tuguidragos.Peel/org.sparkle-project.Sparkle/` | The download Sparkle makes of an update the person chose to install, and what it prepares to install it. |
| `~/Library/Caches/com.tuguidragos.Peel/Cache.db`, `fsCachedData/`, `~/Library/HTTPStorages/com.tuguidragos.Peel/`, `~/Library/HTTPStorages/com.tuguidragos.Peel.binarycookies` | What macOS networking keeps for the requests Sparkle makes: a cache of their answers, what servers said about reaching them again, and a store of cookies that stays empty, since Peel accepts none (`PeelUpdater`). |
| `/private/var/db/com.tuguidragos.Peel.Helper.Ledger/` | The ledger the helper keeps of what it moved, and `Staging`, where it checks each item on the way. |
| `/private/var/db/com.tuguidragos.Peel.Helper` | The build of the newest helper that has run on this Mac (`NewestHelper`). Remove Peel leaves it. |
| The Peel preferences | Settings, the day Peel was installed, what each tool found the last time it looked, what each area of Space took then and on an earlier day, the last answer of each update check, when Sparkle last looked for a new Peel, the model name of the Mac (read once, under its model identifier), what Peel last learned of App Management, and what the tweaks, the lists of the Dock, Terminal, and Git held before Peel changed them, so turning a setting off puts that back. |
| Outside the Peel files | `~/.hushlogin` from the Terminal page. The lists of the Dock (`persistent-apps`, `persistent-others`, and `recent-apps`, through `DockTiles`). The settings Tweaks changes. The Terminal profiles and options. The Git settings. The Time Machine mark on each folder Build Artifacts leaves out of backups, with an attribute beside it that says Peel put it. The background items disabled on the Background Items page, which launchd keeps disabled across restarts. |

### Remove Peel

Remove Peel, in Settings, takes all the Peel files to the Trash except `Terminal/`, the settings zsh and ssh read
through the lines the person added (`SelfRemoval`). It gathers them first into one folder named Peel, so the Trash
shows one item, and leaves what Peel changed outside them as it is.

- **When it runs.** It takes no step while the move of Peel itself would be refused. It starts only while nothing is
  being moved, nothing is being put back, and no Homebrew command runs (`SelfUninstall.runAlone`). While it runs, none
  of those may start (`RemovalHistoryStore.holdingReason`, `.peelRemovesItself`), and nothing in the windows of Peel
  answers (`PeelApp.body`), since a helper or a login item registered then would point into the Trash.
- **What holds it.** `SelfUninstall.hold` answers why Remove Peel cannot be chosen yet, and the button, the words under
  it, and the removal once its question is answered all go by that answer. What keeps Peel in its place, such as an
  exclusion or the lock Finder puts on an app, is looked for ahead (`SelfRemoval.blockAhead`): at launch, when the page
  opens, when the exclusions change, and when Peel comes forward.
- **What the exclusions keep.** A scan never lists what is excluded, so Remove Peel also plans itself without the
  exclusions, and names what that plan would take and they keep (`SelfRemoval.kept`), in its question and among what
  stayed.
- **What the helper does first.** The helper moves its own ledger to the Trash, since nothing else can, just before
  Peel unregisters it. Before that it moves the link to the `peel` command, when only an administrator can move that
  link (`Uninstallation.unreviewedLinks`). The link leads into Peel until Peel has moved, and the helper takes such a
  link only when it leads to the `peel` tool inside the Peel it runs from (`ownTool` of `PrivilegedPathPolicy`). The
  file with the build of the newest helper stays (`NewestHelper`).
- **The helper goes first.** Peel moves only once macOS says that the helper is not registered. It is asked again right
  before the move, since another account can register the helper meanwhile, and Peel then stays.
- **Only a helper that answers is asked.** Peel asks the helper for both moves only once the helper has answered
  (`SelfRemoval.beforeTheHelperGoes`). A helper that cannot start would keep each request waiting. So in that case the
  ledger and the link both stay, and Remove Peel names them with what stayed.
- **The login item, the Finder extension, and the Dock icon.** The login item of Peel is unregistered before Peel
  moves, and registered again if Peel then stays. Once Peel is in the Trash, its Finder extension, which still runs from
  there, is ended as for any app, and
  Remove Peel takes the Peel icon out of the Dock without remembering it.
- **What only Peel holds.** While `KeptDockLists` holds the lists of the Dock, the question says to turn Only apps that
  are running off first, since they go with the settings of Peel.
- **The only way.** Remove Peel is the only way Peel removes itself. The page of Peel in Applications, and Peel among
  several chosen apps, list it and select nothing of it (`RemovedElsewhere.byRemovePeel`), and `peel uninstall`
  refuses it.
- **A copy Homebrew installed.** For such a copy, Settings shows `brew uninstall --zap --cask peel` in place of Remove
  Peel (`SelfUninstall.way`). Its zap takes the whole Peel folder, `Terminal/` included. In place of each app it moves,
  Homebrew leaves a link to it in its Caskroom. That link tells Peel which Homebrew installed the copy that runs
  (`Homebrew.origin`), one Peel does not run included, and nothing waits for `brew`.

</details>

<details>
<summary><h2>Testing</h2></summary>

- **The package.** `swift test --package-path Packages/PeelCore -Xswiftc -warnings-as-errors` runs the whole suite,
  held to warnings as errors as the app is. Tests use temporary folders (`TemporaryDirectory`) and never touch
  anything that belongs to the person.
- **The app.** `PeelTests` holds the tests of the app models, run inside Peel. The scheme launches Peel with
  `PEEL_HOSTS_TESTS` set. Peel then starts none of its work, opens no window, and shows no menu bar item, so the tests
  drive the models alone and leave the Peel on the Mac as it was. The host carries the identifier of Peel, so its
  standard preferences are the ones of the Peel on the Mac: Peel reaches its own preferences only through
  `PeelPreferences.store`, which the host makes for the run in a folder it takes away when it ends. History, the
  exclusions, and every other file of Peel would be the ones of that Peel too, so the host has `PeelFolder` keep them
  in the same folder. Its shared store of cookies is also the one of that Peel, so Peel reaches the cookies of the
  requests of Sparkle only through `PeelUpdater.cookies`, which the host keeps in memory. Only a Debug build answers
  that variable, and a release carries nothing of the host. This runs them:
  ```bash
  xcodebuild test -project Peel.xcodeproj -scheme PeelTests \
    -destination "platform=macOS,arch=$(uname -m)" -derivedDataPath build/DerivedData
  ```
- **Slow parts as parameters.** Scanners take their slow parts as parameters (how to measure a folder, how to run a
  tool), so a test can stand in for a folder that never answers or a tool that fails.
- **Attacks.** The `Attack*Tests` files try to get past the safety rules on purpose. They try another case, a link, a
  `/.vol` path, a folder swapped between the check and the move, and an object swapped into the name of an item while
  the helper moves it.
- **This Mac.** A few tests read this Mac and not a fixture, and the slowest ones run only when asked for
  (`PEEL_TEST_THIS_MAC=1`).
- **Accessibility.** `PeelUITests` runs the Xcode accessibility audit, in both appearances, and 3 more tests: 2 of
  the keyboard, and one that finds the Select commands of a page in the Edit menu. It drives the pointer and quits a
  Peel that is open, so it has a scheme of its own and runs by hand before a release. The Checks workflow only builds
  it. The audit covers:
  - every page
  - the page a row opens, for each list that has rows
  - the Reset sheet of an app, and the note a circled i opens
  - About, Settings, and the menu bar panel
- **The check scripts.** `Scripts/sync_localizations.py --check` fails when a string catalog is behind the code, and
  `Scripts/generate_manual.py --check` fails when the `peel` manual page is behind the tool.
  `Scripts/translate_site.py --check`, which `DocumentationTests` runs, fails when a page of the site is behind the
  English page or a piece of it has no translation.

### The Checks workflow

The Checks workflow (`.github/workflows/checks.yml`) runs on every push to main, on a release tag, and on every pull
request. It runs 4 jobs side by side, so a failure in one hides nothing in another:

- the PeelCore suites that make disk images
- the rest of the PeelCore suite
- the app in Debug with its own tests, the build of the accessibility audit, and the `--check` of the catalogs and of
  the manual page
- the app in Release, with the 3 slices of every binary and its class data signed

A fifth job, `test`, passes only when those 4 did. `Scripts/test_package.sh` runs the PeelCore tests for the
workflow, whole or one part, stops them when they hang, and with `Scripts/test_report.py` says which test failed and
what it recorded.

A newer push stops the checks of the one before it when the same person made both.

### The Downloads workflow

The Downloads workflow (`.github/workflows/downloads.yml`) runs on the 16th of each month. It counts the downloads and
reads the stars of the repository, and writes both in one commit:

- the downloads in `.github/downloads.json`, which the README badge shows
- both counts as text in `docs/index.html` and `docs/llms.txt`, with the day in the data of the page, so the site
  shows them before it asks GitHub anything
- the page of every other language and the sitemap, which `Scripts/translate_site.py` writes again from the English
  page, with each count in the marks of its language

The workflow stops when a count does not have the form the site shows, or is not where the site keeps it, and
`DocumentationTests` holds the site to that form at every other push. So its commit starts no job of Checks, and
stops none of an earlier push.

It counts only disk images and zips. Every installed copy reads `appcast.xml` each day, which downloads nothing, and
Homebrew installs are already in the zips, which the Homebrew cask downloads from the release.

`GITHUB_TOKEN` cannot commit to main, which takes only pull requests, so a GitHub App on the bypass list of the
ruleset does.

### The IndexNow workflow

The IndexNow workflow (`.github/workflows/indexnow.yml`) runs after every push to main that changes `docs/`, the
commit of the Downloads workflow among them. `Scripts/announce_site.py` takes the pages of the sitemap whose files
changed since the last run that went well, waits until the site serves each one as the repository holds it, and
sends their addresses to IndexNow in one request, which the search engines that take part share among themselves. A
page that left the sitemap is sent once the site answers that it is gone.

The site proves itself to IndexNow with `docs/<key>.txt`, a file named after the key it holds. The site serves it,
so anyone can read it, and all it allows is naming pages of this site.

</details>

<details>
<summary><h2>Releases</h2></summary>

`Scripts/release.sh` builds a Release copy, signs it with a Developer ID, has Apple notarize it, staples the ticket,
and checks the result with Gatekeeper. It prints the path and SHA-256 of `Peel-<version>.dmg`, for people, and of
`Peel-<version>.zip`, for Homebrew, and the path of its update feed.

- **The disk image** is signed by the certificate that signed the app, named by its SHA-1 so that a renewed
  certificate of the same name cannot make the name ambiguous. It is then notarized and stapled too.
- **Its window** opens on the paper of the album, with an arc from Peel to Applications. `Scripts/make_dmg.sh` lays it
  out with dmgbuild, so nothing drives Finder. uv installs dmgbuild into an environment of its own from
  `Scripts/dmgbuild-requirements.txt`, each package pinned by the hashes of its files. The background carries no
  words, since Finder writes the names in the language of each Mac.
- **Where it starts.** The script starts only from a committed tree whose package tests pass with warnings as errors,
  and it builds Sparkle from its source.

The script refuses a build:

- in which any program, the Sparkle programs included, can be debugged, or is not signed with the Peel Developer ID,
  the hardened runtime, and a secure timestamp
- in which a program carries an entitlement beyond its own:
  - none for the app, Sparkle, and its Updater
  - the application identifier alone for the helper, `peel`, and the Sparkle Autoupdate
  - the sandbox alone for the Finder extension
- in which Peel or its helper still holds the requirement that lets an Apple Development build reach the helper
- in which any program or library lacks its arm64e, arm64, or x86_64 slice, or has its class data unsigned
- in which Sparkle carries its XPC services, or a language is missing
- which `syspolicy_check distribution` says macOS would not open

### The update feed

Last, the script makes `appcast.xml`, the update feed every copy of Peel reads from the latest release. The Sparkle
tool `generate_appcast` offers the disk image at the download address of the release, and signs it and the feed with
the update key in the Keychain. It marks the update critical, so the Sparkle window offers no Skip This Version. It
embeds the changelog entry for the version as Markdown release notes.

`Scripts/check_appcast.swift` then refuses a feed that:

- offers anything but this one update
- names another version, build, or minimum macOS than the app
- offers an update that is not critical from every version
- carries a hardware requirement, which keeps an update from every Mac without that processor
- gives another address or length
- offers a disk image or a feed whose signature the `SUPublicEDKey` in the app does not verify
- has no release notes

`generate_appcast` leaves the disk image unsigned, with only a warning, when the app inside names another key, and
such a feed would fail every update.

### Publishing

The script publishes nothing. The release on GitHub, `v<version>`, carries the disk image, the zip, and `appcast.xml`.
Every copy reads the feed of the latest release only, so the feed goes up with the files it points to, in a release
that is not a draft and not a prerelease.

`Scripts/check_release.swift <version> build/Release` then checks the release on GitHub, on its draft and again once
it is published:

- it holds the 3 files under their names
- the feed is the one `check_appcast.swift` passed, byte for byte
- the disk image and the zip are the ones the script made, by the SHA-256 GitHub keeps of each
- the signature of the feed verifies with the update key of the project, and the feed offers that disk image at its
  address and length
- once published, the latest release serves that very feed

### Before a release

`Scripts/set_version.py <version> <build>` sets the version wherever it is named:

- in each target of the project: `MARKETING_VERSION`, and `CURRENT_PROJECT_VERSION`, the build every program carries,
  written as the year, month, and day it was set, such as 261127 for 1.4.1
- in a helper test
- on the site, in its header and in the way it gives to check a download (the page then takes the day, and
  `Scripts/translate_site.py` writes the pages in the other languages and the sitemap again)

`DocumentationTests` holds every one of them to the targets, and the release gets its entry in CHANGELOG.md.

The release script needs:

- a Developer ID Application certificate in the keychain
- a notary profile stored once with `xcrun notarytool store-credentials` (it uses the one named Peel unless given
  another)
- the update key in the Keychain under the account peel, made once with the Sparkle tool
  `generate_keys --account peel`
- uv (`brew install uv`), and it refuses to start without uv

### Build settings

- **Pointer authentication.** A Release build of every program has pointer authentication
  (`ENABLE_POINTER_AUTHENTICATION`, an arm64e slice beside arm64 and x86_64).
- **Enhanced Security.** The helper target turns on Enhanced Security as well. Its other build settings act only on C
  and C++ code, and the helper is Swift alone. The protections Enhanced Security adds at run time are entitlements,
  which the helper does not carry.
- **The Swift packages.** Xcode gives the Swift packages only the settings passed on the command line. So a Release
  build passes pointer authentication there as well, with `MACOSX_DEPLOYMENT_TARGET=26.0`. A package that names no
  platform, such as swift-argument-parser, would otherwise be built for an older macOS, with its class data unsigned.
  The linker would then leave the class data of the whole `peel` tool unsigned. `release.sh` and the Checks workflow
  pass both. The Archive command in Xcode cannot pass them, so it fails.
- **Debug.** A Debug build leaves pointer authentication off, since it builds only the architecture of the Mac, which
  the programs would read as arm64e and the packages as arm64.
- **No debug dylib.** A Debug build keeps the code of the app in its own executable (`ENABLE_DEBUG_DYLIB` off for the
  app target). With the Xcode default the code goes into a `Peel.debug.dylib` that a stub executable loads, and the
  App Intents step, which reads the executable, finds no App Intents there. The Debug app then has no Shortcuts
  actions, and the App Shortcuts phrases that `Scripts/sync_localizations.py` checks the catalogs against are missing.
  The dylib serves the SwiftUI previews in Xcode, and Peel has none.

</details>
