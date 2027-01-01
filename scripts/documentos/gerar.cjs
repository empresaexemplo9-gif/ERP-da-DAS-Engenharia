// Gera os documentos do cliente em PDF (e o Word das definições) a partir dos .md de docs/, com a identidade da Drap:
// capa, cabeçalho e rodapé em todas as páginas, miolo e fecho.
// Uso:  node gerar.cjs            gera todos
//       node gerar.cjs guia       gera só os citados (chaves em DOCS, abaixo)
const fs = require('fs'), path = require('path'), os = require('os')
const { pathToFileURL } = require('url')   // no Windows o caminho tem letra de unidade e barras invertidas: o endereço file:// precisa ser montado assim
const MarkdownIt = require('markdown-it')
const { PDFDocument } = require('pdf-lib')
const { chromium } = require('playwright')

const RAIZ = path.resolve(__dirname, '..', '..')
const SITE = 'erp-das-engenharia.onrender.com'
const VERSAO = 'v2026.12'

// texto em degradê da marca, pintado letra a letra (degradê em CSS não aparece em alguns leitores de PDF do celular)
function grad(txt) {
  const st = [[0, [255, 61, 122]], [0.45, [165, 92, 246]], [0.72, [201, 182, 255]], [1, [92, 208, 245]]]
  const n = Math.max(txt.length - 1, 1)
  return '<span class="grad">' + [...txt].map((ch, i) => { if (ch === ' ') return ch
    const x = i / n; let c = st[0][1]
    for (let j = 0; j < st.length - 1; j++) { const [a, ca] = st[j], [b, cb] = st[j + 1]; if (x >= a && x <= b) { const k = (x - a) / (b - a); c = ca.map((v, q) => Math.round(v + (cb[q] - v) * k)); break } }
    return `<span style="color:rgb(${c[0]},${c[1]},${c[2]})">${ch}</span>` }).join('') + '</span>'
}

