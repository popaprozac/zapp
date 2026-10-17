import { zapp } from "../../../../vite/src/index.ts";

export default {
  root: "frontend",
  plugins: [zapp()],
  build: {
    outDir: "../dist",
    emptyOutDir: true,
  },
};
