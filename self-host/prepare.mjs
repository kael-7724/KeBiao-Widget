import { access, copyFile, readdir, readFile, writeFile } from "node:fs/promises";

const server = new URL("../dist/server/", import.meta.url);
try {
  await access(new URL("index.js", server));
} catch {
  throw new Error("Run npm run build before preparing the self-hosted Worker.");
}

await copyFile(new URL("./worker.mjs", import.meta.url), new URL("self-host.mjs", server));

// The admin page borrows the site's built stylesheet, so its colours, fonts and themes never drift apart.
const clientDir = new URL("../dist/client/", import.meta.url);
let siteCss = "";
for (const name of await readdir(clientDir, { recursive: true })) {
  if (name.endsWith(".css") && (await readFile(new URL(name.replaceAll("\\", "/"), clientDir), "utf8")).includes("--serif-en")) siteCss = `/${name.replaceAll("\\", "/")}`;
}
if (!siteCss) throw new Error("Could not find the site's stylesheet in dist/client.");
const adminPage = (await readFile(new URL("./admin.html", import.meta.url), "utf8")).replace("{{SITE_CSS}}", siteCss);
await writeFile(new URL("self-host-admin-page.mjs", server), `export default ${JSON.stringify(adminPage)};\n`);
const loginPage = await readFile(new URL("./login.html", import.meta.url), "utf8");
await writeFile(new URL("self-host-login-page.mjs", server), `export default ${JSON.stringify(loginPage)};\n`);
