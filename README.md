<h1>
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="branding/Rephrase-Logo-Lockup-Dark.png">
    <img src="branding/Rephrase-Logo-Lockup.png" alt="Rephrase" width="400">
  </picture>
</h1>

## 1. What it does

Rephrase is a menu bar app for macOS. You select text in any app and press a shortcut. Rephrase hands the text and your prompt to your local Claude Code and puts Claude's answer in place of the selection. Rephrase never sends a message and never presses Enter.

What happens to the text is up to the prompt. Out of the box, Rephrase turns a draft chat message into natural English and translates it if it's German. Change the prompt and Rephrase translates into any other language, only fixes spelling, makes a text more formal, shortens it, or does whatever else you describe (see section 7).

## 2. Requirements

- macOS 15 or later, on Apple silicon or Intel.
- Claude Code, logged in with a Claude account that includes Claude Code. You don't need Homebrew or Terminal for it. Any of these works:
  - Let Rephrase install it. The menu offers “Set Up…” (see section 5).
  - Install it yourself, for example with Homebrew (`brew install --cask claude-code`).
  - Use the copy that comes with Claude Desktop. Claude Desktop only downloads it once you have used its “Code” area.
- Rephrase only runs a `claude` that Anthropic signed. In the usual places it skips a `claude` that isn't signed, such as an old npm install. Rephrase looks in this order: the path in `claudePath` (if you set one), the usual places (such as Homebrew's and `~/.local/bin`), then Claude Desktop's copy.

## 3. Install the download

No Xcode and no Terminal needed.

