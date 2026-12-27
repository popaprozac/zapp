# layout

A stack layout engine in Z: rows, columns, and overlays of nodes, each axis
`fit`, `fixed`, or `grow`. Zapp places every native view with it. It knows
nothing about views and has no dependencies.

```z
import { Length, Measure, Node, Proposal, Size, Stack, Style, layout } from "layout";

const root = Node.container(Style({ stack: Stack.column, width: Length.grow(1), height: Length.grow(1), gap: 8 }));
const label = Node.leaf(Style(), Measure.create((proposal: Proposal): Size => Size({ width: 120, height: 20 })));
root.append(label);
layout(root, Proposal({ width: 400, height: 300 }), 2);   // available size, backing scale
const frame = label.frame();   // relative to its parent: 0, 0, 120 by 20
```

A leaf answers a proposed size through its `Measure`, on the main thread. A `Node.fragment()`'s
children lay out as its parent's own, like CSS `display: contents`. Nodes
cache their sizes, so a pass recomputes only what changed (`setStyle`,
`append`, `invalidate`) and its ancestors. The full contract is in
[docs/architecture.md](../../docs/architecture.md#layout-packageslayout).

## Tests

```sh
cd packages/layout && z test tests/layout.test.zs
```
