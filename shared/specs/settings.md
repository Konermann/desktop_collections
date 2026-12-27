# Settings

- The pages, sorted by how much people need them: Collections, Switcher, Desktops, Shortcuts, Links, General. Then, as *Advanced*, Activity and Diagnostics.
- The **small switcher** stays above Collections and Switcher. It shows the real apps and follows every change at once.
- Apps get their places only on the page Collections.

## Bubbles

- Every collection, Quick Access and *Only in search* is a bubble with its name, its apps and a button that adds one. Apps that run without a place are in *Not sorted yet*. A button shows and hides the bubble with the hidden apps.
- Bubbles overlap where they share apps. An app is inside exactly the bubbles that it belongs to.
- Where an app is dropped decides where it belongs:

| Dropped on | Result |
| --- | --- |
| a bubble | It moves there. With Command on the Mac or Ctrl on Linux, it also stays where it was. |
| the place where bubbles overlap | It belongs to all of them. |
| *Only in search* or *Hidden* | It is there and nowhere else. |
| free space or *Not sorted yet* | It is taken out. A hidden app gets its old places back. |
| the button for a new collection | It is in the new collection. |

- Bubbles stay where they are if something changes. Only if apps would become much smaller, or if bubbles that share an app are too far apart, some change places.
- Everything that is possible with the pointer is also possible with the keyboard and for a screen reader.
- If the system asks for less motion, nothing moves by itself, and changes appear at once.

The [test cases](../fixtures/bubble-cases.json) say where bubbles are and what a drop does.

## Options with pictures

- Each option is a question, and its answers have pictures. A picture plays while the pointer or the keyboard is on it, and the small switcher shows the same change.
- Without motion, a picture shows the result.
