# Switcher and search

## Rows

- The current collection is in the middle. The others are above and below, smaller.
- **Quick Access** is independent of collections. It is a separate row, part of every collection or only found by a search.
- Apps that are **only in search** appear in search results, or in the collection where they have a window. They are in no other place: choosing one of the two ends the other.
- **Hidden** apps appear nowhere, not even in search. Choosing a place for a hidden app shows it again.
- Apps that are open but have **no place** have a row of their own before the first collection: *Not sorted yet*. It is only there while there is something to sort. The keys go through it like through any other row, but the switcher never opens with it, and it has neither a number nor desktops. While it is selected, a click on its title opens the settings with the bubble of these apps.
- An app without a place leads to its window, first of all to one in the collection on the screen. If it has none, it opens there. It also is a guest in the collections where it has a window.
- Apps with their **own window in each collection** open one if a collection has none. Browsers and the file manager do this unless the user turns it off.
- Apps **on all desktops** never count as misplaced. The system knows which ones they are, so there is nothing to set: on macOS it is *Assign To: All Desktops* in the Dock, on KDE Plasma *On All Desktops* in the menu of a window.
- Settings of older versions can have an app only in search and in a collection. It then appears in both until the user changes one of them.

## Colors

| Color | Meaning | Label, for example |
| --- | --- | --- |
| none | The window is where it belongs, or the app is not running. | *Desktop 2* |
| red | The app belongs to this collection, but its window is in another one. | *In Study* |
| red | In search results: the app is in another collection. | *Switch to Study* |
| green | The window is here, but the app belongs to another collection. | *From Study* |
| blue | A Quick Access app with an open window. | *Running* |

- With two collections the label names both: *In Study, Personal*. With more, it counts them: *In 3 collections*.
- A desktop that no collection uses has only its number: *On desktop 5*.
- A green app that is only in search says so: *Only in search*. One without a place is *Not sorted yet*.
- In its own row, an app without a place has no color, because no place is wrong for it. It says where its window is: *In Study* or *On desktop 5*. If choosing it opens another window, it is *Running*.
- An app with a window on all desktops is in every collection, without a color: *All desktops*. Without a place, it is only in its own row.
- An app without a window is *Not running*, on macOS also *No window*. One that is not installed any more is *Unavailable*.
- A label that does not fit into one line continues on a second one.
- Several desktops are in one label: *Desktops 1, 4 and 7*. The names of desktops and displays are in the text that appears when the pointer rests on an app.

## Look

Both apps draw the same switcher, and the [test cases](../fixtures/switcher-layout-cases.json) say how large it is.

- The number of a collection is in a gray box before its name. Beside the name of the current one are its desktops in words, *Desktops 1 and 4*, and what the user types.
- The other collections and Quick Access are smaller and only show icons and names, no labels. The color of a frame says enough there.
- A name that is too long gets up to a sixth smaller before it is cut.
- No other colors than the ones above, so that each of them stands out.
- Icons of the current collection grow and shrink with the free space, from 100% to 200% of 64 points. If the apps do not fit into one line, they continue on the next.
- Often used apps are up to 130% as large as others, rarely used ones 70%.
- The user can change both ranges or turn them off.
- The small switcher in the settings is no scaled picture, because nobody could read its text. Its icons shrink, but no text is smaller than 9 points. Other collections show only icons, and in a small window the current one does too.

## Search

- Capital letters and accents do not matter: `cafe` finds *Café Notes*.
- Results are sorted by how well they match:
  1. the name starts with the text
  2. a later word starts with it
  3. it appears anywhere in the name
  4. its letters appear in this order
- An app that is in several places appears once, preferably from the current collection.
- Search covers all collections, unless the user limits it to the current one. Choosing a result from another collection goes there.
- Apps without a place are always found. Their row and Quick Access are no collections, so a search there also covers the collection on the screen.

The [test cases](../fixtures/search-ranking-cases.json) cover the order.

## Keyboard and mouse

- The switcher stays open until the user chooses or cancels, and above all windows, also while the desktops change. Letters and digits also work while the key of the shortcut is still held.
- It gets every key as soon as it is open, even if it opens from a password field.
- The pointer selects an app only after it has moved. A resting pointer does not disturb the keyboard.
- Return or a click opens the app. Escape or a click outside closes the switcher, and the previous window has the focus again.
- While the switcher is open, a modifier key on its own does not open a menu of the system.
