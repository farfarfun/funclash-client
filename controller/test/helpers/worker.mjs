import { readFile } from 'node:fs/promises';
import { createInterface } from 'node:readline';

globalThis.fetch = async file => new Response(await readFile('build/web/' + file));
globalThis.self = globalThis;
self.postMessage = data => process.stdout.write(JSON.stringify(data) + '\n');
await import('../../build/web/funclash-worker.js');
for await (const line of createInterface({input: process.stdin})) {
  self.onmessage({data: JSON.parse(line)});
}
