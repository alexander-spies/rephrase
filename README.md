<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/Rephrase-Logo-Lockup-Dark.png">
    <img src="branding/Rephrase-Logo-Lockup.png" alt="Rephrase" width="400">
  </picture>
</h1>

## 1. What it does

Rephrase is a menu bar app for macOS. You select text in any app and press a shortcut. Your local Claude Code turns it into clean English and puts that in place of the selection. Rephrase never sends a message and never presses Enter.

## 2. Requirements

- macOS 15 or later and Xcode (installed at `/Applications/Xcode.app`).
- Recommended: `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`, because the Command Line Tools on this Mac are broken. The Makefile sets `DEVELOPER_DIR` itself and works without it.
- Claude Code is installed and logged in with the team account (start `claude`, then run `/login`). Rephrase only runs a `claude` that Anthropic signed, such as the Homebrew cask (`brew install --cask claude-code`).

## 3. Create a signing certificate (once)

With a fixed certificate, the Accessibility permission survives rebuilds.

1. Open Keychain Access → menu “Keychain Access” → Certificate Assistant → Create a Certificate…
2. Name: `Rephrase Local Signing`
3. Identity Type: “Self Signed Root”
4. Certificate Type: “Code Signing”
5. Create.

macOS marks the certificate as not trusted. Signing with it should work anyway, and the build script finds it regardless. Without a certificate the script signs ad hoc and prints a loud warning, because then you have to grant Accessibility permission again after every build. To sign with a different identity, set the environment variable `REPHRASE_SIGN_IDENTITY`.

## 4. Build and install

```sh
make install
```

This builds `build/Rephrase.app`, signs it, quits a running instance, copies the app to `~/Applications/Rephrase.app` and launches it. To only build and sign, run `make app`.

The first time you sign with the new certificate, macOS may ask whether `codesign` can use the key in your keychain. Enter the keychain password (usually your login password) and choose “Always Allow”. Otherwise the prompt comes back on every build.

## 5. First launch

- Grant Accessibility permission (menu → Allow Accessibility…) and switch Rephrase on in System Settings. Until you do, Rephrase reminds you at launch.
- Allow clipboard access. macOS asks once when Rephrase starts. After that, choose “Always Allow” for Rephrase in System Settings → Privacy & Security. If you don't, macOS may ask again when you press the shortcut, or Rephrase gives up without touching the clipboard.
- Allow notifications. Rephrase reports problems that way.
- Optional: turn on “Launch at Login” in the menu.

## 6. Usage

1. Select text.
2. Press `⌃⌥K`. A small panel next to the mouse pointer shows that Rephrase is working and displays any notices. The menu bar icon pulses in the meantime. When it's done, the English text sits where your selection was.

If other menu bar icons hide the Rephrase icon, ⌘-drag it to the right, or hide some of the other icons in System Settings → Menu Bar (macOS 26 and later). You'll want the menu for “Copy Last Result”.

Menu items:

- Copy Last Original
- Copy Last Result
- Edit Prompt…
- Edit Style Examples…
- Edit Settings…
- Show Folder in Finder
- Allow Accessibility… (only shown while the permission is missing)
- Launch at Login
- Shortcut: ⌃⌥K (display only)
- Quit Rephrase

Mentions: replacing the text turns a mention into plain text. So rephrase first, then add the mention.

## 7. Customizing

Everything lives in `~/Library/Application Support/Rephrase/`. Rephrase never overwrites files that already exist.

- `prompt.md`: the system prompt.
- `examples.md`: style examples.
- `config.json`: settings, every field optional.

| Field | Meaning | Default |
| --- | --- | --- |
| `claudePath` | Path to `claude`. If set, Rephrase uses only this path; if unset, it looks in the usual places | not set |
| `model` | Claude model | `sonnet` |
| `timeoutSeconds` | Time limit per rephrase, in seconds (above 0, at most 600) | `30` |
| `hotkey` | Keyboard shortcut | `ctrl+option+k` |

For `hotkey`, the modifiers are `ctrl`/`control`, `opt`/`option`/`alt`, `cmd`/`command` and `shift`, and you need at least one besides `shift`. `cmd+c` and `cmd+v` are taken, because Rephrase sends them itself. Keys are `a`–`z`, `0`–`9` and `space`. Example: `cmd+shift+space`.

Changes to `config.json` take effect after you restart Rephrase. `prompt.md` and `examples.md` apply from the next rephrase on. An invalid field in `config.json` falls back to its default, and the other fields keep their values. If the file isn't valid JSON or doesn't contain a JSON object, every field uses its default.

## 8. Troubleshooting

| Message | Fix |
| --- | --- |
| Rephrase needs Accessibility permission. Menu → Allow Accessibility… | Choose the menu item and switch Rephrase on under System Settings → Privacy & Security → Accessibility. Ad hoc signed builds need this again after every build. |
| Rephrase needs permanent clipboard access. In System Settings → Privacy & Security, choose “Always Allow” for Rephrase. | Do just that. If Rephrase isn't listed there, restart it and answer the macOS prompt. After that it shows up in the list. |
| Rephrase can't save what's on the clipboard, so it left it alone. Copy some text, then try again. | The clipboard holds data its app can no longer deliver, for example because that app quit. Copy anything, then rephrase again. |
| No text selected. | Select some text, then press the shortcut. |
| Claude Code not found. Set its path as claudePath in config.json. | Run `which claude` in Terminal, put the path into `config.json` as `claudePath` and restart Rephrase. |
| … isn't Claude Code signed by Anthropic, so Rephrase won't run it. | Install Claude Code from Anthropic, e.g. `brew install --cask claude-code`, and point `claudePath` at it or remove `claudePath`. If you didn't change anything, something replaced that file: find out what before you continue. |
| Claude Code is not logged in. Start claude in Terminal and run /login. | Do just that. |
| Claude didn't answer in time. Your text is unchanged. | Try again, or raise `timeoutSeconds` in `config.json`. |
| Claude returned no text. Your text is unchanged. | Try again. If that doesn't help, check the prompt. |
| Rephrasing failed: … | The message names the cause. Running `claude` in Terminal usually tells you more. |
| Window changed, nothing pasted. The result is in the menu under “Copy Last Result”. | Menu → Copy Last Result, then paste it yourself. |
| The mention is plain text now. Please add it again. | Type the mention again in that spot. |
| Formatting was lost. | Reapply the formatting in the target field. |
| config.json: … Invalid settings fall back to their defaults. | Fix the field the message names in `config.json`, then restart Rephrase. |
| That shortcut is already taken. Set a different one in config.json and restart Rephrase. | Enter a free shortcut under `hotkey`. |
| Couldn't create the support folder. Rephrase is using the built-in prompt and default settings. | Check the permissions on `~/Library/Application Support/`, then restart Rephrase. |
| Couldn't change “Launch at Login”: … | The message names the cause. Rephrase should run from `~/Applications` or `/Applications` (`make install` puts it in `~/Applications`). If it does, check System Settings → General → Login Items & Extensions. |