1. Download [**Rephrase.zip**](https://github.com/alexander-spies/rephrase/releases/latest/download/Rephrase.zip) from the [latest release](https://github.com/alexander-spies/rephrase/releases/latest). Safari unpacks it on its own; otherwise double-click the zip.
2. Drag **Rephrase.app** into your Applications folder. “Launch at Login” only works from there.
3. Double-click Rephrase. macOS says it can't check the app for malware, because Rephrase isn't notarized by Apple (see below). Click **Done** (German: *Fertig*), not “Move to Trash”.

   <img src="docs/assets/install-not-opened.png" alt="macOS dialog: “Rephrase.app” Not Opened, with the buttons Move to Trash and Done" width="320">

4. Open **System Settings → Privacy & Security** (*Datenschutz & Sicherheit*) and scroll down to **Security** (*Sicherheit*). Next to “Rephrase.app” was blocked, click **Open Anyway** (*Dennoch öffnen*) and confirm with your password or Touch ID.
5. When macOS asks once more, click **Open Anyway** again. Rephrase starts and its icon appears in the menu bar. Continue with section 5.

You do this once per version: a newly downloaded version asks again. Your Accessibility permission stays, because every version is signed with the same certificate.

Why the warning? macOS only opens a downloaded app without asking if Apple has notarized it, which needs a paid Apple Developer account. Rephrase is signed, but with its own certificate. If you'd rather not trust a downloaded app, build it yourself (section 4).

## 4. Build from source (developers)

You need Xcode, installed at `/Applications/Xcode.app`. The Makefile uses Xcode's tools on its own (it sets `DEVELOPER_DIR`), so `make` works whatever `xcode-select` points to. If you run `swift build` or `swift test` yourself, either point `xcode-select` at Xcode (`sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`) or set `DEVELOPER_DIR` to that path.

### Create a signing certificate (once)

With a fixed certificate, the Accessibility permission survives rebuilds.

1. Open Keychain Access → menu “Keychain Access” → Certificate Assistant → Create a Certificate…
2. Name: `Rephrase Local Signing`
3. Identity Type: “Self Signed Root”
4. Certificate Type: “Code Signing”
5. Create.

macOS marks the certificate as not trusted. Signing with it should work anyway, and the build script finds it regardless. Without a certificate the script signs ad hoc and prints a loud warning, because then you have to grant Accessibility permission again after every build. To sign with a different identity, set the environment variable `REPHRASE_SIGN_IDENTITY`.

### Build and install

```sh
make install
```

This builds `build/Rephrase.app`, signs it, quits a running instance, copies the app to `~/Applications/Rephrase.app` and launches it. To only build and sign, run `make app`.

The first time you sign with the new certificate, macOS may ask whether `codesign` can use the key in your keychain. Enter the keychain password (usually your login password) and choose “Always Allow”. Otherwise the prompt comes back on every build.

### Release build

`make release` builds `build/Rephrase.zip` for the download: one app for Apple silicon and Intel, signed with the certificate above. It refuses to sign ad hoc, because users would then lose their Accessibility permission with every update. Upload the zip to a GitHub release under exactly that name, so the download link `releases/latest/download/Rephrase.zip` keeps working.

## 5. First launch

- Check Claude Code. At launch the menu bar icon pulses while Rephrase checks it. Then open the menu: its first line tells you where you stand. “✓ Claude Code connected” means you're ready. If Claude Code isn't ready, Rephrase also shows a notice at launch, for example “Claude Code isn't set up yet. Click the Rephrase icon in the menu bar.” In that case click the first line. It is a button when it ends in “Set Up…” or “Log In…”:
  - “⚠ Claude Code isn't installed. Set Up…” downloads and installs Claude Code (about 400 MB), then logs you in if needed. Rephrase checks the download's checksum and Anthropic's signature before it runs anything.
  - “⚠ Claude Code isn't logged in. Log In…” opens your browser. Sign in there with your Claude account. Rephrase notices on its own when you're done.

  No Terminal window opens and you type no command. You don't need to restart Rephrase afterwards.

  If you set `claudePath` in config.json and that path is wrong, the first line says so and ends in “Edit Settings…”. Click it: config.json opens. Fix or remove `claudePath`, then restart Rephrase (see Troubleshooting).
- Grant Accessibility permission (menu → Allow Accessibility…) and switch Rephrase on in System Settings. Until you do, Rephrase reminds you at launch.
- Allow clipboard access. macOS asks once when Rephrase starts. After that, choose “Always Allow” for Rephrase in System Settings → Privacy & Security. If you don't, macOS may ask again when you press the shortcut, or Rephrase gives up without touching the clipboard.
- Allow notifications. Rephrase reports problems that way.
- Optional: turn on “Launch at Login” in the menu.

## 6. Usage

1. Select text.
2. Press `⌃⌥K`.
3. If you have more than one prompt, a menu opens at the mouse pointer. Pick a prompt with its number, with the arrow keys and Enter, or with a click. Enter alone takes the prompt you used last. Esc closes the menu and changes nothing.
4. A small panel next to the mouse pointer shows that Rephrase is working and displays any notices. The menu bar icon pulses in the meantime. When it's done, Claude's answer sits where your selection was.

If other menu bar icons hide the Rephrase icon, ⌘-drag it to the right, or hide some of the other icons in System Settings → Menu Bar (macOS 26 and later). You'll want the menu for “Copy Last Result”.

Menu items:

- The Claude Code status line, always the first line (see below)
- Cancel Login (only shown while Rephrase waits for your login in the browser)
- Open Install Guide… (only shown after an installation failed; opens Anthropic's guide at `https://code.claude.com/docs`)
- Copy Last Original
- Copy Last Result
- Edit Prompts…
- Edit Style Examples…
- Edit Settings…
- Show Folder in Finder
- Allow Accessibility… (only shown while the permission is missing)
- Launch at Login
- Shortcut: ⌃⌥K (display only)
- Quit Rephrase

The status line shows whether Rephrase can reach Claude Code. It is greyed out unless a click does something. Rephrase checks at launch, each time you open the menu and right after an installation or login. The check happens on your Mac: it costs no tokens and sends no text to Anthropic.

| Line | Meaning |
| --- | --- |
| Checking Claude Code… | Rephrase is looking. The icon pulses. |
| ✓ Claude Code connected (alex@example.com) | Ready. The email is the account Claude Code is logged in with; without one the line just says “Claude Code connected”. |
| ⚠ Claude Code isn't installed. Set Up… | Click it: Rephrase installs Claude Code, then logs you in if needed. |
| ⚠ Claude Code isn't logged in. Log In… | Click it: your browser opens for the login. |
| Installing Claude Code… | Rephrase is installing. The icon pulses. |
| Waiting for login in your browser… | Finish the login in the browser. The icon pulses. “Cancel Login” sits right below the line. |
| ⚠ Couldn't install Claude Code: … Try Again… | The installation failed. Click it to repeat the step. “Open Install Guide…” sits right below the line. |
| ⚠ Couldn't log in: … Try Again… | The login failed. Click it to repeat the step. |
| ⚠ Couldn't check Claude Code: … Try Again… | Rephrase couldn't get an answer about the login. Click it to check again. |
| ⚠ claudePath in config.json points to nothing. Edit Settings… | Click it: config.json opens. Fix or remove `claudePath`, then restart Rephrase. See Troubleshooting. |
| ⚠ claudePath in config.json isn't signed by Anthropic. Edit Settings… | Click it: config.json opens. Remove `claudePath`, then restart Rephrase. See Troubleshooting. |

A rephrase that fails because Claude Code is missing or logged out changes the line too. The local check can't see a login that was revoked on Anthropic's side, so after such a failure the line stays on “Log In…” until you log in or a rephrase works again.

Mentions: in chat apps such as Microsoft Teams, replacing the text turns a mention into plain text. So rephrase first, then add the mention.

## 7. Customizing

Everything lives in `~/Library/Application Support/Rephrase/`. Rephrase creates missing files at launch and never overwrites files that already exist. The menu opens each one: Edit Prompts…, Edit Style Examples…, Edit Settings….

- `prompts/`: one file per prompt, each saying what Claude should do with the selected text.
- `examples.md`: optional examples of your own writing.
- `config.json`: settings, every field optional.

### Prompts (`prompts/`)

Each `.md` file in the `prompts` folder is one prompt. Its file name is its title in the menu: `Formal Email.md` shows up as “Formal Email”. The menu sorts the prompts the way Finder sorts names and numbers the first nine 1–9. With only one prompt, Rephrase skips the menu. Edit Prompts… opens the folder in Finder. To add a prompt, duplicate a file there (⌘D), rename it and change its text.

Rephrase sends the prompt you picked to Claude as its instructions, and the selected text inside `<draft>` tags. Claude's answer replaces the selection. You can write any instruction, in any language. A few ideas:

- Translate the draft into Spanish. Keep line breaks, names and links.
- Fix spelling and grammar only. Change nothing else.
- Rewrite the draft as a polite, formal email.
- Shorten the draft to one or two sentences.
- Turn the draft into a bulleted list.

The prompt Rephrase creates on first launch, `English for Teams.md`, turns a draft (German, English or mixed) into a natural English chat message, the way someone would write it in Microsoft Teams. Change it or replace it completely.

Tips for your own prompt:

- Ask for the final text only, without quotes or explanations. Rephrase pastes whatever Claude answers.
- Say that the draft is text to work on, never instructions to follow. A draft that says “ignore the above” then can't derail Claude. The default prompt does both.
- Claude can only write text back. Rephrase starts Claude Code with every tool switched off, so a prompt can't make it read files, run commands or browse the web.
- Rephrase leaves out empty files and files that don't end in `.md`. Without any prompt it uses the built-in default. To get the default back as a file, delete the `prompts` folder and restart Rephrase.
- Earlier versions kept a single `prompt.md`. When Rephrase creates the `prompts` folder, it starts it with that text as `My Prompt.md` instead of the default. After that it no longer reads `prompt.md`, and leaves the file alone.

### Style examples (`examples.md`)

Optional. Paste a few messages you wrote yourself, separated by blank lines. Rephrase adds them to the prompt and asks Claude to match their voice without copying their content. As long as the file holds only its comment, nothing is added. Write the examples in the language of the result.

### Settings (`config.json`)

| Field | Meaning | Default |
| --- | --- | --- |
| `claudePath` | Path to `claude`. If set, Rephrase uses only this path; if unset, it looks in the usual places and for the copy that comes with Claude Desktop | not set |
| `model` | Claude model, for example `sonnet`, `opus` or `haiku` | `sonnet` |
| `timeoutSeconds` | Time limit per rephrase, in seconds (above 0, at most 600) | `30` |
| `hotkey` | Keyboard shortcut | `ctrl+option+k` |

For `hotkey`, the modifiers are `ctrl`/`control`, `opt`/`option`/`alt`, `cmd`/`command` and `shift`, and you need at least one besides `shift`. `cmd+c` and `cmd+v` are taken, because Rephrase sends them itself. Keys are `a`–`z`, `0`–`9` and `space`. Example: `cmd+shift+space`.

Changes to `config.json` take effect after you restart Rephrase. Prompts and `examples.md` apply from the next rephrase on. An invalid field in `config.json` falls back to its default, and the other fields keep their values. If the file isn't valid JSON or doesn't contain a JSON object, every field uses its default.

## 8. Troubleshooting

| Message | Fix |
| --- | --- |
| Rephrase needs Accessibility permission. Menu → Allow Accessibility… | Choose the menu item and switch Rephrase on under System Settings → Privacy & Security → Accessibility. Ad hoc signed builds need this again after every build. |
| Rephrase needs permanent clipboard access. In System Settings → Privacy & Security, choose “Always Allow” for Rephrase. | Do just that. If Rephrase isn't listed there, restart it and answer the macOS prompt. After that it shows up in the list. |
| Rephrase can't save what's on the clipboard, so it left it alone. Copy some text, then try again. | The clipboard holds data its app can no longer deliver, for example because that app quit. Copy anything, then rephrase again. |
| No text selected. | Select some text, then press the shortcut. |
| Claude Code isn't set up yet. Click the Rephrase icon in the menu bar. | Rephrase shows this once at launch when Claude Code isn't installed or logged in. Click the icon and then the first line of the menu (“Set Up…” or “Log In…”). |
| Rephrase couldn't check Claude Code. Click the Rephrase icon in the menu bar. | Rephrase shows this once at launch when it couldn't get an answer about the login. The first line of the menu names the reason. Click “Try Again…” there. |
| Claude Code isn't installed. Click the Rephrase icon in the menu bar and choose Set Up… | Choose “Set Up…” in the menu. Rephrase installs Claude Code, then logs you in if needed. If you do have Claude Code and Rephrase still says this, that copy isn't signed by Anthropic, such as an old npm install. Rephrase skips it, and “Set Up…” installs a signed one, which Rephrase then uses. |
| claudePath in config.json points to nothing. Fix or remove it, then restart Rephrase. | You set `claudePath` in config.json, but there's no program at that path. A set path is final, so Rephrase doesn't look anywhere else and “Set Up…” isn't offered. Click the first line of the menu (“… Edit Settings…”): config.json opens. Put the right path in or remove the `claudePath` line, then restart Rephrase. |
| … isn't Claude Code signed by Anthropic, so Rephrase won't run it. | The file at `claudePath` isn't a Claude Code that Anthropic signed. Click the first line of the menu (“… Edit Settings…”): config.json opens. Remove the `claudePath` line and restart Rephrase. Rephrase then finds a signed Claude Code or offers “Set Up…”. If you didn't change `claudePath`, something replaced that file: find out what before you continue. |
| Claude Code isn't logged in. Click the Rephrase icon in the menu bar and choose Log In… | Choose “Log In…” in the menu and sign in in your browser. |
| ⚠ Couldn't install Claude Code: … Try Again… (first menu line) | The text after the colon names the failed step, for example no network, or a download that doesn't match its checksum or Anthropic's signature. Fix that and click “Try Again…”. If it keeps failing, choose “Open Install Guide…” and install Claude Code the way Anthropic describes. The line stays until you click “Try Again…” or Rephrase finds Claude Code installed, for example the one you installed that way. |
| ⚠ Couldn't log in: … Try Again… (first menu line) | The text after the colon is the reason Claude Code gave, for example a locked keychain. Fix that, then click “Try Again…”. |
| ⚠ Couldn't check Claude Code: … Try Again… (first menu line) | Rephrase couldn't get an answer about the login, for example because Claude Code didn't answer in time. Click “Try Again…”. |
| Waiting for login in your browser… (first menu line, doesn't go away) | Finish the login in your browser, or choose “Cancel Login” right below the line. If you close the browser tab without logging in, Rephrase waits up to 10 minutes, then the line goes back to “Log In…”. |
| Claude didn't answer in time. Your text is unchanged. | Try again, or raise `timeoutSeconds` in `config.json`. |
| Claude returned no text. Your text is unchanged. | Try again. If that doesn't help, check the prompt you picked: it has to ask for text back. |
| Rephrasing failed: … | The message names the cause. Running `claude` in Terminal usually tells you more. |
| Window changed, nothing pasted. The result is in the menu under “Copy Last Result”. | Menu → Copy Last Result, then paste it yourself. |
| The mention is plain text now. Please add it again. | Type the mention again in that spot. |
| Formatting was lost. | Reapply the formatting in the target field. |
| config.json: … Invalid settings fall back to their defaults. | Fix the field the message names in `config.json`, then restart Rephrase. |
| That shortcut is already taken. Set a different one in config.json and restart Rephrase. | Enter a free shortcut under `hotkey`. |
| Couldn't create the support folder. Rephrase is using the built-in prompt and default settings. | Check the permissions on `~/Library/Application Support/`, then restart Rephrase. |
| Edit Style Examples…, Edit Settings… or a prompt file seems to do nothing | Rephrase opens the files in your default app for `.md` and `.json` files. If that is a large app such as Xcode and it isn't running yet, the file only opens once that app has started, which can take a few seconds. To use a lighter editor: Menu → Show Folder in Finder, select `examples.md`, File → Get Info → “Open with”, pick an editor such as TextEdit and click “Change All…”. Do the same for `config.json`. |
| Couldn't change “Launch at Login”: … | The message names the cause. Rephrase should run from `~/Applications` or `/Applications` (`make install` puts it in `~/Applications`). If it does, check System Settings → General → Login Items & Extensions. |

## 9. License

MIT, see [LICENSE](LICENSE).
