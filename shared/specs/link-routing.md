# Links

Desktop Collections receives links and opens them in the app that fits the collection the user looks at. Web links and editor links are selected in the [welcome window](first-start.md), and only the user's *Continue* there turns them on. Each kind can be turned off separately. This gives the links back to the previous app, unless the user has chosen another one in the meantime.

## Which collection counts

The one whose desktop is visible on the display with the keyboard focus, also if the user went there without this app. If several collections share this desktop, the one chosen last wins, then the one that fits the most displays. If no collection has it, the one chosen last counts.

This is decided when the link arrives. Links that arrive together therefore stay together, even if the first one leads to another desktop.

## Which app gets a link

| Link | Target, in this order |
| --- | --- |
| Web: `http`, `https` and web pages on this computer (`file`) | 1. the browser chosen for this collection<br>2. a browser of the preferred family in this collection<br>3. another browser in this collection, if allowed<br>4. the previous default browser |
| Editor: `vscode`, `vscodium`, `cursor` | 1. the editor chosen for this collection<br>2. an editor assigned to this collection<br>3. an editor in Quick Access<br>4. the previous default editor |
| App: `desktop-collections://open/<app>` | the app with this identifier on the user's list |

- The previous default editor is the one for this scheme. If there was none, it is one of the other two schemes.
- Links to a file, a setting or a folder on a server mean the same in every editor. If the target uses another scheme, only the scheme changes, for example from `vscode:` to `cursor:`.
- All other editor links are made for one editor, for example the end of a sign-in. Editors with the scheme of the link come first then, in the same order and also if they are only installed. Without one, the scheme changes as well.
- An app link can name a collection (`collection=<identifier>`) and an address that the app should open (`url=<encoded address>`).
- If a browser or editor is open twice, for example because a tool controls one with other data, the one with the user's usual data gets the link.
- Web pages on this computer come along with web links. An app that only opened such pages, for example an editor, keeps them.

## No link gets lost

A click that does nothing looks like a broken computer. So links wait while the app starts, while the screen is locked and while another link opens. Nothing that happens in the meantime throws them away, and they open in the order in which they came.

- If the chosen app cannot open a link, the previous default app gets it. If that fails too, or the link is refused, a message says why. A second message does not replace the first.
- An app with a window for each collection gets a link in the window of its collection. If another collection is on the screen by then, the desktops change first.
- The app does not update itself while a link waits.

## What is refused

A link is data. It is never run as a command and never becomes a program, an option or an environment variable.

**Web links** are refused only if they contain control characters, have no host, are too long to pass on or name a page on another computer (`file://server/page.html`). Browsers check the rest themselves.

**Editor and app links** are refused if

- they are longer than 16 KiB, contain control or invisible formatting characters, also when encoded, or cannot be decoded,
- an app link names an app that is not on the list, a collection that does not exist, an unknown parameter or the same parameter twice,
- the address in `url=` is another `desktop-collections:` link,
- the address in `url=` uses `file`, `javascript`, `data` or `blob`, whatever the app claims to support.

**With sanitizing on** (the default), two more rules apply:

- An address in `url=` is refused if the target app has not declared its scheme.
- Only harmless editor links open right away: a file without `..`, one setting, or a folder on a server through `ssh-remote+<server>`. All others can reach an extension, which can do anything. If the user clicked such a link, the app asks first, because sign-ins arrive this way. In `url=` it is refused. This applies to all editors based on VS Code and their variants, such as `vscode-insiders`.

The [test cases](../fixtures/link-routing-cases.json) cover each rule.
