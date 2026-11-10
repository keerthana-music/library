// engine.js - LuaLaTeX in the browser for Swaralipi.
// Wraps the BusyTeX worker (TeX Live 2026, WebAssembly; AGPL, see engine/LICENSE-busytex-AGPL.txt,
// source https://github.com/TeXlyre/texlyre-busytex). The TeX Live data (~93 MB) and the engine
// (~32 MB) download once and are then cached by the browser.
const SwEngine = (() => {
  let worker = null, ready = null, extras = null, queue = Promise.resolve();
  let onProgress = () => {};

  function init(progress) {
    if (progress) onProgress = progress;
    if (ready) return ready;
    ready = (async () => {
      const list = await (await fetch("tex/manifest.json")).json();
      const files = await Promise.all(list.map(async f => {
        const b = await (await fetch("tex/" + f)).arrayBuffer();
        return { path: f, contents: /\.(otf|ttf)$/.test(f) ? new Uint8Array(b) : new TextDecoder().decode(b) };
      }));
      extras = files;
      worker = new Worker("engine/busytex_worker.js");
      await new Promise((res, rej) => {
        worker.onmessage = ({ data }) => {
          if (data.initialized) res();
          else if (data.exception) rej(new Error(data.exception));
          else if (data.print) {
            const m = /\((\d+)\/(\d+)\)$/.exec(data.print);
            if (m && +m[2] > 0) onProgress(Math.round(100 * m[1] / m[2]));
          }
        };
        worker.onerror = e => { e.preventDefault(); rej(new Error("The typesetter failed to start")); };
        worker.postMessage({ busytex_js: "busytex.js", busytex_wasm: "busytex.wasm",
          preload_data_packages_js: ["texlive-basic.js"], data_packages_js: [], texmf_local: [], preload: true });
      });
    })();
    ready.catch(() => { ready = null; });
    return ready;
  }

  // LaTeX errors (with line numbers) and Swaralipi's beat warnings, from the log
  function parseLog(log) {
    const issues = [], lines = (log || "").split(/\r?\n/);
    lines.forEach((ln, i) => {
      if (ln.startsWith("!") && !/==> Fatal error/.test(ln)) {
        let lineno = null;
        for (const nxt of lines.slice(i + 1, i + 30)) { const m = /^l\.(\d+)/.exec(nxt); if (m) { lineno = +m[1]; break; } }
        issues.push({ kind: "error", line: lineno, msg: ln.slice(1).trim() });
      }
      const m = /Carnatic warning on input line (\d+): (.*)/.exec(ln);
      if (m) issues.push({ kind: "beats", line: +m[1], msg: m[2].trim() });
    });
    return issues;
  }

  // compile(latex) -> { pdf: Uint8Array|null, issues, log }
  function compile(src) {
    const job = queue.then(async () => {
      await init();
      const r = await new Promise((res, rej) => {
        worker.onmessage = ({ data }) => {
          if (data.pdf !== undefined) res(data);
          else if (data.exception) rej(new Error(data.exception));
        };
        worker.postMessage({ files: [{ path: "main.tex", contents: src }, ...extras], main_tex_path: "main.tex",
          bibtex: false, verbose: "silent", driver: "luahbtex_bibtex8", data_packages_js: [] });
      });
      const log = r.log || "";
      const pdf = r.pdf && r.pdf.length ? r.pdf : null;
      const issues = parseLog(log);
      if (!pdf && !issues.some(i => i.kind === "error"))
        issues.push({ kind: "error", line: null, msg: "No PDF was produced." });
      return { pdf, issues, log: log.slice(-6000) };
    });
    queue = job.catch(() => {});
    return job;
  }
  return { init, compile, parseLog };
})();
