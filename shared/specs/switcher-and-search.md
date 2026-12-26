# Switcher and search

## Rows

- The current collection is in the middle. The others are above and below, smaller.
- **Quick Access** is independent of collections. It is a separate row, part of every collection or hidden.
- Apps that are **only in search** appear in search results, or in the collection where they have a window. They are in no other place: choosing one of the two ends the other.
- **Hidden** apps appear nowhere, not even in search. Choosing a place for a hidden app shows it again.
- Apps with their **own window in each collection** open one if a collection has none.
- Apps **on all desktops** never count as misplaced.
- Settings of older versions can have an app only in search and in a collection. It then appears in both until the user changes one of them.

## Colors

| Color | Meaning |
| --- | --- |
| none | The window is where it belongs, or the app is not running. |
| red | The app belongs to this collection but its window is elsewhere. In search results: the app is in another collection. The label names the destination. |
| green | The window is here but the app belongs to another collection. |
| blue | A Quick Access app with an open window. |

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
