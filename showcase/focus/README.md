# Focus

A short stack of tasks on paper cards. The one you're doing stands out over the
top of the panel, with its time left. All native views, in a clear window with
no title bar.

The countdown keeps the time a task ends, so it's right after the computer
slept. When a task's time is up, a notification says so, and its card waits for
**Done** or five more minutes. **Skip** sends a task to the end of the queue with
the time it has left. macOS asks whether Focus may send notifications as you
start the first task.

**Add a task** opens a card for its title and length. Pressing a task's title in
the queue opens the same card to change or delete it. Return saves, and Esc
cancels. The panel shows four tasks of the queue; the pile at the bottom counts
the rest, and pressing it shows the next four.

Drag a queued card to another place, or right-click it for **Move Up** and
**Move Down**, which also go past the four that show.

| Key | |
| --- | --- |
| Up, Down | Pick a queued card; Esc lets go of it |
| Return, E | Start or change the picked card |
| Option-Up, Option-Down | Move the picked card |
| Command-N | Add a task |
| P, S | Pause or resume the running task, or skip it |
| = | Give it five more minutes |
| Command-Return | Done |

Command is Ctrl on Windows and Linux, and Option is Alt.

The menu bar shows the time left. Clicking it opens the window, brings it
forward, or closes it when it's in front; right-click it to pause, finish the
task, keep the window on top, or quit. Closing the window leaves the app running
there, so it still tells you when time is up. Most of the little CPU time it
uses goes to macOS redrawing that text each second.

The queue is saved as it changes, and a running task goes on after the app
quits. The first tasks are samples.

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

Press a card's play button to start it. Drag the panel, or the raised card, to
move the window; the button in the panel's corner closes it. Command-Q quits.

## How it's built

- `main.zx`: the window, a little larger than the panel, and the panel.
- `card.zx`: a card. It's one view in the queue and raised, so starting it
  moves, straightens and grows that view instead of swapping it for another.
- `editor.zx`: the card that adds or changes a task.
- `queue.zs`: the rules, as plain values with no views and no clock.
  `z test tests/queue.test.zs` tests them.
- `deck.zs`: the queue as signals the cards read, animated. `setting()` saves it.
- `now.zs`: the computer's clock, from C's `time.h`. `time.h.zd` tells Z how to
  call it.
- `look.zs`: the colors, and the spring everything moves on.

The clear margin around the panel takes clicks meant for what's behind it.
