import { mkdirSync, writeFileSync } from 'node:fs';

mkdirSync('dist', { recursive: true });
writeFileSync('dist/index.js', 'export const fixture = true;\n');
writeFileSync('dist/index.d.ts', 'export declare const fixture: true;\n');
