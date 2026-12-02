#!/usr/bin/env node
"use strict";

const fs = require("node:fs");
const path = require("node:path");
const { TextDecoder } = require("node:util");

const HELP_TEXT = `moonbit-epanet CLI (Pure MoonBit EPANET-Compatible Hydraulic & Quality Engine)

Usage:
  node tools/epanet.cjs --help
  node tools/epanet.cjs solve <network.inp>
  node tools/epanet.cjs eps <network.inp>
  node tools/epanet.cjs fireflow <network.inp> <required_flow> <min_pressure>
  node tools/epanet.cjs n1 <network.inp> <min_pressure>
  node tools/epanet.cjs svg <network.inp> [output.svg]
  node tools/epanet.cjs report <network.inp> [output.html]
  node tools/epanet.cjs rpt <network.inp> [output.rpt]

Exit codes:
  0  Solved and certified (or fire-flow passed / SVG written)
  2  Usage, file I/O, UTF-8 decoding, or EPANET input/validation error
  3  Hydraulic failure, uncertified residual, or engineering check violation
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

function readUtf8Strict(filePath) {
  let raw;
  try {
    raw = fs.readFileSync(filePath);
  } catch (err) {
    console.error(`Failed to read file '${filePath}': ${err.message}`);
    process.exit(2);
  }
  try {
    return new TextDecoder("utf-8", { fatal: true }).decode(raw);
  } catch (err) {
    console.error(`Invalid UTF-8 in '${filePath}': ${err.message}`);
    process.exit(2);
  }
}

function writeStdoutAndExit(text, exitCode) {
  process.stdout.on("error", (err) => {
    console.error(`Failed to write stdout: ${err.message}`);
    process.exit(2);
  });
  process.stdout.write(text, () => {
    process.exit(exitCode);
  });
}

function main() {
  const argv = process.argv.slice(2);
  if (argv.length === 0 || argv.includes("--help") || argv.includes("-h")) {
    writeStdoutAndExit(HELP_TEXT, 0);
    return;
  }

  const cmd = argv[0];
  if (argv.length < 2) {
    console.error(`Missing .inp file path for command '${cmd}'. Use --help.`);
    process.exit(2);
  }

  const core = loadCore();
  const inpText = readUtf8Strict(argv[1]);

  if (cmd === "solve") {
    const resStr = core.solve_inp_json(inpText);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.snapshot.audit.certified ? 0 : 3;
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "eps") {
    const resStr = core.solve_eps_json(inpText);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.eps.summary.all_certified ? 0 : 3;
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "fireflow") {
    if (argv.length < 4) {
      console.error("Usage: fireflow <network.inp> <required_flow> <min_pressure>");
      process.exit(2);
    }
    const reqFlow = Number(argv[2]);
    const minP = Number(argv[3]);
    if (!Number.isFinite(reqFlow) || !Number.isFinite(minP)) {
      console.error("required_flow and min_pressure must be finite numbers");
      process.exit(2);
    }
    const resStr = core.fire_flow_json(inpText, reqFlow, minP);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : parsed.report.all_passed ? 0 : 3;
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "n1") {
    if (argv.length < 3) {
      console.error("Usage: n1 <network.inp> <min_pressure>");
      process.exit(2);
    }
    const minP = Number(argv[2]);
    if (!Number.isFinite(minP)) {
      console.error("min_pressure must be a finite number");
      process.exit(2);
    }
    const resStr = core.n1_contingency_json(inpText, minP);
    const parsed = JSON.parse(resStr);
    const code = !parsed.ok ? 2 : 0;
    writeStdoutAndExit(resStr + "\n", code);
  } else if (cmd === "svg") {
    const out = core.render_svg_from_inp(inpText);
    if (!out.startsWith("<svg")) {
      process.stderr.write(out + "\n");
      process.exit(2);
    }
    if (argv.length >= 3) {
      fs.writeFileSync(argv[2], out, "utf8");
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
    if (argv.length >= 3) {
      fs.writeFileSync(argv[2], out, "utf8");
      process.exit(0);
    } else {
      writeStdoutAndExit(out, 0);
    }
  } else if (cmd === "rpt") {
    const out = core.format_report_text_from_inp(inpText);
    if (out.startsWith("{\"ok\":false")) {
      process.stderr.write(out + "\n");
      process.exit(2);
    }
    if (argv.length >= 3) {
      fs.writeFileSync(argv[2], out, "utf8");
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
