# Focus

A short stack of tasks on paper cards. The one you're doing stands out over the
top of the panel, with its time left. All native views, in a clear window with
no title bar.

The tasks are samples: nothing is saved, and the countdown stops while the
computer sleeps.

## Run it

With `z` and [`zapp`](../../packages/js/cli/README.md#install) on `PATH`, from
this folder:

```sh
zapp dev
```

Press a card's play button to start it. Drag the panel, or a card, to move the
window; the button in the panel's corner closes it.

## How it's built

- `main.zx`: the window, a little larger than the panel, and the panel.
- `card.zx`: a card. It's one view in the queue and raised, so starting it
  moves, straightens and grows that view instead of swapping it for another.
- `deck.zs`: the tasks, and what start, pause and done change.
- `look.zs`: the colors, and the spring everything moves on.

The clear margin around the panel takes clicks meant for what's behind it.
