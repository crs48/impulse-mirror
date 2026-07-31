// Reading and writing the repo through the bench's Vite plugin (0058).

export interface WriteResult { ok: boolean; detail: string }

/**
 * Write a file into the repo. The plugin accepts exactly two path shapes
 * (prompt versions and lab/datasets/*.json) and refuses everything else, so
 * this reports rather than throws — Download is always available as a fallback.
 */
export async function writeToRepo(path: string, text: string): Promise<WriteResult> {
  try {
    const response = await fetch(`/${path}`, { method: "PUT", body: text });
    const detail = await response.text();
    return { ok: response.ok, detail };
  } catch (error) {
    return { ok: false, detail: String((error as { message?: string })?.message ?? error) };
  }
}

/** Read a repo file the plugin is willing to serve. Null when it is not there. */
export async function readFromRepo(path: string): Promise<string | null> {
  try {
    const response = await fetch(`/${path}`);
    return response.ok ? await response.text() : null;
  } catch {
    return null;
  }
}
