import { execFileSync } from "node:child_process";

/** The artwork tools refuse any other Pillow (see docs/artwork). */
export const REQUIRED_PILLOW = "13.0.0";

function pillowVersion(): string | null {
  const python = process.env.GODOT_LOOP_PYTHON ?? (process.platform === "win32" ? "python" : "python3");
  try {
    // Same interpreter flags and reduced environment as the artwork worker (src/authoring/worker.ts), so a
    // PYTHONPATH that only this shell sees does not make the check pass while the worker would fail.
    const env: NodeJS.ProcessEnv = {};
    for (const k of ["PATH", "HOME", "TMPDIR", "TEMP", "TMP", "SYSTEMROOT", "WINDIR", "LANG", "LC_ALL"]) {
      if (process.env[k] !== undefined) env[k] = process.env[k];
    }
    return execFileSync(python, ["-B", "-E", "-c", "import PIL; print(PIL.__version__)"], { encoding: "utf8", timeout: 15_000, env }).trim();
  } catch {
    return null;
  }
}

const found = pillowVersion();

/**
 * Suites that run the real artwork worker need the pinned Pillow. CI always runs them, so a missing dependency fails
 * there; on a developer machine without it they are skipped with one clear note instead of dozens of failures.
 */
export const skipArtwork = !process.env.CI && found !== REQUIRED_PILLOW;

if (skipArtwork) {
  console.warn(
    `Skipping artwork worker tests: they need Pillow ${REQUIRED_PILLOW} (found ${found ?? "no Pillow"}). ` +
      "Point GODOT_LOOP_PYTHON at a Python that has it to run them locally; CI always runs them.",
  );
}
