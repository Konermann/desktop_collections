# Links

Desktop Collections can receive links and open them in the app that fits the current collection. The user turns on each kind separately. Turning it off gives the links back to the previous app, unless the user has chosen another one in the meantime.

## Which app gets a link

| Link | Target, in this order |
| --- | --- |
| Web: `http`, `https` | 1. the browser chosen for this collection<br>2. a browser of the preferred family in this collection<br>3. another browser in this collection, if allowed<br>4. the previous default browser |
| Editor: `vscode`, `vscodium`, `cursor` | 1. the editor chosen for this collection<br>2. an editor assigned to this collection<br>3. an editor in Quick Access<br>4. the previous default editor |
| App: `desktop-collections://open/<app>` | the app with this identifier on the user's list |

- An editor link may go to another editor of the same family. Then only the scheme changes, for example from `vscode:` to `cursor:`.
- An app link can name a collection (`collection=<identifier>`) and an address that the app should open (`url=<encoded address>`).

## What is refused

A link is data. It is never run as a command and never becomes a program, an option or an environment variable.

**Web links** are refused only if they contain control characters, have no host or are too long to pass on. Browsers check the rest themselves, and a refused link would look like a broken click.

**Editor and app links** are refused if

- they are longer than 16 KiB, contain control or invisible formatting characters, also when encoded, or cannot be decoded,
- an app link names an app that is not on the list, a collection that does not exist, an unknown parameter or the same parameter twice,
- the address in `url=` is another `desktop-collections:` link,
- the address in `url=` uses `file`, `javascript`, `data` or `blob`, whatever the app claims to support.

**With sanitizing on** (the default), these are refused as well:

- an address in `url=` whose scheme the target app has not declared,
- editor links other than files without `..`, one setting, or a folder on a server through `ssh-remote+<server>`. This applies to all editors based on VS Code and their variants, such as `vscode-insiders`, and keeps links away from extensions, which can do anything.

The [test cases](../fixtures/link-routing-cases.json) cover each rule.
