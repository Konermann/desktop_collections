# Switcher and search

## Rows

- The current collection is in the middle. The others are above and below, smaller.
- **Quick Access** is independent of collections. It is a separate row, part of every collection or hidden.
- Apps that are **only in search** appear in search results, or in the collection where they have a window. They are in no other place: choosing one of the two ends the other.
- **Hidden** apps appear nowhere, not even in search. Choosing a place for a hidden app shows it again.
- Apps with their **own window in each collection** open one if a collection has none. Browsers and the file manager do this unless the user turns it off.
- Apps **on all desktops** never count as misplaced. The system knows which ones they are, so there is nothing to set: on macOS it is *Assign To: All Desktops* in the Dock, on KDE Plasma *On All Desktops* in the menu of a window.
- Settings of older versions can have an app only in search and in a collection. It then appears in both until the user changes one of them.

## Colors

| Color | Meaning | Label, for example |
| --- | --- | --- |
| none | The window is where it belongs, or the app is not running. | *M1 D2*, the display and the desktop |
| red | The app belongs to this collection, but its window is in another one. | *In Study* |
| red | In search results: the app is in another collection. | *Switch to Study* |
| green | The window is here, but the app belongs to another collection. | *From Study* |
| blue | A Quick Access app with an open window. | *Running* |

- With two collections the label names both: *In Study, Personal*. With more, it counts them: *In 3 collections*.
- A desktop that no collection uses has only its number: *On desktop 5*.
- A green app without any collection is *Unassigned*, or *Only in search* if the user has chosen that.
- An app with a window on all desktops is in every collection, without a color: *All desktops*.
- An app without a window is *Not running*, on macOS also *No window*. One that is not installed any more is *Unavailable*.
- A label that does not fit into one line continues on a second one.
- The exact desktops are in the text that appears when the pointer rests on an app.

## Look

Both apps draw the same switcher, and the [test cases](../fixtures/switcher-layout-cases.json) say how large it is.

- Icons of the current collection grow and shrink with the free space, from 100% to 200% of 64 points. If the apps do not fit into one line, they continue on the next.
- Often used apps are up to 130% as large as others, rarely used ones 70%.
- The user can change both ranges or turn them off.

## Search

- Capital letters and accents do not matter: `cafe` finds *Café Notes*.
- Results are sorted by how well they match:
  1. the name starts with the text
  2. a later word starts with it
  3. it appears anywhere in the name
  4. its letters appear in this order
- An app that is in several places appears once, preferably from the current collection.
- Search covers all collections, unless the user limits it to the current one. Choosing a result from another collection goes there.

The [test cases](../fixtures/search-ranking-cases.json) cover the order.

## Keyboard and mouse

- The switcher stays open until the user chooses or cancels. Letters and digits also work while the key of the shortcut is still held.
- The pointer selects an app only after it has moved. A resting pointer does not disturb the keyboard.
- Return or a click opens the app. Escape or a click outside closes the switcher, and the previous window has the focus again.
- While the switcher is open, a modifier key on its own does not open a menu of the system.