// Um documento por chave. h1 = título da capa (três linhas, a última em degradê); sub = texto da capa;
// cab = cabeçalho de cada página; pe = rodapé; rot2/val2 = quadro do meio no pé da capa.
const DOCS = {
  relatorio: { md: 'docs/relatorio-plataforma-e-participacao.md', pdf: 'docs/relatorio-plataforma-e-participacao.pdf', slug: 'relatorio-plataforma', relatorio: true,
    h1: `Plataforma EAR.<br>Funções, ferramentas e<br>${grad('o caminho até os 100%.')}`,
    sub: 'O que a plataforma já entrega e por que a participação da DAS Engenharia é necessária para concluir as integrações, a homologação bancária e as validações finais.',
    cab: 'Relatório da plataforma EAR · DAS Engenharia', rot2: 'POSIÇÃO EM' },   // pe e val2 saem da linha "Posição em dd/mm/aaaa" do .md
  definicoes: { md: 'docs/definicoes-pendentes-cliente.md', pdf: 'docs/definicoes-pendentes-cliente.pdf', slug: 'definicoes-pendentes', word: true,
    h1: `Definições pendentes.<br>29 regras para a DAS<br>${grad('confirmar ou ajustar.')}`,
    sub: 'Cada definição já funciona no EAR com um padrão. Este documento mostra o padrão de hoje e as opções, para a DAS Engenharia dizer quais valem para a empresa.',
    cab: 'Definições pendentes · EAR · DAS Engenharia', pe: 'Para resposta da DAS Engenharia · dezembro de 2026', rot2: 'DOCUMENTO', val2: 'Para resposta' },
  guia: { md: 'docs/guia-primeiro-uso.md', pdf: 'docs/guia-primeiro-uso.pdf', slug: 'guia-primeiro-uso',
    h1: `Guia de primeiro uso.<br>Decisões, cadastros e<br>${grad('o primeiro mês.')}`,
    sub: 'Para o início do uso do EAR com dados reais: o que decidir antes, a ordem dos cadastros e a rotina do primeiro mês na DAS Engenharia.',
    cab: 'Guia de primeiro uso · EAR · DAS Engenharia', pe: 'Para o início do uso com dados reais', rot2: 'POSIÇÃO EM', val2: '01/01/2027' },
  'roteiro-cliente': { md: 'docs/roteiro-demonstracao-cliente.md', pdf: 'docs/roteiro-demonstracao-cliente.pdf', slug: 'roteiro-demonstracao',
    h1: `Demonstração do EAR.<br>O que será mostrado e<br>${grad('o que definimos juntos.')}`,
    sub: 'O que a reunião de apresentação vai comprovar, a agenda, cada parte da demonstração e o que precisamos da DAS Engenharia para seguir.',
    cab: 'Roteiro de demonstração · EAR · DAS Engenharia', pe: 'Para a reunião de apresentação', rot2: 'DURAÇÃO', val2: 'Cerca de 65 minutos',
    // a agenda passa de página: as três últimas linhas vão juntas, para não sobrar uma linha sozinha no alto da folha
    css: 'tbody tr:nth-last-child(-n+2) { break-before: avoid; }' },
  roteiro: { md: 'docs/roteiro-demonstracao.md', pdf: 'docs/roteiro-demonstracao.pdf', slug: 'roteiro-apresentador',
    h1: `Roteiro de demonstração.<br>Guia do apresentador,<br>${grad('parte por parte.')}`,
    sub: 'Como apresentar o EAR à DAS Engenharia em cerca de 65 minutos, usando só a obra fictícia DEMO-001: o que abrir, o que dizer e o que conferir antes.',
    cab: 'Roteiro do apresentador · EAR · uso interno', pe: 'Guia do apresentador · uso interno', rot2: 'USO', val2: 'Interno · apresentador' },
  microsoft: { md: 'docs/microsoft-365-cadastro-cliente.md', pdf: 'docs/microsoft-365-cadastro-cliente.pdf', slug: 'vinculo-microsoft-365',
    h1: `Vínculo com a Microsoft.<br>O cadastro que liga<br>${grad('Excel, Outlook e Teams.')}`,
    sub: 'O que a DAS Engenharia precisa cadastrar, uma única vez, para a plataforma EAR salvar planilhas, enviar e-mails, agendar reuniões e publicar avisos pela conta Microsoft de cada pessoa.',
    cab: 'Vínculo com a Microsoft 365 · EAR · DAS Engenharia', pe: 'Passo a passo para a DAS Engenharia · janeiro de 2027', rot2: 'TEMPO DO CADASTRO', val2: 'Cerca de 15 minutos' },
}

