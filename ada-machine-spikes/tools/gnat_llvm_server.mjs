// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
// Runs the tools of the WebAssembly build of GNAT-LLVM for gnat_llvm.py:
//
//   node gnat_llvm_server.mjs COMPILER_DIR WORKERS
//
// One JSON object per line: { id, tool, args, cwd } in, { id, code, out } out.
// It is one process for a whole build because V8 has to translate the compiler
// (45 MB) to machine code: the workers share that work, processes would each
// repeat it.
//
// gnat1 and ld.lld are one module and tell by argv[0] which of the two they
// are. The tools know no working directory (WASI has none) and look relative
// names up under "/", so that is where cwd is mounted. The real top-level
// directories are mounted beside it, which makes absolute names work too.
import { WASI } from 'node:wasi'
import { closeSync, mkdtempSync, openSync, readdirSync, readFileSync, rmSync, statSync } from 'node:fs'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { isMainThread, parentPort, Worker, workerData } from 'node:worker_threads'

if (isMainThread) {
  const [, , dir, count] = process.argv
  const modules = {}
  for (const m of ['gnat1', 'gnatbind']) modules[m] = await WebAssembly.compile(readFileSync(join(dir, `${m}.wasm`)))
  const temp = mkdtempSync(join(tmpdir(), 'gnat-llvm-'))
  const idle = [], queue = []
  const next = () => { while (idle.length && queue.length) idle.pop().postMessage(queue.shift()) }
  for (let i = 0; i < +count; i++) {
    const w = new Worker(new URL(import.meta.url), { workerData: { modules, log: join(temp, `${i}`) }, resourceLimits: { stackSizeMb: 16 } })
    w.on('message', r => { process.stdout.write(JSON.stringify(r) + '\n'); idle.push(w); next() })
    w.on('error', e => { process.stderr.write(`${e.stack}\n`); process.exit(1) })
    idle.push(w)
  }
  process.on('exit', () => rmSync(temp, { recursive: true, force: true }))
  createInterface({ input: process.stdin }).on('line', l => { queue.push(JSON.parse(l)); next() }).on('close', () => process.exit(0))
} else {
  const { modules, log } = workerData
  const mounts = {}
  for (const d of readdirSync('/')) {
    // Opened, not only looked at: WASI opens every one of them, and fails if it may not (/root on Linux).
    try { if (statSync(`/${d}`).isDirectory()) { closeSync(openSync(`/${d}`, 'r')); mounts[`/${d}`] = `/${d}` } } catch { /* not ours to read */ }
  }
  parentPort.on('message', ({ id, tool, args, cwd }) => {
    const fd = openSync(log, 'w')
    // Outside the try: if this fails, no job can work, so the whole build stops instead of reporting each unit.
    const wasi = new WASI({ version: 'preview1', args: [tool, ...args], env: {}, preopens: { '/': cwd, ...mounts }, returnOnExit: true, stdout: fd, stderr: fd })
    let code, trap = ''
    try {
      const module = modules[tool === 'gnatbind' ? 'gnatbind' : 'gnat1']
      const imports = { wasi_snapshot_preview1: { ...wasi.wasiImport } }
      for (const i of WebAssembly.Module.imports(module)) {
        (imports[i.module] ||= {})[i.name] ||= () => { throw new Error(`${i.module}.${i.name} is not provided`) }
      }
      code = wasi.start(new WebAssembly.Instance(module, imports))
    } catch (e) { code = 134; trap = `${tool} crashed: ${e.stack}\n` }
    closeSync(fd)
    parentPort.postMessage({ id, code, out: readFileSync(log, 'utf8') + trap })
  })
}
