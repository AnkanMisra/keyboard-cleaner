# Keyboard Cleaner

A personal Mac app for ankan-macbook. It turns the keyboard off so you can wipe it. The pointer stays on. The decision for each event is a small Rust function, so the lock does less work on the main thread.

The block ends when you click Unlock, when the timer ends (30 seconds to 5 minutes), or when you quit. Force Quit brings the keyboard back too, because the block lives only inside this app. A brief interruption from macOS does not end the wipe. The keyboard comes back on its own only if the block stays off. Nothing you press is recorded or sent anywhere.

## Open it

Spotlight: press Command-Space and type Keyboard Cleaner.

The installed app is `/Applications/Keyboard Cleaner.app`. A rebuild copies the new app there.

If macOS says it cannot be opened, right-click the app and choose Open.

## First lock

1. Choose how long: 30 seconds, 1 minute, 2 minutes, or 5 minutes.
2. Click **Lock keyboard**. You get 3 seconds to take your hands off the keys.
3. The first time, macOS asks you to allow **System & App Protection Override** (older macOS calls this Accessibility). Also allow **Input Monitoring** if the lock does not start.
4. Quit the app, open it again, and click **Lock keyboard** once more if the switch was just turned on.
5. Wipe the keys. Click **Unlock keyboard** on the panel, or click the keyboard icon in the menu bar and choose Unlock.

The trackpad and mouse keep working, including the Unlock button. The power button is not blocked.

## Rebuild

```sh
./build.sh
```

`./build.sh --no-install` builds and runs the self-test without copying the app into `/Applications`. GitHub does that on each push and pull request.

A rebuild changes the app’s signature. macOS may ask you to allow it again.
