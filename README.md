# JasonApp

A native macOS frontend for the APIs in JasonPython.

## First-time setup

### Step 1: Download both repositories

Open Terminal and clone both repositories into the same folder:

```bash
mkdir -p ~/Workspace
cd ~/Workspace
git clone git@github.com:CountToFiveXY/JasonUI.git
git clone git@github.com:CountToFiveXY/JasonPython.git
```

GitHub links:

- Frontend: [CountToFiveXY/JasonUI](https://github.com/CountToFiveXY/JasonUI)
- Backend: [CountToFiveXY/JasonPython](https://github.com/CountToFiveXY/JasonPython)

These commands use SSH. Your GitHub account must have an SSH key configured.
You can verify access before cloning:

```bash
ssh -T git@github.com
```

Keep the folders next to each other:

```text
Workspace/
├── JasonUI/
└── JasonPython/
```

### Step 2: Install dependencies

1. Install the **Command Line Tools**, which carry the Swift toolchain JasonApp
   builds with. Full Xcode is not required.

   ```bash
   xcode-select --install
   ```

   If Xcode is already installed and `swift --version` fails, accept its
   licence (`sudo xcodebuild -license accept`) or switch to the Command Line
   Tools (`sudo xcode-select -s /Library/Developer/CommandLineTools`).

2. Install [Homebrew](https://brew.sh/) if it is not already installed.
   Check first:

   ```bash
   brew --version
   ```

   If that reports `command not found`, run the official installer. It asks
   for your Mac password and may install the Command Line Tools:

   ```bash
   /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
   ```

   On Apple silicon Macs, Homebrew installs to `/opt/homebrew`, which is not
   on your `PATH` yet. Add it for future Terminal windows and this one:

   ```bash
   echo 'eval "$(/opt/homebrew/bin/brew shellenv)"' >> ~/.zprofile
   eval "$(/opt/homebrew/bin/brew shellenv)"
   ```

   The installer prints the same commands under **Next steps**; follow those
   if they differ.

3. Install the backend tools:

   ```bash
   brew install redis temporal python
   ```

JasonApp creates the Python virtual environment and installs Python packages
automatically when the backend starts.

### Step 3: Install JasonApp on your Mac

Download `JasonApp.zip` from the
[latest release](https://github.com/CountToFiveXY/JasonUI/releases/latest),
unzip it, and move the app to:

```text
/Applications/JasonApp.app
```

If macOS blocks the app the first time, right-click it and select **Open**.

### Step 4: Start the services

Open **JasonApp** from Applications.

Opening JasonApp starts the **core services** when they are not running:
Redis and the JasonPython backend, which reads Firestore. File Transfer,
Leaderboard, Gauntlet and the URL shortener work from that alone. Use
**Activate All Services** to run Temporal workflows and process order success
messages from Pub/Sub.

The middle button on the **Server** pane follows what is running:

- **Activate All Services** starts Redis, Temporal, the Temporal worker,
  the Pub/Sub order success worker, and the backend.
- **Restart Services** once everything is up: stops them all and starts them
  again, which loads the backend checkout's current code.

Use **Check Connection** to refresh their status and **Close Server** to stop
them.

The backend normally uses `http://127.0.0.1:8000`. If that port is occupied,
it tries ports `8088` and `8888` automatically.

## Run your local changes

Use this loop to try changes in either repository before pushing them.

| Changed | Run | What it does |
|---|---|---|
| JasonUI | `./run_local.sh` (in `JasonUI`) | Builds the app from this checkout, uncommitted changes included, quits any running JasonApp, and opens the new build. |
| JasonPython | **Activate All Services** or **Restart Services** on the Server pane | Stops the backend and starts `JasonPython/scripts/run_local.sh` again, so the backend runs the checkout's current code. |
| Both | Both, UI first | The backend keeps running while the app restarts, so restart it from the new app. |

```bash
cd ~/Workspace/JasonUI
./run_local.sh
```

The script checks SwiftUI and Observation support with the selected Apple
toolchain. It tries the default macOS SDK first, then other SDKs installed in
the same developer directory if necessary. This also applies when packaging
the app directly. macOS 14 or newer and Swift 6 or newer are required.
It does not change the system's Xcode selection or install developer tools.

To choose a specific SDK, use:

```bash
JASONUI_SWIFT_SDK="/path/to/MacOSX.sdk" ./run_local.sh
```

To use another installed Xcode, set `DEVELOPER_DIR` to that Xcode's
`Contents/Developer` directory when running the script. If no compatible SDK
is installed, the script reports the problem before closing the running app.

The local build runs from `.build/app-package/JasonApp.app`, and
`/Applications/JasonApp.app` is left as it was. The backend does not reload
on its own when its code changes; restart it after each backend change. The
app finds the backend checkout next to JasonUI, or at `JASONPYTHON_PATH`.

## Update JasonApp

Every commit pushed to `main` is built and published by GitHub Actions
(`.github/workflows/release.yml`), which runs the tests, packages
`JasonApp.app`, and attaches it to a release as `JasonApp.zip`.

JasonApp checks the latest published JasonUI release when it opens and every 30
minutes afterward. The bottom-left control shows **Update** when that release
contains a fully uploaded, nonempty `JasonApp.zip` built from a different source
commit. The release's immutable target commit identifies the packaged build.
Backend-only updates remain available when the frontend is current.
Release-based frontend replacement is enabled only for the installed app at
`/Applications/JasonApp.app`; local `.build` development runs are left intact.

Click **Update** to automatically:

1. Download the published `JasonApp.zip` and unpack it.
2. Verify its signature.
3. Replace `/Applications/JasonApp.app` when a frontend update is available.
4. Restart the local backend and wait until it responds successfully.
5. Reopen the UI. A backend-only update reopens the currently running app;
   it does not replace a local UI build with an older installed app.

The server keeps core mode when optional services were off, or starts the full
service set again when Temporal was active. If restarting fails, the UI
stays open with an error so you can retry. Automatic restart supports backends
running on this Mac; remote servers must be restarted on their host.

Because the app is downloaded rather than compiled, **a Mac that only runs
JasonApp needs neither a Swift toolchain nor a copy of this repository** to
stay up to date.

Updates install the published archive selected during the availability check
and verify its embedded source commit. Download failures are reported without
falling back to building unpublished source. To run local changes, use
`./run_local.sh` instead.

### Setting up another Mac

To run JasonApp on a second Mac without a Swift toolchain, download
`JasonApp.zip` from the [latest release](https://github.com/CountToFiveXY/JasonUI/releases/latest),
unzip it into `/Applications`, and open it. The Update button maintains it from
then on.

That Mac still needs the JasonPython repository and Homebrew to run the backend
locally. The Update button also updates that checkout and restarts its services. Alternatively,
point it at a backend running on another machine by changing the Server URL on
the Server pane.

## Regular Asphalt tasks

The individual task buttons send commands to JasonPython. Start, Window,
Packs, Route, Reset, and Close each show a Windows completion result in
Task History using a single task ID. Game Mode and Stop show submission.
For Event and
Refill repeats, JasonPython submits one run at a time and shows successful
runs out of the requested count. Polling allows 15 minutes without progress
and restarts that window when the completed count advances.

Expand **Run IDs** in Task History to copy the identifiers for an Event or
Refill batch. They use the parent task ID followed by the one-based run number,
such as `taskId-r1` through `taskId-r8` for an eight-run batch. Start and finish
times come from the Windows worker and display in the Mac's local time.
An unavailable timestamp is shown as a dash.

## Overnight batch actions

Use **Task → Job → Run** to send the entire custom equation to the
Windows worker. Wait until the status says **Accepted by Windows** or
**Running on Windows** before putting the Mac to sleep. Windows must stay
awake with JasonJava running. The worker saves the job, executes its actions
and waits in order, and reports progress without a running Mac or backend.

The **RESET** and **REFILL** buttons are built-in job presets.
Reset runs `reset + wait100 + window`. Refill runs `start + ad x 8 + close`.
Both continue on Windows after acceptance.

To reuse an equation, enter it and choose **Save**. Give it a unique name
of up to 15 characters, such as **NORMAL RUN**. A button with that name
appears alongside the built-in actions. JasonPython saves it in Firestore,
so other JasonApp users connected to the same backend can see it too.
Click the button to submit the saved equation to Windows. Up to eight shared
custom buttons can be saved alongside the two built-ins. Enter `SE x8` to repeat
a preset named **SE** eight times in one job. Task names are lowercase
and Job names are uppercase. For example, `reset` runs the Reset task,
and `RESET` runs the complete Reset Job. Right-click any Job button, including **RESET** or **REFILL**, and choose
**Delete Saved Job** to remove it from the shared list.

For example, this equation schedules 384 actions and eight 90-second waits:

```text
(event x 9 + ad x 7 + event x 9 + ad x 7 + event x 7 + event x 6 + reset + wait90 + window + route) x 8
```

Open **Task History** after the Mac wakes to see the original equation, the
completed step count (including waits), and the current step or final result.
During a timed wait, Task History counts down to the deadline reported by Windows.
Windows gives each action up to 10 minutes. A failed action stops the batch.
If Windows restarts during a script, the history shows an unknown outcome
at that action so you can review it before submitting more work.

Overnight batches require updated versions of JasonPython and JasonJava.

## Hourly log files in Cloud Storage

JasonUI, JasonPython, and JasonJava write plain-text files to one private
Standard Storage bucket in project `jasonapp-xm0830`. Open the bucket's
**Objects** tab to browse hourly files at the bucket root. Each filename uses
the service and UTC hour, for example `jasonui-2026-12-05-01.log`,
`jasonpython-2026-12-05-01.log`, or `jasonjava-2026-12-05-01.log`.

The apps default to `jasonapp_logs` in project `jasonapp-xm0830`. Set
`JASON_LOG_STORAGE_BUCKET` to override the bucket. On macOS, the UI and Python
backend can retain local logging by launching with an explicitly empty value.
Runtime identities need permission to create objects in the selected bucket.

The log writers stage the current hour locally and upload it once the hour
closes. A pending file is uploaded when the service next runs if it was
stopped at rollover. Run only one instance of each service for a given bucket.
Cloud Storage applies lifecycle deletions asynchronously after objects reach
one day of age.

## Troubleshooting

- Local build errors remain visible in the Terminal running `./run_local.sh`.
- Frontend logs are stored at `~/JasonApp/frontend.log`.
- Backend and service startup logs are stored at `~/JasonApp/backend.log`.
- File Transfer shares `~/JasonApp/FileTransfer` by default.
- Keep `JasonUI` and `JasonPython` in the same parent folder.


### Expense Ledger

Ledger uses the configured JasonPython server for loading, adding, renaming, and
removing expenses. Start/restart the backend with the matching Ledger API changes,
then open Ledger or click Refresh. Bill images are still generated locally.

Firestore is authoritative. The UI waits for successful saves and shows errors
without discarding the input. Clear All deletes only the displayed records and
reports partial failures. Refresh fetches changes made on other devices; there
is no background or offline editing sync in this version.

The previous `ledger.expenses` UserDefaults data is left intact as a local backup;
it is not automatically uploaded or mixed into the remote list.
