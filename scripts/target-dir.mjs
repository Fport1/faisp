// Carpeta donde compila Cargo: CARGO_TARGET_DIR, «target-dir» de ~/.cargo/config.toml o target/ del proyecto.
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';

export function targetDir(root) {
  if (process.env.CARGO_TARGET_DIR) return path.resolve(root, process.env.CARGO_TARGET_DIR);
  const cfg = path.join(process.env.CARGO_HOME || path.join(os.homedir(), '.cargo'), 'config.toml');
  const m = fs.existsSync(cfg) && /^\s*target-dir\s*=\s*["'](.+?)["']/m.exec(fs.readFileSync(cfg, 'utf8'));
  return m ? path.resolve(path.dirname(path.dirname(cfg)), m[1]) : path.join(root, 'target');
}
