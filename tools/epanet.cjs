#!/usr/bin/env node
"use strict";

const crypto = require("node:crypto");
const fs = require("node:fs");
const path = require("node:path");
const { TextDecoder } = require("node:util");

const HELP_TEXT = `moonbit-epanet CLI (Pure MoonBit EPANET 2.2 Hydraulic & Water-Quality Engine)

Usage:
  node tools/epanet.cjs --help
  node tools/epanet.cjs validate [--stdin] <network.inp | ->
  node tools/epanet.cjs solve [--stdin] [--out <file> [--exclusive]] <network.inp | ->
  node tools/epanet.cjs eps [--stdin] [--out <file> [--exclusive]] <network.inp | ->
  node tools/epanet.cjs diff <baseline.inp> <candidate.inp> [head_tol] [flow_tol]
  node tools/epanet.cjs fireflow [--stdin] <network.inp | -> <required_flow> <min_pressure>
  node tools/epanet.cjs n1 [--stdin] <network.inp | -> <min_pressure>
  node tools/epanet.cjs svg [--stdin] [--exclusive] <network.inp | -> [output.svg]
  node tools/epanet.cjs report [--stdin] [--exclusive] <network.inp | -> [output.html]
  node tools/epanet.cjs rpt [--stdin] [--exclusive] <network.inp | -> [output.rpt]

Options:
  --stdin       Read EPANET .inp document from stdin when input argument is '-'
  --out <file>  Save JSON output to <file> in addition to writing stdout
  --exclusive   Publish output file atomically via temp file + hard link; fail if target exists

JSON Schema:
  All JSON responses include "schema": "moonbit.epanet.v1".

Input Encoding:
  Strict UTF-8 (single optional leading UTF-8 BOM accepted; invalid UTF-8 exits 2).

Exit codes:
  0  Valid / solved & certified / fire-flow passed / diff within tolerance / report written
  2  Usage, file I/O, UTF-8 decoding, exclusive output collision, or EPANET parse/validation error
  3  Uncertified hydraulic residual, fire-flow requirement failed, or regression diff exceeded
`;

function loadCore() {
  const root = path.resolve(__dirname, "..");
  const candidates = [
    path.join(root, "_build", "js", "release", "build", "js", "js.js"),
    path.join(root, "_build", "js", "debug", "build", "js", "js.js"),
  ];
  for (const p of candidates) {
    if (fs.existsSync(p)) {
      return require(p);
    }
  }
  console.error(
    "Compiled MoonBit JS bundle not found. Run: moon build --target js --release"
  );
  process.exit(2);
}

function decodeUtf8Strict(raw, label) {
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(raw);
  } catch (err) {
    console.error(`Invalid UTF-8 in ${label}: ${err.message}`);
    process.exit(2);
  }
}

function readInputText(argPath, allowStdin) {
  if (allowStdin && argPath === "-") {
    let raw;
    try {
      raw = fs.readFileSync(0);
    } catch (err) {
      console.error(`Failed to read stdin: ${err.message}`);
      process.exit(2);
    }
    if (raw.length === 0) {
      console.error("Empty stdin input for EPANET .inp document");
      process.exit(2);
    }
    return decodeUtf8Strict(raw, "stdin");
  }
  let raw;
  try {
    raw = fs.readFileSync(argPath);
  } catch (err) {
    console.error(`Failed to read file '${argPath}': ${err.message}`);
    process.exit(2);
  }
  return decodeUtf8Strict(raw, `'${argPath}'`);
}

function writeFileOutput(destPath, content, exclusive) {
  const resolved = path.resolve(destPath);
  const parent = path.dirname(resolved);
  if (!exclusive) {
    try {
      fs.writeFileSync(resolved, content, "utf8");
      return;
    } catch (err) {
      console.error(`Failed to write '${destPath}': ${err.message}`);
      process.exit(2);
    }
  }
  // Exclusive atomic publish: write to sibling temp file, fsync, close, hard-link, unlink temp
  const tmpName = `.epanet-tmp-${process.pid}-${crypto.randomBytes(6).toString("hex")}`;
  const tmpPath = path.join(parent, tmpName);
  let fd = null;
  let linked = false;
  try {
    fd = fs.openSync(tmpPath, "wx", 0o644);
    fs.writeFileSync(fd, content, "utf8");
    fs.fsyncSync(fd);
    fs.closeSync(fd);
    fd = null;
    fs.linkSync(tmpPath, resolved);
    linked = true;
  } catch (err) {
    if (fd !== null) {
      try {
        fs.closeSync(fd);
      } catch (_) {}
    }
    try {
      if (fs.existsSync(tmpPath)) {
        fs.unlinkSync(tmpPath);
      }
    } catch (_) {}
    console.error(
      `Failed exclusive publish to '${destPath}': ${err.message}`
    );
    process.exit(2);
  }
  try {
    fs.unlinkSync(tmpPath);
  } catch (err) {
    console.error(
      `Published '${destPath}' but failed cleaning temp '${tmpPath}': ${err.message}`
    );
    process.exit(2);
  }
  if (!linked) {
    process.exit(2);
  }
}

function writeStdoutAndExit(text, exitCode) {
  process.stdout.on("error", (err) => {
    console.error(`stdout: ${err.message}`);
    process.exit(2);
  });
  process.stdout.write(text, () => {
    process.exit(exitCode);
  });
}