// ---- marca ----
const SIMBOLO = '<g fill="#fd2f44"><path d="M0 0H75.6L28.8 111.75H0Z"/><path d="M83.3 0.2A30 40 0 0 1 110.6 40V72A38 39.75 0 0 1 72.6 111.75H30.4Z"/></g>'
const logo = (h) => `<svg class="mk" height="${h}" viewBox="0 0 110.6 111.75">${SIMBOLO}</svg>`
const marca = (h) => `<div class="marca" style="--h:${h}px">${logo(h)}<div><div class="nm" style="color:#fff">DRAP</div><div class="sb" style="color:rgba(255,255,255,.72)">SOFTWAREHOUSE <em>&amp;</em> BUSINESS</div></div></div>`
const FUNDO = 'background: radial-gradient(120% 90% at 0% 0%, #5c0f30 0%, rgba(92,15,48,0) 55%), radial-gradient(90% 80% at 100% 100%, #1f2f7c 0%, rgba(31,47,124,0) 60%), linear-gradient(135deg, #47204f 0%, #45286e 45%, #2c2f80 100%);'
const GRADE = 'background-image: linear-gradient(rgba(255,255,255,.045) 1px, transparent 1px), linear-gradient(90deg, rgba(255,255,255,.045) 1px, transparent 1px); background-size: 34mm 34mm;'
const fonte = (pk, fam, ws) => ws.map((w) => `@font-face{font-family:${fam};font-weight:${w};src:url('${pathToFileURL(path.join(__dirname, 'node_modules', '@fontsource', pk, 'files', `${pk}-latin-${w}-normal.woff2`)).href}') format('woff2');}`).join('')
const CSS = `${fonte('sora', 'Sora', [400, 600, 700])}${fonte('jetbrains-mono', 'JBM', [400, 500])}${fonte('barlow', 'Barlow', [400, 600, 700])}
* { box-sizing: border-box; }
body { font-family: Barlow, sans-serif; font-size: 10.5pt; line-height: 1.5; color: #23213a; margin: 0; }
.marca { display: flex; align-items: center; gap: calc(var(--h) * .5); }
.marca .nm { font-family: Sora; font-weight: 700; font-size: calc(var(--h) * .52); letter-spacing: .26em; line-height: 1; }
.marca .sb { font-family: JBM; font-size: calc(var(--h) * .2); letter-spacing: .2em; margin-top: calc(var(--h) * .13); }
.marca .sb em { font-style: normal; color: #fd2f44; font-weight: 500; }
.grad { white-space: nowrap; }
.pill { display: inline-flex; align-items: center; gap: 10px; font-family: JBM; font-size: 9.5pt; letter-spacing: .06em; color: #e9e6ff; padding: 8px 18px; border: 1px solid rgba(190,180,255,.38); border-radius: 99px; background: rgba(26,18,60,.5); }
.pill i { width: 9px; height: 9px; border-radius: 50%; background: #3ee08f; box-shadow: 0 0 0 4px rgba(62,224,143,.2); }
.pill s { text-decoration: none; opacity: .4; }
`
const CSS_CAPA = `@page { size: A4; margin: 0; }
.pg { width: 210mm; height: 297mm; position: relative; color: #fff; padding: 22mm 20mm; ${FUNDO} overflow: hidden; }
.pg:before { content: ''; position: absolute; inset: 0; ${GRADE} }
.pg > * { position: relative; }
.meio { position: absolute; left: 20mm; right: 20mm; top: 92mm; }
h1 { font-family: Sora; font-weight: 600; font-size: 34pt; line-height: 1.14; letter-spacing: -.02em; margin: 14mm 0 6mm; }
.sub { font-size: 13pt; line-height: 1.5; color: rgba(255,255,255,.82); max-width: 135mm; }
.pe { position: absolute; left: 20mm; right: 20mm; bottom: 20mm; display: grid; grid-template-columns: .8fr .8fr 1.6fr; gap: 8mm; border-top: 1px solid rgba(255,255,255,.22); padding-top: 6mm; }
.pe small { display: block; font-family: JBM; font-size: 7.5pt; letter-spacing: .16em; color: rgba(255,255,255,.55); margin-bottom: 3px; }
.pe b { font-family: Sora; font-weight: 600; font-size: 10pt; white-space: nowrap; }
`
const CSS_MIOLO = `@page { size: A4; margin: 24mm 18mm 20mm 18mm; }
h2 { font-family: Sora; font-weight: 700; font-size: 13.5pt; color: #1a1638; margin: 24px 0 8px; padding-bottom: 6px; border-bottom: 2px solid #ece9f8; display: flex; align-items: center; gap: 10px; break-after: avoid; letter-spacing: -.01em; }
body > h2:first-child, body > p:first-child { margin-top: 0; }
h2 i, h3 i { font-family: JBM; font-style: normal; font-weight: 500; font-size: 9.5pt; color: #fff; background: #fd2f44; border-radius: 6px 12px 12px 6px; padding: 2px 9px 2px 8px; flex: none; }
h2 u { width: 6px; height: 18px; border-radius: 3px 6px 6px 3px; background: #fd2f44; flex: none; text-decoration: none; }
h3 { font-family: Sora; font-weight: 600; font-size: 11pt; color: #1a1638; margin: 16px 0 5px; display: flex; align-items: center; gap: 9px; break-after: avoid; }
h3 i { background: #45286e; font-size: 8.5pt; }
p { margin: 6px 0; } ul, ol { margin: 6px 0; padding-left: 20px; } li { margin: 4px 0; } li::marker { color: #7a4bd6; font-weight: 700; }
strong { color: #1a1638; }
table { border-collapse: separate; border-spacing: 0; width: 100%; margin: 10px 0; font-size: 9.5pt; line-height: 1.42; border: 1px solid #dcd7f0; border-radius: 8px; overflow: hidden; }
thead { display: table-header-group; } tr { break-inside: avoid; } table.junta { break-inside: avoid; }
th { font-family: Sora; font-weight: 600; font-size: 8.4pt; letter-spacing: .02em; text-align: left; color: #fff; background: linear-gradient(90deg, #47204f, #45286e 50%, #2c2f80); padding: 7px 9px; }
td { padding: 6px 9px; vertical-align: top; border-top: 1px solid #e6e2f5; }
tbody tr:nth-child(even) td { background: #f8f6fd; }
td:first-child { font-weight: 600; color: #1a1638; }
code { font-family: JBM, monospace; font-size: 8.8pt; background: #f1eefb; color: #45286e; padding: 1px 4px; border-radius: 4px; font-variant-ligatures: none; font-feature-settings: 'liga' 0, 'calt' 0; }   /* sem ligaduras: o que se copia do PDF sai como está escrito */
pre { background: #f1eefb; border: 1px solid #dcd7f0; border-radius: 8px; padding: 9px 12px; margin: 8px 0; white-space: pre-wrap; break-inside: avoid; line-height: 1.5; }
pre code { background: none; padding: 0; font-size: 8pt; }
blockquote { margin: 10px 0 14px; padding: 9px 14px; border: 1px solid #f6cbd1; border-left: 4px solid #fd2f44; border-radius: 4px 8px 8px 4px; background: #fff5f6; break-inside: avoid; }
blockquote p { margin: 0; } body > blockquote:first-child { margin-top: 0; }
hr { display: none; }
a { color: #4a34b8; text-decoration: none; }
li, p { orphans: 3; widows: 3; }
h2 + p, h3 + p, p.rot { break-after: avoid; }
.fim { margin-top: 26px; border-radius: 14px; color: #fff; padding: 22px 26px; ${FUNDO} break-inside: avoid; position: relative; overflow: hidden; }
.fim:before { content: ''; position: absolute; inset: 0; ${GRADE} background-size: 22mm 22mm; }
.fim > * { position: relative; }
.fim .fr { font-family: Sora; font-weight: 600; font-size: 16pt; letter-spacing: -.01em; margin-top: 16px; }
`
// só no relatório: quadro-resumo em cartões e a seção 5 ("O que pedimos") abrindo a última página
const CSS_RELATORIO = `h2:nth-of-type(5) { break-before: page; margin-top: 0; } h2:nth-of-type(5) ~ ol { font-size: 11pt; } h2:nth-of-type(5) ~ ol li { margin: 9px 0; padding-left: 4px; } .fim { margin-top: 40px; padding: 34px 30px; }
h2 + p { break-after: auto; }
.cards { display: grid; grid-template-columns: repeat(5, 1fr); gap: 8px; margin: 12px 0; }
.card { border: 1px solid #dcd7f0; border-radius: 10px; padding: 10px 10px 9px; border-top: 4px solid #7a4bd6; break-inside: avoid; }
.card b { display: block; font-family: Sora; font-weight: 700; font-size: 22pt; line-height: 1; color: #1a1638; }
.card span { display: block; font-size: 8.4pt; line-height: 1.3; color: #5b5878; margin-top: 6px; }
.card.ok { border-top-color: #22b573; } .card.meio { border-top-color: #e0a100; } .card.dep { border-top-color: #fd2f44; } .card.zero { border-top-color: #2c2f80; }
`

