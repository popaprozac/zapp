// The main window's page, in React.
import { createRoot } from "react-dom/client";
import { connect } from "@zapp/client";
import { useSignal } from "@zapp/client/react";
import { openWindow } from "@zapp/client/window";

const { signals } = connect("reader");   // the Bridge named "reader" in pages.zx

function App() {
  const [size, setSize] = useSignal(signals.size);
  const [color] = useSignal(signals.color);   // this page's bridge only reads it

  return (
    <>
      <nav>
        <button onClick={() => setSize(Math.max(12, size - 1))} aria-label="Smaller text">A−</button>
        <button onClick={() => setSize(Math.min(28, size + 1))} aria-label="Larger text">A+</button>
        <button onClick={() => openWindow("settings")}>Settings…</button>
      </nav>
      <article style={{ fontSize: size }}>
        <h1 style={{ color }}>Two pages, one state</h1>
        <p>This window is a React app. The settings window is a page of its own: a few lines of TypeScript, its own styles, and none of React.</p>
        <p>Neither page knows about the other. The text size and the color are signals in Z, and each page's bridge gives it the ones it needs.</p>
        <p>Open Settings and drag the slider: this text follows. Press A+ here: the slider moves.</p>
      </article>
    </>
  );
}

createRoot(document.getElementById("root")!).render(<App />);
