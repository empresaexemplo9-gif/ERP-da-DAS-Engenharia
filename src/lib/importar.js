// Leitores de arquivos externos: XML da NF-e e extrato do cartão combustível (CSV). Só leem e devolvem dados; nada é gravado aqui.
const so = (s) => String(s || '').replace(/\D/g, '')
const n = (s) => (s == null || s === '' ? 0 : Number(s))
const r2 = (v) => Math.round(v * 100) / 100

// NF-e modelo 55 (procNFe ou NFe). Devolve cabeçalho, itens já com frete, IPI, ST e desconto rateados, e duplicatas.
export function lerNFe(xml) {
  const doc = new DOMParser().parseFromString(xml, 'application/xml')
  if (doc.getElementsByTagName('parsererror').length) throw new Error('O arquivo não é um XML válido.')
  const t = (pai, tag) => { const e = pai?.getElementsByTagNameNS('*', tag)[0]; return e ? e.textContent.trim() : '' }
  const um = (tag, pai = doc) => pai.getElementsByTagNameNS('*', tag)[0]
  const inf = um('infNFe')
  if (!inf) throw new Error(um('infNFSe') || um('CompNfse') ? 'Este XML é de uma NFS-e (serviço), que varia por prefeitura e não é lido automaticamente. Lance os dados à mão e anexe o arquivo.' : 'Este XML não é de uma NF-e (não encontrei o bloco infNFe).')
  const ide = um('ide', inf), emit = um('emit', inf), tot = um('ICMSTot', inf)
  const itens = [...inf.getElementsByTagNameNS('*', 'det')].map((d) => {
    const p = um('prod', d), imp = um('imposto', d)
    const q = n(t(p, 'qCom')) || 1
    const liquido = n(t(p, 'vProd')) - n(t(p, 'vDesc')) + n(t(p, 'vFrete')) + n(t(p, 'vSeg')) + n(t(p, 'vOutro')) + n(t(um('IPI', imp), 'vIPI')) + n(t(imp, 'vICMSST')) + n(t(imp, 'vFCPST'))
    return { descricao: t(p, 'xProd'), codigo: t(p, 'cProd'), ncm: t(p, 'NCM'), quantidade: q, unidade: (t(p, 'uCom') || 'un').toLowerCase(), valor_unit: Number((liquido / q).toFixed(6)), total: r2(liquido) }
  })
  if (!itens.length) throw new Error('A NF-e não tem itens.')
  const total = n(t(tot, 'vNF')) || r2(itens.reduce((a, i) => a + i.total, 0))
  const dif = r2(total - itens.reduce((a, i) => a + i.total, 0))
  if (Math.abs(dif) >= 0.01) itens.push({ descricao: 'Diferença para o total da nota (impostos, frete ou desconto não rateados)', codigo: '', ncm: '', quantidade: 1, unidade: 'un', valor_unit: dif, total: dif, ajuste: true })
  const data = (t(ide, 'dhEmi') || t(ide, 'dEmi')).slice(0, 10)
  let parcelas = [...inf.getElementsByTagNameNS('*', 'dup')].map((d) => ({ vencimento: t(d, 'dVenc').slice(0, 10), valor: n(t(d, 'vDup')) })).filter((p) => p.vencimento && p.valor > 0)
  if (Math.abs(r2(parcelas.reduce((a, p) => a + p.valor, 0)) - total) > 0.01) parcelas = []
  return { chave: (inf.getAttribute('Id') || '').replace(/^NFe/, ''), modelo: t(ide, 'mod'), numero: t(ide, 'nNF'), serie: t(ide, 'serie'), data_emissao: data, natureza: t(ide, 'natOp'),
    emitente: { cnpj: so(t(emit, 'CNPJ') || t(emit, 'CPF')), nome: t(emit, 'xNome'), fantasia: t(emit, 'xFant') }, destinatario: { cnpj: so(t(um('dest', inf), 'CNPJ')), nome: t(um('dest', inf), 'xNome') },
    itens, parcelas, total }
}