function parseFlags(args) {
  let allowStdin = false;
  let exclusive = false;
  let outPath = null;
  const positional = [];
  for (let i = 0; i < args.length; i++) {
    const tok = args[i];
    if (tok === "--stdin") {
      allowStdin = true;
    } else if (tok === "--exclusive") {
      exclusive = true;
    } else if (tok === "--out") {
      if (i + 1 >= args.length) {
        console.error("--out requires a destination file path");
        process.exit(2);
      }
      outPath = args[++i];
    } else if (tok.startsWith("--")) {
      console.error(`Unknown option '${tok}'. Use --help.`);
      process.exit(2);
    } else {
      positional.push(tok);
    }
  }
  return { allowStdin, exclusive, outPath, positional };
}

function main() {
  const argv = process.argv.slice(2);
  if (
    argv.length === 0 ||
    (argv.length === 1 && (argv[0] === "--help" || argv[0] === "-h"))
  ) {
    writeStdoutAndExit(HELP_TEXT, 0);
    return;
  }

  const cmd = argv[0];
  const { allowStdin, exclusive, outPath, positional } = parseFlags(
    argv.slice(1)
  );

  // Support both `--stdin -` and `--stdin` with omitted `-` (as documented in README.md)
  if (allowStdin && cmd !== "diff") {
    if (positional.length === 0) {
      positional.unshift("-");
    } else if (cmd === "fireflow" && positional.length === 2 && positional[0] !== "-") {
      positional.unshift("-");
    } else if (cmd === "n1" && positional.length === 1 && positional[0] !== "-") {
      positional.unshift("-");
    }
  }

  if (positional.length < 1) {
    console.error(`Missing .inp file path for command '${cmd}'. Use --help.`);
    process.exit(2);
  }

  const core = loadCore();

  if (cmd === "diff") {
    if (positional.length < 2) {
      console.error(
        "Usage: diff <baseline.inp> <candidate.inp> [head_tol] [flow_tol]"
      );
      process.exit(2);
    }
    const baseText = readInputText(positional[0], false);
    const candText = readInputText(positional[1], false);
    const headTol = positional.length >= 3 ? Number(positional[2]) : 1.0e-4;
    const flowTol = positional.length >= 4 ? Number(positional[3]) : 1.0e-4;
    if (
      !Number.isFinite(headTol) ||
      !Number.isFinite(flowTol) ||
      headTol < 0 ||
      flowTol < 0
    ) {
      console.error("head_tol and flow_tol must be finite numbers >= 0");
      process.exit(2);
    }
    const resStr = core.diff_inp_json(baseText, candText, headTol, flowTol);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.diff.within_tolerance ? 0 : 3;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
    return;
  }

  const inpText = readInputText(positional[0], allowStdin);

  if (cmd === "validate") {
    const resStr = core.validate_inp_json(inpText);
    const parsed = JSON.parse(resStr);
    const code = parsed.ok ? 0 : 2;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "solve") {
    const resStr = core.solve_inp_json(inpText);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.snapshot.audit.certified ? 0 : 3;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "eps") {
    const resStr = core.solve_eps_json(inpText);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.eps.summary.all_certified ? 0 : 3;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "fireflow") {
    if (positional.length < 3) {
      console.error(
        "Usage: fireflow [--stdin] <network.inp | -> <required_flow> <min_pressure>"
      );
      process.exit(2);
    }
    const reqFlow = Number(positional[1]);
    const minP = Number(positional[2]);
    if (!Number.isFinite(reqFlow) || !Number.isFinite(minP)) {
      console.error("required_flow and min_pressure must be finite numbers");
      process.exit(2);
    }
    const resStr = core.fire_flow_json(inpText, reqFlow, minP);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.report.all_passed ? 0 : 3;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "n1") {
    if (positional.length < 2) {
      console.error("Usage: n1 [--stdin] <network.inp | -> <min_pressure>");
      process.exit(2);
    }
    const minP = Number(positional[1]);
    if (!Number.isFinite(minP)) {
      console.error("min_pressure must be a finite number");
      process.exit(2);
    }
    const resStr = core.n1_contingency_json(inpText, minP);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : 0;
    if (outPath && parsed.ok) {
      writeFileOutput(outPath, resStr + "\n", exclusive);
    }
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "svg") {
    const out = core.render_svg_from_inp(inpText);
    if (!out.startsWith("<svg")) {
      process.stderr.write(out + "\n");
      process.exit(2);
    }
    const dest = outPath || (positional.length >= 2 ? positional[1] : null);
    if (dest) {
      writeFileOutput(dest, out, exclusive);
      process.exit(0);
    } else {
      writeStdoutAndExit(out, 0);
    }
  } else if (cmd === "report") {
    const out = core.render_report_html_from_inp(inpText);
    if (!out.startsWith("<!doctype html>")) {
      process.stderr.write(out + "\n");
      process.exit(2);
    }
    const dest = outPath || (positional.length >= 2 ? positional[1] : null);
    if (dest) {
      writeFileOutput(dest, out, exclusive);
      process.exit(0);
    } else {
      writeStdoutAndExit(out, 0);
    }
  } else if (cmd === "rpt") {
    const out = core.format_report_text_from_inp(inpText);
    if (out.startsWith("{")) {
      let errObj = null;
      try {
        errObj = JSON.parse(out);
      } catch (_) {}
      if (errObj && errObj.ok === false) {
        process.stderr.write(out + "\n");
        process.exit(2);
      }
    }
    const dest = outPath || (positional.length >= 2 ? positional[1] : null);
    if (dest) {
      writeFileOutput(dest, out, exclusive);
      process.exit(0);
    } else {
      writeStdoutAndExit(out, 0);
    }
  } else {
    console.error(`Unknown command '${cmd}'. Use --help.`);
    process.exit(2);
  }
}

main();
