# VLC-Exit-Patch
Workaround to fix waiting thread in vlc.exe / libqt_plugin.dll keeping process in background after exit.

## VLC 4.0 – Application hangs during shutdown

### Suspected cause

When VLC is closed, the process sometimes remains running because a thread inside `libqt_plugin.dll` gets stuck in an infinite `WaitForMultipleObjects` call.

The wait occurs during process shutdown (`ntdll!LdrShutdownProcess`). The affected code waits on a semaphore and an event with an infinite timeout (`INFINITE`). The exact reason why the expected semaphore signal never arrives has not yet been identified.

The issue is reproducible immediately after starting VLC, even without playing any media. This suggests that it is related to the Qt GUI/plugin shutdown path rather than media playback or decoder cleanup.

### Reproducing and observing the issue with Process Explorer

Process Explorer can be used to observe the shutdown hang:

1. Start VLC.
2. Open Process Explorer and select the VLC process.
3. Open the **Threads** tab before closing VLC.
4. Close VLC through its GUI.
5. Observe that most threads disappear, but one thread remains in the process in a waiting state.

An additional observation: Switching to the **Threads** tab in Process Explorer after closing VLC can itself trigger the shutdown to complete. However, if the Threads tab is already open before closing VLC, the remaining thread can be observed while it is stuck.

The affected thread has been observed with:
- **State:** Waiting
- **Wait Reason:** UserRequest
- **Start Address:** `vlc.exe+0x13d0`

This behavior may indicate a timing-sensitive synchronization issue.

### DLL patch test

A diagnostic patch was tested on `libqt_plugin.dll` for https://artifacts.videolan.org/vlc/nightly-win64/20261223-0426/vlc-4.0.0-dev-win64-1677ff45.exe:

- **RVA:** `0x35282`
- **File offset:** `0x34682`
- **Original:** `mov r8d, 0FFFFFFFFh` (`INFINITE`)
- **Test patch:** `mov r8d, 1000` (1-second timeout)

This changes the infinite wait to a finite timeout. It alters shutdown behavior, but is not yet confirmed as a safe permanent fix. The timeout may trigger an existing error-handling path instead of resolving the underlying synchronization issue.

### Possible source-code fix

The permanent fix should be implemented in the Qt plugin's shutdown and cleanup logic.

Relevant code to investigate:

- `qt.cpp` – `Close()` and `CloseInternal()`
- `ThreadCleanup()` and the Qt event-processing shutdown sequence
- `Qt::BlockingQueuedConnection` calls that wait for the Qt thread
- Semaphore/event signaling and the lifetime of background operations

**Suggested approach:**

1. Stop or cancel pending background operations before shutting down the Qt event loop.
2. Ensure that every thread waiting for a semaphore or event is guaranteed to be released during shutdown.
3. Avoid an indefinite blocking wait when the target thread can no longer process events.
4. Use a bounded wait only as a fallback, with explicit handling of timeout and cleanup.
5. Ensure that no worker thread or callback accesses Qt objects after their destruction or DLL unload.

Illustrative pseudocode (not a drop-in VLC patch):

```cpp
requestWorkerShutdown();
wakeAllWaitingThreads();

if (!waitForWorkerShutdown(timeout)) {
    cancelPendingOperations();
    // Do not unload resources still in use.
}
```

The exact implementation must respect VLC's thread ownership and Qt object lifecycle. Simply replacing `INFINITE` with a timeout in the binary is not sufficient to guarantee safe shutdown.

### Status

- Shutdown hang reproduced without media playback.
- Blocking wait identified inside `libqt_plugin.dll`.

- Switching to the Threads tab in Process Explorer can affect the timing and trigger shutdown completion.
- Remaining thread can be observed with Process Explorer if switching to the Threads tab before GUI exit.

- Experimental 1-second timeout patch tested.
- Root cause of the missing semaphore signal not yet confirmed.
- Permanent source-code fix still needs investigation and validation.
