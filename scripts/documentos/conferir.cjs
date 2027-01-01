// Confere os arquivos que o gerar.cjs acabou de gravar em docs/: número de páginas igual ao da versão que está no
// repositório (último commit) e as três famílias de fonte da identidade embutidas em cada PDF.
// Uso: node conferir.cjs   (depois de node gerar.cjs). Sai com erro se algo não bater.
const fs = require('fs'), path = require('path'), { execFileSync } = require('child_process')
const { PDFDocument, PDFDict, PDFName } = require('pdf-lib')
const { DOCS, RAIZ } = require('./gerar.cjs')
const FAMILIAS = ['Sora', 'Barlow', 'JetBrainsMono']
const avisar = (tipo, msg) => { console.log(`${tipo === 'error' ? 'FALHA' : 'ok   '} ${msg}`); if (process.env.GITHUB_ACTIONS) console.log(`::${tipo}::${msg}`) }

async function ler(bytes) {
  const doc = await PDFDocument.load(bytes); const fontes = new Set()
  for (const [, o] of doc.context.enumerateIndirectObjects()) if (o instanceof PDFDict) { const n = o.get(PDFName.of('FontName')); if (n) fontes.add(String(n).replace(/^\//, '').replace(/^[A-Z]{6}\+/, '')) }
  return { paginas: doc.getPageCount(), fontes: [...fontes].sort() }
}

;(async () => {
  let falhas = 0
  for (const [chave, D] of Object.entries(DOCS)) {
    const novo = await ler(fs.readFileSync(path.join(RAIZ, D.pdf)))
    // documento que ainda não está no repositório (acabou de entrar em DOCS): confere só as fontes
    let antigo = null; try { antigo = await ler(execFileSync('git', ['show', 'HEAD:' + D.pdf], { cwd: RAIZ, maxBuffer: 64 * 1024 * 1024, stdio: ['ignore', 'pipe', 'ignore'] })) } catch { antigo = null }
    const faltam = FAMILIAS.filter((f) => !novo.fontes.some((n) => n.startsWith(f)))
    const estranhas = novo.fontes.filter((n) => !FAMILIAS.some((f) => n.startsWith(f)))
    const erro = antigo && novo.paginas !== antigo.paginas ? `${novo.paginas} páginas, mas o repositório tem ${antigo.paginas}` : faltam.length ? `sem a fonte ${faltam.join(', ')}` : ''
    if (erro) falhas++
    avisar(erro ? 'error' : 'notice', `${chave}: ${erro || (antigo ? `${novo.paginas} páginas, como no repositório` : `${novo.paginas} páginas (documento novo, ainda fora do repositório)`)} | fontes: ${novo.fontes.join(', ')}${estranhas.length ? ' | fora da identidade: ' + estranhas.join(', ') : ''}`)
  }
  const word = path.join(RAIZ, 'docs/definicoes-pendentes-cliente.docx'); const b = fs.readFileSync(word)
  const okWord = b.length > 20000 && b[0] === 0x50 && b[1] === 0x4b
  if (!okWord) falhas++
  avisar(okWord ? 'notice' : 'error', `definicoes (Word): ${b.length} bytes${okWord ? '' : ' — arquivo inválido'}`)
  console.log(`${process.platform} · Node ${process.version}`)
  process.exit(falhas ? 1 : 0)
})().catch((e) => { console.error(e.message || e); process.exit(1) })
