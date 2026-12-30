import { build } from "esbuild";
import { readFileSync, writeFileSync, mkdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
process.chdir(fileURLToPath(new URL(".", import.meta.url)));
const js = (
  await build({
    absWorkingDir: process.cwd(),
    entryPoints: ["studio.jsx"],
    bundle: true,
    format: "iife",
    write: false,
    minify: true,
    legalComments: "inline",
    define: { "process.env.NODE_ENV": '"production"' },
  })
).outputFiles[0].text;
const css = ["studio.css","workspace.css"].map(file=>readFileSync(file,"utf8")).join("\n");
mkdirSync("../.build", { recursive: true });
const html = `<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; img-src data:; form-action 'none'; base-uri 'none'"><style>${css}</style></head><body><div id="root"></div><script>${js.replace(/<\/script/gi, "<\\/script")}</script></body></html>`;
writeFileSync("../.build/studio.html", html);
if (Buffer.byteLength(html) > 1800000) throw Error("WebView2 page size");
console.log("Studio KB", Math.round(html.length / 1024));
