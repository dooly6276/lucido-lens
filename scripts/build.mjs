// Builds the extension into dist/: Vite for the side panel, esbuild for the service worker.
import { build as viteBuild, loadEnv } from 'vite';
import { build as esbuild } from 'esbuild';
import { rmSync, existsSync } from 'node:fs';

const outDir = process.env.OUT_DIR || 'dist';
rmSync(outDir, { recursive: true, force: true });
await viteBuild({ configFile: 'vite.config.ts', logLevel: 'warn' });
const env = loadEnv('production', process.cwd(), 'VITE_');
await esbuild({
  entryPoints: ['src/background.ts'],
  bundle: true,
  format: 'esm',
  target: 'chrome138',
  outfile: `${outDir}/background.js`,
  define: Object.fromEntries(Object.entries(env).map(([k, v]) => [`import.meta.env.${k}`, JSON.stringify(v)])),
  logLevel: 'warning',
});
if (!existsSync(`${outDir}/manifest.json`)) throw new Error('manifest missing');
console.log(`Built extension in ${outDir}/`);
