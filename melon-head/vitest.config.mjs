import { defineConfig } from "vitest/config";
import { fileURLToPath } from "node:url";

const shared = fileURLToPath(new URL("../shared/", import.meta.url));
const pkg = fileURLToPath(new URL("./package.json", import.meta.url));

export default defineConfig({
  plugins: [
    {
      // ../shared has no node_modules: resolve its packages from this app.
      name: "shared-packages",
      enforce: "pre",
      resolveId(id, importer) {
        if (importer?.startsWith(shared) && !id.startsWith(".") && !id.startsWith("/")) {
          return this.resolve(id, pkg, { skipSelf: true });
        }
      },
    },
  ],
  test: {
    include: ["test/**/*_test.bs.js"],
  },
});
