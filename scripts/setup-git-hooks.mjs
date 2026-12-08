#!/usr/bin/env node
import { execFileSync } from "node:child_process";
import { existsSync, lstatSync, readdirSync, realpathSync } from "node:fs";
import { fileURLToPath } from "node:url";
import path from "node:path";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const hookPath = ".githooks";

function inspectGit(args, optional = false) {
  try {
    return execFileSync("git", args, { cwd: root, encoding: "utf8", stdio: ["ignore", "pipe", "pipe"] }).trim();
  } catch (error) {
    if (optional) return "";
    throw error;
  }
}

let topLevel;
try {
  topLevel = realpathSync(inspectGit(["rev-parse", "--show-toplevel"]));
} catch (error) {
  if (!existsSync(path.join(root, ".git"))) {
    console.log("Skipped Git hook setup outside a Git checkout");
    process.exit(0);
  }
  throw new Error(`Could not inspect the Git checkout: ${error.message}`);
}

if (realpathSync(root) !== topLevel) {
  throw new Error(`Hook setup target must be the Git worktree root: ${topLevel}`);
}

const configured = inspectGit(["config", "--get", "core.hooksPath"], true) || null;
if (configured && configured !== hookPath) {
  throw new Error(`core.hooksPath is already ${configured}; integrate repo-guardrails without replacing the existing hook configuration`);
}

if (!configured) {
  const hooksDirectory = path.resolve(root, inspectGit(["rev-parse", "--git-path", "hooks"]));
  const activeHooks = existsSync(hooksDirectory)
    ? readdirSync(hooksDirectory).filter((name) => {
        if (name.endsWith(".sample")) return false;
        const hookFile = path.join(hooksDirectory, name);
        const stat = lstatSync(hookFile);
        return stat.isSymbolicLink() || (stat.isFile() && (stat.mode & 0o111) !== 0);
      })
    : [];
  if (activeHooks.length) {
    throw new Error(`existing hooks are installed at ${hooksDirectory}: ${activeHooks.join(", ")}; integrate them before enabling .githooks`);
  }
  inspectGit(["config", "core.hooksPath", hookPath]);
}

console.log(`Git hooks enabled from ${hookPath}`);
