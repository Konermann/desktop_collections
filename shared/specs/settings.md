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
- A bubble that somebody drags follows the pointer. The others make room, change places with it if there is no other way, and come back as soon as there is room again. A thrown bubble goes on a bit in its direction.
- From then on, somebody has **chosen the places** of all visible bubbles, *Not sorted yet* included. They are saved as parts of the area, together with the size of the apps, so the page looks the same the next time and in windows of other sizes. Bubbles only leave these places if they need more room. *Arrange Automatically* and undo bring back exactly the former arrangement.
- A new bubble looks for a gap between the others, and only pushes them aside if there is none.
- Moving bubbles never changes the order of the collections, because shortcuts and desktops depend on it. *Move Up* and *Move Down* do.
- Undo takes back each change of apps and bubbles, the last one first, and redo does it again. Neither brings back a forgotten app or a removed collection.
- Bubbles swing like soft glass: a fast pointer takes them along a bit, a slow one does not. They push each other away, stretch in the direction in which they move, and pull the bubbles along that they share apps with. Two that change places go around each other. The light on their edges comes from the upper left and follows the pointer.
- Everything that is possible with the pointer is also possible with the keyboard and for a screen reader. The arrow keys reach every name, button and app. With Option on the Mac or Alt on Linux, they move a bubble. The line below the switcher says what the keys do.
- If the system asks for less motion, nothing moves by itself, and changes appear at once.

The [test cases](../fixtures/bubble-cases.json) say where bubbles are, how they move and what a drop does.

## What cannot be undone

- A button for something that nobody can bring back has red text, and is red all over under the pointer. On a page it stands in a box with a red border, *Danger zone*, away from the other options. A menu entry is red too.
- Such a button never acts at once. Its question lists what goes and what stays, and its red answer names what happens.
- Return alone never deletes anything, and Escape always cancels. Only the factory reset needs a typed word.
- An empty collection that takes no desktop along goes without a question, because nothing is lost.

## Shortcuts

- A drawn keyboard stays above the list. It has the letters of the chosen layout and the shape of the keyboard: ANSI, ISO or JIS, from Apple or for a PC. The Mac app takes the shape from the last pressed key, so it follows every keyboard. Linux does not tell the shape. The app guesses it from the model in the KDE settings, the layout and connected Apple keyboards, and corrects itself when somebody presses a key that only another shape has.
- The keys of all shortcuts that work everywhere are marked. A shortcut under the pointer lights up its keys. A key under the pointer lights up the shortcuts that it belongs to, in the list as well.
- Held keys light up everything that they are the beginning of. They count more than the pointer.
- A line below says what the lit keys do.
- While somebody chooses new keys, the taken ones stay marked.

## Following the pointer

- One soft light in the accent color follows the pointer above all boxes, cards, buttons and drawn keys. Edges shine where the pointer comes close. In the danger zone, the light is red.
- What can be clicked and the content of rows lean toward the pointer by 2 or 3 points at most, and swing back. Text stays sharp and easy to read.
- The highlight of a row slides on to the next one in the same box. Buttons sink a little while they are pressed.
- A new page glides in from the side where it is in the list of pages.
- If the system asks for less motion, nothing leans or slides. The light stays, because it only goes where the pointer goes.
- At rest, nothing is drawn. While the pointer moves, only the light and what it lights up are drawn again, not the page.

## Options with pictures

- Each option is a question, and its answers have pictures. A picture plays while the pointer or the keyboard is on it, and the small switcher shows the same change.
- Without motion, a picture shows the result.