// ---------- CSV genérico (separador ; , ou tab; aspas; decimal com vírgula ou ponto)
export function lerCSV(texto) {
  const s = texto.replace(/^﻿/, '')
  const l1 = s.split(/\r?\n/).find((l) => l.trim()) || ''
  const sep = [';', '\t', ','].map((c) => [c, l1.split(c).length]).sort((a, b) => b[1] - a[1])[0][0]
  const linhas = []; let cel = '', lin = [], asp = false
  for (let i = 0; i < s.length; i++) { const c = s[i]
    if (asp) { if (c === '"') { if (s[i + 1] === '"') { cel += '"'; i++ } else asp = false } else cel += c }
    else if (c === '"') asp = true
    else if (c === sep) { lin.push(cel); cel = '' }
    else if (c === '\n') { lin.push(cel); linhas.push(lin); lin = []; cel = '' }
    else if (c !== '\r') cel += c }
  if (cel !== '' || lin.length) { lin.push(cel); linhas.push(lin) }
  return linhas.map((l) => l.map((x) => x.trim())).filter((l) => l.some((x) => x !== ''))
}
// Planilha do Excel (.xlsx) lida no navegador, sem biblioteca: o arquivo é um ZIP com XML dentro. Lê a primeira aba e devolve
// as linhas como texto, no mesmo formato do lerCSV (número com vírgula decimal e data como dd/mm/aaaa).
async function inflar(bytes) { const s = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw')); return new Uint8Array(await new Response(s).arrayBuffer()) }
export async function lerXlsx(buf) {
  const b = new Uint8Array(buf), dv = new DataView(buf), td = new TextDecoder()
  let e = b.length - 22; while (e >= 0 && dv.getUint32(e, true) !== 0x06054b50) e--
  if (e < 0) throw new Error('O arquivo não é uma planilha .xlsx válida.')
  const arqs = {}; let p = dv.getUint32(e + 16, true)
  for (let i = dv.getUint16(e + 10, true); i > 0 && dv.getUint32(p, true) === 0x02014b50; i--) { const nl = dv.getUint16(p + 28, true)
    arqs[td.decode(b.subarray(p + 46, p + 46 + nl))] = { met: dv.getUint16(p + 10, true), tc: dv.getUint32(p + 20, true), off: dv.getUint32(p + 42, true) }
    p += 46 + nl + dv.getUint16(p + 30, true) + dv.getUint16(p + 32, true) }
  const abrir = async (nome) => { const a = arqs[nome]; if (!a) return null; const ini = a.off + 30 + dv.getUint16(a.off + 26, true) + dv.getUint16(a.off + 28, true)
    const d = b.subarray(ini, ini + a.tc); return td.decode(a.met === 0 ? d : await inflar(d)) }
  const xml = (x) => new DOMParser().parseFromString(x, 'application/xml'); const tags = (n, t) => [...n.getElementsByTagName(t)]
  const ss = await abrir('xl/sharedStrings.xml'); const textos = ss ? tags(xml(ss), 'si').map((si) => tags(si, 't').map((x) => x.textContent).join('')) : []
  // estilos: quais formatos de célula são data (códigos internos do Excel ou formato próprio com dia, mês e ano)
  const st = await abrir('xl/styles.xml'); let ehData = []
  if (st) { const d = xml(st); const proprios = {}; for (const f of tags(d, 'numFmt')) proprios[f.getAttribute('numFmtId')] = f.getAttribute('formatCode') || ''
    const cx = d.getElementsByTagName('cellXfs')[0]
    ehData = cx ? tags(cx, 'xf').map((x) => { const id = Number(x.getAttribute('numFmtId')); const cod = (proprios[id] || '').replace(/"[^"]*"|\[[^\]]*\]/g, ''); return (id >= 14 && id <= 22) || (id >= 45 && id <= 47) || (/[dy]/i.test(cod) && /m/i.test(cod)) }) : [] }
  const folha = Object.keys(arqs).filter((k) => /^xl\/worksheets\/sheet\d+\.xml$/.test(k)).sort((x, y) => Number(x.match(/(\d+)\.xml/)[1]) - Number(y.match(/(\d+)\.xml/)[1]))[0]
  if (!folha) throw new Error('A planilha .xlsx não tem abas com dados.')
  const linhas = []
  for (const r of tags(xml(await abrir(folha)), 'row')) { const lin = []
    for (const c of tags(r, 'c')) { let ci = 0; for (const ch of (c.getAttribute('r') || '').replace(/\d+/g, '')) ci = ci * 26 + ch.charCodeAt(0) - 64
      const t = c.getAttribute('t'), v = c.getElementsByTagName('v')[0]?.textContent ?? ''
      let val = t === 's' ? (textos[Number(v)] ?? '') : t === 'inlineStr' ? tags(c, 't').map((x) => x.textContent).join('') : t === 'b' ? (v === '1' ? 'sim' : 'não') : v
      if (!t || t === 'n') { if (v !== '' && ehData[Number(c.getAttribute('s'))] && Number(v) > 59) val = new Date(Math.round((Number(v) - 25569) * 86400000)).toISOString().slice(0, 10).split('-').reverse().join('/')
        else if (v !== '' && Number.isFinite(Number(v))) val = String(Math.round(Number(v) * 1e6) / 1e6).replace('.', ',') }
      while (lin.length < ci - 1) lin.push(''); lin[Math.max(ci - 1, lin.length)] = String(val) }
    linhas.push(lin) }
  return linhas.map((l) => Array.from(l, (x) => String(x ?? '').trim())).filter((l) => l.some((x) => x !== ''))
}
// planilha de importação: aceita o .xlsx do Excel direto ou o CSV
export async function lerPlanilha(arq) { return /\.xlsx$/i.test(arq.name || '') ? lerXlsx(await arq.arrayBuffer()) : lerCSV(await arq.text()) }
const semAcento = (x) => String(x).normalize('NFD').replace(/[̀-ͯ]/g, '').toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
export const numBR = (x) => { const v = String(x ?? '').replace(/[R$\s]/g, ''); if (!v) return null
  const k = v.includes(',') || /^-?\d{1,3}(\.\d{3})+$/.test(v) ? v.replace(/\./g, '').replace(',', '.') : v;   // 45.210 = quarenta e cinco mil; 45.5 = decimal
  const f = Number(k); return Number.isFinite(f) ? f : null }
export const dataISO = (x) => { const v = String(x || '').trim(); let m = v.match(/^(\d{4})-(\d{2})-(\d{2})/); if (m) return `${m[1]}-${m[2]}-${m[3]}`
  m = v.match(/^(\d{1,2})[/.-](\d{1,2})[/.-](\d{2,4})/); if (!m) return null; const a = m[3].length === 2 ? '20' + m[3] : m[3]; const d = `${a}-${m[2].padStart(2, '0')}-${m[1].padStart(2, '0')}`
  return Number.isNaN(new Date(d + 'T12:00').getTime()) || new Date(d + 'T12:00').toISOString().slice(0, 10) !== d ? null : d }

// Extrato do cartão combustível: cada operadora usa nomes de coluna próprios; o leitor reconhece os mais comuns.
const COLUNAS = { data: ['data transacao', 'data da transacao', 'data hora', 'data e hora', 'data abastecimento', 'data do abastecimento', 'dt transacao', 'data'],
  placa: ['placa', 'placa veiculo', 'placa do veiculo', 'veiculo', 'frota', 'codigo de frota', 'prefixo'],
  litros: ['litros', 'quantidade litros', 'qtde litros', 'qtd litros', 'quantidade', 'qtde', 'qtd', 'volume'],
  valor: ['valor total', 'valor da transacao', 'valor transacao', 'vlr total', 'total', 'valor'],
  medidor: ['hodometro', 'odometro', 'km', 'km atual', 'horimetro', 'hodometro horimetro'], posto: ['posto', 'estabelecimento', 'nome do estabelecimento', 'nome fantasia', 'razao social', 'credenciado'],
  produto: ['produto', 'combustivel', 'servico', 'tipo de combustivel', 'mercadoria'], motorista: ['motorista', 'condutor', 'nome do motorista', 'portador'],
  cupom: ['cupom', 'nsu', 'autorizacao', 'numero da transacao', 'transacao', 'codigo da transacao', 'id', 'documento'] }
export function lerCartaoCombustivel(texto) {
  const tab = lerCSV(texto)
  const iCab = tab.findIndex((l) => { const h = l.map(semAcento); return h.some((x) => COLUNAS.placa.includes(x)) && h.some((x) => COLUNAS.data.includes(x)) })
  if (iCab < 0) throw new Error('Não encontrei as colunas de data e de placa (ou frota) no arquivo. Exporte o extrato da operadora em CSV com o cabeçalho das colunas.')
  const h = tab[iCab].map(semAcento); const idx = {}
  for (const [k, nomes] of Object.entries(COLUNAS)) { for (const nome of nomes) { const j = h.indexOf(nome); if (j >= 0) { idx[k] = j; break } } }
  if (idx.litros == null) throw new Error('Não encontrei a coluna de litros (quantidade) no arquivo.')
  const linhas = []; const erros = []
  tab.slice(iCab + 1).forEach((l, i) => {
    const g = (k) => (idx[k] == null ? '' : l[idx[k]] || '')
    const data = dataISO(g('data')), litros = numBR(g('litros')), placa = g('placa').toUpperCase().replace(/[^A-Z0-9]/g, '')
    if (!data && !placa) return                                     // linha de total ou rodapé
    if (!data || !placa || !(litros > 0)) { erros.push(`Linha ${iCab + i + 2}: ${!data ? 'data inválida' : !placa ? 'sem placa' : 'litros inválidos'}`); return }
    const hora = (g('data').match(/(\d{2}:\d{2})/) || [])[1] || ''
    const valor = numBR(g('valor')) || 0, cupom = g('cupom')
    linhas.push({ data, hora, placa, litros, valor, medidor: numBR(g('medidor')), posto: g('posto'), produto: g('produto'), motorista: g('motorista'), cupom,
      chave: cupom ? 'c:' + cupom : [data, hora, placa, litros, valor].join('|') })
  })
  return { linhas, erros, colunas: Object.keys(idx) }
}