// ---- do .md ao HTML ----
function montar(D) {
  let md = fs.readFileSync(path.join(RAIZ, D.md), 'utf8').replace(/\r\n/g, '\n')   // no Windows o git pode entregar o texto com fim de linha CRLF
  // listas internas com 2 ou 3 espaços viram 4, e toda lista ganha uma linha em branco antes
  const linhas = []
  for (let l of md.split('\n')) {
    const m = l.match(/^( {2,3})([-*]|\d+\.) /); if (m) l = '    ' + l.slice(m[1].length)
    if (/^([-*]|\d+\.) /.test(l) && linhas.length && linhas[linhas.length - 1].trim() && !/^\s*([-*]|\d+\.) /.test(linhas[linhas.length - 1])) linhas.push('')
    linhas.push(l)
  }
  md = linhas.join('\n')
  // ligação para outro .md do repositório não serve no PDF: vira o nome do documento
  md = md.replace('está em [`comparativo-especificacao.md`](comparativo-especificacao.md).', 'está no documento “Comparativo: especificação funcional × sistema EAR”.')
  md = md.replace(' Veja [implantacao-uso-real.md](implantacao-uso-real.md).', '')   // o aviso dos roteiros cita um arquivo do repositório, que o cliente não tem
  let resto = md.slice(md.indexOf('\n') + 1)                       // a primeira linha (título) vai para a capa
  let pe = D.pe, val2 = D.val2
  if (D.relatorio) {                                               // a linha de posição vai para a capa e o rodapé
    const m = resto.match(/^\s*Posição em (\d{2}\/\d{2}\/\d{4})[^\n]*\n/); if (!m) throw new Error('O relatório precisa da linha "Posição em dd/mm/aaaa" logo abaixo do título.')
    resto = resto.replace(m[0], ''); val2 = m[1]; pe = 'Posição em ' + m[1]
  }
  let corpo = new MarkdownIt({ html: false, linkify: false }).render(resto)
  if (D.relatorio) {                                               // o quadro-resumo vira cinco cartões
    const m = corpo.match(/<table>\s*<thead>\s*<tr>\s*<th>Situação frente[\s\S]*?<\/table>/); if (!m) throw new Error('Não achei o quadro "Situação frente à especificação" no relatório.')
    const nums = [...m[0].matchAll(/<tr>\s*<td>[\s\S]*?<\/td>\s*<td>(\d+)<\/td>/g)].map((x) => x[1])
    const rot = ['Atendidos', 'Atendidos como regra ajustável', 'Atendidos em parte', 'Dependem da DAS ou de terceiros', 'Em aberto por desenvolvimento'], cls = ['ok', 'ok', 'meio', 'dep', 'zero']
    if (nums.length !== rot.length) throw new Error('O quadro-resumo do relatório deveria ter 5 linhas.')
    corpo = corpo.replace(m[0], '<div class="cards">' + nums.map((n, i) => `<div class="card ${cls[i]}"><b>${n}</b><span>${rot[i]}</span></div>`).join('') + '</div>')
  }
  // títulos "1. Texto" e "Parte 1 · Texto" ganham o número em destaque; os demais, uma marca vermelha
  corpo = corpo.replace(/<h2>(\d+)\. (.*?)<\/h2>/g, '<h2><i>$1</i>$2</h2>').replace(/<h2>Parte (\d+) · (.*?)<\/h2>/g, '<h2><i>$1</i>$2</h2>')
    .replace(/<h3>Parte (\d+) · (.*?)<\/h3>/g, '<h3><i>$1</i>$2</h3>').replace(/<h2>(?!<i>)(.*?)<\/h2>/g, '<h2><u></u>$1</h2>')
  // tabela curta (até 6 linhas) não se divide entre duas páginas
  corpo = corpo.replace(/<table>([\s\S]*?)<\/table>/g, (tudo, dentro) => ((dentro.match(/<tr>/g) || []).length <= 7 ? `<table class="junta">${dentro}</table>` : tudo))
  // parágrafo que é só um rótulo em negrito ("Tela: ...") fica junto do que vem depois
  corpo = corpo.replace(/<p>(<strong>[^<]*<\/strong>[^<]{0,60})<\/p>/g, '<p class="rot">$1</p>')
  const cabeca = `<!doctype html><html lang="pt-BR"><head><meta charset="utf-8"><title>${D.cab} · Drap</title><style>${CSS}`
  const capa = `${cabeca}${CSS_CAPA}</style></head><body><div class="pg">
${marca(58)}
<div class="meio"><span class="pill"><i></i>DRAP://${D.slug} <s>|</s> ${VERSAO}</span>
<h1>${D.h1}</h1>
<div class="sub">${D.sub}</div></div>
<div class="pe"><div><small>CLIENTE</small><b>DAS Engenharia</b></div><div><small>${D.rot2}</small><b>${val2}</b></div><div><small>PLATAFORMA PUBLICADA</small><b>${SITE}</b></div></div>
</div></body></html>`
  const miolo = `${cabeca}${CSS_MIOLO}${D.relatorio ? CSS_RELATORIO : ''}${D.css || ''}</style></head><body>
${corpo}
<div class="fim">${marca(34)}<div class="fr">Plataformas prontas. Engenharia ${grad('sob medida.')}</div></div>
</body></html>`
  return { capa, miolo, pe }
}

