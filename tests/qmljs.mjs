// Loads a QML `.js` library (a plain script with `var`/`function`
// declarations and a `.pragma library` header) into Node.
//
// The pragma line is QML-only syntax, so it is stripped; the rest of the file
// is evaluated in a function scope and the requested top-level bindings are
// handed back. This keeps the tests against the exact source the shell loads,
// with no duplicated copy of the logic to drift.
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const repoRoot = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

export function loadQmlJs(relativePath, exportNames) {
    const file = path.join(repoRoot, relativePath);
    const source = fs.readFileSync(file, "utf8").replace(/^[ \t]*\.pragma[^\n]*$/m, "");
    const names = exportNames.join(", ");
    const factory = new Function(`${source}\nreturn { ${names} };`);
    return factory();
}
