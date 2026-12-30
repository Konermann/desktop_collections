# Collections and desktops

- A **collection** has a name, a position and one desktop for each display. It keeps its identity when it is renamed or moved.
- There are shortcuts for the previous and the next collection, for collections 1 to 10 and for restoring the current one.
- **Switching** changes the desktops of all displays. If that is not possible, the app says why. On macOS, displays that can be switched still are.
- **Restoring** shows the desktops of the current collection again after the user changed one by hand.
- Desktops stay normal desktops of the system. macOS uses its Mission Control shortcuts and Accessibility, KDE Plasma its own interface for virtual desktops.

## Desktops that follow the collections

- On the first start, each desktop becomes a collection. No desktop is added.
- A new collection takes a desktop that no other one uses. If there is none, the app adds one.
- A removed collection takes its desktop along, unless another collection uses it. The windows on it move to another desktop.
- All other desktops stay as they are, and every collection keeps the desktops it had, also those that the user chose by hand.
- The app asks before it adds or removes a desktop for the first time and remembers the answer. The user can change it in the settings. Without this, a new collection shares the desktops of another one.
- *Match Desktops* makes as many desktops as there are collections. The settings only offer it if collections share desktops or some belong to none. It asks before it removes any, and a desktop that a collection uses stays.
- The app follows displays and desktops that the user adds or removes. Nobody has to tell it.

## Settings file

- Settings stay on the computer, and only the user can read them.
- A file is replaced in one step, so an interruption cannot leave half a file.
- A damaged file is never overwritten without a copy, and the app says what happened.
- Files of older versions stay readable.