// ---- do HTML ao PDF ----
async function pdf(navegador, tmp, chave, D) {
  const { capa, miolo, pe } = montar(D)
  const fc = path.join(tmp, chave + '-capa.html'), fm = path.join(tmp, chave + '-miolo.html')
  fs.writeFileSync(fc, capa); fs.writeFileSync(fm, miolo)
  const pg = await navegador.newPage()
  await pg.goto(pathToFileURL(fc).href, { waitUntil: 'networkidle' }); await pg.evaluate(() => document.fonts.ready)
  const pCapa = await pg.pdf({ preferCSSPageSize: true, printBackground: true })
  await pg.goto(pathToFileURL(fm).href, { waitUntil: 'networkidle' }); await pg.evaluate(() => document.fonts.ready)
  // cabeçalho e rodapé não enxergam as fontes do documento: usam Arial (ou a equivalente do sistema)
  const lg = `<svg height="13" viewBox="0 0 110.6 111.75" style="vertical-align:-2px;margin-right:6px">${SIMBOLO}</svg>`
  const pMiolo = await pg.pdf({ format: 'A4', printBackground: true, displayHeaderFooter: true,
    headerTemplate: `<div style="width:100%;font-family:Arial,Helvetica,sans-serif;font-size:7.5pt;color:#5b5878;padding:0 18mm;display:flex;justify-content:space-between;align-items:center"><span>${lg}<b style="letter-spacing:2px;color:#1a1638">DRAP</b> &nbsp;Softwarehouse &amp; Business</span><span>${D.cab}</span></div>`,
    footerTemplate: `<div style="width:100%;font-family:Arial,Helvetica,sans-serif;font-size:7.5pt;color:#5b5878;padding:0 18mm;display:flex;justify-content:space-between"><span>${pe}</span><span>Página <span class="pageNumber"></span> de <span class="totalPages"></span></span></div>`,
    margin: { top: '24mm', bottom: '20mm', left: '18mm', right: '18mm' } })
  await pg.close()
  // capa + miolo num arquivo só (a numeração das páginas é só do miolo)
  const final = await PDFDocument.create(); final.setTitle(D.cab); final.setAuthor('Drap Softwarehouse & Business')
  for (const parte of [pCapa, pMiolo]) { const src = await PDFDocument.load(parte); for (const p of await final.copyPages(src, src.getPageIndices())) final.addPage(p) }
  const alvo = path.join(RAIZ, D.pdf); fs.writeFileSync(alvo, await final.save())
  console.log(chave.padEnd(18), path.relative(RAIZ, alvo), `(${final.getPageCount()} páginas)`)
}

async function principal() {
  const pedidos = process.argv.slice(2); const chaves = pedidos.length ? pedidos : Object.keys(DOCS)
  const ruim = chaves.filter((k) => !DOCS[k]); if (ruim.length) { console.error(`Documento desconhecido: ${ruim.join(', ')}. Opções: ${Object.keys(DOCS).join(', ')}`); process.exit(1) }
  const tmp = fs.mkdtempSync(path.join(os.tmpdir(), 'ear-docs-'))
  // sem este ajuste o Chromium do Linux arredonda a largura das letras como se fosse para a tela, e as linhas quebram
  // em pontos diferentes dos do Windows; com ele a página sai igual nos dois
  const navegador = await chromium.launch({ args: ['--font-render-hinting=none'] })
  try { for (const k of chaves) { await pdf(navegador, tmp, k, DOCS[k]); if (DOCS[k].word) await require('./definicoes-word.cjs') } }
  finally { await navegador.close(); fs.rmSync(tmp, { recursive: true, force: true }) }
}
module.exports = { DOCS, RAIZ }
if (require.main === module) principal().catch((e) => { console.error(e.message || e); process.exit(1) })
