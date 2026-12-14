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
