# SimbaExpress

A compact take on [Simba](https://github.com/Villavu/Simba) 2.0: find colours, images and text on the
screen, move the mouse, press the keys. Scripts are written in
[Express](https://github.com/slackydev/Express), or in the Pascal that Simba scripts use, and are
compiled to machine code inside the program. It runs on Windows and Linux, 64 bits.

![The editor](docs/editor.png)

```pascal
var tpa := Target.FindColor($2020E0, 10)
for var group in tpa.Cluster(5).SortBySize(True) do
  print group.Len(), group.Bounds()
```

## What is in it

- **Library**: colours in seven spaces, colour and image finding, OpenCV style template matching,
  `TSingleMatrix` and its FFT, points, boxes, quads, polygons, images with drawing, pixel font OCR,
  windows, mouse and keyboard. All of it is in `library/simba`, and can be read there.
- **Editor**: errors while you type, completion, hints, go to declaration, search in all files. The
  explorer lists every file a script uses, and shows a function as a whole in the language it was
  written in. A double click opens the source.
  Every panel and every script can pop out into a window of its own, with the button at the end of its tabs, and back in.
- **Target**: hold the Target button and drag it over a window. A frame shows what will be picked.
- **Colours**: auto colour aid (ACA), F7. Click on colours and it finds the space, the multipliers and the tolerance.
  The wheel zooms, a drag moves the picture, and a drag with Shift takes all colours of an area.

| | |
|---|---|
| F9, Ctrl+F9, Ctrl+F2 | run, pause, stop |
| F12, Alt+F12 | go to a declaration, show all of it |
| Ctrl+Space | complete (it opens by itself after a dot, and for the values of a parameter) |
| Ctrl+, | settings: completion, the editor, and hue, saturation and light of the UI and the highlighter |
| Ctrl+P, Ctrl+T | go to a file, go to a name |
| Ctrl+Shift+F | find in files |

`SimbaExpress --run script.xpr` runs a script without the editor.

## Flowcharts

For who does not write scripts. **New flowchart** (Ctrl+Shift+N, or `SimbaExpress --flow`) opens the editor:
press Record, do the work once or a few times, press F8, and there is a chart of it.

![A recorded flowchart](docs/flowchart.png)

- **It looks for things, and not for places.** A step knows the thing it clicks by how it looks, by its colour or
  by its text, and it is found when the window has moved, or the page has another size.
- **It knows one from another.** The X of a window is red when the mouse is on it, so its picture is the one from before the
  mouse came. Of many that look the same it takes the one that has the same things around it, in the same line and window.
- **Find an object** is for games, where nothing looks the same twice. Drag a box around the object: its colours are
  filled in, and so are the ranges for the TPA size, the short and the long side, the density and the ratio of the sides.
  Each has a checkbox and can be changed, and the picture shows at once what is found, what is rejected and why. More samples
  of the object, also from new pictures of the screen, fit all numbers to all of them. A nearby object, such as a flag, sets the
  radius to search in, or is checked for after the object was found. In a script that is `LearnObject(..)` of `simba/objects.xpr`.
- **What was done over and over is a loop.** Texts that were another each time become its list. For work that
  repeats, record it two or three times: that also shows what stays the same.
  The rounds need not be the same: a step that some of them do not have is asked for, and what was done only once is left out.
  If something looked another way in some rounds, you are asked if it is the same thing: a step can have several looks.
- **Make loop** does it by hand: select the steps of all rounds. It shows what one round is, and where they differ you
  say if a step is done in each round, every second or third one, only if its thing is there, or not at all.
- **It keeps to its target.** Choose a window at the top, or have one chosen in Simba: only that window, with its menus and
  dialogs, is looked at, clicked in and recorded.
- **It waits for what happens, and not for a time.** The recorder sees what a click changes, how late and for how long, and
  adds "Wait for a change" or "Wait until it is done" where it matters. Nothing is clicked while it still slides in.
- **It has your pace.** The pauses between the steps and the way the mouse goes are yours. A pause has a least, a usual and
  a most when there was more than one round, and a break in one of them does not count. Start can turn the pauses off.
- **Games.** Say when you start to record that things move there. Colours are looked for then, and what shows up at
  the mouse tells the right thing from another one of the same colour. It is found by comparing the clicks, so
  record at least two on the same kind of thing. The shades of all rounds become one colour, and where on the thing you
  click is learned from them too. The shape counts as well: how much of it is filled, and the short and
  the long side of the smallest box around it, however it is turned.
- **You say what each click is.** The recorder guesses, and keeps the others as well. When you stop, a window shows for each
  click what is found by the colour of the object, by its picture, or at that place, and which texts were written about it.
  Pick what is right, or correct the text. The same choice is in the step later on.
- **It learns where to read.** While you record it reads what is new on the screen as the mouse moves. A place that says
  something else each time gets a green frame, and what it says is in the bar at the top. The bold letters with a shadow of
  old-school games are known already (`library/simba/gamefont.xpr`), so there a step knows by itself that it has to see
  "Mine Rocks" before it clicks.
- **When it cannot go on, it asks.** Show it what to do, and that is in the chart from then on. "Whenever this shows
  up" does the same for a popup that can come at any time.
- **Objects.** What was recorded by its colour is in a list of objects, and others can be added from the screen. They
  have names, and steps are about "Tree" and not about a colour of their own: change the tree once, and all steps know it.
  One object is Myself, who or what you steer. "Wait until it is done" can go along with it, and a step can take what is
  nearest to it.
- **For each.** A box with steps in it, that are done with one thing after the other. The first ones are filters: find a
  colour, cluster, erode, grow, size, shape, distance, one colour with or without another one, whole objects by their edges.
  "Get next" takes what is left one by one, and what follows can click, ask what the mouse is on, and break. What a step
  turns down means the next one, and none left is a way out of its own. Just before the click the thing is looked for again,
  near to where it was. After "Erode" you say what becomes of the pieces: cluster again, or only the largest. The size can be
  in % of how large the thing usually is.
- **See what it finds** shows the screen with what each step leaves, in green, and what was turned down, in red with the
  reason. Click a thing that is right and say that this is the size.
- **Groups** are steps with a name that are used as one step, as functions are. Select them (Shift and click) and press
  Ctrl+G. You tick what of it can be changed where it is used, such as the colour or how much is taken off. A group can have
  others in it, and a loop in a loop is one in a group. A click can be on "What a group finds" without any loop.

  ![What the steps of a For each find](docs/filters.png)

- **Libraries.** Steps (Ctrl+K), whole charts, objects and groups can be kept in a library such as "myGame", and other charts are
  made from them without recording anything. Steps are copied. An object or a group stays the same in all charts that use it. A
  library is a folder in `libraries`, next to the settings, that can be given to others.
- **Everything can be changed**: the wires, the fields, the pictures. Pull either end of a wire to another box, or select two
  boxes and connect them from the menu of the right button. A picture can be reframed, and a text that was read wrong can
  be corrected, or looked for in a part of the line only. A "Logic" step holds a few lines in words, for what boxes are clumsy at:

  ```
  add 1 to count
  if count is more than 2 and name contains "test"
    say "that was the last one"
  otherwise
    answer yes
  ```

- **Text**: pixel fonts are read without a mistake (`TPixelOCR`) once they were shown and spelled out. Smooth fonts
  are compared with letters that are known, which is good for normal sizes, and poor below 10 pixels.

| | |
|---|---|
| `--run work.flow` | runs a chart without the editor |
| `--run work.flow --record` | records until F8. `--game`: things move there |
| `--target=N`, `--window=Title` | only this window is looked at and recorded |

What is typed while it records is in the file as it is, so do not record a password. The chart is a control of Express, `Flowchart()` of `system/ui.xpr`,
for programs of any kind.

## Two languages

`.xpr` files are Express, `.simba` and `.pas` files are Pascal. Either can be the main script, and
either can use the other. For a script that was not saved yet, click on the language in the status bar.

Every script has the library already, and so has every file it imports.

## Building

You need Lazarus with FPC 3.2.2 or newer, and Express in the folder `express`, at the commit that
`express.version` names. (It is no submodule, because this repository has SHA-256 hashes and that of
Express has not.)

```
git clone https://github.com/slackydev/Express.git express
git -C express checkout $(cat express.version)
lazbuild SimbaExpress.lpi
./SimbaExpress --run tests/all.xpr
```

Linux needs libffi, X11 with XTest, Cairo, Pango and GDK-Pixbuf when it runs.

## Not as in Simba

- Images and targets are freed for you.
- An image is its own canvas: `img.DrawBox(..)`.
- What goes wrong raises an exception you can catch.
- `WaitUntil(lambda, interval, timeout)` instead of the `SleepUntil` macro.
- `TASyncMouse` moves the mouse while the script goes on, and can change its destination on the way.
- `Cluster` is one method, on a k-d tree.
- One `TPixelFont`, and its whitelist is a set of characters.
- Text alignment is an array: `[ECanvasTextAlign.CENTER, ..]`.
- `SaveToString` instead of `ToString` where it is meant to be loaded again.
- The keys are called `ENTER` and `PRINT_KEY`.
- Not here: DTMs, plugins and EIOS, TOTP, forms (`TLaz..`) and the tray.

## Credits

The colour finding, colour maths, ACA, matrices and template matching come from the work of Jarl K.
Holta (slackydev), in Simba and in ColorLib. Olly (ollydev) maintains Simba, and has refined and tuned
that code over the years. The way the mouse moves is after WindMouse, by Benjamin J. Land (BenLand100).
Simba itself is the work of Merlijn Wajer, Raymond van Venetië, Olly, Jarl and many others.

Apache 2.0, see `LICENSE`. The letters in `library/simba/font.xpr` are of DejaVu Sans Mono, see
`LICENSE-DejaVu.txt`. The shapes of the letters in `library/simba/gamefont.xpr` are those of the public
font "Bold 12", as SRL has it.
